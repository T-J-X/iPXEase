/* Build-time installer utility; no daemon, network, XPC, model, or media API. */
#define _DARWIN_C_SOURCE 1
#include <sys/acl.h>
#include <sys/stat.h>
#include <sys/stdio.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <OpenDirectory/OpenDirectory.h>
#include <errno.h>
#include <dirent.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sysexits.h>
#include <time.h>
#include <unistd.h>

#ifndef PXE_MIGRATION_SOURCE_SHA256
#define PXE_MIGRATION_SOURCE_SHA256 "unconfigured"
#endif

#define CAPTURE_LIMIT 65536U
#define HELP_SECONDS 30.0
#define TERM_SECONDS 0.25
#define REAP_SECONDS 2.0
#define DRAIN_SECONDS 0.25

static const char *fixture_root = "";
#if defined(PXE_MIGRATION_NATIVE_TESTING)
static const char *fixture_fault = "";
#endif
static volatile sig_atomic_t interruption = 0;

struct identity {
    uint64_t device, inode, owner, group, mode;
};

static int failure(const char *stage, int code) {
    fprintf(stderr, "ERROR stage=%s errno=%d detail=%s\n", stage, code, strerror(code));
    return EX_DATAERR;
}

static bool fixture_mode(void) {
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    return true;
#else
    return false;
#endif
}

static uid_t expected_owner(void) {
    return fixture_mode() ? geteuid() : (uid_t)0;
}

static bool source_pin_valid(void) {
    const char *value = PXE_MIGRATION_SOURCE_SHA256;
    if (strlen(value) != 64) return false;
    for (size_t index = 0; index < 64; ++index) {
        if (!((value[index] >= '0' && value[index] <= '9') ||
              (value[index] >= 'a' && value[index] <= 'f'))) return false;
    }
    return true;
}

static bool fixed_path(char *output, size_t count, const char *suffix) {
    int length = snprintf(output, count, "%s%s", fixture_root, suffix);
    return length > 0 && (size_t)length < count;
}

static bool exact_product_path(const char *value, const char *suffix) {
    char expected[PATH_MAX];
    return fixed_path(expected, sizeof(expected), suffix) && strcmp(value, expected) == 0;
}

static bool journal_slot(const char *value, const char *slot) {
    char prefix[PATH_MAX];
    if (!fixed_path(prefix, sizeof(prefix), "/Library/Application Support/PXEase/BrandingMigration/")) return false;
    size_t prefix_length = strlen(prefix);
    if (strncmp(value, prefix, prefix_length) != 0) return false;
    const char *identifier = value + prefix_length;
    const char *separator = strchr(identifier, '/');
    if (separator == NULL || strncmp(identifier, "migration-", 10) != 0 ||
        separator - identifier <= 10 || separator - identifier > 110 ||
        strcmp(separator + 1, slot) != 0) return false;
    for (const char *item = identifier; item < separator; ++item) {
        if (!( (*item >= 'a' && *item <= 'z') || (*item >= 'A' && *item <= 'Z') ||
               (*item >= '0' && *item <= '9') || *item == '-' || *item == '_')) return false;
    }
    return true;
}

static bool allowed_rename(const char *source, const char *destination) {
    return (exact_product_path(source, "/Applications/PXE Studio.app") && journal_slot(destination, "LegacyApp.app")) ||
           (journal_slot(source, "LegacyApp.app") && exact_product_path(destination, "/Applications/PXE Studio.app")) ||
           (exact_product_path(source, "/Applications/IPXease.app") &&
            (journal_slot(destination, "ModernApp.app") || journal_slot(destination, "IncompleteModernApp.app")));
}
static bool safe_random_suffix(const char *value) {
    size_t length = strlen(value);
    if (length < 6 || length > 64) return false;
    for (const char *item = value; *item; ++item) {
        if (!((*item >= 'a' && *item <= 'z') || (*item >= 'A' && *item <= 'Z') ||
              (*item >= '0' && *item <= '9'))) return false;
    }
    return true;
}
static bool allowed_help_log(const char *value) {
    char prefix[PATH_MAX];
    if (!fixed_path(prefix, sizeof(prefix), "/Library/Application Support/PXEase/.installer-helper-help.")) return false;
    size_t prefix_length = strlen(prefix);
    if (strncmp(value, prefix, prefix_length) == 0 && safe_random_suffix(value + prefix_length)) return true;
    const char *basename = strrchr(value, '/');
    const char *log_prefix = "rollback-helper-help.";
    if (basename == NULL || strncmp(basename + 1, log_prefix, strlen(log_prefix)) != 0 ||
        !safe_random_suffix(basename + 1 + strlen(log_prefix))) return false;
    return journal_slot(value, basename + 1);
}

static bool parse_number(const char *text, unsigned base, uint64_t *value) {
    if (*text == '\0') return false;
    for (const char *item = text; *item; ++item) {
        if (*item < '0' || *item >= (int)('0' + base)) return false;
    }
    errno = 0;
    char *end = NULL;
    unsigned long long parsed = strtoull(text, &end, (int)base);
    if (errno != 0 || end == NULL || *end != '\0') return false;
    *value = (uint64_t)parsed;
    return true;
}

static bool same_identity(const struct stat *value, const struct identity *expected) {
    return S_ISDIR(value->st_mode) && (uint64_t)value->st_dev == expected->device &&
           (uint64_t)value->st_ino == expected->inode && (uint64_t)value->st_uid == expected->owner &&
           (uint64_t)value->st_gid == expected->group && (uint64_t)(value->st_mode & 07777) == expected->mode;
}

