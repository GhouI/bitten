/* OpenDirectory over the system's own accounts: one node, /Local/Default,
 * whose records are what getpwent and getgrent list. Nothing here can check
 * a password or change an account, which is refused as a Mac refuses it. */
#import <OpenDirectory/OpenDirectory.h>
#include <grp.h>
#include <pwd.h>
#include <string.h>

NSString *const ODFrameworkErrorDomain = @"com.apple.OpenDirectory";
ODRecordType const kODRecordTypeUsers = @"dsRecTypeStandard:Users", kODRecordTypeGroups = @"dsRecTypeStandard:Groups";
ODAttributeType const kODAttributeTypeRecordName = @"dsAttrTypeStandard:RecordName", kODAttributeTypeRecordType = @"dsAttrTypeStandard:RecordType",
                      kODAttributeTypeFullName = @"dsAttrTypeStandard:RealName", kODAttributeTypeUniqueID = @"dsAttrTypeStandard:UniqueID",
                      kODAttributeTypePrimaryGroupID = @"dsAttrTypeStandard:PrimaryGroupID",
                      kODAttributeTypeNFSHomeDirectory = @"dsAttrTypeStandard:NFSHomeDirectory",
                      kODAttributeTypeUserShell = @"dsAttrTypeStandard:UserShell",
                      kODAttributeTypeGroupMembership = @"dsAttrTypeStandard:GroupMembership",
                      kODAttributeTypeMetaNodeLocation = @"dsAttrTypeStandard:AppleMetaNodeLocation",
                      kODAttributeTypeAllAttributes = @"dsAttributesAll", kODAttributeTypeStandardOnly = @"dsAttributesStandardAll",
                      kODAttributeTypeNativeOnly = @"dsAttributesNativeAll";
ODAttributeType const kODAttributeTypeMetaRecordName = @"dsAttrTypeStandard:AppleMetaRecordName", kODAttributeTypeGUID = @"dsAttrTypeStandard:GeneratedUID";
#define RECORDS(X) X(People) X(Computers) X(ComputerGroups) X(ComputerLists) X(Aliases) X(Hosts) X(Printers) X(Configuration) X(Services) X(Mounts)
#define ATTRIBUTES(X) \
    X(Picture) X(JPEGPhoto) X(FirstName) X(MiddleName) X(LastName) X(NamePrefix) X(NameSuffix) X(NickName) X(EMailAddress) X(PhoneNumber) \
    X(MobileNumber) X(HomePhoneNumber) X(FAXNumber) X(PagerNumber) X(IMHandle) X(Department) X(JobTitle) X(Company) X(Building) X(Street) \
    X(City) X(State) X(PostalCode) X(Country) X(Birthday) X(URL) X(Keywords) X(Note) X(Comment) X(Password) X(AuthenticationHint) \
    X(AuthenticationAuthority) X(AltSecurityIdentities) X(GroupMembers) X(NestedGroups) X(SMBSID) X(SMBHome) X(HomeDirectory) \
    X(HomeLocOwner) X(CreationTimestamp) X(ModificationTimestamp) X(IPAddress) X(ENetAddress) X(Version)
#define RECORD(n) ODRecordType const kODRecordType##n = @"dsRecTypeStandard:" #n;
#define ATTRIBUTE(n) ODAttributeType const kODAttributeType##n = @"dsAttrTypeStandard:" #n;
RECORDS(RECORD)
ATTRIBUTES(ATTRIBUTE)
static NSString *const local = @"/Local/Default", *const search = @"/Search";

static BOOL fail(NSError **error, NSInteger code, NSString *why) {
    if (error) *error = [NSError errorWithDomain:ODFrameworkErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey : why}];
    return NO;
}
static NSArray *list(id oneOrMany) { return !oneOrMany ? nil : [oneOrMany isKindOfClass:[NSArray class]] ? oneOrMany : @[ oneOrMany ]; }

