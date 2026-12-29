// Vision without detectors: what a program asks for fails, and says why.
#import <Vision/Vision.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        CHECK(VNDetectBarcodesRequest.supportedSymbologies.count == 0 && [VNDetectBarcodesRequest.supportedRevisions containsIndex:VNDetectBarcodesRequest.currentRevision]);
        __block NSError *heard = nil;
        VNDetectBarcodesRequest *codes = [[VNDetectBarcodesRequest alloc] initWithCompletionHandler:^(VNRequest *r, NSError *e) { heard = r.results ? nil : e; }];
        codes.symbologies = @[VNBarcodeSymbologyQR];
        VNDetectBarcodesRequest *copy = [codes copy];
        CHECK([copy.symbologies isEqual:@[@"VNBarcodeSymbologyQR"]] && copy.regionOfInterest.size.width == 1 && copy.completionHandler);
        NSError *error = nil;
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithData:[NSData data] options:@{}];
        CHECK(![handler performRequests:@[codes] error:&error] && error.code == VNErrorInternalError && [error.domain isEqual:@"com.apple.vis"] && heard == error);
        CHECK([handler performRequests:@[] error:NULL]);
        puts("vision ok");
    }
    return 0;
}
