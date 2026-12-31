// The frameworks for devices and helpers, on a machine that has none: what
// each says then, and the parts that are data.
#import <CoreAudioKit/CoreAudioKit.h>
#import <CoreBluetooth/CoreBluetooth.h>
#import <CoreHaptics/CoreHaptics.h>
#import <CryptoTokenKit/CryptoTokenKit.h>
#import <GameController/GameController.h>
#import <OpenDirectory/OpenDirectory.h>
#import <ServiceManagement/ServiceManagement.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
static void spin(BOOL (^done)(void)) {
    for (int i = 0; !done() && i < 400; i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    CHECK(done());
}

static void directory(void) {
    NSError *e = nil;
    ODNode *node = [ODNode nodeWithSession:[ODSession defaultSession] type:kODNodeTypeLocalNodes error:&e];
    CHECK([node.nodeName isEqual:@"/Local/Default"]);
    CHECK(![ODNode nodeWithSession:nil name:@"/LDAPv3/nowhere" error:&e] && [e.domain isEqual:ODFrameworkErrorDomain] && e.code == kODErrorNodeUnknownName);
    struct passwd *p = getpwuid(0);
    ODRecord *root = [node recordWithRecordType:kODRecordTypeUsers name:@(p->pw_name) attributes:nil error:&e];
    CHECK([root.recordName isEqual:@(p->pw_name)] && [[root valuesForAttribute:kODAttributeTypeUniqueID error:&e] isEqual:@[ @"0" ]]);
    CHECK([[root valuesForAttribute:kODAttributeTypeNFSHomeDirectory error:&e] isEqual:@[ @(p->pw_dir) ]]);
    CHECK(![root valuesForAttribute:@"dsAttrTypeStandard:Nothing" error:&e] && e.code == kODErrorRecordAttributeNotFound);
    NSString *guid = [root valuesForAttribute:kODAttributeTypeGUID error:&e][0];
    CHECK([[NSUUID alloc] initWithUUIDString:guid] && [kODAttributeTypeJPEGPhoto isEqual:@"dsAttrTypeStandard:JPEGPhoto"]);
    CHECK([[root recordDetailsForAttributes:nil error:&e] count] >= 9 && ![root valuesForAttribute:kODAttributeTypeEMailAddress error:&e]);
    CHECK(![root verifyPassword:@"x" error:&e] && e.code == kODErrorCredentialsMethodNotSupported);
    CHECK(![node recordWithRecordType:kODRecordTypeUsers name:@"no such user" attributes:nil error:&e]);
    ODQuery *q = [ODQuery queryWithNode:node forRecordTypes:kODRecordTypeUsers attribute:kODAttributeTypeRecordName matchType:kODMatchInsensitiveEqualTo
                            queryValues:@"ROOT" returnAttributes:kODAttributeTypeStandardOnly maximumResults:0 error:&e];
    NSArray *found = [q resultsAllowingPartial:NO error:&e];
    CHECK(found.count == 1 && [found[0] isEqual:root]);
    q = [ODQuery queryWithNode:node forRecordTypes:kODRecordTypeUsers attribute:nil matchType:kODMatchAny queryValues:nil returnAttributes:nil
                maximumResults:2 error:&e];
    CHECK([q resultsAllowingPartial:NO error:&e].count == 2);
}

@interface Radio : NSObject <CBCentralManagerDelegate, CBPeripheralManagerDelegate>
@property int told;
@end
@implementation Radio
- (void)centralManagerDidUpdateState:(CBCentralManager *)m { self.told += m.state == CBManagerStateUnsupported; }
- (void)peripheralManagerDidUpdateState:(CBPeripheralManager *)m { self.told += m.state == CBManagerStateUnsupported; }
@end
static void bluetooth(void) {
    Radio *r = [Radio new];
    CBCentralManager *central = [[CBCentralManager alloc] initWithDelegate:r queue:nil];
    CBPeripheralManager *peripheral = [[CBPeripheralManager alloc] initWithDelegate:r queue:dispatch_get_main_queue()];
    CHECK(central.state == CBManagerStateUnknown && !r.told);
    spin(^{ return (BOOL)(r.told == 2); });
    CHECK(!central.isScanning && !peripheral.isAdvertising && ![central retrieveConnectedPeripheralsWithServices:@[]].count);
    CBUUID *battery = [CBUUID UUIDWithString:@"180f"];
    CHECK([battery.UUIDString isEqual:@"180F"] && battery.data.length == 2);
    CHECK([battery isEqual:[CBUUID UUIDWithString:@"0000180F-0000-1000-8000-00805F9B34FB"]] && ![battery isEqual:[CBUUID UUIDWithString:@"180A"]]);
    BOOL raised = NO;
    @try { [CBUUID UUIDWithString:@"nonsense"]; } @catch (NSException *x) { raised = YES; }
    CHECK(raised);
}

static void controllers(void) {
    CHECK(!GCController.controllers.count && !GCController.current);
    __block BOOL over = NO;
    [GCController startWirelessControllerDiscoveryWithCompletionHandler:^{ over = YES; }];
    spin(^{ return over; });
    GCController *c = [GCController controllerWithExtendedGamepad];
    GCExtendedGamepad *pad = c.extendedGamepad;
    CHECK(c.isSnapshot && c.physicalInputProfile == pad && pad.controller == c && c.playerIndex == GCControllerPlayerIndexUnset);
    CHECK(pad.buttons[GCInputButtonA] == pad.buttonA && pad[GCInputLeftThumbstick] == pad.leftThumbstick && !pad.buttonHome);
    __block int pressed = 0, moved = 0, changed = 0;
    pad.buttonA.pressedChangedHandler = ^(GCControllerButtonInput *b, float value, BOOL is) { pressed += is ? 1 : 10; };
    pad.leftThumbstick.valueChangedHandler = ^(GCControllerDirectionPad *d, float x, float y) { moved += x == -0.5f && y == 1; };
    pad.valueChangedHandler = ^(GCExtendedGamepad *g, GCControllerElement *e) { changed++; };
    [pad.buttonA setValue:0.5];
    [pad.buttonA setValue:1];
    [pad.buttonA setValue:0];
    [pad.leftThumbstick setValueForXAxis:-0.5 yAxis:3];
    spin(^{ return (BOOL)(changed == 4); });
    CHECK(pressed == 11 && moved == 1 && pad.leftThumbstick.left.value == 0.5f && pad.leftThumbstick.up.isPressed && !pad.leftThumbstick.right.isPressed);
    CHECK([c capture].extendedGamepad.leftThumbstick.yAxis.value == 1);
    GCColor *color = [[GCColor alloc] initWithRed:1 green:0.5 blue:0];
    CHECK([color isEqual:[[GCColor alloc] initWithRed:1 green:0.5 blue:0]] && color.green == 0.5f);
}

static void haptics(void) {
    CHHapticEventParameter *strong = [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:0.75];
    CHHapticEvent *e = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous parameters:@[ strong ] relativeTime:1 duration:2];
    CHHapticPattern *p = [[CHHapticPattern alloc] initWithEvents:@[ e ] parameters:@[] error:NULL];
    CHECK(p.duration == 3);
    NSDictionary *d = [p exportDictionaryAndReturnError:NULL];
    CHECK([d[@"Pattern"][0][@"Event"][@"EventType"] isEqual:@"HapticContinuous"]);
    CHECK([[[[CHHapticPattern alloc] initWithDictionary:d error:NULL] exportDictionaryAndReturnError:NULL] isEqual:d]);
}

