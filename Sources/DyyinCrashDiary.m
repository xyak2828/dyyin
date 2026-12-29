// 项目许可见 LICENSE，第三方声明见 NOTICE。
// 闪退日记：未捕获 NSException + 致命信号（SIGSEGV/SIGBUS/SIGABRT/
// SIGILL/SIGFPE/SIGTRAP）落本地文件，记录时间/页面/阶段标记/异常名
// 原因/堆栈摘要；下次打开在设置→关于插件可查看/复制/清空。
// 信号处理只用 C 级写文件 + backtrace_symbols_fd，不碰 ObjC 对象；
// 写完恢复默认处理并重新 raise，不改变原崩溃行为。异常处理链式调用
// 既有 handler。页面/阶段由卡片扫描每轮打点（内存面包屑）。
#import "DyyinCrashDiary.h"
#import "DyyinAppTarget.h"
#import <UIKit/UIKit.h>
#include <execinfo.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static char DyyinDiaryPath[1024];
static char DyyinDiaryStage[160] = "constructor";
static char DyyinDiaryPage[160] = "unknown";
static volatile sig_atomic_t DyyinDiaryExceptionWritten;
static volatile sig_atomic_t DyyinDiaryInSignal;
static NSUncaughtExceptionHandler *DyyinDiaryPreviousHandler;
static struct sigaction DyyinDiaryPreviousActions[32];
static const int DyyinDiarySignals[] = {SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGTRAP};

static NSString *DyyinDiaryFilePath(void) {
    NSArray<NSString *> *dirs = NSSearchPathForDirectoriesInDomains(
        NSApplicationSupportDirectory, NSUserDomainMask, YES);
    NSString *base = dirs.firstObject ?: NSHomeDirectory();
    NSString *dir = [base stringByAppendingPathComponent:@"Dyyin"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"crash-diary.txt"];
}

void DyyinCrashDiaryMark(NSString *stage, NSString *page) {
    if (stage.length)
        snprintf(DyyinDiaryStage, sizeof(DyyinDiaryStage), "%s", stage.UTF8String);
    if (page.length)
        snprintf(DyyinDiaryPage, sizeof(DyyinDiaryPage), "%s", page.UTF8String);
}

static void DyyinDiaryAppendText(NSString *text) {
    if (!text.length) return;
    NSString *path = DyyinDiaryFilePath();
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!handle) {
        [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return;
    }
    @try {
        [handle seekToEndOfFile];
        [handle writeData:[text dataUsingEncoding:NSUTF8StringEncoding]];
        [handle synchronizeFile];
    } @catch (__unused NSException *e) {}
    [handle closeFile];
}

static NSString *DyyinDiaryNow(void) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    return [formatter stringFromDate:NSDate.date];
}

static void DyyinDiaryExceptionHandler(NSException *exception) {
    @autoreleasepool {
        NSMutableString *text = [NSMutableString stringWithFormat:
            @"\n===== 闪退日记 %@ =====\n类型: NSException\n页面: %s\n阶段: %s\n异常: %@\n原因: %@\n堆栈摘要:\n",
            DyyinDiaryNow(), DyyinDiaryPage, DyyinDiaryStage,
            exception.name ?: @"(无)", exception.reason ?: @"(无)"];
        NSArray<NSString *> *stack = exception.callStackSymbols;
        NSUInteger limit = MIN(stack.count, (NSUInteger)20);
        for (NSUInteger i = 0; i < limit; i++)
            [text appendFormat:@"%@\n", stack[i]];
        DyyinDiaryAppendText(text);
        DyyinDiaryExceptionWritten = 1;
    }
    if (DyyinDiaryPreviousHandler) DyyinDiaryPreviousHandler(exception);
}

