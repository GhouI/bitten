/* A view for any audio unit, made from what the unit says of its parameters. */
#import <CoreAudioKit/CoreAudioKit.h>
#include <string.h>

enum { ParameterList = 3, ParameterInfo = 4, Global = 0 };
enum { HasName = 1 << 27, Readable = 1 << 30, ExpertMode = 1 << 28 };
#define WRITABLE (1u << 31)
typedef struct {
    char name[52];
    CFStringRef unitName;
    uint32_t clumpID;
    CFStringRef longName;
    uint32_t unit;
    float least, most, initial;
    uint32_t flags;
} Info; /* AudioUnitParameterInfo */
int32_t AudioUnitGetPropertyInfo(AudioUnit, uint32_t, uint32_t, uint32_t, uint32_t *, uint8_t *);
int32_t AudioUnitGetProperty(AudioUnit, uint32_t, uint32_t, uint32_t, void *, uint32_t *);
int32_t AudioUnitGetParameter(AudioUnit, uint32_t, uint32_t, uint32_t, float *);
int32_t AudioUnitSetParameter(AudioUnit, uint32_t, uint32_t, uint32_t, float, uint32_t);

@interface NSSlider ()
@property double minValue, maxValue;
@end

static const CGFloat kRow = 26, kWidth = 480, kName = 160, kValue = 70, kMargin = 10;

@implementation AUGenericView {
    AUGenericViewDisplayFlags _flags;
}
- (instancetype)initWithAudioUnit:(AudioUnit)unit {
    return [self initWithAudioUnit:unit displayFlags:AUViewTitleDisplayFlag | AUViewPropertiesDisplayFlag | AUViewParametersDisplayFlag];
}
- (instancetype)initWithAudioUnit:(AudioUnit)unit displayFlags:(AUGenericViewDisplayFlags)flags {
    if ((self = [super initWithFrame:NSMakeRect(0, 0, kWidth, 2 * kMargin + kRow)])) {
        _audioUnit = unit;
        _flags = flags;
        [self _fill];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)setShowsExpertParameters:(BOOL)shows {
    _showsExpertParameters = shows;
    [self _fill];
}
- (NSTextField *)_label:(NSString *)text at:(NSRect)frame {
    NSTextField *label = [NSTextField labelWithString:text];
    label.frame = frame;
    [self addSubview:label];
    return label;
}
static void show(NSTextField *label, float value) { label.stringValue = [NSString stringWithFormat:@"%.4g", value]; }

- (void)_fill {
    while (self.subviews.count) [self.subviews.lastObject removeFromSuperview];
    CGFloat y = kMargin;
    uint32_t size = 0, ids[256];
    if (!(_flags & AUViewParametersDisplayFlag) || AudioUnitGetPropertyInfo(_audioUnit, ParameterList, Global, 0, &size, NULL) || size > sizeof ids ||
        AudioUnitGetProperty(_audioUnit, ParameterList, Global, 0, ids, &size)) size = 0;
    for (uint32_t i = 0; i < size / sizeof *ids; i++) {
        Info info;
        memset(&info, 0, sizeof info);
        uint32_t room = sizeof info;
        /* asked for by the parameter's number, where others are by element */
        if (AudioUnitGetProperty(_audioUnit, ParameterInfo, Global, ids[i], &info, &room)) continue;
        if (!(info.flags & Readable) || (info.flags & ExpertMode && !_showsExpertParameters)) continue;
        info.name[sizeof info.name - 1] = 0;
        NSString *name = info.flags & HasName && info.longName ? (__bridge NSString *)info.longName : @(info.name);
        float value = info.initial;
        AudioUnitGetParameter(_audioUnit, ids[i], Global, 0, &value);
        [self _label:name at:NSMakeRect(kMargin, y, kName, kRow - 6)];
        show([self _label:@"" at:NSMakeRect(kWidth - kMargin - kValue, y, kValue, kRow - 6)], value);
        NSSlider *slider = [[NSSlider alloc] initWithFrame:NSMakeRect(kMargin + kName, y, kWidth - 2 * kMargin - kName - kValue - 8, kRow - 6)];
        slider.minValue = info.least;
        slider.maxValue = info.most;
        slider.doubleValue = value;
        slider.enabled = !!(info.flags & WRITABLE);
        slider.continuous = YES;
        slider.tag = (NSInteger)ids[i];
        slider.target = self;
        slider.action = @selector(_changed:);
        [self addSubview:slider];
        y += kRow;
    }
    if (y == kMargin) {
        [self _label:@"This audio unit has no parameters." at:NSMakeRect(kMargin, y, kWidth - 2 * kMargin, kRow - 6)];
        y += kRow;
    }
    [self setFrameSize:NSMakeSize(kWidth, y + kMargin)];
}
- (void)_changed:(NSSlider *)slider {
    AudioUnitSetParameter(_audioUnit, (uint32_t)slider.tag, Global, 0, slider.floatValue, 0);
    NSUInteger at = [self.subviews indexOfObject:slider]; /* its value is the view before it */
    show((NSTextField *)self.subviews[at - 1], slider.floatValue);
}
@end

@implementation AUPannerView
+ (AUPannerView *)AUPannerViewWithAudioUnit:(AudioUnit)unit { return [[self alloc] initWithAudioUnit:unit]; }
@end
