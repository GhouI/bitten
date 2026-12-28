/* A nib's contents as a table, whichever form its file has
 * (AppKitNibArchive.m). The caller frees objs and vals. */
#import <AppKit/AppKit.h>
#include <stdint.h>

struct nib_obj {
    uint32_t cls_idx;
    uint32_t val_idx;
    uint32_t val_cnt;
};

struct nib_val {
    uint32_t key_idx;
    uint8_t type;
    uint64_t intval;
    double fval;
    uint32_t ref_idx;
    const uint8_t *bytes;
    size_t blen;
};

struct nib_ctx {
    struct nib_obj *objs;
    uint32_t obj_cnt;
    struct nib_val *vals;
    uint32_t val_cnt;
    NSArray<NSString *> *classes;
    NSArray<NSString *> *keys;
};

/* The file to read for a nib's path, which may be a directory. */
NSString *bn_nib_resolve_file(NSString *path);
BOOL bn_nib_parse_archive(NSData *data, struct nib_ctx *out_ctx);
BOOL bn_nib_parse_keyed(NSData *data, struct nib_ctx *ctx, NSMutableArray *backing);
