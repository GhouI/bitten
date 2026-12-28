// Compute functions compiled from Metal source while the program runs: the
// language and its standard library, function constants, threadgroups with
// barriers and atomics, textures, structures of resources, reflection, and
// the errors for source that does not compile.
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SOURCE(...) @"#include <metal_stdlib>\nusing namespace metal;\n" #__VA_ARGS__

static int failed;
static id<MTLDevice> dev;
static id<MTLCommandQueue> queue;

static id<MTLLibrary> compile(NSString *source, NSDictionary *macros) {
    MTLCompileOptions *o = [MTLCompileOptions new];
    o.preprocessorMacros = macros;
    NSError *e = nil;
    id<MTLLibrary> l = [dev newLibraryWithSource:source options:o error:&e];
    if (!l) printf("%s\n", e.localizedDescription.UTF8String);
    CHECK(l && !e);
    return l;
}
static id<MTLComputePipelineState> pipeline(id<MTLFunction> f) {
    NSError *e = nil;
    CHECK(f && f.functionType == MTLFunctionTypeKernel);
    id<MTLComputePipelineState> p = [dev newComputePipelineStateWithFunction:f error:&e];
    CHECK(p && !e && p.maxTotalThreadsPerThreadgroup >= 1024);
    return p;
}
static id<MTLBuffer> buffer(NSUInteger n) { return [dev newBufferWithLength:n options:MTLResourceStorageModeShared]; }
static void run(id<MTLComputePipelineState> p, MTLSize threads, MTLSize group, void (^bind)(id<MTLComputeCommandEncoder>)) {
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
    [e setComputePipelineState:p];
    bind(e);
    [e dispatchThreads:threads threadsPerThreadgroup:group];
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    CHECK(cb.status == MTLCommandBufferStatusCompleted && !cb.error);
}

