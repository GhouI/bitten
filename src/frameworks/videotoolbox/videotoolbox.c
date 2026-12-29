/* VideoToolbox capability probing and session creation.
 *
 * The Linux host does not expose Apple VideoToolbox hardware codecs. Report
 * accurate capability queries (no hardware decode, empty encoder list, and
 * documented kVTCouldNotFindVideo{Encoder,Decoder}Err) so macOS media apps,
 * browsers, and transcoders cleanly fall back to their software pipelines.
 *
 * No compression or decompression session ever comes into being, so whatever
 * is passed as one is invalid. Pixel transfer sessions are in transfer.c. */
#include "../coremedia/cm.h"

enum {
    kVTPropertyNotSupportedErr     = -12900,
    kVTParameterErr                = -12902,
    kVTInvalidSessionErr           = -12903,
    kVTAllocationFailedErr         = -12904,
    kVTCouldNotFindVideoDecoderErr = -12906,
    kVTCouldNotCreateInstanceErr   = -12907,
    kVTCouldNotFindVideoEncoderErr = -12908,
};

#define VT_CONST_LIST(X)                                                                           \
    X(kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder,                         \
      "RequireHardwareAcceleratedVideoEncoder")                                                    \
    X(kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder,                          \
      "EnableHardwareAcceleratedVideoEncoder")                                                     \
    X(kVTVideoEncoderSpecification_EncoderID, "EncoderID")                                         \
    X(kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder,                         \
      "RequireHardwareAcceleratedVideoDecoder")                                                    \
    X(kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder,                          \
      "EnableHardwareAcceleratedVideoDecoder")                                                     \
    X(kVTCompressionPropertyKey_ProfileLevel, "ProfileLevel")                                      \
    X(kVTProfileLevel_H264_Baseline_3_0, "H264_Baseline_3_0") X(kVTProfileLevel_H264_Baseline_3_1, "H264_Baseline_3_1") \
    X(kVTProfileLevel_H264_Baseline_3_2, "H264_Baseline_3_2") X(kVTProfileLevel_H264_Baseline_4_0, "H264_Baseline_4_0") \
    X(kVTProfileLevel_H264_Baseline_4_1, "H264_Baseline_4_1") X(kVTProfileLevel_H264_Baseline_4_2, "H264_Baseline_4_2") \
    X(kVTProfileLevel_H264_Baseline_5_0, "H264_Baseline_5_0") X(kVTProfileLevel_H264_Baseline_5_1, "H264_Baseline_5_1") \
    X(kVTProfileLevel_H264_Baseline_5_2, "H264_Baseline_5_2") X(kVTProfileLevel_H264_Main_3_0, "H264_Main_3_0") \
    X(kVTProfileLevel_H264_Main_3_1, "H264_Main_3_1") X(kVTProfileLevel_H264_Main_3_2, "H264_Main_3_2") \
    X(kVTProfileLevel_H264_Main_4_0, "H264_Main_4_0") X(kVTProfileLevel_H264_Main_4_1, "H264_Main_4_1") \
    X(kVTProfileLevel_H264_Main_4_2, "H264_Main_4_2") X(kVTProfileLevel_H264_Main_5_0, "H264_Main_5_0") \
    X(kVTProfileLevel_H264_Main_5_1, "H264_Main_5_1") X(kVTProfileLevel_H264_Main_5_2, "H264_Main_5_2") \
    X(kVTProfileLevel_H264_High_3_0, "H264_High_3_0") X(kVTProfileLevel_H264_High_3_1, "H264_High_3_1") \
    X(kVTProfileLevel_H264_High_3_2, "H264_High_3_2") X(kVTProfileLevel_H264_High_4_0, "H264_High_4_0") \
    X(kVTProfileLevel_H264_High_4_1, "H264_High_4_1") X(kVTProfileLevel_H264_High_4_2, "H264_High_4_2") \
    X(kVTProfileLevel_H264_High_5_0, "H264_High_5_0") X(kVTProfileLevel_H264_High_5_1, "H264_High_5_1") \
    X(kVTProfileLevel_H264_High_5_2, "H264_High_5_2") \
    X(kVTProfileLevel_H264_Baseline_AutoLevel, "H264_Baseline_AutoLevel")                          \
    X(kVTProfileLevel_H264_Main_AutoLevel, "H264_Main_AutoLevel")                                  \
    X(kVTProfileLevel_H264_High_AutoLevel, "H264_High_AutoLevel")                                  \
    X(kVTProfileLevel_HEVC_Main_AutoLevel, "HEVC_Main_AutoLevel")                                  \
    X(kVTProfileLevel_HEVC_Main10_AutoLevel, "HEVC_Main10_AutoLevel") \
    X(kVTCompressionPropertyKey_AllowFrameReordering, "AllowFrameReordering") \
    X(kVTCompressionPropertyKey_AllowTemporalCompression, "AllowTemporalCompression") \
    X(kVTCompressionPropertyKey_AverageBitRate, "AverageBitRate") \
    X(kVTCompressionPropertyKey_ColorPrimaries, "ColorPrimaries") \
    X(kVTCompressionPropertyKey_ContentLightLevelInfo, "ContentLightLevelInfo") \
    X(kVTCompressionPropertyKey_DataRateLimits, "DataRateLimits") \
    X(kVTCompressionPropertyKey_EncoderID, "EncoderID") \
    X(kVTCompressionPropertyKey_ExpectedFrameRate, "ExpectedFrameRate") \
    X(kVTCompressionPropertyKey_FieldCount, "FieldCount") \
    X(kVTCompressionPropertyKey_FieldDetail, "FieldDetail") \
    X(kVTCompressionPropertyKey_H264EntropyMode, "H264EntropyMode") \
    X(kVTCompressionPropertyKey_MasteringDisplayColorVolume, "MasteringDisplayColorVolume") \
    X(kVTCompressionPropertyKey_MaxFrameDelayCount, "MaxFrameDelayCount") \
    X(kVTCompressionPropertyKey_MaxH264SliceBytes, "MaxH264SliceBytes") \
    X(kVTCompressionPropertyKey_MaxKeyFrameInterval, "MaxKeyFrameInterval") \
    X(kVTCompressionPropertyKey_MultiPassStorage, "MultiPassStorage") \
    X(kVTCompressionPropertyKey_PixelAspectRatio, "PixelAspectRatio") \
    X(kVTCompressionPropertyKey_Quality, "Quality") \
    X(kVTCompressionPropertyKey_RealTime, "RealTime") \
    X(kVTCompressionPropertyKey_TransferFunction, "TransferFunction") \
    X(kVTCompressionPropertyKey_YCbCrMatrix, "YCbCrMatrix") \
    X(kVTEncodeFrameOptionKey_ForceKeyFrame, "ForceKeyFrame") \
    X(kVTH264EntropyMode_CABAC, "CABAC") \
    X(kVTH264EntropyMode_CAVLC, "CAVLC") \
    X(kVTPropertySupportedValueListKey, "PropertySupportedValueList") \
    X(kVTCompressionPropertyKey_SuggestedLookAheadFrameCount, "SuggestedLookAheadFrameCount") \
    X(kVTCompressionPropertyKey_SpatialAdaptiveQPLevel, "SpatialAdaptiveQPLevel") \
    X(kVTCompressionPropertyKey_ReferenceBufferCount, "ReferenceBufferCount") \
    X(kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, "PrioritizeEncodingSpeedOverQuality") \
    X(kVTCompressionPropertyKey_PreserveDynamicHDRMetadata, "PreserveDynamicHDRMetadata") \
    X(kVTCompressionPropertyKey_MinAllowedFrameQP, "MinAllowedFrameQP") \
    X(kVTCompressionPropertyKey_MaxAllowedFrameQP, "MaxAllowedFrameQP") \
    X(kVTCompressionPropertyKey_HDRMetadataInsertionMode, "HDRMetadataInsertionMode") \
    X(kVTVideoEncoderSpecification_RequiredEncoderGPURegistryID, "RequiredEncoderGPURegistryID") \
    X(kVTVideoEncoderSpecification_PreferredEncoderGPURegistryID, "PreferredEncoderGPURegistryID") \
    X(kVTVideoDecoderSpecification_RequiredDecoderGPURegistryID, "RequiredDecoderGPURegistryID") \
    X(kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, "MaxKeyFrameIntervalDuration") \
    X(kVTCompressionPropertyKey_BaseLayerFrameRate, "BaseLayerFrameRate") \
    X(kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder, "UsingHardwareAcceleratedVideoEncoder") \
    X(kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder, "UsingHardwareAcceleratedVideoDecoder") \
    X(kVTDecompressionPropertyKey_RealTime, "RealTime") \
    X(kVTDecompressionPropertyKey_ThreadCount, "ThreadCount") \
    X(kVTDecompressionPropertyKey_FieldMode, "FieldMode") \
    X(kVTDecompressionProperty_FieldMode_BothFields, "BothFields") \
    X(kVTDecompressionProperty_FieldMode_TopFieldOnly, "TopFieldOnly") \
    X(kVTDecompressionProperty_FieldMode_BottomFieldOnly, "BottomFieldOnly") \
    X(kVTDecompressionProperty_FieldMode_SingleField, "SingleField") \
    X(kVTDecompressionProperty_FieldMode_DeinterlaceFields, "DeinterlaceFields") \
    X(kVTDecompressionPropertyKey_DeinterlaceMode, "DeinterlaceMode") \
    X(kVTDecompressionProperty_DeinterlaceMode_VerticalFilter, "VerticalFilter") \
    X(kVTDecompressionProperty_DeinterlaceMode_Temporal, "Temporal") \
    X(kVTProfileLevel_HEVC_Main42210_AutoLevel, "HEVC_Main42210_AutoLevel") \
    X(kVTVideoEncoderList_CodecType, "CodecType") \
    X(kVTVideoEncoderList_EncoderID, "EncoderID") \
    X(kVTVideoEncoderList_CodecName, "CodecName") \
    X(kVTVideoEncoderList_EncoderName, "EncoderName") \
    X(kVTVideoEncoderList_DisplayName, "DisplayName") \
    X(kVTPropertyTypeKey, "PropertyType") \
    X(kVTPropertyReadWriteStatusKey, "PropertyReadWriteStatus") \
    X(kVTPropertySupportedValueMinimumKey, "PropertySupportedValueMinimum") \
    X(kVTPropertySupportedValueMaximumKey, "PropertySupportedValueMaximum") \
    X(kVTVideoEncoderSpecification_EnableLowLatencyRateControl, "EnableLowLatencyRateControl") \
    X(kVTCompressionPropertyKey_BaseLayerFrameRateFraction, "BaseLayerFrameRateFraction") \
    X(kVTCompressionPropertyKey_CalculateMeanSquaredError, "CalculateMeanSquaredError") \
    X(kVTCompressionPropertyKey_MoreFramesBeforeStart, "MoreFramesBeforeStart") \
    X(kVTCompressionPropertyKey_MoreFramesAfterEnd, "MoreFramesAfterEnd") \
    X(kVTCompressionPropertyKey_OutputBitDepth, "OutputBitDepth") \
    X(kVTCompressionPropertyKey_PixelTransferProperties, "PixelTransferProperties") \
    X(kVTEncodeFrameOptionKey_BaseFrameQP, "BaseFrameQP") \
    X(kVTProfileLevel_H264_Baseline_1_3, "H264_Baseline_1_3") \
    X(kVTSampleAttachmentKey_QualityMetrics, "QualityMetrics") \
    X(kVTSampleAttachmentQualityMetricsKey_LumaMeanSquaredError, "LumaMeanSquaredError") \
    X(kVTSampleAttachmentQualityMetricsKey_ChromaBlueMeanSquaredError, "ChromaBlueMeanSquaredError") \
    X(kVTSampleAttachmentQualityMetricsKey_ChromaRedMeanSquaredError, "ChromaRedMeanSquaredError") \
    X(kVTHDRMetadataInsertionMode_None, "None") \
    X(kVTHDRMetadataInsertionMode_Auto, "Auto")

