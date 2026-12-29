/* NSUserActivity: handoff and indexing state, not published. */
#import "FoundationInternal.h"

NSString *const NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";

@implementation NSUserActivity {
    NSString *_activityType, *_title, *_persistentIdentifier;
    NSMutableDictionary *_userInfo;
    NSURL *_webpageURL;
    BOOL _eligibleForHandoff, _eligibleForSearch, _eligibleForPublicIndexing, _needsSave, _current;
    NSSet<NSString *> *_requiredUserInfoKeys, *_keywords;
    __weak id<NSUserActivityDelegate> _delegate;
}
- (instancetype)initWithActivityType:(NSString *)type {
    self = [super init];
    _activityType = [type copy];
    _userInfo = [NSMutableDictionary dictionary];
    _eligibleForHandoff = YES;
    return self;
}
- (instancetype)init { return [self initWithActivityType:[NSBundle mainBundle].bundleIdentifier ?: @"activity"]; }
- (NSString *)activityType { return _activityType; }
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)t { _title = [t copy]; }
- (NSDictionary *)userInfo { return [_userInfo copy]; }
- (void)setUserInfo:(NSDictionary *)u { _userInfo = [u mutableCopy] ?: [NSMutableDictionary dictionary]; }
- (void)addUserInfoEntriesFromDictionary:(NSDictionary *)d { [_userInfo addEntriesFromDictionary:d]; }
- (NSSet *)requiredUserInfoKeys { return _requiredUserInfoKeys; }
- (void)setRequiredUserInfoKeys:(NSSet *)k { _requiredUserInfoKeys = [k copy]; }
- (NSSet *)keywords { return _keywords ?: [NSSet set]; }
- (void)setKeywords:(NSSet *)k { _keywords = [k copy]; }
- (NSURL *)webpageURL { return _webpageURL; }
- (void)setWebpageURL:(NSURL *)u { _webpageURL = u; }
- (NSString *)persistentIdentifier { return _persistentIdentifier; }
- (void)setPersistentIdentifier:(NSString *)p { _persistentIdentifier = [p copy]; }
- (BOOL)isEligibleForHandoff { return _eligibleForHandoff; }
- (void)setEligibleForHandoff:(BOOL)b { _eligibleForHandoff = b; }
- (BOOL)isEligibleForSearch { return _eligibleForSearch; }
- (void)setEligibleForSearch:(BOOL)b { _eligibleForSearch = b; }
- (BOOL)isEligibleForPublicIndexing { return _eligibleForPublicIndexing; }
- (void)setEligibleForPublicIndexing:(BOOL)b { _eligibleForPublicIndexing = b; }
- (BOOL)needsSave { return _needsSave; }
- (void)setNeedsSave:(BOOL)b { _needsSave = b; }
- (id<NSUserActivityDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSUserActivityDelegate>)d { _delegate = d; }
- (void)becomeCurrent { _current = YES; }
- (void)resignCurrent { _current = NO; }
- (void)invalidate { _current = NO; }
@end
