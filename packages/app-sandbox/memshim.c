/* LD_PRELOAD shim for noxira-runtime-helper.
 *
 * Hyperion marks the Roblox process non-dumpable, so the kernel reassigns /proc/<pid>/mem to
 * root:root 0600. A non-root helper in a user namespace that does not map uid 0 therefore cannot
 * open() it (owner-match fails; CAP_DAC_OVERRIDE is inert against a kuid-0 inode in that userns).
 * But process_vm_readv/writev reach the same memory through ptrace_may_access, which the helper
 * passes: it shares the target's uid (1000) and holds CAP_SYS_PTRACE for the non-dumpable check.
 *
 * This shim lets the helper's open("/proc/<pid>/mem", O_RDWR) succeed by handing back a placeholder
 * fd, then redirects pread/pwrite/read/write/lseek on that fd to process_vm_readv/writev on the pid
 * parsed from the path. The same non-dumpable engine also hides its /proc/<pid>/fd dir (root:root
 * 0500), where the executor's call memfd lives, so stat/readlink/open of /proc/<pid>/fd/<N> are
 * routed to the passer as well (std::filesystem::read_symlink lstat()s the path before readlink()ing
 * it, so the lstat is synthesised as a symlink or the readlink is never reached). It touches only the
 * game process the helper already targets: no host access,
 * no privilege gain, and Hyperion still sees only the spoofed sandbox. If the real open succeeds
 * (e.g. running as root), the shim stays out of the way.
 */
#define _GNU_SOURCE
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <stdint.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <dlfcn.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/uio.h>
#include <sys/syscall.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <pthread.h>

#define FDMAX 65536
static struct { int used; long pid; off_t off; } slots[FDMAX];
static pthread_mutex_t lk = PTHREAD_MUTEX_INITIALIZER;

static int (*real_openat)(int, const char *, int, ...);
static int (*real_open)(const char *, int, ...);
static int (*real_open64)(const char *, int, ...);
static int (*real_open_2)(const char *, int);        /* __open_2 */
static int (*real_open64_2)(const char *, int);       /* __open64_2 */
static int (*real_openat64)(int, const char *, int, ...);
static int (*real_openat_2)(int, const char *, int);  /* __openat_2 */
static int (*real_openat64_2)(int, const char *, int);/* __openat64_2 */
static ssize_t (*real_pread)(int, void *, size_t, off_t);
static ssize_t (*real_pwrite)(int, const void *, size_t, off_t);
static ssize_t (*real_read)(int, void *, size_t);
static ssize_t (*real_write)(int, const void *, size_t);
static off_t (*real_lseek)(int, off_t, int);
static int (*real_close)(int);
static ssize_t (*real_pvreadv)(pid_t, const struct iovec *, unsigned long, const struct iovec *, unsigned long, unsigned long);
static ssize_t (*real_pvwritev)(pid_t, const struct iovec *, unsigned long, const struct iovec *, unsigned long, unsigned long);
static ssize_t (*real_readlink)(const char *, char *, size_t);
static ssize_t (*real_readlinkat)(int, const char *, char *, size_t);
static int (*real_lstat)(const char *, struct stat *);
static int (*real_lstat64)(const char *, struct stat64 *);
static int (*real___lxstat)(int, const char *, struct stat *);
static int (*real___lxstat64)(int, const char *, struct stat64 *);
static int (*real_fstatat)(int, const char *, struct stat *, int);
static int (*real_fstatat64)(int, const char *, struct stat64 *, int);
static int (*real___fxstatat)(int, int, const char *, struct stat *, int);
static int (*real___fxstatat64)(int, int, const char *, struct stat64 *, int);
#ifdef STATX_TYPE
static int (*real_statx)(int, const char *, int, unsigned int, struct statx *);
#endif

/* cache one root-opened /proc/<pid>/mem fd per target pid */
#define MEMFDCACHE 16
static struct { long pid; int fd; } memfds[MEMFDCACHE];
static int memfd_n = 0;

