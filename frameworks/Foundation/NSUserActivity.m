/* NSUserActivity: what the user is doing, kept as the program tells it. There
 * is no other device to go on with it and no index to save it in, so it is
 * never saved, and nothing is there to delete. */
#import "FoundationInternal.h"

NSString *const NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";

@implementation NSUserActivity {
    NSString *_activityType, *_title, *_persistentIdentifier;
    NSMutableDictionary *_userInfo;
    NSURL *_webpageURL;
    BOOL _eligibleForHandoff, _eligibleForSearch, _eligibleForPublicIndexing, _needsSave, _invalid, _eligibleForPrediction, _supportsContinuationStreams;
    NSSet<NSString *> *_requiredUserInfoKeys, *_keywords;
    NSDate *_expirationDate;
    NSURL *_referrerURL;
    NSString *_targetContentIdentifier;
    __weak id<NSUserActivityDelegate> _delegate;
}
static NSUserActivity *current;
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
- (NSDate *)expirationDate { return _expirationDate; }
- (void)setExpirationDate:(NSDate *)d { _expirationDate = [d copy]; }
- (NSURL *)referrerURL { return _referrerURL; }
- (void)setReferrerURL:(NSURL *)u { _referrerURL = [u copy]; }
- (NSString *)targetContentIdentifier { return _targetContentIdentifier; }
- (void)setTargetContentIdentifier:(NSString *)t { _targetContentIdentifier = [t copy]; }
- (BOOL)isEligibleForPrediction { return _eligibleForPrediction; }
- (void)setEligibleForPrediction:(BOOL)b { _eligibleForPrediction = b; }
- (BOOL)supportsContinuationStreams { return _supportsContinuationStreams; }
- (void)setSupportsContinuationStreams:(BOOL)b { _supportsContinuationStreams = b; }
/* One activity is current at a time. */
- (void)becomeCurrent {
    @synchronized([NSUserActivity class]) {
        if (!_invalid) current = self;
    }
}
- (void)resignCurrent {
    @synchronized([NSUserActivity class]) {
        if (current == self) current = nil;
    }
}
- (void)invalidate {
    @synchronized([NSUserActivity class]) {
        _invalid = YES;
        [self resignCurrent];
    }
}
- (void)getContinuationStreamsWithCompletionHandler:(void (^)(NSInputStream *, NSOutputStream *, NSError *))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        handler(nil, nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserActivityConnectionUnavailableError userInfo:nil]);
    });
}
+ (void)deleteAllSavedUserActivitiesWithCompletionHandler:(void (^)(void))handler { dispatch_async(dispatch_get_global_queue(0, 0), handler); }
+ (void)deleteSavedUserActivitiesWithPersistentIdentifiers:(NSArray<NSString *> *)identifiers completionHandler:(void (^)(void))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), handler);
}
@end
