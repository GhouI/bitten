/* The gl functions: the host's, and the few of Apple's own that are other
 * names for standard ones. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "opengl.h"

/* What a function the host lacks does: nothing, and returns 0. */
long dx_gl_missing(void) { return 0; }

#define GL(name)                 \
    extern void bitten_##name(void); \
    DX_EXPORT("_" #name, bitten_##name);
#include "names.h"
#undef GL

extern void *bitten_gl_slots[];
static const char *const gl_names[] = {
#define GL(name) #name,
#include "names.h"
#undef GL
};

/* ---- the version and extensions a program is told of ---- */
/* At most 4.1, or 2.1 in a legacy context, and the extensions macOS has. A program that sees another one, such as
 * GL_ARB_buffer_storage, asks OpenGL.framework for functions it never had. */
static const char *const mac_extensions[] = {
    "APPLE_aux_depth_stencil", "APPLE_client_storage", "APPLE_container_object_shareable", "APPLE_element_array", "APPLE_fence",
    "APPLE_float_pixels", "APPLE_flush_buffer_range", "APPLE_flush_render", "APPLE_object_purgeable", "APPLE_packed_pixels",
    "APPLE_pixel_buffer", "APPLE_rgb_422", "APPLE_row_bytes", "APPLE_specular_vector", "APPLE_texture_range",
    "APPLE_transform_hint", "APPLE_vertex_array_object", "APPLE_vertex_array_range", "APPLE_vertex_point_size",
    "APPLE_vertex_program_evaluators", "APPLE_ycbcr_422", "ARB_ES2_compatibility", "ARB_blend_func_extended",
    "ARB_color_buffer_float", "ARB_depth_buffer_float", "ARB_depth_clamp", "ARB_depth_texture", "ARB_draw_buffers",
    "ARB_draw_buffers_blend", "ARB_draw_elements_base_vertex", "ARB_draw_indirect", "ARB_draw_instanced",
    "ARB_explicit_attrib_location", "ARB_fragment_program", "ARB_fragment_program_shadow", "ARB_fragment_shader",
    "ARB_framebuffer_object", "ARB_framebuffer_sRGB", "ARB_gpu_shader5", "ARB_gpu_shader_fp64", "ARB_half_float_pixel",
    "ARB_half_float_vertex", "ARB_instanced_arrays", "ARB_internalformat_query", "ARB_multisample", "ARB_multitexture",
    "ARB_occlusion_query", "ARB_occlusion_query2", "ARB_pixel_buffer_object", "ARB_point_parameters", "ARB_point_sprite",
    "ARB_provoking_vertex", "ARB_sample_shading", "ARB_sampler_objects", "ARB_seamless_cube_map", "ARB_separate_shader_objects",
    "ARB_shader_bit_encoding", "ARB_shader_objects", "ARB_shader_subroutine", "ARB_shader_texture_lod",
    "ARB_shading_language_100", "ARB_shading_language_include", "ARB_shadow", "ARB_shadow_ambient", "ARB_sync",
    "ARB_tessellation_shader", "ARB_texture_border_clamp", "ARB_texture_buffer_object_rgb32", "ARB_texture_compression",
    "ARB_texture_compression_rgtc", "ARB_texture_cube_map", "ARB_texture_cube_map_array", "ARB_texture_env_add",
    "ARB_texture_env_combine", "ARB_texture_env_crossbar", "ARB_texture_env_dot3", "ARB_texture_float", "ARB_texture_gather",
    "ARB_texture_mirrored_repeat", "ARB_texture_non_power_of_two", "ARB_texture_query_lod", "ARB_texture_rectangle",
    "ARB_texture_rg", "ARB_texture_rgb10_a2ui", "ARB_texture_storage", "ARB_texture_swizzle", "ARB_timer_query",
    "ARB_transform_feedback2", "ARB_transform_feedback3", "ARB_transpose_matrix", "ARB_vertex_array_bgra",
    "ARB_vertex_attrib_64bit", "ARB_vertex_blend", "ARB_vertex_buffer_object", "ARB_vertex_program", "ARB_vertex_shader",
    "ARB_vertex_type_2_10_10_10_rev", "ARB_viewport_array", "ARB_window_pos", "ATI_separate_stencil",
    "ATI_texture_env_combine3", "ATI_texture_float", "ATI_texture_mirror_once", "EXT_abgr", "EXT_bgra", "EXT_bindable_uniform",
    "EXT_blend_color", "EXT_blend_equation_separate", "EXT_blend_func_separate", "EXT_blend_minmax", "EXT_blend_subtract",
    "EXT_clip_volume_hint", "EXT_debug_label", "EXT_debug_marker", "EXT_depth_bounds_test", "EXT_draw_buffers2",
    "EXT_draw_range_elements", "EXT_fog_coord", "EXT_framebuffer_blit", "EXT_framebuffer_multisample",
    "EXT_framebuffer_multisample_blit_scaled", "EXT_framebuffer_object", "EXT_framebuffer_sRGB", "EXT_geometry_shader4",
    "EXT_gpu_program_parameters", "EXT_gpu_shader4", "EXT_multi_draw_arrays", "EXT_packed_depth_stencil", "EXT_packed_float",
    "EXT_provoking_vertex", "EXT_rescale_normal", "EXT_secondary_color", "EXT_separate_specular_color", "EXT_shadow_funcs",
    "EXT_stencil_two_side", "EXT_stencil_wrap", "EXT_texture_array", "EXT_texture_compression_dxt1",
    "EXT_texture_compression_s3tc", "EXT_texture_env_add", "EXT_texture_filter_anisotropic", "EXT_texture_integer",
    "EXT_texture_lod_bias", "EXT_texture_rectangle", "EXT_texture_sRGB", "EXT_texture_sRGB_decode",
    "EXT_texture_shared_exponent", "EXT_timer_query", "EXT_transform_feedback", "EXT_vertex_array_bgra", "IBM_rasterpos_clip",
    "NV_blend_square", "NV_conditional_render", "NV_depth_clamp", "NV_fog_distance", "NV_light_max_exponent",
    "NV_texgen_reflection", "NV_texture_barrier", "SGIS_generate_mipmap", "SGIS_texture_edge_clamp", "SGIS_texture_lod",
    "SGI_color_matrix",
};
static int by_name(const void *a, const void *b) { return strcmp(a, *(const char *const *)b); }
static bool mac_has(const char *extension) {
    return !strncmp(extension, "GL_", 3) &&
           bsearch(extension + 3, mac_extensions, sizeof mac_extensions / sizeof *mac_extensions, sizeof *mac_extensions, by_name);
}

enum {
    VERSION = 0x1F02, EXTENSIONS = 0x1F03, SHADING_LANGUAGE_VERSION = 0x8B8C, MAJOR_VERSION = 0x821B, MINOR_VERSION = 0x821C,
    NUM_EXTENSIONS = 0x821D, CONTEXT_PROFILE_MASK = 0x9126, CORE_PROFILE = 1,
};
static const unsigned char *(*host_glGetString)(unsigned);
static const unsigned char *(*host_glGetStringi)(unsigned, unsigned);
static void (*host_glGetIntegerv)(unsigned, int *);

/* The wanted-th extension macOS has too; with none wanted, counts them. */
static const unsigned char *shared_extension(unsigned wanted, int *count) {
    int all = 0;
    unsigned seen = 0;
    host_glGetIntegerv(NUM_EXTENSIONS, &all);
    for (int i = 0; i < all; i++) {
        const unsigned char *name = host_glGetStringi(EXTENSIONS, (unsigned)i);
        if (name && mac_has((const char *)name) && seen++ == wanted && !count) return name;
    }
    if (count) *count = (int)seen;
    return count ? NULL : host_glGetStringi(EXTENSIONS, (unsigned)all); /* sets the error */
}
static const unsigned char *shown_glGetStringi(unsigned name, unsigned i) {
    return name == EXTENSIONS ? shared_extension(i, NULL) : host_glGetStringi(name, i);
}
static bool core_profile(void) {
    int profile = 0;
    host_glGetIntegerv(CONTEXT_PROFILE_MASK, &profile);
    return profile & CORE_PROFILE;
}
/* The context's version as 41, 21 and so on. */
static int shown_version(bool core) {
    int major = 0, minor = 0, most = core ? 41 : 21;
    host_glGetIntegerv(MAJOR_VERSION, &major);
    host_glGetIntegerv(MINOR_VERSION, &minor);
    return major && major * 10 + minor < most ? major * 10 + minor : most;
}
static void shown_glGetIntegerv(unsigned name, int *value) {
    if (name == NUM_EXTENSIONS) shared_extension(0, value);
    else if (name == MAJOR_VERSION) *value = shown_version(core_profile()) / 10;
    else if (name == MINOR_VERSION) *value = shown_version(core_profile()) % 10;
    else host_glGetIntegerv(name, value);
}

/* The extensions both have, and Apple's own that bitten adds. */
static char *shown_extensions(const char *all) {
    static const char apple[] = "GL_APPLE_fence GL_APPLE_flush_buffer_range GL_APPLE_flush_render GL_APPLE_vertex_array_object ";
    char *copy = strdup(all), *shown = calloc(1, strlen(all) + sizeof apple + 1);
    if (copy && shown) {
        char *rest = copy, *end = stpcpy(shown, apple);
        for (char *one; (one = strsep(&rest, " "));)
            if (mac_has(one) && !strstr(apple, one)) end = stpcpy(stpcpy(end, one), " ");
    }
    free(copy);
    return shown;
}
static const unsigned char *shown_glGetString(unsigned name) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static char *strings[2][3];
    const char *all = (const char *)host_glGetString(name);
    if (!all || (name != VERSION && name != EXTENSIONS && name != SHADING_LANGUAGE_VERSION)) return (const unsigned char *)all;
    bool core = core_profile();
    char **shown = &strings[core][name == VERSION ? 0 : name == EXTENSIONS ? 1 : 2];
    pthread_mutex_lock(&lock);
    if (!*shown && name == EXTENSIONS) *shown = shown_extensions(all);
    else if (!*shown) {
        int version = shown_version(core);
        const char *format = name == VERSION ? "%d.%d%s" : "%d.%d0%s", *rest = strchr(all, ' ');
        if (name == SHADING_LANGUAGE_VERSION && !core) version = 12;
        if (name == SHADING_LANGUAGE_VERSION && core && version == 32) version = 15;
        if (asprintf(shown, format, version / 10, version % 10, rest ? rest : "") < 0) *shown = NULL;
    }
    pthread_mutex_unlock(&lock);
    return (const unsigned char *)(*shown ? *shown : all);
}

