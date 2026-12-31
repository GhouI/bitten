/* Tracks, and reading and writing them. What can be written is linear PCM in
 * WAVE files and AAC-LC in .m4a and .mp4 files, encoded or as it is appended;
 * there are no video codecs. */
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NSString *AVFileType NS_TYPED_ENUM;
extern AVFileType const AVFileTypeQuickTimeMovie, AVFileTypeMPEG4, AVFileTypeAppleM4V, AVFileTypeAppleM4A, AVFileType3GPP, AVFileTypeCoreAudioFormat,
    AVFileTypeWAVE, AVFileTypeAIFF, AVFileTypeAIFC, AVFileTypeMPEGLayer3;
extern NSString *const AVMediaCharacteristicVisual, *const AVMediaCharacteristicAudible, *const AVMediaCharacteristicLegible;
extern NSString *const AVVideoCompressionPropertiesKey, *const AVVideoAverageBitRateKey, *const AVVideoQualityKey,
    *const AVVideoMaxKeyFrameIntervalKey, *const AVVideoProfileLevelKey;
enum { AVErrorDiskFull = -11807, AVErrorFileAlreadyExists = -11823, AVErrorEncoderNotFound = -11834, AVErrorOperationNotAllowed = -11862 };

typedef NSString *AVMediaCharacteristic NS_TYPED_ENUM;
typedef NS_ENUM(NSInteger, AVKeyValueStatus) {
    AVKeyValueStatusUnknown, AVKeyValueStatusLoading, AVKeyValueStatusLoaded, AVKeyValueStatusFailed,
    AVKeyValueStatusCancelled,
};
/* Things whose properties may have to be read from a file first. */
@protocol AVAsynchronousKeyValueLoading
- (AVKeyValueStatus)statusOfValueForKey:(NSString *)key error:(NSError *_Nullable *_Nullable)error NS_SWIFT_NOTHROW;
- (void)loadValuesAsynchronouslyForKeys:(NSArray<NSString *> *)keys
                      completionHandler:(nullable void (^)(void))handler;
@end

@class AVAsset, AVMetadataItem;
@interface AVAssetTrack : NSObject <NSCopying, AVAsynchronousKeyValueLoading>
@property (nullable, readonly, weak) AVAsset *asset;
@property (readonly) int32_t trackID;
@property (readonly) NSString *mediaType;
@property (readonly) NSArray *formatDescriptions;
@property (readonly, getter=isPlayable) BOOL playable;
@property (readonly, getter=isDecodable) BOOL decodable;
@property (readonly, getter=isEnabled) BOOL enabled;
@property (readonly, getter=isSelfContained) BOOL selfContained;
@property (readonly) long long totalSampleDataLength;
@property (readonly) CMTimeRange timeRange;
@property (readonly) int32_t naturalTimeScale;
@property (readonly) float estimatedDataRate, preferredVolume, nominalFrameRate;
@property (readonly) CGSize naturalSize;
@property (readonly) CGAffineTransform preferredTransform;
@property (nullable, readonly) NSString *languageCode, *extendedLanguageTag;
@property (readonly) NSArray<AVMetadataItem *> *commonMetadata, *metadata;
- (BOOL)hasMediaCharacteristic:(NSString *)characteristic;
@end

