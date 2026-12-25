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

static _Thread_local int last_errno;

static int64_t now_ms(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000LL + t.tv_nsec / 1000000;
}

// Packed NUL-terminated fields borrow the caller's storage until posix_spawn.
static char **unpack(Bytes bytes) {
    if (!bytes.len || bytes.data[bytes.len-1]) { errno = EINVAL; return NULL; }
    size_t count = 0;
    for (int64_t i = 0; i < bytes.len; ++i) count += !bytes.data[i];
    char **v = calloc(count+1, sizeof(*v));
    if (!v) { errno = ENOMEM; return NULL; }
    size_t n = 0;
    for (int64_t i = 0; i < bytes.len; i += strlen(bytes.data+i)+1)
        v[n++] = bytes.data+i;
    return v;
}

static size_t key_len(const char *entry) {
    const char *eq = strchr(entry, '=');
    return eq ? (size_t)(eq - entry) : strlen(entry);
}

static int same_key(const char *a, const char *b) {
    size_t al = key_len(a), bl = key_len(b);
    return al == bl && !memcmp(a, b, al);
}

static int internal_key(const char *entry) {
    size_t len = key_len(entry);
    return (len >= 11 && !strncmp(entry, "GOOSE_TEST_", 11)) ||
           (len >= 3 && !strncmp(entry, "GT_", 3));
}

