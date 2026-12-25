// Simulator only. Restrict this self-test process, never the CI host or the
// device. Fail closed before main if the runner cannot enforce the policy.
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <arpa/inet.h>
#include <dlfcn.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include "SafetyNet.h"

static int blockedLoopback(void) {
    // A refused connection would be inconclusive. Require a policy denial.
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return 0;
    struct sockaddr_in addr = { .sin_len = sizeof addr, .sin_family = AF_INET,
                                .sin_addr.s_addr = htonl(INADDR_LOOPBACK), .sin_port = htons(1) };
    int result = connect(fd, (const struct sockaddr *)&addr, sizeof addr);
    int error = errno;
    close(fd);
    return result < 0 && (error == EPERM || error == EACCES);
}

__attribute__((constructor)) static void ccTestOffline(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_SELFTEST")) return;
    int fixture = getenv("CC_TEST_HOST") && !strcmp(getenv("CC_SELFTEST"), "push");
    if (!fixture && !getenv("CC_SIM_OFFLINE")) return;
    int (*restrictProcess)(const char *, unsigned, char **) = dlsym(RTLD_DEFAULT, "sandbox_init");
    char *error = NULL;
    const char *policy = "(version 1) (allow default) (deny network-outbound)";
    errno = 0;
    int result = restrictProcess ? restrictProcess(policy, 0, &error) : -1;
    int code = errno;
    if (result && fixture)
        gptc_log("offline: status=%d errno=%d detail=%.180s", result, code, error ?: "(none)");
    if (error) {
        void (*releaseError)(char *) = dlsym(RTLD_DEFAULT, "sandbox_free_error");
        if (releaseError) releaseError(error);
    }
    int blocked = !result && blockedLoopback();
    gptc_log("offline: available=%d applied=%d outboundDenied=%d", !!restrictProcess, !result, blocked);
    // The isolated fixture contains no application. It can report support
    // even on a simulator that doesn't expose the macOS sandbox API.
    if (!fixture && !blocked) _exit(78);
}
#endif
