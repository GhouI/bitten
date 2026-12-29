/* AVFAudio: formats, buffers, converters, files that are read and written, players of them, and the
 * engine, whose player, source and mixer nodes are heard or rendered into buffers, and which
 * records. There are no effects. */
#ifndef BITTEN_AVFAUDIO_H
#define BITTEN_AVFAUDIO_H
#import <Foundation/Foundation.h>
#include <CoreAudio/CoreAudioTypes.h>

#pragma clang assume_nonnull begin

typedef uint32_t AVAudioFrameCount;
typedef uint32_t AVAudioPacketCount;
typedef uint32_t AVAudioChannelCount;
typedef NSUInteger AVAudioNodeBus;
typedef int64_t AVAudioFramePosition;

typedef NS_ENUM(NSUInteger, AVAudioCommonFormat) {
    AVAudioOtherFormat = 0,
    AVAudioPCMFormatFloat32 = 1,
    AVAudioPCMFormatFloat64 = 2,
    AVAudioPCMFormatInt16 = 3,
    AVAudioPCMFormatInt32 = 4,
};

extern NSNotificationName const AVAudioEngineConfigurationChangeNotification;

@interface AVAudioChannelLayout : NSObject
+ (nullable instancetype)layoutWithLayoutTag:(AudioChannelLayoutTag)tag;
+ (instancetype)layoutWithLayout:(const AudioChannelLayout *)layout;
- (nullable instancetype)initWithLayoutTag:(AudioChannelLayoutTag)tag;
- (instancetype)initWithLayout:(const AudioChannelLayout *)layout;
@property (readonly) AudioChannelLayoutTag layoutTag;
@property (readonly) const AudioChannelLayout *layout;
@property (readonly) AVAudioChannelCount channelCount;
@end

@interface AVAudioFormat : NSObject <NSCopying>
- (nullable instancetype)initStandardFormatWithSampleRate:(double)sampleRate channels:(AVAudioChannelCount)channels;
- (nullable instancetype)initWithCommonFormat:(AVAudioCommonFormat)format sampleRate:(double)sampleRate
                                     channels:(AVAudioChannelCount)channels interleaved:(BOOL)interleaved;
- (nullable instancetype)initWithStreamDescription:(const AudioStreamBasicDescription *)asbd;
- (nullable instancetype)initWithStreamDescription:(const AudioStreamBasicDescription *)asbd channelLayout:(nullable AVAudioChannelLayout *)layout;
- (nullable instancetype)initStandardFormatWithSampleRate:(double)sampleRate channelLayout:(AVAudioChannelLayout *)layout;
- (nullable instancetype)initWithCommonFormat:(AVAudioCommonFormat)format sampleRate:(double)sampleRate interleaved:(BOOL)interleaved
                                channelLayout:(AVAudioChannelLayout *)layout;
- (nullable instancetype)initWithSettings:(NSDictionary<NSString *, id> *)settings;
@property (readonly) NSDictionary<NSString *, id> *settings;
@property (nullable, readonly) AVAudioChannelLayout *channelLayout;
@property (readonly) double sampleRate;
@property (readonly) AVAudioChannelCount channelCount;
@property (readonly) AVAudioCommonFormat commonFormat;
@property (readonly, getter=isInterleaved) BOOL interleaved;
@property (readonly, getter=isStandard) BOOL standard;
@property (readonly) const AudioStreamBasicDescription *streamDescription;
@end

/* A copy has memory of its own. */
@interface AVAudioBuffer : NSObject <NSCopying, NSMutableCopying>
@property (readonly) AVAudioFormat *format;
@property (readonly) const AudioBufferList *audioBufferList;
@property (readonly) AudioBufferList *mutableAudioBufferList;
@end

