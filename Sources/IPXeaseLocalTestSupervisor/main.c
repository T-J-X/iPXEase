/* App-owned, unprivileged Local Test Boot process supervisor.
 * The authenticated helper must durably register the READY gate before EXECUTE.
 * This binary never starts PXE, opens source media, gains privilege or daemonizes.
 */
#include "IPXeaseLocalTestSupervisorCore.h"
#include <CommonCrypto/CommonDigest.h>
#include <Security/Security.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <libproc.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/proc_info.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum { GATE_CONTROL_FD = 3, GATE_EXEC_REPORT_FD = 4, OWNER_CHECK_INTERVAL_MS = 200 };
typedef struct {
    bool gate_mode;
    ipx_guardian_process_identity owner, guardian;
    const char *nonce, *provider_sha256, *provider_cdhash;
    unsigned int gate_timeout_seconds, maximum_runtime_seconds;
    char **provider_argv;
} launch_options;
typedef struct { unsigned char marker; int error_number; } gate_exec_failure;
static volatile sig_atomic_t stop_signal = 0;
static void signal_stop(int value) { stop_signal = value; }

static uint64_t monotonic_milliseconds(void) {
    struct timespec value;
    if (clock_gettime(CLOCK_MONOTONIC, &value) != 0) _exit(70);
    return (uint64_t)value.tv_sec * 1000 + (uint64_t)value.tv_nsec / 1000000;
}

static bool read_identity(pid_t pid, ipx_guardian_process_identity *result) {
    struct proc_bsdinfo info = { 0 };
    if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, (int)sizeof(info)) != sizeof(info) ||
        info.pbi_pid != (uint32_t)pid || info.pbi_uid != info.pbi_ruid ||
        info.pbi_uid != getuid() || info.pbi_uid == 0) return false;
    *result = (ipx_guardian_process_identity) {
        .pid = pid, .parent_pid = (int32_t)info.pbi_ppid, .effective_uid = info.pbi_uid,
        .birth_seconds = info.pbi_start_tvsec, .birth_microseconds = info.pbi_start_tvusec
    };
    return result->birth_seconds > 0 && result->birth_microseconds < 1000000;
}

/* The GUI's parent may exit without replacing the GUI. The supervisor and gate
 * themselves must retain the exact observed parent chain. */
static bool owner_alive(const launch_options *options) {
    ipx_guardian_process_identity observed;
    if (!read_identity(options->owner.pid, &observed)) return false;
    observed.parent_pid = options->owner.parent_pid;
    return ipx_guardian_identity_equal(options->owner, observed);
}
static bool parents_alive(const launch_options *options) {
    if (stop_signal || !owner_alive(options)) return false;
    if (!options->gate_mode) return getppid() == options->owner.pid;
    ipx_guardian_process_identity observed;
    return getppid() == options->guardian.pid && read_identity(options->guardian.pid, &observed) &&
        ipx_guardian_identity_equal(options->guardian, observed) && observed.parent_pid == options->owner.pid;
}

static bool parse_integer(const char *text, uint64_t minimum, uint64_t maximum, uint64_t *value) {
    if (!text || !*text) return false;
    for (const char *cursor = text; *cursor; ++cursor) if (*cursor < '0' || *cursor > '9') return false;
    errno = 0;
    char *end = NULL;
    unsigned long long parsed = strtoull(text, &end, 10);
    if (errno || !end || *end || parsed < minimum || parsed > maximum) return false;
    *value = (uint64_t)parsed;
    return true;
}
static bool provider_arguments_safe(char **arguments) {
    bool paused = false, parent_exit = false;
    size_t bytes = 0;
    for (size_t index = 0; arguments[index]; ++index) {
        if (index >= 256 || strlen(arguments[index]) > PATH_MAX * 2) return false;
        bytes += strlen(arguments[index]) + 1;
        if (bytes > 65536) return false;
        if (index == 0) continue;
        const char *value = arguments[index];
        if (strcmp(value, "-S") == 0) paused = true;
        if (strcmp(value, "-run-with") == 0) {
            if (!arguments[index + 1] || strcmp(arguments[index + 1], "exit-with-parent=on") != 0 || parent_exit) return false;
            parent_exit = true;
        }
        if (strncmp(value, "-daemonize", 10) == 0 || strncmp(value, "--daemonize", 11) == 0 ||
            strncmp(value, "-runas", 6) == 0 || strncmp(value, "-chroot", 7) == 0 ||
            strncmp(value, "-readconfig", 11) == 0 || strncmp(value, "-writeconfig", 12) == 0 ||
            strncmp(value, "-run-with=", 10) == 0 || strncmp(value, "--run-with", 10) == 0) return false;
    }
    return paused && parent_exit;
}