void DyyinCrashDiaryRecordCaught(NSException *exception, NSString *stage) {
    static double lastAt;
    double now = NSDate.date.timeIntervalSince1970;
    if (now - lastAt < 60) return;
    lastAt = now;
    NSMutableString *text = [NSMutableString stringWithFormat:
        @"\n===== 闪退日记 %@ =====\n类型: 已拦截异常（未闪退）\n页面: %s\n阶段: %@\n异常: %@\n原因: %@\n堆栈摘要:\n",
        DyyinDiaryNow(), DyyinDiaryPage, stage ?: @(DyyinDiaryStage),
        exception.name ?: @"(无)", exception.reason ?: @"(无)"];
    NSArray<NSString *> *stack = exception.callStackSymbols;
    NSUInteger limit = MIN(stack.count, (NSUInteger)12);
    for (NSUInteger i = 0; i < limit; i++)
        [text appendFormat:@"%@\n", stack[i]];
    DyyinDiaryAppendText(text);
}

static const char *DyyinDiarySignalName(int sig) {
    switch (sig) {
        case SIGSEGV: return "SIGSEGV（野指针/内存访问）";
        case SIGBUS: return "SIGBUS（总线错误）";
        case SIGABRT: return "SIGABRT（主动终止/断言）";
        case SIGILL: return "SIGILL（非法指令）";
        case SIGFPE: return "SIGFPE（算术错误）";
        case SIGTRAP: return "SIGTRAP（陷阱）";
        default: return "未知信号";
    }
}

static void DyyinDiarySignalHandler(int sig, siginfo_t *info, void *context) {
    (void)context;
    if (!DyyinDiaryInSignal && DyyinDiaryPath[0] &&
        !(sig == SIGABRT && DyyinDiaryExceptionWritten)) {
        DyyinDiaryInSignal = 1;
        int fd = open(DyyinDiaryPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            char when[64] = "";
            time_t now = time(NULL);
            struct tm tmv;
            if (localtime_r(&now, &tmv))
                strftime(when, sizeof(when), "%Y-%m-%d %H:%M:%S", &tmv);
            char header[1024];
            int n = snprintf(header, sizeof(header),
                "\n===== 闪退日记 %s =====\n类型: 信号崩溃\n页面: %s\n阶段: %s\n信号: %d %s\n故障地址: %p\n堆栈摘要:\n",
                when, DyyinDiaryPage, DyyinDiaryStage, sig,
                DyyinDiarySignalName(sig), info ? info->si_addr : NULL);
            if (n > 0) (void)write(fd, header, (size_t)n);
            void *frames[32];
            int count = backtrace(frames, 32);
            if (count > 0) backtrace_symbols_fd(frames, count, fd);
            fsync(fd);
            close(fd);
        }
    }
    // 恢复原处理并重新触发，不改变原崩溃行为。
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    if (sig >= 0 && sig < 32 &&
        DyyinDiaryPreviousActions[sig].sa_handler != SIG_DFL &&
        DyyinDiaryPreviousActions[sig].sa_handler != SIG_IGN) {
        sigaction(sig, &DyyinDiaryPreviousActions[sig], NULL);
    } else {
        action.sa_handler = SIG_DFL;
        sigemptyset(&action.sa_mask);
        sigaction(sig, &action, NULL);
    }
    raise(sig);
    _exit(128 + sig);
}

