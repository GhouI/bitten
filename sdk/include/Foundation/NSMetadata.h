/* A file's metadata, as Spotlight tells it. */
#ifndef BITTEN_NSMETADATA_H
#define BITTEN_NSMETADATA_H
#import <Foundation/Foundation.h>
#pragma clang assume_nonnull begin
@interface NSMetadataItem : NSObject
- (nullable instancetype)initWithURL:(NSURL *)url;
- (nullable id)valueForAttribute:(NSString *)key;
- (nullable NSDictionary<NSString *, id> *)valuesForAttributes:(NSArray<NSString *> *)keys;
@property (readonly, copy) NSArray<NSString *> *attributes;
@end

@class NSOperationQueue, NSPredicate, NSSortDescriptor;
@protocol NSMetadataQueryDelegate;

@interface NSMetadataQueryAttributeValueTuple : NSObject
@property (readonly, copy) NSString *attribute;
@property (nullable, readonly, retain) id value;
@property (readonly) NSUInteger count;
@end

@interface NSMetadataQueryResultGroup : NSObject
@property (readonly, copy) NSString *attribute;
@property (readonly, retain) id value;
@property (nullable, readonly, copy) NSArray<NSMetadataQueryResultGroup *> *subgroups;
@property (readonly) NSUInteger resultCount;
- (id)resultAtIndex:(NSUInteger)index;
@property (readonly, copy) NSArray *results;
@end

@interface NSMetadataQuery : NSObject
@property (nullable, assign) id<NSMetadataQueryDelegate> delegate;
@property (nullable, copy) NSPredicate *predicate;
@property (copy) NSArray<NSSortDescriptor *> *sortDescriptors;
@property (copy) NSArray<NSString *> *valueListAttributes;
@property (nullable, copy) NSArray<NSString *> *groupingAttributes;
@property NSTimeInterval notificationBatchingInterval;
@property (copy) NSArray *searchScopes;
@property (nullable, copy) NSArray *searchItems;
@property (nullable, retain) NSOperationQueue *operationQueue;
- (BOOL)startQuery;
- (void)stopQuery;
@property (readonly, getter=isStarted) BOOL started;
@property (readonly, getter=isGathering) BOOL gathering;
@property (readonly, getter=isStopped) BOOL stopped;
- (void)disableUpdates;
- (void)enableUpdates;
@property (readonly) NSUInteger resultCount;
- (id)resultAtIndex:(NSUInteger)index;
- (void)enumerateResultsUsingBlock:(void (^)(id result, NSUInteger index, BOOL *stop))block;
- (void)enumerateResultsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id result, NSUInteger index, BOOL *stop))block;
@property (readonly, copy) NSArray *results;
- (NSUInteger)indexOfResult:(id)result;
@property (readonly, copy) NSDictionary<NSString *, NSArray<NSMetadataQueryAttributeValueTuple *> *> *valueLists;
@property (readonly, copy) NSArray<NSMetadataQueryResultGroup *> *groupedResults;
- (nullable id)valueOfAttribute:(NSString *)attribute forResultAtIndex:(NSUInteger)index;
@end

@protocol NSMetadataQueryDelegate <NSObject>
@optional
- (id)metadataQuery:(NSMetadataQuery *)query replacementObjectForResultObject:(NSMetadataItem *)result;
- (id)metadataQuery:(NSMetadataQuery *)query replacementValueForAttribute:(NSString *)attribute value:(id)value;
@end

extern NSNotificationName const NSMetadataQueryDidStartGatheringNotification, NSMetadataQueryGatheringProgressNotification,
    NSMetadataQueryDidFinishGatheringNotification, NSMetadataQueryDidUpdateNotification;
extern NSString *const NSMetadataQueryUpdateAddedItemsKey, *const NSMetadataQueryUpdateChangedItemsKey, *const NSMetadataQueryUpdateRemovedItemsKey;
extern NSString *const NSMetadataQueryResultContentRelevanceAttribute;
extern NSString *const NSMetadataQueryUserHomeScope, *const NSMetadataQueryLocalComputerScope, *const NSMetadataQueryNetworkScope,
    *const NSMetadataQueryIndexedLocalComputerScope, *const NSMetadataQueryIndexedNetworkScope, *const NSMetadataQueryUbiquitousDocumentsScope,
    *const NSMetadataQueryUbiquitousDataScope, *const NSMetadataQueryAccessibleUbiquitousExternalDocumentsScope;