@interface AVAudioPCMBuffer : AVAudioBuffer
- (nullable instancetype)initWithPCMFormat:(AVAudioFormat *)format frameCapacity:(AVAudioFrameCount)frameCapacity;
@property (readonly) AVAudioFrameCount frameCapacity;
@property AVAudioFrameCount frameLength;
@property (readonly) NSUInteger stride;
@property (readonly) float *const _Nonnull *_Nullable floatChannelData;
@property (readonly) int16_t *const _Nonnull *_Nullable int16ChannelData;
@property (readonly) int32_t *const _Nonnull *_Nullable int32ChannelData;
@end

/* Packets of a compressed format. */
@interface AVAudioCompressedBuffer : AVAudioBuffer
- (instancetype)initWithFormat:(AVAudioFormat *)format packetCapacity:(AVAudioPacketCount)packetCapacity maximumPacketSize:(NSInteger)maximumPacketSize;
- (instancetype)initWithFormat:(AVAudioFormat *)format packetCapacity:(AVAudioPacketCount)packetCapacity; /* whose packets are all one size */
@property (readonly) AVAudioPacketCount packetCapacity;
@property AVAudioPacketCount packetCount;
@property (readonly) NSInteger maximumPacketSize;
@property (readonly) void *data;
@property (readonly) uint32_t byteCapacity;
@property uint32_t byteLength;
@property (readonly, nullable) AudioStreamPacketDescription *packetDescriptions;
@end

/* ---- conversion (AVAudioConverter.m) ---- */

typedef NS_ENUM(NSInteger, AVAudioQuality) {
    AVAudioQualityMin = 0, AVAudioQualityLow = 0x20, AVAudioQualityMedium = 0x40, AVAudioQualityHigh = 0x60, AVAudioQualityMax = 0x7f,
};
typedef NS_ENUM(NSInteger, AVAudioConverterPrimeMethod) {
    AVAudioConverterPrimeMethod_Pre = 0, AVAudioConverterPrimeMethod_Normal = 1, AVAudioConverterPrimeMethod_None = 2,
};
typedef struct AVAudioConverterPrimeInfo { AVAudioFrameCount leadingFrames, trailingFrames; } AVAudioConverterPrimeInfo;
typedef NS_ENUM(NSInteger, AVAudioConverterInputStatus) {
    AVAudioConverterInputStatus_HaveData = 0, AVAudioConverterInputStatus_NoDataNow = 1, AVAudioConverterInputStatus_EndOfStream = 2,
};
typedef NS_ENUM(NSInteger, AVAudioConverterOutputStatus) {
    AVAudioConverterOutputStatus_HaveData = 0,
    AVAudioConverterOutputStatus_InputRanDry = 1, /* the buffer has what could be converted */
    AVAudioConverterOutputStatus_EndOfStream = 2, /* and the buffer is empty */
    AVAudioConverterOutputStatus_Error = 3,
};
typedef AVAudioBuffer *_Nullable (^AVAudioConverterInputBlock)(AVAudioPacketCount inNumberOfPackets, AVAudioConverterInputStatus *outStatus);

