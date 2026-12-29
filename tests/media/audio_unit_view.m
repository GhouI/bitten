// The view for any audio unit has a slider for each parameter, which sets it.
#import <CoreAudioKit/CoreAudioKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef struct { uint32_t type, subtype, maker, flags, mask; } Description;
void *AudioComponentFindNext(void *, const Description *);
int AudioComponentInstanceNew(void *, AudioUnit *), AudioComponentInstanceDispose(AudioUnit);
int AudioUnitGetParameter(AudioUnit, uint32_t, uint32_t, uint32_t, float *);
enum { VOLUME = 14 };

int main(void) {
    @autoreleasepool {
        Description output = {'auou', 'def ', 'appl', 0, 0};
        AudioUnit unit = NULL;
        CHECK(!AudioComponentInstanceNew(AudioComponentFindNext(NULL, &output), &unit));
        AUGenericView *view = [[AUGenericView alloc] initWithAudioUnit:unit];
        NSUInteger at = [view.subviews indexOfObjectPassingTest:^(NSView *v, NSUInteger i, BOOL *stop) { return [v isKindOfClass:[NSSlider class]]; }];
        CHECK(view.audioUnit == unit && at != NSNotFound && view.subviews.count == 4);
        NSSlider *slider = (NSSlider *)view.subviews[at];
        NSTextField *name = (NSTextField *)view.subviews[at - 2], *value = (NSTextField *)view.subviews[at - 1];
        CHECK(((NSTextField *)view.subviews[0]).stringValue.length && at == 3); // the unit's own name first
        CHECK([name.stringValue isEqual:@"volume"] && value.floatValue == 1 && slider.floatValue == 1 && NSContainsRect(view.bounds, slider.frame));
        slider.floatValue = 0.25;
        [slider sendAction:slider.action to:slider.target];
        float volume = 0;
        CHECK(!AudioUnitGetParameter(unit, VOLUME, 0, 0, &volume) && volume == 0.25f && value.floatValue == 0.25f);
        CHECK([[AUGenericView alloc] initWithAudioUnit:unit displayFlags:AUViewTitleDisplayFlag].subviews.count == 1);
        AudioComponentInstanceDispose(unit);
        puts("audio unit view ok");
    }
    return 0;
}
