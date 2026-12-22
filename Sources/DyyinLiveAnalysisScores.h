// 项目许可见 LICENSE，第三方声明见 NOTICE。
#import <Foundation/Foundation.h>

NSString *DyyinLAGroupedNumber(NSString *digits);
NSString *DyyinLAPopularityDisplay(NSDictionary *reading);
NSDictionary *DyyinLAPopularityReading(NSDictionary *rank);

NSArray<NSDictionary *> *DyyinLAPKRankedSeats(NSArray *seats, NSArray<NSString *> *previousUIDs);

NSArray<NSDictionary *> *DyyinLAPKStableTeams(NSArray *teams, NSArray<NSString *> *previousUIDs);

NSDictionary *DyyinLAPKGap(NSArray *seats, NSArray *teamScores);

NSDictionary *DyyinLAPKBarScores(NSString *battle, NSString *anchor, NSArray *seats, NSArray *teamScores);

NSArray *DyyinLAPKTeamsIncludingSeats(NSArray *teams, NSArray *seats);