@interface ODRecord ()
- (instancetype)initWithDetails:(NSDictionary *)details;
@end
@implementation ODRecord {
    NSDictionary<NSString *, NSArray *> *_details;
}
- (instancetype)initWithDetails:(NSDictionary *)details {
    if ((self = [super init])) _details = [details copy];
    return self;
}
- (NSString *)recordType { return _details[kODAttributeTypeRecordType][0]; }
- (NSString *)recordName { return _details[kODAttributeTypeRecordName][0]; }
- (NSArray *)valuesForAttribute:(ODAttributeType)attribute error:(NSError **)error {
    NSArray *values = _details[attribute];
    if (!values) fail(error, kODErrorRecordAttributeNotFound, @"The attribute was not found.");
    return values;
}
- (NSDictionary *)recordDetailsForAttributes:(NSArray *)attributes error:(NSError **)error {
    if (!attributes || [attributes containsObject:kODAttributeTypeAllAttributes] || [attributes containsObject:kODAttributeTypeStandardOnly])
        return _details;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *a in [attributes arrayByAddingObjectsFromArray:@[ kODAttributeTypeRecordName, kODAttributeTypeRecordType, kODAttributeTypeMetaNodeLocation ]])
        if (_details[a]) out[a] = _details[a];
    return out;
}
- (BOOL)verifyPassword:(NSString *)password error:(NSError **)error {
    return fail(error, kODErrorCredentialsMethodNotSupported, @"The credentials method is not supported.");
}
- (BOOL)setValue:(id)valueOrValues forAttribute:(ODAttributeType)attribute error:(NSError **)error {
    return fail(error, kODErrorRecordPermissionError, @"The operation was not permitted.");
}
- (BOOL)deleteRecordAndReturnError:(NSError **)error {
    return fail(error, kODErrorRecordPermissionError, @"The operation was not permitted.");
}
- (BOOL)isMemberRecord:(ODRecord *)record error:(NSError **)error {
    return [_details[kODAttributeTypeGroupMembership] containsObject:record.recordName ?: @""] ||
           ([self.recordType isEqual:kODRecordTypeGroups] && [record.recordType isEqual:kODRecordTypeUsers] &&
            [[record valuesForAttribute:kODAttributeTypePrimaryGroupID error:NULL] isEqual:_details[kODAttributeTypePrimaryGroupID]]);
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[ODRecord class]] && [((ODRecord *)o)->_details isEqual:_details]; }
- (NSUInteger)hash { return self.recordName.hash; }
- (NSString *)description { return [NSString stringWithFormat:@"%@ (%@)", self.recordName, self.recordType]; }
@end

int mbr_uid_to_uuid(uint32_t, unsigned char *), mbr_gid_to_uuid(uint32_t, unsigned char *);
static NSString *guid(int (*of)(uint32_t, unsigned char *), uint32_t number) {
    unsigned char uuid[16];
    return of(number, uuid) ? nil : [[NSUUID alloc] initWithUUIDBytes:uuid].UUIDString;
}
static ODRecord *user(const struct passwd *p) {
    NSString *full = [@(p->pw_gecos ?: "") componentsSeparatedByString:@","][0];
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:@{
        kODAttributeTypeRecordType : @[ kODRecordTypeUsers ],
        kODAttributeTypeRecordName : @[ @(p->pw_name) ],
        kODAttributeTypeFullName : @[ full.length ? full : @(p->pw_name) ],
        kODAttributeTypeUniqueID : @[ [NSString stringWithFormat:@"%d", (int)p->pw_uid] ],
        kODAttributeTypePrimaryGroupID : @[ [NSString stringWithFormat:@"%d", (int)p->pw_gid] ],
        kODAttributeTypeNFSHomeDirectory : @[ @(p->pw_dir) ],
        kODAttributeTypeUserShell : @[ @(p->pw_shell) ],
        kODAttributeTypeMetaNodeLocation : @[ local ],
    }];
    NSString *uuid = guid(mbr_uid_to_uuid, p->pw_uid);
    if (uuid) d[kODAttributeTypeGUID] = @[ uuid ];
    /* where Linux desktops keep the picture chosen for an account */
    for (NSString *picture in @[ [@"/var/lib/AccountsService/icons/" stringByAppendingString:@(p->pw_name)], [@(p->pw_dir) stringByAppendingPathComponent:@".face"] ]) {
        NSData *data = [NSData dataWithContentsOfFile:picture];
        if (!data.length) continue;
        d[kODAttributeTypePicture] = @[ picture ];
        if (data.length > 2 && !memcmp(data.bytes, "\xff\xd8\xff", 3)) d[kODAttributeTypeJPEGPhoto] = @[ data ];
        break;
    }
    return [[ODRecord alloc] initWithDetails:d];
}
static ODRecord *group(const struct group *g) {
    NSMutableArray *members = [NSMutableArray array];
    for (char **m = g->gr_mem; m && *m; m++) [members addObject:@(*m)];
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:@{
        kODAttributeTypeRecordType : @[ kODRecordTypeGroups ],
        kODAttributeTypeRecordName : @[ @(g->gr_name) ],
        kODAttributeTypePrimaryGroupID : @[ [NSString stringWithFormat:@"%d", (int)g->gr_gid] ],
        kODAttributeTypeMetaNodeLocation : @[ local ],
    }];
    if (members.count) d[kODAttributeTypeGroupMembership] = members;
    NSString *uuid = guid(mbr_gid_to_uuid, g->gr_gid);
    if (uuid) d[kODAttributeTypeGUID] = @[ uuid ];
    return [[ODRecord alloc] initWithDetails:d];
}
static NSArray<ODRecord *> *records(NSArray *types) {
    NSMutableArray *all = [NSMutableArray array];
    @synchronized([ODRecord class]) { /* the C library lists through one place */
        if (!types || [types containsObject:kODRecordTypeUsers]) {
            setpwent();
            for (struct passwd *p; (p = getpwent());) [all addObject:user(p)];
            endpwent();
        }
        if (!types || [types containsObject:kODRecordTypeGroups]) {
            setgrent();
            for (struct group *g; (g = getgrent());) [all addObject:group(g)];
            endgrent();
        }
    }
    return all;
}

