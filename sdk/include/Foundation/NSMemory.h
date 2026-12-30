/* Compressed data, data that may be discarded, and memory by the page. */
#ifndef BITTEN_NSMEMORY_H
#define BITTEN_NSMEMORY_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, NSDataCompressionAlgorithm) {
    NSDataCompressionAlgorithmLZFSE, NSDataCompressionAlgorithmLZ4, NSDataCompressionAlgorithmLZMA, NSDataCompressionAlgorithmZlib
};
enum { NSCompressionFailedError = 5376, NSDecompressionFailedError = 5377 };
@interface NSData (NSDataCompression)
- (nullable instancetype)compressedDataUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error;
- (nullable instancetype)decompressedDataUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error;
@end
@interface NSMutableData (NSMutableDataCompression)
- (BOOL)compressUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error;
- (BOOL)decompressUsingAlgorithm:(NSDataCompressionAlgorithm)algorithm error:(NSError **)error;
@end

typedef void (^NSDataDeallocator)(void *bytes, NSUInteger length);
extern const NSDataDeallocator NSDataDeallocatorVM, NSDataDeallocatorUnmap, NSDataDeallocatorFree, NSDataDeallocatorNone;

@protocol NSDiscardableContent
- (BOOL)beginContentAccess;
- (void)endContentAccess;
- (void)discardContentIfPossible;
- (BOOL)isContentDiscarded;
@end
@interface NSObject (NSDiscardableContentProxy)
@property (readonly, retain) id autoContentAccessingProxy;
@end
/* Data that may go once nobody is using it. It starts in use. */
@interface NSPurgeableData : NSMutableData <NSDiscardableContent>
@end

NSUInteger NSPageSize(void);
NSUInteger NSLogPageSize(void);
NSUInteger NSRoundUpToMultipleOfPageSize(NSUInteger bytes);
NSUInteger NSRoundDownToMultipleOfPageSize(NSUInteger bytes);
void *NSAllocateMemoryPages(NSUInteger bytes);
void NSDeallocateMemoryPages(void *pointer, NSUInteger bytes);
void NSCopyMemoryPages(const void *source, void *destination, NSUInteger bytes);
NSUInteger NSRealMemoryAvailable(void);

#pragma clang assume_nonnull end
#endif
