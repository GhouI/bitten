/* bitten SDK: ImageCaptureCore: looking for cameras and scanners. */
#ifndef BITTEN_IMAGECAPTURECORE_H
#define BITTEN_IMAGECAPTURECORE_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSUInteger, ICDeviceType) { ICDeviceTypeCamera = 1, ICDeviceTypeScanner = 2 };
typedef NS_OPTIONS(NSUInteger, ICDeviceTypeMask) { ICDeviceTypeMaskCamera = 1, ICDeviceTypeMaskScanner = 2 };
extern NSString *const ICDownloadsDirectoryURL, *const ICOverwrite, *const ICSaveAsFilename, *const ICSavedFilename, *const ICTransportTypeMassStorage;
extern NSString *const ICErrorDomain;
enum : NSInteger { ICReturnConnectionFailedToOpenDevice = -21344, ICReturnDownloadFailed = -9934 };

@class ICDevice, ICDeviceBrowser, ICCameraDevice, ICCameraFile;
@protocol ICDeviceBrowserDelegate <NSObject>
- (void)deviceBrowser:(ICDeviceBrowser *)browser didAddDevice:(ICDevice *)device moreComing:(BOOL)moreComing;
- (void)deviceBrowser:(ICDeviceBrowser *)browser didRemoveDevice:(ICDevice *)device moreGoing:(BOOL)moreGoing;
@optional
- (void)deviceBrowserDidEnumerateLocalDevices:(ICDeviceBrowser *)browser;
@end
@interface ICDeviceBrowser : NSObject
@property (nullable, assign) id<ICDeviceBrowserDelegate> delegate;
@property (readonly, getter=isBrowsing) BOOL browsing;
@property (readonly, getter=isSuspended) BOOL suspended;
@property ICDeviceTypeMask browsedDeviceTypeMask;
@property (nullable, readonly) NSArray<ICDevice *> *devices;
@property (nullable, readonly) ICDevice *preferredDevice;
- (void)start;
- (void)stop;
@end

@protocol ICDeviceDelegate <NSObject>
- (void)device:(ICDevice *)device didOpenSessionWithError:(nullable NSError *)error;
- (void)device:(ICDevice *)device didCloseSessionWithError:(nullable NSError *)error;
- (void)didRemoveDevice:(ICDevice *)device;
@end
@interface ICDevice : NSObject
@property (nullable, assign) id<ICDeviceDelegate> delegate;
@property (readonly) ICDeviceType type;
@property (nullable, readonly, copy) NSString *name, *transportType, *UUIDString;
@property (readonly) BOOL hasOpenSession;
- (void)requestOpenSession;
- (void)requestCloseSession;
@end
@interface ICCameraDevice : ICDevice
@property (nullable, readonly) NSArray *contents, *mediaFiles;
@property (readonly) NSUInteger contentCatalogPercentCompleted;
- (void)requestDownloadFile:(ICCameraFile *)file options:(nullable NSDictionary *)options downloadDelegate:(id)delegate
        didDownloadSelector:(SEL)selector contextInfo:(nullable void *)context;
@end
@interface ICCameraItem : NSObject
@property (nullable, readonly) ICCameraDevice *device;
@property (nullable, readonly) NSString *name, *UTI;
@end
@interface ICCameraFile : ICCameraItem
@property (readonly) off_t fileSize;
@end

#pragma clang assume_nonnull end
#endif
