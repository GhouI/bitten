/* Shared by the files of one CoreFoundation type each: date.c, error.c,
 * locale.c, uuid.c, url.c, url_resources.c and constants.c. */
#ifndef BITTEN_CF_INTERNAL_H
#define BITTEN_CF_INTERNAL_H
#include "cf.h"

struct cf_url {
    struct cf_object base;
    struct cf_string *string;
    const struct cf_url *relative_to;
};

/* uuid.c */
extern const char cf_hex[];
int cf_hex_value(unsigned char c);

/* url.c */
struct cf_url *cf_file_url(const void *allocator, const char *path, Boolean dir, const struct cf_url *base);
/* url_resources.c: by its extension, and Finder's flags of a file. */
Boolean cf_is_package_name(const char *name);
enum { FINDER_INVISIBLE = 0x4000 };
unsigned cf_finder_flags(const char *host_path);
char *cf_url_path(const struct cf_url *url, Boolean resolve);
struct cf_url *d_CFURLCreateFromFileSystemRepresentation(const void *allocator, const uint8_t *buf, CFIndex bufLen, Boolean isDirectory);

/* file_security.c */
const void *cf_file_security(uint32_t owner, uint32_t group, uint16_t mode);

/* constants.c */
extern const struct cf_string *d_kCFErrorDescriptionKey,
    *d_kCFErrorLocalizedFailureReasonKey,
    *d_kCFErrorLocalizedRecoverySuggestionKey,
    *d_kCFLocaleAlternateQuotationBeginDelimiterKey,
    *d_kCFLocaleAlternateQuotationEndDelimiterKey,
    *d_kCFLocaleCountryCode,
    *d_kCFLocaleCurrencyCode,
    *d_kCFLocaleCurrencySymbol,
    *d_kCFLocaleDecimalSeparator,
    *d_kCFLocaleGroupingSeparator,
    *d_kCFLocaleIdentifier,
    *d_kCFLocaleLanguageCode,
    *d_kCFLocaleMeasurementSystem,
    *d_kCFLocaleQuotationBeginDelimiterKey,
    *d_kCFLocaleQuotationEndDelimiterKey,
    *d_kCFLocaleScriptCode,
    *d_kCFLocaleUsesMetricSystem,
    *d_kCFURLFileSecurityKey,
    *d_kCFURLIsAliasFileKey,
    *d_kCFURLIsDirectoryKey,
    *d_kCFURLIsHiddenKey,
    *d_kCFURLIsPackageKey,
    *d_kCFURLIsRegularFileKey,
    *d_kCFURLIsSymbolicLinkKey,
    *d_kCFURLIsVolumeKey,
    *d_kCFURLLocalizedNameKey,
    *d_kCFURLNameKey,
    *d_kCFURLVolumeAvailableCapacityKey,
    *d_kCFURLVolumeIsEjectableKey,
    *d_kCFURLVolumeIsLocalKey,
    *d_kCFURLVolumeIsRemovableKey,
    *d_kCFURLVolumeIsReadOnlyKey,
    *d_kCFURLVolumeLocalizedNameKey,
    *d_kCFURLVolumeNameKey,
    *d_kCFURLVolumeSupportsCaseSensitiveNamesKey,
    *d_kCFURLVolumeTotalCapacityKey,
    *d_kCFURLVolumeURLKey, *d_kCFURLVolumeIsInternalKey;

#endif