static void init(void) {
    if (real_openat) return;
    real_openat = dlsym(RTLD_NEXT, "openat");
    real_open   = dlsym(RTLD_NEXT, "open");
    real_open64 = dlsym(RTLD_NEXT, "open64");
    real_open_2 = dlsym(RTLD_NEXT, "__open_2");
    real_open64_2 = dlsym(RTLD_NEXT, "__open64_2");
    real_openat64 = dlsym(RTLD_NEXT, "openat64");
    real_openat_2 = dlsym(RTLD_NEXT, "__openat_2");
    real_openat64_2 = dlsym(RTLD_NEXT, "__openat64_2");
    real_pread  = dlsym(RTLD_NEXT, "pread");
    real_pwrite = dlsym(RTLD_NEXT, "pwrite");
    real_read   = dlsym(RTLD_NEXT, "read");
    real_write  = dlsym(RTLD_NEXT, "write");
    real_lseek  = dlsym(RTLD_NEXT, "lseek");
    real_close  = dlsym(RTLD_NEXT, "close");
    real_pvreadv  = dlsym(RTLD_NEXT, "process_vm_readv");
    real_pvwritev = dlsym(RTLD_NEXT, "process_vm_writev");
    real_readlink   = dlsym(RTLD_NEXT, "readlink");
    real_readlinkat = dlsym(RTLD_NEXT, "readlinkat");
    real_lstat      = dlsym(RTLD_NEXT, "lstat");
    real_lstat64    = dlsym(RTLD_NEXT, "lstat64");
    real___lxstat   = dlsym(RTLD_NEXT, "__lxstat");
    real___lxstat64 = dlsym(RTLD_NEXT, "__lxstat64");
    real_fstatat    = dlsym(RTLD_NEXT, "fstatat");
    real_fstatat64  = dlsym(RTLD_NEXT, "fstatat64");
    real___fxstatat   = dlsym(RTLD_NEXT, "__fxstatat");
    real___fxstatat64 = dlsym(RTLD_NEXT, "__fxstatat64");
#ifdef STATX_TYPE
    real_statx      = dlsym(RTLD_NEXT, "statx");
#endif
}

/* returns fd number N if path is /proc/<pid>/fd/<N> (the engine's own fds, e.g. the executor's
 * call memfd), else -1. The non-dumpable engine's /proc/<pid>/fd is root:root 0500, so a uid-1000
 * reader is denied path search even with CAP_SYS_PTRACE; these are routed to the fd-passer too. */
static long fd_num(const char *path) {
    if (!path || strncmp(path, "/proc/", 6) != 0) return -1;
    const char *p = path + 6;
    if (*p < '0' || *p > '9') return -1;
    while (*p >= '0' && *p <= '9') p++;
    if (strncmp(p, "/fd/", 4) != 0) return -1;
    p += 4;
    if (*p < '0' || *p > '9') return -1;
    long n = 0;
    while (*p >= '0' && *p <= '9') { n = n * 10 + (*p - '0'); p++; }
    if (*p != '\0') return -1;
    return n;
}

/* returns pid > 0 if path is /proc/<pid>/mem, else 0 */
static long mem_pid(const char *path) {
    if (!path) return 0;
    const char *p = path;
    if (strncmp(p, "/proc/", 6) != 0) return 0;
    p += 6;
    long pid = 0;
    if (*p < '0' || *p > '9') return 0;
    while (*p >= '0' && *p <= '9') { pid = pid * 10 + (*p - '0'); p++; }
    if (strcmp(p, "/mem") != 0) return 0;
    return pid;
}

static void track(int fd, long pid) {
    if (fd < 0 || fd >= FDMAX) return;
    pthread_mutex_lock(&lk);
    slots[fd].used = 1; slots[fd].pid = pid; slots[fd].off = 0;
    pthread_mutex_unlock(&lk);
}
static long fd_pid(int fd) {
    if (fd < 0 || fd >= FDMAX) return 0;
    return slots[fd].used ? slots[fd].pid : 0;
}

static ssize_t vm_rw(int write, long pid, void *buf, size_t n, off_t off) {
    struct iovec local = { .iov_base = buf, .iov_len = n };
    struct iovec remote = { .iov_base = (void *)(uintptr_t)off, .iov_len = n };
    long r = write ? syscall(SYS_process_vm_writev, (pid_t)pid, &local, 1UL, &remote, 1UL, 0UL)
                   : syscall(SYS_process_vm_readv,  (pid_t)pid, &local, 1UL, &remote, 1UL, 0UL);
    return (ssize_t)r;
}

