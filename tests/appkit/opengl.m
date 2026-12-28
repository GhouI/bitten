// OpenGL in a view: contexts of both profiles, drawing, the frame reaching
// the window's bitmap upright, resizing, sharing and contexts in threads.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef unsigned GLenum;
void glClearColor(float, float, float, float);
void glClear(GLenum);
void glViewport(int, int, int, int);
void glBegin(GLenum);
void glEnd(void);
void glColor3f(float, float, float);
void glVertex2f(float, float);
void glVertex3dv(const double *);
void glGetIntegerv(GLenum, int *);
void glGetDoublev(GLenum, double *);
const char *glGetString(GLenum);
const char *glGetStringi(GLenum, unsigned);
GLenum glGetError(void);
void glGenTextures(int, unsigned *);
void glBindTexture(GLenum, unsigned);
unsigned char glIsTexture(unsigned);
void glMatrixMode(GLenum);
void glLoadIdentity(void);
void glGenVertexArraysAPPLE(int, unsigned *);
void gluPerspective(double, double, double, double);
void gluLookAt(double, double, double, double, double, double, double, double, double);
int gluProject(double, double, double, const double *, const double *, const int *, double *, double *, double *);
int gluUnProject(double, double, double, const double *, const double *, const int *, double *, double *, double *);
const char *gluErrorString(GLenum);
typedef struct GLUtesselator GLUtesselator;
GLUtesselator *gluNewTess(void);
void gluDeleteTess(GLUtesselator *);
void gluTessCallback(GLUtesselator *, GLenum, void (*)(void));
void gluTessBeginPolygon(GLUtesselator *, void *);
void gluTessBeginContour(GLUtesselator *);
void gluTessVertex(GLUtesselator *, double *, void *);
void gluTessEndContour(GLUtesselator *);
void gluTessEndPolygon(GLUtesselator *);
void gluBeginPolygon(GLUtesselator *);
void gluNextContour(GLUtesselator *, GLenum);
void gluEndPolygon(GLUtesselator *);
CGLContextObj CGLGetCurrentContext(void);
int CGLSetCurrentContext(CGLContextObj);

@interface NSWindow (Backing)
- (CGContextRef)_bn_backingContext;
@end

@interface Scene : NSOpenGLView {
@public
    int prepared, reshaped, drawn;
}
@end
@implementation Scene
- (void)prepareOpenGL { prepared++; }
- (void)reshape {
    reshaped++;
    glViewport(0, 0, (int)self.bounds.size.width, (int)self.bounds.size.height);
}
- (void)drawRect:(NSRect)r {
    drawn++;
    CHECK([NSOpenGLContext currentContext] == self.openGLContext);
    glClearColor(0, 0, 1, 1);
    glClear(0x4000);
    glBegin(7); // the top half red
    glColor3f(1, 0, 0);
    glVertex2f(-1, 0);
    glVertex2f(1, 0);
    glVertex2f(1, 1);
    glVertex2f(-1, 1);
    glEnd();
    CHECK(glGetError() == 0);
    [self.openGLContext flushBuffer];
}
@end

static uint32_t pixel(NSWindow *w, int x, int from_top) {
    CGContextRef c = [w _bn_backingContext];
    return ((uint32_t *)((char *)CGBitmapContextGetData(c) + from_top * CGBitmapContextGetBytesPerRow(c)))[x];
}

static double area;
static int corners;
static double last[3][2];
static void tess_begin(GLenum mode) { corners = 0; CHECK(mode == 4); }
static void tess_edge(unsigned char flag) { (void)flag; } // asks for separate triangles
static void tess_vertex(void *v) {
    memcpy(last[corners++ % 3], v, sizeof last[0]);
    if (corners % 3 == 0)
        area += ((last[1][0] - last[0][0]) * (last[2][1] - last[0][1]) - (last[2][0] - last[0][0]) * (last[1][1] - last[0][1])) / 2;
}

static void tess_combine(double at[3], void *data[4], float weight[4], void **out) {
    static double made[8][3];
    static int count;
    (void)data, (void)weight;
    *out = memcpy(made[count++ % 8], at, sizeof made[0]);
}

