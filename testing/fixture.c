#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct { char *data; int64_t len; } Bytes;
typedef struct { int64_t *data; int64_t len; } Sizes;

// The root is supplied by the test. Walk below it without following links.
// Replacing an existing file must not truncate another hard link's contents.
int32_t gt_fixture(Bytes root, Bytes relative, Bytes data) {
    if (!root.len || root.data[root.len-1] || !relative.len || relative.data[relative.len-1]) return -1;
    int dir = open(root.data, O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (dir < 0) return -1;
    char *path = strdup(relative.data);
    int result = -1;
    if (!path) goto done;
    char *part = path;
    for (;;) {
        char *slash = strchr(part, '/');
        if (slash) *slash = 0;
        if (!*part || !strcmp(part,".") || !strcmp(part,"..")) goto done;
        if (!slash) break;
        if (mkdirat(dir,part,0700) && errno != EEXIST) goto done;
        int next = openat(dir,part,O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        if (next < 0) goto done;
        close(dir); dir = next; part = slash+1;
    }
    if (unlinkat(dir,part,0) && errno != ENOENT) goto done;
    int file = openat(dir,part,O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC,0600);
    if (file < 0) goto done;
    int64_t n = 0;
    while (n < data.len) {
        ssize_t written = write(file,data.data+n,data.len-n);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) break;
        n += written;
    }
    if (!close(file) && n == data.len) result = 0;
done:
    free(path);
    close(dir);
    return result;
}

// Pack directory entry names as NUL-terminated strings without a trailing
// terminator. If out is too small, return -2 and store the required size.
int32_t gt_entries(Bytes path, Bytes out, Sizes used) {
    if (!used.len || !path.len || path.data[path.len-1]) return -1;
    DIR *dir = opendir(path.data);
    if (!dir) return -1;
    struct dirent *entry;
    int64_t needed = 0;
    while ((entry = readdir(dir))) {
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
        int64_t len = (int64_t)strlen(entry->d_name) + 1;
        if (needed > INT64_MAX - len) { closedir(dir); return -1; }
        needed += len;
    }
    if (needed > out.len) {
        used.data[0] = needed;
        closedir(dir);
        return -2;
    }
    rewinddir(dir);
    int64_t n = 0;
    while ((entry = readdir(dir))) {
        if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
        int64_t len = (int64_t)strlen(entry->d_name) + 1;
        if (n > out.len - len) { closedir(dir); return -1; }
        memcpy(out.data + n, entry->d_name, (size_t)len);
        n += len;
    }
    used.data[0] = n;
    closedir(dir);
    return 0;
}

// Returns 0 when both paths resolve to the same file, 1 when they differ,
// and -1 when either path cannot be resolved. Follows symbolic links.
int32_t gt_same_file(Bytes left, Bytes right) {
    if (!left.len || left.data[left.len-1] || !right.len || right.data[right.len-1]) return -1;
    struct stat a, b;
    if (stat(left.data, &a) || stat(right.data, &b)) return -1;
    return (a.st_dev == b.st_dev && a.st_ino == b.st_ino) ? 0 : 1;
}

// Create a relative directory tree below an existing root without following
// symbolic links. Empty relative names validate the root only.
int32_t gt_mkdirs(Bytes root, Bytes relative) {
    if (!root.len || root.data[root.len-1] || !relative.len || relative.data[relative.len-1]) return -1;
    int dir = open(root.data, O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (dir < 0) return -1;
    int result = -1;
    if (relative.len == 1) { result = 0; goto done; }
    char *path = strdup(relative.data);
    if (!path) goto done;
    char *part = path;
    for (;;) {
        char *slash = strchr(part, '/');
        if (slash) *slash = 0;
        if (!*part || !strcmp(part,".") || !strcmp(part,"..")) goto free_path;
        if (mkdirat(dir,part,0700) && errno != EEXIST) goto free_path;
        int next = openat(dir,part,O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        if (next < 0) goto free_path;
        close(dir); dir = next;
        if (!slash) break;
        part = slash+1;
    }
    result = 0;
free_path:
    free(path);
done:
    close(dir);
    return result;
}

// A configured binary must be a regular executable file. Directories and
// permission-only files are rejected before spawning.
int32_t gt_executable(Bytes path) {
    if (!path.len || path.data[path.len-1]) return -1;
    struct stat st;
    if (stat(path.data, &st) || !S_ISREG(st.st_mode) || access(path.data, X_OK)) return -1;
    return 0;
}

// Canonicalize the parent even for a not-yet-created snapshot. A final symlink
// is ambiguous because reading follows it while an atomic rename replaces it.
int32_t gt_snapshot_target(Bytes path, Bytes out) {
    if (!path.len || path.data[path.len-1] || !out.len) return -1;
    struct stat st;
    if (lstat(path.data, &st) == 0 ? !S_ISREG(st.st_mode) : errno != ENOENT) return -1;
    char *copy = strdup(path.data);
    if (!copy) return -1;
    char *slash = strrchr(copy, '/');
    if (slash) *slash = 0;
    const char *name = slash ? slash + 1 : copy;
    char *dir = realpath(slash ? (slash == copy ? "/" : copy) : ".", NULL);
    int32_t n = -1;
    if (dir && *name && stat(dir, &st) == 0 && S_ISDIR(st.st_mode)) {
        size_t a = strlen(dir), b = strlen(name);
        if (a == 1) a = 0;
        if (a + b + 1 <= (size_t)out.len) {
            memcpy(out.data, dir, a);
            out.data[a] = '/';
            memcpy(out.data + a + 1, name, b);
            n = a + b + 1;
        }
    }
    free(dir);
    free(copy);
    return n;
}

// Approximate float comparison for the assertion API. Mode 0 is absolute,
// 1 is relative to the larger magnitude, 2 is an ordered ULP distance.
int32_t gt_approx(double actual, double expected, double tolerance, int32_t mode) {
    if (isnan(actual) || isnan(expected) || isnan(tolerance) || tolerance < 0) return 0;
    if (actual == expected) return 1;
    if (mode == 0) return fabs(actual - expected) <= tolerance;
    if (mode == 1) {
        double scale = fmax(fabs(actual), fabs(expected));
        if (!isfinite(scale)) return 0;
        return fabs(actual - expected) <= tolerance * scale;
    }
    if (mode == 2) {
        if (isinf(actual) || isinf(expected)) return 0;
        union { double d; uint64_t u; } a, b;
        a.d = actual; b.d = expected;
        int64_t ia = (a.u >> 63) ? -(int64_t)(a.u & 0x7fffffffffffffffULL) : (int64_t)a.u;
        int64_t ib = (b.u >> 63) ? -(int64_t)(b.u & 0x7fffffffffffffffULL) : (int64_t)b.u;
        int64_t diff = ia > ib ? ia - ib : ib - ia;
        return (double)diff <= tolerance;
    }
    return 0;
}
