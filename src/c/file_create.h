#pragma once
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#ifdef _WIN32
#include <io.h>
#include <sys/stat.h>
static int vmd_write_new(const wchar_t *path, const unsigned char *data, size_t len) {
    int fd = _wopen(path, _O_WRONLY | _O_CREAT | _O_EXCL | _O_BINARY, _S_IREAD | _S_IWRITE);
#else
#include <unistd.h>
#include <sys/file.h>
static int vmd_lock_save(int fd) {
    return flock(fd, LOCK_EX | LOCK_NB);
}
static int vmd_write_new(const char *path, const unsigned char *data, size_t len) {
    int fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
#endif
    if (fd < 0) return errno;
    int error = 0;
    while (len > 0) {
#ifdef _WIN32
        int n = _write(fd, data, len > 1048576 ? 1048576 : (unsigned)len);
#else
        ssize_t n = write(fd, data, len);
#endif
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { error = n < 0 ? errno : EIO; break; }
        data += n;
        len -= n;
    }
#ifdef _WIN32
    if (_close(fd) && !error) error = errno;
    if (error) _wunlink(path);
#else
    if (close(fd) && !error) error = errno;
    if (error) unlink(path);
#endif
    return error;
}
