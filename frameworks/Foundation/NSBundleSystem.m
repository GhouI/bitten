/* The bundles of macOS's own frameworks. Most of them have no folder here
 * (the loader has what is in them), yet programs look them up by identifier
 * or path to ask for a function they do not link against. */
#import <Foundation/Foundation.h>
#import "NSBundleSystem.h"

static NSString *const kRoot = @"/System/Library/Frameworks/";

/* Frameworks named com.apple.<their name>. */
static NSString *const kPlain =
    @"Accelerate AppKit ApplicationServices AVFAudio AVFoundation Carbon Cocoa CoreData CoreFoundation CoreGraphics CoreImage "
     "CoreLocation CoreMedia CoreServices CoreText CoreVideo CoreWLAN Foundation ImageIO JavaScriptCore LocalAuthentication Metal "
     "MetalKit QuartzCore Quartz ScriptingBridge SystemConfiguration UniformTypeIdentifiers UserNotifications VideoToolbox WebKit";

static NSDictionary<NSString *, NSString *> *paths_by_identifier(void) {
    static NSDictionary *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *d = [@{
            @"com.apple.HIToolbox" : @"Carbon.framework/Versions/A/Frameworks/HIToolbox.framework",
            @"com.apple.HIServices" : @"ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework",
            @"com.apple.LaunchServices" : @"CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework",
            @"com.apple.CoreServices.CarbonCore" : @"CoreServices.framework/Versions/A/Frameworks/CarbonCore.framework",
            @"com.apple.audio.CoreAudio" : @"CoreAudio.framework",
            @"com.apple.audio.toolbox.AudioToolbox" : @"AudioToolbox.framework",
            @"com.apple.audio.units.AudioUnit" : @"AudioUnit.framework",
            @"com.apple.audio.midi.CoreMIDI" : @"CoreMIDI.framework",
            @"com.apple.framework.IOKit" : @"IOKit.framework",
            @"com.apple.openal" : @"OpenAL.framework",
            @"com.apple.opengl" : @"OpenGL.framework",
            @"com.apple.security" : @"Security.framework",
        } mutableCopy];
        for (NSString *name in [kPlain componentsSeparatedByString:@" "])
            d[[@"com.apple." stringByAppendingString:name]] = [name stringByAppendingString:@".framework"];
        all = [d copy];
    });
    return all;
}

NSString *bn_system_framework_path(NSString *identifier) {
    NSString *tail = identifier ? paths_by_identifier()[identifier] : nil;
    return tail ? [kRoot stringByAppendingString:tail] : nil;
}

NSDictionary<NSString *, id> *bn_system_framework_info(NSString *path) {
    NSRange root = [path rangeOfString:kRoot]; /* bitten's own copies are in a folder of its choice */
    if (!root.length) return nil;
    NSString *identifier = [paths_by_identifier() allKeysForObject:[path substringFromIndex:NSMaxRange(root)]].firstObject;
    if (!identifier) return nil;
    NSString *name = path.lastPathComponent.stringByDeletingPathExtension;
    return @{@"CFBundleIdentifier" : identifier, @"CFBundleExecutable" : name, @"CFBundleName" : name,
             @"CFBundlePackageType" : @"FMWK", @"CFBundleInfoDictionaryVersion" : @"6.0"};
}