/* PCM into PCM or AAC-LC, and AAC-LC or MP3 into PCM; there is none for other formats. */
@interface AVAudioConverter : NSObject
- (nullable instancetype)initFromFormat:(AVAudioFormat *)fromFormat toFormat:(AVAudioFormat *)toFormat;
- (void)reset; /* after the end of a stream, before the next */
/* All of a buffer of PCM at once, where the rate stays. */
- (BOOL)convertToBuffer:(AVAudioPCMBuffer *)outputBuffer fromBuffer:(const AVAudioPCMBuffer *)inputBuffer error:(NSError **)outError;
- (AVAudioConverterOutputStatus)convertToBuffer:(AVAudioBuffer *)outputBuffer error:(NSError **)outError withInputFromBlock:(AVAudioConverterInputBlock)inputBlock;
@property (nonatomic, readonly) AVAudioFormat *inputFormat, *outputFormat;
@property (nonatomic, retain) NSArray<NSNumber *> *channelMap; /* the input channel of each output channel, or -1 */
@property (nonatomic, retain, nullable) NSData *magicCookie;
@property (nonatomic) BOOL downmix, dither;
/* There is one filter for rates, whatever these say. */
@property (nonatomic) NSInteger sampleRateConverterQuality;
@property (nonatomic, retain, nullable) NSString *sampleRateConverterAlgorithm;
@property (nonatomic) AVAudioConverterPrimeMethod primeMethod;
@property (nonatomic) AVAudioConverterPrimeInfo primeInfo; /* what the converter needs, or its encoder puts in; setting it changes nothing */
@end
/* Of a converter to AAC; without an encoder they are 0 or nil. */
@interface AVAudioConverter (Encoding)
@property (nonatomic) NSInteger bitRate; /* the nearest there is to what was set */
@property (nonatomic, retain, nullable) NSString *bitRateStrategy; /* which changes nothing: the rate is held over several packets */
@property (nonatomic, readonly) NSInteger maximumOutputPacketSize;
@property (nonatomic, readonly, nullable) NSArray<NSNumber *> *availableEncodeBitRates, *applicableEncodeBitRates;
@property (nonatomic, readonly, nullable) NSArray<NSNumber *> *availableEncodeSampleRates, *applicableEncodeSampleRates, *availableEncodeChannelLayoutTags;
@end

/* ---- files and players (AVAudioFile.m, AVAudioPlayer.m) ---- */

@interface AVAudioFile : NSObject
- (nullable instancetype)initForReading:(NSURL *)fileURL error:(NSError **)outError;
- (nullable instancetype)initForReading:(NSURL *)fileURL commonFormat:(AVAudioCommonFormat)format interleaved:(BOOL)interleaved error:(NSError **)outError;
/* Over the file that is there, if there is one. */
- (nullable instancetype)initForWriting:(NSURL *)fileURL settings:(NSDictionary<NSString *, id> *)settings error:(NSError **)outError;
- (nullable instancetype)initForWriting:(NSURL *)fileURL settings:(NSDictionary<NSString *, id> *)settings commonFormat:(AVAudioCommonFormat)format
                            interleaved:(BOOL)interleaved error:(NSError **)outError;
- (BOOL)readIntoBuffer:(AVAudioPCMBuffer *)buffer error:(NSError **)outError;
- (BOOL)readIntoBuffer:(AVAudioPCMBuffer *)buffer frameCount:(AVAudioFrameCount)frames error:(NSError **)outError;
- (BOOL)writeFromBuffer:(const AVAudioPCMBuffer *)buffer error:(NSError **)outError;
- (void)close;
@property (readonly, getter=isOpen) BOOL open;
@property (readonly) NSURL *url;
@property (readonly) AVAudioFormat *fileFormat, *processingFormat;
@property (readonly) AVAudioFramePosition length;
@property AVAudioFramePosition framePosition;
@end

@class AVAudioPlayer;
@protocol AVAudioPlayerDelegate <NSObject>
@optional
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag;
- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(nullable NSError *)error;
@end
@interface AVAudioPlayer : NSObject
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)outError;
- (nullable instancetype)initWithData:(NSData *)data error:(NSError **)outError;
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url fileTypeHint:(nullable NSString *)utiString error:(NSError **)outError;
- (nullable instancetype)initWithData:(NSData *)data fileTypeHint:(nullable NSString *)utiString error:(NSError **)outError;
- (BOOL)prepareToPlay;
- (BOOL)play;
- (BOOL)playAtTime:(NSTimeInterval)time;
- (void)pause;
- (void)stop;
@property (readonly, getter=isPlaying) BOOL playing;
@property (readonly) NSUInteger numberOfChannels;
@property (readonly) NSTimeInterval duration, deviceCurrentTime;
@property (nullable, copy, nonatomic) NSString *currentDevice;
@property (nullable, weak) id<AVAudioPlayerDelegate> delegate;
@property (nullable, readonly) NSURL *url;
@property (nullable, readonly) NSData *data;
@property (nonatomic) float pan, volume, rate;
- (void)setVolume:(float)volume fadeDuration:(NSTimeInterval)duration;
@property (nonatomic) BOOL enableRate;
@property (nonatomic) NSTimeInterval currentTime;
@property (nonatomic) NSInteger numberOfLoops;
@property (readonly) NSDictionary<NSString *, id> *settings;
@property (readonly) AVAudioFormat *format;
@property (getter=isMeteringEnabled) BOOL meteringEnabled;
- (void)updateMeters;
- (float)peakPowerForChannel:(NSUInteger)channel;
- (float)averagePowerForChannel:(NSUInteger)channel;
@end

