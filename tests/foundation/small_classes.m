// Items passed between programs, undo's own information, secure transformers,
// measurements, a queue's progress, who called over XPC, identifiers in order.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)
#include <math.h>
#include <unistd.h>

@interface NSValueTransformer : NSObject
+ (NSValueTransformer *)valueTransformerForName:(NSString *)name;
+ (Class)transformedValueClass;
- (id)transformedValue:(id)value;
- (id)reverseTransformedValue:(id)value;
@end
@interface NSSecureUnarchiveFromDataTransformer : NSValueTransformer
@property (class, readonly, copy) NSArray<Class> *allowedTopLevelClasses;
@end
@interface LocaleTransformer : NSSecureUnarchiveFromDataTransformer
@end
@implementation LocaleTransformer
+ (Class)transformedValueClass { return [NSLocale class]; }
@end
@interface NSMeasurement : NSObject
@property (readonly) double doubleValue;
@property (readonly, copy) id unit;
- (instancetype)initWithDoubleValue:(double)value unit:(id)unit;
- (BOOL)canBeConvertedToUnit:(id)unit;
- (NSMeasurement *)measurementByConvertingToUnit:(id)unit;
- (NSMeasurement *)measurementByAddingMeasurement:(NSMeasurement *)other;
- (NSMeasurement *)measurementBySubtractingMeasurement:(NSMeasurement *)other;
@end
@interface NSObject (Units)
+ (id)kilometers;
+ (id)meters;
+ (id)poundsMass;
+ (id)celsius;
+ (id)fahrenheit;
- (instancetype)initWithSymbol:(NSString *)symbol;
- (instancetype)initWithCoefficient:(double)coefficient;
- (double)baseUnitValueFromValue:(double)value;
@end
typedef struct { unsigned int val[8]; } token_t;
@interface NSXPCConnection (Caller)
@property (readonly) token_t auditToken;
@end
@protocol Service
- (void)work:(id)thing;
@end
@interface Host : NSObject <NSXPCListenerDelegate, Service>
@property NSXPCConnection *seen;
@end
@implementation Host
- (BOOL)listener:(NSXPCListener *)l shouldAcceptNewConnection:(NSXPCConnection *)c {
    c.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(Service)];
    c.exportedObject = self;
    self.seen = c;
    [c resume];
    return YES;
}
- (void)work:(id)thing {}
@end

