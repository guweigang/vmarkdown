#include <stdint.h>
#include <sys/stat.h>

static int vmd_semantic_file_stamp(const char *path, uint64_t *stamp) {
    struct stat info;
    if (stat(path, &info) != 0) {
        return -1;
    }
    stamp[0] = info.st_dev;
    stamp[1] = info.st_ino;
    stamp[2] = info.st_size;
    stamp[3] = info.st_mtimespec.tv_sec;
    stamp[4] = info.st_mtimespec.tv_nsec;
    stamp[5] = info.st_ctimespec.tv_sec;
    stamp[6] = info.st_ctimespec.tv_nsec;
    return 0;
}

#include <errno.h>
#include <poll.h>
#include <unistd.h>

static int vmd_wait_index_pipe(int output, int errors) {
    struct pollfd pipes[2] = {{output, POLLIN, 0}, {errors, POLLIN, 0}};
    int ready;
    do {
        ready = poll(pipes, 2, 200);
    } while (ready < 0 && errno == EINTR);
    if (ready < 0) return -1;

    int result = 0;
    for (int i = 0; i < 2; i++) {
        if (pipes[i].revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL)) {
            result |= 1 << i;
        }
    }
    return result;
}


static int vmd_read_index_pipe(int fd, uint8_t *buffer, int length) {
    ssize_t count;
    do {
        count = read(fd, buffer, (size_t)length);
    } while (count < 0 && errno == EINTR);
    return (int)count;
}