static bool parse_options(int argc, char **argv, launch_options *options) {
    memset(options, 0, sizeof(*options));
    options->gate_timeout_seconds = 30;
    options->maximum_runtime_seconds = 14400;
    if (argc < 2 || (strcmp(argv[1], "--guardian") != 0 && strcmp(argv[1], "--gate") != 0)) return false;
    options->gate_mode = strcmp(argv[1], "--gate") == 0;
    unsigned int seen = 0;
    for (int index = 2; index < argc; ++index) {
        if (strcmp(argv[index], "--") == 0) {
            if (index + 1 >= argc) return false;
            options->provider_argv = &argv[index + 1];
            break;
        }
        if (index + 1 >= argc) return false;
        const char *key = argv[index++], *value = argv[index];
        uint64_t number = 0;
        unsigned int bit = 0;
        if (strcmp(key, "--owner-pid") == 0) {
            bit = 1u << 0; if (!parse_integer(value, 2, INT32_MAX, &number)) return false; options->owner.pid = (int32_t)number;
        } else if (strcmp(key, "--owner-start-seconds") == 0) {
            bit = 1u << 1; if (!parse_integer(value, 1, UINT64_MAX, &number)) return false; options->owner.birth_seconds = number;
        } else if (strcmp(key, "--owner-start-microseconds") == 0) {
            bit = 1u << 2; if (!parse_integer(value, 0, 999999, &number)) return false; options->owner.birth_microseconds = number;
        } else if (strcmp(key, "--nonce") == 0) {
            bit = 1u << 3; if (!ipx_guardian_nonce_valid(value)) return false; options->nonce = value;
        } else if (strcmp(key, "--provider-sha256") == 0) {
            bit = 1u << 4; if (!ipx_guardian_digest_valid(value, 32, 32)) return false; options->provider_sha256 = value;
        } else if (strcmp(key, "--provider-cdhash") == 0) {
            bit = 1u << 5;
            if (!ipx_guardian_digest_valid(value, 20, 32) || (strlen(value) != 40 && strlen(value) != 64)) return false;
            options->provider_cdhash = value;
        } else if (strcmp(key, "--gate-timeout-seconds") == 0) {
            bit = 1u << 6; if (!parse_integer(value, 1, 30, &number)) return false; options->gate_timeout_seconds = (unsigned int)number;
        } else if (strcmp(key, "--maximum-runtime-seconds") == 0) {
            bit = 1u << 7; if (!parse_integer(value, 5, 14400, &number)) return false; options->maximum_runtime_seconds = (unsigned int)number;
        } else if (options->gate_mode && strcmp(key, "--guardian-pid") == 0) {
            bit = 1u << 8; if (!parse_integer(value, 2, INT32_MAX, &number)) return false; options->guardian.pid = (int32_t)number;
        } else if (options->gate_mode && strcmp(key, "--guardian-start-seconds") == 0) {
            bit = 1u << 9; if (!parse_integer(value, 1, UINT64_MAX, &number)) return false; options->guardian.birth_seconds = number;
        } else if (options->gate_mode && strcmp(key, "--guardian-start-microseconds") == 0) {
            bit = 1u << 10; if (!parse_integer(value, 0, 999999, &number)) return false; options->guardian.birth_microseconds = number;
        } else return false;
        if (seen & bit) return false;
        seen |= bit;
    }
    unsigned int required = options->gate_mode ? 0x73fu : 0x3fu;
    if ((seen & required) != required || !options->provider_argv || options->provider_argv[0][0] != '/' ||
        !provider_arguments_safe(options->provider_argv)) return false;
    char canonical[PATH_MAX];
    if (!realpath(options->provider_argv[0], canonical) || strcmp(canonical, options->provider_argv[0]) != 0) return false;
    ipx_guardian_process_identity observed;
    if (!read_identity(options->owner.pid, &observed) || observed.birth_seconds != options->owner.birth_seconds ||
        observed.birth_microseconds != options->owner.birth_microseconds) return false;
    options->owner.parent_pid = observed.parent_pid;
    options->owner.effective_uid = observed.effective_uid;
    if (options->gate_mode) {
        if (!read_identity(options->guardian.pid, &observed) || observed.birth_seconds != options->guardian.birth_seconds ||
            observed.birth_microseconds != options->guardian.birth_microseconds) return false;
        options->guardian.parent_pid = options->owner.pid;
        options->guardian.effective_uid = getuid();
    }
    return parents_alive(options);
}