/* ---- the engine and its nodes (AVAudioEngine.m, AVAudioPlayerNode.m) ---- */

typedef struct ComponentInstanceRecord *AudioComponentInstance;
typedef AudioComponentInstance AudioUnit;
typedef struct AudioComponentDescription {
    UInt32 componentType, componentSubType, componentManufacturer, componentFlags, componentFlagsMask;
} AudioComponentDescription;

@interface AVAudioTime : NSObject
- (instancetype)initWithAudioTimeStamp:(const AudioTimeStamp *)timeStamp sampleRate:(double)sampleRate;
- (instancetype)initWithHostTime:(uint64_t)hostTime;
- (instancetype)initWithSampleTime:(AVAudioFramePosition)sampleTime atRate:(double)sampleRate;
- (instancetype)initWithHostTime:(uint64_t)hostTime sampleTime:(AVAudioFramePosition)sampleTime atRate:(double)sampleRate;
+ (instancetype)timeWithAudioTimeStamp:(const AudioTimeStamp *)timeStamp sampleRate:(double)sampleRate;
+ (instancetype)timeWithHostTime:(uint64_t)hostTime;
+ (instancetype)timeWithSampleTime:(AVAudioFramePosition)sampleTime atRate:(double)sampleRate;
+ (instancetype)timeWithHostTime:(uint64_t)hostTime sampleTime:(AVAudioFramePosition)sampleTime atRate:(double)sampleRate;
+ (uint64_t)hostTimeForSeconds:(NSTimeInterval)seconds;
+ (NSTimeInterval)secondsForHostTime:(uint64_t)hostTime;
- (nullable AVAudioTime *)extrapolateTimeFromAnchor:(AVAudioTime *)anchorTime;
@property (readonly, getter=isHostTimeValid) BOOL hostTimeValid;
@property (readonly) uint64_t hostTime;
@property (readonly, getter=isSampleTimeValid) BOOL sampleTimeValid;
@property (readonly) AVAudioFramePosition sampleTime;
@property (readonly) double sampleRate;
@property (readonly) AudioTimeStamp audioTimeStamp;
@end

@class AVAudioEngine, AVAudioNode, AVAudioMixingDestination;
typedef void (^AVAudioNodeTapBlock)(AVAudioPCMBuffer *buffer, AVAudioTime *when);

@interface AVAudioNode : NSObject
@property (nullable, readonly, weak) AVAudioEngine *engine;
@property (readonly) NSUInteger numberOfInputs, numberOfOutputs;
@property (nullable, readonly) AVAudioTime *lastRenderTime;
@property (readonly) NSTimeInterval latency, outputPresentationLatency;
- (AVAudioFormat *)outputFormatForBus:(AVAudioNodeBus)bus;
- (AVAudioFormat *)inputFormatForBus:(AVAudioNodeBus)bus;
- (nullable NSString *)nameForInputBus:(AVAudioNodeBus)bus;
- (nullable NSString *)nameForOutputBus:(AVAudioNodeBus)bus;
/* The block runs on a thread that does not render. */
- (void)installTapOnBus:(AVAudioNodeBus)bus bufferSize:(AVAudioFrameCount)bufferSize format:(nullable AVAudioFormat *)format block:(AVAudioNodeTapBlock)tapBlock;
- (void)removeTapOnBus:(AVAudioNodeBus)bus;
- (void)reset;
@end