static void glu(void) {
    double model[16], projection[16], x, y, z;
    int view[4] = {0, 0, 200, 100};
    glMatrixMode(0x1701);
    glLoadIdentity();
    gluPerspective(90, 2, 1, 100);
    glGetDoublev(0x0BA7, projection);
    glMatrixMode(0x1700);
    glLoadIdentity();
    gluLookAt(0, 0, 10, 0, 0, 0, 0, 1, 0);
    glGetDoublev(0x0BA6, model);
    CHECK(gluProject(0, 5, 0, model, projection, view, &x, &y, &z));
    CHECK(x > 99.99 && x < 100.01 && y > 74.99 && y < 75.01);
    CHECK(gluUnProject(x, y, z, model, projection, view, &x, &y, &z));
    CHECK(x > -.01 && x < .01 && y > 4.99 && y < 5.01 && z > -.01 && z < .01);
    CHECK(!strcmp(gluErrorString(0x0500), "invalid enumerant"));
    glLoadIdentity();
    glMatrixMode(0x1701);
    glLoadIdentity();

    // an L (not convex) with a square hole
    static double outer[6][3] = {{0, 0}, {10, 0}, {10, 4}, {4, 4}, {4, 10}, {0, 10}};
    static double hole[4][3] = {{1, 1}, {1, 3}, {3, 3}, {3, 1}};
    GLUtesselator *t = gluNewTess();
    gluTessCallback(t, 100100, (void (*)(void))tess_begin);
    gluTessCallback(t, 100101, (void (*)(void))tess_vertex);
    gluTessCallback(t, 100104, (void (*)(void))tess_edge);
    gluTessBeginPolygon(t, NULL);
    gluTessBeginContour(t);
    for (int i = 0; i < 6; i++) gluTessVertex(t, outer[i], outer[i]);
    gluTessEndContour(t);
    gluTessBeginContour(t);
    for (int i = 0; i < 4; i++) gluTessVertex(t, hole[i], hole[i]);
    gluTessEndContour(t);
    gluTessEndPolygon(t);
    CHECK(area > 59.999 && area < 60.001);

    // the same through the older calls
    area = 0;
    gluBeginPolygon(t);
    for (int i = 0; i < 6; i++) gluTessVertex(t, outer[i], outer[i]);
    gluNextContour(t, 100122);
    for (int i = 0; i < 4; i++) gluTessVertex(t, hole[i], hole[i]);
    gluEndPolygon(t);
    CHECK(area > 59.999 && area < 60.001);

    // a bow tie, whose halves' signed areas cancel out
    static double bow[4][3] = {{0, 0}, {2, 2}, {0, 2}, {2, 0}};
    area = 0;
    gluTessCallback(t, 100105, (void (*)(void))tess_combine);
    gluBeginPolygon(t);
    for (int i = 0; i < 4; i++) gluTessVertex(t, bow[i], bow[i]);
    gluEndPolygon(t);
    CHECK(area > 1.999 && area < 2.001);
    gluDeleteTess(t);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSOpenGLPixelFormatAttribute legacy[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFADepthSize, 24, 0};
        NSOpenGLPixelFormatAttribute core[] = {NSOpenGLPFAOpenGLProfile, NSOpenGLProfileVersion3_2Core, NSOpenGLPFASamples, 4, 0};
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:legacy];
        if (!format) {
            puts("appkit opengl skipped: the host has no OpenGL");
            return 0;
        }
        int depth = 0;
        [format getValues:&depth forAttribute:NSOpenGLPFADepthSize forVirtualScreen:0];
        CHECK(depth == 24);

        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Scene *scene = [[Scene alloc] initWithFrame:NSMakeRect(20, 10, 100, 60) pixelFormat:format];
        [w.contentView addSubview:scene];
        [w orderFront:nil];
        [w display];
        CHECK(scene->prepared == 1 && scene->reshaped == 1 && scene->drawn > 0);
        // the view spans rows 30 to 90 from the top, columns 20 to 120
        CHECK(pixel(w, 70, 35) == 0xffff0000 && pixel(w, 70, 85) == 0xff0000ff);
        CHECK(pixel(w, 21, 31) == 0xffff0000 && pixel(w, 118, 88) == 0xff0000ff);
        CHECK(pixel(w, 10, 50) == pixel(w, 5, 5) && pixel(w, 130, 50) == pixel(w, 5, 5));

        [scene setFrameSize:NSMakeSize(150, 80)];
        [w display];
        int size[4];
        glGetIntegerv(0x0BA2, size);
        CHECK(scene->prepared == 1 && scene->reshaped == 2 && size[2] == 150 && size[3] == 80);
        CHECK(pixel(w, 160, 15) == 0xffff0000 && pixel(w, 160, 85) == 0xff0000ff);

        // drawn outside drawRect:, as games do
        [scene.openGLContext makeCurrentContext];
        glClearColor(0, 1, 0, 1);
        glClear(0x4000);
        CHECK(!strncmp(glGetString(0x1F02), "2.1", 3) && !strncmp(glGetString(0x8B8C), "1.20", 4));
        CHECK(strstr(glGetString(0x1F03), "GL_ARB_vertex_shader ") && strstr(glGetString(0x1F03), "GL_APPLE_vertex_array_object "));
        CHECK(!strstr(glGetString(0x1F03), "GL_ARB_buffer_storage "));
        [scene.openGLContext flushBuffer];
        CHECK(pixel(w, 70, 50) == 0xff00ff00);
        glu();

        // a context made current through CGL stays so when its object goes
        [NSOpenGLContext clearCurrentContext];
        CGLContextObj plain = scene.openGLContext.CGLContextObj;
        CGLSetCurrentContext(plain);
        @autoreleasepool { CHECK([NSOpenGLContext currentContext].CGLContextObj == plain); }
        CHECK(CGLGetCurrentContext() == plain);

        // a view drawn from outside before its window first draws
        NSOpenGLView *early = [[NSOpenGLView alloc] initWithFrame:NSMakeRect(130, 60, 40, 30) pixelFormat:format];
        [w.contentView addSubview:early];
        CHECK(early.openGLContext.view == early);
        [early.openGLContext makeCurrentContext];
        glClearColor(1, 1, 0, 1);
        glClear(0x4000);
        [early.openGLContext flushBuffer];
        [w display];
        CHECK(pixel(w, 165, 15) == 0xffffff00);
        [early removeFromSuperview];
        [scene.openGLContext makeCurrentContext];

        NSOpenGLContext *first = scene.openGLContext;
        unsigned texture = 0, array = 0;
        glGenTextures(1, &texture);
        glBindTexture(0x0DE1, texture);
        glGenVertexArraysAPPLE(1, &array);
        CHECK(texture && array);
        NSOpenGLContext *sharing = [[NSOpenGLContext alloc] initWithFormat:format shareContext:first];
        [sharing makeCurrentContext];
        CHECK(glIsTexture(texture) && [NSOpenGLContext currentContext] == sharing);

        NSOpenGLContext *modern = [[NSOpenGLContext alloc] initWithFormat:[[NSOpenGLPixelFormat alloc] initWithAttributes:core] shareContext:nil];
        [modern makeCurrentContext];
        int major = 0, minor = 0, profile = 0;
        glGetIntegerv(0x821B, &major);
        glGetIntegerv(0x821C, &minor);
        glGetIntegerv(0x9126, &profile);
        CHECK(major * 10 + minor >= 32 && major * 10 + minor <= 41 && (profile & 1) && !glIsTexture(texture));
        CHECK(glGetString(0x1F02) && atof(glGetString(0x1F02)) == major + minor / 10.0 && atof(glGetString(0x8B8C)) <= 4.1);
        // only what macOS has is reported, as programs look up what goes with it
        int extensions = 0;
        glGetIntegerv(0x821D, &extensions);
        CHECK(extensions > 0 && !glGetError());
        for (int i = 0; i < extensions; i++) {
            const char *name = glGetStringi(0x1F03, i);
            CHECK(name && strcmp(name, "GL_ARB_buffer_storage") && strcmp(name, "GL_ARB_compute_shader"));
        }
        CHECK(!glGetStringi(0x1F03, extensions) && glGetError() == 0x501);
        // a multisampled frame reaches the window too
        NSView *smooth = [[NSView alloc] initWithFrame:NSMakeRect(130, 60, 40, 30)];
        [w.contentView addSubview:smooth];
        modern.view = smooth;
        [modern makeCurrentContext];
        glClearColor(0, 1, 1, 1);
        glClear(0x4000);
        [modern flushBuffer];
        CHECK(pixel(w, 150, 25) == 0xff00ffff && glGetError() == 0);

        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [NSThread detachNewThreadWithBlock:^{
            CHECK(!CGLGetCurrentContext());
            [first makeCurrentContext];
            CHECK(glIsTexture(texture));
            [NSOpenGLContext clearCurrentContext];
            dispatch_semaphore_signal(done);
        }];
        // current in one thread at a time
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        CHECK(CGLGetCurrentContext() == modern.CGLContextObj);
        [NSOpenGLContext clearCurrentContext];
        CHECK(!CGLGetCurrentContext() && ![NSOpenGLContext currentContext]);
        puts("appkit opengl ok");
    }
    return 0;
}
