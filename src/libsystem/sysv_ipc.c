/* System V IPC for Darwin x86-64 (semaphores, shared memory, message queues).
 * The Linux kernel owns the IPC objects and enforces their permissions; this
 * module translates Darwin's ABI (struct layouts, semctl commands, errno). */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <sys/ipc.h>
#include <sys/msg.h>
#include <sys/sem.h>
#include <sys/shm.h>

#include "dx.h"

_Static_assert(IPC_CREAT == 01000 && IPC_EXCL == 02000 && IPC_NOWAIT == 04000 &&
               IPC_RMID == 0 && IPC_SET == 1 && IPC_STAT == 2 && SEM_UNDO == 010000 &&
               SHM_RDONLY == 010000 && SHM_RND == 020000 && MSG_NOERROR == 010000 &&
               sizeof(struct sembuf) == 6,
               "Darwin/Linux System V IPC constants and operation layout");

#pragma pack(push, 4)
struct d_ipc_perm {
    uint32_t uid, gid, cuid, cgid;
    uint16_t mode, seq;
    int32_t key;
};
struct d_semid {
    struct d_ipc_perm perm;
    int32_t base;
    uint16_t nsems;
    int64_t otime;
    int32_t pad1;
    int64_t ctime;
    int32_t pad2, pad3[4];
};
struct d_shmid {
    struct d_ipc_perm perm;
    uint64_t segsz;
    int32_t lpid, cpid;
    uint16_t nattch;
    int64_t atime, dtime, ctime;
    uintptr_t internal;
};
struct d_msqid {
    struct d_ipc_perm perm;
    int32_t first, last;
    uint64_t cbytes, qnum, qbytes;
    int32_t lspid, lrpid;
    int64_t stime;
    int32_t pad1;
    int64_t rtime;
    int32_t pad2;
    int64_t ctime;
    int32_t pad3, pad4[4];
};
#pragma pack(pop)
_Static_assert(sizeof(struct d_ipc_perm) == 24 && sizeof(struct d_semid) == 72 &&
               sizeof(struct d_shmid) == 76 && sizeof(struct d_msqid) == 116,
               "Darwin System V IPC metadata layout");

static struct d_ipc_perm to_darwin_perm(struct ipc_perm h) {
    return (struct d_ipc_perm){
        .uid = h.uid, .gid = h.gid, .cuid = h.cuid, .cgid = h.cgid,
        .mode = (uint16_t)h.mode, .seq = h.__seq, .key = h.__key,
    };
}

static struct ipc_perm to_host_perm(struct d_ipc_perm d) {
    /* Only these fields are writable via IPC_SET. */
    return (struct ipc_perm){.uid = d.uid, .gid = d.gid, .mode = d.mode};
}

static int ipc_error(int e) {
    dx_set_errno(dx_errno_to_darwin(e));
    return -1;
}

static key_t d_ftok(const char *path, int project) {
    if (!path) return ipc_error(EFAULT);
    char host_path[PATH_MAX];
    return DX_RET(ftok(dx_path(path, host_path, sizeof host_path), project));
}
DX_FN(ftok);

/* ---- semaphores --------------------------------------------------------- */

static int d_semget(key_t key, int count, int flags) {
    if (flags & ~(0777 | IPC_CREAT | IPC_EXCL)) return ipc_error(EINVAL);
    return DX_RET(semget(key, count, flags));
}
DX_FN(semget);

static int d_semop(int id, struct sembuf *ops, size_t count) {
    return DX_RET(semop(id, ops, count));
}
DX_FN(semop);

union d_semun {
    int val;
    struct d_semid *buf;
    unsigned short *array;
};
union host_semun {
    int val;
    struct semid_ds *buf;
    unsigned short *array;
};

static int d_semctl(int id, int num, int cmd, ...) {
    /* Darwin semctl command numbering differs from Linux for 3..9. */
    static const int host_cmd[] = {
        IPC_RMID, IPC_SET, IPC_STAT, GETNCNT, GETPID,
        GETVAL, GETALL, GETZCNT, SETVAL, SETALL,
    };
    if (cmd < 0 || cmd >= (int)(sizeof host_cmd / sizeof *host_cmd))
        return ipc_error(EINVAL);
    union host_semun host = {0};
    struct semid_ds meta = {0};
    struct d_semid *out = NULL;
    if (cmd == IPC_STAT || cmd == IPC_SET || cmd == 6 || cmd == 8 || cmd == 9) {
        va_list ap;
        va_start(ap, cmd);
        union d_semun darwin = va_arg(ap, union d_semun);
        va_end(ap);
        switch (cmd) {
        case IPC_STAT:
        case IPC_SET:
            if (!darwin.buf) return ipc_error(EFAULT);
            if (cmd == IPC_SET) meta.sem_perm = to_host_perm(darwin.buf->perm);
            else out = darwin.buf;
            host.buf = &meta;
            break;
        case 8: /* SETVAL */
            host.val = darwin.val;
            break;
        default: /* GETALL / SETALL */
            host.array = darwin.array;
            break;
        }
    }
    int r = DX_RET(semctl(id, num, host_cmd[cmd], host));
    if (!r && out) {
        if (meta.sem_nsems > UINT16_MAX) return ipc_error(EOVERFLOW);
        *out = (struct d_semid){
            .perm = to_darwin_perm(meta.sem_perm),
            .nsems = (uint16_t)meta.sem_nsems,
            .otime = meta.sem_otime,
            .ctime = meta.sem_ctime,
        };
    }
    return r;
}
DX_FN(semctl);