// The language: each check that fails sets a bit.
static NSString *const language = SOURCE(
    struct Packed { packed_float3 a; float b; uchar4 c; };
    struct Aligned { float3 a; float b; float2x2 m; };
    template<typename T, int N> T total(vec<T, N> v) { T t = 0; for (int i = 0; i < N; i++) t += v[i]; return t; }
    float pick(device float *p) { return p[0]; }
    float pick(constant float *p) { return p[1]; }
    constant float table[3] = {1.0, 2.5, 4};
    enum class Kind : uint { a = 3, b };
    namespace inner { constant int two = 2; int twice(int x) { return x * two; } }
    void both(thread float &x, thread float2 &y) { x += 1; y.yx = float2(x, 2); }
    bool same(float a, float b) { return abs(a - b) < 1e-4; }
    struct Texel { union { struct { uint x; uint y; }; uint2 xy; }; float2 rg; };
    template<typename T> vec<T, 2> sum_of(vec<T, 3> a, vec<T, 3> b) { return a.xy + b.xy; }
    kernel void language(device uint *out [[buffer(0)]], constant Packed &p [[buffer(1)]], device Aligned *q [[buffer(2)]]) {
        int n = 0;
        auto ok = [&](bool b) { if (!b) out[n / 32] |= 1u << (n % 32); n++; };
        float4 v = float4(1, 2, 3, 4);                             /* 0: vectors */
        ok(all(v.wzyx == float4(4, 3, 2, 1)));
        ok(all(v.rg == v.xy) && v.b == 3);
        v.xz += 1.0; ok(all(v == float4(2, 2, 4, 4)));
        v.zy = v.xw; ok(all(v == float4(2, 4, 2, 4)));
        ok(all(float3(1, float2(2, 3)) == float3(float2(1, 2), 3)));
        ok(total(int3(1, 2, 3)) == 6 && total(v) == 12);
        ok(all(int2(7, -7) / 2 == int2(3, -3)) && all(int2(7, -7) % 4 == int2(3, -3)));
        ok(all((uint2(1, 2) << 3) == uint2(8, 16)));
        ok(any(bool2(false, true)) && !all(bool2(false, true)));
        ok(all(select(float2(1, 2), float2(3, 4), bool2(true, false)) == float2(3, 2)));
        ok(sizeof(float3) == 16 && sizeof(packed_float3) == 12 && sizeof(Packed) == 20);   /* 10: layout */
        ok(sizeof(Aligned) == 48 && sizeof(half4) == 8 && sizeof(float3x3) == 48 && sizeof(bool) == 1);
        ok(p.a.y == 2 && all(p.a * 2 == float3(2, 4, 6)) && p.b == 4 && p.c.w == 200);
        ok(q->a.z == 3 && q->b == 4 && all(q->m[1] == float2(7, 8)));
        q->a = p.a + 1; q[0].m = float2x2(1); q->b = pick((device float *)&q->a) + pick(table);
        ok(all(q->a == float3(2, 3, 4)) && q->b == 4.5 && q->m[0][0] == 1 && q->m[1][0] == 0);
        float4x4 m = float4x4(1); m[3] = float4(1, 2, 3, 1);        /* 15: matrices */
        ok(all((m * float4(1, 1, 1, 1)).xyz == float3(2, 3, 4)));
        ok(all((m * m)[3] == float4(2, 4, 6, 1)) && same(determinant(float3x3(2)), 8));
        ok(all(transpose(m)[0] == float4(1, 0, 0, 1)));
        ok(same(dot(float3(1, 2, 3), float3(4, 5, 6)), 32) && all(cross(float3(1, 0, 0), float3(0, 1, 0)) == float3(0, 0, 1)));
        ok(same(length(float2(3, 4)), 5) && same(length(normalize(float3(1, 2, 3))), 1));
        ok(same(mix(1.0, 3.0, 0.25), 1.5) && same(clamp(5.0, 0.0, 2.0), 2) && saturate(-1.0) == 0);   /* 20: functions */
        ok(same(fract(-1.25), 0.75) && same(fmod(-5.5, 2.0), -1.5) && sign(-3.0) == -1 && step(1.0, 2.0) == 1);
        ok(same(pow(2.0, 10.0), 1024) && same(exp2(3.0), 8) && same(rsqrt(4.0), 0.5) && same(atan2(1.0, 1.0), M_PI_4_F));
        ok(same(smoothstep(0.0, 1.0, 0.5), 0.5) && same(sin(1.0), 0.841471) && same(cos(1.0), 0.540302));
        ok(popcount(0xf0u) == 4 && clz(1u) == 31 && ctz(8u) == 3 && reverse_bits(1u) == 0x80000000u);
        ok(extract_bits(0xabcdu, 4, 8) == 0xbc && insert_bits(0u, 5u, 4, 4) == 0x50);
        ok(as_type<uint>(1.0f) == 0x3f800000u && all(as_type<uchar4>(0x04030201u) == uchar4(1, 2, 3, 4)));
        ok(pack_float_to_unorm4x8(float4(1, 0, 0, 1)) == 0xff0000ffu && same(unpack_unorm4x8_to_float(0xff00u).y, 1));
        ok(as_type<uint>(half2(1.0h, -2.0h)) == 0xc0003c00u);
        ok(uint(Kind::b) == 4 && inner::twice(4) == 8);
        ok(max3(1, 5, 3) == 5 && median3(1, 5, 3) == 3 && isnan(NAN) && isinf(INFINITY) && !isfinite(INFINITY));   /* 30 */
        float ray_data = 1; float x = ray_data; float2 y; both(x, y); ok(x == 2 && y.y == 2 && y.x == 2);
        int e; float f = frexp(8.0, e); ok(f == 0.5 && e == 4);
        array<float, 4> a = {{1, 2, 3, 4}}; ok(a[2] == 3 && a.size() == 4);
        uint3 u = uint3(float3(1.9, 2.1, 3)); ok(all(u == uint3(1, 2, 3)) && all(u.xyz.zy == uint2(3, 2)));
        ok(all(max(float2(1, 4), 2.0) == float2(2, 4)) && all(-v == 0 - v) && all(~uint2(0) == uint2(UINT_MAX)));
        float none = as_type<float>(p.c.x * 0x7fc00000u);           /* 36: a NaN the compiler does not see */
        ok(isnan(none) && clamp(none, 0.0, 1.0) == 0 && max(2.0, none) == 2 && all(saturate(float3(none, 2, 0.5)) == float3(0, 1, 0.5)));
        packed_int3 whole = packed_int3(1, -2, 3);                  /* packed vectors of other types */
        ok(all(float3(whole) == float3(1, -2, 3)) && all(float3(packed_float3(whole)) == float3(1, -2, 3)) && all(uint2(packed_float2(1.5, 2)) == uint2(1, 2)));
        Texel t; t.xy = uint2(4, 5); t.rg = float2(1, 2); t.rg.x = 3;   /* fields named like swizzles */
        ok(all(sum_of(int3(1, 2, 3), int3(4)) == int2(5, 6)) && t.x + t.y == 9 && all(t.xy + 1 == uint2(5, 6)) && all(t.rg == float2(3, 2)));
        float3 c[2]; c[0].xy = c[1].yx = float2(1, 2); ok(all(c[0].xy == float2(1, 2)) && all(c[1].xy == float2(2, 1)));
        ok(VALUE == 7);
        out[2] = n;
    });

