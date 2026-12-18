/* Linux test shim. Only exact publication destinations in disposable fixtures. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int fault(const char *path, const char *phase) {
    const char *dst = getenv("TEST_DEST"), *mode = getenv("TEST_PHASE");
    return dst && mode && !strcmp(path, dst) && !strcmp(phase, mode);
}

static void checkpoint(const char *path, const char *phase) {
    if (fault(path, phase)) _exit(91);
}

int renameat2(int a, const char *src, int b, const char *dst, unsigned flags) {
    int (*next)(int,const char *,int,const char *,unsigned) =
        dlsym(RTLD_NEXT, "renameat2");
    checkpoint(dst, "before");
    int rc = next(a, src, b, dst, flags);
    if (!rc) checkpoint(dst, "after");
    return rc;
}

int rename(const char *src, const char *dst) {
    int (*next)(const char *,const char *) = dlsym(RTLD_NEXT, "rename");
    checkpoint(dst, "before");
    int rc = next(src, dst);
    if (!rc) checkpoint(dst, "after");
    return rc;
}

int unlink(const char *path) {
    int (*next)(const char *) = dlsym(RTLD_NEXT, "unlink");
    checkpoint(path, "clear");
    return next(path);
}

int fsync(int fd) {
    int (*next)(int) = dlsym(RTLD_NEXT, "fsync");
    char link[64], path[4096];
    snprintf(link, sizeof(link), "/proc/self/fd/%d", fd);
    ssize_t n = readlink(link, path, sizeof(path)-1);
    if (n > 0) {
        path[n] = 0;
        char *tmp = strstr(path, "/.mess-write-");
        if (tmp) {
            *tmp = 0;
            if (fault(path, "full")) {
                errno = ENOSPC;
                return -1;
            }
        }
    }
    return next(fd);
}
