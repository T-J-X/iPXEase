#ifndef IPXEASE_LOCAL_TEST_SUPERVISOR_CORE_H
#define IPXEASE_LOCAL_TEST_SUPERVISOR_CORE_H

#include <stdbool.h>
#include <sys/stat.h>
#include <stddef.h>
#include <stdint.h>

enum { IPX_GUARDIAN_PROTOCOL_VERSION = 1, IPX_GUARDIAN_MAXIMUM_LINE = 512 };

typedef struct {
    int32_t pid;
    int32_t parent_pid;
    uint32_t effective_uid;
    uint64_t birth_seconds;
    uint64_t birth_microseconds;
} ipx_guardian_process_identity;

typedef enum {
    IPX_GUARDIAN_COMMAND_INVALID = -1,
    IPX_GUARDIAN_COMMAND_NONE = 0,
    IPX_GUARDIAN_COMMAND_EXECUTE = 1,
    IPX_GUARDIAN_COMMAND_STOP = 2
} ipx_guardian_command;

typedef struct {
    char bytes[IPX_GUARDIAN_MAXIMUM_LINE];
    size_t count;
    bool failed;
} ipx_guardian_line;

typedef struct {
    bool execution_requested;
    bool stopping;
    uint64_t gate_deadline_milliseconds;
    uint64_t hard_deadline_milliseconds;
} ipx_guardian_admission;

bool ipx_guardian_file_identity_equal(const struct stat *expected, const struct stat *observed);

bool ipx_guardian_nonce_valid(const char *value);
bool ipx_guardian_digest_valid(const char *value, size_t minimum_bytes, size_t maximum_bytes);
bool ipx_guardian_identity_equal(ipx_guardian_process_identity expected,
                                 ipx_guardian_process_identity observed);
/* Returns 1 for a complete line, 0 while incomplete, -1 for invalid/oversized input.
 * The completed bytes exclude LF. Call reset only after consuming a complete line. */
int ipx_guardian_line_append(ipx_guardian_line *line, unsigned char byte);
void ipx_guardian_line_reset(ipx_guardian_line *line);
ipx_guardian_command ipx_guardian_parse_command(const char *bytes, size_t count,
                                               const char *expected_nonce);
ipx_guardian_command ipx_guardian_merge_command(ipx_guardian_command previous,
                                               ipx_guardian_command next);
/* Returns true exactly once when Execute is admitted. Stop/EOF/owner loss/deadline
 * are sticky, including when Execute and cancellation occur in the same pass. */
bool ipx_guardian_admit(ipx_guardian_admission *state, ipx_guardian_command command,
                       bool owner_alive, bool control_open, uint64_t now_milliseconds);

#endif
