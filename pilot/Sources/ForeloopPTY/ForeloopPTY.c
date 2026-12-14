#include "ForeloopPTY.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

static void resized(int sig) { (void)sig; }

static int write_all(int fd, const char *bytes, size_t count) {
    while (count > 0) {
        ssize_t written = write(fd, bytes, count);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) return -1;
        bytes += written;
        count -= (size_t)written;
    }
    return 0;
}

// The foreground application retains a real controlling PTY, shell job control and the outer window size.
// This helper copies output only to the in-memory FIFO prepared by the app. Input goes only to the shell.
int foreloop_capture_shell(int argc, char **argv) {
    if (argc < 4 || argv[3][0] != '/' || !isatty(STDIN_FILENO) || !isatty(STDOUT_FILENO)) return 64;
    int fifo = open(argv[2], O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    struct stat info;
    if (fifo < 0 || fstat(fifo, &info) || !S_ISFIFO(info.st_mode) ||
        info.st_uid != getuid() || (info.st_mode & 0077) || fcntl(fifo, F_SETFL, 0)) {
        if (fifo >= 0) close(fifo);
        unsetenv("FORELOOP_CARD_NONCE");
        execv(argv[3], argv + 3);
        return 126;
    }
    struct termios original;
    struct winsize size = {0};
    if (tcgetattr(STDIN_FILENO, &original) || ioctl(STDIN_FILENO, TIOCGWINSZ, &size)) {
        close(fifo);
        return 74;
    }
    int master;
    pid_t child = forkpty(&master, NULL, &original, &size);
    if (child < 0) { close(fifo); return 71; }
    if (child == 0) {
        close(fifo);
        execv(argv[3], argv + 3);
        _exit(126);
    }

    signal(SIGPIPE, SIG_IGN);
    struct sigaction change = {0};
    change.sa_handler = resized;
    sigaction(SIGWINCH, &change, NULL);
    struct termios raw = original;
    cfmakeraw(&raw);
    int failed = tcsetattr(STDIN_FILENO, TCSANOW, &raw) != 0 ||
        fcntl(master, F_SETFL, O_NONBLOCK) != 0;
    char input[8192], output[16384];
    size_t queued = 0, sent = 0;

    while (!failed) {
        struct winsize current;
        if (!ioctl(STDIN_FILENO, TIOCGWINSZ, &current) && memcmp(&size, &current, sizeof(size)) != 0) {
            if (!ioctl(master, TIOCSWINSZ, &current)) size = current;
        }
        struct pollfd fds[2] = {
            {STDIN_FILENO, queued ? 0 : POLLIN, 0},
            {master, POLLIN | (queued ? POLLOUT : 0), 0}
        };
        // The finite fallback also observes a resize that arrived between the ioctl and poll.
        int ready = poll(fds, 2, 1000);
        if (ready < 0 && errno == EINTR) continue;
        if (ready < 0) { failed = 1; break; }
        if (fds[1].revents & (POLLIN | POLLHUP | POLLERR)) {
            ssize_t count = read(master, output, sizeof(output));
            if (count > 0) {
                if (write_all(STDOUT_FILENO, output, (size_t)count)) { failed = 1; break; }
                if (fifo >= 0 && write_all(fifo, output, (size_t)count)) { close(fifo); fifo = -1; }
            } else if (count == 0 || (errno != EAGAIN && errno != EINTR)) { break; }
        }
        if (queued && (fds[1].revents & POLLOUT)) {
            ssize_t count = write(master, input + sent, queued);
            if (count > 0) { sent += (size_t)count; queued -= (size_t)count; }
            else if (count < 0 && errno != EAGAIN && errno != EINTR) { failed = 1; break; }
        }
        if (!queued && (fds[0].revents & (POLLIN | POLLHUP | POLLERR))) {
            ssize_t count = read(STDIN_FILENO, input, sizeof(input));
            if (count < 0 && errno == EINTR) continue;
            if (count <= 0) break;
            queued = (size_t)count;
            sent = 0;
        }
    }
    tcsetattr(STDIN_FILENO, TCSANOW, &original);
    close(master);
    if (fifo >= 0) close(fifo);
    int status = 0;
    while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR) return 74;
    }
    if (failed) return 74;
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}
