/* VideoToolbox capability probing and session creation.
 *
 * The Linux host does not expose Apple VideoToolbox hardware codecs. Report
 * accurate capability queries (no hardware decode, empty encoder list, and
 * documented kVTCouldNotFindVideo{Encoder,Decoder}Err) so macOS media apps,
 * browsers, and transcoders cleanly fall back to their software pipelines. */
#include "../corefoundation/cf.h"

enum {
    kVTPropertyNotSupportedErr     = -12900,
    kVTParameterErr                = -12902,
    kVTInvalidSessionErr           = -12903,
    kVTAllocationFailedErr         = -12904,
    kVTCouldNotFindVideoDecoderErr = -12906,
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
    X(kVTProfileLevel_H264_Baseline_AutoLevel, "H264_Baseline_AutoLevel")                          \
    X(kVTProfileLevel_H264_Main_AutoLevel, "H264_Main_AutoLevel")                                  \
    X(kVTProfileLevel_H264_High_AutoLevel, "H264_High_AutoLevel")                                  \
    X(kVTProfileLevel_HEVC_Main_AutoLevel, "HEVC_Main_AutoLevel")                                  \
    X(kVTProfileLevel_HEVC_Main10_AutoLevel, "HEVC_Main10_AutoLevel")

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

static int32_t d_VTSessionSetProperty(void *session, const struct cf_string *key, const void *val) {
    if (!session) return kVTInvalidSessionErr;
    if (!key) return kVTParameterErr;
    return kVTPropertyNotSupportedErr;
}
DX_FN(VTSessionSetProperty);

static int32_t d_VTSessionCopyProperty(void *session, const struct cf_string *key,
                                       const void *allocator, void *value_out) {
    if (value_out) *(void **)value_out = NULL;
    if (!session) return kVTInvalidSessionErr;
    if (!key) return kVTParameterErr;
    return kVTPropertyNotSupportedErr;
}
DX_FN(VTSessionCopyProperty);