@protocol AVAudioStereoMixing <NSObject>
@property (nonatomic) float pan;
@end
@protocol AVAudioMixing <AVAudioStereoMixing>
- (nullable AVAudioMixingDestination *)destinationForMixer:(AVAudioNode *)mixer bus:(AVAudioNodeBus)bus;
@property (nonatomic) float volume;
@end
@interface AVAudioConnectionPoint : NSObject
- (instancetype)initWithNode:(AVAudioNode *)node bus:(AVAudioNodeBus)bus;
@property (nullable, readonly, weak) AVAudioNode *node;
@property (readonly) AVAudioNodeBus bus;
@end
@interface AVAudioMixingDestination : NSObject <AVAudioMixing>
@property (readonly) AVAudioConnectionPoint *connectionPoint;
@end

@interface AVAudioMixerNode : AVAudioNode <AVAudioMixing>
@property (nonatomic) float outputVolume;
@property (nonatomic, readonly) AVAudioNodeBus nextAvailableInputBus;
@end
@interface AVAudioIONode : AVAudioNode
@property (nonatomic, readonly) NSTimeInterval presentationLatency;
@property (nullable, nonatomic, readonly) AudioUnit audioUnit;
/* There is no voice processing: turning it on is an error. */
- (BOOL)setVoiceProcessingEnabled:(BOOL)enabled error:(NSError **)outError;
@property (nonatomic, readonly, getter=isVoiceProcessingEnabled) BOOL voiceProcessingEnabled;
@end
@interface AVAudioOutputNode : AVAudioIONode
@end
typedef const AudioBufferList *_Nullable (^AVAudioIONodeInputBlock)(AVAudioFrameCount inNumberOfFrames);
/* The host's microphone, which records while the engine runs and this is connected or has a tap. Without
 * one its format has no channels, and an engine that is to use it does not start. If the sound server does not
 * let the program record, it is silent. Rendered by hand, an engine takes its input from the block. */
@interface AVAudioInputNode : AVAudioIONode <AVAudioMixing>
- (BOOL)setManualRenderingInputPCMFormat:(AVAudioFormat *)format inputBlock:(AVAudioIONodeInputBlock)block;
@end

typedef OSStatus (^AVAudioSourceNodeRenderBlock)(BOOL *isSilence, const AudioTimeStamp *timestamp,
                                                 AVAudioFrameCount frameCount, AudioBufferList *outputData);
@interface AVAudioSourceNode : AVAudioNode <AVAudioMixing>
- (instancetype)initWithRenderBlock:(AVAudioSourceNodeRenderBlock)block;
- (instancetype)initWithFormat:(AVAudioFormat *)format renderBlock:(AVAudioSourceNodeRenderBlock)block;
@end

typedef NS_OPTIONS(NSUInteger, AVAudioPlayerNodeBufferOptions) {
    AVAudioPlayerNodeBufferLoops = 1 << 0, AVAudioPlayerNodeBufferInterrupts = 1 << 1, AVAudioPlayerNodeBufferInterruptsAtLoop = 1 << 2,
};
typedef NS_ENUM(NSInteger, AVAudioPlayerNodeCompletionCallbackType) {
    AVAudioPlayerNodeCompletionDataConsumed, AVAudioPlayerNodeCompletionDataRendered, AVAudioPlayerNodeCompletionDataPlayedBack,
};
typedef void (^AVAudioNodeCompletionHandler)(void);
typedef void (^AVAudioPlayerNodeCompletionHandler)(AVAudioPlayerNodeCompletionCallbackType callbackType);
@interface AVAudioPlayerNode : AVAudioNode <AVAudioMixing>
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer completionHandler:(nullable AVAudioNodeCompletionHandler)completionHandler;
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)callbackType
     completionHandler:(nullable AVAudioPlayerNodeCompletionHandler)completionHandler;
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer atTime:(nullable AVAudioTime *)when options:(AVAudioPlayerNodeBufferOptions)options
     completionHandler:(nullable AVAudioNodeCompletionHandler)completionHandler;
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer atTime:(nullable AVAudioTime *)when options:(AVAudioPlayerNodeBufferOptions)options
    completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)callbackType completionHandler:(nullable AVAudioPlayerNodeCompletionHandler)completionHandler;
