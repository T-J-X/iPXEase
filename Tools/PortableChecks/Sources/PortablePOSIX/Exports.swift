@_exported import Glibc

// ServiceEventJournalTests compares the stat timestamps before and after
// migration refusals. Linux uses different field names for the same values.
public extension stat {
    var st_mtimespec: timespec { st_mtim }
    var st_ctimespec: timespec { st_ctim }
}