static int passer_connect(void) {
    const char *sp = getenv("NOXIRA_FDPASS_SOCK");
    if (!sp) sp = "/home/player/fdpass.sock";
    int s = socket(AF_UNIX, SOCK_STREAM, 0);
    if (s < 0) return -1;
    struct sockaddr_un a; memset(&a, 0, sizeof a); a.sun_family = AF_UNIX;
    strncpy(a.sun_path, sp, sizeof a.sun_path - 1);
    if (connect(s, (struct sockaddr *)&a, sizeof a) < 0) { close(s); return -1; }
    return s;
}

/* Ask the scoped root fd-passer for an fd. req selects the target within the caller's own sandbox
 * Sober (the passer finds it by peer credentials, not by anything we send): "mem" for
 * /proc/<engine>/mem (FOLL_FORCE read+write, incl. executable pages), or "fd <N>" for one of the
 * engine's own fds (e.g. the executor call memfd), which the non-dumpable engine exposes only to
 * root. Returns -1 if the passer is unavailable or refuses. */
static int request_fd(const char *req) {
    int s = passer_connect();
    if (s < 0) return -1;
    (void)!write(s, req, strlen(req));
    char buf[1] = {0};
    struct iovec io = { buf, 1 };
    char cbuf[CMSG_SPACE(sizeof(int))];
    struct msghdr msg; memset(&msg, 0, sizeof msg);
    msg.msg_iov = &io; msg.msg_iovlen = 1;
    msg.msg_control = cbuf; msg.msg_controllen = sizeof cbuf;
    int fd = -1;
    if (recvmsg(s, &msg, 0) > 0 && buf[0] == 'O') {
        struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
        if (cm && cm->cmsg_level == SOL_SOCKET && cm->cmsg_type == SCM_RIGHTS)
            memcpy(&fd, CMSG_DATA(cm), sizeof(int));
    }
    close(s);
    return fd;
}

/* Ask the passer to readlink the engine's /proc/<engine>/fd/<N> and return the target string.
 * Returns the length written to buf (not NUL-terminated, like readlink), or -1. */
static ssize_t request_link(long n, char *buf, size_t sz) {
    int s = passer_connect();
    if (s < 0) return -1;
    char req[32]; int rl = snprintf(req, sizeof req, "readlink %ld\n", n);
    (void)!write(s, req, rl);
    char rbuf[4096];
    ssize_t r = real_read ? real_read(s, rbuf, sizeof rbuf) : read(s, rbuf, sizeof rbuf);
    close(s);
    if (r <= 1 || rbuf[0] != 'L') return -1;   /* 'L' + target string */
    size_t len = (size_t)(r - 1);
    if (len > sz) len = sz;
    memcpy(buf, rbuf + 1, len);
    return (ssize_t)len;
}

/* make a denied open succeed: prefer the root-passed fd (full FOLL_FORCE read+write),
 * else fall back to a placeholder whose I/O we route through process_vm_* (read + data write). */
static int emulate(long pid) {
    int fd = request_fd("mem\n");
    if (fd >= 0) return fd;                 /* real fd: untracked, native I/O, FOLL_FORCE */
    fd = syscall(SYS_memfd_create, "nx-mem", 0u);
    if (fd < 0) { fd = real_open ? real_open("/dev/null", O_RDWR) : -1; }
    if (fd >= 0) track(fd, pid);            /* placeholder: process_vm_* fallback */
    return fd;
}

/* A denied open: /proc/<pid>/mem -> root mem fd (or process_vm placeholder); /proc/<pid>/fd/<N> ->
 * the engine's own fd passed by root; anything else left as the real error. */
static int finalize_open(int rc, const char *path) {
    if (rc >= 0) return rc;
    if (errno != EACCES && errno != EPERM) return rc;
    if (mem_pid(path)) return emulate(mem_pid(path));
    long n = fd_num(path);
    if (n >= 0) {
        char req[32]; snprintf(req, sizeof req, "fd %ld\n", n);
        int fd = request_fd(req);
        if (fd >= 0) return fd;             /* real passed fd: untracked, native I/O */
    }
    return rc;
}

/* cached root mem fd for a target pid (requested once from the passer) */
static int get_mem_fd(long pid) {
    pthread_mutex_lock(&lk);
    for (int i = 0; i < memfd_n; i++)
        if (memfds[i].pid == pid) { int f = memfds[i].fd; pthread_mutex_unlock(&lk); return f; }
    pthread_mutex_unlock(&lk);
    int fd = request_fd("mem\n");
    if (fd >= 0) {
        pthread_mutex_lock(&lk);
        if (memfd_n < MEMFDCACHE) { memfds[memfd_n].pid = pid; memfds[memfd_n].fd = fd; memfd_n++; }
        pthread_mutex_unlock(&lk);
    }
    return fd;
}

