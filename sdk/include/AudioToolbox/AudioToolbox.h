/* bitten SDK: files of sound (src/frameworks/coreaudio/audio_file.c and
 * ext_audio_file.c), queues that play (audio_queue.c) and system sounds
 * (system_sound.c). WAVE, AIFF, CAF (linear PCM), MPEG-4 (AAC-LC) and ADTS
 * files are read; those of linear PCM are written. */
#ifndef BITTEN_AUDIOTOOLBOX_H
#define BITTEN_AUDIOTOOLBOX_H
#include <CoreAudio/CoreAudioTypes.h>
#include <CoreFoundation/CoreFoundation.h>

#pragma clang assume_nonnull begin
#ifdef __cplusplus
extern "C" {
#endif

/* ---- AudioFile ---- */

typedef struct OpaqueAudioFileID *AudioFileID;
typedef UInt32 AudioFileTypeID, AudioFilePropertyID;
typedef int8_t AudioFilePermissions;
typedef UInt32 AudioFileFlags;
enum { kAudioFileReadPermission = 1, kAudioFileWritePermission = 2, kAudioFileReadWritePermission = 3 };
enum { kAudioFileFlags_EraseFile = 1, kAudioFileFlags_DontPageAlignAudioData = 2 };
enum {
    kAudioFileWAVEType = 'WAVE', kAudioFileAIFFType = 'AIFF', kAudioFileAIFCType = 'AIFC', kAudioFileCAFType = 'caff', kAudioFileM4AType = 'm4af', kAudioFileM4BType = 'm4bf', kAudioFileMPEG4Type = 'mp4f', kAudioFileAAC_ADTSType = 'adts', kAudioFileMP3Type = 'MPG3',
};
enum {
    kAudioFileUnspecifiedError = 'wht?', kAudioFileUnsupportedFileTypeError = 'typ?', kAudioFileUnsupportedDataFormatError = 'fmt?',
    kAudioFileUnsupportedPropertyError = 'pty?', kAudioFileBadPropertySizeError = '!siz', kAudioFilePermissionsError = 'prm?',
    kAudioFileInvalidPacketOffsetError = 'pck?', kAudioFileInvalidFileError = 'dta?', kAudioFileOperationNotSupportedError = 0x6f703f3f /* op, and two question marks */,
    kAudioFileEndOfFileError = -39, kAudioFilePositionError = -40, kAudioFileFileNotFoundError = -43,
};
enum {
    kAudioFilePropertyFileFormat = 'ffmt', kAudioFilePropertyDataFormat = 'dfmt', kAudioFilePropertyFormatList = 'flst', kAudioFilePropertyIsOptimized = 'optm',
    kAudioFilePropertyMagicCookieData = 'mgic', kAudioFilePropertyChannelLayout = 'cmap', kAudioFilePropertyAudioDataByteCount = 'bcnt',
    kAudioFilePropertyAudioDataPacketCount = 'pcnt', kAudioFilePropertyMaximumPacketSize = 'psze', kAudioFilePropertyPacketSizeUpperBound = 'pkub',
    kAudioFilePropertyDataOffset = 'doff', kAudioFilePropertyPacketToFrame = 'pkfr', kAudioFilePropertyFrameToPacket = 'frpk',
    kAudioFilePropertyPacketToByte = 'pkby', kAudioFilePropertyByteToPacket = 'bypk', kAudioFilePropertyPacketToRollDistance = 'pkrl', kAudioFilePropertyInfoDictionary = 'info',
    kAudioFilePropertyPacketTableInfo = 'pnfo', kAudioFilePropertyEstimatedDuration = 'edur', kAudioFilePropertyBitRate = 'brat',
    kAudioFilePropertySourceBitDepth = 'sbtd', kAudioFilePropertyAudioTrackCount = 'atct', kAudioFilePropertyUseAudioTrack = 'uatk',
    kAudioFilePropertyDeferSizeUpdates = 'dszu', kAudioFilePropertyReserveDuration = 'rsrv',
};
#define kAFInfoDictionary_ApproximateDurationInSeconds "approximate duration in seconds"
typedef struct { AudioStreamBasicDescription mASBD; UInt32 mChannelLayoutTag; } AudioFormatListItem;
typedef struct { int64_t mFrame, mPacket; UInt32 mFrameOffsetInPacket; } AudioFramePacketTranslation;
typedef struct { int64_t mPacket, mRollDistance; } AudioPacketRollDistanceTranslation;
typedef struct { int64_t mByte, mPacket; UInt32 mByteOffsetInPacket, mFlags; } AudioBytePacketTranslation;
typedef struct { int64_t mNumberValidFrames; int32_t mPrimingFrames, mRemainderFrames; } AudioFilePacketTableInfo;

typedef OSStatus (*AudioFile_ReadProc)(void *context, int64_t position, UInt32 requested, void *buffer, UInt32 *actual);
typedef OSStatus (*AudioFile_WriteProc)(void *context, int64_t position, UInt32 requested, const void *buffer, UInt32 *actual);
typedef int64_t (*AudioFile_GetSizeProc)(void *context);
typedef OSStatus (*AudioFile_SetSizeProc)(void *context, int64_t size);
OSStatus AudioFileOpenURL(CFURLRef url, AudioFilePermissions permissions, AudioFileTypeID hint, AudioFileID _Nullable *_Nonnull out);
OSStatus AudioFileOpenWithCallbacks(void *_Nullable context, AudioFile_ReadProc read, AudioFile_WriteProc _Nullable write, AudioFile_GetSizeProc size,
                                    AudioFile_SetSizeProc _Nullable setSize, AudioFileTypeID hint, AudioFileID _Nullable *_Nonnull out);
OSStatus AudioFileCreateWithURL(CFURLRef url, AudioFileTypeID type, const AudioStreamBasicDescription *format, AudioFileFlags flags, AudioFileID _Nullable *_Nonnull out);
OSStatus AudioFileInitializeWithCallbacks(void *_Nullable context, AudioFile_ReadProc read, AudioFile_WriteProc write, AudioFile_GetSizeProc size, AudioFile_SetSizeProc setSize,
                                          AudioFileTypeID type, const AudioStreamBasicDescription *format, AudioFileFlags flags, AudioFileID _Nullable *_Nonnull out);
OSStatus AudioFileOptimize(AudioFileID file);
OSStatus AudioFileClose(AudioFileID file);
OSStatus AudioFileWriteBytes(AudioFileID file, Boolean cache, int64_t start, UInt32 *bytes, const void *buffer);
OSStatus AudioFileWritePackets(AudioFileID file, Boolean cache, UInt32 bytes, const AudioStreamPacketDescription *_Nullable descriptions, int64_t start,
                               UInt32 *packets, const void *buffer);
OSStatus AudioFileReadBytes(AudioFileID file, Boolean cache, int64_t start, UInt32 *bytes, void *buffer);
OSStatus AudioFileReadPacketData(AudioFileID file, Boolean cache, UInt32 *bytes, AudioStreamPacketDescription *_Nullable descriptions, int64_t start,
                                 UInt32 *packets, void *buffer);
OSStatus AudioFileReadPackets(AudioFileID file, Boolean cache, UInt32 *bytes, AudioStreamPacketDescription *_Nullable descriptions, int64_t start,
                              UInt32 *packets, void *buffer);
OSStatus AudioFileGetPropertyInfo(AudioFileID file, AudioFilePropertyID property, UInt32 *_Nullable size, UInt32 *_Nullable writable);
OSStatus AudioFileGetProperty(AudioFileID file, AudioFilePropertyID property, UInt32 *size, void *out);
OSStatus AudioFileSetProperty(AudioFileID file, AudioFilePropertyID property, UInt32 size, const void *value);

enum {
    kAudioFileGlobalInfo_ReadableTypes = 'afrf', kAudioFileGlobalInfo_WritableTypes = 'afwf', kAudioFileGlobalInfo_FileTypeName = 'ftnm',
    kAudioFileGlobalInfo_AllExtensions = 'alxt', kAudioFileGlobalInfo_AllUTIs = 'auti', kAudioFileGlobalInfo_AllMIMETypes = 'amim',
    kAudioFileGlobalInfo_ExtensionsForType = 'fext', kAudioFileGlobalInfo_UTIsForType = 'futi', kAudioFileGlobalInfo_MIMETypesForType = 'fmim',
    kAudioFileGlobalInfo_TypesForExtension = 'text', kAudioFileGlobalInfo_TypesForUTI = 'tuti', kAudioFileGlobalInfo_TypesForMIMEType = 'tmim',
    kAudioFileGlobalInfo_AvailableFormatIDs = 'fmid', kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat = 'sdid',
};
typedef struct { AudioFileTypeID mFileType; UInt32 mFormatID; } AudioFileTypeAndFormatID;
OSStatus AudioFileGetGlobalInfoSize(AudioFilePropertyID property, UInt32 specifierSize, const void *_Nullable specifier, UInt32 *size);
OSStatus AudioFileGetGlobalInfo(AudioFilePropertyID property, UInt32 specifierSize, const void *_Nullable specifier, UInt32 *size, void *out);

/* ---- ExtAudioFile ---- */

typedef struct OpaqueExtAudioFile *ExtAudioFileRef;
typedef UInt32 ExtAudioFilePropertyID;
enum {
    kExtAudioFileProperty_FileDataFormat = 'ffmt', kExtAudioFileProperty_FileChannelLayout = 'fclo', kExtAudioFileProperty_ClientDataFormat = 'cfmt',
    kExtAudioFileProperty_ClientChannelLayout = 'cclo', kExtAudioFileProperty_AudioConverter = 'acnv', kExtAudioFileProperty_AudioFile = 'afil',
    kExtAudioFileProperty_FileMaxPacketSize = 'fmps', kExtAudioFileProperty_ClientMaxPacketSize = 'cmps', kExtAudioFileProperty_FileLengthFrames = '#frm',
    kExtAudioFileProperty_ConverterConfig = 'accf', kExtAudioFileProperty_IOBufferSizeBytes = 'iobs', kExtAudioFileProperty_IOBuffer = 'iobf',
    kExtAudioFileProperty_PacketTable = 'xpti',
};
enum {
    kExtAudioFileError_InvalidProperty = -66561, kExtAudioFileError_InvalidPropertySize = -66562, kExtAudioFileError_NonPCMClientFormat = -66563,
    kExtAudioFileError_InvalidChannelMap = -66564, kExtAudioFileError_InvalidOperationOrder = -66565, kExtAudioFileError_InvalidSeek = -66568,
};
OSStatus ExtAudioFileOpenURL(CFURLRef url, ExtAudioFileRef _Nullable *_Nonnull out);
OSStatus ExtAudioFileWrapAudioFileID(AudioFileID file, Boolean forWriting, ExtAudioFileRef _Nullable *_Nonnull out);
OSStatus ExtAudioFileCreateWithURL(CFURLRef url, AudioFileTypeID type, const AudioStreamBasicDescription *format, const AudioChannelLayout *_Nullable layout,
                                   UInt32 flags, ExtAudioFileRef _Nullable *_Nonnull out);
OSStatus ExtAudioFileDispose(ExtAudioFileRef file);
OSStatus ExtAudioFileWrite(ExtAudioFileRef file, UInt32 frames, const AudioBufferList *data);
OSStatus ExtAudioFileWriteAsync(ExtAudioFileRef file, UInt32 frames, const AudioBufferList *_Nullable data);
OSStatus ExtAudioFileRead(ExtAudioFileRef file, UInt32 *frames, AudioBufferList *data);
OSStatus ExtAudioFileSeek(ExtAudioFileRef file, int64_t frame);
OSStatus ExtAudioFileTell(ExtAudioFileRef file, int64_t *frame);
OSStatus ExtAudioFileGetPropertyInfo(ExtAudioFileRef file, ExtAudioFilePropertyID property, UInt32 *_Nullable size, Boolean *_Nullable writable);
OSStatus ExtAudioFileGetProperty(ExtAudioFileRef file, ExtAudioFilePropertyID property, UInt32 *size, void *out);
OSStatus ExtAudioFileSetProperty(ExtAudioFileRef file, ExtAudioFilePropertyID property, UInt32 size, const void *value);

/* ---- AudioQueue ---- */

typedef struct OpaqueAudioQueue *AudioQueueRef;
typedef struct OpaqueAudioQueueTimeline *AudioQueueTimelineRef;
typedef UInt32 AudioQueuePropertyID, AudioQueueParameterID;
typedef float AudioQueueParameterValue;
typedef struct { AudioQueueParameterID mID; AudioQueueParameterValue mValue; } AudioQueueParameterEvent;
typedef struct AudioQueueBuffer {
    const UInt32 mAudioDataBytesCapacity;
    void *const mAudioData;
    UInt32 mAudioDataByteSize;
    void *_Nullable mUserData;
    const UInt32 mPacketDescriptionCapacity;
    AudioStreamPacketDescription *const _Nullable mPacketDescriptions;
    UInt32 mPacketDescriptionCount;
} AudioQueueBuffer, *AudioQueueBufferRef;
enum {
    kAudioQueueErr_BufferEmpty = -66686, kAudioQueueErr_InvalidProperty = -66684, kAudioQueueErr_InvalidPropertySize = -66683,
    kAudioQueueErr_InvalidDevice = -66680, kAudioQueueErr_InvalidRunState = -66678, kAudioQueueErr_EnqueueDuringReset = -66632,
};
enum {
    kAudioQueueProperty_IsRunning = 'aqrn', kAudioQueueProperty_CurrentDevice = 'aqcd', kAudioQueueProperty_MagicCookie = 'aqmc',
    kAudioQueueProperty_StreamDescription = 'aqft', kAudioQueueProperty_ChannelLayout = 'aqcl', kAudioQueueProperty_EnableLevelMetering = 'aqme',
    kAudioQueueProperty_ConverterError = 'qcve', kAudioQueueDeviceProperty_SampleRate = 'aqsr', kAudioQueueDeviceProperty_NumberChannels = 'aqdc',
};
enum { kAudioQueueParam_Volume = 1 };
typedef void (*AudioQueueOutputCallback)(void *_Nullable context, AudioQueueRef queue, AudioQueueBufferRef buffer);
typedef void (*AudioQueuePropertyListenerProc)(void *_Nullable context, AudioQueueRef queue, AudioQueuePropertyID property);
OSStatus AudioQueueNewOutput(const AudioStreamBasicDescription *format, AudioQueueOutputCallback callback, void *_Nullable context, CFRunLoopRef _Nullable loop,
                             CFStringRef _Nullable mode, UInt32 flags, AudioQueueRef _Nullable *_Nonnull out);
OSStatus AudioQueueDispose(AudioQueueRef queue, Boolean immediate);
OSStatus AudioQueueAllocateBuffer(AudioQueueRef queue, UInt32 bytes, AudioQueueBufferRef _Nullable *_Nonnull out);
OSStatus AudioQueueAllocateBufferWithPacketDescriptions(AudioQueueRef queue, UInt32 bytes, UInt32 packets, AudioQueueBufferRef _Nullable *_Nonnull out);
OSStatus AudioQueueFreeBuffer(AudioQueueRef queue, AudioQueueBufferRef buffer);
OSStatus AudioQueueEnqueueBuffer(AudioQueueRef queue, AudioQueueBufferRef buffer, UInt32 packets, const AudioStreamPacketDescription *_Nullable descriptions);
OSStatus AudioQueueEnqueueBufferWithParameters(AudioQueueRef queue, AudioQueueBufferRef buffer, UInt32 packets, const AudioStreamPacketDescription *_Nullable descriptions,
                                               UInt32 trimAtStart, UInt32 trimAtEnd, UInt32 parameters, const AudioQueueParameterEvent *_Nullable values,
                                               const AudioTimeStamp *_Nullable start, AudioTimeStamp *_Nullable actualStart);
OSStatus AudioQueuePrime(AudioQueueRef queue, UInt32 frames, UInt32 *_Nullable prepared);
OSStatus AudioQueueStart(AudioQueueRef queue, const AudioTimeStamp *_Nullable start);
OSStatus AudioQueuePause(AudioQueueRef queue);
OSStatus AudioQueueFlush(AudioQueueRef queue);
OSStatus AudioQueueReset(AudioQueueRef queue);
OSStatus AudioQueueStop(AudioQueueRef queue, Boolean immediate);
OSStatus AudioQueueGetCurrentTime(AudioQueueRef queue, AudioQueueTimelineRef _Nullable timeline, AudioTimeStamp *_Nullable time, Boolean *_Nullable discontinuity);
OSStatus AudioQueueSetParameter(AudioQueueRef queue, AudioQueueParameterID parameter, AudioQueueParameterValue value);
OSStatus AudioQueueGetParameter(AudioQueueRef queue, AudioQueueParameterID parameter, AudioQueueParameterValue *value);
OSStatus AudioQueueGetPropertySize(AudioQueueRef queue, AudioQueuePropertyID property, UInt32 *size);
OSStatus AudioQueueGetProperty(AudioQueueRef queue, AudioQueuePropertyID property, void *out, UInt32 *size);
OSStatus AudioQueueSetProperty(AudioQueueRef queue, AudioQueuePropertyID property, const void *value, UInt32 size);
OSStatus AudioQueueAddPropertyListener(AudioQueueRef queue, AudioQueuePropertyID property, AudioQueuePropertyListenerProc listener, void *_Nullable context);
OSStatus AudioQueueRemovePropertyListener(AudioQueueRef queue, AudioQueuePropertyID property, AudioQueuePropertyListenerProc listener, void *_Nullable context);

/* ---- system sounds ---- */

typedef UInt32 SystemSoundID, AudioServicesPropertyID;
typedef void (*AudioServicesSystemSoundCompletionProc)(SystemSoundID sound, void *_Nullable context);
enum { kSystemSoundID_UserPreferredAlert = 0x1000, kSystemSoundID_FlashScreen = 0xffe, kSystemSoundID_Vibrate = 0xfff, kUserPreferredAlert = kSystemSoundID_UserPreferredAlert };
enum { kAudioServicesPropertyIsUISound = 'isui', kAudioServicesPropertyCompletePlaybackIfAppDies = 'ifdi' };
enum {
    kAudioServicesNoError = 0, kAudioServicesUnsupportedPropertyError = 'pty?', kAudioServicesBadPropertySizeError = '!siz', kAudioServicesBadSpecifierSizeError = '!spc',
    kAudioServicesSystemSoundUnspecifiedError = -1500, kAudioServicesSystemSoundClientTimedOutError = -1501, kAudioServicesSystemSoundExceededMaximumDurationError = -1502,
};
OSStatus AudioServicesCreateSystemSoundID(CFURLRef url, SystemSoundID *out);
OSStatus AudioServicesDisposeSystemSoundID(SystemSoundID sound);
void AudioServicesPlaySystemSound(SystemSoundID sound);
void AudioServicesPlayAlertSound(SystemSoundID sound);
void AudioServicesPlaySystemSoundWithCompletion(SystemSoundID sound, void (^_Nullable completion)(void));
void AudioServicesPlayAlertSoundWithCompletion(SystemSoundID sound, void (^_Nullable completion)(void));
OSStatus AudioServicesAddSystemSoundCompletion(SystemSoundID sound, CFRunLoopRef _Nullable loop, CFStringRef _Nullable mode,
                                               AudioServicesSystemSoundCompletionProc completion, void *_Nullable context);
void AudioServicesRemoveSystemSoundCompletion(SystemSoundID sound);
OSStatus AudioServicesGetPropertyInfo(AudioServicesPropertyID property, UInt32 specifierSize, const void *_Nullable specifier, UInt32 *_Nullable size, Boolean *_Nullable writable);
OSStatus AudioServicesGetProperty(AudioServicesPropertyID property, UInt32 specifierSize, const void *_Nullable specifier, UInt32 *size, void *_Nullable out);
OSStatus AudioServicesSetProperty(AudioServicesPropertyID property, UInt32 specifierSize, const void *_Nullable specifier, UInt32 size, const void *value);

#ifdef __cplusplus
}
#endif
#pragma clang assume_nonnull end
#endif
