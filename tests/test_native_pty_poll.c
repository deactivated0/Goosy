/*
 * Goosy — Native C Bridge Unit Tests (POSIX PTY + epoll/signalfd + URL validation)
 */

#define _GNU_SOURCE
#define _POSIX_C_SOURCE 200809L

#include "goosy_native.h"

#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/epoll.h>
#include <unistd.h>

static char   g_aux_buf[512];
static size_t g_aux_len = 0;
static int    g_aux_eof = 0;

static void test_aux_handler(int32_t fd, uint32_t events) {
    (void)events;
    for (;;) {
        ssize_t n = read(fd, g_aux_buf + g_aux_len, sizeof(g_aux_buf) - 1 - g_aux_len);
        if (n > 0) {
            g_aux_len += (size_t)n;
        } else if (n == 0) {
            g_aux_eof = 1;
            goosy_poll_unwatch_fd(fd);
            break;
        } else if (errno == EAGAIN || errno == EWOULDBLOCK) {
            break;
        } else {
            g_aux_eof = 1;
            goosy_poll_unwatch_fd(fd);
            break;
        }
    }
}

static goosy_const_bytes_t cstr(const char *s) {
    goosy_const_bytes_t b = { (const uint8_t *)s, (int64_t)strlen(s) };
    return b;
}

int main(void) {
    printf("[test_native] 1. Testing URL scheme validation (security)...\n");
    assert(goosy_validate_url(cstr("https://aardappel.github.io/goose/")) == 1);
    assert(goosy_validate_url(cstr("http://example.com/test")) == 1);
    assert(goosy_validate_url(cstr("file:///home/pc/docs/plan.md#L10-L20")) == 1);
    assert(goosy_validate_url(cstr("HTTPS://EXAMPLE.COM/UPPER")) == 1);
    assert(goosy_validate_url(cstr("javascript:alert(1)")) == 0);
    assert(goosy_validate_url(cstr("https://evil.com/a;rm -rf /")) == 0);
    assert(goosy_validate_url(cstr("short")) == 0);

    char long_url[2600];
    memcpy(long_url, "https://example.com/?q=", 23);
    memset(long_url + 23, 'x', 2500);
    long_url[2523] = '\0';
    assert(goosy_validate_url(cstr(long_url)) == 1);

    printf("[test_native] 2. Testing invalid PTY dimension rejection...\n");
    assert(goosy_pty_spawn(cstr("/bin/sh"), cstr("xterm-256color"), 0, 24, 0, 0) < 0);
    assert(goosy_pty_spawn(cstr("/bin/sh"), cstr("xterm-256color"), 80, -5, 0, 0) < 0);
    assert(goosy_pty_spawn(cstr("/bin/sh"), cstr("xterm-256color"), 9999, 24, 0, 0) < 0);

    printf("[test_native] 3. Spawning real POSIX PTY with /bin/sh...\n");
    assert(goosy_pty_spawn(cstr("/bin/sh"), cstr("xterm-256color"), 80, 24, 640, 384) == 0);
    int32_t pfd = goosy_pty_fd();
    assert(pfd >= 0);
    assert(goosy_pty_child_pid() > 0);

    printf("[test_native] 4. Initializing epoll + signalfd & testing TIOCSWINSZ...\n");
    assert(goosy_poll_init(-1, pfd) == 0);
    assert(goosy_pty_resize(120, 40, 960, 640) == 0);

    printf("[test_native] 5. Executing command over PTY via epoll...\n");
    const char *cmd = "echo GOOSY_PTY_OK:$TERM:$COLORTERM; stty size; exit 0\n";
    assert(goosy_pty_write(cstr(cmd)) == (int64_t)strlen(cmd));

    uint8_t acc[4096];
    size_t acc_len = 0;
    uint8_t tmp[512];
    int64_t start_ns = goosy_time_monotonic_ns();
    bool exited = false;

    for (int iter = 0; iter < 50 && !exited; iter++) {
        int32_t mask = goosy_poll_wait(200);
        assert(mask != GOOSY_POLL_ERR);
        if (mask & GOOSY_POLL_PTY) {
            for (;;) {
                goosy_bytes_t buf = { tmp, (int64_t)sizeof(tmp) };
                int64_t rn = goosy_pty_read(buf);
                if (rn > 0) {
                    size_t copy = (size_t)rn;
                    if (acc_len + copy >= sizeof(acc)) copy = sizeof(acc) - 1 - acc_len;
                    memcpy(acc + acc_len, tmp, copy);
                    acc_len += copy;
                } else if (rn == 0) {
                    exited = true;
                    break;
                } else {
                    break;
                }
            }
        }
        if (mask & (GOOSY_POLL_SIGNAL | GOOSY_POLL_PTY_HUP)) {
            if (goosy_pty_check_child() == 1) exited = true;
        }
    }

    acc[acc_len] = '\0';
    int64_t elapsed_ms = (goosy_time_monotonic_ns() - start_ns) / 1000000LL;
    printf("[test_native] PTY round-trip completed in %lld ms\n", (long long)elapsed_ms);

    assert(strstr((const char *)acc, "GOOSY_PTY_OK:xterm-256color:truecolor") != NULL);
    assert(strstr((const char *)acc, "40 120") != NULL);

    for (int i = 0; i < 20 && goosy_pty_check_child() == 0; i++) usleep(5000);
    assert(goosy_pty_check_child() == 1);
    assert(goosy_pty_exit_code() == 0);

    printf("[test_native] 6. Testing non-blocking epoll aux fd watch (async clipboard pipe)...\n");
    int clip_pipe[2];
    assert(pipe2(clip_pipe, O_CLOEXEC | O_NONBLOCK) == 0);
    g_aux_len = 0;
    g_aux_eof = 0;
    goosy_poll_set_aux_handler(test_aux_handler);
    assert(goosy_poll_watch_fd(clip_pipe[0], EPOLLIN | EPOLLRDHUP | EPOLLHUP) == 0);

    /* Unwritten pipe must NOT block event loop: returns TIMEOUT promptly */
    int64_t t0 = goosy_time_monotonic_ns();
    int32_t m0 = goosy_poll_wait(10);
    int64_t dt_ms = (goosy_time_monotonic_ns() - t0) / 1000000LL;
    assert(m0 == GOOSY_POLL_TIMEOUT || (m0 & GOOSY_POLL_AUX) == 0);
    assert(dt_ms < 100);

    /* Writing URL & closing triggers immediate GOOSY_POLL_AUX wakeup */
    const char *url = "https://example.com/freebuff?ok=1";
    assert(write(clip_pipe[1], url, strlen(url)) == (ssize_t)strlen(url));
    close(clip_pipe[1]);

    for (int iter = 0; iter < 10 && !g_aux_eof; iter++) {
        int32_t m1 = goosy_poll_wait(100);
        assert(m1 != GOOSY_POLL_ERR);
    }
    assert(g_aux_eof == 1);
    g_aux_buf[g_aux_len] = '\0';
    assert(strcmp(g_aux_buf, url) == 0);
    close(clip_pipe[0]);
    goosy_poll_set_aux_handler(NULL);

    goosy_poll_close();
    goosy_pty_close();
    printf("[test_native] ALL NATIVE PTY + EPOLL + URL SECURITY TESTS PASSED.\n");
    return 0;
}