static void bind_all(void) {
    host_glGetString = dx_gl_host("glGetString");
    host_glGetStringi = dx_gl_host("glGetStringi");
    host_glGetIntegerv = dx_gl_host("glGetIntegerv");
    bool filter = host_glGetString && host_glGetStringi && host_glGetIntegerv;
    for (size_t i = 0; i < sizeof gl_names / sizeof *gl_names; i++) {
        void *f = dx_gl_host(gl_names[i]);
        if (filter && !strcmp(gl_names[i], "glGetString")) f = shown_glGetString;
        else if (filter && !strcmp(gl_names[i], "glGetStringi")) f = shown_glGetStringi;
        else if (filter && !strcmp(gl_names[i], "glGetIntegerv")) f = shown_glGetIntegerv;
        f = dx_gl_surfaces_hook(gl_names[i], f);
        if (f) bitten_gl_slots[i] = f;
    }
}
void dx_gl_bind_all(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, bind_all);
}

/* ---- Apple's extensions ---- */
#define ALIAS(apple, name) DX_EXPORT("_" #apple, bitten_##name)
ALIAS(glBindVertexArrayAPPLE, glBindVertexArray);
ALIAS(glDeleteVertexArraysAPPLE, glDeleteVertexArrays);
ALIAS(glGenVertexArraysAPPLE, glGenVertexArrays);
ALIAS(glIsVertexArrayAPPLE, glIsVertexArray);
ALIAS(glFlushMappedBufferRangeAPPLE, glFlushMappedBufferRange);
ALIAS(glFlushRenderAPPLE, glFlush);
ALIAS(glFinishRenderAPPLE, glFinish);
ALIAS(glSwapAPPLE, glFlush);

