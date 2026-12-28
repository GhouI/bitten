/* OpenGL in views: pixel formats, contexts and NSOpenGLView. */
#import <AppKit/AppKitClasses.h>

typedef struct _CGLContextObject *CGLContextObj;
typedef struct _CGLPixelFormatObject *CGLPixelFormatObj;
typedef uint32_t NSOpenGLPixelFormatAttribute;
typedef NSInteger NSOpenGLContextParameter;
enum {
    NSOpenGLPFADoubleBuffer = 5, NSOpenGLPFAColorSize = 8, NSOpenGLPFAAlphaSize = 11, NSOpenGLPFADepthSize = 12,
    NSOpenGLPFAStencilSize = 13, NSOpenGLPFASampleBuffers = 55, NSOpenGLPFASamples = 56, NSOpenGLPFAAccelerated = 73,
    NSOpenGLPFAOpenGLProfile = 99,
};
enum { NSOpenGLProfileVersionLegacy = 0x1000, NSOpenGLProfileVersion3_2Core = 0x3200, NSOpenGLProfileVersion4_1Core = 0x4100 };
enum { NSOpenGLContextParameterSwapInterval = 222, NSOpenGLContextParameterSurfaceOpacity = 236 };

@interface NSOpenGLPixelFormat : NSObject <NSCoding>
- (instancetype)initWithAttributes:(const NSOpenGLPixelFormatAttribute *)attributes;
- (instancetype)initWithCGLPixelFormatObj:(CGLPixelFormatObj)format;
- (void)getValues:(int *)values forAttribute:(NSOpenGLPixelFormatAttribute)attribute forVirtualScreen:(int)screen;
@property (readonly) int numberOfVirtualScreens;
@property (readonly) CGLPixelFormatObj CGLPixelFormatObj;
@end

@interface NSOpenGLContext : NSObject
- (instancetype)initWithFormat:(NSOpenGLPixelFormat *)format shareContext:(NSOpenGLContext *)share;
- (instancetype)initWithCGLContextObj:(CGLContextObj)context;
@property (readonly, strong) NSOpenGLPixelFormat *pixelFormat;
@property (weak) NSView *view;
- (void)setFullScreen;
- (void)clearDrawable;
- (void)update;
- (void)flushBuffer;
- (void)makeCurrentContext;
+ (void)clearCurrentContext;
@property (class, readonly, strong) NSOpenGLContext *currentContext;
- (void)setValues:(const int *)values forParameter:(NSOpenGLContextParameter)parameter;
- (void)getValues:(int *)values forParameter:(NSOpenGLContextParameter)parameter;
@property int currentVirtualScreen;
@property (readonly) CGLContextObj CGLContextObj;
@end

@interface NSOpenGLView : NSView
+ (NSOpenGLPixelFormat *)defaultPixelFormat;
- (instancetype)initWithFrame:(NSRect)frame pixelFormat:(NSOpenGLPixelFormat *)format;
@property (strong) NSOpenGLContext *openGLContext;
@property (strong) NSOpenGLPixelFormat *pixelFormat;
- (void)clearGLContext;
- (void)update;
- (void)reshape;
- (void)prepareOpenGL;
@end

@interface NSView (NSOpenGLSurfaceResolution)
@property BOOL wantsBestResolutionOpenGLSurface;
@property BOOL wantsExtendedDynamicRangeOpenGLSurface;
@end
