// What a compiled library can ask of a graphics card: function constants, and
// functions of Metal's library. The processor renderer has neither.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static id<MTLDevice> dev;
static id<MTLCommandQueue> queue;

static void run(id<MTLFunction> f, NSUInteger threads, id<MTLBuffer> a, id<MTLBuffer> b) {
    CHECK(f);
    id<MTLComputePipelineState> p = [dev newComputePipelineStateWithFunction:f error:nil];
    CHECK(p);
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
    [e setComputePipelineState:p];
    [e setBuffer:a offset:0 atIndex:0];
    [e setBuffer:b offset:0 atIndex:1];
    [e dispatchThreads:MTLSizeMake(threads, 1, 1) threadsPerThreadgroup:MTLSizeMake(4, 1, 1)];
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
}

int main(int argc, char **argv) {
    const char *how = getenv("BITTEN_METAL");
    if (!how || strcmp(how, "vulkan")) {
        printf("compiled ok\n");
        return 0;
    }
    dev = MTLCreateSystemDefaultDevice();
    queue = [dev newCommandQueue];
    NSString *dir = [@(argv[0]) stringByDeletingLastPathComponent];
    NSError *error = nil;
    id<MTLLibrary> lib = [dev newLibraryWithFile:[dir stringByAppendingPathComponent:@"compiled.metallib"] error:&error];
    if (!lib) printf("library: %s\n", error.localizedDescription.UTF8String);
    CHECK(lib);

    id<MTLFunction> plain = [lib newFunctionWithName:@"constants"];
    NSDictionary *all = [(NSObject *)plain valueForKey:@"functionConstantsDictionary"];
    CHECK(all.count == 3 && [[all[@"count"] valueForKey:@"index"] intValue] == 1 && [[all[@"scale"] valueForKey:@"index"] intValue] == 7);
    id<MTLBuffer> out = [dev newBufferWithLength:128 options:0], gated = [dev newBufferWithBytes:(uint32_t[]){77} length:4 options:0];
    const uint32_t *got = out.contents;
    for (int way = 0; way < 2; way++) {
        MTLFunctionConstantValues *v = [MTLFunctionConstantValues new];
        const bool gate = way == 0;
        const int32_t count = -21;
        const float scale[2] = {3, 40 + way};
        [v setConstantValue:&gate type:MTLDataTypeBool atIndex:0];
        if (way == 0) [v setConstantValue:&count type:MTLDataTypeInt atIndex:1];
        [v setConstantValue:scale type:MTLDataTypeFloat2 atIndex:7];
        run([lib newFunctionWithName:@"constants" constantValues:v error:nil], 1, out, gate ? gated : nil);
        CHECK(got[0] == (gate ? 77 : UINT32_MAX));
        CHECK((int32_t)got[1] == (way ? 0 : -42));
        CHECK(got[2] == (uint32_t)(40 + way));
        CHECK(got[3] == (uint32_t)(way == 0));
    }

    const uint32_t want[] = {0xff8000ff, 0x817f0081, 0x80bc00ff, 0xffffffff, 0x7fffffff, 0x80000000, 0x0, 0xb, 0xfffffffe, 0xffffffff, 0xdbe, 0xffffffbe, 0xfffff05f, 0x2, 0xf4247, 0x9, 0x0};
    id<MTLBuffer> sum = [dev newBufferWithBytes:(float[]){1} length:4 options:0];
    run([lib newFunctionWithName:@"functions"], 64, out, sum);
    for (size_t i = 0; i < sizeof want / 4; i++) {
        if (got[i] != want[i]) printf("function %zu: %x, not %x\n", i, got[i], want[i]);
        CHECK(got[i] == want[i]);
    }
    CHECK(((const float *)out.contents)[sizeof want / 4] == 128 / 255.0f);
    CHECK(*(const float *)sum.contents == 33);
    printf("compiled ok\n");
    return 0;
}
