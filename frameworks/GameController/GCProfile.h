/* Between the controller, its profiles and their elements. */
#import <GameController/GameController.h>

@interface GCPhysicalInputProfile ()
- (instancetype)initWithController:(GCController *)controller;
- (void)elementChanged:(GCControllerElement *)element;
@end
@interface GCControllerElement () {
@public
    __weak GCPhysicalInputProfile *_profile;
    __weak GCControllerElement *_collection;
    NSString *_name;
    BOOL _analog;
}
@end
