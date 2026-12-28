/* Calls whose constants or structures differ between Darwin and Linux. */
#include "darwin.h"

typedef struct FILE FILE;
struct statvfs { unsigned long bsize, frsize; uint32_t blocks, bfree, bavail, files, ffree, favail; unsigned long fsid, flag, namemax; };

int fnmatch(const char *, const char *, int);
int statvfs(const char *, struct statvfs *);
int chflags(const char *, unsigned);
void uuid_generate(uint8_t *);
void uuid_unparse(const uint8_t *, char *);
int uuid_parse(const char *, uint8_t *);
int uuid_is_null(const uint8_t *);
void *getsectiondata(const void *, const char *, const char *, unsigned long *);
long long strtonum(const char *, long long, long long, const char **);
int flsl(long);
FILE *fopen(const char *, const char *);
int fprintf(FILE *, const char *, ...);
int fclose(FILE *);
int getlogin_r(char *, size_t);
int setpgrp(void);
int getpgrp(void);
int getpid(void);
void *asl_new(uint32_t);
int asl_set(void *, const char *, const char *);
const char *asl_get(void *, const char *);
void asl_free(void *);
char *mkdtemp(char *);
int rmdir(const char *), unlink(const char *);
int mergesort(void *, size_t, size_t, int (*)(const void *, const void *));
extern const char _mh_execute_header[];

static const char marker[] __attribute__((used, section("__TEXT,__marker"))) = "found me";
static int by_tens(const void *a, const void *b) { return *(const int *)a / 10 - *(const int *)b / 10; }

int main(void) {
    int v7[] = {31, 12, 35, 11, 38, 5, 14}, sorted[] = {5, 12, 11, 14, 31, 35, 38};
    CHECK(!mergesort(v7, 7, sizeof *v7, by_tens) && !memcmp(v7, sorted, sizeof v7));
    CHECK(fnmatch("*.wav", "a.wav", 0) == 0 && fnmatch("*.wav", "dir/a.wav", 0) == 0);
    CHECK(fnmatch("*.wav", "dir/a.wav", 2 /* FNM_PATHNAME */) == 1);
    CHECK(fnmatch("\\*", "\\x", 1 /* FNM_NOESCAPE */) == 0 && fnmatch("*.WAV", "a.wav", 16) == 0);

    char dir[] = "/tmp/bitten-posixXXXXXX", path[128];
    CHECK(mkdtemp(dir));
    snprintf(path, sizeof path, "%s/one.txt", dir);
    FILE *f = fopen(path, "w");
    CHECK(f && fprintf(f, "first\nsecond\n") == 13 && !fclose(f));

    struct statvfs v;
    CHECK(sizeof v == 64 && statvfs(dir, &v) == 0 && v.frsize && v.blocks >= v.bfree && v.namemax == 255);
    CHECK(chflags(path, 0) == 0 && chflags(path, 2) == -1 && errno == 45 /* ENOTSUP */);
    CHECK(chflags("/nonexistent", 0) == -1 && errno == 2);
    unlink(path);
    rmdir(dir);

    uint8_t id[16], back[16];
    char text[37];
    uuid_generate(id);
    uuid_unparse(id, text);
    CHECK(!uuid_is_null(id) && strlen(text) == 36 && text[14] == '4' && !uuid_parse(text, back) && !memcmp(id, back, 16));
    CHECK(uuid_parse("not-a-uuid", back) == -1);
    CHECK(uuid_parse("+0112233-4455-6677-8899-AABBCCDDEEFF", back) == -1);
    CHECK(!uuid_parse("00112233-4455-6677-8899-AABBCCDDEEFF", back) && back[1] == 0x11 && back[15] == 0xff);
    CHECK(setpgrp() == getpid() && getpgrp() == getpid());

    unsigned long size = 0;
    const char *found = getsectiondata(_mh_execute_header, "__TEXT", "__marker", &size);
    CHECK(found == marker && size == sizeof marker);
    CHECK(!getsectiondata(_mh_execute_header, "__TEXT", "__absent", &size) && !size);

    const char *why;
    CHECK(strtonum("12", 0, 20, &why) == 12 && !why && !strtonum("99", 0, 20, &why) && !strcmp(why, "too large"));
    CHECK(flsl(0) == 0 && flsl(1L << 40) == 41);

    char name[256];
    CHECK(!getlogin_r(name, sizeof name) && name[0] && getlogin_r(name, 1) == 34);

    void *msg = asl_new(0);
    CHECK(!asl_set(msg, "Level", "6") && !asl_set(msg, "Level", "7") && !strcmp(asl_get(msg, "Level"), "7"));
    CHECK(!asl_get(msg, "Message"));
    asl_free(msg);

    puts("ok");
    return 0;
}
