/* The keychain: passwords and other items (SecItem*), which every program
 * run by the user shares. Items are attribute dictionaries under the
 * four-letter names Security's constants stand for, kept as a property
 * list; the file it is in, and whether that is encrypted, is
 * src/frameworks/security/store.c's part. Security's functions
 * (secitem.c, keychain_classic.c) call these. */
#import <Foundation/Foundation.h>
#include <stdlib.h>

enum { OK = 0, BAD_PARAM = -50, DUPLICATE = -25299, NOT_FOUND = -25300, IO_ERROR = -36, NOT_ALLOWED = -25308, BAD_DATA = -26275 };

struct store;
enum { WRITES = 1, ADDS = 2, ASKS_NOTHING = 4 };
int32_t bitten_keychain_open(const char *folder, uint32_t flags, struct store **out, CFDataRef *items, CFDataRef *older, Boolean *move);
int32_t bitten_keychain_write(struct store *store, CFDataRef items);
void bitten_keychain_close(struct store *store);
/* Access lists: Security's (secitem.c), which reads those kept here. */
int32_t bitten_keychain_item_allows(CFDictionaryRef item, CFDictionaryRef query, const char *operation);
CFTypeRef bitten_keychain_access(CFDataRef list) CF_RETURNS_RETAINED;

typedef NSMutableArray<NSMutableDictionary *> Items;

/* The query's own switches; everything else is an attribute to match. */
static BOOL is_attribute(NSString *key) {
    return ![key hasPrefix:@"r_"] && ![key hasPrefix:@"m_"] && ![key hasPrefix:@"u_"] && ![key hasPrefix:@"v_"] &&
           ![key isEqualToString:@"nleg"];
}
static NSData *reference(NSDictionary *item) { return item[@"ref"]; }
static BOOL matches(NSDictionary *item, NSDictionary *query) {
    NSData *persistent = query[@"v_PersistentRef"];
    if (persistent && ![persistent isEqual:reference(item)]) return NO;
    for (NSString *key in query) {
        if (!is_attribute(key)) continue;
        id want = query[key], have = item[key];
        if ([key isEqualToString:@"sync"]) {
            if (![want isEqual:@"syna"] && [want boolValue] != [have boolValue]) return NO;
        } else if ([key isEqualToString:@"accc"] || [key isEqualToString:@"pdmn"] || [key isEqualToString:@"acls"]) continue;
        else if (![want isEqual:have]) return NO;
    }
    return YES;
}
/* The access list is as it is kept when `whole`. */
static id answer(NSDictionary *item, NSDictionary *query, BOOL whole) {
    BOOL data = [query[@"r_Data"] boolValue], attributes = [query[@"r_Attributes"] boolValue],
         persistent = [query[@"r_PersistentRef"] boolValue] || [query[@"r_Ref"] boolValue];
    if (data + attributes + persistent == 0) return nil;
    if (data && !attributes && !persistent) return item[@"v_Data"] ?: [NSData data];
    if (persistent && !attributes && !data) return reference(item);
    NSMutableDictionary *all = attributes ? [item mutableCopy] : [NSMutableDictionary dictionary];
    [all removeObjectForKey:@"ref"];
    [all removeObjectForKey:@"v_Data"];
    if (data) all[@"v_Data"] = item[@"v_Data"] ?: [NSData data];
    if (persistent) all[@"v_PersistentRef"] = reference(item);
    if (all[@"acls"] && !whole) all[@"acls"] = (__bridge_transfer id)bitten_keychain_access((__bridge CFDataRef)all[@"acls"]);
    return all;
}

static BOOL is_plain(id value) {
    return [value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSData class]] ||
           [value isKindOfClass:[NSDate class]];
}
/* Whether two items cannot both be there. */
static BOOL same_item(NSDictionary *a, NSDictionary *b) {
    NSString *kind = a[@"class"];
    NSArray *identity = [kind isEqual:@"genp"] ? @[ @"class", @"acct", @"svce", @"agrp" ]
                      : [kind isEqual:@"inet"] ? @[ @"class", @"acct", @"srvr", @"ptcl", @"port", @"path", @"sdmn", @"atyp", @"agrp" ]
                      : [kind isEqual:@"keys"] ? @[ @"class", @"klbl", @"atag", @"kcls", @"type", @"agrp" ] : @[ @"class", @"labl", @"v_Data" ];
    for (NSString *key in identity)
        if (a[key] != b[key] && ![a[key] isEqual:b[key]]) return NO;
    return [a[@"sync"] boolValue] == [b[@"sync"] boolValue];
}

