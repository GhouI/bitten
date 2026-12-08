#include "darwin.h"

#pragma pack(push, 4)
struct Perm { uint32_t uid, gid, cuid, cgid; uint16_t mode, seq; int key; };
struct Sem { struct Perm perm; int base; uint16_t count; int64_t otime; int pad1;
             int64_t ctime; int pad[5]; };
struct Shm { struct Perm perm; uint64_t size; int lpid, cpid; uint16_t count;
             int64_t atime, dtime, ctime; void *internal; };
#pragma pack(pop)
struct Op { uint16_t num; short op, flags; };
union Arg { int val; struct Sem *buf; unsigned short *array; };
int semget(int, int, int), semop(int, struct Op *, size_t), semctl(int, int, int, ...);
int shmget(int, size_t, int), shmdt(const void *), shmctl(int, int, struct Shm *);
int ftok(const char *, int);
void *shmat(int, const void *, int);

enum { PRIVATE = 0, RMID = 0, SET = 1, STAT = 2, GETVAL = 5, SETVAL = 8,
       NOWAIT = 04000, READONLY = 010000 };

int main(void) {
    int key = ftok("/usr", 'a');
    CHECK(key != -1 && key == ftok("/usr", 'a') && key != ftok("/usr", 'b'));
    CHECK(ftok("/not-a-real-sysv-ipc-test-path", 'a') == -1 && errno == 2);
    int sem = semget(PRIVATE, 1, 0600);
    CHECK(sem >= 0);
    CHECK(semctl(sem, 0, SETVAL, (union Arg){.val = 2}) == 0);
    struct Op op = {0, -1, NOWAIT};
    CHECK(semop(sem, &op, 1) == 0 && semctl(sem, 0, GETVAL) == 1);
    struct Sem sem_meta;
    CHECK(semctl(sem, 0, STAT, (union Arg){.buf = &sem_meta}) == 0);
    CHECK((sem_meta.perm.mode & 0777) == 0600 && sem_meta.count == 1 && sem_meta.otime > 0);
    CHECK(semctl(sem, 0, RMID) == 0);

    int shm = shmget(PRIVATE, 4096, 0600);
    CHECK(shm >= 0);
    char *writer = shmat(shm, NULL, 0);
    const char *reader = shmat(shm, NULL, READONLY);
    CHECK(writer != (void *)-1 && reader != (void *)-1);
    memcpy(writer, "audio", 6);
    CHECK(memcmp(reader, "audio", 6) == 0);
    struct Shm shm_meta;
    CHECK(shmctl(shm, STAT, &shm_meta) == 0 && shm_meta.size == 4096 && shm_meta.count == 2);
    shm_meta.perm.mode = 0400;
    CHECK(shmctl(shm, SET, &shm_meta) == 0);
    CHECK(shmctl(shm, STAT, &shm_meta) == 0 && (shm_meta.perm.mode & 0777) == 0400);
    CHECK(shmctl(shm, RMID, NULL) == 0);
    CHECK(shmdt(reader) == 0 && shmdt(writer) == 0);
    puts("System V IPC ok");
    return 0;
}
