/* CoreAudioKit's generic view of an audio unit: its name, and a slider or a
 * check box for each parameter it lists. */
#import <CoreAudioKit/CoreAudioKit.h>

typedef struct { UInt32 type, subtype, manufacturer, flags, flags_mask; } Description;
typedef struct {
    char name[52];
    CFStringRef unit_name;
    UInt32 clump;
    CFStringRef cf_name;
    UInt32 unit;
    float minimum, maximum, initial;
    UInt32 flags;
} ParameterInfo;
_Static_assert(sizeof(ParameterInfo) == 104, "AudioUnitParameterInfo");
enum { PARAMETER_LIST = 3, PARAMETER_INFO = 4, UNIT_BOOLEAN = 2, PANNER = 'aupn', ROW = 24, NAMES = 140, VALUES = 70 };
enum : UInt32 { WRITABLE = 1u << 31, HAS_NAME = 1u << 27, EXPERT = 1u << 22, RELEASE_NAME = 1u << 4 };
OSStatus AudioUnitGetPropertyInfo(AudioUnit, UInt32, UInt32, UInt32, UInt32 *, Boolean *);
OSStatus AudioUnitGetProperty(AudioUnit, UInt32, UInt32, UInt32, void *, UInt32 *);
OSStatus AudioUnitGetParameter(AudioUnit, UInt32, UInt32, UInt32, float *);
OSStatus AudioUnitSetParameter(AudioUnit, UInt32, UInt32, UInt32, float, UInt32);
void *AudioComponentInstanceGetComponent(AudioComponentInstance);
OSStatus AudioComponentCopyName(void *, CFStringRef *);
OSStatus AudioComponentGetDescription(void *, Description *);

@interface NSSlider (Range) /* AppKit's own */
@property double minValue, maxValue;
@end

static NSTextField *label(NSString *text, NSRect frame) {
    NSTextField *f = [NSTextField labelWithString:text];
    f.frame = frame;
    return f;
}

@implementation AUGenericView {
    AUGenericViewDisplayFlags _flags;
}
- (instancetype)initWithAudioUnit:(AudioUnit)unit {
    return [self initWithAudioUnit:unit displayFlags:AUViewTitleDisplayFlag | AUViewPropertiesDisplayFlag | AUViewParametersDisplayFlag];
}
- (instancetype)initWithAudioUnit:(AudioUnit)unit displayFlags:(AUGenericViewDisplayFlags)flags {
    if ((self = [super initWithFrame:NSMakeRect(0, 0, 480, ROW)])) {
        _audioUnit = unit;
        _flags = flags;
        [self build];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)setShowsExpertParameters:(BOOL)shows {
    _showsExpertParameters = shows;
    [self build];
}
- (void)build {
    for (NSView *v in [self.subviews copy]) [v removeFromSuperview];
    CGFloat y = 0, width = self.frame.size.width;
    CFStringRef name = NULL;
    void *component = AudioComponentInstanceGetComponent(_audioUnit);
    if (_flags & AUViewTitleDisplayFlag && component && !AudioComponentCopyName(component, &name) && name) {
        [self addSubview:label((__bridge_transfer NSString *)name, NSMakeRect(8, y + 4, width - 16, ROW - 6))];
        y += ROW;
    }
    UInt32 size = 0;
    if (_flags & AUViewParametersDisplayFlag && !AudioUnitGetPropertyInfo(_audioUnit, PARAMETER_LIST, 0, 0, &size, NULL) && size) {
        NSMutableData *list = [NSMutableData dataWithLength:size];
        UInt32 *ids = list.mutableBytes;
        if (AudioUnitGetProperty(_audioUnit, PARAMETER_LIST, 0, 0, ids, &size)) size = 0;
        for (UInt32 i = 0; i < size / sizeof *ids; i++) y += [self addParameter:ids[i] at:y];
    }
    [self setFrameSize:NSMakeSize(width, MAX(y, ROW))];
}
- (CGFloat)addParameter:(UInt32)identifier at:(CGFloat)y {
    ParameterInfo info = {{0}};
    UInt32 size = sizeof info;
    if (AudioUnitGetProperty(_audioUnit, PARAMETER_INFO, 0, identifier, &info, &size)) return 0;
    NSString *name = info.flags & HAS_NAME && info.cf_name ? [(__bridge NSString *)info.cf_name copy] : @(info.name);
    if (info.flags & HAS_NAME && info.flags & RELEASE_NAME && info.cf_name) CFRelease(info.cf_name);
    if (info.flags & EXPERT && !_showsExpertParameters) return 0;
    float value = info.initial;
    AudioUnitGetParameter(_audioUnit, identifier, 0, 0, &value);
    CGFloat width = self.frame.size.width;
    NSRect middle = NSMakeRect(NAMES + 8, y + 2, width - NAMES - VALUES - 24, ROW - 4);
    [self addSubview:label(name, NSMakeRect(8, y + 4, NAMES, ROW - 6))];
    NSControl *control;
    if (info.unit == UNIT_BOOLEAN) {
        NSButton *box = [NSButton checkboxWithTitle:@"" target:self action:@selector(changed:)];
        box.state = value != 0 ? NSControlStateValueOn : NSControlStateValueOff;
        control = box;
    } else {
        NSSlider *slider = [[NSSlider alloc] initWithFrame:middle];
        slider.minValue = info.minimum;
        slider.maxValue = info.maximum;
        slider.doubleValue = value;
        slider.continuous = YES;
        slider.target = self;
        slider.action = @selector(changed:);
        control = slider;
        NSTextField *shown = label([NSString stringWithFormat:@"%g", value], NSMakeRect(width - VALUES - 8, y + 4, VALUES, ROW - 6));
        shown.tag = ~(NSInteger)identifier;
        [self addSubview:shown];
    }
    control.frame = middle;
    control.tag = (NSInteger)identifier;
    control.enabled = (info.flags & WRITABLE) != 0;
    [self addSubview:control];
    return ROW;
}
- (void)changed:(NSControl *)control {
    float value = [control isKindOfClass:[NSButton class]] ? ((NSButton *)control).state == NSControlStateValueOn : control.floatValue;
    AudioUnitSetParameter(_audioUnit, (UInt32)control.tag, 0, 0, value, 0);
    for (NSView *v in self.subviews)
        if (v.tag == ~control.tag) ((NSTextField *)v).stringValue = [NSString stringWithFormat:@"%g", value];
}
@end

/* Only a panner has one, and there is none among the units here. */
@implementation AUPannerView
+ (AUPannerView *)AUPannerViewWithAudioUnit:(AudioUnit)unit {
    Description d = {0};
    void *component = AudioComponentInstanceGetComponent(unit);
    if (!component || AudioComponentGetDescription(component, &d) || d.type != PANNER) return nil;
    AUPannerView *v = [[self alloc] initWithFrame:NSMakeRect(0, 0, 480, 300)];
    v->_audioUnit = unit;
    AUGenericView *parameters = [[AUGenericView alloc] initWithAudioUnit:unit];
    [v addSubview:parameters];
    [v setFrameSize:parameters.frame.size];
    return v;
}
@end