static bool mutation_acl(int descriptor) {
    errno = 0;
    acl_t acl;
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    if (strcmp(fixture_fault, "aclLookupFailure") == 0) { acl = NULL; errno = EIO; }
    else
#endif
    acl = acl_get_fd_np(descriptor, ACL_TYPE_EXTENDED);
    int query_error = errno;
    if (acl == NULL) {
        /* This Darwin host reports no extended ACL as NULL/ENOENT on a valid
           held descriptor. Verify that descriptor still names a regular file
           or directory; all other query errors continue to refuse authority. */
        struct stat held;
        return query_error != ENOENT || fstat(descriptor, &held) != 0 ||
               !(S_ISDIR(held.st_mode) || S_ISREG(held.st_mode));
    }
    if (acl_valid(acl) != 0) { acl_free(acl); return true; }
    acl_entry_t entry;
    int entry_id = ACL_FIRST_ENTRY;
    bool mutation = false;
    while (acl_get_entry(acl, entry_id, &entry) == 0) {
        entry_id = ACL_NEXT_ENTRY;
        acl_tag_t tag;
        acl_permset_mask_t permissions;
        if (acl_get_tag_type(entry, &tag) != 0 || acl_get_permset_mask_np(entry, &permissions) != 0) {
            mutation = true; break;
        }
        if (tag == ACL_EXTENDED_ALLOW && (permissions &
            (ACL_WRITE_DATA | ACL_APPEND_DATA | ACL_DELETE | ACL_DELETE_CHILD | ACL_WRITE_ATTRIBUTES |
             ACL_WRITE_EXTATTRIBUTES | ACL_WRITE_SECURITY | ACL_CHANGE_OWNER)) != 0) {
            mutation = true; break;
        }
    }
    acl_free(acl);
    return mutation;
}

static bool trusted_directory_fd(int descriptor, const char *physical_path) {
    struct stat value;
    if (fstat(descriptor, &value) != 0 || !S_ISDIR(value.st_mode)) return false;
    bool owner_ok = value.st_uid == 0 || (fixture_mode() && value.st_uid == expected_owner());
    if (!owner_ok) return false;
    mode_t permissions = value.st_mode & 07777;
    bool protected_mode = (permissions & 022) == 0;
    if (exact_product_path(physical_path, "/Applications") && value.st_uid == expected_owner() &&
        value.st_gid == 80 && permissions == 0775) protected_mode = true;
    /* A private child of root's sticky temporary directory remains protected. */
    if (strcmp(physical_path, "/private/tmp") == 0 && value.st_uid == 0 && permissions == 01777) protected_mode = true;
    return protected_mode && !mutation_acl(descriptor);
}

