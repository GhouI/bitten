/* CoreFoundation's string constants, version number and list of encodings. */
#define _GNU_SOURCE

#include "cf_internal.h"

#define CF_STRING_CONSTANT(name) \
    const struct cf_string *d_##name; \
    DX_EXPORT("_" #name, &d_##name)

const struct cf_string *d_kCFErrorDomainPOSIX;
DX_EXPORT("_kCFErrorDomainPOSIX", &d_kCFErrorDomainPOSIX);
const struct cf_string *d_kCFErrorDomainOSStatus;
DX_EXPORT("_kCFErrorDomainOSStatus", &d_kCFErrorDomainOSStatus);
CF_STRING_CONSTANT(kCFErrorDomainMach);
CF_STRING_CONSTANT(kCFErrorDomainCocoa);
const struct cf_string *d_kCFErrorLocalizedDescriptionKey;
DX_EXPORT("_kCFErrorLocalizedDescriptionKey", &d_kCFErrorLocalizedDescriptionKey);
CF_STRING_CONSTANT(kCFErrorLocalizedFailureReasonKey);
CF_STRING_CONSTANT(kCFErrorDescriptionKey);
CF_STRING_CONSTANT(kCFLocaleIdentifier);
CF_STRING_CONSTANT(kCFLocaleVariantCode);
CF_STRING_CONSTANT(kCFLocaleCalendarIdentifier);
CF_STRING_CONSTANT(kCFLocaleCollatorIdentifier);
CF_STRING_CONSTANT(kCFJapaneseCalendar);
CF_STRING_CONSTANT(kCFLocaleLanguageCode);
CF_STRING_CONSTANT(kCFLocaleCountryCode);
CF_STRING_CONSTANT(kCFLocaleScriptCode);
CF_STRING_CONSTANT(kCFLocaleDecimalSeparator);
CF_STRING_CONSTANT(kCFLocaleGroupingSeparator);
CF_STRING_CONSTANT(kCFLocaleCurrencySymbol);
CF_STRING_CONSTANT(kCFLocaleCurrencyCode);
CF_STRING_CONSTANT(kCFLocaleMeasurementSystem);
CF_STRING_CONSTANT(kCFLocaleUsesMetricSystem);
CF_STRING_CONSTANT(kCFLocaleQuotationBeginDelimiterKey);
CF_STRING_CONSTANT(kCFLocaleQuotationEndDelimiterKey);
CF_STRING_CONSTANT(kCFLocaleAlternateQuotationBeginDelimiterKey);
CF_STRING_CONSTANT(kCFLocaleAlternateQuotationEndDelimiterKey);
CF_STRING_CONSTANT(kCFURLNameKey);
CF_STRING_CONSTANT(kCFURLLocalizedNameKey);
CF_STRING_CONSTANT(kCFURLIsDirectoryKey);
CF_STRING_CONSTANT(kCFURLIsRegularFileKey);
CF_STRING_CONSTANT(kCFURLIsSymbolicLinkKey);
CF_STRING_CONSTANT(kCFURLIsVolumeKey);
CF_STRING_CONSTANT(kCFURLIsPackageKey);
CF_STRING_CONSTANT(kCFURLIsAliasFileKey);
CF_STRING_CONSTANT(kCFURLIsHiddenKey);
CF_STRING_CONSTANT(kCFURLVolumeLocalizedNameKey);
CF_STRING_CONSTANT(kCFURLVolumeNameKey);
CF_STRING_CONSTANT(kCFURLVolumeIsLocalKey);
CF_STRING_CONSTANT(kCFURLVolumeIsEjectableKey);
CF_STRING_CONSTANT(kCFURLVolumeIsRemovableKey);
CF_STRING_CONSTANT(kCFURLFileSecurityKey);
CF_STRING_CONSTANT(kCFURLVolumeIsReadOnlyKey);
CF_STRING_CONSTANT(kCFURLVolumeURLKey);
CF_STRING_CONSTANT(kCFURLVolumeTotalCapacityKey);
CF_STRING_CONSTANT(kCFURLVolumeAvailableCapacityKey);
CF_STRING_CONSTANT(kCFURLVolumeSupportsCaseSensitiveNamesKey);
CF_STRING_CONSTANT(kCFURLQuarantinePropertiesKey);

#define SECURITY_LEVELS(X) X(None) X(SSLv2) X(SSLv3) X(TLSv1) X(NegotiatedSSL)
#define LEVEL_CONSTANT(name) CF_STRING_CONSTANT(kCFStreamSocketSecurityLevel##name);
SECURITY_LEVELS(LEVEL_CONSTANT)

__attribute__((constructor)) static void cf_init_strings(void) {
    d_kCFErrorDomainPOSIX = d___CFStringMakeConstantString("NSPOSIXErrorDomain");
    d_kCFErrorDomainOSStatus = d___CFStringMakeConstantString("NSOSStatusErrorDomain");
    d_kCFErrorDomainMach = d___CFStringMakeConstantString("NSMachErrorDomain");
    d_kCFErrorDomainCocoa = d___CFStringMakeConstantString("NSCocoaErrorDomain");
    d_kCFErrorLocalizedDescriptionKey = d___CFStringMakeConstantString("NSLocalizedDescription");
    d_kCFErrorLocalizedFailureReasonKey = d___CFStringMakeConstantString("NSLocalizedFailureReason");
    d_kCFErrorDescriptionKey = d___CFStringMakeConstantString("NSDescription");
    d_kCFLocaleVariantCode = d___CFStringMakeConstantString("kCFLocaleVariantCodeKey");
    d_kCFLocaleCalendarIdentifier = d___CFStringMakeConstantString("calendar");
    d_kCFLocaleCollatorIdentifier = d___CFStringMakeConstantString("kCFLocaleCollatorIdentifierKey");
    d_kCFJapaneseCalendar = d___CFStringMakeConstantString("japanese");
    d_kCFLocaleIdentifier = d___CFStringMakeConstantString("kCFLocaleIdentifierKey");
    d_kCFLocaleLanguageCode = d___CFStringMakeConstantString("kCFLocaleLanguageCodeKey");
    d_kCFLocaleCountryCode = d___CFStringMakeConstantString("kCFLocaleCountryCodeKey");
    d_kCFLocaleScriptCode = d___CFStringMakeConstantString("kCFLocaleScriptCodeKey");
    d_kCFLocaleDecimalSeparator = d___CFStringMakeConstantString("kCFLocaleDecimalSeparatorKey");
    d_kCFLocaleGroupingSeparator = d___CFStringMakeConstantString("kCFLocaleGroupingSeparatorKey");
    d_kCFLocaleCurrencySymbol = d___CFStringMakeConstantString("kCFLocaleCurrencySymbolKey");
    d_kCFLocaleCurrencyCode = d___CFStringMakeConstantString("currency");
    d_kCFLocaleMeasurementSystem = d___CFStringMakeConstantString("kCFLocaleMeasurementSystemKey");
    d_kCFLocaleUsesMetricSystem = d___CFStringMakeConstantString("kCFLocaleUsesMetricSystemKey");
    d_kCFLocaleQuotationBeginDelimiterKey = d___CFStringMakeConstantString("kCFLocaleQuotationBeginDelimiterKey");
    d_kCFLocaleQuotationEndDelimiterKey = d___CFStringMakeConstantString("kCFLocaleQuotationEndDelimiterKey");
    d_kCFLocaleAlternateQuotationBeginDelimiterKey = d___CFStringMakeConstantString("kCFLocaleAlternateQuotationBeginDelimiterKey");
    d_kCFLocaleAlternateQuotationEndDelimiterKey = d___CFStringMakeConstantString("kCFLocaleAlternateQuotationEndDelimiterKey");
    d_kCFURLNameKey = d___CFStringMakeConstantString("NSURLNameKey");
    d_kCFURLLocalizedNameKey = d___CFStringMakeConstantString("NSURLLocalizedNameKey");
    d_kCFURLIsDirectoryKey = d___CFStringMakeConstantString("NSURLIsDirectoryKey");
    d_kCFURLIsRegularFileKey = d___CFStringMakeConstantString("NSURLIsRegularFileKey");
    d_kCFURLIsSymbolicLinkKey = d___CFStringMakeConstantString("NSURLIsSymbolicLinkKey");
    d_kCFURLIsVolumeKey = d___CFStringMakeConstantString("NSURLIsVolumeKey");
    d_kCFURLIsPackageKey = d___CFStringMakeConstantString("NSURLIsPackageKey");
    d_kCFURLIsAliasFileKey = d___CFStringMakeConstantString("NSURLIsAliasFileKey");
    d_kCFURLIsHiddenKey = d___CFStringMakeConstantString("NSURLIsHiddenKey");
    d_kCFURLVolumeLocalizedNameKey = d___CFStringMakeConstantString("NSURLVolumeLocalizedNameKey");
    d_kCFURLVolumeNameKey = d___CFStringMakeConstantString("NSURLVolumeNameKey");
    d_kCFURLVolumeIsLocalKey = d___CFStringMakeConstantString("NSURLVolumeIsLocalKey");
    d_kCFURLVolumeIsEjectableKey = d___CFStringMakeConstantString("NSURLVolumeIsEjectableKey");
    d_kCFURLVolumeIsRemovableKey = d___CFStringMakeConstantString("NSURLVolumeIsRemovableKey");
    d_kCFURLFileSecurityKey = d___CFStringMakeConstantString("NSURLFileSecurityKey");
    d_kCFURLVolumeIsReadOnlyKey = d___CFStringMakeConstantString("NSURLVolumeIsReadOnlyKey");
    d_kCFURLVolumeURLKey = d___CFStringMakeConstantString("NSURLVolumeURLKey");
    d_kCFURLVolumeTotalCapacityKey = d___CFStringMakeConstantString("NSURLVolumeTotalCapacityKey");
    d_kCFURLVolumeAvailableCapacityKey = d___CFStringMakeConstantString("NSURLVolumeAvailableCapacityKey");
    d_kCFURLVolumeSupportsCaseSensitiveNamesKey = d___CFStringMakeConstantString("NSURLVolumeSupportsCaseSensitiveNamesKey");
    d_kCFURLQuarantinePropertiesKey = d___CFStringMakeConstantString("NSURLQuarantinePropertiesKey");
#define LEVEL_VALUE(name) \
    d_kCFStreamSocketSecurityLevel##name = d___CFStringMakeConstantString("kCFStreamSocketSecurityLevel" #name);
    SECURITY_LEVELS(LEVEL_VALUE)
}

const double d_kCFCoreFoundationVersionNumber = 2400.0;
DX_EXPORT("_kCFCoreFoundationVersionNumber", &d_kCFCoreFoundationVersionNumber);

static const uint32_t cf_available_encodings[] = {0x08000100u /* UTF-8 */, 0x0600u /* ASCII */, 0x0501u /* Latin1 */, 0xffffffffu};
static const uint32_t *d_CFStringGetListOfAvailableEncodings(void) { return cf_available_encodings; }
DX_FN(CFStringGetListOfAvailableEncodings);
