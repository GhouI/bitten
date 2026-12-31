// Driver for savedbehaviour.swift.
#include "darwin.h"

int fork(void);
int close(int);
int waitpid(int, int *, int);
void _exit(int);

long swl_savedbehaviour_all(void);
void swl_savedbehaviour_fuel(void);


int main(void) {
    int child = fork();
    if (!child) {
        close(2);
        swl_savedbehaviour_fuel();
        _exit(0);
    }
    int status = 0;
    CHECK(waitpid(child, &status, 0) == child);
    CHECK(status & 0x7f);
    long bad = swl_savedbehaviour_all();
    if (bad) printf("savedbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift saved values behaviour ok");
    return 0;
}
