/* ImageCaptureCore with no camera or scanner: a browser looks, and is done
 * looking. A device object can only be one that a program made for itself,
 * so nothing can be opened or fetched. */
#import <ImageCaptureCore/ImageCaptureCore.h>
#include <objc/message.h>

NSString *const ICDownloadsDirectoryURL = @"ICDownloadsDirectoryURL", *const ICOverwrite = @"ICOverwrite", *const ICSaveAsFilename = @"ICSaveAsFilename",
               *const ICSavedFilename = @"ICSavedFilename", *const ICTransportTypeMassStorage = @"ICTransportTypeMassStorage";
NSString *const ICErrorDomain = @"com.apple.ImageCaptureCore";
static NSError *failure(NSInteger code) { return [NSError errorWithDomain:ICErrorDomain code:code userInfo:nil]; }

@implementation ICDeviceBrowser
- (instancetype)init {
    if ((self = [super init])) _browsedDeviceTypeMask = ICDeviceTypeMaskCamera;
    return self;
}
- (BOOL)isSuspended { return NO; }
- (NSArray<ICDevice *> *)devices { return @[]; }
- (ICDevice *)preferredDevice { return nil; }
- (void)start {
    if (_browsing) return;
    _browsing = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_browsing && [self.delegate respondsToSelector:@selector(deviceBrowserDidEnumerateLocalDevices:)])
            [self.delegate deviceBrowserDidEnumerateLocalDevices:self];
    });
}
- (void)stop { _browsing = NO; }
@end

@implementation ICDevice
- (ICDeviceType)type { return ICDeviceTypeCamera; }
- (NSString *)name { return nil; }
- (NSString *)transportType { return nil; }
- (NSString *)UUIDString { return nil; }
- (BOOL)hasOpenSession { return NO; }
- (void)requestOpenSession {
    dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate device:self didOpenSessionWithError:failure(ICReturnConnectionFailedToOpenDevice)]; });
}
- (void)requestCloseSession {
    dispatch_async(dispatch_get_main_queue(), ^{ [self.delegate device:self didCloseSessionWithError:nil]; });
}
@end
@implementation ICCameraDevice
- (NSArray *)contents { return @[]; }
- (NSArray *)mediaFiles { return @[]; }
- (NSUInteger)contentCatalogPercentCompleted { return 0; }
/* didDownloadFile:error:options:contextInfo: */
- (void)requestDownloadFile:(ICCameraFile *)file options:(NSDictionary *)options downloadDelegate:(id)delegate
        didDownloadSelector:(SEL)selector contextInfo:(void *)context {
    dispatch_async(dispatch_get_main_queue(), ^{
        ((void (*)(id, SEL, id, id, id, void *))objc_msgSend)(delegate, selector, file, failure(ICReturnDownloadFailed), options ?: @{}, context);
    });
}
@end
@implementation ICCameraItem
- (ICCameraDevice *)device { return nil; }
- (NSString *)name { return nil; }
- (NSString *)UTI { return nil; }
@end
@implementation ICCameraFile
- (off_t)fileSize { return 0; }
@end
