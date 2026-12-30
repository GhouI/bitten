/* A file handle that waits for connections and hands each over. */
#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static int joined(struct sockaddr_in *to) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    CHECK(fd >= 0 && !connect(fd, (struct sockaddr *)to, sizeof *to));
    return fd;
}

int main(void) {
    @autoreleasepool {
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in at = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        socklen_t size = sizeof at;
        CHECK(fd >= 0 && !bind(fd, (struct sockaddr *)&at, sizeof at) && !listen(fd, 4) && !getsockname(fd, (struct sockaddr *)&at, &size));

        NSFileHandle *listener = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
        __block NSFileHandle *connection = nil;
        __block int posted = 0;
        [NSNotificationCenter.defaultCenter addObserverForName:NSFileHandleConnectionAcceptedNotification object:listener queue:nil
                                                    usingBlock:^(NSNotification *note) {
            CHECK(NSThread.isMainThread && note.object == listener);
            connection = note.userInfo[NSFileHandleNotificationFileHandleItem];
            posted++;
        }];

        for (int round = 1; round <= 2; round++) {
            connection = nil;
            [listener acceptConnectionInBackgroundAndNotify];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
            CHECK(posted == round - 1); /* nobody has called yet */
            int caller = joined(&at);
            for (int i = 0; i < 200 && posted < round; i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
            CHECK(posted == round && connection && connection.fileDescriptor != fd);
            [connection writeData:[@"hello" dataUsingEncoding:NSUTF8StringEncoding]];
            char got[8] = "";
            CHECK(read(caller, got, sizeof got) == 5 && !strcmp(got, "hello"));
            CHECK(write(caller, "back", 4) == 4 && !close(caller));
            CHECK([[connection readDataToEndOfFile] isEqual:[@"back" dataUsingEncoding:NSUTF8StringEncoding]]);
        }
        /* one connection for each time it is asked */
        int third = joined(&at);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        CHECK(posted == 2);
        close(third);

        NSMutableArray *list = [NSMutableArray arrayWithObjects:@1, @2, nil];
        NSArray *all = [(id)list allObjects];
        [list removeAllObjects];
        CHECK([all isEqual:@[@1, @2]] && [[(id)@[] allObjects] isEqual:@[]]);
    }
    puts("filehandle_accept ok");
    return 0;
}