@implementation ODSession
+ (instancetype)defaultSession {
    static ODSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
+ (instancetype)sessionWithOptions:(NSDictionary *)options error:(NSError **)error { return [self new]; }
- (NSArray<NSString *> *)nodeNamesAndReturnError:(NSError **)error { return @[ local ]; }
@end

@implementation ODNode {
    NSString *_name;
}
+ (instancetype)nodeWithSession:(ODSession *)session type:(ODNodeType)type error:(NSError **)error {
    return [[self alloc] initWithSession:session type:type error:error];
}
+ (instancetype)nodeWithSession:(ODSession *)session name:(NSString *)name error:(NSError **)error {
    return [[self alloc] initWithSession:session name:name error:error];
}
- (instancetype)initWithSession:(ODSession *)session type:(ODNodeType)type error:(NSError **)error {
    NSString *name = type == kODNodeTypeAuthentication ? search : type == kODNodeTypeLocalNodes ? local : nil;
    if (!name) {
        fail(error, kODErrorNodeUnknownType, @"The node type is unknown.");
        return nil;
    }
    return [self initWithSession:session name:name error:error];
}
- (instancetype)initWithSession:(ODSession *)session name:(NSString *)name error:(NSError **)error {
    if (![name isEqual:local] && ![name isEqual:search]) {
        fail(error, kODErrorNodeUnknownName, @"The node name is unknown.");
        return nil;
    }
    if ((self = [super init])) _name = [name copy];
    return self;
}
- (NSString *)nodeName { return _name; }
- (NSArray<NSString *> *)supportedRecordTypesAndReturnError:(NSError **)error { return @[ kODRecordTypeUsers, kODRecordTypeGroups ]; }
- (ODRecord *)recordWithRecordType:(ODRecordType)type name:(NSString *)name attributes:(id)attributes error:(NSError **)error {
    @synchronized([ODRecord class]) {
        if ([type isEqual:kODRecordTypeUsers]) {
            struct passwd *p = getpwnam(name.UTF8String);
            return p ? user(p) : nil;
        }
        struct group *g = [type isEqual:kODRecordTypeGroups] ? getgrnam(name.UTF8String) : NULL;
        return g ? group(g) : nil;
    }
}
@end

@implementation ODQuery {
    NSArray *_types, *_values;
    NSString *_attribute;
    ODMatchType _match;
    NSInteger _maximum;
}
+ (instancetype)queryWithNode:(ODNode *)node forRecordTypes:(id)types attribute:(ODAttributeType)attribute matchType:(ODMatchType)match
                  queryValues:(id)values returnAttributes:(id)returned maximumResults:(NSInteger)maximum error:(NSError **)error {
    return [[self alloc] initWithNode:node forRecordTypes:types attribute:attribute matchType:match queryValues:values returnAttributes:returned
                       maximumResults:maximum error:error];
}
- (instancetype)initWithNode:(ODNode *)node forRecordTypes:(id)types attribute:(ODAttributeType)attribute matchType:(ODMatchType)match
                 queryValues:(id)values returnAttributes:(id)returned maximumResults:(NSInteger)maximum error:(NSError **)error {
    if ((self = [super init])) {
        _types = list(types);
        _attribute = [attribute copy];
        _values = list(values);
        _match = match;
        _maximum = maximum;
    }
    return self;
}
- (BOOL)matches:(ODRecord *)record {
    if (!_attribute || !_values || _match == kODMatchAny) return YES;
    NSStringCompareOptions options = _match & 0x100 ? NSCaseInsensitiveSearch : 0;
    for (NSString *value in [record valuesForAttribute:_attribute error:NULL])
        for (id wanted in _values) {
            NSString *w = [wanted isKindOfClass:[NSData class]] ? [[NSString alloc] initWithData:wanted encoding:NSUTF8StringEncoding] : wanted;
            switch (_match & ~0x100u) {
            case kODMatchEqualTo:
                if ([value compare:w options:options] == NSOrderedSame) return YES;
                break;
            case kODMatchBeginsWith:
                if ([value rangeOfString:w options:options | NSAnchoredSearch].location != NSNotFound) return YES;
                break;
            case kODMatchEndsWith:
                if ([value rangeOfString:w options:options | NSAnchoredSearch | NSBackwardsSearch].location != NSNotFound) return YES;
                break;
            case kODMatchContains:
                if ([value rangeOfString:w options:options].location != NSNotFound) return YES;
                break;
            }
        }
    return NO;
}
- (NSArray *)resultsAllowingPartial:(BOOL)partial error:(NSError **)error {
    NSMutableArray *found = [NSMutableArray array];
    for (ODRecord *r in records(_types)) {
        if (_maximum > 0 && (NSInteger)found.count == _maximum) break;
        if ([self matches:r]) [found addObject:r];
    }
    return found;
}
@end