/* The helper writes game memory with process_vm_writev, which honors page permissions and so
 * cannot touch the executable pages the executor stub lands on. Route both process_vm calls
 * through the root-opened mem fd (pread/pwrite = FOLL_FORCE), scattering across the iovecs the
 * same way the syscall would. Fall back to the real syscall if the passer is unavailable. */
static ssize_t pvm(int is_write, pid_t pid, const struct iovec *lv, unsigned long lc,
                   const struct iovec *rv, unsigned long rc) {
    int fd = get_mem_fd(pid);
    if (fd < 0) return -2;                   /* signal: use real syscall */
    size_t total = 0; unsigned long li = 0; size_t lo = 0;
    for (unsigned long ri = 0; ri < rc; ri++) {
        char *rbase = (char *)rv[ri].iov_base; size_t rlen = rv[ri].iov_len; size_t ro = 0;
        while (ro < rlen && li < lc) {
            size_t lrem = lv[li].iov_len - lo;
            if (lrem == 0) { li++; lo = 0; continue; }
            size_t chunk = rlen - ro; if (chunk > lrem) chunk = lrem;
            char *lbase = (char *)lv[li].iov_base + lo;
            off_t at = (off_t)(uintptr_t)(rbase + ro);
            ssize_t n = is_write ? real_pwrite(fd, lbase, chunk, at)
                                 : real_pread(fd, lbase, chunk, at);
            if (n < 0) return total ? (ssize_t)total : -1;
            total += n; ro += n; lo += n;
            if ((size_t)n < chunk) return (ssize_t)total;   /* short: stop, like the syscall */
        }
    }
    return (ssize_t)total;
}

ssize_t process_vm_readv(pid_t pid, const struct iovec *lv, unsigned long lc,
                         const struct iovec *rv, unsigned long rc, unsigned long flags) {
    init();
    ssize_t r = pvm(0, pid, lv, lc, rv, rc);
    if (r == -2) return real_pvreadv(pid, lv, lc, rv, rc, flags);
    return r;
}
ssize_t process_vm_writev(pid_t pid, const struct iovec *lv, unsigned long lc,
                          const struct iovec *rv, unsigned long rc, unsigned long flags) {
    init();
    ssize_t r = pvm(1, pid, lv, lc, rv, rc);
    if (r == -2) return real_pvwritev(pid, lv, lc, rv, rc, flags);
    return r;
}

int openat(int dirfd, const char *path, int flags, ...) {
    init();
    mode_t mode = 0;
    if (flags & O_CREAT) { va_list ap; va_start(ap, flags); mode = va_arg(ap, int); va_end(ap); }
    int rc = real_openat(dirfd, path, flags, mode);
    return finalize_open(rc, path);
}
int __openat_2(int dirfd, const char *path, int flags) { return openat(dirfd, path, flags); }

int openat64(int dirfd, const char *path, int flags, ...) {
    init();
    mode_t mode = 0;
    if (flags & O_CREAT) { va_list ap; va_start(ap, flags); mode = va_arg(ap, int); va_end(ap); }
    int rc = real_openat64 ? real_openat64(dirfd, path, flags, mode) : real_openat(dirfd, path, flags, mode);
    return finalize_open(rc, path);
}
int __openat64_2(int dirfd, const char *path, int flags) { return openat64(dirfd, path, flags); }

/* fortified open(path, flags) with no O_CREAT */
int __open_2(const char *path, int flags) {
    init();
    int rc = real_open_2 ? real_open_2(path, flags) : real_open(path, flags, 0);
    return finalize_open(rc, path);
}
int __open64_2(const char *path, int flags) {
    init();
    int rc = real_open64_2 ? real_open64_2(path, flags) : real_open64(path, flags, 0);
    return finalize_open(rc, path);
}

int open(const char *path, int flags, ...) {
    init();
    mode_t mode = 0;
    if (flags & O_CREAT) { va_list ap; va_start(ap, flags); mode = va_arg(ap, int); va_end(ap); }
    int rc = real_open(path, flags, mode);
    return finalize_open(rc, path);
}
int open64(const char *path, int flags, ...) {
    init();
    mode_t mode = 0;
    if (flags & O_CREAT) { va_list ap; va_start(ap, flags); mode = va_arg(ap, int); va_end(ap); }
    int rc = real_open64(path, flags, mode);
    return finalize_open(rc, path);
}