extern NSString
    *const NSMetadataItemAcquisitionMakeKey, *const NSMetadataItemAcquisitionModelKey, *const NSMetadataItemAlbumKey,
    *const NSMetadataItemAltitudeKey, *const NSMetadataItemApertureKey, *const NSMetadataItemAppleLoopDescriptorsKey,
    *const NSMetadataItemAppleLoopsKeyFilterTypeKey, *const NSMetadataItemAppleLoopsLoopModeKey, *const NSMetadataItemAppleLoopsRootKeyKey,
    *const NSMetadataItemApplicationCategoriesKey, *const NSMetadataItemAttributeChangeDateKey, *const NSMetadataItemAudiencesKey,
    *const NSMetadataItemAudioBitRateKey, *const NSMetadataItemAudioChannelCountKey, *const NSMetadataItemAudioEncodingApplicationKey,
    *const NSMetadataItemAudioSampleRateKey, *const NSMetadataItemAudioTrackNumberKey, *const NSMetadataItemAuthorAddressesKey,
    *const NSMetadataItemAuthorEmailAddressesKey, *const NSMetadataItemAuthorsKey, *const NSMetadataItemBitsPerSampleKey,
    *const NSMetadataItemCFBundleIdentifierKey, *const NSMetadataItemCameraOwnerKey, *const NSMetadataItemCityKey, *const NSMetadataItemCodecsKey,
    *const NSMetadataItemColorSpaceKey, *const NSMetadataItemCommentKey, *const NSMetadataItemComposerKey, *const NSMetadataItemContactKeywordsKey,
    *const NSMetadataItemContentCreationDateKey, *const NSMetadataItemContentModificationDateKey, *const NSMetadataItemContentTypeKey,
    *const NSMetadataItemContentTypeTreeKey, *const NSMetadataItemContributorsKey, *const NSMetadataItemCopyrightKey,
    *const NSMetadataItemCountryKey, *const NSMetadataItemCoverageKey, *const NSMetadataItemCreatorKey, *const NSMetadataItemDateAddedKey,
    *const NSMetadataItemDeliveryTypeKey, *const NSMetadataItemDescriptionKey, *const NSMetadataItemDirectorKey, *const NSMetadataItemDisplayNameKey,
    *const NSMetadataItemDownloadedDateKey, *const NSMetadataItemDueDateKey, *const NSMetadataItemDurationSecondsKey,
    *const NSMetadataItemEXIFGPSVersionKey, *const NSMetadataItemEXIFVersionKey, *const NSMetadataItemEditorsKey,
    *const NSMetadataItemEmailAddressesKey, *const NSMetadataItemEncodingApplicationsKey, *const NSMetadataItemExecutableArchitecturesKey,
    *const NSMetadataItemExecutablePlatformKey, *const NSMetadataItemExposureModeKey, *const NSMetadataItemExposureProgramKey,
    *const NSMetadataItemExposureTimeSecondsKey, *const NSMetadataItemExposureTimeStringKey, *const NSMetadataItemFNumberKey,
    *const NSMetadataItemFSContentChangeDateKey, *const NSMetadataItemFSCreationDateKey, *const NSMetadataItemFSNameKey,
    *const NSMetadataItemFSSizeKey, *const NSMetadataItemFinderCommentKey, *const NSMetadataItemFlashOnOffKey,
    *const NSMetadataItemFocalLength35mmKey, *const NSMetadataItemFocalLengthKey, *const NSMetadataItemFontsKey,
    *const NSMetadataItemGPSAreaInformationKey, *const NSMetadataItemGPSDOPKey, *const NSMetadataItemGPSDateStampKey,
    *const NSMetadataItemGPSDestBearingKey, *const NSMetadataItemGPSDestDistanceKey, *const NSMetadataItemGPSDestLatitudeKey,
    *const NSMetadataItemGPSDestLongitudeKey, *const NSMetadataItemGPSDifferentalKey, *const NSMetadataItemGPSMapDatumKey,
    *const NSMetadataItemGPSMeasureModeKey, *const NSMetadataItemGPSProcessingMethodKey, *const NSMetadataItemGPSStatusKey,
    *const NSMetadataItemGPSTrackKey, *const NSMetadataItemGenreKey, *const NSMetadataItemHasAlphaChannelKey, *const NSMetadataItemHeadlineKey,
    *const NSMetadataItemISOSpeedKey, *const NSMetadataItemIdentifierKey, *const NSMetadataItemImageDirectionKey,
    *const NSMetadataItemInformationKey, *const NSMetadataItemInstantMessageAddressesKey, *const NSMetadataItemInstructionsKey,
    *const NSMetadataItemIsApplicationManagedKey, *const NSMetadataItemIsGeneralMIDISequenceKey, *const NSMetadataItemIsLikelyJunkKey,
    *const NSMetadataItemKeySignatureKey, *const NSMetadataItemKeywordsKey, *const NSMetadataItemKindKey, *const NSMetadataItemLanguagesKey,
    *const NSMetadataItemLastUsedDateKey, *const NSMetadataItemLatitudeKey, *const NSMetadataItemLayerNamesKey, *const NSMetadataItemLensModelKey,
    *const NSMetadataItemLongitudeKey, *const NSMetadataItemLyricistKey, *const NSMetadataItemMaxApertureKey, *const NSMetadataItemMediaTypesKey,
    *const NSMetadataItemMeteringModeKey, *const NSMetadataItemMusicalGenreKey, *const NSMetadataItemMusicalInstrumentCategoryKey,
    *const NSMetadataItemMusicalInstrumentNameKey, *const NSMetadataItemNamedLocationKey, *const NSMetadataItemNumberOfPagesKey,
    *const NSMetadataItemOrganizationsKey, *const NSMetadataItemOrientationKey, *const NSMetadataItemOriginalFormatKey,
    *const NSMetadataItemOriginalSourceKey, *const NSMetadataItemPageHeightKey, *const NSMetadataItemPageWidthKey,
    *const NSMetadataItemParticipantsKey, *const NSMetadataItemPathKey, *const NSMetadataItemPerformersKey, *const NSMetadataItemPhoneNumbersKey,
    *const NSMetadataItemPixelCountKey, *const NSMetadataItemPixelHeightKey, *const NSMetadataItemPixelWidthKey, *const NSMetadataItemProducerKey,
    *const NSMetadataItemProfileNameKey, *const NSMetadataItemProjectsKey, *const NSMetadataItemPublishersKey,
    *const NSMetadataItemRecipientAddressesKey, *const NSMetadataItemRecipientEmailAddressesKey, *const NSMetadataItemRecipientsKey,
    *const NSMetadataItemRecordingDateKey, *const NSMetadataItemRecordingYearKey, *const NSMetadataItemRedEyeOnOffKey,
    *const NSMetadataItemResolutionHeightDPIKey, *const NSMetadataItemResolutionWidthDPIKey, *const NSMetadataItemRightsKey,
    *const NSMetadataItemSecurityMethodKey, *const NSMetadataItemSpeedKey, *const NSMetadataItemStarRatingKey,
    *const NSMetadataItemStateOrProvinceKey, *const NSMetadataItemStreamableKey, *const NSMetadataItemSubjectKey, *const NSMetadataItemTempoKey,
    *const NSMetadataItemTextContentKey, *const NSMetadataItemThemeKey, *const NSMetadataItemTimeSignatureKey, *const NSMetadataItemTimestampKey,
    *const NSMetadataItemTitleKey, *const NSMetadataItemTotalBitRateKey, *const NSMetadataItemURLKey, *const NSMetadataItemVersionKey,
    *const NSMetadataItemVideoBitRateKey, *const NSMetadataItemWhereFromsKey, *const NSMetadataItemWhiteBalanceKey;