static NSString *const constants = SOURCE(
    constant bool flip [[function_constant(0)]];
    constant int slot [[function_constant(1)]];
    constant float scale [[function_constant(2)]];
    constant int next = slot + 1;
    constant bool scaled = is_function_constant_defined(scale);
    kernel void constants(device float *out [[buffer(next)]], constant float *in [[buffer(slot)]],
                          constant float &extra [[buffer(9), function_constant(flip)]], uint i [[thread_position_in_grid]]) {
        out[i] = in[i] * (scaled ? scale : 1) + (flip ? extra : 0);
    });

static NSString *const groups = SOURCE(
    kernel void counts(device packed_uint3 *out [[buffer(0)]], uint3 groups [[threadgroups_per_grid]], uint3 grid [[threads_per_grid]],
                       uint i [[thread_index_in_threadgroup]]) {
        if (i == 0) { out[0] = groups; out[1] = grid; }
    }
    template<typename T> T most(threadgroup T &at, T v) { return atomic_fetch_max_explicit((threadgroup _atomic<T> *)&at, v, memory_order_relaxed); }
    struct Holder {
        threadgroup uint (&held)[16];
        Holder(threadgroup uint (&h)[16]) : held(h) {}
        void add(uint i, uint v) { held[i] += v; }
    };
    kernel void groups(device atomic_uint *total [[buffer(0)]], device uint *out [[buffer(1)]], threadgroup uint *shared [[threadgroup(0)]],
                       uint3 at [[thread_position_in_grid]], uint3 local [[thread_position_in_threadgroup]],
                       uint i [[thread_index_in_threadgroup]], uint3 group [[threadgroup_position_in_grid]],
                       uint3 count [[threads_per_threadgroup]]) {
        threadgroup uint highest;
        if (i == 0) highest = 0;
        shared[i] = at.x;
        threadgroup_barrier(mem_flags::mem_threadgroup);
        uint sum = 0;
        for (uint k = 0; k < count.x; k++) sum += shared[(i + k) % count.x];
        most(highest, at.x);
        threadgroup_barrier(mem_flags::mem_threadgroup);
        atomic_fetch_add_explicit(total, 1, memory_order_relaxed);
        threadgroup uint own[16];
        own[i] = 1;
        threadgroup_barrier(mem_flags::mem_threadgroup);
        Holder(own).add(i, i);
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (own[(i + 1) % count.x] != (i + 1) % count.x + 1) sum = 0;
        out[at.x] = sum * 1000 + highest + group.x * 100000;
    });

