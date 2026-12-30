// Runs inside a macOS machine as root, where nothing else of Stoker does. It answers the scripts that the Mac sends over
// a virtual socket, and carries every connection to its proxy out through another, because the machine has no network.
#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <sys/vsock.h>
#include <unistd.h>

enum { ASK = 1024, OUT = 1025, PROXY = 3128 };

struct ends { int from, to; };

static void *pump(void *given) {
    struct ends e = *(struct ends *)given;
    free(given);
    char some[65536];
    ssize_t n;
    while ((n = read(e.from, some, sizeof some)) > 0)
        for (ssize_t at = 0; at < n;) {
            ssize_t sent = write(e.to, some + at, n - at);
            if (sent <= 0) goto done;
            at += sent;
        }
done:
    shutdown(e.to, SHUT_WR);
    return NULL;
}

static struct ends *ends(int from, int to) {
    struct ends *e = malloc(sizeof *e);
    *e = (struct ends){from, to};
    return e;
}

static void *carry(void *given) {
    int near = (int)(long)given, far = socket(AF_VSOCK, SOCK_STREAM, 0);
    struct sockaddr_vm mac = {.svm_len = sizeof mac, .svm_family = AF_VSOCK, .svm_port = OUT, .svm_cid = VMADDR_CID_HOST};
    if (connect(far, (struct sockaddr *)&mac, sizeof mac) == 0) {
        pthread_t back;
        if (pthread_create(&back, NULL, pump, ends(far, near)) == 0) {
            pump(ends(near, far));
            pthread_join(back, NULL);
        }
    }
    close(near);
    close(far);
    return NULL;
}

/// The proxy that macOS and the job are told to use. It only passes on what is said: the Mac decides what may be reached.
static void *proxy(void *nothing) {
    int door = socket(AF_INET, SOCK_STREAM, 0), on = 1;
    setsockopt(door, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
    struct sockaddr_in here = {.sin_len = sizeof here, .sin_family = AF_INET, .sin_port = htons(PROXY), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    if (bind(door, (struct sockaddr *)&here, sizeof here) != 0 || listen(door, 128) != 0) { perror("proxy"); exit(1); }
    for (;;) {
        int near = accept(door, NULL, NULL);
        pthread_t one;
        if (near >= 0 && pthread_create(&one, NULL, carry, (void *)(long)near) == 0) pthread_detach(one); else close(near);
    }
    return nothing;
}

/// Each connection sends two lines in base64: a script and its standard input. The Linux machines answer in the same way.
static const char ANSWER[] =
    "IFS= read -r ask; IFS= read -r input\n"
    "base64 -d <<< \"$input\" | bash -c \"$(base64 -d <<< \"$ask\")\" 2>&1\n"
    "printf '\\nexit %s\\n' \"${PIPESTATUS[1]}\"";

int stoker_guest(void) {
    signal(SIGPIPE, SIG_IGN);
    signal(SIGCHLD, SIG_IGN);
    pthread_t one;
    pthread_create(&one, NULL, proxy, NULL);
    int door = socket(AF_VSOCK, SOCK_STREAM, 0);
    struct sockaddr_vm here = {.svm_len = sizeof here, .svm_family = AF_VSOCK, .svm_port = ASK, .svm_cid = VMADDR_CID_ANY};
    if (bind(door, (struct sockaddr *)&here, sizeof here) != 0 || listen(door, 16) != 0) { perror("door"); return 1; }
    for (;;) {
        int near = accept(door, NULL, NULL);
        if (near < 0) continue;
        if (fork() == 0) {
            signal(SIGCHLD, SIG_DFL);
            signal(SIGPIPE, SIG_DFL);
            dup2(near, 0);
            dup2(near, 1);
            for (int i = 3; i < 256; i++) close(i);
            execl("/bin/bash", "bash", "-c", ANSWER, NULL);
            _exit(1);
        }
        close(near);
    }
}