/* Hints about memory, which the host manages by itself. */
static void d_hint(void) {}
DX_EXPORT("_glBufferParameteriAPPLE", d_hint);
DX_EXPORT("_glTextureRangeAPPLE", d_hint);
DX_EXPORT("_glVertexArrayRangeAPPLE", d_hint);
DX_EXPORT("_glFlushVertexArrayRangeAPPLE", d_hint);
DX_EXPORT("_glVertexArrayParameteriAPPLE", d_hint);
static unsigned d_purge(unsigned type, unsigned name, unsigned option) {
    (void)type, (void)name;
    return option;
}
DX_EXPORT("_glObjectPurgeableAPPLE", d_purge);
DX_EXPORT("_glObjectUnpurgeableAPPLE", d_purge);

/* Fences, each finished as soon as anyone asks. */
static void d_glGenFencesAPPLE(int n, unsigned *fences) {
    static unsigned last;
    while (n-- > 0) *fences++ = __atomic_add_fetch(&last, 1, __ATOMIC_RELAXED);
}
DX_FN(glGenFencesAPPLE);
DX_EXPORT("_glDeleteFencesAPPLE", d_hint);
DX_EXPORT("_glSetFenceAPPLE", d_hint);
static unsigned char d_glIsFenceAPPLE(unsigned fence) { return fence != 0; }
DX_FN(glIsFenceAPPLE);
static unsigned char d_glTestFenceAPPLE(unsigned fence) {
    (void)fence;
    bitten_glFinish();
    return 1;
}
DX_FN(glTestFenceAPPLE);
static unsigned char d_glTestObjectAPPLE(unsigned type, unsigned name) {
    (void)type;
    return d_glTestFenceAPPLE(name);
}
DX_FN(glTestObjectAPPLE);
ALIAS(glFinishFenceAPPLE, glFinish);
ALIAS(glFinishObjectAPPLE, glFinish);
