/* The keychain: passwords and other items (SecItem*), kept in
 * ~/Library/Keychains/bitten.plist, which only the user can read. Every
 * program run by the user shares it. Items are attribute dictionaries under
 * the four-letter names Security's constants stand for. The data is not
 * encrypted: there is no login password here to encrypt it with. Security's
 * functions (security.c) call these. */
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

enum { OK = 0, BAD_PARAM = -50, DUPLICATE = -25299, NOT_FOUND = -25300, IO_ERROR = -36 };

static NSString *store(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Keychains/bitten.plist"]; }

/* Runs `work` on the items with other processes shut out, and writes them
 * back when it says so. */
static int with_items(int (^work)(NSMutableArray<NSMutableDictionary *> *items, BOOL *changed)) {
    NSString *path = store(), *folder = path.stringByDeletingLastPathComponent;
    [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    int lock = open([path stringByAppendingString:@".lock"].fileSystemRepresentation, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (lock >= 0) flock(lock, LOCK_EX);
    NSMutableArray *items = nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (data) items = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers
                                                                  format:NULL error:NULL];
    if (![items isKindOfClass:[NSMutableArray class]]) items = [NSMutableArray array];
    BOOL changed = NO;
    int result = work(items, &changed);
    if (changed) {
        data = [NSPropertyListSerialization dataWithPropertyList:items format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        NSString *fresh = [path stringByAppendingFormat:@".%d", getpid()];
        int fd = open(fresh.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
        BOOL ok = data && fd >= 0 && write(fd, data.bytes, data.length) == (ssize_t)data.length;
        if (fd >= 0) close(fd);
        if (!ok || rename(fresh.fileSystemRepresentation, path.fileSystemRepresentation)) {
            unlink(fresh.fileSystemRepresentation);
            result = IO_ERROR;
        }
    }
    if (lock >= 0) close(lock);
    return result;
}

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
        } else if ([key isEqualToString:@"accc"] || [key isEqualToString:@"pdmn"]) continue;
        else if (![want isEqual:have]) return NO;
    }
    return YES;
}
static id answer(NSDictionary *item, NSDictionary *query) {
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
    return all;
}

int32_t _BNSecItemCopyMatching(CFDictionaryRef q, CFTypeRef *result) {
    NSDictionary *query = (__bridge NSDictionary *)q;
    if (result) *result = NULL;
    if (!query) return BAD_PARAM;
    id limit = query[@"m_Limit"];
    NSUInteger most = [limit isEqual:@"m_LimitAll"] ? NSUIntegerMax : [limit isKindOfClass:[NSNumber class]] ? [limit unsignedIntegerValue] : 1;
    NSMutableArray *found = [NSMutableArray array];
    __block BOOL any = NO;
    with_items(^(NSMutableArray<NSMutableDictionary *> *items, BOOL *changed) {
        for (NSDictionary *item in items) {
            if (!matches(item, query)) continue;
            any = YES;
            id a = answer(item, query);
            if (a) [found addObject:a];
            if (found.count >= most) break;
        }
        return OK;
    });
    if (!any) return NOT_FOUND;
    if (result && found.count) *result = most == 1 ? (__bridge_retained CFTypeRef)found[0] : (__bridge_retained CFTypeRef)found;
    return OK;
}

int32_t _BNSecItemAdd(CFDictionaryRef a, CFTypeRef *result) {
    NSDictionary *given = (__bridge NSDictionary *)a;
    if (result) *result = NULL;
    NSString *kind = given[@"class"];
    if (!kind) return BAD_PARAM;
    NSMutableDictionary *item = [NSMutableDictionary dictionary];
    for (NSString *key in given) {
        id value = given[key];
        BOOL plain = [value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]] ||
                     [value isKindOfClass:[NSData class]] || [value isKindOfClass:[NSDate class]];
        if (plain && (is_attribute(key) || [key isEqualToString:@"v_Data"])) item[key] = value;
    }
    uint8_t name[16];
    arc4random_buf(name, sizeof name);
    item[@"ref"] = [NSData dataWithBytes:name length:sizeof name];
    item[@"cdat"] = item[@"mdat"] = [NSDate date];
    int r = with_items(^(NSMutableArray<NSMutableDictionary *> *items, BOOL *changed) {
        /* What makes an item the same one. */
        NSArray *identity = [kind isEqual:@"genp"] ? @[ @"class", @"acct", @"svce", @"agrp", @"sync" ]
                          : [kind isEqual:@"inet"] ? @[ @"class", @"acct", @"srvr", @"ptcl", @"port", @"path", @"sdmn", @"atyp", @"agrp", @"sync" ]
                          : [kind isEqual:@"keys"] ? @[ @"class", @"klbl", @"atag", @"kcls", @"type", @"agrp" ] : @[ @"class", @"labl", @"v_Data" ];
        for (NSDictionary *other in items) {
            BOOL same = YES;
            for (NSString *key in identity) same = same && (item[key] == other[key] || [item[key] isEqual:other[key]]);
            if (same) return DUPLICATE;
        }
        [items addObject:item];
        *changed = YES;
        return OK;
    });
    if (r == OK && result) *result = (__bridge_retained CFTypeRef)answer(item, given);
    return r;
}

int32_t _BNSecItemUpdate(CFDictionaryRef q, CFDictionaryRef a) {
    NSDictionary *query = (__bridge NSDictionary *)q, *change = (__bridge NSDictionary *)a;
    if (!query || !change) return BAD_PARAM;
    return with_items(^(NSMutableArray<NSMutableDictionary *> *items, BOOL *changed) {
        int r = NOT_FOUND;
        for (NSMutableDictionary *item in items) {
            if (!matches(item, query)) continue;
            for (NSString *key in change)
                if (is_attribute(key) || [key isEqualToString:@"v_Data"]) item[key] = change[key];
            item[@"mdat"] = [NSDate date];
            *changed = YES;
            r = OK;
        }
        return r;
    });
}

int32_t _BNSecItemDelete(CFDictionaryRef q) {
    NSDictionary *query = (__bridge NSDictionary *)q;
    if (!query) return BAD_PARAM;
    return with_items(^(NSMutableArray<NSMutableDictionary *> *items, BOOL *changed) {
        NSUInteger before = items.count;
        for (NSUInteger i = before; i-- > 0;)
            if (matches(items[i], query)) [items removeObjectAtIndex:i];
        if (items.count == before) return NOT_FOUND;
        *changed = YES;
        return OK;
    });
}