#define VT_DECL(sym, val)                                                                          \
    static const struct cf_string *d_##sym;                                                        \
    DX_EXPORT("_" #sym, &d_##sym);
VT_CONST_LIST(VT_DECL)
#undef VT_DECL

__attribute__((constructor)) static void vt_constants_init(void) {
#define VT_INIT(sym, val) d_##sym = d___CFStringMakeConstantString(val);
    VT_CONST_LIST(VT_INIT)
#undef VT_INIT
}

static int32_t d_VTCopySupportedPropertyDictionaryForEncoder(
    int32_t width, int32_t height, uint32_t codec, const struct cf_dict *specification,
    const struct cf_string **encoder_id, const struct cf_dict **properties) {
    if (encoder_id) *encoder_id = NULL;
    if (properties) *properties = NULL;
    return kVTCouldNotFindVideoEncoderErr;
}
DX_FN(VTCopySupportedPropertyDictionaryForEncoder);

static int32_t d_VTCopyVideoEncoderList(const struct cf_dict *options,
                                        struct cf_array **encoders_out) {
    if (!encoders_out) return kVTParameterErr;
    *encoders_out = d_CFArrayCreate(NULL, NULL, 0, &d_kCFTypeArrayCallBacks);
    return *encoders_out ? 0 : kVTAllocationFailedErr;
}
DX_FN(VTCopyVideoEncoderList);

static Boolean d_VTIsHardwareDecodeSupported(uint32_t codec) {
    return 0;
}
DX_FN(VTIsHardwareDecodeSupported);

static int32_t d_VTCompressionSessionCreate(
    const void *allocator, int32_t width, int32_t height, uint32_t codec,
    const struct cf_dict *encoder_spec, const struct cf_dict *source_attrs,
    const void *compressed_allocator, void *output_cb, void *refcon, void **session_out) {
    if (session_out) *session_out = NULL;
    return kVTCouldNotFindVideoEncoderErr;
}
DX_FN(VTCompressionSessionCreate);

static int32_t d_VTDecompressionSessionCreate(
    const void *allocator, const void *format_desc, const struct cf_dict *decoder_spec,
    const struct cf_dict *dest_attrs, const void *output_cb, void **session_out) {
    if (session_out) *session_out = NULL;
    return kVTCouldNotFindVideoDecoderErr;
}
DX_FN(VTDecompressionSessionCreate);

static void d_VTCompressionSessionInvalidate(void *session) { (void)session; }
DX_FN(VTCompressionSessionInvalidate);

static void d_VTDecompressionSessionInvalidate(void *session) { (void)session; }
DX_FN(VTDecompressionSessionInvalidate);

static int32_t no_session(void) { return kVTInvalidSessionErr; }
DX_EXPORT("_VTCompressionSessionPrepareToEncodeFrames", no_session);
DX_EXPORT("_VTCompressionSessionEncodeFrame", no_session);
DX_EXPORT("_VTCompressionSessionEncodeFrameWithOutputHandler", no_session);
DX_EXPORT("_VTCompressionSessionCompleteFrames", no_session);
DX_EXPORT("_VTCompressionSessionBeginPass", no_session);
DX_EXPORT("_VTCompressionSessionEndPass", no_session);
DX_EXPORT("_VTCompressionSessionGetTimeRangesForNextPass", no_session);
DX_EXPORT("_VTDecompressionSessionDecodeFrame", no_session);
DX_EXPORT("_VTDecompressionSessionDecodeFrameWithOutputHandler", no_session);
DX_EXPORT("_VTDecompressionSessionFinishDelayedFrames", no_session);
DX_EXPORT("_VTDecompressionSessionWaitForAsynchronousFrames", no_session);

static void *d_VTCompressionSessionGetPixelBufferPool(void *session) { return NULL; }
DX_FN(VTCompressionSessionGetPixelBufferPool);

static Boolean d_VTDecompressionSessionCanAcceptFormatDescription(void *session, const void *format) { return 0; }
DX_FN(VTDecompressionSessionCanAcceptFormatDescription);

/* Multi-pass storage is a file that an encoder writes and there is none to write it. */
static int32_t d_VTMultiPassStorageCreate(const void *allocator, const void *url, cm_time_range range,
                                          const struct cf_dict *options, void **out) {
    if (!out) return kVTParameterErr;
    *out = NULL;
    return kVTCouldNotCreateInstanceErr;
}
DX_FN(VTMultiPassStorageCreate);
static int32_t d_VTMultiPassStorageClose(void *storage) { return kVTParameterErr; }
DX_FN(VTMultiPassStorageClose);

/* These load optional codecs where a Mac has them; here there are none to load. */
static void d_VTRegisterProfessionalVideoWorkflowVideoDecoders(void) {}
DX_FN(VTRegisterProfessionalVideoWorkflowVideoDecoders);
static void d_VTRegisterProfessionalVideoWorkflowVideoEncoders(void) {}
DX_FN(VTRegisterProfessionalVideoWorkflowVideoEncoders);
static void d_VTRegisterSupplementalVideoDecoderIfAvailable(uint32_t codec) { (void)codec; }
DX_FN(VTRegisterSupplementalVideoDecoderIfAvailable);
