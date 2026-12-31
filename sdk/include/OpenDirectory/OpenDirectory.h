/* bitten SDK: OpenDirectory: the directory's users and groups. */
#ifndef BITTEN_OPENDIRECTORY_H
#define BITTEN_OPENDIRECTORY_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NSString *ODRecordType, *ODAttributeType;
typedef uint32_t ODNodeType, ODMatchType;
enum : uint32_t { kODNodeTypeAuthentication = 0x2201, kODNodeTypeContacts = 0x2204, kODNodeTypeNetwork = 0x2205, kODNodeTypeLocalNodes = 0x2200 };
enum : uint32_t {
    kODMatchAny = 0x0001, kODMatchEqualTo = 0x2001, kODMatchBeginsWith = 0x2002, kODMatchEndsWith = 0x2003, kODMatchContains = 0x2004,
    kODMatchInsensitiveEqualTo = 0x2101, kODMatchInsensitiveBeginsWith = 0x2102, kODMatchInsensitiveEndsWith = 0x2103,
    kODMatchInsensitiveContains = 0x2104,
};
enum : NSInteger {
    kODErrorNodeUnknownName = 2000, kODErrorNodeUnknownType = 2001, kODErrorRecordPermissionError = 4001, kODErrorRecordAttributeNotFound = 4201,
    kODErrorCredentialsInvalid = 5000, kODErrorCredentialsMethodNotSupported = 5100,
};
extern NSString *const ODFrameworkErrorDomain;
extern ODRecordType const kODRecordTypeUsers, kODRecordTypeGroups, kODRecordTypePeople, kODRecordTypeComputers, kODRecordTypeComputerGroups,
    kODRecordTypeComputerLists, kODRecordTypeAliases, kODRecordTypeHosts, kODRecordTypePrinters, kODRecordTypeConfiguration, kODRecordTypeServices,
    kODRecordTypeMounts;
extern ODAttributeType const kODAttributeTypeRecordName, kODAttributeTypeRecordType, kODAttributeTypeFullName, kODAttributeTypeUniqueID,
    kODAttributeTypePrimaryGroupID, kODAttributeTypeNFSHomeDirectory, kODAttributeTypeUserShell, kODAttributeTypeGroupMembership,
    kODAttributeTypeMetaNodeLocation, kODAttributeTypeMetaRecordName, kODAttributeTypeAllAttributes, kODAttributeTypeStandardOnly,
    kODAttributeTypeNativeOnly, kODAttributeTypeGUID;
/* what a directory can say about a person */
extern ODAttributeType const kODAttributeTypePicture, kODAttributeTypeJPEGPhoto, kODAttributeTypeFirstName, kODAttributeTypeMiddleName,
    kODAttributeTypeLastName, kODAttributeTypeNamePrefix, kODAttributeTypeNameSuffix, kODAttributeTypeNickName, kODAttributeTypeEMailAddress,
    kODAttributeTypePhoneNumber, kODAttributeTypeMobileNumber, kODAttributeTypeHomePhoneNumber, kODAttributeTypeFAXNumber,
    kODAttributeTypePagerNumber, kODAttributeTypeIMHandle, kODAttributeTypeDepartment, kODAttributeTypeJobTitle, kODAttributeTypeCompany,
    kODAttributeTypeBuilding, kODAttributeTypeStreet, kODAttributeTypeCity, kODAttributeTypeState, kODAttributeTypePostalCode,
    kODAttributeTypeCountry, kODAttributeTypeBirthday, kODAttributeTypeURL, kODAttributeTypeKeywords, kODAttributeTypeNote, kODAttributeTypeComment;
extern ODAttributeType const kODAttributeTypePassword, kODAttributeTypeAuthenticationHint, kODAttributeTypeAuthenticationAuthority,
    kODAttributeTypeAltSecurityIdentities, kODAttributeTypeGroupMembers, kODAttributeTypeNestedGroups, kODAttributeTypeSMBSID,
    kODAttributeTypeSMBHome, kODAttributeTypeHomeDirectory, kODAttributeTypeHomeLocOwner, kODAttributeTypeCreationTimestamp,
    kODAttributeTypeModificationTimestamp, kODAttributeTypeIPAddress, kODAttributeTypeENetAddress, kODAttributeTypeVersion;

@interface ODSession : NSObject
+ (nullable instancetype)defaultSession;
+ (nullable instancetype)sessionWithOptions:(nullable NSDictionary *)options error:(NSError **)error;
- (nullable NSArray<NSString *> *)nodeNamesAndReturnError:(NSError **)error;
@end

@class ODRecord;
@interface ODNode : NSObject
+ (nullable instancetype)nodeWithSession:(nullable ODSession *)session type:(ODNodeType)type error:(NSError **)error;
+ (nullable instancetype)nodeWithSession:(nullable ODSession *)session name:(NSString *)name error:(NSError **)error;
- (nullable instancetype)initWithSession:(nullable ODSession *)session type:(ODNodeType)type error:(NSError **)error;
- (nullable instancetype)initWithSession:(nullable ODSession *)session name:(NSString *)name error:(NSError **)error;
@property (nullable, readonly, copy) NSString *nodeName;
- (nullable NSArray<NSString *> *)supportedRecordTypesAndReturnError:(NSError **)error;
- (nullable ODRecord *)recordWithRecordType:(ODRecordType)type name:(NSString *)name attributes:(nullable id)attributes error:(NSError **)error;
@end

@interface ODRecord : NSObject
@property (nullable, readonly, copy) NSString *recordType;
@property (nullable, readonly, copy) NSString *recordName;
- (nullable NSArray *)valuesForAttribute:(ODAttributeType)attribute error:(NSError **)error;
- (nullable NSDictionary *)recordDetailsForAttributes:(nullable NSArray *)attributes error:(NSError **)error;
- (BOOL)verifyPassword:(NSString *)password error:(NSError **)error;
- (BOOL)setValue:(nullable id)valueOrValues forAttribute:(ODAttributeType)attribute error:(NSError **)error;
- (BOOL)isMemberRecord:(ODRecord *)record error:(NSError **)error;
- (BOOL)deleteRecordAndReturnError:(NSError **)error;
@end

@interface ODQuery : NSObject
+ (nullable instancetype)queryWithNode:(ODNode *)node forRecordTypes:(nullable id)types attribute:(nullable ODAttributeType)attribute
                             matchType:(ODMatchType)matchType queryValues:(nullable id)values returnAttributes:(nullable id)returned
                        maximumResults:(NSInteger)maximum error:(NSError **)error;
- (nullable instancetype)initWithNode:(ODNode *)node forRecordTypes:(nullable id)types attribute:(nullable ODAttributeType)attribute
                            matchType:(ODMatchType)matchType queryValues:(nullable id)values returnAttributes:(nullable id)returned
                       maximumResults:(NSInteger)maximum error:(NSError **)error;
- (nullable NSArray *)resultsAllowingPartial:(BOOL)partial error:(NSError **)error;
@end

#pragma clang assume_nonnull end
#endif
