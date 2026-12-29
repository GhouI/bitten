/* How a context's layers reach the processes that host it (CALayerLink.m). */
#pragma once
#import "CALayerInternal.h"

/* A context's end: keeps the last tree published and gives it to every
 * process that asks for the context by its id. */
@interface BNLayerSource : NSObject
@property (readonly) uint32_t contextId; /* no other context of this user has it */
- (void)publish:(CALayer *)root;         /* as it looks now, on the caller's thread */
@end

/* A host's end: another process's context, shared by the hosts that show it.
 * For the main thread, where layers are drawn. */
@interface BNRemoteLayers : NSObject
+ (instancetype)layersOfContext:(uint32_t)contextId; /* nil when there is no such context */
- (void)addHost:(CALayer *)host;                     /* told of every change; not retained */
- (CALayer *)layer;
@end
