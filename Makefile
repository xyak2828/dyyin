ARCHS = arm64
TARGET = iphone:clang:16.5:14.0
THEOS ?= $(HOME)/theos
export THEOS_PACKAGE_SCHEME = rootless
export DEBUG = 0
FINALPACKAGE = 1
PACKAGE_VERSION = 1.1.4
INSTALL_TARGET_PROCESSES = Aweme

export DYYIN_BUILD_TIME := $(if $(DYYIN_BUILD_TIME),$(DYYIN_BUILD_TIME),$(shell TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M:%S'))

include $(THEOS)/makefiles/common.mk
TWEAK_NAME = dyyin
dyyin_FILES = $(wildcard Sources/*.m)
dyyin_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -Wno-unguarded-availability -ISources -ffile-prefix-map=$(CURDIR)=. -fdebug-prefix-map=$(CURDIR)=. -DDYYIN_BUILD_TIME='"$(DYYIN_BUILD_TIME)"'
dyyin_FRAMEWORKS = AudioToolbox CoreGraphics Security UIKit Foundation QuartzCore WebKit AVKit AVFoundation CoreMedia Photos QuickLook UserNotifications ImageIO JavaScriptCore UniformTypeIdentifiers
dyyin_LIBRARIES = sqlite3 z
# 通过 AVFoundation 加载音频符号，兼容 iOS 14。
dyyin_LDFLAGS = -Wl,-no_implicit_dylibs,-ignore_auto_link -lobjc

include $(THEOS_MAKE_PATH)/tweak.mk
