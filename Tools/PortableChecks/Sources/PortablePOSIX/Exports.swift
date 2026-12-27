@_exported import Glibc

// LocalRecipeArchiveReader compares file timestamps. Linux uses
// different field names for the same values.
public extension stat {
    var st_mtimespec: timespec { st_mtim }
    var st_ctimespec: timespec { st_ctim }
}