static bool write_bounded(int descriptor, const void *bytes, size_t count, unsigned int timeout_ms) {
    uint64_t deadline = monotonic_milliseconds() + timeout_ms;
    size_t offset = 0;
    while (offset < count) {
        if (monotonic_milliseconds() >= deadline) return false;
        ssize_t written = write(descriptor, (const unsigned char *)bytes + offset, count - offset);
        if (written > 0) { offset += (size_t)written; continue; }
        if (written < 0 && errno == EINTR) continue;
        if (written < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            if (monotonic_milliseconds() >= deadline) return false;
            struct pollfd entry = { .fd = descriptor, .events = POLLOUT };
            if (poll(&entry, 1, 50) < 0 && errno != EINTR) return false;
            continue;
        }
        return false;
    }
    return true;
}
static bool report(const char *format, ...) {
    char line[IPX_GUARDIAN_MAXIMUM_LINE];
    va_list arguments;
    va_start(arguments, format);
    int count = vsnprintf(line, sizeof(line), format, arguments);
    va_end(arguments);
    if (count <= 0 || (size_t)count >= sizeof(line)) return false;
    return write_bounded(STDOUT_FILENO, line, (size_t)count, 1000);
}
static void failure(const launch_options *options, const char *phase, int error_number) {
    (void)report("FAIL\t1\t%s\t%s\t%d\n", options->nonce ? options->nonce : "00000000-0000-0000-0000-000000000000",
                 phase, error_number > 0 ? error_number : EINVAL);
}
static bool nonblocking(int descriptor) {
    int flags = fcntl(descriptor, F_GETFL);
    return flags >= 0 && fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) >= 0;
}
static bool cloexec(int descriptor) {
    int flags = fcntl(descriptor, F_GETFD);
    return flags >= 0 && fcntl(descriptor, F_SETFD, flags | FD_CLOEXEC) >= 0;
}
static void close_unlisted_descriptors(int first) {
    /* Enumerate actual descriptors: an inherited descriptor can exceed a
     * subsequently lowered RLIMIT_NOFILE. This process has not created threads,
     * so nothing can add descriptors between this list and the close pass.
     * CLOEXEC_DEFAULT independently limits the gate's spawn inheritance. */
    int required = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, NULL, 0);
    if (required <= 0 || required > 1024 * 1024 - 64 * sizeof(struct proc_fdinfo)) _exit(70);
    size_t capacity = (size_t)required + 64 * sizeof(struct proc_fdinfo);
    struct proc_fdinfo *descriptors = calloc(1, capacity);
    if (!descriptors) _exit(70);
    int count = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, descriptors, (int)capacity);
    if (count <= 0 || (size_t)count >= capacity || count % sizeof(struct proc_fdinfo) != 0) { free(descriptors); _exit(70); }
    size_t entries = (size_t)count / sizeof(struct proc_fdinfo);
    for (size_t index = 0; index < entries; ++index) {
        if (descriptors[index].proc_fd >= first) close(descriptors[index].proc_fd);
    }
    free(descriptors);
}
static bool digest_matches(const unsigned char *bytes, size_t count, const char *expected) {
    if (strlen(expected) != count * 2) return false;
    const char *hex = "0123456789abcdef";
    for (size_t index = 0; index < count; ++index) {
        char upper = expected[index * 2], lower = expected[index * 2 + 1];
        if (upper >= 'A' && upper <= 'F') upper += 'a' - 'A';
        if (lower >= 'A' && lower <= 'F') lower += 'a' - 'A';
        if (upper != hex[bytes[index] >> 4] || lower != hex[bytes[index] & 15]) return false;
    }
    return true;
}
static bool gate_still_authorized(const launch_options *options, uint64_t deadline) {
    if (!parents_alive(options) || monotonic_milliseconds() >= deadline) return false;
    struct pollfd entry = { .fd = GATE_CONTROL_FD, .events = POLLIN };
    int result = poll(&entry, 1, 0);
    /* Once Execute is consumed, more data or HUP revokes admission. */
    return result >= 0 && !(entry.revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL));
}
static int verified_provider(const launch_options *options, uint64_t deadline, struct stat *receipt) {
    int descriptor = open(options->provider_argv[0], O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (descriptor < 0) return -1;
    struct stat before, after, path;
    if (fstat(descriptor, &before) != 0) goto failed;
    if (!S_ISREG(before.st_mode) || before.st_size <= 0 || before.st_size > 512ll * 1024 * 1024 ||
        !(before.st_mode & 0111) || before.st_nlink != 1 || (before.st_mode & (S_ISUID | S_ISGID))) { errno = EINVAL; goto failed; }
    char opened_path[PATH_MAX];
    if (fcntl(descriptor, F_GETPATH, opened_path) != 0 || strcmp(opened_path, options->provider_argv[0]) != 0) goto failed;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH], buffer[65536];
    CC_SHA256_CTX context;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (!CC_SHA256_Init(&context)) goto failed;
    for (;;) {
        if (!gate_still_authorized(options, deadline)) { errno = ECANCELED; goto failed; }
        ssize_t count = read(descriptor, buffer, sizeof(buffer));
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) goto failed;
        if (count == 0) break;
        if (!CC_SHA256_Update(&context, buffer, (CC_LONG)count)) goto failed;
    }
    if (!CC_SHA256_Final(digest, &context)) goto failed;
