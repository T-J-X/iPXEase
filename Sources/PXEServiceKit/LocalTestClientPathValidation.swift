/// Checks the exact absolute spelling only. Filesystem authority comes from
/// the caller's descriptor-based O_NOFOLLOW walk and retained identities.
/// Foundation path normalization can rewrite physical /private paths to
/// symlink aliases, so it must not participate in this lexical check.
enum LocalTestClientPathValidation {
    static func absolute(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path != "/", path.utf8.count <= 4_095,
              !path.utf8.contains(0), !path.utf8.contains(10), !path.utf8.contains(13) else {
            return false
        }
        return path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
            .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