static NSString *const textures = SOURCE(
    struct Set { texture2d<float> image [[id(0)]]; sampler smooth [[id(1)]]; array<device float *, 2> to [[id(2)]]; };
    kernel void textures(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
                         texture3d<uint, access::read_write> cube [[texture(2)]], uint2 at [[thread_position_in_grid]]) {
        constexpr sampler s(coord::normalized, address::repeat, filter::linear);
        float2 size = float2(in.get_width(), in.get_height());
        out.write(at.y == 0 ? in.read(at) : in.sample(s, (float2(at) + 1) / size), at);
        if (at.y == 0) cube.write(cube.read(uint3(at.x, 0, 1)) + 5, uint3(at.x, 0, 1));
    }
    kernel void set(constant Set &set [[buffer(0)]]) {
        set.to[1][0] = set.image.sample(set.smooth, float2(0.5)).x;
    });

// Pointers to variables, kept in structures and chosen as the shader runs; and beside pointers to buffers.
static NSString *const pointers = SOURCE(
    struct Parts { thread float *parts[4]; thread int *n; };
    struct Either { thread float *mine; device float *theirs; float get(int which) thread { return which ? *theirs : *mine; } };
    struct Any { const thread float &a; const thread float &b; device float *c; bool on[3]; };
    kernel void pointers(device float *out [[buffer(0)]], constant uint2 &from [[buffer(1)]], uint i [[thread_position_in_grid]]) {
        float a = i, b = 10 + i, c = 20 + i, d = 30 + i;
        int n = 0;
        Parts p = {{&a, &b, &c, &d}, &n};
        for (uint k = 0; k < from.y; k++) { *p.parts[(from.x + k) & 3] += k + 1; *p.n += 1; }
        Any any = {b, c, out + 8 + i, {true, i > 1, false}};
        const thread float *const thread *chosen = (const thread float *const thread *)&any;
        Either e = {&d, out + 8 + i};
        out[i] = a + b * 2 + c * 3 + d * 4 + n * 1000 + (any.on[from.y & 1] ? *chosen[from.x & 1] * 10000 : 0) + e.get(i & 1);
    });

