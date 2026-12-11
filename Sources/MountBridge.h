#ifndef FOLDERSYNC_MOUNT_BRIDGE_H
#define FOLDERSYNC_MOUNT_BRIDGE_H
#include <sys/mount.h>
#include <errno.h>
// Return errno directly so Swift cannot accidentally read a stale value.
static inline int foldersync_mount_info(const char *path, struct statfs *info) {
    if (statfs(path, info) == 0) return 0;
    return errno;
}
#endif
