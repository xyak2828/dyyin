// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import "DyyinLiveAnalysisContributions.h"
#import "DyyinLiveAnalysisTransport.h"
#import "DyyinLiveAnalysisGifts.h"
#import "DyyinLiveAnalysisModel.h"
#import "DyyinLiveAnalysisScores.h"

static NSString *LAContributorKey(NSDictionary *row) {
    NSString *uid=DyyinLAIdentifier(row[@"uid"]);
    if (uid && ![uid isEqual:@"111111"] && ![row[@"hidden"] boolValue]) return [@"uid:" stringByAppendingString:uid];
    NSString *key=DyyinLAText(row[@"ledgerKey"]);
    return key.length ? [@"gift:" stringByAppendingString:key] : nil;
}
static NSString *LAContributionScore(NSDictionary *row) {
    return [row[@"source"] isEqual:@"pk_contribution"] ? DyyinLASignedInteger(row[@"contribution"]) : DyyinLAInteger(row[@"contribution"]);
}
NSArray *DyyinLAMergeContributionRows(NSArray *exact, NSDictionary *roomScores, NSArray *giftRows) {
    NSMutableDictionary *rows=[NSMutableDictionary new];

    NSMutableArray *roomRows=[NSMutableArray new];
    for (NSString *uid in roomScores) {
        NSDictionary *source=DyyinLAObject(roomScores[uid]);
        if (![DyyinLAIdentifier(source[@"uid"]) isEqual:uid] || ![source[@"source"] isEqual:@"room_contribution"]) continue;
        NSMutableDictionary *row=[source mutableCopy]; row[@"contribution"]=DyyinLAInteger(row[@"score"]);
        [roomRows addObject:row];
    }
    for (NSArray *group in @[DyyinLAArray(giftRows),roomRows,DyyinLAArray(exact)]) {
        for (NSDictionary *source in group) {
            NSString *key=LAContributorKey(source); if (!key) continue;
            NSMutableDictionary *row=rows[key] ?: [NSMutableDictionary new];
            for (NSString *field in @[@"uid",@"name",@"sec",@"ledgerKey",@"ledgerKeys",@"recipientUID",@"avatarURLs",@"gifts",@"hidden"]) {
                id value=source[field];
                if ([value isKindOfClass:NSArray.class] && ![value count]) continue;
                if (value && (![value respondsToSelector:@selector(length)] || [value length])) row[field]=value;
            }
            NSString *score=group==exact ? DyyinLASignedInteger(source[@"contribution"]) : LAContributionScore(source);
            if (score.length) {
                row[@"contribution"]=score;
                row[@"source"]=group==exact ? @"pk_contribution" : DyyinLAText(source[@"source"]);
                row[@"sourceLabel"]=group==exact ? @"本场 PK" : DyyinLAText(source[@"sourceLabel"]);
            }
            row[@"uid"]=DyyinLAText(row[@"uid"]); row[@"name"]=DyyinLAText(row[@"name"]);
            row[@"avatarURLs"]=DyyinLAArray(row[@"avatarURLs"]); row[@"contribution"]=DyyinLAText(row[@"contribution"]);
            rows[key]=row;
        }
    }
    NSArray *sorted=[rows.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        NSString *x=LAContributionScore(a), *y=LAContributionScore(b);
        if (x.length && !y.length) return NSOrderedAscending;
        if (y.length && !x.length) return NSOrderedDescending;
        if (x.length && y.length) {
            NSComparisonResult order=[[NSDecimalNumber decimalNumberWithString:y] compare:[NSDecimalNumber decimalNumberWithString:x]];
            if (order!=NSOrderedSame) return order;
        }
        return [LAContributorKey(a) compare:LAContributorKey(b)];
    }];
    NSMutableArray *result=[NSMutableArray new];
    for (NSDictionary *source in sorted) {
        NSMutableDictionary *row=[source mutableCopy]; row[@"rank"]=[@(result.count+1) stringValue];
        [result addObject:row]; if (result.count==200) break;
    }
    return result;
}

static NSDictionary *LAContributionTeam(NSDictionary *team,NSArray *rows) {
    NSMutableDictionary *entry=[team mutableCopy]; entry[@"members"]=rows;
    NSMutableSet *sources=[NSMutableSet new]; NSMutableArray *scores=[NSMutableArray new];
    for (NSDictionary *row in rows) if (LAContributionScore(row).length) {
        [sources addObject:DyyinLAText(row[@"source"])]; [scores addObject:row[@"contribution"]];
    }
    entry[@"mixedSources"]=@(sources.count>1);
    entry[@"sourceLabel"]=sources.count==1 ? DyyinLAText([rows.firstObject objectForKey:@"sourceLabel"]) : @"";
    entry[@"visibleSum"]=sources.count==1 && scores.count ? DyyinLADecimalSum(scores) : @"";
    return entry;
}

