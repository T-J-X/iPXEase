#include "IPXeaseLocalTestSupervisorCore.h"

#include <string.h>

static bool hex_character(char value) {
    return (value >= '0' && value <= '9') || (value >= 'a' && value <= 'f') ||
           (value >= 'A' && value <= 'F');
}

bool ipx_guardian_nonce_valid(const char *value) {
    if (!value || strlen(value) != 36) return false;
    for (size_t index = 0; index < 36; ++index) {
        bool separator = index == 8 || index == 13 || index == 18 || index == 23;
        if (separator ? value[index] != '-' : !hex_character(value[index])) return false;
    }
    return true;
}

bool ipx_guardian_digest_valid(const char *value, size_t minimum_bytes, size_t maximum_bytes) {
    if (!value || minimum_bytes > maximum_bytes) return false;
    size_t length = strlen(value);
    if (length % 2 != 0 || length / 2 < minimum_bytes || length / 2 > maximum_bytes) return false;
    for (size_t index = 0; index < length; ++index) if (!hex_character(value[index])) return false;
    return true;
}

bool ipx_guardian_identity_equal(ipx_guardian_process_identity expected,
                                 ipx_guardian_process_identity observed) {
    return expected.pid > 1 && expected.birth_seconds > 0 &&
           expected.birth_microseconds < 1000000 &&
           expected.pid == observed.pid && expected.parent_pid == observed.parent_pid &&
           expected.effective_uid == observed.effective_uid &&
           expected.birth_seconds == observed.birth_seconds &&
           expected.birth_microseconds == observed.birth_microseconds;
}

int ipx_guardian_line_append(ipx_guardian_line *line, unsigned char byte) {
    if (!line || line->failed) return -1;
    if (byte == '\n') {
        if (line->count == 0) { line->failed = true; return -1; }
        return 1;
    }
    if ((byte < 0x20 && byte != '\t') || byte > 0x7e ||
        line->count >= IPX_GUARDIAN_MAXIMUM_LINE - 1) {
        line->failed = true;
        return -1;
    }
    line->bytes[line->count++] = (char)byte;
    return 0;
}

void ipx_guardian_line_reset(ipx_guardian_line *line) {
    if (line) memset(line, 0, sizeof(*line));
}

ipx_guardian_command ipx_guardian_parse_command(const char *bytes, size_t count,
                                               const char *expected_nonce) {
    if (!bytes || !ipx_guardian_nonce_valid(expected_nonce)) return IPX_GUARDIAN_COMMAND_INVALID;
    const char *verbs[] = { "EXECUTE\t", "STOP\t" };
    const ipx_guardian_command values[] = { IPX_GUARDIAN_COMMAND_EXECUTE, IPX_GUARDIAN_COMMAND_STOP };
    for (size_t index = 0; index < 2; ++index) {
        size_t prefix = strlen(verbs[index]);
        if (count == prefix + 36 && memcmp(bytes, verbs[index], prefix) == 0 &&
            memcmp(bytes + prefix, expected_nonce, 36) == 0) return values[index];
    }
    return IPX_GUARDIAN_COMMAND_INVALID;
}

ipx_guardian_command ipx_guardian_merge_command(ipx_guardian_command previous, ipx_guardian_command next) {
    if (previous == IPX_GUARDIAN_COMMAND_INVALID || next == IPX_GUARDIAN_COMMAND_INVALID) return IPX_GUARDIAN_COMMAND_INVALID;
    if (previous == IPX_GUARDIAN_COMMAND_STOP || next == IPX_GUARDIAN_COMMAND_STOP) return IPX_GUARDIAN_COMMAND_STOP;
    if (previous == IPX_GUARDIAN_COMMAND_EXECUTE && next == IPX_GUARDIAN_COMMAND_EXECUTE) return IPX_GUARDIAN_COMMAND_INVALID;
    return next;
}

bool ipx_guardian_admit(ipx_guardian_admission *state, ipx_guardian_command command,
                       bool owner_alive, bool control_open, uint64_t now_milliseconds) {
    if (!state) return false;
    if (!owner_alive || !control_open || command == IPX_GUARDIAN_COMMAND_STOP ||
        command == IPX_GUARDIAN_COMMAND_INVALID || now_milliseconds >= state->hard_deadline_milliseconds ||
        (!state->execution_requested && now_milliseconds >= state->gate_deadline_milliseconds)) {
        state->stopping = true;
    }
    if (state->stopping || state->execution_requested || command != IPX_GUARDIAN_COMMAND_EXECUTE) return false;
    state->execution_requested = true;
    return true;
}

/* The byte hash does not detect a same-inode chmod/chown. Retain complete
 * execution metadata at descriptor, post-hash and final pathname fences. */
bool ipx_guardian_file_identity_equal(const struct stat *expected, const struct stat *observed) {
    return expected && observed && S_ISREG(expected->st_mode) && S_ISREG(observed->st_mode) &&
        !(expected->st_mode & (S_ISUID | S_ISGID)) && !(observed->st_mode & (S_ISUID | S_ISGID)) &&
        expected->st_nlink == 1 && observed->st_nlink == 1 &&
        expected->st_dev == observed->st_dev && expected->st_ino == observed->st_ino &&
        expected->st_size == observed->st_size && expected->st_mode == observed->st_mode &&
        expected->st_uid == observed->st_uid && expected->st_gid == observed->st_gid &&
        expected->st_mtimespec.tv_sec == observed->st_mtimespec.tv_sec &&
        expected->st_mtimespec.tv_nsec == observed->st_mtimespec.tv_nsec &&
        expected->st_ctimespec.tv_sec == observed->st_ctimespec.tv_sec &&
        expected->st_ctimespec.tv_nsec == observed->st_ctimespec.tv_nsec;
}
