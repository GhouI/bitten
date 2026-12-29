/* AVFAudio's engine without an audio device: an engine starts and pulls
 * its source nodes in real time, and the samples go nowhere. Formats and
 * PCM buffers are real (deinterleaved float32 by default). */
#ifndef BITTEN_AVFAUDIO_H
#define BITTEN_AVFAUDIO_H
#import <Foundation/Foundation.h>
#include <CoreAudio/CoreAudioTypes.h>

#pragma clang assume_nonnull begin

typedef uint32_t AVAudioFrameCount;
typedef uint32_t AVAudioPacketCount;
typedef uint32_t AVAudioChannelCount;
typedef NSUInteger AVAudioNodeBus;
typedef double AVAudioFramePosition;

typedef NS_ENUM(NSUInteger, AVAudioCommonFormat) {
    AVAudioOtherFormat = 0,
    AVAudioPCMFormatFloat32 = 1,
    AVAudioPCMFormatFloat64 = 2,
    AVAudioPCMFormatInt16 = 3,
    AVAudioPCMFormatInt32 = 4,
};

extern NSNotificationName const AVAudioEngineConfigurationChangeNotification;

@interface AVAudioFormat : NSObject <NSCopying>
- (nullable instancetype)initStandardFormatWithSampleRate:(double)sampleRate channels:(AVAudioChannelCount)channels;
- (nullable instancetype)initWithCommonFormat:(AVAudioCommonFormat)format sampleRate:(double)sampleRate
                                     channels:(AVAudioChannelCount)channels interleaved:(BOOL)interleaved;
- (nullable instancetype)initWithStreamDescription:(const AudioStreamBasicDescription *)asbd;
@property (readonly) double sampleRate;
@property (readonly) AVAudioChannelCount channelCount;
@property (readonly) AVAudioCommonFormat commonFormat;
@property (readonly, getter=isInterleaved) BOOL interleaved;
@property (readonly, getter=isStandard) BOOL standard;
@property (readonly) const AudioStreamBasicDescription *streamDescription;
@end

@interface AVAudioBuffer : NSObject <NSCopying>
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

@class AVAudioEngine;
@interface AVAudioNode : NSObject
@property (nullable, readonly, weak) AVAudioEngine *engine;
@property (readonly) NSUInteger numberOfInputs, numberOfOutputs;
- (AVAudioFormat *)outputFormatForBus:(AVAudioNodeBus)bus;
- (AVAudioFormat *)inputFormatForBus:(AVAudioNodeBus)bus;
- (void)reset;
@end

@interface AVAudioMixerNode : AVAudioNode
@property float outputVolume, volume, pan;
@end
@interface AVAudioOutputNode : AVAudioNode
@end
@interface AVAudioInputNode : AVAudioNode
@end

typedef OSStatus (^AVAudioSourceNodeRenderBlock)(BOOL *isSilence, const AudioTimeStamp *timestamp,
                                                 AVAudioFrameCount frameCount, AudioBufferList *outputData);
@interface AVAudioSourceNode : AVAudioNode
- (instancetype)initWithRenderBlock:(AVAudioSourceNodeRenderBlock)block;
- (instancetype)initWithFormat:(AVAudioFormat *)format renderBlock:(AVAudioSourceNodeRenderBlock)block;
@property float volume, pan;
@end

@interface AVAudioEngine : NSObject
@property (readonly) AVAudioMixerNode *mainMixerNode;
@property (readonly) AVAudioOutputNode *outputNode;
@property (readonly) AVAudioInputNode *inputNode;
@property (readonly, getter=isRunning) BOOL running;
@property (readonly) NSSet<AVAudioNode *> *attachedNodes;
- (void)attachNode:(AVAudioNode *)node;
- (void)detachNode:(AVAudioNode *)node;
- (void)connect:(AVAudioNode *)node1 to:(AVAudioNode *)node2 format:(nullable AVAudioFormat *)format;
- (void)connect:(AVAudioNode *)node1 to:(AVAudioNode *)node2 fromBus:(AVAudioNodeBus)bus1 toBus:(AVAudioNodeBus)bus2
         format:(nullable AVAudioFormat *)format;
- (void)disconnectNodeOutput:(AVAudioNode *)node;
- (void)disconnectNodeInput:(AVAudioNode *)node;
- (void)prepare;
- (BOOL)startAndReturnError:(NSError **)outError;
- (void)pause;
- (void)stop;
- (void)reset;
@end

/* ---- settings, and the program's microphone (AVAudioSettings.m) ---- */

extern NSString *const AVFormatIDKey, *const AVSampleRateKey, *const AVNumberOfChannelsKey, *const AVChannelLayoutKey,
    *const AVLinearPCMBitDepthKey, *const AVLinearPCMIsBigEndianKey, *const AVLinearPCMIsFloatKey, *const AVLinearPCMIsNonInterleaved,
    *const AVEncoderAudioQualityKey, *const AVEncoderBitRateKey, *const AVEncoderBitDepthHintKey;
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