extern NSString
    *const NSMetadataItemIsUbiquitousKey, *const NSMetadataUbiquitousItemHasUnresolvedConflictsKey, *const NSMetadataUbiquitousItemIsDownloadedKey,
    *const NSMetadataUbiquitousItemIsDownloadingKey, *const NSMetadataUbiquitousItemIsUploadedKey, *const NSMetadataUbiquitousItemIsUploadingKey,
    *const NSMetadataUbiquitousItemPercentDownloadedKey, *const NSMetadataUbiquitousItemPercentUploadedKey,
    *const NSMetadataUbiquitousItemDownloadingStatusKey, *const NSMetadataUbiquitousItemDownloadingErrorKey,
    *const NSMetadataUbiquitousItemUploadingErrorKey, *const NSMetadataUbiquitousItemContainerDisplayNameKey,
    *const NSMetadataUbiquitousItemURLInLocalContainerKey, *const NSMetadataUbiquitousItemDownloadRequestedKey,
    *const NSMetadataUbiquitousItemIsExternalDocumentKey, *const NSMetadataUbiquitousItemDownloadingStatusNotDownloaded,
    *const NSMetadataUbiquitousItemDownloadingStatusDownloaded, *const NSMetadataUbiquitousItemDownloadingStatusCurrent;
#pragma clang assume_nonnull end
#endif