/* ---- the file's items ---- */

static Items *items_from(CFDataRef data) {
    if (!data || !CFDataGetLength(data)) return [NSMutableArray array];
    id items = [NSPropertyListSerialization propertyListWithData:(__bridge NSData *)data options:NSPropertyListMutableContainers
                                                          format:NULL error:NULL];
    if (![items isKindOfClass:[NSMutableArray class]]) return nil;
    for (id item in items)
        if (![item isKindOfClass:[NSMutableDictionary class]]) return nil;
    return items;
}
/* Those of a file in the clear join the encrypted ones: a bitten that knew
 * only the former may have added to it, or the move was interrupted. Of the
 * same item the one that was changed last stays. */
static void merge(Items *items, Items *older) {
    for (NSMutableDictionary *item in older) {
        NSUInteger at = [items indexOfObjectPassingTest:^BOOL(NSMutableDictionary *other, NSUInteger i, BOOL *stop) {
            return (item[@"ref"] && [item[@"ref"] isEqual:other[@"ref"]]) || same_item(item, other);
        }];
        if (at == NSNotFound) [items addObject:item];
        else if (item[@"mdat"] && [items[at][@"mdat"] compare:item[@"mdat"]] == NSOrderedAscending) items[at] = item;
    }
}
/* Runs `work` on the items with other programs shut out, and writes them
 * back when it says so. */