// Build the child environment from ambient entries (unless clear_env) and the
// packed overlay entries. Runner internals are stripped from the ambient set,
// bare NAME entries remove a key, and the last duplicate key wins. The result
// borrows the input storage.
static char **build_env(Bytes env, int32_t clear_env) {
    size_t ambient = 0;
    if (!clear_env) while (environ[ambient]) ambient++;
    size_t extra = 0;
    for (int64_t i = 0; i < env.len; i += (int64_t)strlen(env.data+i)+1) extra++;
    char **v = calloc(ambient + extra + 1, sizeof(*v));
    if (!v) { errno = ENOMEM; return NULL; }
    size_t n = 0;
    if (!clear_env) {
        for (size_t i = 0; i < ambient; i++) {
            const char *entry = environ[i];
            if (internal_key(entry)) continue;
            int replaced = 0;
            for (int64_t j = 0; j < env.len; j += (int64_t)strlen(env.data+j)+1) {
                if (same_key(entry, env.data+j)) { replaced = 1; break; }
            }
            if (!replaced) v[n++] = environ[i];
        }
    }
    for (int64_t j = 0; j < env.len; j += (int64_t)strlen(env.data+j)+1) {
        const char *entry = env.data+j;
        int shadowed = 0;
        for (int64_t k = j + (int64_t)strlen(entry) + 1; k < env.len; k += (int64_t)strlen(env.data+k)+1) {
            if (same_key(entry, env.data+k)) { shadowed = 1; break; }
        }
        if (shadowed || !strchr(entry, '=')) continue;
        v[n++] = (char *)entry;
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

static const char *env_path(char **envp) {
    if (!envp) return NULL;
    for (char **entry = envp; *entry; ++entry) {
        if (!strncmp(*entry, "PATH=", 5)) return *entry + 5;
    }
    return NULL;
}

static char *join_path(const char *a, const char *b) {
    size_t al = strlen(a), bl = strlen(b);
    int slash = al > 0 && a[al-1] != '/';
    char *out = malloc(al + slash + bl + 1);
    if (!out) return NULL;
    memcpy(out, a, al);
    if (slash) out[al++] = '/';
    memcpy(out + al, b, bl + 1);
    return out;
}

static char *child_dir(const char *cwd) {
    if (cwd && *cwd) {
        if (cwd[0] == '/') return strdup(cwd);
        char *parent = getcwd(NULL, 0);
        if (!parent) return NULL;
        char *joined = join_path(parent, cwd);
        free(parent);
        return joined;
    }
    return getcwd(NULL, 0);
}

// Resolve a bare argv[0] from the child environment PATH instead of the
// ambient environ PATH used by posix_spawnp. Relative PATH entries are joined
// to the child's working directory. Absolute and slash-containing commands
// keep their normal posix_spawn meaning.
static char *resolve_executable(const char *file, char **envp, const char *cwd) {
    if (strchr(file, '/')) return strdup(file);
    char *base = child_dir(cwd);
    if (!base) { errno = ENOENT; return NULL; }
    const char *path = env_path(envp);
    char default_path[1024];
    if (!path) {
        size_t n = confstr(_CS_PATH, default_path, sizeof(default_path));
        path = (n > 0 && n < sizeof(default_path)) ? default_path : "/bin:/usr/bin";
    }
    char *copy = strdup(path);
    if (!copy) { free(base); errno = ENOMEM; return NULL; }
    char *part = copy;
    for (;;) {
        char *colon = strchr(part, ':');
        if (colon) *colon = 0;
        char *dir;
        if (!*part) dir = strdup(base);
        else if (*part == '/') dir = strdup(part);
        else dir = join_path(base, part);
        if (dir) {
            char *candidate = join_path(dir, file);
            free(dir);
            if (candidate) {
                struct stat st;
                if (!stat(candidate, &st) && S_ISREG(st.st_mode) && access(candidate, X_OK) == 0) {
                    free(copy);
                    free(base);
                    return candidate;
                }
                free(candidate);
            }
        }
        if (!colon) break;
        part = colon + 1;
    }
    free(copy);
    free(base);
    errno = ENOENT;
    return NULL;
}

int32_t gt_spawn(Bytes args, Bytes cwd, Bytes input, Bytes env, Bytes out,
                 Bytes err, Sizes used, int64_t timeout, int32_t clear_env) {
    last_errno = 0;
    if (used.len != 2 || !cwd.len || cwd.data[cwd.len-1]) { last_errno = EINVAL; return -1; }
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
    char **envp = build_env(env, clear_env);
    int fd[6] = {-1,-1,-1,-1,-1,-1}, rc = -1, status = 0;
    pid_t pid = -1;
    char *resolved = NULL;
    int actions_ready = 0, attr_ready = 0;
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attr;
    if (!argv || !envp) goto end;
    int action_err = posix_spawn_file_actions_init(&actions);
    if (action_err) { last_errno = action_err; goto end; }
    actions_ready = 1;
    int attr_err = posix_spawnattr_init(&attr);
    if (attr_err) { last_errno = attr_err; goto free_actions; }
    attr_ready = 1;
    resolved = resolve_executable(argv[0], envp, cwd.data);
    if (!resolved) { last_errno = errno ? errno : ENOENT; goto cleanup; }
    fd[0] = high_fd(memfd_create("goose-test-input", MFD_CLOEXEC));
    if (fd[0] < 0 || open_pipe(fd+1) || open_pipe(fd+3)) { last_errno = errno; goto cleanup; }
    if (input.len) {
        int64_t written = 0;
        while (written < input.len) {
            ssize_t n = write(fd[0],input.data+written,input.len-written);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) { last_errno = errno ? errno : EIO; goto cleanup; }
            written += n;
        }
        if (lseek(fd[0],0,SEEK_SET)) { last_errno = errno; goto cleanup; }
    }
    if (posix_spawn_file_actions_adddup2(&actions,fd[0],0) ||
        posix_spawn_file_actions_adddup2(&actions,fd[2],1) ||
        posix_spawn_file_actions_adddup2(&actions,fd[4],2) ||
        (*cwd.data && posix_spawn_file_actions_addchdir_np(&actions,cwd.data)) ||
        posix_spawnattr_setflags(&attr,POSIX_SPAWN_SETPGROUP) ||
        posix_spawnattr_setpgroup(&attr,0)) { last_errno = errno ? errno : EINVAL; goto cleanup; }
    int spawn_err = posix_spawn(&pid,resolved,&actions,&attr,argv,envp);
    if (spawn_err) { last_errno = spawn_err; goto cleanup; }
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
    while (waitpid(pid,&status,0)<0) if (errno!=EINTR) {last_errno=errno;rc=-1;break;}
    if (!rc) rc = WIFEXITED(status) ? WEXITSTATUS(status) : -128-WTERMSIG(status);
cleanup:
    if (attr_ready) posix_spawnattr_destroy(&attr);
free_actions:
    if (actions_ready) posix_spawn_file_actions_destroy(&actions);
end:
    for (int i=0;i<6;++i) if (fd[i]>=0) close(fd[i]);
    free(resolved);
    free(argv);
    free(envp);
    if (rc == -1 && !last_errno) last_errno = errno ? errno : EIO;
    return rc;
}

// Return the text for the last spawn failure. The caller supplies a bounded
// buffer; the returned length excludes the trailing NUL.
int32_t gt_error_text(Bytes out) {
    const char *text = strerror(last_errno ? last_errno : EIO);
    if (!out.len) return 0;
    size_t n = strlen(text);
    size_t copy = n < (size_t)out.len - 1 ? n : (size_t)out.len - 1;
    memcpy(out.data, text, copy);
    out.data[copy] = 0;
    return (int32_t)copy;
}
