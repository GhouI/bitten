// A Linux program this one starts (the shell) can start a macOS program
// in turn, by every way of starting the shell.
#include <darwin.h>

typedef struct FILE FILE;
extern int fork(void), execv(const char *, char *const *), waitpid(int, int *, int), system(const char *);
extern void _exit(int);
extern FILE *popen(const char *, const char *);
extern int pclose(FILE *);
extern char *fgets(char *, int, FILE *);

static int run_shell(const char *cmd) {
    int pid = fork();
    if (pid == 0) {
        char *argv[] = {"sh", "-c", (char *)cmd, 0};
        execv("/bin/sh", argv);
        _exit(100);
    }
    int st = -1;
    waitpid(pid, &st, 0);
    return (st >> 8) & 0xff;
}

int main(int argc, char **argv) {
    if (argc > 1) {
        /* the child: what it was given, and an environment as before */
        if (getenv("BITTEN_LOADER")) return 98;
        if (getenv("LD_PRELOAD")) return 99;
        if (!strcmp(argv[1], "print")) printf("%s\n", argv[2]);
        return strcmp(argv[1], "seven") ? 0 : 7;
    }
    char cmd[2048];
    snprintf(cmd, sizeof cmd, "'%s' seven", argv[0]);
    if (run_shell(cmd) != 7) return 1;
    snprintf(cmd, sizeof cmd, "exec '%s' seven", argv[0]);
    if (run_shell(cmd) != 7) return 2;
    if (((system(cmd) >> 8) & 0xff) != 7) return 3;
    snprintf(cmd, sizeof cmd, "d=$(dirname '%s') b=$(basename '%s'); PATH=$d:$PATH; $b seven", argv[0], argv[0]);
    if (run_shell(cmd) != 7) return 4;
    snprintf(cmd, sizeof cmd, "echo it\\'s; '%s' print 'a b'", argv[0]);
    FILE *f = popen(cmd, "r");
    char line[64] = "";
    if (!f || !fgets(line, sizeof line, f) || strcmp(line, "it's\n")) return 5;
    if (!fgets(line, sizeof line, f) || strcmp(line, "a b\n")) return 6;
    if (pclose(f) != 0) return 8;
    printf("ok\n");
    return 0;
}