// Captions as nobody has set them: legible, and giving way to the content's own.
CGColorRef MACaptionAppearanceCopyForegroundColor(long, long *), MACaptionAppearanceCopyBackgroundColor(long, long *);
double MACaptionAppearanceGetRelativeCharacterSize(long, long *), MACaptionAppearanceGetWindowOpacity(long, long *);
CFTypeRef MACaptionAppearanceCopyFontDescriptorForStyle(long, long *, long);
static void captions(void) {
    long behavior = 7;
    CGColorRef front = MACaptionAppearanceCopyForegroundColor(1, &behavior), back = MACaptionAppearanceCopyBackgroundColor(1, NULL);
    CHECK(behavior == 1 && CGColorGetComponents(front)[0] == 1 && CGColorGetComponents(back)[0] == 0);
    CHECK(MACaptionAppearanceGetRelativeCharacterSize(1, NULL) == 1 && MACaptionAppearanceGetWindowOpacity(1, NULL) == 0);
    CFTypeRef font = MACaptionAppearanceCopyFontDescriptorForStyle(1, NULL, 0);
    CHECK(font);
    CFRelease(font);
    CGColorRelease(front);
    CGColorRelease(back);
}

void *AudioComponentFindNext(void *, const void *);
int AudioComponentInstanceNew(void *, AudioUnit *), AudioComponentInstanceDispose(AudioUnit);
static void unit_views(void) {
    const unsigned output[5] = {'auou', 'def ', 'appl', 0, 0};
    AudioUnit unit = NULL;
    void *component = AudioComponentFindNext(NULL, output);
    CHECK(component && !AudioComponentInstanceNew(component, &unit));
    AUGenericView *v = [[AUGenericView alloc] initWithAudioUnit:unit];
    CHECK(v.audioUnit == unit && v.subviews.count == 4 && ((NSTextField *)v.subviews[0]).stringValue.length && v.frame.size.height > 0);
    CHECK(![AUPannerView AUPannerViewWithAudioUnit:unit]);
    AudioComponentInstanceDispose(unit);
}

int main(void) {
    @autoreleasepool {
        directory();
        bluetooth();
        controllers();
        haptics();
        captions();
        unit_views();
        TKTokenWatcher *w = [[TKTokenWatcher alloc] initWithInsertionHandler:^(NSString *token) { CHECK(!"a token"); }];
        CHECK(w.tokenIDs.count == 0);
        NSError *error = nil;
        CHECK(SMAppService.mainAppService.status == SMAppServiceStatusNotRegistered);
        CHECK([SMAppService agentServiceWithPlistName:@"none.plist"].status == SMAppServiceStatusNotFound);
        CHECK(![SMAppService.mainAppService registerAndReturnError:&error] && error.code == 1);
        puts("devices: ok");
    }
    return 0;
}