- (void)scheduleFile:(AVAudioFile *)file atTime:(nullable AVAudioTime *)when completionHandler:(nullable AVAudioNodeCompletionHandler)completionHandler;
- (void)scheduleFile:(AVAudioFile *)file atTime:(nullable AVAudioTime *)when completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)callbackType
    completionHandler:(nullable AVAudioPlayerNodeCompletionHandler)completionHandler;
- (void)scheduleSegment:(AVAudioFile *)file startingFrame:(AVAudioFramePosition)startFrame frameCount:(AVAudioFrameCount)numberFrames
                 atTime:(nullable AVAudioTime *)when completionHandler:(nullable AVAudioNodeCompletionHandler)completionHandler;
- (void)scheduleSegment:(AVAudioFile *)file startingFrame:(AVAudioFramePosition)startFrame frameCount:(AVAudioFrameCount)numberFrames
                 atTime:(nullable AVAudioTime *)when completionCallbackType:(AVAudioPlayerNodeCompletionCallbackType)callbackType
      completionHandler:(nullable AVAudioPlayerNodeCompletionHandler)completionHandler;
- (void)prepareWithFrameCount:(AVAudioFrameCount)frameCount;
- (void)play;
- (void)playAtTime:(nullable AVAudioTime *)when;
- (void)pause;
- (void)stop;
- (nullable AVAudioTime *)nodeTimeForPlayerTime:(AVAudioTime *)playerTime;
- (nullable AVAudioTime *)playerTimeForNodeTime:(AVAudioTime *)nodeTime;
@property (nonatomic, readonly, getter=isPlaying) BOOL playing;
@end

/* No effects or instruments are installed, so making one is always an error. */
@interface AVAudioUnit : AVAudioNode
+ (void)instantiateWithComponentDescription:(AudioComponentDescription)audioComponentDescription options:(UInt32)options
                          completionHandler:(void (^)(__kindof AVAudioUnit *_Nullable audioUnit, NSError *_Nullable error))completionHandler;
@end

typedef NS_ENUM(NSInteger, AVAudioEngineManualRenderingError) {
    AVAudioEngineManualRenderingErrorInvalidMode = -80800, AVAudioEngineManualRenderingErrorInitialized = -80801, AVAudioEngineManualRenderingErrorNotRunning = -80802,
};
typedef NS_ENUM(NSInteger, AVAudioEngineManualRenderingStatus) {
    AVAudioEngineManualRenderingStatusError = -1, AVAudioEngineManualRenderingStatusSuccess, AVAudioEngineManualRenderingStatusInsufficientDataFromInputNode,
    AVAudioEngineManualRenderingStatusCannotDoInCurrentContext,
};
typedef NS_ENUM(NSInteger, AVAudioEngineManualRenderingMode) { AVAudioEngineManualRenderingModeOffline, AVAudioEngineManualRenderingModeRealtime };
typedef AVAudioEngineManualRenderingStatus (^AVAudioEngineManualRenderingBlock)(AVAudioFrameCount numberOfFrames, AudioBufferList *outBuffer, OSStatus *_Nullable outError);

