/* bitten SDK: files of sound (src/frameworks/coreaudio/audio_file.c and
 * ext_audio_file.c). WAVE, MPEG-4 (AAC-LC) and ADTS files are read; none are
 * written. */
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
enum { kAudioFileReadPermission = 1, kAudioFileWritePermission = 2, kAudioFileReadWritePermission = 3 };
enum {
    kAudioFileWAVEType = 'WAVE', kAudioFileM4AType = 'm4af', kAudioFileM4BType = 'm4bf', kAudioFileMPEG4Type = 'mp4f', kAudioFileAAC_ADTSType = 'adts',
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
    kAudioFilePropertyPacketToByte = 'pkby', kAudioFilePropertyByteToPacket = 'bypk', kAudioFilePropertyInfoDictionary = 'info',
    kAudioFilePropertyPacketTableInfo = 'pnfo', kAudioFilePropertyEstimatedDuration = 'edur', kAudioFilePropertyBitRate = 'brat',
    kAudioFilePropertySourceBitDepth = 'sbtd', kAudioFilePropertyAudioTrackCount = 'atct', kAudioFilePropertyUseAudioTrack = 'uatk',
};
#define kAFInfoDictionary_ApproximateDurationInSeconds "approximate duration in seconds"
typedef struct { AudioStreamBasicDescription mASBD; UInt32 mChannelLayoutTag; } AudioFormatListItem;
typedef struct { int64_t mFrame, mPacket; UInt32 mFrameOffsetInPacket; } AudioFramePacketTranslation;
typedef struct { int64_t mByte, mPacket; UInt32 mByteOffsetInPacket, mFlags; } AudioBytePacketTranslation;
typedef struct { int64_t mNumberValidFrames; int32_t mPrimingFrames, mRemainderFrames; } AudioFilePacketTableInfo;

typedef OSStatus (*AudioFile_ReadProc)(void *context, int64_t position, UInt32 requested, void *buffer, UInt32 *actual);
typedef OSStatus (*AudioFile_WriteProc)(void *context, int64_t position, UInt32 requested, const void *buffer, UInt32 *actual);
typedef int64_t (*AudioFile_GetSizeProc)(void *context);
typedef OSStatus (*AudioFile_SetSizeProc)(void *context, int64_t size);
OSStatus AudioFileOpenURL(CFURLRef url, AudioFilePermissions permissions, AudioFileTypeID hint, AudioFileID _Nullable *_Nonnull out);
OSStatus AudioFileOpenWithCallbacks(void *_Nullable context, AudioFile_ReadProc read, AudioFile_WriteProc _Nullable write, AudioFile_GetSizeProc size,
                                    AudioFile_SetSizeProc _Nullable setSize, AudioFileTypeID hint, AudioFileID _Nullable *_Nonnull out);
OSStatus AudioFileClose(AudioFileID file);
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
};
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
OSStatus ExtAudioFileDispose(ExtAudioFileRef file);
OSStatus ExtAudioFileRead(ExtAudioFileRef file, UInt32 *frames, AudioBufferList *data);
OSStatus ExtAudioFileSeek(ExtAudioFileRef file, int64_t frame);
OSStatus ExtAudioFileTell(ExtAudioFileRef file, int64_t *frame);
OSStatus ExtAudioFileGetPropertyInfo(ExtAudioFileRef file, ExtAudioFilePropertyID property, UInt32 *_Nullable size, Boolean *_Nullable writable);
OSStatus ExtAudioFileGetProperty(ExtAudioFileRef file, ExtAudioFilePropertyID property, UInt32 *size, void *out);
OSStatus ExtAudioFileSetProperty(ExtAudioFileRef file, ExtAudioFilePropertyID property, UInt32 size, const void *value);

#ifdef __cplusplus
}
#endif
#pragma clang assume_nonnull end
#endif