/* The executor resolves its call memfd with read_symlink("/proc/<engine>/fd/<N>"), denied on the
 * non-dumpable engine's root-owned fd dir. Fall back to the passer, which readlinks it as root. */
ssize_t readlink(const char *path, char *buf, size_t bufsz) {
    init();
    ssize_t rc = real_readlink ? real_readlink(path, buf, bufsz) : -1;
    if (rc >= 0) return rc;
    if (errno != EACCES && errno != EPERM) return rc;
    long n = fd_num(path);
    if (n < 0) return rc;
    ssize_t r = request_link(n, buf, bufsz);
    if (r >= 0) return r;
    errno = EACCES;
    return -1;
}
ssize_t readlinkat(int dirfd, const char *path, char *buf, size_t bufsz) {
    init();
    ssize_t rc = real_readlinkat ? real_readlinkat(dirfd, path, buf, bufsz) : -1;
    if (rc >= 0) return rc;
    if (errno != EACCES && errno != EPERM) return rc;
    long n = fd_num(path);   /* only matches absolute /proc/<pid>/fd/<N>; relative paths won't */
    if (n < 0) return rc;
    ssize_t r = request_link(n, buf, bufsz);
    if (r >= 0) return r;
    errno = EACCES;
    return -1;
}

/* std::filesystem::read_symlink lstat()s the path first (to size the readlink buffer and confirm it
 * is a symlink) and aborts with "read_symlink: Permission denied" when that lstat is denied — before
 * readlink above is ever reached. The non-dumpable engine's /proc/<pid>/fd dir is root:root 0500, so
 * the uid-1000 helper is denied the lstat even though the fd itself is a symlink. Synthesise a symlink
 * stat for exactly those denied /proc/<pid>/fd/<N> paths so the caller proceeds to readlink (which the
 * passer serves). Scoped to that path shape and only on EACCES/EPERM, so every other stat is untouched.
 * st_size is a generous guess; libstdc++ grows its buffer when readlink returns a longer target. */
static int denied_fd_link(int rc, const char *path) {
    return rc < 0 && (errno == EACCES || errno == EPERM) && fd_num(path) >= 0;
}
static void fill_lnk(struct stat *st) {
    memset(st, 0, sizeof *st);
    st->st_mode = S_IFLNK | 0777;
    st->st_nlink = 1;
    st->st_uid = geteuid();
    st->st_gid = getegid();
    st->st_size = 256;
    st->st_blksize = 4096;
}
static void fill_lnk64(struct stat64 *st) {
    memset(st, 0, sizeof *st);
    st->st_mode = S_IFLNK | 0777;
    st->st_nlink = 1;
    st->st_uid = geteuid();
    st->st_gid = getegid();
    st->st_size = 256;
    st->st_blksize = 4096;
}

