/* bitten SDK: CoreAudioKit: views made for an audio unit. */
#ifndef BITTEN_COREAUDIOKIT_H
#define BITTEN_COREAUDIOKIT_H
#import <AppKit/AppKit.h>
#import <CoreAudio/CoreAudioTypes.h>

#pragma clang assume_nonnull begin

typedef struct ComponentInstanceRecord *AudioComponentInstance;
typedef AudioComponentInstance AudioUnit;
typedef NS_OPTIONS(UInt32, AUGenericViewDisplayFlags) {
    AUViewTitleDisplayFlag = 1 << 0, AUViewPropertiesDisplayFlag = 1 << 1, AUViewParametersDisplayFlag = 1 << 2,
};
@interface AUGenericView : NSView
@property (readonly) AudioUnit audioUnit;
@property (nonatomic) BOOL showsExpertParameters;
- (instancetype)initWithAudioUnit:(AudioUnit)audioUnit;
- (instancetype)initWithAudioUnit:(AudioUnit)audioUnit displayFlags:(AUGenericViewDisplayFlags)flags;
@end
@interface AUPannerView : NSView
@property (readonly) AudioUnit audioUnit;
+ (nullable AUPannerView *)AUPannerViewWithAudioUnit:(AudioUnit)audioUnit;
@end

#pragma clang assume_nonnull end
#endif
