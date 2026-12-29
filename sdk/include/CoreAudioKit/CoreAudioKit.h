/* CoreAudioKit: views to set an audio unit's parameters with. */
#ifndef BITTEN_COREAUDIOKIT_H
#define BITTEN_COREAUDIOKIT_H
#import <AppKit/AppKit.h>

#pragma clang assume_nonnull begin

typedef struct OpaqueAudioComponentInstance *AudioUnit;
typedef NS_OPTIONS(NSUInteger, AUGenericViewDisplayFlags) {
    AUViewTitleDisplayFlag = 1, AUViewPropertiesDisplayFlag = 2, AUViewParametersDisplayFlag = 4,
};

/* A row for each of the unit's parameters: its name, a slider, its value. */
@interface AUGenericView : NSView
- (instancetype)initWithAudioUnit:(AudioUnit)unit;
- (instancetype)initWithAudioUnit:(AudioUnit)unit displayFlags:(AUGenericViewDisplayFlags)flags;
@property (readonly) AudioUnit audioUnit;
@property BOOL showsExpertParameters;
@end
@interface AUPannerView : AUGenericView
+ (AUPannerView *)AUPannerViewWithAudioUnit:(AudioUnit)unit;
@end

#pragma clang assume_nonnull end
#endif
