/* A context's layers as data another process can make layers of (CALayerTree.m). */
#pragma once
#import "CALayerInternal.h"

enum { BN_MAX_SURFACES = 240 }; /* as many rights as one message carries, and a few to spare */

/* The tree under `root` as it looks now, laid out and displayed; the
 * surfaces it shows are added to `surfaces`. Empty without a visible root. */
NSData *bn_layers_out(CALayer *root, NSMutableArray *surfaces);
/* Layers that look the same; nil for an empty tree. A surface that did not
 * arrive is NSNull in `surfaces`. */
CALayer *bn_layers_in(NSData *data, NSArray *surfaces);
/* What a compositingFilter goes by, or nil. */
NSString *bn_filter_name(id filter);
