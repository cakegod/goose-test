#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

typedef struct { char *data; int64_t len; } Bytes;
typedef struct { int64_t *data; int64_t len; } Sizes;

static int64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000LL + t.tv_nsec / 1000000;
}

// Packed NUL-terminated fields borrow the caller's storage until posix_spawnp.
static char **unpack(Bytes bytes) {
    if (!bytes.len || bytes.data[bytes.len-1]) return NULL;
    size_t count = 0;
    for (int64_t i = 0; i < bytes.len; ++i) count += !bytes.data[i];
    char **v = calloc(count+1, sizeof(*v));
    if (!v) return NULL;
    size_t n = 0;
    for (int64_t i = 0; i < bytes.len; i += strlen(bytes.data+i)+1)
        v[n++] = bytes.data+i;
    return v;
}

static int same_env_key(const char *a, const char *b) {
    const char *ae = strchr(a, '='), *be = strchr(b, '=');
    if (!ae || !be) return !strcmp(a, b);
    return ae - a == be - b && !strncmp(a, b, ae - a);
}

// Build the child environment from ambient entries (unless clear_env) and the
// packed NAME=VALUE entries. Entries in env replace matching ambient keys, and
// the last duplicate key wins. The result borrows the input storage.
static char **build_env(Bytes env, int32_t clear_env) {
    size_t ambient = 0;
    if (!clear_env) while (environ[ambient]) ambient++;
    size_t extra = 0;
    for (int64_t i = 0; i < env.len; i += strlen(env.data+i)+1) extra++;
    char **v = calloc(ambient + extra + 1, sizeof(*v));
    if (!v) return NULL;
    size_t n = 0;
    if (!clear_env) {
        for (size_t i = 0; i < ambient; i++) {
            int replaced = 0;
            for (int64_t j = 0; j < env.len; j += strlen(env.data+j)+1)
                if (same_env_key(environ[i], env.data+j)) { replaced = 1; break; }
            if (!replaced) v[n++] = environ[i];
        }
    }
    for (int64_t j = 0; j < env.len; j += strlen(env.data+j)+1) {
        int shadowed = 0;
        for (int64_t k = j + strlen(env.data+j) + 1; k < env.len; k += strlen(env.data+k)+1)
            if (same_env_key(env.data+j, env.data+k)) { shadowed = 1; break; }
        if (!shadowed) v[n++] = env.data+j;
    }
    return v;
}

static int high_fd(int fd) {
    if (fd < 0) return -1;
    if (fd >= 3) return fd;
    int moved = fcntl(fd, F_DUPFD_CLOEXEC, 3);
    close(fd);
    return moved;
}

static int open_pipe(int fds[2]) {
    if (pipe2(fds, O_CLOEXEC)) return -1;
    fds[0] = high_fd(fds[0]);
    if (fds[0] < 0) return -1;
    fds[1] = high_fd(fds[1]);
    return fds[1] < 0 ? -1 : 0;
}

int32_t gt_spawn(Bytes args, Bytes cwd, Bytes input, Bytes env, Bytes out,
                 Bytes err, Sizes used, int64_t timeout, int32_t clear_env) {
    if (used.len != 2 || !cwd.len || cwd.data[cwd.len-1]) return -1;
    // Convert the launcher's absolute deadline to a monotonic one once.
    int64_t until = now_ms()+timeout;
    int expired = -2;
    const char *deadline = getenv("GOOSE_TEST_END_MS");
    if (deadline) {
        struct timespec t;
        clock_gettime(CLOCK_REALTIME,&t);
        int64_t end = strtoll(deadline,NULL,10);
        int64_t now = t.tv_sec*1000LL+t.tv_nsec/1000000;
        if (end<=now) return -4;
        if (end-now<=timeout) {until=now_ms()+(end-now); expired=-4;}
    }
    used.data[0] = used.data[1] = 0;
    char **argv = unpack(args);
    char *empty[] = {NULL};
    char **envp = env.len ? build_env(env, clear_env)
                          : (clear_env ? empty : environ);
    int fd[6] = {-1,-1,-1,-1,-1,-1}, rc = -1, status;
    pid_t pid = -1;
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attr;
    if (!argv || !envp || posix_spawn_file_actions_init(&actions)) goto end;
    if (posix_spawnattr_init(&attr)) goto free_actions;
    fd[0] = high_fd(memfd_create("goose-test-input", MFD_CLOEXEC));
    if (fd[0] < 0 || open_pipe(fd+1) || open_pipe(fd+3)) goto cleanup;
    if (input.len) {
        int64_t written = 0;
        while (written < input.len) {
            ssize_t n = write(fd[0],input.data+written,input.len-written);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) goto cleanup;
            written += n;
        }
        if (lseek(fd[0],0,SEEK_SET)) goto cleanup;
    }
    if (posix_spawn_file_actions_adddup2(&actions,fd[0],0) ||
        posix_spawn_file_actions_adddup2(&actions,fd[2],1) ||
        posix_spawn_file_actions_adddup2(&actions,fd[4],2) ||
        (*cwd.data && posix_spawn_file_actions_addchdir_np(&actions,cwd.data)) ||
        posix_spawnattr_setflags(&attr,POSIX_SPAWN_SETPGROUP) ||
        posix_spawnattr_setpgroup(&attr,0) ||
        posix_spawnp(&pid,argv[0],&actions,&attr,argv,envp)) goto cleanup;
    close(fd[2]);fd[2] = -1;
    close(fd[4]);fd[4] = -1;
    fd[5] = syscall(SYS_pidfd_open,pid,0);
    if (fd[5] < 0) goto stop;
    // Drain both streams while waiting. A child may close both before exiting.
    struct pollfd p[3] = {{fd[1],POLLIN,0},{fd[3],POLLIN,0},{fd[5],POLLIN,0}};
    Bytes streams[2] = {out,err};
    while (p[0].fd>=0 || p[1].fd>=0 || p[2].fd>=0) {
        int64_t left = until-now_ms();
        if (left<=0) {rc=expired; goto stop;}
        int n = poll(p,3,left);
        if (n<0 && errno==EINTR) continue;
        if (n<0) goto stop;
        if (p[2].revents) p[2].fd=-1;
        for (int i=0;i<2;++i) if (p[i].revents) {
            int64_t room = streams[i].len-used.data[i];
            char extra;
            ssize_t got = read(p[i].fd,room ? streams[i].data+used.data[i] : &extra,room ? room : 1);
            if (got<0 && errno==EINTR) continue;
            if (got<0) goto stop;
            if (got>room) {rc=-3; goto stop;}
            if (!got) p[i].fd=-1;
            used.data[i]+=got;
        }
    }
    rc=0;
stop:
    // A background descendant may already have closed both streams.
    kill(-pid,SIGKILL);
    while (waitpid(pid,&status,0)<0) if (errno!=EINTR) {rc=-1;break;}
    if (!rc) rc = WIFEXITED(status) ? WEXITSTATUS(status) : -128-WTERMSIG(status);
cleanup:
    posix_spawnattr_destroy(&attr);
free_actions:
    posix_spawn_file_actions_destroy(&actions);
end:
    for (int i=0;i<6;++i) if (fd[i]>=0) close(fd[i]);
    free(argv);
    if (env.len) free(envp);
    return rc;
}
