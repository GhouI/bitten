// Why a program closed is written even when its own handler ends it first.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)
#include <spawn.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
void NSSetUncaughtExceptionHandler(void (*handler)(NSException *exception));
static void leave(NSException *e) { _exit(e.name.length == 22 ? 5 : 6); }

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1) {
            NSSetUncaughtExceptionHandler(leave);
            [NSException raise:@"NSSomethingWrongError!" format:@"the disk is %@", @"round"];
        }
        int ends[2];
        CHECK(pipe(ends) == 0);
        posix_spawn_file_actions_t actions;
        posix_spawn_file_actions_init(&actions);
        posix_spawn_file_actions_adddup2(&actions, ends[1], 2);
        posix_spawn_file_actions_addclose(&actions, ends[0]);
        pid_t pid = 0;
        CHECK(posix_spawn(&pid, argv[0], &actions, NULL, (char *[]){argv[0], "child", NULL}, environ) == 0);
        close(ends[1]);
        char said[65536];
        size_t n = 0;
        for (ssize_t r; n < sizeof said - 1 && (r = read(ends[0], said + n, sizeof said - 1 - n)) > 0;) n += (size_t)r;
        said[n] = 0;
        int status = 0;
        waitpid(pid, &status, 0);
        CHECK(WIFEXITED(status) && WEXITSTATUS(status) == 5);
        CHECK(strstr(said, "uncaught exception 'NSSomethingWrongError!', reason: 'the disk is round'\n"));
        if (!failures) printf("uncaught_reason ok\n");
    }
    return failures != 0;
}