void DyyinCrashDiaryInstall(void) {
    // 1.0.41：可重复调用。抖音自身崩溃上报常在插件 constructor 之后
    // 安装并覆盖 exception/signal handler，只装一次等于没装（真机
    // 「闪退日记没效果」）。扫描/打开设置时重装，把自己重新挂到链首，
    // previous 只在不是自己时更新，避免自链递归。
    {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            NSString *marker = [DyyinDiaryFilePath() stringByAppendingString:@".enabled"];
            NSString *stamp = [NSString stringWithFormat:@"闪退日记已启用 %@\n", DyyinDiaryNow()];
            [stamp writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil];
        });
    }
    {
        NSString *path = DyyinDiaryFilePath();
        snprintf(DyyinDiaryPath, sizeof(DyyinDiaryPath), "%s", path.UTF8String);
        // 备用信号栈：栈溢出类崩溃也能写日记。
        static char *altStack;
        if (!altStack) {
            altStack = malloc(65536);
            if (altStack) {
                stack_t ss;
                ss.ss_sp = altStack;
                ss.ss_size = 65536;
                ss.ss_flags = 0;
                sigaltstack(&ss, NULL);
            }
        }
        NSUncaughtExceptionHandler *current = NSGetUncaughtExceptionHandler();
        if (current != DyyinDiaryExceptionHandler) {
            DyyinDiaryPreviousHandler = current;
            NSSetUncaughtExceptionHandler(DyyinDiaryExceptionHandler);
        }
        for (NSUInteger i = 0;
             i < sizeof(DyyinDiarySignals) / sizeof(DyyinDiarySignals[0]); i++) {
            int sig = DyyinDiarySignals[i];
            struct sigaction action;
            memset(&action, 0, sizeof(action));
            action.sa_sigaction = DyyinDiarySignalHandler;
            action.sa_flags = SA_SIGINFO | SA_ONSTACK;
            sigemptyset(&action.sa_mask);
            struct sigaction old;
            memset(&old, 0, sizeof(old));
            sigaction(sig, NULL, &old);
            if ((old.sa_flags & SA_SIGINFO) &&
                old.sa_sigaction == DyyinDiarySignalHandler) continue;
            sigaction(sig, &action, &DyyinDiaryPreviousActions[sig]);
        }
    }
}

NSString *DyyinCrashDiaryText(void) {
    DyyinCrashDiaryInstall();
    NSString *text = [NSString stringWithContentsOfFile:DyyinDiaryFilePath()
                                               encoding:NSUTF8StringEncoding
                                                  error:nil];
    if (!text.length) {
        NSString *marker = [NSString stringWithContentsOfFile:
            [DyyinDiaryFilePath() stringByAppendingString:@".enabled"]
            encoding:NSUTF8StringEncoding error:nil];
        return marker.length ? [marker stringByAppendingString:@"暂无闪退记录。"]
                             : @"暂无闪退记录（日记未启用标记）。";
    }
    // 只留最近约 60KB，避免无限增长拖慢设置页。
    if (text.length > 60000)
        text = [@"…（更早记录已省略）\n" stringByAppendingString:
                [text substringFromIndex:text.length - 60000]];
    return text;
}

NSString *DyyinCrashDiarySummary(void) {
    DyyinCrashDiaryInstall();
    NSString *text = [NSString stringWithContentsOfFile:DyyinDiaryFilePath()
                                               encoding:NSUTF8StringEncoding
                                                  error:nil];
    if (!text.length) {
        BOOL enabled = [NSFileManager.defaultManager fileExistsAtPath:
            [DyyinDiaryFilePath() stringByAppendingString:@".enabled"]];
        return enabled ? @"已启用 · 暂无闪退记录" : @"未启用 · 暂无记录";
    }
    NSArray<NSString *> *entries =
        [text componentsSeparatedByString:@"===== 闪退日记 "];
    NSString *last = entries.lastObject ?: @"";
    NSArray<NSString *> *lines = [last componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *head = [NSMutableArray array];
    for (NSString *line in lines) {
        if (line.length) [head addObject:line];
        if (head.count >= 4) break;
    }
    return [NSString stringWithFormat:@"最近一次：%@ · 共 %lu 条，点按查看",
            [head componentsJoinedByString:@" "],
            (unsigned long)MAX(entries.count - 1, (NSUInteger)1)];
}

void DyyinCrashDiaryClear(void) {
    [NSFileManager.defaultManager removeItemAtPath:DyyinDiaryFilePath() error:nil];
}

__attribute__((constructor(101))) static void DyyinCrashDiaryStart(void) {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if ([bundle.bundlePath.pathExtension isEqualToString:@"appex"] ||
            [bundle objectForInfoDictionaryKey:@"NSExtension"]) return;
        NSString *executable = bundle.executablePath.lastPathComponent;
        if (!DyyinAppTargetMatches(bundle.bundleIdentifier.UTF8String,
                                   executable.UTF8String)) return;
        DyyinCrashDiaryInstall();
    }
}