#pragma clang diagnostic pop
    if (!digest_matches(digest, sizeof(digest), options->provider_sha256)) { errno = EAUTH; goto failed; }
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault,
        (const UInt8 *)options->provider_argv[0], (CFIndex)strlen(options->provider_argv[0]), false);
    SecStaticCodeRef code = NULL;
    CFDictionaryRef signing = NULL;
    bool signed_ok = false;
    if (url && SecStaticCodeCreateWithPath(url, kSecCSDefaultFlags, &code) == errSecSuccess &&
        SecStaticCodeCheckValidity(code, kSecCSStrictValidate, NULL) == errSecSuccess &&
        SecCodeCopySigningInformation(code, kSecCSSigningInformation, &signing) == errSecSuccess) {
        CFTypeRef hash = CFDictionaryGetValue(signing, kSecCodeInfoUnique);
        if (hash && CFGetTypeID(hash) == CFDataGetTypeID()) {
            CFDataRef data = (CFDataRef)hash;
            signed_ok = digest_matches(CFDataGetBytePtr(data), (size_t)CFDataGetLength(data), options->provider_cdhash);
        }
    }
    if (signing) CFRelease(signing);
    if (code) CFRelease(code);
    if (url) CFRelease(url);
    if (!signed_ok) { errno = EAUTH; goto failed; }
    if (!gate_still_authorized(options, deadline) || fstat(descriptor, &after) != 0 ||
        lstat(options->provider_argv[0], &path) != 0 || !ipx_guardian_file_identity_equal(&before, &after) || !ipx_guardian_file_identity_equal(&before, &path)) goto failed;
    *receipt = before;
    return descriptor;
failed:
    { int saved = errno ? errno : EAUTH; close(descriptor); errno = saved; return -1; }
}
static void gate_exec_error(int value) {
    gate_exec_failure result;
    memset(&result, 0, sizeof(result));
    result.marker = 'E'; result.error_number = value > 0 ? value : EINVAL;
    (void)write_bounded(GATE_EXEC_REPORT_FD, &result, sizeof(result), 250);
}

