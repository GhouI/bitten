// QuickLookThumbnailing: an image's thumbnail keeps its shape and fits what
// was asked, other files have an icon only, and failures say why.
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static QLThumbnailRepresentation *best(NSURL *url, CGSize size, CGFloat scale, NSUInteger types, BOOL cancel, NSError **error) {
    QLThumbnailGenerationRequest *request = [[QLThumbnailGenerationRequest alloc] initWithFileAtURL:url size:size scale:scale representationTypes:types];
    if (cancel) [QLThumbnailGenerator.sharedGenerator cancelRequest:request];
    __block QLThumbnailRepresentation *made = nil;
    __block NSError *why = nil;
    __block BOOL done = NO;
    [QLThumbnailGenerator.sharedGenerator generateBestRepresentationForRequest:request completionHandler:^(QLThumbnailRepresentation *r, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            made = r;
            why = e;
            done = YES;
        });
    }];
    for (int i = 0; i < 1000 && !done; i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    CHECK(done && !made == !!why);
    if (error) *error = why;
    return made;
}

int main(void) {
    @autoreleasepool {
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *picture = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"wide.png"]];
        NSURL *text = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"note.txt"]];
        NSURL *saved = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"small.png"]];
        [@"words" writeToURL:text atomically:YES encoding:NSUTF8StringEncoding error:nil];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, 200, 100, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
        CGContextSetRGBFillColor(context, 1, 0, 0, 1);
        CGContextFillRect(context, CGRectMake(0, 0, 200, 100));
        CGImageRef image = CGBitmapContextCreateImage(context);
        [[[[NSBitmapImageRep alloc] initWithCGImage:image] representationUsingType:4 properties:@{}] writeToURL:picture atomically:YES];

        enum { Icon = 1, Low = 2, Full = 4 };
        NSError *error = nil;
        QLThumbnailRepresentation *made = best(picture, CGSizeMake(40, 40), 2, QLThumbnailGenerationRequestRepresentationTypeAll, NO, &error);
        CHECK(made.type == QLThumbnailRepresentationTypeThumbnail && CGImageGetWidth(made.CGImage) == 80 && CGImageGetHeight(made.CGImage) == 40);
        CHECK(made.NSImage.size.width == 40 && made.NSImage.size.height == 20);
        made = best(picture, CGSizeMake(2000, 2000), 1, Low, NO, &error);
        CHECK(made.type == QLThumbnailRepresentationTypeLowQualityThumbnail && CGImageGetWidth(made.CGImage) == 200);

        made = best(text, CGSizeMake(32, 32), 1, Icon | Full, NO, &error);
        CHECK(made && made.type == QLThumbnailRepresentationTypeIcon && made.CGImage);
        CHECK(!best(text, CGSizeMake(32, 32), 1, Low, NO, &error) && [error.domain isEqualToString:QLThumbnailErrorDomain] &&
              error.code == QLThumbnailErrorGenerationFailed);
        CHECK(!best([NSURL fileURLWithPath:@"/nowhere.png"], CGSizeMake(32, 32), 1, Icon, NO, &error) && error.code == QLThumbnailErrorRequestInvalid);
        CHECK(!best(picture, CGSizeMake(32, 32), 1, Full, YES, &error) && error.code == QLThumbnailErrorRequestCancelled);

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block int updates = 0;
        QLThumbnailGenerationRequest *request = [[QLThumbnailGenerationRequest alloc] initWithFileAtURL:picture size:CGSizeMake(20, 20) scale:1 representationTypes:Low | Full];
        [QLThumbnailGenerator.sharedGenerator generateRepresentationsForRequest:request updateHandler:^(QLThumbnailRepresentation *r, QLThumbnailRepresentationType type, NSError *e) {
            if (r && !e && r.type == type && type == ++updates && type == QLThumbnailRepresentationTypeThumbnail) dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)));
        [QLThumbnailGenerator.sharedGenerator saveBestRepresentationForRequest:request toFileAtURL:saved withContentType:@"public.png" completionHandler:^(NSError *e) {
            if (!e) dispatch_semaphore_signal(done);
        }];
        CHECK(!dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)));
        CHECK([[NSImage alloc] initWithContentsOfURL:saved].size.width == 20);
        [NSFileManager.defaultManager removeItemAtPath:folder error:nil];
        puts("thumbnails: ok");
    }
    return 0;
}