// A depth buffer as the pass before left it, read in the ways there are.
static NSString *const depths = SOURCE(
    kernel void depths(depth2d<float> d [[texture(0)]], texture2d<float, access::write> fine [[texture(1)]], texture2d<float, access::write> coarse [[texture(2)]],
                       device float *out [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        constexpr sampler near(filter::nearest);
        float4 g = d.gather(near, float2(at * 2 + 1) / float2(d.get_width(), d.get_height()));
        fine.write(float4(g.w), at * 2);
        coarse.write(float4(max(max(g.x, g.y), max(g.z, g.w))), at);
        if (all(at == 0)) { out[0] = g.x; out[1] = d.read(uint2(1, 1)); out[2] = d.sample(near, float2(0.5)); out[3] = fine.get_width() * 100 + coarse.get_width(); }
    });

// Coordinates in texels, of a texture with levels and layers.
static NSString *const by_texel = SOURCE(
    constexpr sampler exact(coord::pixel, address::clamp_to_zero, filter::nearest);
    constexpr sampler edge(coord::pixel, address::clamp_to_edge, filter::nearest);
    constexpr sampler smooth(coord::pixel, address::clamp_to_edge, filter::linear);
    kernel void by_texel(texture2d_array<float> t [[texture(0)]], device float *out [[buffer(0)]], uint i [[thread_position_in_grid]]) {
        if (i < 49) { out[i] = t.sample(exact, float2(i, 3), 1, level(0)).x; return; }
        out[49] = t.sample(exact, float2(5, 2), 0, level(1)).x;
        out[50] = t.sample(exact, float2(-1, 2), 0, level(0)).x;
        out[51] = t.sample(edge, float2(60, 2), 0, level(0)).x;
        out[52] = t.sample(exact, float2(5, 2), 1, level(0), int2(-2, 4)).x;
        out[53] = t.sample(smooth, float2(6, 2.5), 1, level(0)).x;
        out[54] = t.gather(exact, float2(6, 3), 1).w;
    });

int main(int argc, char **argv) {
    dev = MTLCreateSystemDefaultDevice();
    queue = [dev newCommandQueue];
    NSError *err = nil;
    id<MTLLibrary> lib = compile(language, @{@"VALUE" : @7});
    CHECK([lib.functionNames isEqual:@[ @"language" ]]);
    CHECK(![lib newFunctionWithName:@"pick"]);
    id<MTLBuffer> out = buffer(64), packed = buffer(32), aligned = buffer(64);
    memcpy(packed.contents, (float[]){1, 2, 3, 4}, 16);
    memcpy((char *)packed.contents + 16, (uint8_t[]){1, 2, 3, 200}, 4);
    memcpy(aligned.contents, (float[]){1, 2, 3, 0, 4, 0, 5, 6, 7, 8}, 40);
    run(pipeline([lib newFunctionWithName:@"language"]), MTLSizeMake(1, 1, 1), MTLSizeMake(1, 1, 1), ^(id<MTLComputeCommandEncoder> e) {
        [e setBuffer:out offset:0 atIndex:0];
        [e setBuffer:packed offset:0 atIndex:1];
        [e setBuffer:aligned offset:0 atIndex:2];
    });
    const uint32_t *w = out.contents;
    for (uint32_t i = 0; i < w[2]; i++)
        if (w[i / 32] >> (i % 32) & 1) printf("FAIL language check %u\n", i);
    CHECK(w[2] == 41 && !w[0] && !w[1]);

    /* function constants: the slots the buffers are in, an argument that is there or not */
    lib = compile(constants, nil);
    MTLFunctionConstantValues *values = [MTLFunctionConstantValues new];
    for (int flip = 0; flip < 2; flip++) {
        BOOL f = flip;
        int slot = 3 + flip;
        float scale = 10;
        [values setConstantValue:&f type:MTLDataTypeBool atIndex:0];
        [values setConstantValue:&slot type:MTLDataTypeInt withName:@"slot"];
        if (flip) [values setConstantValue:&scale type:MTLDataTypeFloat atIndex:2];
        id<MTLFunction> fn = [lib newFunctionWithName:@"constants" constantValues:values error:&err];
        MTLComputePipelineDescriptor *d = [MTLComputePipelineDescriptor new];
        d.computeFunction = fn;
        MTLComputePipelineReflection *r = nil;
        id<MTLComputePipelineState> p = [dev newComputePipelineStateWithDescriptor:d options:MTLPipelineOptionArgumentInfo reflection:&r error:&err];
        CHECK(p && r.arguments.count == 3);
        CHECK(r.arguments[0].index == (NSUInteger)slot + 1 && r.arguments[0].bufferDataSize == 4 && [r.arguments[0].name isEqual:@"out"]);
        CHECK(r.arguments[2].active == f && r.arguments[2].index == 9);
        run(p, MTLSizeMake(3, 1, 1), MTLSizeMake(2, 1, 1), ^(id<MTLComputeCommandEncoder> e) {
            [e setBytes:(float[]){1, 2, 3} length:12 atIndex:(NSUInteger)slot];
            [e setBytes:(float[]){0.5} length:4 atIndex:9];
            [e setBuffer:out offset:16 atIndex:(NSUInteger)slot + 1];
        });
        const float *o = (const float *)out.contents + 4;
        CHECK(flip ? o[0] == 10.5 && o[1] == 20.5 && o[2] == 30.5 : o[0] == 1 && o[1] == 2 && o[2] == 3);
    }
    CHECK(![lib newFunctionWithName:@"missing" constantValues:values error:&err] && err);

    lib = compile(pointers, nil);
    id<MTLBuffer> numbers = buffer(64);
    for (int i = 0; i < 4; i++) ((float *)numbers.contents)[8 + i] = 100 * (i + 1);
    run(pipeline([lib newFunctionWithName:@"pointers"]), MTLSizeMake(4, 1, 1), MTLSizeMake(4, 1, 1), ^(id<MTLComputeCommandEncoder> e) {
        [e setBuffer:numbers offset:0 atIndex:0];
        [e setBytes:(uint32_t[]){3, 6} length:8 atIndex:1];
    });
    for (int i = 0; i < 4; i++) {
        float v[4] = {i, 10 + i, 20 + i, 30 + i};
        for (int k = 0; k < 6; k++) v[(3 + k) & 3] += k + 1;
        float want = v[0] + v[1] * 2 + v[2] * 3 + v[3] * 4 + 6000 + v[2] * 10000 + (i & 1 ? 100 * (i + 1) : v[3]);
        if (((float *)numbers.contents)[i] != want) failed = printf("FAIL pointers %d: %g, not %g\n", i, ((float *)numbers.contents)[i], want);
    }

    /* threadgroups: 100 threads by 16, so the last group has 4 */
    lib = compile(groups, nil);
    id<MTLBuffer> total = buffer(4), per = buffer(400);
    id<MTLComputePipelineState> gp = pipeline([lib newFunctionWithName:@"groups"]);
    run(gp, MTLSizeMake(96, 1, 1), MTLSizeMake(16, 1, 1), ^(id<MTLComputeCommandEncoder> e) {
        [e setBuffer:total offset:0 atIndex:0];
        [e setBuffer:per offset:0 atIndex:1];
        [e setThreadgroupMemoryLength:64 atIndex:0];
    });
    CHECK(*(uint32_t *)total.contents == 96);
    for (uint32_t i = 0; i < 96; i++) {
        uint32_t g = i / 16, sum = 16 * (g * 16) + 120;
        CHECK(((uint32_t *)per.contents)[i] == sum * 1000 + g * 16 + 15 + g * 100000);
    }
    id<MTLBuffer> indirect = [dev newBufferWithBytes:(uint32_t[]){2, 1, 1} length:12 options:0];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLComputeCommandEncoder> ce = [cb computeCommandEncoder];
    [ce setComputePipelineState:gp];
    [ce setBuffer:total offset:0 atIndex:0];
    [ce setBuffer:per offset:0 atIndex:1];
    [ce setThreadgroupMemoryLength:64 atIndex:0];
    [ce dispatchThreadgroupsWithIndirectBuffer:indirect indirectBufferOffset:0 threadsPerThreadgroup:MTLSizeMake(16, 1, 1)];
    [ce endEncoding];
    id<MTLSharedEvent> event = [dev newSharedEvent];
    [cb encodeSignalEvent:event value:5];
    CHECK(event.signaledValue == 0);
    [cb commit];
    [cb waitUntilCompleted];
    CHECK(*(uint32_t *)total.contents == 128 && event.signaledValue == 5);
    for (int how = 0; how < 2; how++) {              /* what the dispatch is, said here and in a buffer */
        id<MTLBuffer> counts = buffer(24);
        const uint32_t n[3] = {2, 3, 1}, want[6] = {2, 3, 1, 8, 6, 5};
        cb = [queue commandBuffer];
        ce = [cb computeCommandEncoder];
        [ce setComputePipelineState:pipeline([lib newFunctionWithName:@"counts"])];
        [ce setBuffer:counts offset:0 atIndex:0];
        if (how) [ce dispatchThreadgroupsWithIndirectBuffer:[dev newBufferWithBytes:n length:12 options:0] indirectBufferOffset:0 threadsPerThreadgroup:MTLSizeMake(4, 2, 5)];
        else [ce dispatchThreadgroups:MTLSizeMake(2, 3, 1) threadsPerThreadgroup:MTLSizeMake(4, 2, 5)];
        [ce endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        CHECK(!memcmp(counts.contents, want, sizeof want));
    }

    /* textures */
    lib = compile(textures, nil);
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:2 height:2 mipmapped:NO];
    id<MTLTexture> in = [dev newTextureWithDescriptor:td];
    const uint8_t texels[16] = {255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255};
    [in replaceRegion:MTLRegionMake2D(0, 0, 2, 2) mipmapLevel:0 withBytes:texels bytesPerRow:8];
    td.pixelFormat = MTLPixelFormatRGBA32Float;
    td.usage = MTLTextureUsageShaderWrite;
    id<MTLTexture> to = [dev newTextureWithDescriptor:td];
    td.pixelFormat = MTLPixelFormatR16Uint;
    td.textureType = MTLTextureType3D;
    td.depth = 2;
    id<MTLTexture> solid = [dev newTextureWithDescriptor:td];
    CHECK(in && to && solid && solid.depth == 2 && solid.textureType == MTLTextureType3D);
    [solid replaceRegion:MTLRegionMake3D(0, 0, 1, 2, 1, 1) mipmapLevel:0 slice:0 withBytes:(uint16_t[]){10, 65000} bytesPerRow:4 bytesPerImage:4];
    run(pipeline([lib newFunctionWithName:@"textures"]), MTLSizeMake(2, 2, 1), MTLSizeMake(2, 2, 1), ^(id<MTLComputeCommandEncoder> e) {
        [e setTexture:in atIndex:0];
        [e setTexture:to atIndex:1];
        [e setTexture:solid atIndex:2];
    });
    float got[16];
    [to getBytes:got bytesPerRow:32 fromRegion:MTLRegionMake2D(0, 0, 2, 2) mipmapLevel:0];
    CHECK(got[0] == 1 && got[1] == 0 && got[5] == 1 && got[7] == 1);
    CHECK(fabsf(got[8] - 0.5f) < 3e-3 && fabsf(got[9] - 0.5f) < 3e-3 && fabsf(got[10] - 0.5f) < 3e-3);   /* between all four, as near as eight bits are */
    uint16_t deep[2];
    [solid getBytes:deep bytesPerRow:4 bytesPerImage:4 fromRegion:MTLRegionMake3D(0, 0, 1, 2, 1, 1) mipmapLevel:0 slice:0];
    CHECK(deep[0] == 15 && deep[1] == 65005);

    /* a structure of resources, filled by an encoder */
    id<MTLFunction> set = [lib newFunctionWithName:@"set"];
    id<MTLArgumentEncoder> ae = [set newArgumentEncoderWithBufferIndex:0];
    CHECK(ae && ae.encodedLength == 32);
    id<MTLBuffer> args = buffer(ae.encodedLength);
    MTLSamplerDescriptor *sd = [MTLSamplerDescriptor new];
    sd.minFilter = sd.magFilter = MTLSamplerMinMagFilterLinear;
    [ae setArgumentBuffer:args offset:0];
    [ae setTexture:in atIndex:0];
    [ae setSamplerState:[dev newSamplerStateWithDescriptor:sd] atIndex:1];
    [ae setBuffer:out offset:32 atIndex:3];
    run(pipeline(set), MTLSizeMake(1, 1, 1), MTLSizeMake(1, 1, 1), ^(id<MTLComputeCommandEncoder> e) { [e setBuffer:args offset:0 atIndex:0]; });
    CHECK(fabsf(((float *)out.contents)[8] - 0.5f) < 3e-3);

    lib = compile(depths, nil);
    for (int with_stencil = 0; with_stencil < 2; with_stencil++) {
        MTLTextureDescriptor *dd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:with_stencil ? MTLPixelFormatDepth32Float_Stencil8 : MTLPixelFormatDepth32Float
                                                                                      width:8 height:8 mipmapped:NO];
        dd.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        dd.storageMode = MTLStorageModePrivate;
        id<MTLTexture> depth = [dev newTextureWithDescriptor:dd];
        MTLTextureDescriptor *pd = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:8 height:8 mipmapped:YES];
        pd.usage = MTLTextureUsageShaderWrite | MTLTextureUsageShaderRead | MTLTextureUsagePixelFormatView;
        id<MTLTexture> pyramid = [dev newTextureWithDescriptor:pd];
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.depthAttachment.texture = depth;
        pass.depthAttachment.loadAction = MTLLoadActionClear;
        pass.depthAttachment.storeAction = MTLStoreActionStore;
        pass.depthAttachment.clearDepth = 0.25;
        if (with_stencil) pass.stencilAttachment.texture = depth;
        id<MTLCommandBuffer> cb = [queue commandBuffer];
        [[cb renderCommandEncoderWithDescriptor:pass] endEncoding];
        id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
        [e setComputePipelineState:pipeline([lib newFunctionWithName:@"depths"])];
        [e setTexture:depth atIndex:0];
        for (NSUInteger i = 0; i < 2; i++)
            [e setTexture:[pyramid newTextureViewWithPixelFormat:MTLPixelFormatR32Float textureType:MTLTextureType2D levels:NSMakeRange(i, 1) slices:NSMakeRange(0, 1)] atIndex:1 + i];
        [e setBuffer:out offset:0 atIndex:0];
        [e dispatchThreads:MTLSizeMake(4, 4, 1) threadsPerThreadgroup:MTLSizeMake(4, 4, 1)];
        [e endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        const float *o = out.contents;
        float level[2][4] = {{0}};
        for (NSUInteger i = 0; i < 2; i++) [pyramid getBytes:level[i] bytesPerRow:16 fromRegion:MTLRegionMake2D(2, 2, 2, 1) mipmapLevel:i];
        if (o[0] != 0.25f || o[1] != 0.25f || o[2] != 0.25f || o[3] != 804 || level[0][0] != 0.25f || level[1][0] != 0.25f)
            failed = printf("FAIL depths %d: %g %g %g %g, %g %g\n", with_stencil, o[0], o[1], o[2], o[3], level[0][0], level[1][0]);
    }

    lib = compile(by_texel, nil);
    MTLTextureDescriptor *ld = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float width:49 height:7 mipmapped:YES];
    ld.textureType = MTLTextureType2DArray;
    ld.arrayLength = 2;
    id<MTLTexture> layers = [dev newTextureWithDescriptor:ld];
    for (NSUInteger l = 0; l < 2; l++)
        for (NSUInteger a = 0; a < 2; a++) {
            float f[49 * 7];
            NSUInteger w = 49 >> l, h = 7 >> l;
            for (NSUInteger i = 0; i < w * h; i++) f[i] = l * 10000 + a * 1000 + (i / w) * 100 + i % w;
            [layers replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:l slice:a withBytes:f bytesPerRow:w * 4 bytesPerImage:0];
        }
    id<MTLBuffer> taken = buffer(256);
    run(pipeline([lib newFunctionWithName:@"by_texel"]), MTLSizeMake(50, 1, 1), MTLSizeMake(50, 1, 1), ^(id<MTLComputeCommandEncoder> e) {
        [e setTexture:layers atIndex:0];
        [e setBuffer:taken offset:0 atIndex:0];
    });
    const float *got_texels = taken.contents, wanted[] = {10205, 0, 248, 1603, 1205.5, 1205};
    for (int i = 0; i < 55; i++) {
        float want = i < 49 ? 1300 + i : wanted[i - 49];
        if (fabsf(got_texels[i] - want) > 0.05f) failed = printf("FAIL texels %d: %g, not %g\n", i, got_texels[i], want);
    }

    /* errors name the program's own lines */
    err = nil;
    CHECK(![dev newLibraryWithSource:@"#include <metal_stdlib>\nusing namespace metal;\nkernel void bad() {\n  float x = nothing;\n}\n" options:nil error:&err]);
    CHECK(err.code == MTLLibraryErrorCompileFailure);
    if (![err.localizedDescription containsString:@"program_source:4:13: error: use of undeclared identifier 'nothing'"]) {
        printf("FAIL %s\n", err.localizedDescription.UTF8String);
        return 1;
    }
    if (failed) return 1;
    printf("compute ok\n");
    return 0;
}