@interface AVAudioEngine : NSObject
@property (readonly) AVAudioMixerNode *mainMixerNode;
@property (readonly) AVAudioOutputNode *outputNode;
@property (readonly) AVAudioInputNode *inputNode;
@property (readonly, getter=isRunning) BOOL running;
/* Whether the output may rest while there is nothing to play. It never does. */
@property (getter=isAutoShutdownEnabled) BOOL autoShutdownEnabled;
@property (readonly) NSSet<AVAudioNode *> *attachedNodes;
- (void)attachNode:(AVAudioNode *)node;
- (void)detachNode:(AVAudioNode *)node;
- (void)connect:(AVAudioNode *)node1 to:(AVAudioNode *)node2 format:(nullable AVAudioFormat *)format;
- (void)connect:(AVAudioNode *)node1 to:(AVAudioNode *)node2 fromBus:(AVAudioNodeBus)bus1 toBus:(AVAudioNodeBus)bus2
         format:(nullable AVAudioFormat *)format;
- (void)connect:(AVAudioNode *)sourceNode toConnectionPoints:(NSArray<AVAudioConnectionPoint *> *)destNodes fromBus:(AVAudioNodeBus)sourceBus
         format:(nullable AVAudioFormat *)format;
- (void)disconnectNodeOutput:(AVAudioNode *)node;
- (void)disconnectNodeOutput:(AVAudioNode *)node bus:(AVAudioNodeBus)bus;
- (void)disconnectNodeInput:(AVAudioNode *)node;
- (void)disconnectNodeInput:(AVAudioNode *)node bus:(AVAudioNodeBus)bus;
- (nullable AVAudioConnectionPoint *)inputConnectionPointForNode:(AVAudioNode *)node inputBus:(AVAudioNodeBus)bus;
- (NSArray<AVAudioConnectionPoint *> *)outputConnectionPointsForNode:(AVAudioNode *)node outputBus:(AVAudioNodeBus)bus;
- (void)prepare;
- (BOOL)startAndReturnError:(NSError **)outError;
- (void)pause;
- (void)stop;
- (void)reset;
- (BOOL)enableManualRenderingMode:(AVAudioEngineManualRenderingMode)mode format:(AVAudioFormat *)pcmFormat
                maximumFrameCount:(AVAudioFrameCount)maximumFrameCount error:(NSError **)outError;
- (void)disableManualRenderingMode;
- (AVAudioEngineManualRenderingStatus)renderOffline:(AVAudioFrameCount)numberOfFrames toBuffer:(AVAudioPCMBuffer *)buffer error:(NSError **)outError;
@property (nonatomic, readonly) AVAudioEngineManualRenderingBlock manualRenderingBlock;
@property (nonatomic, readonly) BOOL isInManualRenderingMode;
@property (nonatomic, readonly) AVAudioEngineManualRenderingMode manualRenderingMode;
@property (nonatomic, readonly) AVAudioFormat *manualRenderingFormat;
@property (nonatomic, readonly) AVAudioFrameCount manualRenderingMaximumFrameCount;
@property (nonatomic, readonly) AVAudioFramePosition manualRenderingSampleTime;
@end

/* ---- settings, and the program's microphone (AVAudioSettings.m) ---- */

extern NSString *const AVFormatIDKey, *const AVSampleRateKey, *const AVNumberOfChannelsKey, *const AVChannelLayoutKey,
    *const AVLinearPCMBitDepthKey, *const AVLinearPCMIsBigEndianKey, *const AVLinearPCMIsFloatKey, *const AVLinearPCMIsNonInterleaved,
    *const AVAudioFileTypeKey, *const AVEncoderAudioQualityKey, *const AVEncoderBitRateKey, *const AVEncoderBitDepthHintKey,
    *const AVEncoderBitRatePerChannelKey, *const AVEncoderBitRateStrategyKey, *const AVEncoderAudioQualityForVBRKey,
    *const AVAudioBitRateStrategy_Constant, *const AVAudioBitRateStrategy_LongTermAverage, *const AVAudioBitRateStrategy_VariableConstrained,
    *const AVAudioBitRateStrategy_Variable, *const AVSampleRateConverterAudioQualityKey, *const AVSampleRateConverterAlgorithmKey,
    *const AVSampleRateConverterAlgorithm_Normal, *const AVSampleRateConverterAlgorithm_Mastering, *const AVSampleRateConverterAlgorithm_MinimumPhase;