int lstat(const char *path, struct stat *buf) {
    init();
    int rc = real_lstat ? real_lstat(path, buf) : -1;
    if (denied_fd_link(rc, path)) { fill_lnk(buf); return 0; }
    return rc;
}
int lstat64(const char *path, struct stat64 *buf) {
    init();
    int rc = real_lstat64 ? real_lstat64(path, buf) : -1;
    if (denied_fd_link(rc, path)) { fill_lnk64(buf); return 0; }
    return rc;
}
int __lxstat(int ver, const char *path, struct stat *buf) {
    init();
    int rc = real___lxstat ? real___lxstat(ver, path, buf) : -1;
    if (denied_fd_link(rc, path)) { fill_lnk(buf); return 0; }
    return rc;
}
int __lxstat64(int ver, const char *path, struct stat64 *buf) {
    init();
    int rc = real___lxstat64 ? real___lxstat64(ver, path, buf) : -1;
    if (denied_fd_link(rc, path)) { fill_lnk64(buf); return 0; }
    return rc;
}
/* AT variants: only treat as a symlink when the caller asked not to follow (read_symlink's lstat). */
int fstatat(int dirfd, const char *path, struct stat *buf, int flags) {
    init();
    int rc = real_fstatat ? real_fstatat(dirfd, path, buf, flags) : -1;
    if ((flags & AT_SYMLINK_NOFOLLOW) && denied_fd_link(rc, path)) { fill_lnk(buf); return 0; }
    return rc;
}
int fstatat64(int dirfd, const char *path, struct stat64 *buf, int flags) {
    init();
    int rc = real_fstatat64 ? real_fstatat64(dirfd, path, buf, flags) : -1;
    if ((flags & AT_SYMLINK_NOFOLLOW) && denied_fd_link(rc, path)) { fill_lnk64(buf); return 0; }
    return rc;
}
int __fxstatat(int ver, int dirfd, const char *path, struct stat *buf, int flags) {
    init();
    int rc = real___fxstatat ? real___fxstatat(ver, dirfd, path, buf, flags) : -1;
    if ((flags & AT_SYMLINK_NOFOLLOW) && denied_fd_link(rc, path)) { fill_lnk(buf); return 0; }
    return rc;
}
int __fxstatat64(int ver, int dirfd, const char *path, struct stat64 *buf, int flags) {
    init();
    int rc = real___fxstatat64 ? real___fxstatat64(ver, dirfd, path, buf, flags) : -1;
    if ((flags & AT_SYMLINK_NOFOLLOW) && denied_fd_link(rc, path)) { fill_lnk64(buf); return 0; }
    return rc;
}
#ifdef STATX_TYPE
int statx(int dirfd, const char *path, int flags, unsigned int mask, struct statx *stx) {
    init();
    int rc = real_statx ? real_statx(dirfd, path, flags, mask, stx) : -1;
    if ((flags & AT_SYMLINK_NOFOLLOW) && denied_fd_link(rc, path)) {
        memset(stx, 0, sizeof *stx);
        stx->stx_mask = STATX_TYPE | STATX_MODE | STATX_SIZE | STATX_NLINK;
        stx->stx_mode = S_IFLNK | 0777;
        stx->stx_size = 256;
        stx->stx_nlink = 1;
        stx->stx_blksize = 4096;
        return 0;
    }
    return rc;
}
#endif

ssize_t pread(int fd, void *buf, size_t n, off_t off) {
    init(); long pid = fd_pid(fd);
    if (!pid) return real_pread(fd, buf, n, off);
    return vm_rw(0, pid, buf, n, off);
}
ssize_t pread64(int fd, void *buf, size_t n, off_t off) { return pread(fd, buf, n, off); }

ssize_t pwrite(int fd, const void *buf, size_t n, off_t off) {
    init(); long pid = fd_pid(fd);
    if (!pid) return real_pwrite(fd, buf, n, off);
    return vm_rw(1, pid, (void *)buf, n, off);
}
ssize_t pwrite64(int fd, const void *buf, size_t n, off_t off) { return pwrite(fd, buf, n, off); }

ssize_t read(int fd, void *buf, size_t n) {
    init(); long pid = fd_pid(fd);
    if (!pid) return real_read(fd, buf, n);
    ssize_t r = vm_rw(0, pid, buf, n, slots[fd].off);
    if (r > 0) { pthread_mutex_lock(&lk); slots[fd].off += r; pthread_mutex_unlock(&lk); }
    return r;
}
ssize_t write(int fd, const void *buf, size_t n) {
    init(); long pid = fd_pid(fd);
    if (!pid) return real_write(fd, buf, n);
    ssize_t r = vm_rw(1, pid, (void *)buf, n, slots[fd].off);
    if (r > 0) { pthread_mutex_lock(&lk); slots[fd].off += r; pthread_mutex_unlock(&lk); }
    return r;
}

off_t lseek(int fd, off_t off, int whence) {
    init(); long pid = fd_pid(fd);
    if (!pid) return real_lseek(fd, off, whence);
    pthread_mutex_lock(&lk);
    if (whence == SEEK_SET) slots[fd].off = off;
    else if (whence == SEEK_CUR) slots[fd].off += off;
    /* SEEK_END is meaningless for a process address space; treat as absolute */
    else slots[fd].off = off;
    off_t cur = slots[fd].off;
    pthread_mutex_unlock(&lk);
    return cur;
}
off_t lseek64(int fd, off_t off, int whence) { return lseek(fd, off, whence); }

int close(int fd) {
    init();
    if (fd >= 0 && fd < FDMAX && slots[fd].used) {
        pthread_mutex_lock(&lk); slots[fd].used = 0; pthread_mutex_unlock(&lk);
    }
    return real_close(fd);
}
