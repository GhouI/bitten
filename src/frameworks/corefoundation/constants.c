/* CoreFoundation's string constants, version number and list of encodings. */
#define _GNU_SOURCE

#include "cf_internal.h"

#define CF_STRING_CONSTANT(name) \
    const struct cf_string *d_##name; \
    DX_EXPORT("_" #name, &d_##name)

#define CF_STRING_CONSTANT_LINE(name, ...) CF_STRING_CONSTANT(name);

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

/* Keys of files and volumes, by the names Foundation has for them. */
#define URL_NAMES(X) \
    X(AddedToDirectoryDateKey) X(ApplicationIsScriptableKey) X(AttributeModificationDateKey) X(CanonicalPathKey) X(ContentAccessDateKey) \
    X(ContentModificationDateKey) X(CreationDateKey) X(CustomIconKey) X(DirectoryEntryCountKey) X(DocumentIdentifierKey) X(EffectiveIconKey) \
    X(FileAllocatedSizeKey) X(FileContentIdentifierKey) X(FileIdentifierKey) X(FileProtectionComplete) X(FileProtectionCompleteUnlessOpen) \
    X(FileProtectionCompleteUntilFirstUserAuthentication) X(FileProtectionCompleteWhenUserInactive) X(FileProtectionKey) \
    X(FileProtectionNone) X(FileResourceIdentifierKey) X(FileResourceTypeBlockSpecial) X(FileResourceTypeCharacterSpecial) \
    X(FileResourceTypeDirectory) X(FileResourceTypeKey) X(FileResourceTypeNamedPipe) X(FileResourceTypeRegular) X(FileResourceTypeSocket) \
    X(FileResourceTypeSymbolicLink) X(FileResourceTypeUnknown) X(FileSizeKey) X(GenerationIdentifierKey) X(HasHiddenExtensionKey) \
    X(IsApplicationKey) X(IsExcludedFromBackupKey) X(IsExecutableKey) X(IsMountTriggerKey) X(IsPurgeableKey) X(IsReadableKey) X(IsSparseKey) \
    X(IsSystemImmutableKey) X(IsUbiquitousItemKey) X(IsUserImmutableKey) X(IsWritableKey) X(KeysOfUnsetValuesKey) X(LabelColorKey) \
    X(LabelNumberKey) X(LinkCountKey) X(LocalizedLabelKey) X(LocalizedTypeDescriptionKey) X(MayHaveExtendedAttributesKey) \
    X(MayShareFileContentKey) X(ParentDirectoryURLKey) X(PreferredIOBlockSizeKey) X(TagNamesKey) X(TotalFileAllocatedSizeKey) \
    X(TotalFileSizeKey) X(TypeIdentifierKey) X(UbiquitousItemDownloadingErrorKey) X(UbiquitousItemDownloadingStatusCurrent) \
    X(UbiquitousItemDownloadingStatusDownloaded) X(UbiquitousItemDownloadingStatusKey) X(UbiquitousItemDownloadingStatusNotDownloaded) \
    X(UbiquitousItemHasUnresolvedConflictsKey) X(UbiquitousItemIsDownloadedKey) X(UbiquitousItemIsDownloadingKey) \
    X(UbiquitousItemIsExcludedFromSyncKey) X(UbiquitousItemIsSyncPausedKey) X(UbiquitousItemIsUploadedKey) X(UbiquitousItemIsUploadingKey) \
    X(UbiquitousItemPercentDownloadedKey) X(UbiquitousItemPercentUploadedKey) X(UbiquitousItemSupportedSyncControlsKey) \
    X(UbiquitousItemUploadingErrorKey) X(VolumeAvailableCapacityForImportantUsageKey) X(VolumeAvailableCapacityForOpportunisticUsageKey) \
    X(VolumeCreationDateKey) X(VolumeIdentifierKey) X(VolumeIsAutomountedKey) X(VolumeIsBrowsableKey) X(VolumeIsEncryptedKey) \
    X(VolumeIsInternalKey) X(VolumeIsJournalingKey) X(VolumeIsRootFileSystemKey) X(VolumeLocalizedFormatDescriptionKey) \
    X(VolumeMaximumFileSizeKey) X(VolumeMountFromLocationKey) X(VolumeResourceCountKey) X(VolumeSubtypeKey) \
    X(VolumeSupportsAccessPermissionsKey) X(VolumeSupportsAdvisoryFileLockingKey) X(VolumeSupportsCasePreservedNamesKey) \
    X(VolumeSupportsCompressionKey) X(VolumeSupportsExclusiveRenamingKey) X(VolumeSupportsExtendedSecurityKey) \
    X(VolumeSupportsFileCloningKey) X(VolumeSupportsFileProtectionKey) X(VolumeSupportsHardLinksKey) X(VolumeSupportsImmutableFilesKey) \
    X(VolumeSupportsJournalingKey) X(VolumeSupportsPersistentIDsKey) X(VolumeSupportsRenamingKey) X(VolumeSupportsRootDirectoryDatesKey) \
    X(VolumeSupportsSparseFilesKey) X(VolumeSupportsSwapRenamingKey) X(VolumeSupportsSymbolicLinksKey) X(VolumeSupportsVolumeSizesKey) \
    X(VolumeSupportsZeroRunsKey) X(VolumeTypeNameKey) X(VolumeURLForRemountingKey) X(VolumeUUIDStringKey)
#define URL_CONSTANT(name) CF_STRING_CONSTANT(kCFURL##name);
URL_NAMES(URL_CONSTANT)
/* Constants that are their own names. */
#define OWN_NAMES(X) \
    X(kCFErrorDomainCFNetwork) X(kCFSocketCommandKey) X(kCFSocketErrorKey) X(kCFSocketNameKey) X(kCFSocketRegisterCommand) \
    X(kCFSocketResultKey) X(kCFSocketRetrieveCommand) X(kCFSocketValueKey) X(kCFStreamPropertyAppendToFile) X(kCFStreamPropertyDataWritten) \
    X(kCFStreamPropertySOCKSPassword) X(kCFStreamPropertySOCKSProxy) \
    X(kCFStreamPropertySOCKSUser) X(kCFStreamPropertySOCKSVersion) X(kCFStreamPropertyShouldCloseNativeSocket) \
    X(kCFStreamPropertySocketNativeHandle) X(kCFStreamPropertySocketRemoteHostName) X(kCFStreamPropertySocketRemotePortNumber) \
    X(kCFStreamPropertySocketSecurityLevel) X(kCFStreamSocketSOCKSVersion4) X(kCFStreamSocketSOCKSVersion5) X(kCFURLFileDirectoryContents) \
    X(kCFURLFileExists) X(kCFURLFileLastModificationTime) X(kCFURLFileLength) X(kCFURLFileOwnerID) X(kCFURLFilePOSIXMode) \
    X(kCFURLHTTPStatusCode) X(kCFURLHTTPStatusLine) \
    X(kCFXMLTreeErrorDescription) X(kCFXMLTreeErrorLineNumber) X(kCFXMLTreeErrorLocation) \
    X(kCFXMLTreeErrorStatusCode)
OWN_NAMES(CF_STRING_CONSTANT_LINE)
#define NAMED(X) \
    X(kCFPlugInDynamicRegisterFunctionKey, "CFPlugInDynamicRegisterFunction") \
    X(kCFPlugInDynamicRegistrationKey, "CFPlugInDynamicRegistration") X(kCFPlugInFactoriesKey, "CFPlugInFactories") \
    X(kCFPlugInTypesKey, "CFPlugInTypes") X(kCFPlugInUnloadFunctionKey, "CFPlugInUnloadFunction") \
    X(kCFStreamPropertySOCKSProxyHost, "SOCKSProxy") X(kCFStreamPropertySOCKSProxyPort, "SOCKSPort") \
    X(kCFUserNotificationAlertAccessibilityIdentifierKey, "AlertAccessibilityIdentifier") \
    X(kCFUserNotificationAlertHeaderKey, "AlertHeader") X(kCFUserNotificationAlertMessageKey, "AlertMessage") \
    X(kCFUserNotificationAlertTopMostKey, "AlertTopMost") \
    X(kCFUserNotificationAlternateButtonAccessibilityIdentifierKey, "AlternateButtonAccessibilityIdentifier") \
    X(kCFUserNotificationAlternateButtonTitleKey, "AlternateButtonTitle") X(kCFUserNotificationCheckBoxTitlesKey, "CheckBoxTitles") \
    X(kCFUserNotificationDefaultButtonAccessibilityIdentifierKey, "DefaultButtonAccessibilityIdentifier") \
    X(kCFUserNotificationDefaultButtonTitleKey, "DefaultButtonTitle") X(kCFUserNotificationIconURLKey, "IconURL") \
    X(kCFUserNotificationKeyboardTypesKey, "KeyboardTypes") X(kCFUserNotificationLocalizationURLKey, "LocalizationURL") \
    X(kCFUserNotificationOtherButtonAccessibilityIdentifierKey, "OtherButtonAccessibilityIdentifier") \
    X(kCFUserNotificationOtherButtonTitleKey, "OtherButtonTitle") X(kCFUserNotificationPopUpSelectionKey, "PopUpSelection") \
    X(kCFUserNotificationPopUpTitlesKey, "PopUpTitles") X(kCFUserNotificationProgressIndicatorValueKey, "ProgressIndicatorValue") \
    X(kCFUserNotificationSoundURLKey, "SoundURL") X(kCFUserNotificationTextFieldTitlesKey, "TextFieldTitles") \
    X(kCFUserNotificationTextFieldValuesKey, "TextFieldValues") \
    X(kCFBuddhistCalendar, "buddhist") X(kCFChineseCalendar, "chinese") X(kCFErrorFilePathKey, "NSFilePath") \
    X(kCFErrorLocalizedFailureKey, "NSLocalizedFailure") X(kCFErrorLocalizedRecoverySuggestionKey, "NSLocalizedRecoverySuggestion") \
    X(kCFErrorURLKey, "NSURL") X(kCFErrorUnderlyingErrorKey, "NSUnderlyingError") X(kCFGregorianCalendar, "gregorian") \
    X(kCFHebrewCalendar, "hebrew") X(kCFISO8601Calendar, "iso8601") X(kCFIndianCalendar, "indian") X(kCFIslamicCalendar, "islamic") \
    X(kCFIslamicCivilCalendar, "islamic-civil") X(kCFIslamicTabularCalendar, "islamic-tbla") \
    X(kCFIslamicUmmAlQuraCalendar, "islamic-umalqura") X(kCFLocaleCalendar, "kCFLocaleCalendarKey") \
    X(kCFLocaleCollationIdentifier, "collation") X(kCFLocaleExemplarCharacterSet, "kCFLocaleExemplarCharacterSetKey") \
    X(kCFPersianCalendar, "persian") X(kCFRepublicOfChinaCalendar, "roc") X(kCFStringTransformFullwidthHalfwidth, "Fullwidth-Halfwidth") \
    X(kCFStringTransformHiraganaKatakana, "Hiragana-Katakana") X(kCFStringTransformLatinArabic, "Latin-Arabic") \
    X(kCFStringTransformLatinCyrillic, "Latin-Cyrillic") X(kCFStringTransformLatinGreek, "Latin-Greek") \
    X(kCFStringTransformLatinHangul, "Latin-Hangul") X(kCFStringTransformLatinHebrew, "Latin-Hebrew") \
    X(kCFStringTransformLatinHiragana, "Latin-Hiragana") X(kCFStringTransformLatinKatakana, "Latin-Katakana") \
    X(kCFStringTransformLatinThai, "Latin-Thai") X(kCFStringTransformMandarinLatin, "Han-Latin") \
    X(kCFStringTransformStripCombiningMarks, "Strip Combining Marks") X(kCFStringTransformStripDiacritics, "Strip Diacritics") \
    X(kCFStringTransformToLatin, "Any-Latin") X(kCFStringTransformToUnicodeName, "Any-Name") X(kCFStringTransformToXMLHex, "Any-Hex/XML") \
    X(kCFTimeZoneSystemTimeZoneDidChangeNotification, "NSSystemTimeZoneDidChangeNotification") X(kCFURLPathKey, "_NSURLPathKey")
NAMED(CF_STRING_CONSTANT_LINE)

__attribute__((constructor)) static void cf_init_strings(void) {
#define URL_VALUE(name) d_kCFURL##name = d___CFStringMakeConstantString("NSURL" #name);
    URL_NAMES(URL_VALUE)
#define OWN_VALUE(name) d_##name = d___CFStringMakeConstantString(#name);
    OWN_NAMES(OWN_VALUE)
#define NAMED_VALUE(name, value) d_##name = d___CFStringMakeConstantString(value);
    NAMED(NAMED_VALUE)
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

const int32_t d_kCFStreamErrorDomainSOCKS = 5, d_kCFStreamErrorDomainSSL = 3;
DX_EXPORT("_kCFStreamErrorDomainSOCKS", &d_kCFStreamErrorDomainSOCKS);
DX_EXPORT("_kCFStreamErrorDomainSSL", &d_kCFStreamErrorDomainSSL);