static int physical_directory(const char *absolute_path) {
    if (absolute_path[0] != '/' || strlen(absolute_path) >= PATH_MAX) { errno = EINVAL; return -1; }
    int descriptor = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (descriptor < 0) return -1;
    if (!trusted_directory_fd(descriptor, "/")) { close(descriptor); errno = EPERM; return -1; }
    if (strcmp(absolute_path, "/") == 0) return descriptor;
    char copy[PATH_MAX], physical[PATH_MAX] = "";
    strcpy(copy, absolute_path + 1);
    char *component = copy;
    while (component != NULL) {
        char *separator = strchr(component, '/');
        if (separator != NULL) *separator = '\0';
        if (*component == '\0' || strcmp(component, ".") == 0 || strcmp(component, "..") == 0) {
            close(descriptor); errno = EINVAL; return -1;
        }
        size_t current_length = strlen(physical), component_length = strlen(component);
        if (current_length + component_length + 2 > sizeof(physical)) { close(descriptor); errno = ENAMETOOLONG; return -1; }
        physical[current_length] = '/';
        memcpy(physical + current_length + 1, component, component_length + 1);
        int next = openat(descriptor, component, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
        if (next < 0) { int saved = errno; close(descriptor); errno = saved; return -1; }
        close(descriptor);
        descriptor = next;
        if (!trusted_directory_fd(descriptor, physical)) { close(descriptor); errno = EPERM; return -1; }
        component = separator != NULL ? separator + 1 : NULL;
    }
    return descriptor;
}

static int open_parent(const char *absolute_path, char *basename, size_t count) {
    if (strlen(absolute_path) >= PATH_MAX) { errno = ENAMETOOLONG; return -1; }
    const char *separator = strrchr(absolute_path, '/');
    if (separator == NULL || separator[1] == '\0' || strlen(separator + 1) >= count) { errno = EINVAL; return -1; }
    strcpy(basename, separator + 1);
    if (strcmp(basename, ".") == 0 || strcmp(basename, "..") == 0) { errno = EINVAL; return -1; }
    char parent[PATH_MAX];
    size_t length = separator == absolute_path ? 1 : (size_t)(separator - absolute_path);
    memcpy(parent, absolute_path, length); parent[length] = '\0';
    return physical_directory(parent);
}

static int rename_directory(int count, char **arguments) {
    if (count != 8 || !allowed_rename(arguments[1], arguments[2])) return failure("rename-namespace", EINVAL);
    struct identity expected;
    if (!parse_number(arguments[3], 10, &expected.device) || !parse_number(arguments[4], 10, &expected.inode) ||
        !parse_number(arguments[5], 10, &expected.owner) || !parse_number(arguments[6], 10, &expected.group) ||
        !parse_number(arguments[7], 8, &expected.mode) || expected.owner != expected_owner() ||
        expected.mode > 07777 || (expected.mode & 022) != 0) return failure("rename-expected-identity", EINVAL);
    char source_name[NAME_MAX + 1], destination_name[NAME_MAX + 1];
    int source_parent = open_parent(arguments[1], source_name, sizeof(source_name));
    if (source_parent < 0) return failure("rename-source-parent", errno);
    int destination_parent = open_parent(arguments[2], destination_name, sizeof(destination_name));
    if (destination_parent < 0) { int saved = errno; close(source_parent); return failure("rename-destination-parent", saved); }
    int result = EX_DATAERR;
    struct stat source, destination_directory, destination;
    if (fstatat(source_parent, source_name, &source, AT_SYMLINK_NOFOLLOW) != 0) {
        result = failure("rename-source", errno); goto finish;
    }
    if (!same_identity(&source, &expected)) { result = failure("rename-source-rebind", ESTALE); goto finish; }
    int source_directory = openat(source_parent, source_name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (source_directory < 0) { result = failure("rename-source-open", errno); goto finish; }
    struct stat source_bound;
    bool source_ok = fstat(source_directory, &source_bound) == 0 && same_identity(&source_bound, &expected) && !mutation_acl(source_directory);
    close(source_directory);
    if (!source_ok) { result = failure("rename-source-authority", ESTALE); goto finish; }
    if (fstat(destination_parent, &destination_directory) != 0) { result = failure("rename-destination-stat", errno); goto finish; }
    if (destination_directory.st_dev != source.st_dev) { result = failure("rename-filesystem", EXDEV); goto finish; }
    /* This is an exact entry rename, never mv's existing-directory nesting. */
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    if (strcmp(fixture_fault, "destinationBeforeRename") == 0 && mkdirat(destination_parent, destination_name, 0700) != 0) {
        result = failure("fixture-destination", errno); goto finish;
    }
#endif
    if (renameatx_np(source_parent, source_name, destination_parent, destination_name, RENAME_EXCL | RENAME_NOFOLLOW_ANY) != 0) {
        result = failure("rename-exclusive", errno); goto finish;
    }
    if (fstatat(destination_parent, destination_name, &destination, AT_SYMLINK_NOFOLLOW) != 0 || !same_identity(&destination, &expected)) {
        result = failure("rename-destination-rebind", ESTALE); goto finish;
    }
    struct stat unexpected_source;
    if (fstatat(source_parent, source_name, &unexpected_source, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT) {
        result = failure("rename-source-reappeared", ESTALE); goto finish;
    }
    if (fsync(source_parent) != 0 || fsync(destination_parent) != 0) { result = failure("rename-directory-sync", errno); goto finish; }
    printf("RENAMED device=%llu inode=%llu\n", (unsigned long long)expected.device, (unsigned long long)expected.inode);
    result = 0;
finish:
    close(destination_parent); close(source_parent);
    return result;
}

static double monotonic_seconds(void) {
    struct timespec value;
    if (clock_gettime(CLOCK_MONOTONIC, &value) != 0) return -1;
    return (double)value.tv_sec + (double)value.tv_nsec / 1000000000.0;
}

static void note_interruption(int signum) { interruption = signum; }

static bool write_all(int descriptor, const unsigned char *bytes, size_t count) {
    while (count > 0) {
        ssize_t written = write(descriptor, bytes, count);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) return false;
        bytes += (size_t)written; count -= (size_t)written;
    }
    return true;
}

static int helper_help(int count, char **arguments) {
    if (count != 3 || !(exact_product_path(arguments[1], "/Applications/PXE Studio.app/Contents/Library/LaunchServices/PXEStudioDaemon") ||
                       exact_product_path(arguments[1], "/Applications/IPXease.app/Contents/Library/LaunchServices/PXEStudioDaemon"))) return failure("help-namespace", EINVAL);
    if (!allowed_help_log(arguments[2])) return failure("help-log-namespace", EINVAL);
    char helper_name[NAME_MAX + 1], log_name[NAME_MAX + 1];
    int helper_parent = open_parent(arguments[1], helper_name, sizeof(helper_name));
    if (helper_parent < 0) return failure("help-parent", errno);
    int helper_descriptor = openat(helper_parent, helper_name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    struct stat helper_identity;
    if (helper_descriptor < 0 || fstat(helper_descriptor, &helper_identity) != 0 || !S_ISREG(helper_identity.st_mode) ||
        helper_identity.st_uid != expected_owner() || helper_identity.st_nlink != 1 ||
        (helper_identity.st_mode & 022) != 0 || (helper_identity.st_mode & 0111) == 0 || mutation_acl(helper_descriptor)) {
        if (helper_descriptor >= 0) close(helper_descriptor);
        close(helper_parent); return failure("help-code-authority", EPERM);
    }
    int log_parent = open_parent(arguments[2], log_name, sizeof(log_name));
    if (log_parent < 0) { close(helper_descriptor); close(helper_parent); return failure("help-log-parent", errno); }
    int log_descriptor = openat(log_parent, log_name, O_WRONLY | O_CLOEXEC | O_NOFOLLOW);
    struct stat log_identity;
    if (log_descriptor < 0 || fstat(log_descriptor, &log_identity) != 0 || !S_ISREG(log_identity.st_mode) ||
        log_identity.st_uid != expected_owner() || log_identity.st_nlink != 1 || log_identity.st_size != 0 ||
        (log_identity.st_mode & 077) != 0 || mutation_acl(log_descriptor)) {
        if (log_descriptor >= 0) close(log_descriptor);
        close(log_parent); close(helper_descriptor); close(helper_parent); return failure("help-log-authority", EPERM);
    }
    int pipe_descriptors[2];
    if (pipe(pipe_descriptors) != 0) {
        int saved = errno; close(log_descriptor); close(log_parent); close(helper_descriptor); close(helper_parent); return failure("help-pipe", saved);
    }
    bool pipe_ok = fcntl(pipe_descriptors[0], F_SETFD, FD_CLOEXEC) == 0 &&
                   fcntl(pipe_descriptors[1], F_SETFD, FD_CLOEXEC) == 0 &&
                   fcntl(pipe_descriptors[0], F_SETFL, O_NONBLOCK) == 0;
    posix_spawn_file_actions_t actions;
    bool actions_ready = false;
    int setup_error = pipe_ok ? posix_spawn_file_actions_init(&actions) : errno;
    if (setup_error == 0) actions_ready = true;
    /* Relative execution resolves against this physical held directory after
       the file action, so an Applications entry replacement cannot redirect
       executable lookup to a different bundle. macOS minimum is 26.0. */
    if (setup_error == 0) setup_error = posix_spawn_file_actions_addfchdir(&actions, helper_parent);
    if (setup_error == 0) setup_error = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    if (setup_error == 0) setup_error = posix_spawn_file_actions_adddup2(&actions, pipe_descriptors[1], STDOUT_FILENO);
    if (setup_error == 0) setup_error = posix_spawn_file_actions_adddup2(&actions, pipe_descriptors[1], STDERR_FILENO);
    if (setup_error == 0) setup_error = posix_spawn_file_actions_addclose(&actions, pipe_descriptors[0]);
    if (setup_error == 0) setup_error = posix_spawn_file_actions_addclose(&actions, pipe_descriptors[1]);
    struct sigaction handler;
    memset(&handler, 0, sizeof(handler)); handler.sa_handler = note_interruption;
    sigemptyset(&handler.sa_mask);
    if (setup_error == 0 && (sigaction(SIGINT, &handler, NULL) != 0 || sigaction(SIGTERM, &handler, NULL) != 0 || sigaction(SIGHUP, &handler, NULL) != 0)) setup_error = errno;
    struct sigaction child_default;
    memset(&child_default, 0, sizeof(child_default)); child_default.sa_handler = SIG_DFL;
    sigemptyset(&child_default.sa_mask);
    if (setup_error == 0 && sigaction(SIGCHLD, &child_default, NULL) != 0) setup_error = errno;
    double started = monotonic_seconds();
    if (setup_error == 0 && started < 0) setup_error = errno;
    struct stat current_helper;
    if (setup_error == 0 && (fstatat(helper_parent, helper_name, &current_helper, AT_SYMLINK_NOFOLLOW) != 0 ||
        current_helper.st_dev != helper_identity.st_dev || current_helper.st_ino != helper_identity.st_ino ||
        current_helper.st_mode != helper_identity.st_mode || current_helper.st_uid != helper_identity.st_uid)) setup_error = ESTALE;
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    if (setup_error == 0 && strcmp(fixture_fault, "pauseBeforeSpawn") == 0) {
        printf("FIXTURE_BOUND_HELPER\n"); fflush(stdout);
        struct pollfd continue_input = {STDIN_FILENO, POLLIN, 0};
        unsigned char instruction;
        if (poll(&continue_input, 1, 5000) <= 0 || read(STDIN_FILENO, &instruction, 1) != 1 || instruction != 'C') setup_error = ETIMEDOUT;
    }
#endif
    pid_t child = -1;
    char *child_arguments[] = {arguments[1], "--help", NULL};
    char *empty_environment[] = {NULL};
    if (setup_error == 0 && interruption != 0) setup_error = ECANCELED;
    if (setup_error == 0) setup_error = posix_spawn(&child, "./PXEStudioDaemon", &actions, NULL, child_arguments, empty_environment);
    if (actions_ready) posix_spawn_file_actions_destroy(&actions);
    close(pipe_descriptors[1]); close(helper_descriptor); close(helper_parent); close(log_parent);
    if (setup_error != 0) { close(pipe_descriptors[0]); close(log_descriptor); return failure("help-spawn", setup_error); }

    bool reaped = false, ownership_lost = false, eof = false, failed = false, logging_ok = true, clock_failed = false;
    int child_status = 0;
    size_t captured = 0;
    uint64_t seen = 0;
    double term_at = -1, kill_at = -1, exit_at = -1;
    double last_now = started;
    unsigned fallback_reap_attempts = 0, fallback_drain_attempts = 0;
    const char *reason = "none";
    while (true) {
        double now = monotonic_seconds();
#if defined(PXE_MIGRATION_NATIVE_TESTING)
        if (strcmp(fixture_fault, "clockAfterSpawn") == 0) now = -1;
#endif
        if (now < 0) { failed = true; clock_failed = true; reason = "clockFailure"; now = last_now; }
        else last_now = now;
        if (!reaped && !ownership_lost) {
            pid_t waited = waitpid(child, &child_status, WNOHANG);
            if (waited == child) { reaped = true; exit_at = now; }
            else if (waited < 0 && errno != EINTR) {
                /* ECHILD or a failed ownership observation never authorizes a kill. */
                ownership_lost = true; failed = true; reason = "waitFailure";
            }
        }
        for (unsigned batch = 0; batch < 8 && !eof; ++batch) {
            unsigned char bytes[8192];
            ssize_t received = read(pipe_descriptors[0], bytes, sizeof(bytes));
            if (received == 0) { eof = true; break; }
            if (received < 0 && errno == EINTR) break;
            if (received < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) break;
            if (received < 0) { failed = true; eof = true; reason = "readFailure"; break; }
            seen += (uint64_t)received;
            size_t available = CAPTURE_LIMIT - captured;
            size_t accepted = (size_t)received < available ? (size_t)received : available;
            if (accepted > 0 && logging_ok) {
                logging_ok = write_all(log_descriptor, bytes, accepted);
                if (!logging_ok) { failed = true; reason = "logFailure"; }
            }
            captured += accepted;
            if ((size_t)received > available) { failed = true; reason = "outputLimit"; }
        }
        if (interruption != 0) { failed = true; reason = "interrupted"; }
        if (!reaped && now - started >= HELP_SECONDS) { failed = true; reason = "deadline"; }
        if (ownership_lost) break;
        if (!reaped && failed && !clock_failed && term_at < 0) {
            /* Unreaped owned children cannot have their PIDs reused. */
            if (kill(child, SIGTERM) != 0 && errno != ESRCH) reason = "termFailure";
            term_at = now;
        }
        if (!reaped && kill_at < 0 && (clock_failed || (term_at >= 0 && now - term_at >= TERM_SECONDS))) {
            if (kill(child, SIGKILL) != 0 && errno != ESRCH) reason = "killFailure";
            kill_at = now;
        }
        /* A broken clock cannot freeze TERM/KILL deadlines. Fixed bounded
           poll/reap attempts operate independently of that failed clock. */
        if (!reaped && clock_failed && ++fallback_reap_attempts >= 200) { failed = true; reason = "pendingOwnedChild"; break; }
        if (!reaped && kill_at >= 0 && now - kill_at >= REAP_SECONDS) { failed = true; reason = "pendingOwnedChild"; break; }
        if (reaped && eof) break;
        if (reaped && now - exit_at >= DRAIN_SECONDS) { failed = true; reason = "drainDeadline"; break; }
        if (reaped && clock_failed && ++fallback_drain_attempts >= 25) { failed = true; reason = "drainDeadline"; break; }
        struct pollfd ready = {pipe_descriptors[0], POLLIN | POLLHUP, 0};
        int polled = poll(eof ? NULL : &ready, eof ? 0 : 1, 10);
        if (polled < 0 && errno != EINTR) { failed = true; reason = "pollFailure"; }
    }
    if (fsync(log_descriptor) != 0) { failed = true; reason = "logSyncFailure"; }
    close(pipe_descriptors[0]); close(log_descriptor);
    bool success = reaped && eof && WIFEXITED(child_status) && WEXITSTATUS(child_status) == 0 && !failed;
    if (!failed && reaped && !success) reason = WIFSIGNALED(child_status) ? "signalExit" : "nonzeroExit";
    int exit_code = reaped && WIFEXITED(child_status) ? WEXITSTATUS(child_status) : -1;
    int exit_signal = reaped && WIFSIGNALED(child_status) ? WTERMSIG(child_status) : 0;
    printf("HELP status=%s physicalExitObserved=%s pid=%ld exitCode=%d signal=%d bytesSeen=%llu capturedBytes=%zu reason=%s\n",
           success ? "PASS" : "FAIL", reaped ? "true" : "false", (long)child,
           exit_code, exit_signal, (unsigned long long)seen, captured, reason);
    if (!reaped && !ownership_lost) fprintf(stderr, "PENDING_OWNED_PID=%ld\n", (long)child);
    return success ? 0 : EX_DATAERR;
}

/* Catalog compatibility is a read-only refusal gate, not data migration. Never
   open SQLite as root, follow user links, checkpoint WAL, or restore a backup.
   A stable main header with no WAL frames is sufficient for this point-in-time
   upper-version gate. Apple's SQLite may preserve an empty WAL and SHM after
   clean close; retain those files and bind/recheck them without interpreting
   SHM as catalog authority. Full catalog validation remains the app's job. */
static int catalog_refusal(const char *stage) {
    fprintf(stderr, "Catalog compatibility could not be established (%s). Keep the current compatible app and catalog. "
        "Quit every IPXease copy; nonempty WAL or recovery journals need an explicit SQLite-aware recovery review before retrying. "
        "Do not delete journal files or restore a pre-upgrade backup over later writes. "
        "An unknown/older target reader needs a compatible paired app or separately qualified recovery.\n", stage);
    return EX_DATAERR;
}

static void catalog_deadline(int signal_number) {
    (void)signal_number;
    static const char message[] = "Catalog compatibility inspection timed out without changing data. Keep the current compatible app and retry after local account/storage access is available.\n";
    (void)write(STDERR_FILENO, message, sizeof(message) - 1);
    _exit(EX_TEMPFAIL);
}

static bool catalog_home_identity_matches(CFIndex records, CFIndex uid_count, const char *uid_text,
                                          CFIndex home_count, const char *home, uid_t owner, const char *name) {
    char expected_uid[32], expected_home[PATH_MAX];
    snprintf(expected_uid, sizeof(expected_uid), "%u", (unsigned)owner);
    int length = snprintf(expected_home, sizeof(expected_home), "/Users/%s", name);
    return records == 1 && uid_count == 1 && home_count == 1 && uid_text != NULL && home != NULL &&
        length > 0 && (size_t)length < sizeof(expected_home) &&
        strcmp(uid_text, expected_uid) == 0 && strcmp(home, expected_home) == 0;
}

static bool catalog_local_home_matches(uid_t owner, const char *name) {
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    /* Fixture builds never query real account records. Exercise the same
       bounded result validator with explicitly injected local-node responses. */
    char uid[32], home[PATH_MAX];
    snprintf(uid, sizeof(uid), "%u", (unsigned)owner);
    snprintf(home, sizeof(home), "/Users/%s", name);
    if (strcmp(fixture_fault, "localHomeTimeout") == 0) for (;;) pause();
    return catalog_home_identity_matches(strcmp(fixture_fault, "localHomeMissing") == 0 ? 0 :
        (strcmp(fixture_fault, "localHomeAmbiguous") == 0 ? 2 : 1), 1, uid, 1,
        strcmp(fixture_fault, "localHomeMismatch") == 0 ? "/Users/Other" : home, owner, name);
#else
    bool matches = false;
    /* Explicit local node: never enumerate the network search node or call
       getpwent/getpwuid. At most two matching local UID records are requested. */
    ODNodeRef node = ODNodeCreateWithName(NULL, kODSessionDefault, CFSTR("/Local/Default"), NULL);
    if (node == NULL) return false;
    CFStringRef uid = CFStringCreateWithFormat(NULL, NULL, CFSTR("%u"), (unsigned)owner);
    const void *keys[] = { kODAttributeTypeUniqueID, kODAttributeTypeNFSHomeDirectory };
    CFArrayRef attributes = CFArrayCreate(NULL, keys, 2, &kCFTypeArrayCallBacks);
    ODQueryRef query = uid != NULL && attributes != NULL ? ODQueryCreateWithNode(NULL, node, kODRecordTypeUsers,
        kODAttributeTypeUniqueID, kODMatchEqualTo, uid, attributes, 2, NULL) : NULL;
    CFArrayRef records = query != NULL ? ODQueryCopyResults(query, false, NULL) : NULL;
    if (records != NULL && CFArrayGetCount(records) == 1) {
        ODRecordRef record = (ODRecordRef)CFArrayGetValueAtIndex(records, 0);
        CFArrayRef identifiers = ODRecordCopyValues(record, kODAttributeTypeUniqueID, NULL);
        CFArrayRef homes = ODRecordCopyValues(record, kODAttributeTypeNFSHomeDirectory, NULL);
        if (identifiers != NULL && homes != NULL && CFArrayGetCount(identifiers) == 1 && CFArrayGetCount(homes) == 1) {
            CFTypeRef identifier = CFArrayGetValueAtIndex(identifiers, 0), home = CFArrayGetValueAtIndex(homes, 0);
            char uid_bytes[32], home_bytes[PATH_MAX];
            if (CFGetTypeID(identifier) == CFStringGetTypeID() && CFGetTypeID(home) == CFStringGetTypeID() &&
                CFStringGetCString(identifier, uid_bytes, sizeof(uid_bytes), kCFStringEncodingUTF8) &&
                CFStringGetCString(home, home_bytes, sizeof(home_bytes), kCFStringEncodingUTF8))
                matches = catalog_home_identity_matches(1, 1, uid_bytes, 1, home_bytes, owner, name);
        }
        if (identifiers != NULL) CFRelease(identifiers);
        if (homes != NULL) CFRelease(homes);
    }
    if (records != NULL) CFRelease(records);
    if (query != NULL) CFRelease(query);
    if (attributes != NULL) CFRelease(attributes);
    if (uid != NULL) CFRelease(uid);
    CFRelease(node);
    return matches;
#endif
}

static bool catalog_owner_mode(int fd, uid_t owner, bool directory) {
    struct stat value;
    return fstat(fd, &value) == 0 && (directory ? S_ISDIR(value.st_mode) : S_ISREG(value.st_mode)) &&
        value.st_uid == owner && (value.st_mode & 022) == 0 &&
        (directory || value.st_nlink == 1) && !mutation_acl(fd);
}

struct catalog_sidecars { int fd[2]; struct stat metadata[2]; };
static const char *catalog_sidecar_names[] = { "catalog.sqlite3-wal", "catalog.sqlite3-shm" };

static bool catalog_stat_unchanged(const struct stat *a, const struct stat *b) {
    return a->st_dev == b->st_dev && a->st_ino == b->st_ino && a->st_size == b->st_size &&
        a->st_uid == b->st_uid && a->st_gid == b->st_gid && a->st_mode == b->st_mode && a->st_nlink == b->st_nlink &&
        a->st_mtimespec.tv_sec == b->st_mtimespec.tv_sec && a->st_mtimespec.tv_nsec == b->st_mtimespec.tv_nsec &&
        a->st_ctimespec.tv_sec == b->st_ctimespec.tv_sec && a->st_ctimespec.tv_nsec == b->st_ctimespec.tv_nsec;
}

static bool catalog_journal_absent(int parent) {
    struct stat value;
    return fstatat(parent, "catalog.sqlite3-journal", &value, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT;
}

static void close_catalog_sidecars(struct catalog_sidecars *sidecars) {
    for (size_t i = 0; i < 2; ++i) if (sidecars->fd[i] >= 0) close(sidecars->fd[i]);
}

static bool open_catalog_sidecars(int parent, uid_t owner, struct catalog_sidecars *sidecars) {
    if (!catalog_journal_absent(parent)) return false;
    for (size_t i = 0; i < 2; ++i) {
        sidecars->fd[i] = openat(parent, catalog_sidecar_names[i], O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
        if (sidecars->fd[i] < 0) {
            if (errno == ENOENT) continue;
            return false;
        }
        if (!catalog_owner_mode(sidecars->fd[i], owner, false) || fstat(sidecars->fd[i], &sidecars->metadata[i]) != 0)
            return false;
        if (i == 0 && sidecars->metadata[i].st_size != 0) return false;
        /* A SHM file alone proves no absence of committed WAL frames. With a
           held zero-length WAL it is only disposable index metadata; accept
           the SQLite 32KiB allocation shape without reading its contents. */
        if (i == 1 && (sidecars->fd[0] < 0 || sidecars->metadata[i].st_size < 32768 ||
                      sidecars->metadata[i].st_size % 32768 != 0)) return false;
    }
    return true;
}

static bool catalog_sidecars_unchanged(int parent, uid_t owner, const struct catalog_sidecars *sidecars) {
    if (!catalog_journal_absent(parent)) return false;
    for (size_t i = 0; i < 2; ++i) {
        struct stat held, named;
        if (sidecars->fd[i] < 0) {
            if (fstatat(parent, catalog_sidecar_names[i], &named, AT_SYMLINK_NOFOLLOW) == 0 || errno != ENOENT) return false;
        } else if (fstat(sidecars->fd[i], &held) != 0 ||
            fstatat(parent, catalog_sidecar_names[i], &named, AT_SYMLINK_NOFOLLOW) != 0 ||
            !catalog_stat_unchanged(&sidecars->metadata[i], &held) || !catalog_stat_unchanged(&held, &named) ||
            !catalog_owner_mode(sidecars->fd[i], owner, false)) return false;
    }
    return true;
}

static uint32_t catalog_be32(const unsigned char *bytes) {
    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) | ((uint32_t)bytes[2] << 8) | bytes[3];
}

static int inspect_closed_catalog(int parent, uid_t owner, uint64_t reader, unsigned *catalog_count) {
    struct catalog_sidecars sidecars = { .fd = { -1, -1 } };
    if (!open_catalog_sidecars(parent, owner, &sidecars)) {
        close_catalog_sidecars(&sidecars);
        return catalog_refusal("nonempty WAL, recovery journal, or unsafe SQLite sidecar");
    }
    int fd = openat(parent, "catalog.sqlite3", O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) {
        bool absent = errno == ENOENT && sidecars.fd[0] < 0 && sidecars.fd[1] < 0 &&
            catalog_sidecars_unchanged(parent, owner, &sidecars);
        close_catalog_sidecars(&sidecars);
        return absent ? 0 : catalog_refusal("catalog path is unsafe, inaccessible, or has orphan sidecars");
    }
    unsigned char header[100], again[100];
    struct stat before, after, named;
    bool valid = catalog_owner_mode(fd, owner, false) && fstat(fd, &before) == 0 &&
        pread(fd, header, sizeof(header), 0) == (ssize_t)sizeof(header);
    if (valid) {
        unsigned page_size = ((unsigned)header[16] << 8) | header[17];
        if (page_size == 1) page_size = 65536;
        valid = memcmp(header, "SQLite format 3\000", 16) == 0 &&
            page_size >= 512 && page_size <= 65536 && (page_size & (page_size - 1)) == 0 &&
            before.st_size >= page_size && before.st_size % page_size == 0 &&
            (header[18] == 1 || header[18] == 2) && (header[19] == 1 || header[19] == 2) &&
            header[21] == 64 && header[22] == 32 && header[23] == 32 &&
            catalog_be32(header + 24) == catalog_be32(header + 92) &&
            catalog_be32(header + 28) == (uint64_t)before.st_size / page_size &&
            catalog_be32(header + 44) >= 1 && catalog_be32(header + 44) <= 4;
    }
    if (valid) {
#if defined(PXE_MIGRATION_NATIVE_TESTING)
        if (sidecars.fd[0] >= 0 && strcmp(fixture_fault, "catalogWALGrow") == 0) {
            int changed = openat(parent, "catalog.sqlite3-wal", O_WRONLY | O_APPEND | O_CLOEXEC | O_NOFOLLOW);
            if (changed >= 0) { (void)write(changed, "frame", 5); close(changed); }
        }
        if (sidecars.fd[0] >= 0 && strcmp(fixture_fault, "catalogWALReplace") == 0) {
            if (renameat(parent, "catalog.sqlite3-wal", parent, "fixture-retained-wal") == 0) {
                int changed = openat(parent, "catalog.sqlite3-wal", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
                if (changed >= 0) close(changed);
            }
        }
#endif
        valid = pread(fd, again, sizeof(again), 0) == (ssize_t)sizeof(again) &&
            memcmp(header, again, sizeof(header)) == 0 && fstat(fd, &after) == 0 &&
            fstatat(parent, "catalog.sqlite3", &named, AT_SYMLINK_NOFOLLOW) == 0 &&
            catalog_stat_unchanged(&before, &after) && catalog_stat_unchanged(&after, &named) &&
            catalog_sidecars_unchanged(parent, owner, &sidecars);
    }
    close(fd);
    close_catalog_sidecars(&sidecars);
    if (!valid) return catalog_refusal("malformed, changed, or untrusted catalog");
    uint32_t version = catalog_be32(header + 60);
    if (reader == 0 || version == 0 || version > reader || version > INT32_MAX)
        return catalog_refusal("target reader capability is unknown or catalog schema is newer");
    ++*catalog_count;
    return 0;
}

static int inspect_user_catalogs(int users, const char *name, uid_t owner, uint64_t reader, unsigned *catalog_count) {
    int home = openat(users, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (home < 0 || !catalog_owner_mode(home, owner, true)) {
        if (home >= 0) close(home);
        return catalog_refusal("home is not a physical owner-controlled directory");
    }
    /* Both existing app-owned layout and pre-data-root-migration layout. */
    const char *components[] = { "Library", "Application Support", "PXEase", "Library" };
    unsigned prior_catalog_count = *catalog_count;
    int descriptors[5] = { home, -1, -1, -1, -1 };
    size_t depth = 0;
    int parent = home, result = 0;
    for (size_t index = 0; index < sizeof(components) / sizeof(components[0]); ++index) {
        int next = openat(parent, components[index], O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
        if (next < 0) {
            if (errno != ENOENT) result = catalog_refusal("catalog parent is unsafe or inaccessible");
            break;
        }
        if (!catalog_owner_mode(next, owner, true)) {
            close(next); result = catalog_refusal("catalog parent authority is invalid"); break;
        }
        descriptors[++depth] = next; parent = next;
        if (index >= 2) {
            result = inspect_closed_catalog(parent, owner, reader, catalog_count);
            if (result != 0) break;
        }
    }
    /* Keep and rebind the complete descriptor chain, so a parent replaced
       during the read cannot substitute a different canonical catalog. */
    for (size_t index = 0; index <= depth; ++index) {
        struct stat held, named;
        int previous = index == 0 ? users : descriptors[index - 1];
        const char *component = index == 0 ? name : components[index - 1];
        if (fstat(descriptors[index], &held) != 0 ||
            fstatat(previous, component, &named, AT_SYMLINK_NOFOLLOW) != 0 ||
            !S_ISDIR(named.st_mode) || held.st_dev != named.st_dev || held.st_ino != named.st_ino ||
            !catalog_owner_mode(descriptors[index], owner, true))
            result = catalog_refusal("home or catalog parent changed during inspection");
    }
    for (size_t index = 0; index <= depth; ++index) close(descriptors[index]);
    if (result == 0 && *catalog_count != prior_catalog_count && !catalog_local_home_matches(owner, name))
        result = catalog_refusal("catalog home has no unique matching local account identity");
    return result;
}

static int inspect_inactive_user_container(int users, const char *name) {
    int fd = openat(users, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    struct stat value, named;
    bool shared = strcmp(name, "Shared") == 0;
    bool safe = fd >= 0 && fstat(fd, &value) == 0 && value.st_uid == expected_owner() &&
        (shared ? (value.st_mode & 07777) == 01777 || (value.st_mode & 022) == 0 : (value.st_mode & 022) == 0) &&
        !mutation_acl(fd);
    /* These standard root-owned containers are not active homes. Do not scan
       archived disk images or nested deleted-user data. A direct Library path
       might instead be active state and must be reviewed, never skipped. */
    struct stat library;
    if (safe) safe = fstatat(fd, "Library", &library, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT;
    if (safe) safe = fstatat(users, name, &named, AT_SYMLINK_NOFOLLOW) == 0 &&
        S_ISDIR(named.st_mode) && value.st_dev == named.st_dev && value.st_ino == named.st_ino;
    if (fd >= 0) close(fd);
    return safe ? 0 : catalog_refusal("standard user container has unsafe authority or possible active Library state");
}

static int catalog_preflight(int count, char **arguments) {
    uint64_t reader = 0;
    if (count != 2) return catalog_refusal("missing target reader capability");
    if (strcmp(arguments[1], "unknown") != 0) {
        if (arguments[1][0] == '0' || !parse_number(arguments[1], 10, &reader) || reader > INT32_MAX)
            return catalog_refusal("invalid target reader capability");
    }
    /* Bound local-directory IPC and filesystem inspection as one read-only
       process. Unlike record-count limits, this also bounds a stalled lookup. */
    if (signal(SIGALRM, catalog_deadline) == SIG_ERR) return catalog_refusal("cannot establish inspection deadline");
    unsigned timeout = 15;
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    if (strcmp(fixture_fault, "localHomeTimeout") == 0) timeout = 1;
#endif
    alarm(timeout);
    char path[PATH_MAX];
    if (!fixed_path(path, sizeof(path), "/Users")) return catalog_refusal("home inventory path");
    int users = physical_directory(path);
    if (users < 0) return catalog_refusal("protected Users directory unavailable");
    int result = 0;
    int enumeration_fd = result == 0 ? dup(users) : -1;
    DIR *entries = enumeration_fd >= 0 ? fdopendir(enumeration_fd) : NULL;
    if (entries == NULL && enumeration_fd >= 0) close(enumeration_fd);
    if (result == 0 && entries == NULL) result = catalog_refusal("cannot enumerate physical homes");
    unsigned catalog_count = 0, visited = 0;
    while (result == 0) {
        errno = 0;
        struct dirent *entry = readdir(entries);
        if (entry == NULL) {
            if (errno != 0) result = catalog_refusal("home enumeration failed");
            break;
        }
        if (++visited > 1024) { result = catalog_refusal("home inventory exceeds bound"); break; }
        const char *name = entry->d_name;
        if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) continue;
        struct stat item;
        if (fstatat(users, name, &item, AT_SYMLINK_NOFOLLOW) != 0) {
            result = catalog_refusal("home entry changed"); break;
        }
        if (strcmp(name, "Shared") == 0 || strcmp(name, "Deleted Users") == 0) {
            result = inspect_inactive_user_container(users, name);
            continue;
        }
        if (strcmp(name, ".localized") == 0 || strcmp(name, ".DS_Store") == 0) {
            if (S_ISREG(item.st_mode) && item.st_uid == expected_owner()) continue;
            result = catalog_refusal("standard Users metadata is not a root-owned regular file");
            break;
        }
        result = inspect_user_catalogs(users, name, item.st_uid, reader, &catalog_count);
    }
    if (entries != NULL) closedir(entries);
    close(users);
    alarm(0);
    if (result == 0) printf("catalogCompatibility=PASS inspectedCatalogs=%u targetReader=%s\n", catalog_count, arguments[1]);
    return result;
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "--identity") == 0) {
        printf("schemaVersion=1\nsourceSHA256=%s\nfixtureMode=%s\n", PXE_MIGRATION_SOURCE_SHA256, fixture_mode() ? "true" : "false");
        return source_pin_valid() ? 0 : EX_CONFIG;
    }
    if (argc == 2 && strcmp(argv[1], "--catalog-preflight-version") == 0) {
        if (!source_pin_valid()) return EX_CONFIG;
        puts("1");
        return 0;
    }
    if (!source_pin_valid()) return failure("source-pin", EINVAL);
#if defined(PXE_MIGRATION_NATIVE_TESTING)
    if (argc < 4 || strcmp(argv[1], "--fixture-root") != 0) return failure("fixture-root-required", EINVAL);
    fixture_root = argv[2];
    size_t fixture_length = strlen(fixture_root);
    const char *fixture_prefix = "/private/tmp/ipxease-native-fixture-";
    size_t fixture_prefix_length = strlen(fixture_prefix);
    if (strncmp(fixture_root, fixture_prefix, fixture_prefix_length) != 0 || fixture_length >= PATH_MAX ||
        !safe_random_suffix(fixture_root + fixture_prefix_length)) return failure("fixture-root-namespace", EINVAL);
    int fixture_descriptor = physical_directory(fixture_root);
    struct stat fixture_identity;
    if (fixture_descriptor < 0 || fstat(fixture_descriptor, &fixture_identity) != 0 ||
        fixture_identity.st_uid != expected_owner() || (fixture_identity.st_mode & 07777) != 0700) {
        if (fixture_descriptor >= 0) close(fixture_descriptor);
        return failure("fixture-root-authority", EPERM);
    }
    close(fixture_descriptor);
    if (argc >= 6 && strcmp(argv[3], "--fixture-fault") == 0) {
        fixture_fault = argv[4];
        if (strcmp(fixture_fault, "clockAfterSpawn") != 0 && strcmp(fixture_fault, "pauseBeforeSpawn") != 0 &&
            strcmp(fixture_fault, "destinationBeforeRename") != 0 && strcmp(fixture_fault, "aclLookupFailure") != 0 &&
            strcmp(fixture_fault, "localHomeMissing") != 0 && strcmp(fixture_fault, "localHomeAmbiguous") != 0 &&
            strcmp(fixture_fault, "localHomeMismatch") != 0 && strcmp(fixture_fault, "localHomeTimeout") != 0 &&
            strcmp(fixture_fault, "catalogWALGrow") != 0 && strcmp(fixture_fault, "catalogWALReplace") != 0)
            return failure("fixture-fault", EINVAL);
        argc -= 4; argv += 4;
    } else {
        argc -= 2; argv += 2;
    }
#else
    if (geteuid() != 0) return failure("administrator-required", EPERM);
#endif
    if (argc >= 2 && strcmp(argv[1], "rename-directory") == 0) return rename_directory(argc - 1, argv + 1);
    if (argc >= 2 && strcmp(argv[1], "helper-help") == 0) return helper_help(argc - 1, argv + 1);
    if (argc >= 2 && strcmp(argv[1], "catalog-preflight") == 0) return catalog_preflight(argc - 1, argv + 1);
    fprintf(stderr, "Usage: product-migration-native --identity | rename-directory SOURCE DEST DEV INO UID GID MODE | helper-help EXACT_HELPER EMPTY_PRIVATE_LOG\n");
    return EX_USAGE;
}