int main(void) {
    @autoreleasepool {
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
#define WAIT() CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0)
        // an item is loaded as what the handler asks for
        NSItemProvider *p = [[NSItemProvider alloc] initWithItem:@"https://example.com/a" typeIdentifier:@"public.url"];
        __block id got = nil;
        __block NSError *failed = nil;
        [p loadItemForTypeIdentifier:@"public.url" options:nil completionHandler:^(NSString *text, NSError *e) { got = text; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, @"https://example.com/a");
        [p loadItemForTypeIdentifier:@"public.url" options:nil completionHandler:^(NSURL *url, NSError *e) { got = url; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, [NSURL URLWithString:@"https://example.com/a"]);
        [p loadItemForTypeIdentifier:@"public.url" options:nil completionHandler:^(NSData *data, NSError *e) { got = data; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, [@"https://example.com/a" dataUsingEncoding:NSUTF8StringEncoding]);
        [p loadItemForTypeIdentifier:@"public.url" options:nil completionHandler:^(id any, NSError *e) { got = any; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, @"https://example.com/a");
        [p loadItemForTypeIdentifier:@"public.url" options:nil
                   completionHandler:^(NSDictionary *d, NSError *e) { got = d; failed = e; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, nil);
        SAME(failed.domain, NSItemProviderErrorDomain);
        CHECK(failed.code == NSItemProviderUnavailableCoercionError);
        [p loadItemForTypeIdentifier:@"public.png" options:nil
                   completionHandler:^(id d, NSError *e) { failed = e; dispatch_semaphore_signal(done); }];
        WAIT();
        CHECK(failed.code == NSItemProviderItemUnavailableError);
        // one made when it is asked for, told the class and the options
        __block Class asked = nil;
        __block id size = nil;
        p = [NSItemProvider new];
        [p registerItemForTypeIdentifier:@"public.data" loadHandler:^(NSItemProviderCompletionHandler give, Class wanted, NSDictionary *options) {
            asked = wanted;
            size = options[NSItemProviderPreferredImageSizeKey];
            give([NSData dataWithBytes:"x" length:1], nil);
        }];
        [p loadItemForTypeIdentifier:@"public.data" options:@{NSItemProviderPreferredImageSizeKey : @3}
                   completionHandler:^(NSString *s, NSError *e) { got = s; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, @"x");
        CHECK(asked == [NSString class]);
        SAME(size, @3);
        [p loadDataRepresentationForTypeIdentifier:@"public.data" completionHandler:^(NSData *d, NSError *e) { got = d; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, [NSData dataWithBytes:"x" length:1]);
        [p registerFileRepresentationForTypeIdentifier:@"com.example.open" fileOptions:NSItemProviderFileOptionOpenInPlace
                                            visibility:NSItemProviderRepresentationVisibilityAll
                                           loadHandler:^NSProgress *(void (^give)(NSURL *, BOOL, NSError *)) {
                                               give([NSURL fileURLWithPath:@"/tmp"], NO, nil);
                                               return nil;
                                           }];
        SAME([p registeredTypeIdentifiersWithFileOptions:0], @[ @"public.data", @"com.example.open" ]);
        SAME([p registeredTypeIdentifiersWithFileOptions:NSItemProviderFileOptionOpenInPlace], @[ @"com.example.open" ]);
        __block BOOL inPlace = NO;
        [p loadInPlaceFileRepresentationForTypeIdentifier:@"com.example.open" completionHandler:^(NSURL *u, BOOL there, NSError *e) {
            inPlace = there;
            dispatch_semaphore_signal(done);
        }];
        WAIT();
        CHECK(inPlace);
        [p loadPreviewImageWithOptions:@{} completionHandler:^(id image, NSError *e) { failed = e; dispatch_semaphore_signal(done); }];
        WAIT();
        CHECK(failed.code == NSItemProviderItemUnavailableError);
        p.previewImageHandler = ^(NSItemProviderCompletionHandler give, Class wanted, NSDictionary *options) { give([NSData data], nil); };
        [p loadPreviewImageWithOptions:@{} completionHandler:^(NSData *image, NSError *e) { got = image; dispatch_semaphore_signal(done); }];
        WAIT();
        SAME(got, [NSData data]);

        NSExtensionItem *item = [NSExtensionItem new];
        item.attributedTitle = [[NSAttributedString alloc] initWithString:@"T"];
        item.attachments = @[ p ];
        SAME(item.userInfo[NSExtensionItemAttributedTitleKey], [[NSAttributedString alloc] initWithString:@"T"]);
        SAME([item copy] == item ? nil : [[item copy] attachments], @[ p ]);
        item.userInfo = @{@"k" : @1};
        SAME(item.attributedTitle, nil); // the dictionary set later holds

        // undo
        NSUndoManager *undo = [NSUndoManager new];
        undo.groupsByEvent = NO;
        NSMutableArray *list = [NSMutableArray array];
        for (int i = 0; i < 2; i++) {
            [undo beginUndoGrouping];
            [undo registerUndoWithTarget:list selector:@selector(addObject:) object:@(i)];
            [undo setActionName:@"Typing"];
            [undo setActionUserInfoValue:@(i) forKey:@"n"];
            [undo endUndoGrouping];
        }
        CHECK(undo.undoCount == 2 && undo.redoCount == 0 && !undo.undoActionIsDiscardable);
        [undo setActionIsDiscardable:YES];
        CHECK(undo.undoActionIsDiscardable);
        SAME([undo undoActionUserInfoValueForKey:@"n"], @1);
        SAME([undo redoActionUserInfoValueForKey:@"n"], nil);
        SAME([undo undoMenuTitleForUndoActionName:@"Cut"], @"Undo Cut");
        SAME([undo redoMenuTitleForUndoActionName:@""], @"Redo");
        [undo undo];
        SAME(list, @[ @1 ]);
        CHECK(undo.undoCount == 1);
        SAME([undo undoActionUserInfoValueForKey:@"n"], @0);

        // only listed classes come out
        NSValueTransformer *t = [NSValueTransformer valueTransformerForName:@"NSSecureUnarchiveFromData"];
        NSData *plain = [NSKeyedArchiver archivedDataWithRootObject:@[ @"a", @1 ] requiringSecureCoding:YES error:NULL];
        SAME([t transformedValue:plain], @[ @"a", @1 ]);
        SAME([t transformedValue:[t reverseTransformedValue:@{@"k" : @2}]], @{@"k" : @2});
        NSLocale *fr = [NSLocale localeWithLocaleIdentifier:@"fr_FR"];
        NSData *locale = [NSKeyedArchiver archivedDataWithRootObject:fr requiringSecureCoding:YES error:NULL];
        SAME([t transformedValue:locale], nil);
        RAISES(NSInvalidArgumentException, [t reverseTransformedValue:fr]);
        t = [NSValueTransformer valueTransformerForName:@"LocaleTransformer"];
        SAME([[t transformedValue:locale] localeIdentifier], @"fr_FR");
        RAISES(NSInvalidArgumentException, [t reverseTransformedValue:@"text"]);

        // measurements
        Class length = NSClassFromString(@"NSUnitLength"), temperature = NSClassFromString(@"NSUnitTemperature");
        NSMeasurement *km = [[NSMeasurement alloc] initWithDoubleValue:1.5 unit:[length kilometers]];
        NSMeasurement *m = [km measurementByConvertingToUnit:[length meters]];
        CHECK(m.doubleValue == 1500 && [m.unit isEqual:[length meters]]);
        NSMeasurement *hundred = [[NSMeasurement alloc] initWithDoubleValue:100 unit:[length meters]];
        CHECK([km measurementByAddingMeasurement:hundred].doubleValue == 1.6);
        CHECK([hundred measurementBySubtractingMeasurement:km].doubleValue == -1400);
        CHECK([km canBeConvertedToUnit:[length meters]] && ![km canBeConvertedToUnit:[temperature celsius]]);
        RAISES(NSInvalidArgumentException, [km measurementByConvertingToUnit:[temperature celsius]]);
        CHECK(fabs([[[NSMeasurement alloc] initWithDoubleValue:100 unit:[temperature celsius]]
                       measurementByConvertingToUnit:[temperature fahrenheit]].doubleValue - 212) < 0.001);
        CHECK(![km canBeConvertedToUnit:[[NSClassFromString(@"NSUnit") alloc] initWithSymbol:@"apples"]]);
        SAME([[NSClassFromString(@"NSUnitMass") poundsMass] valueForKey:@"symbol"], @"lb");
        CHECK([[[NSClassFromString(@"NSUnitConverterLinear") alloc] initWithCoefficient:3] baseUnitValueFromValue:2] == 6);

        // a queue's progress counts once it has a total
        NSOperationQueue *queue = [NSOperationQueue new];
        [queue addOperationWithBlock:^{}];
        [queue waitUntilAllOperationsAreFinished];
        CHECK(queue.progress.completedUnitCount == 0);
        queue.progress.totalUnitCount = 4;
        for (int i = 0; i < 2; i++) [queue addOperationWithBlock:^{}];
        [queue waitUntilAllOperationsAreFinished];
        CHECK(queue.progress.completedUnitCount == 2 && queue.progress.fractionCompleted == 0.5);

        // XPC: what an argument is, and who called
        NSXPCInterface *i = [NSXPCInterface interfaceWithProtocol:@protocol(Service)];
        const struct _xpc_type_s *kind = (const struct _xpc_type_s *)&failures;
        CHECK(![i XPCTypeForSelector:@selector(work:) argumentIndex:0 ofReply:NO]);
        [i setXPCType:kind forSelector:@selector(work:) argumentIndex:0 ofReply:NO];
        CHECK([i XPCTypeForSelector:@selector(work:) argumentIndex:0 ofReply:NO] == kind);
        CHECK(![i XPCTypeForSelector:@selector(work:) argumentIndex:0 ofReply:YES]);
        NSXPCListener *listener = [NSXPCListener anonymousListener];
        Host *host = [Host new];
        listener.delegate = host;
        [listener resume];
        NSXPCConnection *c = [[NSXPCConnection alloc] initWithListenerEndpoint:listener.endpoint];
        CHECK(c.auditToken.val[5] == 0);
        c.remoteObjectInterface = i;
        [c resume];
        [[c remoteObjectProxy] work:@"x"];
        for (int tries = 0; !host.seen && tries < 500; tries++) usleep(10000);
        token_t token = host.seen.auditToken;
        CHECK(token.val[1] == geteuid() && token.val[2] == getegid() && token.val[5] == (unsigned)getpid());
        [c invalidate];

        NSUUID *a = [[NSUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-0000000000FF"];
        NSUUID *b = [[NSUUID alloc] initWithUUIDString:@"01000000-0000-0000-0000-000000000000"];
        CHECK([a compare:b] == NSOrderedAscending && [b compare:a] == NSOrderedDescending && [a compare:[a copy]] == NSOrderedSame);
        if (!failures) printf("small_classes ok\n");
    }
    return failures != 0;
}