static ipx_guardian_command read_commands(int descriptor, ipx_guardian_line *line, const char *nonce, bool *open) {
    ipx_guardian_command command = IPX_GUARDIAN_COMMAND_NONE;
    unsigned char bytes[1024];
    for (unsigned int pass = 0; pass < 4; ++pass) {
        ssize_t count = read(descriptor, bytes, sizeof(bytes));
        if (count == 0) { *open = false; break; }
        if (count < 0) { if (errno != EAGAIN && errno != EINTR) *open = false; break; }
        for (ssize_t index = 0; index < count; ++index) {
            int complete = ipx_guardian_line_append(line, bytes[index]);
            if (complete < 0) command = IPX_GUARDIAN_COMMAND_INVALID;
            if (complete == 1) {
                command = ipx_guardian_merge_command(command, ipx_guardian_parse_command(line->bytes, line->count, nonce));
                ipx_guardian_line_reset(line);
            }
        }
    }
    return command;
}
static int gate_main(const launch_options *options) {
    close_unlisted_descriptors(5);
    if (!nonblocking(GATE_CONTROL_FD) || !nonblocking(GATE_EXEC_REPORT_FD) || !cloexec(GATE_EXEC_REPORT_FD)) return 70;
    uint64_t deadline = monotonic_milliseconds() + (uint64_t)options->gate_timeout_seconds * 1000;
    ipx_guardian_admission admission = { .gate_deadline_milliseconds = deadline, .hard_deadline_milliseconds = deadline };
    ipx_guardian_line line = { 0 };
    while (!admission.stopping) {
        bool open = true;
        ipx_guardian_command command = read_commands(GATE_CONTROL_FD, &line, options->nonce, &open);
        if (ipx_guardian_admit(&admission, command, parents_alive(options), open, monotonic_milliseconds())) {
            struct stat receipt, final_path;
            int provider = verified_provider(options, deadline, &receipt);
            if (provider < 0) { gate_exec_error(errno); return 71; }
            /* Darwin has no public fexecve. The helper independently checks the
             * loaded PID's CDHash before admitting packets or QMP cont. */
            if (!gate_still_authorized(options, deadline) || lstat(options->provider_argv[0], &final_path) != 0 ||
                !ipx_guardian_file_identity_equal(&receipt, &final_path)) { close(provider); gate_exec_error(EAUTH); return 71; }
            close(provider); close(GATE_CONTROL_FD);
            umask(0077);
            char *const environment[] = { "PATH=/usr/bin:/bin", "LANG=C", "LC_ALL=C", NULL };
            execve(options->provider_argv[0], options->provider_argv, environment);
            gate_exec_error(errno);
            return 72;
        }
        if (!admission.stopping) {
            struct pollfd entry = { .fd = GATE_CONTROL_FD, .events = POLLIN };
            if (poll(&entry, 1, OWNER_CHECK_INTERVAL_MS) < 0 && errno != EINTR) return 70;
        }
    }
    return 73;
}

