/* System V IPC (ftok, semaphores, shared memory, message queues) Darwin ABI. */
#include "darwin.h"

#pragma pack(push, 4)
struct Perm { uint32_t uid, gid, cuid, cgid; uint16_t mode, seq; int key; };
struct Sem { struct Perm perm; int base; uint16_t count; int64_t otime; int pad1;
             int64_t ctime; int pad[5]; };
struct Shm { struct Perm perm; uint64_t size; int lpid, cpid; uint16_t count;
             int64_t atime, dtime, ctime; void *internal; };
struct Msg { struct Perm perm; int first, last; uint64_t cbytes, qnum, qbytes;
             int lspid, lrpid; int64_t stime; int pad1; int64_t rtime; int pad2;
             int64_t ctime; int pad3, pad4[4]; };
#pragma pack(pop)

struct Op { uint16_t num; short op, flags; };
union Arg { int val; struct Sem *buf; unsigned short *array; };
struct MsgBuf { long mtype; char mtext[16]; };

int semget(int, int, int), semop(int, struct Op *, size_t), semctl(int, int, int, ...);
int shmget(int, size_t, int), shmdt(const void *), shmctl(int, int, struct Shm *);
int msgget(int, int), msgsnd(int, const void *, size_t, int), msgctl(int, int, struct Msg *);
ssize_t msgrcv(int, void *, size_t, long, int);
int ftok(const char *, int);
void *shmat(int, const void *, int);

enum {
    PRIVATE = 0, RMID = 0, SET = 1, STAT = 2,
    GETNCNT = 3, GETPID = 4, GETVAL = 5, GETALL = 6, GETZCNT = 7, SETVAL = 8, SETALL = 9,
    NOWAIT = 04000, READONLY = 010000, NOERROR = 010000,
};

int main(void) {
    CHECK(sizeof(struct Perm) == 24 && sizeof(struct Sem) == 72 &&
          sizeof(struct Shm) == 76 && sizeof(struct Msg) == 116);

    int key = ftok("/usr", 'a');
    CHECK(key != -1 && key == ftok("/usr", 'a') && key != ftok("/usr", 'b'));
    CHECK(ftok("/not-a-real-sysv-ipc-test-path", 'a') == -1 && errno == 2);

    /* Semaphores */
    int sem = semget(PRIVATE, 2, 0600);
    CHECK(sem >= 0);
    unsigned short init_vals[2] = {2, 5}, out_vals[2] = {0, 0};
    CHECK(semctl(sem, 0, SETALL, (union Arg){.array = init_vals}) == 0);
    CHECK(semctl(sem, 0, GETALL, (union Arg){.array = out_vals}) == 0);
    CHECK(out_vals[0] == 2 && out_vals[1] == 5);
    CHECK(semctl(sem, 0, SETVAL, (union Arg){.val = 2}) == 0);
    struct Op op = {0, -1, NOWAIT};
    CHECK(semop(sem, &op, 1) == 0 && semctl(sem, 0, GETVAL) == 1);
    CHECK(semctl(sem, 0, GETNCNT) == 0 && semctl(sem, 0, GETZCNT) == 0 && semctl(sem, 0, GETPID) > 0);
    struct Sem sem_meta;
    CHECK(semctl(sem, 0, STAT, (union Arg){.buf = &sem_meta}) == 0);
    CHECK((sem_meta.perm.mode & 0777) == 0600 && sem_meta.count == 2 && sem_meta.otime > 0);
    CHECK(semctl(sem, 0, RMID) == 0);

    /* Shared memory */
    int shm = shmget(PRIVATE, 4096, 0600);
    CHECK(shm >= 0);
    char *writer = shmat(shm, NULL, 0);
    const char *reader = shmat(shm, NULL, READONLY);
    CHECK(writer != (void *)-1 && reader != (void *)-1);
    memcpy(writer, "hello", 6);
    CHECK(memcmp(reader, "hello", 6) == 0);
    struct Shm shm_meta;
    CHECK(shmctl(shm, STAT, &shm_meta) == 0 && shm_meta.size == 4096 && shm_meta.count == 2);
    shm_meta.perm.mode = 0400;
    CHECK(shmctl(shm, SET, &shm_meta) == 0);
    CHECK(shmctl(shm, STAT, &shm_meta) == 0 && (shm_meta.perm.mode & 0777) == 0400);
    CHECK(shmctl(shm, RMID, NULL) == 0);
    CHECK(shmdt(reader) == 0 && shmdt(writer) == 0);

    /* Message queues */
    int mq = msgget(PRIVATE, 0600);
    CHECK(mq >= 0);
    struct MsgBuf tx = {7, "payload"}, rx = {0, ""};
    CHECK(msgsnd(mq, &tx, 8, NOWAIT) == 0);
    struct Msg mq_meta;
    CHECK(msgctl(mq, STAT, &mq_meta) == 0 && mq_meta.qnum == 1 && mq_meta.cbytes == 8);
    CHECK(msgrcv(mq, &rx, sizeof rx.mtext, 7, NOWAIT) == 8 && rx.mtype == 7 && !strcmp(rx.mtext, "payload"));
    errno = 0;
    CHECK(msgrcv(mq, &rx, sizeof rx.mtext, 7, NOWAIT) == -1 && errno == 91); /* Darwin ENOMSG */
    mq_meta.perm.mode = 0640;
    CHECK(msgctl(mq, SET, &mq_meta) == 0);
    CHECK(msgctl(mq, STAT, &mq_meta) == 0 && (mq_meta.perm.mode & 0777) == 0640);
    CHECK(msgctl(mq, RMID, NULL) == 0);

    puts("System V IPC ok");
    return 0;
}