/* ---- shared memory ------------------------------------------------------ */

static int d_shmget(key_t key, size_t size, int flags) {
    if (flags & ~(0777 | IPC_CREAT | IPC_EXCL)) return ipc_error(EINVAL);
    return DX_RET(shmget(key, size, flags));
}
DX_FN(shmget);

static void *d_shmat(int id, const void *addr, int flags) {
    if (flags & ~(SHM_RDONLY | SHM_RND)) {
        ipc_error(EINVAL);
        return (void *)-1;
    }
    return DX_RET(shmat(id, addr, flags));
}
DX_FN(shmat);

static int d_shmdt(const void *addr) {
    return DX_RET(shmdt(addr));
}
DX_FN(shmdt);

static int d_shmctl(int id, int cmd, struct d_shmid *darwin) {
    if (cmd == IPC_RMID) return DX_RET(shmctl(id, cmd, NULL));
    if (cmd != IPC_SET && cmd != IPC_STAT) return ipc_error(EINVAL);
    if (!darwin) return ipc_error(EFAULT);
    struct shmid_ds meta = {0};
    if (cmd == IPC_SET) meta.shm_perm = to_host_perm(darwin->perm);
    int r = DX_RET(shmctl(id, cmd, &meta));
    if (!r && cmd == IPC_STAT) {
        if (meta.shm_nattch > UINT16_MAX) return ipc_error(EOVERFLOW);
        *darwin = (struct d_shmid){
            .perm = to_darwin_perm(meta.shm_perm),
            .segsz = meta.shm_segsz,
            .lpid = meta.shm_lpid,
            .cpid = meta.shm_cpid,
            .nattch = (uint16_t)meta.shm_nattch,
            .atime = meta.shm_atime,
            .dtime = meta.shm_dtime,
            .ctime = meta.shm_ctime,
        };
    }
    return r;
}
DX_FN(shmctl);

/* ---- message queues ----------------------------------------------------- */

static int d_msgget(key_t key, int flags) {
    if (flags & ~(0777 | IPC_CREAT | IPC_EXCL)) return ipc_error(EINVAL);
    return DX_RET(msgget(key, flags));
}
DX_FN(msgget);

static int d_msgsnd(int id, const void *msgp, size_t msgsz, int flags) {
    if (flags & ~IPC_NOWAIT) return ipc_error(EINVAL);
    return DX_RET(msgsnd(id, msgp, msgsz, flags));
}
DX_FN(msgsnd);
DX_EXPORT("_msgsnd$NOCANCEL", d_msgsnd);

static ssize_t d_msgrcv(int id, void *msgp, size_t msgsz, long msgtyp, int flags) {
    if (flags & ~(IPC_NOWAIT | MSG_NOERROR)) return ipc_error(EINVAL);
    return DX_RET(msgrcv(id, msgp, msgsz, msgtyp, flags));
}
DX_FN(msgrcv);
DX_EXPORT("_msgrcv$NOCANCEL", d_msgrcv);

static int d_msgctl(int id, int cmd, struct d_msqid *darwin) {
    if (cmd == IPC_RMID) return DX_RET(msgctl(id, cmd, NULL));
    if (cmd != IPC_SET && cmd != IPC_STAT) return ipc_error(EINVAL);
    if (!darwin) return ipc_error(EFAULT);
    struct msqid_ds meta = {0};
    if (cmd == IPC_SET) {
        meta.msg_perm = to_host_perm(darwin->perm);
        meta.msg_qbytes = darwin->qbytes;
    }
    int r = DX_RET(msgctl(id, cmd, &meta));
    if (!r && cmd == IPC_STAT) {
        *darwin = (struct d_msqid){
            .perm = to_darwin_perm(meta.msg_perm),
            .cbytes = meta.__msg_cbytes,
            .qnum = meta.msg_qnum,
            .qbytes = meta.msg_qbytes,
            .lspid = meta.msg_lspid,
            .lrpid = meta.msg_lrpid,
            .stime = meta.msg_stime,
            .rtime = meta.msg_rtime,
            .ctime = meta.msg_ctime,
        };
    }
    return r;
}
DX_FN(msgctl);
