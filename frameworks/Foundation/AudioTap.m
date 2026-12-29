/* CATapDescription, CoreAudio's one class: which processes' sound a tap is to
 * carry, and how. It is a record; AudioHardwareCreateProcessTap reads it
 * (src/frameworks/coreaudio/ducking.c). */
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, CATapMuteBehavior) { CATapUnmuted, CATapMuted, CATapMutedWhenTapped };

@interface CATapDescription : NSObject
@property (copy) NSString *name;
@property (copy) NSUUID *UUID;
@property (copy) NSArray<NSNumber *> *processes; /* their audio objects */
@property (getter=isMono) BOOL mono;
@property (getter=isExclusive) BOOL exclusive; /* all processes except those */
@property (getter=isMixdown) BOOL mixdown;
@property (getter=isPrivate, setter=setPrivate:) BOOL privateTap;
@property CATapMuteBehavior muteBehavior;
@property (copy) NSString *deviceUID;
@property (copy) NSNumber *stream;
@end
@implementation CATapDescription
- (instancetype)init {
    if ((self = [super init])) {
        _name = @"";
        _UUID = [NSUUID UUID];
        _processes = @[];
    }
    return self;
}
- (instancetype)_initWithProcesses:(NSArray *)processes exclusive:(BOOL)exclusive mono:(BOOL)mono {
    if ((self = [self init])) {
        _processes = [processes copy];
        _exclusive = exclusive;
        _mono = mono;
        _mixdown = YES;
    }
    return self;
}
- (instancetype)initStereoMixdownOfProcesses:(NSArray *)processes { return [self _initWithProcesses:processes exclusive:NO mono:NO]; }
- (instancetype)initMonoMixdownOfProcesses:(NSArray *)processes { return [self _initWithProcesses:processes exclusive:NO mono:YES]; }
- (instancetype)initStereoGlobalTapButExcludeProcesses:(NSArray *)processes { return [self _initWithProcesses:processes exclusive:YES mono:NO]; }
- (instancetype)initMonoGlobalTapButExcludeProcesses:(NSArray *)processes { return [self _initWithProcesses:processes exclusive:YES mono:YES]; }
- (instancetype)initWithProcesses:(NSArray *)processes andDeviceUID:(NSString *)device withStream:(NSInteger)stream {
    if ((self = [self init])) {
        _processes = [processes copy];
        _deviceUID = [device copy];
        _stream = @(stream);
    }
    return self;
}
- (instancetype)initExcludingProcesses:(NSArray *)processes andDeviceUID:(NSString *)device withStream:(NSInteger)stream {
    if ((self = [self initWithProcesses:processes andDeviceUID:device withStream:stream])) _exclusive = YES;
    return self;
}
@end
