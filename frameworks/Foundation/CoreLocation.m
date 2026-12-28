/* CoreLocation: there is no location to give. Authorization reads as
 * denied, and asking for updates reports that to the delegate. */
#import <Foundation/Foundation.h>
#import <objc/message.h>

const double kCLLocationAccuracyBestForNavigation = -2, kCLLocationAccuracyBest = -1,
             kCLLocationAccuracyNearestTenMeters = 10, kCLLocationAccuracyHundredMeters = 100,
             kCLLocationAccuracyKilometer = 1000, kCLLocationAccuracyThreeKilometers = 3000,
             kCLLocationAccuracyReduced = 1e9, kCLDistanceFilterNone = -1;
NSString *const kCLErrorDomain = @"kCLErrorDomain";
enum { STATUS_DENIED = 2, ERROR_DENIED = 1 };

@interface CLLocationManager : NSObject
@property (weak) id delegate;
@property double desiredAccuracy, distanceFilter;
@property (copy) NSString *purpose;
@end
@implementation CLLocationManager
- (instancetype)init {
    if ((self = [super init])) {
        _desiredAccuracy = kCLLocationAccuracyBest;
        _distanceFilter = kCLDistanceFilterNone;
    }
    return self;
}
+ (BOOL)locationServicesEnabled { return NO; }
+ (int)authorizationStatus { return STATUS_DENIED; }
- (int)authorizationStatus { return STATUS_DENIED; }
- (NSInteger)accuracyAuthorization { return 1; }
+ (BOOL)headingAvailable { return NO; }
+ (BOOL)significantLocationChangeMonitoringAvailable { return NO; }
- (id)location { return nil; }
- (void)requestWhenInUseAuthorization {}
- (void)requestAlwaysAuthorization {}
- (void)_bnDeny {
    id delegate = self.delegate;
    SEL failed = @selector(locationManager:didFailWithError:);
    if ([delegate respondsToSelector:failed])
        ((void (*)(id, SEL, id, id))objc_msgSend)(delegate, failed, self,
                                                  [NSError errorWithDomain:kCLErrorDomain code:ERROR_DENIED userInfo:nil]);
}
- (void)startUpdatingLocation { [self performSelector:@selector(_bnDeny) withObject:nil afterDelay:0]; }
- (void)requestLocation { [self startUpdatingLocation]; }
- (void)stopUpdatingLocation {}
@end