static int spawn_gate(const launch_options *options, ipx_guardian_process_identity guardian,
                      int *control_writer, int *exec_reader, pid_t *child) {
    char self[PATH_MAX], unresolved[PATH_MAX];
    uint32_t size = sizeof(unresolved);
    if (_NSGetExecutablePath(unresolved, &size) != 0 || !realpath(unresolved, self)) return EINVAL;
    int controls[2] = { -1, -1 }, reports[2] = { -1, -1 };
    if (pipe(controls) != 0 || pipe(reports) != 0) goto failed;
    for (unsigned int index = 0; index < 2; ++index) if (!cloexec(controls[index]) || !cloexec(reports[index])) goto failed;
    /* Move child sources away from 0...4 before ordered dup2 actions. */
    int control_child = fcntl(controls[0], F_DUPFD_CLOEXEC, 10), report_child = fcntl(reports[1], F_DUPFD_CLOEXEC, 10);
    if (control_child < 0 || report_child < 0) {
        if (control_child >= 0) close(control_child);
        if (report_child >= 0) close(report_child);
        goto failed;
    }
    char owner_pid[24], owner_seconds[24], owner_micros[24], guardian_pid[24], guardian_seconds[24], guardian_micros[24], gate_timeout[24], runtime[24];
    snprintf(owner_pid, sizeof(owner_pid), "%d", options->owner.pid);
    snprintf(owner_seconds, sizeof(owner_seconds), "%" PRIu64, options->owner.birth_seconds);
    snprintf(owner_micros, sizeof(owner_micros), "%" PRIu64, options->owner.birth_microseconds);
    snprintf(guardian_pid, sizeof(guardian_pid), "%d", guardian.pid);
    snprintf(guardian_seconds, sizeof(guardian_seconds), "%" PRIu64, guardian.birth_seconds);
    snprintf(guardian_micros, sizeof(guardian_micros), "%" PRIu64, guardian.birth_microseconds);
    snprintf(gate_timeout, sizeof(gate_timeout), "%u", options->gate_timeout_seconds);
    snprintf(runtime, sizeof(runtime), "%u", options->maximum_runtime_seconds);
    size_t provider_count = 0;
    while (options->provider_argv[provider_count]) ++provider_count;
    char **arguments = calloc(provider_count + 26, sizeof(char *));
    if (!arguments) { close(control_child); close(report_child); goto failed; }
    char *prefix[] = { self, "--gate", "--owner-pid", owner_pid, "--owner-start-seconds", owner_seconds,
        "--owner-start-microseconds", owner_micros, "--nonce", (char *)options->nonce,
        "--provider-sha256", (char *)options->provider_sha256, "--provider-cdhash", (char *)options->provider_cdhash,
        "--gate-timeout-seconds", gate_timeout, "--maximum-runtime-seconds", runtime,
        "--guardian-pid", guardian_pid, "--guardian-start-seconds", guardian_seconds,
        "--guardian-start-microseconds", guardian_micros, "--" };
    memcpy(arguments, prefix, sizeof(prefix));
    for (size_t index = 0; index < provider_count; ++index) arguments[25 + index] = options->provider_argv[index];
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    int result = posix_spawn_file_actions_init(&actions);
    bool actions_initialized = result == 0, attributes_initialized = false;
    if (!result) { result = posix_spawnattr_init(&attributes); attributes_initialized = result == 0; }
    if (!result) result = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    if (!result) result = posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
    if (!result) result = posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    if (!result) result = posix_spawn_file_actions_adddup2(&actions, control_child, GATE_CONTROL_FD);
    if (!result) result = posix_spawn_file_actions_adddup2(&actions, report_child, GATE_EXEC_REPORT_FD);
    sigset_t empty, defaults;
    sigemptyset(&empty); sigemptyset(&defaults);
    sigaddset(&defaults, SIGTERM); sigaddset(&defaults, SIGINT); sigaddset(&defaults, SIGHUP); sigaddset(&defaults, SIGPIPE);
    if (!result) result = posix_spawnattr_setsigmask(&attributes, &empty);
    if (!result) result = posix_spawnattr_setsigdefault(&attributes, &defaults);
    if (!result) result = posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
    char *const environment[] = { "PATH=/usr/bin:/bin", "LANG=C", "LC_ALL=C", NULL };
    if (!result) result = posix_spawn(child, self, &actions, &attributes, arguments, environment);
    if (attributes_initialized) posix_spawnattr_destroy(&attributes);
    if (actions_initialized) posix_spawn_file_actions_destroy(&actions);
    close(control_child); close(report_child); free(arguments);
    if (result) { errno = result; goto failed; }
    close(controls[0]); close(reports[1]);
    *control_writer = controls[1]; *exec_reader = reports[0];
    return 0;
failed:
    { int saved = errno ? errno : EINVAL;
      for (unsigned int index = 0; index < 2; ++index) {
          if (controls[index] >= 0) close(controls[index]);
          if (reports[index] >= 0) close(reports[index]);
      }
      return saved; }
}