static int with_items(NSDictionary *query, uint32_t flags, int (^work)(Items *items, BOOL *changed)) {
    NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Keychains"];
    id ui = query[@"u_AuthUI"];
    BOOL skips = [ui isEqual:@"u_AuthUIS"];
    if (skips || [ui isEqual:@"u_AuthUIF"] || [query[@"u_NoAuthUI"] boolValue]) flags |= ASKS_NOTHING;
    if (flags & ADDS) [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    struct store *store = NULL;
    CFDataRef data = NULL, more = NULL;
    Boolean move = NO;
    int result = bitten_keychain_open(folder.fileSystemRepresentation, flags, &store, &data, &more, &move);
    if (result) return result == NOT_ALLOWED && skips ? NOT_FOUND : result;
    Items *items = items_from(data), *older = items_from(more);
    if (data) CFRelease(data);
    if (more) CFRelease(more);
    if (!items || !older) {
        NSLog(@"The keychain in %@ is damaged. It is left as it is.", folder);
        bitten_keychain_close(store);
        return BAD_DATA;
    }
    merge(items, older);
    BOOL changed = NO;
    result = work(items, &changed);
    if (changed || move) {
        NSData *whole = [NSPropertyListSerialization dataWithPropertyList:items format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        int written = whole ? bitten_keychain_write(store, (__bridge CFDataRef)whole) : IO_ERROR;
        if (changed && written) result = written; /* a move is tried again next time */
    }
    bitten_keychain_close(store);
    return result;
}

static int32_t copy_matching(CFDictionaryRef q, CFTypeRef *result, BOOL whole) {
    NSDictionary *query = (__bridge NSDictionary *)q;
    if (result) *result = NULL;
    if (!query) return BAD_PARAM;
    id limit = query[@"m_Limit"];
    NSUInteger most = [limit isEqual:@"m_LimitAll"] ? NSUIntegerMax : [limit isKindOfClass:[NSNumber class]] ? [limit unsignedIntegerValue] : 1;
    NSMutableArray *found = [NSMutableArray array];
    __block NSMutableDictionary<NSNumber *, NSDictionary *> *guarded = nil; /* what an access list has a say in, by its place */
    int r = with_items(query, 0, ^(Items *items, BOOL *changed) {
        int any = NOT_FOUND;
        for (NSDictionary *item in items) {
            if (!matches(item, query)) continue;
            any = OK;
            if (item[@"acls"] && [query[@"r_Data"] boolValue] && !whole) {
                [found addObject:answer(item, @{@"r_Data" : @YES, @"r_Attributes" : @YES, @"r_PersistentRef" : @YES}, YES)];
                if (!guarded) guarded = [NSMutableDictionary dictionary];
                guarded[@(found.count - 1)] = [item copy];
                if (found.count >= most) break;
                continue;
            }
            id a = answer(item, query, whole);
            if (a) [found addObject:a];
            if (found.count >= most) break;
        }
        return any;
    });
    if (r) return r;
    for (NSNumber *place in [guarded.allKeys sortedArrayUsingSelector:@selector(compare:)].reverseObjectEnumerator) {
        NSUInteger i = place.unsignedIntegerValue;
        int refused = bitten_keychain_item_allows((__bridge CFDictionaryRef)found[i], q, NULL);
        if (refused == NOT_ALLOWED && [query[@"u_AuthUI"] isEqual:@"u_AuthUIS"]) [found removeObjectAtIndex:i];
        else if (refused) return refused;
        else found[i] = answer(guarded[place], query, NO);
    }
    if (guarded && !found.count) return NOT_FOUND;
    if (result && found.count) *result = most == 1 ? (__bridge_retained CFTypeRef)found[0] : (__bridge_retained CFTypeRef)found;
    return OK;
}

int32_t _BNSecItemCopyMatching(CFDictionaryRef q, CFTypeRef *result) { return copy_matching(q, result, NO); }
/* For Security itself, which checks access lists before it hands anything out:
 * a function of its own, so that nothing in a program's query asks for this. */
int32_t _BNSecItemCopyWhole(CFDictionaryRef q, CFTypeRef *result) { return copy_matching(q, result, YES); }

int32_t _BNSecItemAdd(CFDictionaryRef a, CFTypeRef *result) {
    NSDictionary *given = (__bridge NSDictionary *)a;
    if (result) *result = NULL;
    if (!given[@"class"]) return BAD_PARAM;
    NSMutableDictionary *item = [NSMutableDictionary dictionary];
    for (NSString *key in given)
        if (is_plain(given[key]) && (is_attribute(key) || [key isEqualToString:@"v_Data"])) item[key] = given[key];
    uint8_t name[16];
    arc4random_buf(name, sizeof name);
    item[@"ref"] = [NSData dataWithBytes:name length:sizeof name];
    item[@"cdat"] = item[@"mdat"] = [NSDate date];
    int r = with_items(given, WRITES | ADDS, ^(Items *items, BOOL *changed) {
        for (NSDictionary *other in items)
            if (same_item(item, other)) return DUPLICATE;
        [items addObject:item];
        *changed = YES;
        return OK;
    });
    if (r == OK && result) *result = (__bridge_retained CFTypeRef)answer(item, given, NO);
    return r;
}

int32_t _BNSecItemUpdate(CFDictionaryRef q, CFDictionaryRef a) {
    NSDictionary *query = (__bridge NSDictionary *)q, *change = (__bridge NSDictionary *)a;
    if (!query || !change) return BAD_PARAM;
    return with_items(query, WRITES, ^(Items *items, BOOL *changed) {
        int r = NOT_FOUND;
        for (NSMutableDictionary *item in items) {
            if (!matches(item, query)) continue;
            for (NSString *key in change)
                if (is_plain(change[key]) && (is_attribute(key) || [key isEqualToString:@"v_Data"])) item[key] = change[key];
            for (NSDictionary *other in items)
                if (other != item && same_item(item, other)) return DUPLICATE; /* and nothing is written */
            item[@"mdat"] = [NSDate date];
            r = OK;
        }
        *changed = r == OK;
        return r;
    });
}

int32_t _BNSecItemDelete(CFDictionaryRef q) {
    NSDictionary *query = (__bridge NSDictionary *)q;
    if (!query) return BAD_PARAM;
    return with_items(query, WRITES, ^(Items *items, BOOL *changed) {
        NSUInteger before = items.count;
        for (NSUInteger i = before; i-- > 0;)
            if (matches(items[i], query)) [items removeObjectAtIndex:i];
        if (items.count == before) return NOT_FOUND;
        *changed = YES;
        return OK;
    });
}
