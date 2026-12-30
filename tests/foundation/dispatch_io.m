/* Dispatch I/O channels, and dispatch data objects as NSData. */
#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static dispatch_queue_t queue;
static NSData *as_data(dispatch_data_t d) { return (__bridge NSData *)(void *)d; }
static void wait_for(dispatch_semaphore_t s) { CHECK(!dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC))); }

static void data_objects(void) {
    dispatch_data_t a = dispatch_data_create("hello ", 6, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    dispatch_data_t b = dispatch_data_create("world", 5, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    dispatch_data_t both = dispatch_data_create_concat(a, b);
    NSData *d = as_data(both);
    CHECK([d isKindOfClass:NSData.class] && d.length == 11 && d.bytes == d.bytes && !memcmp(d.bytes, "hello world", 11));
    CHECK([d isEqualToData:[@"hello world" dataUsingEncoding:NSUTF8StringEncoding]]);
    CHECK([[@"hello world" dataUsingEncoding:NSUTF8StringEncoding] isEqual:d]);
    CHECK([[d subdataWithRange:NSMakeRange(6, 5)] isEqual:as_data(b)]);
    CHECK([[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] isEqual:@"hello world"]);
    CHECK(CFDataGetLength((__bridge CFDataRef)d) == 11 && CFGetTypeID((__bridge CFDataRef)d) == CFDataGetTypeID());
    NSMutableData *grown = [d mutableCopy];
    [grown appendData:as_data(a)];
    CHECK(grown.length == 17 && d.length == 11 && [[d copy] isEqual:d]);
    CHECK(as_data(dispatch_data_empty).length == 0);
}

static void files(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    CHECK(!dispatch_io_create_with_path(DISPATCH_IO_STREAM, "not/absolute", O_RDONLY, 0, queue, ^(int e) {}));
    __block int cleaned = -1;
    dispatch_io_t out = dispatch_io_create_with_path(DISPATCH_IO_STREAM, path.fileSystemRepresentation, O_WRONLY | O_CREAT, 0600, queue,
                                                     ^(int e) { cleaned = e; dispatch_semaphore_signal(done); });
    __block int order = 0, barrier = 0;
    for (int i = 0; i < 3; i++) {
        char text[4] = {'a' + i, 'b' + i, 'c' + i, '\n'};
        dispatch_data_t piece = dispatch_data_create(text, 4, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
        dispatch_io_write(out, 0, piece, queue, ^(bool finished, dispatch_data_t left, int e) { if (finished && !e && !left) order++; });
    }
    dispatch_io_barrier(out, ^{ barrier = (int)[NSData dataWithContentsOfFile:path].length; });
    dispatch_io_close(out, 0);
    CHECK(dispatch_io_get_descriptor(out) == -1);
    wait_for(done);
    CHECK(cleaned == 0 && order == 3 && barrier == 12);
    CHECK([[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] isEqual:@"abc\nbcd\ncde\n"]);

    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    dispatch_io_t in = dispatch_io_create(DISPATCH_IO_RANDOM, fd, queue, ^(int e) { close(fd); dispatch_semaphore_signal(done); });
    CHECK(dispatch_io_get_descriptor(in) == fd);
    dispatch_io_set_high_water(in, 3);
    NSMutableData *got = [NSMutableData data];
    __block size_t largest = 0;
    dispatch_io_read(in, 4, SIZE_MAX, queue, ^(bool finished, dispatch_data_t data, int e) {
        CHECK(!e);
        if (data) { [got appendData:as_data(data)]; largest = MAX(largest, dispatch_data_get_size(data)); }
        if (finished) dispatch_semaphore_signal(done);
    });
    wait_for(done);
    CHECK([got isEqual:[@"bcd\ncde\n" dataUsingEncoding:NSUTF8StringEncoding]] && largest == 3);
    dispatch_io_close(in, 0);
    wait_for(done);
    unlink(path.fileSystemRepresentation);

    __block int why = 0;
    dispatch_io_t none = dispatch_io_create_with_path(DISPATCH_IO_STREAM, "/no/such/file", O_RDONLY, 0, queue, ^(int e) { cleaned = e; dispatch_semaphore_signal(done); });
    dispatch_io_read(none, 0, 1, queue, ^(bool finished, dispatch_data_t data, int e) { why = e; });
    dispatch_io_close(none, 0);
    wait_for(done);
    CHECK(why == ENOENT && cleaned == ENOENT);
}

static void pipes(void) {
    int ends[2];
    CHECK(!pipe(ends));
    dispatch_semaphore_t step = dispatch_semaphore_create(0), closed = dispatch_semaphore_create(0);
    dispatch_io_t in = dispatch_io_create(DISPATCH_IO_STREAM, ends[0], queue, ^(int e) { dispatch_semaphore_signal(closed); });
    dispatch_io_set_low_water(in, 1);
    NSMutableData *got = [NSMutableData data];
    __block int last = -1;
    dispatch_io_read(in, 0, SIZE_MAX, queue, ^(bool finished, dispatch_data_t data, int e) {
        if (data) [got appendData:as_data(data)];
        if (finished) last = e;
        dispatch_semaphore_signal(step);
    });
    CHECK(write(ends[1], "one", 3) == 3);
    wait_for(step);
    CHECK(got.length == 3 && last == -1);            /* what is there, before the end */
    dispatch_io_close(in, DISPATCH_IO_STOP);           /* while it waits for more */
    wait_for(step);
    CHECK(last == ECANCELED);
    wait_for(closed);
    __block int refused = 0;
    dispatch_io_read(in, 0, 1, queue, ^(bool finished, dispatch_data_t data, int e) { refused = finished ? e : -1; dispatch_semaphore_signal(step); });
    wait_for(step);
    CHECK(refused == ECANCELED);
}

int main(void) {
    @autoreleasepool {
        queue = dispatch_queue_create("test", NULL);
        data_objects();
        files();
        pipes();
    }
    puts("dispatch_io ok");
    return 0;
}
