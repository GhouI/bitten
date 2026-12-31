// A URL session task with an earliestBeginDate starts then and not before,
// and ends at once when it is cancelled while it waits for the date.
#import <Foundation/Foundation.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SOON dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC)

static NSURLSession *fresh(void) {
    return [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
}

int main(void) {
    @autoreleasepool {
        NSURL *url = [NSURL URLWithString:@"data:text/plain,hello"];
        NSURLSession *s = fresh();
        __block NSInteger code = 0;
        __block NSData *data = nil;
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        void (^ended)(NSData *, NSURLResponse *, NSError *) = ^(NSData *d, NSURLResponse *r, NSError *e) {
            data = d;
            code = e.code;
            dispatch_semaphore_signal(done);
        };

        NSDate *begin = [NSDate dateWithTimeIntervalSinceNow:0.4];
        NSURLSessionTask *t = [s dataTaskWithURL:url completionHandler:ended];
        t.earliestBeginDate = begin;
        [t resume];
        CHECK(dispatch_semaphore_wait(done, SOON) == 0);
        CHECK(begin.timeIntervalSinceNow <= 0 && code == 0 && data.length == 5);

        /* cancelled itself, and with its session */
        for (int i = 0; i < 2; i++) {
            t = [s dataTaskWithURL:url completionHandler:ended];
            t.earliestBeginDate = [NSDate dateWithTimeIntervalSinceNow:3600];
            [t resume];
            CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC)) != 0);
            CHECK(t.state == NSURLSessionTaskStateRunning);
            if (i) [s invalidateAndCancel];
            else [t cancel];
            CHECK(dispatch_semaphore_wait(done, SOON) == 0);
            CHECK(code == NSURLErrorCancelled && !data);
        }

        /* cancelled about when the date comes: each ends once */
        s = fresh();
        static atomic_int times[400];
        for (int i = 0; i < 400; i++) {
            t = [s dataTaskWithURL:url completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
                atomic_fetch_add(&times[i], 1);
                dispatch_semaphore_signal(done);
            }];
            t.earliestBeginDate = [NSDate dateWithTimeIntervalSinceNow:0.002];
            [t resume];
            usleep(1500 + arc4random_uniform(1500));
            [t cancel];
        }
        for (int i = 0; i < 400; i++) CHECK(dispatch_semaphore_wait(done, SOON) == 0);
        usleep(100000);
        for (int i = 0; i < 400; i++) CHECK(times[i] == 1);
        puts("url begin date: ok");
    }
    return 0;
}