static bool signal_owned_child(pid_t child, ipx_guardian_process_identity birth, bool unreaped, int value) {
    /* waitpid(child, WNOHANG) == 0 proves this is our unreaped direct child:
     * it cannot recycle its PID before we reap it. A failed proc observation
     * must not strand the tiny pre-registration gate. This fallback is private
     * to the actual parent and is never a root helper or recovery signal seam. */
    if (!unreaped) return false;
    ipx_guardian_process_identity observed;
    if (birth.pid > 1 && read_identity(child, &observed) && !ipx_guardian_identity_equal(birth, observed)) return false;
    return kill(child, value) == 0;
}
static int guardian_main(const launch_options *options) {
    close_unlisted_descriptors(3);
    if (!nonblocking(STDIN_FILENO) || !nonblocking(STDOUT_FILENO)) { failure(options, "protocol", errno); return 70; }
    ipx_guardian_process_identity guardian = { 0 }, gate = { 0 };
    if (!read_identity(getpid(), &guardian) || guardian.parent_pid != options->owner.pid) { failure(options, "identity", EAUTH); return 70; }
    int gate_writer = -1, exec_reader = -1;
    pid_t child = -1;
    int result = spawn_gate(options, guardian, &gate_writer, &exec_reader, &child);
    if (result) { failure(options, "spawn", result); return 70; }
    uint64_t started = monotonic_milliseconds();
    ipx_guardian_admission admission = {
        .gate_deadline_milliseconds = started + (uint64_t)options->gate_timeout_seconds * 1000,
        .hard_deadline_milliseconds = started + (uint64_t)options->maximum_runtime_seconds * 1000
    };
    while (!read_identity(child, &gate) && monotonic_milliseconds() < started + 1000 && parents_alive(options)) {
        struct pollfd entry = { .fd = exec_reader, .events = POLLIN }; (void)poll(&entry, 1, 10);
    }
    if (gate.pid != child || gate.parent_pid != guardian.pid || !parents_alive(options) ||
        !nonblocking(gate_writer) || !nonblocking(exec_reader)) {
        admission.stopping = true; failure(options, "identity", EAUTH);
    } else if (!report("READY\t1\t%s\t%d\t%d\t%u\t%" PRIu64 "\t%" PRIu64 "\t%d\t%d\t%u\t%" PRIu64 "\t%" PRIu64 "\n",
        options->nonce, guardian.pid, guardian.parent_pid, guardian.effective_uid, guardian.birth_seconds, guardian.birth_microseconds,
        gate.pid, gate.parent_pid, gate.effective_uid, gate.birth_seconds, gate.birth_microseconds)) admission.stopping = true;
    ipx_guardian_line line = { 0 };
    uint64_t stop_started = 0;
    bool int_sent = false, kill_sent = false, cleanup_reported = false, exec_observed = false, protocol_reported = false;
    unsigned char exec_bytes[sizeof(gate_exec_failure)]; size_t exec_count = 0;
    int child_status = 0;
    for (;;) {
        pid_t reaped = waitpid(child, &child_status, WNOHANG);
        bool unreaped = reaped == 0;
        if (reaped == child) {
            /* Drain the tiny exec failure record before EXIT. The gate can
             * write the error and exit between two polls; waitpid winning that
             * race must not discard the provider diagnostic. */
            if (admission.execution_requested && !admission.stopping && !exec_observed) {
                while (exec_count < sizeof(gate_exec_failure)) {
                    ssize_t count = read(exec_reader, exec_bytes + exec_count, sizeof(exec_bytes) - exec_count);
                    if (count > 0) { exec_count += (size_t)count; continue; }
                    if (count < 0 && errno == EINTR) continue;
                    break;
                }
                if (exec_count == sizeof(gate_exec_failure)) {
                    gate_exec_failure child_failure;
                    memcpy(&child_failure, exec_bytes, sizeof(child_failure));
                    failure(options, "provider", child_failure.marker == 'E' ? child_failure.error_number : EPROTO);
                } else if (exec_count != 0) failure(options, "exec", EPROTO);
            }
            if (gate_writer >= 0) close(gate_writer);
            close(exec_reader);
            const char *kind = WIFEXITED(child_status) ? "exit" : "signal";
            int code = WIFEXITED(child_status) ? WEXITSTATUS(child_status) : WIFSIGNALED(child_status) ? WTERMSIG(child_status) : 0;
            (void)report("EXIT\t1\t%s\t%d\t%s\t%d\n", options->nonce, child, kind, code);
            return 0;
        }
        if (reaped < 0 && errno != EINTR) {
            admission.stopping = true;
            if (!cleanup_reported) { failure(options, "cleanup", errno); cleanup_reported = true; }
        }
        bool open = !admission.stopping;
        ipx_guardian_command command = admission.stopping ? IPX_GUARDIAN_COMMAND_NONE :
            read_commands(STDIN_FILENO, &line, options->nonce, &open);
        if (admission.execution_requested && command == IPX_GUARDIAN_COMMAND_EXECUTE) command = IPX_GUARDIAN_COMMAND_INVALID;
        if (command == IPX_GUARDIAN_COMMAND_INVALID && !protocol_reported) {
            failure(options, "protocol", EPROTO); protocol_reported = true;
        }
        uint64_t now = monotonic_milliseconds();
        if (ipx_guardian_admit(&admission, command, parents_alive(options), open, now)) {
            char instruction[64];
            int count = snprintf(instruction, sizeof(instruction), "EXECUTE\t%s\n", options->nonce);
            if (count <= 0 || !write_bounded(gate_writer, instruction, (size_t)count, 250)) admission.stopping = true;
        }
        if (!exec_observed && !admission.stopping) {
            ssize_t count = read(exec_reader, exec_bytes + exec_count, sizeof(exec_bytes) - exec_count);
            if (count > 0) {
                exec_count += (size_t)count;
                if (exec_count == sizeof(gate_exec_failure)) {
                    gate_exec_failure child_failure; memcpy(&child_failure, exec_bytes, sizeof(child_failure));
                    failure(options, "provider", child_failure.marker == 'E' ? child_failure.error_number : EPROTO);
                    admission.stopping = true;
                }
            } else if (count == 0) {
                if (!admission.execution_requested || exec_count != 0) { failure(options, "exec", EPROTO); admission.stopping = true; }
                else { exec_observed = true; if (!report("EXECUTED\t1\t%s\t%d\n", options->nonce, child)) admission.stopping = true; }
            } else if (errno != EAGAIN && errno != EINTR) { failure(options, "exec", errno); admission.stopping = true; }
        }
        if (admission.stopping) {
            if (!stop_started) {
                stop_started = now;
                close(gate_writer); gate_writer = -1;
                (void)signal_owned_child(child, gate, unreaped, SIGTERM);
            } else if (!int_sent && now - stop_started >= 3000) {
                (void)signal_owned_child(child, gate, unreaped, SIGINT); int_sent = true;
            } else if (!kill_sent && now - stop_started >= 4000) {
                (void)signal_owned_child(child, gate, unreaped, SIGKILL); kill_sent = true;
            }
            if (!cleanup_reported && now - stop_started >= 6000) {
                failure(options, "cleanup", ETIMEDOUT); cleanup_reported = true;
                /* Retain the parent and unreaped child until actual exit. App
                 * and helper retain failed cleanup authority; no new launch. */
            }
        }
        struct pollfd entries[2] = {
            { .fd = admission.stopping ? -1 : STDIN_FILENO, .events = POLLIN },
            { .fd = exec_observed || admission.stopping ? -1 : exec_reader, .events = POLLIN }
        };
        if (poll(entries, 2, OWNER_CHECK_INTERVAL_MS) < 0 && errno != EINTR) admission.stopping = true;
    }
}

int main(int argc, char **argv) {
    if (getuid() == 0 || geteuid() == 0 || getuid() != geteuid() || getgid() != getegid()) return 77;
    umask(0077);
    if (!nonblocking(STDOUT_FILENO)) return 70;
    struct sigaction action = { 0 };
    sigemptyset(&action.sa_mask); action.sa_handler = signal_stop;
    if (sigaction(SIGTERM, &action, NULL) != 0 || sigaction(SIGINT, &action, NULL) != 0 || sigaction(SIGHUP, &action, NULL) != 0) return 70;
    action.sa_handler = SIG_IGN;
    if (sigaction(SIGPIPE, &action, NULL) != 0) return 70;
    action.sa_handler = SIG_DFL;
    if (sigaction(SIGCHLD, &action, NULL) != 0) return 70;
    sigset_t empty;
    sigemptyset(&empty);
    if (sigprocmask(SIG_SETMASK, &empty, NULL) != 0) return 70;
    launch_options options;
    if (!parse_options(argc, argv, &options)) { failure(&options, "argument", EINVAL); return 64; }
    return options.gate_mode ? gate_main(&options) : guardian_main(&options);
}
