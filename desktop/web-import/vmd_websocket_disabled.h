// Keep the optional vjsx server and WebSocket entry points closed in this build.
static inline int vjsx_ws_pair(int *fds) { return -1; }
static inline void vjsx_ws_signal(int fd) {}
static inline void vjsx_ws_drain(int fd) {}
static inline int vjsx_ws_close(int fd) { return -1; }
static inline void vjsx_ws_nonblock(int fd) {}
static inline int vjsx_ws_wait(int fd, int wake, int writing, int timeout) { return -1; }
static inline int vjsx_ws_plain_io(int fd, void *buffer, int length, int writing) { return -1; }

#define SSL_pending(ssl) 0
