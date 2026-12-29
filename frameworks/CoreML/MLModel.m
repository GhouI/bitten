/* CoreML's models. Nothing here can run one, so loading and compiling fail
 * and say so; the devices are what a model could be run on, which is the
 * processor alone. */
#import <CoreML/CoreML.h>

NSErrorDomain const MLModelErrorDomain = @"com.apple.CoreML";

static NSError *unreadable(NSURL *url) {
    BOOL there = url.path && [NSFileManager.defaultManager fileExistsAtPath:url.path];
    NSString *why = there ? @"Models cannot be run on this system." : [NSString stringWithFormat:@"%@ does not exist.", url.path];
    return [NSError errorWithDomain:MLModelErrorDomain code:there ? MLModelErrorGeneric : MLModelErrorIO userInfo:@{NSLocalizedDescriptionKey : why}];
}
static dispatch_queue_t background(void) { return dispatch_get_global_queue(0, 0); }

@implementation MLModelConfiguration
- (instancetype)init {
    if ((self = [super init])) _computeUnits = MLComputeUnitsAll;
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    MLModelConfiguration *c = [MLModelConfiguration new];
    c.computeUnits = _computeUnits;
    c.modelDisplayName = _modelDisplayName;
    c.functionName = _functionName;
    c.allowLowPrecisionAccumulationOnGPU = _allowLowPrecisionAccumulationOnGPU;
    c.preferredMetalDevice = _preferredMetalDevice;
    c.parameters = _parameters;
    return c;
}
@end
@implementation MLPredictionOptions
- (instancetype)init {
    if ((self = [super init])) _outputBackings = @{};
    return self;
}
@end
@implementation MLModel
+ (instancetype)modelWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    return [self modelWithContentsOfURL:url configuration:[MLModelConfiguration new] error:error];
}
+ (instancetype)modelWithContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)c error:(NSError **)error {
    if (error) *error = unreadable(url);
    return nil;
}
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)c completionHandler:(void (^)(MLModel *, NSError *))handler {
    dispatch_async(background(), ^{ handler(nil, unreadable(url)); });
}
+ (NSURL *)compileModelAtURL:(NSURL *)url error:(NSError **)error {
    if (error) *error = unreadable(url);
    return nil;
}
+ (void)compileModelAtURL:(NSURL *)url completionHandler:(void (^)(NSURL *, NSError *))handler {
    dispatch_async(background(), ^{ handler(nil, unreadable(url)); });
}
+ (NSArray *)availableComputeDevices { return @[ [MLCPUComputeDevice new] ]; }
@end
@implementation MLComputePlan
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)c completionHandler:(void (^)(MLComputePlan *, NSError *))handler {
    dispatch_async(background(), ^{ handler(nil, unreadable(url)); });
}
@end
@implementation MLCPUComputeDevice
@end
@implementation MLGPUComputeDevice
@end
@implementation MLNeuralEngineComputeDevice
- (NSInteger)totalCoreCount { return 0; }
@end