typedef NS_ENUM(NSInteger, AVAssetReaderStatus) {
    AVAssetReaderStatusUnknown, AVAssetReaderStatusReading, AVAssetReaderStatusCompleted, AVAssetReaderStatusFailed, AVAssetReaderStatusCancelled,
};
@interface AVAssetReaderOutput : NSObject
@property (readonly) NSString *mediaType;
@property BOOL alwaysCopiesSampleData;
- (nullable CMSampleBufferRef)copyNextSampleBuffer CF_RETURNS_RETAINED;
@end
@interface AVAssetReaderTrackOutput : AVAssetReaderOutput
+ (instancetype)assetReaderTrackOutputWithTrack:(AVAssetTrack *)track outputSettings:(nullable NSDictionary<NSString *, id> *)settings;
- (instancetype)initWithTrack:(AVAssetTrack *)track outputSettings:(nullable NSDictionary<NSString *, id> *)settings;
@property (readonly) AVAssetTrack *track;
@property (nullable, readonly) NSDictionary<NSString *, id> *outputSettings;
@end
@interface AVAssetReader : NSObject
+ (nullable instancetype)assetReaderWithAsset:(AVAsset *)asset error:(NSError *_Nullable *_Nullable)error;
- (nullable instancetype)initWithAsset:(AVAsset *)asset error:(NSError *_Nullable *_Nullable)error;
@property (readonly) AVAsset *asset;
@property (readonly) AVAssetReaderStatus status;
@property (nullable, readonly) NSError *error;
@property CMTimeRange timeRange;
@property (readonly) NSArray<AVAssetReaderOutput *> *outputs;
- (BOOL)canAddOutput:(AVAssetReaderOutput *)output;
- (void)addOutput:(AVAssetReaderOutput *)output;
- (BOOL)startReading;
- (void)cancelReading;
@end

typedef NS_ENUM(NSInteger, AVAssetWriterStatus) {
    AVAssetWriterStatusUnknown, AVAssetWriterStatusWriting, AVAssetWriterStatusCompleted, AVAssetWriterStatusFailed, AVAssetWriterStatusCancelled,
};
@interface AVAssetWriterInput : NSObject
+ (instancetype)assetWriterInputWithMediaType:(NSString *)type outputSettings:(nullable NSDictionary<NSString *, id> *)settings;
- (instancetype)initWithMediaType:(NSString *)type outputSettings:(nullable NSDictionary<NSString *, id> *)settings;
- (instancetype)initWithMediaType:(NSString *)type outputSettings:(nullable NSDictionary<NSString *, id> *)settings
                 sourceFormatHint:(nullable CMFormatDescriptionRef)hint;
@property (readonly) NSString *mediaType;
@property (nullable, readonly) NSDictionary<NSString *, id> *outputSettings;
@property (nullable, readonly) CMFormatDescriptionRef sourceFormatHint;
@property (copy) NSArray<AVMetadataItem *> *metadata;
@property BOOL expectsMediaDataInRealTime;
@property CGAffineTransform transform;
@property (readonly, getter=isReadyForMoreMediaData) BOOL readyForMoreMediaData;
- (void)requestMediaDataWhenReadyOnQueue:(dispatch_queue_t)queue usingBlock:(void (^)(void))block;
- (BOOL)appendSampleBuffer:(CMSampleBufferRef)buffer;
- (void)markAsFinished;
@end
@interface AVAssetWriter : NSObject
+ (nullable instancetype)assetWriterWithURL:(NSURL *)URL fileType:(AVFileType)type error:(NSError *_Nullable *_Nullable)error;
- (nullable instancetype)initWithURL:(NSURL *)URL fileType:(AVFileType)type error:(NSError *_Nullable *_Nullable)error;
@property (readonly, copy) NSURL *outputURL;
@property (readonly, copy) AVFileType outputFileType;
@property (readonly) AVAssetWriterStatus status;
@property (nullable, readonly) NSError *error;
@property (readonly) NSArray<AVAssetWriterInput *> *inputs;
@property (copy) NSArray<AVMetadataItem *> *metadata;
@property BOOL shouldOptimizeForNetworkUse;
@property CMTime movieFragmentInterval;
- (BOOL)canApplyOutputSettings:(nullable NSDictionary<NSString *, id> *)settings forMediaType:(NSString *)type;
- (BOOL)canAddInput:(AVAssetWriterInput *)input;
- (void)addInput:(AVAssetWriterInput *)input;
- (BOOL)startWriting;
- (void)startSessionAtSourceTime:(CMTime)time;
- (void)endSessionAtSourceTime:(CMTime)time;
- (void)finishWritingWithCompletionHandler:(void (^)(void))handler;
- (void)cancelWriting;
@end

#pragma clang assume_nonnull end
