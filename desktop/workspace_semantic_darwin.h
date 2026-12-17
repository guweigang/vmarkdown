#include <stdint.h>
#include <sys/stat.h>

static int vmd_semantic_model_stamp(const char *path, uint64_t *stamp) {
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