extern NSNotificationName const AVAudioApplicationInputMuteStateChangeNotification;
extern NSString *const AVAudioApplicationMuteStateKey;
typedef NS_ENUM(NSInteger, AVAudioApplicationRecordPermission) {
    AVAudioApplicationRecordPermissionUndetermined = 'undt',
    AVAudioApplicationRecordPermissionDenied = 'deny',
    AVAudioApplicationRecordPermissionGranted = 'grnt',
};
@interface AVAudioApplication : NSObject
@property (class, readonly) AVAudioApplication *sharedInstance;
@property (readonly) AVAudioApplicationRecordPermission recordPermission;
@property (readonly, getter=isInputMuted) BOOL inputMuted;
+ (void)requestRecordPermissionWithCompletionHandler:(void (^)(BOOL granted))handler;
- (BOOL)setInputMuted:(BOOL)muted error:(NSError **)error;
- (BOOL)setInputMuteStateChangeHandler:(BOOL (^_Nullable)(BOOL inputShouldBeMuted))handler error:(NSError **)error;
@end

/* ---- speech: no voices are installed, so nothing is said (AVSpeech.m) ---- */

typedef NS_ENUM(NSInteger, AVSpeechBoundary) { AVSpeechBoundaryImmediate, AVSpeechBoundaryWord };
typedef NS_ENUM(NSInteger, AVSpeechSynthesisVoiceQuality) {
    AVSpeechSynthesisVoiceQualityDefault = 1, AVSpeechSynthesisVoiceQualityEnhanced, AVSpeechSynthesisVoiceQualityPremium,
};
extern const float AVSpeechUtteranceMinimumSpeechRate, AVSpeechUtteranceMaximumSpeechRate, AVSpeechUtteranceDefaultSpeechRate;
@interface AVSpeechSynthesisVoice : NSObject
+ (NSArray<AVSpeechSynthesisVoice *> *)speechVoices;
+ (NSString *)currentLanguageCode;
+ (nullable AVSpeechSynthesisVoice *)voiceWithLanguage:(nullable NSString *)language;
+ (nullable AVSpeechSynthesisVoice *)voiceWithIdentifier:(NSString *)identifier;
@property (readonly) NSString *language, *identifier, *name;
@property (readonly) AVSpeechSynthesisVoiceQuality quality;
@end
@interface AVSpeechUtterance : NSObject <NSCopying>
+ (instancetype)speechUtteranceWithString:(NSString *)string;
- (instancetype)initWithString:(NSString *)string;
@property (nullable, retain) AVSpeechSynthesisVoice *voice;
@property (readonly) NSString *speechString;
@property float rate, pitchMultiplier, volume;
@property NSTimeInterval preUtteranceDelay, postUtteranceDelay;
@end
@class AVSpeechSynthesizer;
@protocol AVSpeechSynthesizerDelegate <NSObject>
@optional
- (void)speechSynthesizer:(AVSpeechSynthesizer *)synthesizer didCancelSpeechUtterance:(AVSpeechUtterance *)utterance;
@end
@interface AVSpeechSynthesizer : NSObject
@property (nullable, weak) id<AVSpeechSynthesizerDelegate> delegate;
@property (readonly, getter=isSpeaking) BOOL speaking;
@property (readonly, getter=isPaused) BOOL paused;
- (void)speakUtterance:(AVSpeechUtterance *)utterance;
- (BOOL)stopSpeakingAtBoundary:(AVSpeechBoundary)boundary;
- (BOOL)pauseSpeakingAtBoundary:(AVSpeechBoundary)boundary;
- (BOOL)continueSpeaking;
@end

#pragma clang assume_nonnull end
#endif