@interface DyyinLAPKContributionsV103 ()
@property(nonatomic,strong) DyyinLAPushV103 *primary;
@property(nonatomic,strong) NSMutableDictionary<NSString *,DyyinLAPushV103 *> *rooms;
@property(nonatomic,strong) NSMutableDictionary<NSString *,DyyinLAClientV103 *> *requests;
@property(nonatomic,strong) NSMutableDictionary *retryAt,*failures,*metadata;
@property(nonatomic,copy) NSSet *wanted;
@property(nonatomic,copy) NSString *battle;
@property(nonatomic,copy) NSArray *lastTeams;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL frozen;
@end
@implementation DyyinLAPKContributionsV103
- (instancetype)initWithPrimary:(DyyinLAPushV103 *)primary {
    if ((self=[super init])) {
        _primary=primary; _rooms=[NSMutableDictionary new]; _requests=[NSMutableDictionary new];
        _retryAt=[NSMutableDictionary new]; _failures=[NSMutableDictionary new]; _metadata=[NSMutableDictionary new];
    } return self;
}
- (void)closeRemoteRooms {
    self.generation++;
    for (DyyinLAPushV103 *push in self.rooms.allValues) { push.changed=nil; [push close]; }
    for (DyyinLAClientV103 *client in self.requests.allValues) [client cancel];
    [self.rooms removeAllObjects]; [self.requests removeAllObjects];
}
- (void)stop {
    [self closeRemoteRooms]; [self.retryAt removeAllObjects]; [self.failures removeAllObjects]; [self.metadata removeAllObjects];
    self.wanted=nil; self.battle=nil; self.lastTeams=nil; self.frozen=NO;
}
- (void)retry {
    [self.retryAt removeAllObjects]; [self.failures removeAllObjects];
    for (NSString *uid in self.rooms) {
        NSString *room=self.metadata[uid][@"room"];
        if (room.length) [self.rooms[uid] connectAudienceRoom:room anchor:uid];
    }
}
- (void)subscribeAnchor:(NSString *)uid room:(NSString *)room {
    if (!uid || !room || ![self.wanted containsObject:uid] || self.rooms[uid] || self.frozen) return;
    DyyinLAPushV103 *push=[DyyinLAPushV103 new]; self.rooms[uid]=push;
    NSMutableDictionary *meta=[self.metadata[uid] mutableCopy] ?: [NSMutableDictionary new]; meta[@"room"]=room; self.metadata[uid]=meta;
    __weak typeof(self) weak=self; __weak DyyinLAPushV103 *connection=push;
    push.changed=^{ if (weak.rooms[uid]==connection && weak.changed) weak.changed(); };
    [push connectAudienceRoom:room anchor:uid];
}
- (void)resolveAnchor:(NSString *)uid profile:(NSDictionary *)profile {
    if (self.rooms[uid] || self.requests[uid] || self.requests.count>=3 || [self.failures[uid] unsignedIntegerValue]>=3 ||
        [self.retryAt[uid] doubleValue]>NSProcessInfo.processInfo.systemUptime) return;
    NSString *room=DyyinLAIdentifier(profile[@"room"]);
    if (room && [DyyinLAIdentifier(profile[@"uid"]) isEqual:uid] && [profile[@"roomVerified"] boolValue]) {
        [self subscribeAnchor:uid room:room]; return;
    }
    DyyinLAClientV103 *client=[DyyinLAClientV103 new]; self.requests[uid]=client;
    NSUInteger generation=self.generation; __weak typeof(self) weak=self;
    [client get:@"room" params:@{@"user_id":uid} completion:^(NSDictionary *value,NSError *error) {
        if (!weak || weak.generation!=generation || weak.requests[uid]!=client || ![weak.wanted containsObject:uid]) return;
        [weak.requests removeObjectForKey:uid]; NSDictionary *resolved=error ? nil : DyyinLARoom(value);
        NSString *rid=DyyinLAIdentifier(resolved[@"room"]);
        if (rid && [resolved[@"uid"] isEqual:uid] && [resolved[@"live"] boolValue]) [weak subscribeAnchor:uid room:rid];
        else {
            NSUInteger count=[weak.failures[uid] unsignedIntegerValue]+1; weak.failures[uid]=@(count);
            weak.retryAt[uid]=@(NSProcessInfo.processInfo.systemUptime+(count==1 ? 3 : 8));
        }
        if (weak.changed) weak.changed();
    }];
}
- (NSArray *)teamsForAnchor:(NSDictionary *)anchor profiles:(NSDictionary *)profiles {
    NSString *battle=self.primary.battle;
    if ((self.frozen && !self.primary.battleFinished) ||
        (self.battle.length && battle.length && ![self.battle isEqual:battle])) [self stop];
    if (battle.length) self.battle=battle;
    if (self.primary.battleFinished && self.lastTeams.count) {
        if (!self.frozen) { self.frozen=YES; [self closeRemoteRooms]; }
        if (self.primary.battleSettled && self.primary.teams.count) {
            NSMutableArray *settled=[NSMutableArray new];
            for (NSDictionary *previous in self.lastTeams) {
                NSMutableArray *rows=[previous[@"members"] mutableCopy];
                for (NSDictionary *final in self.primary.teams) if ([final[@"id"] isEqual:previous[@"id"]])
                    for (NSDictionary *member in final[@"members"]) {
                        NSMutableDictionary *row=[member mutableCopy]; row[@"source"]=@"pk_contribution"; row[@"sourceLabel"]=@"本场 PK";
                        [rows addObject:row];
                    }
                [settled addObject:LAContributionTeam(previous,DyyinLAMergeContributionRows(nil,nil,rows))];
            }
            self.lastTeams=settled;
        }
        return self.lastTeams;
    }
    self.frozen=NO;
    NSArray *teams=DyyinLAPKTeamsIncludingSeats(self.primary.teams,self.primary.seats);
    NSString *home=DyyinLAIdentifier(anchor[@"uid"]);
    NSMutableOrderedSet *owners=[NSMutableOrderedSet new]; if (home) [owners addObject:home];
    for (NSDictionary *team in teams) { NSString *uid=DyyinLAIdentifier(team[@"id"]); if (uid) [owners addObject:uid]; if (owners.count==8) break; }
    self.wanted=[NSSet setWithArray:owners.array];
    for (NSString *uid in self.rooms.allKeys) if (![self.wanted containsObject:uid]) {
        self.rooms[uid].changed=nil; [self.rooms[uid] close]; [self.rooms removeObjectForKey:uid]; [self.metadata removeObjectForKey:uid];
    }
    for (NSString *uid in self.requests.allKeys) if (![self.wanted containsObject:uid]) { [self.requests[uid] cancel]; [self.requests removeObjectForKey:uid]; }
    NSMutableArray *result=[NSMutableArray new];
    for (NSString *uid in owners) {
        BOOL own=[uid isEqual:home];
        if (!own && !self.primary.battleFinished) [self resolveAnchor:uid profile:profiles[uid]];
        DyyinLAPushV103 *push=own ? self.primary : self.rooms[uid];
        NSDictionary *team=nil; for (NSDictionary *candidate in teams) if ([candidate[@"id"] isEqual:uid]) { team=candidate; break; }
        NSMutableDictionary *entry=[team mutableCopy] ?: [@{@"id":uid} mutableCopy];
        NSArray *gifts=[push.giftLedger rowsForAnchor:uid];
        NSMutableArray *exact=[NSMutableArray new];
        if (!own && battle.length && [push.battle isEqual:battle] && !push.battleFinished)
            for (NSDictionary *remote in push.teams) if ([remote[@"id"] isEqual:uid]) [exact addObjectsFromArray:DyyinLAArray(remote[@"members"])];
        [exact addObjectsFromArray:DyyinLAArray(team[@"members"])];
        NSArray *rows=DyyinLAMergeContributionRows(exact,push.audienceScores,gifts);
        entry=[LAContributionTeam(entry,rows) mutableCopy];
        NSMutableDictionary *meta=[self.metadata[uid] mutableCopy] ?: [NSMutableDictionary new];
        if (push.giftLedger.startedAt) meta[@"startedAt"]=push.giftLedger.startedAt;
        meta[@"incomplete"]=@(push.giftLedger.incomplete); meta[@"primary"]=@(own); self.metadata[uid]=meta;
        [result addObject:entry];
    }
    self.lastTeams=result; return result;
}
- (NSDictionary *)giftDetailsForAnchor:(NSString *)anchor user:(NSDictionary *)user {
    NSString *key=LAContributorKey(user); NSDictionary *current=nil;
    for (NSDictionary *team in self.lastTeams) if ([team[@"id"] isEqual:anchor])
        for (NSDictionary *row in team[@"members"]) if (key && [LAContributorKey(row) isEqual:key]) { current=row; break; }
    NSMutableDictionary *detail=[self.metadata[anchor] mutableCopy] ?: [NSMutableDictionary new];
    detail[@"user"]=current ?: user ?: @{};
    DyyinLAGiftLedgerV103 *ledger=[detail[@"primary"] boolValue] ? self.primary.giftLedger : self.rooms[anchor].giftLedger;
    NSMutableDictionary *scope=[detail[@"user"] mutableCopy]; if (anchor.length) scope[@"recipientUID"]=anchor;
    detail[@"gifts"]=!self.frozen && ledger ? [ledger giftsForUser:scope] : DyyinLAArray((current ?: user)[@"gifts"]);
    detail[@"finished"]=@(self.frozen); return detail;
}
- (void)dealloc { for (DyyinLAPushV103 *push in _rooms.allValues) { push.changed=nil; [push close]; } for (DyyinLAClientV103 *client in _requests.allValues) [client cancel]; }
@end
