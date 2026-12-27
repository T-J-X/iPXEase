use crate::media_binding::MediaBindingObservation;
use sha2::{Digest, Sha256};
use std::{
    env,
    fs::{self, File, Metadata, OpenOptions},
    io::{Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
};

pub(super) const DIAGNOSTIC_PATH: &str = r"X:\PXEaseSetupLogs\PXEaseSMBSourceDiagnostic.txt";

const MAX_TREE_ENTRIES: usize = 4_096;
const INSTALL_IMAGE_RANGE_BYTES: u64 = 4_096;
const REPRESENTATIVE_FILE_BYTES: u64 = 64 * 1_024;

#[derive(Debug, Clone, PartialEq, Eq)]
struct TreeObservation {
    traversal: TreeTraversal,
    entry_count: usize,
    directory_count: usize,
    file_count: usize,
    byte_count: u64,
    root_attributes: u32,
    digest: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TreeTraversal {
    Recursive,
    TopLevel,
}

impl TreeTraversal {
    fn label(self) -> &'static str {
        match self {
            Self::Recursive => "recursive",
            Self::TopLevel => "top-level",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct RangeObservation {
    offset: u64,
    byte_count: usize,
    sha256: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct FileObservation {
    byte_count: u64,
    attributes: u32,
    ranges: Vec<RangeObservation>,
}

struct Reporter {
    file: File,
}

impl Reporter {
    fn create() -> Result<Self, String> {
        let path = Path::new(DIAGNOSTIC_PATH);
        let parent = path
            .parent()
            .ok_or("the protected SMB verification path has no parent")?;
        fs::create_dir_all(parent)
            .map_err(|error| format_io_error("create-diagnostic-directory", parent, &error))?;
        let file = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(path)
            .map_err(|error| format_io_error("create-diagnostic-report", path, &error))?;
        Ok(Self { file })
    }

    fn append() -> Result<Self, String> {
        let path = Path::new(DIAGNOSTIC_PATH);
        let file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .map_err(|error| format_io_error("append-diagnostic-report", path, &error))?;
        Ok(Self { file })
    }

    fn line(&mut self, message: &str) -> Result<(), String> {
        println!("{message}");
        writeln!(self.file, "{message}")
            .and_then(|_| self.file.flush())
            .map_err(|error| {
                format_io_error(
                    "write-diagnostic-report",
                    Path::new(DIAGNOSTIC_PATH),
                    &error,
                )
            })
    }

    fn io_failure(&mut self, operation: &str, path: &Path, error: &std::io::Error) -> String {
        let message = format_io_error(operation, path, error);
        let _ = self.line(&format!("operation-result=FAIL {message}"));
        message
    }
}

pub(super) fn run_mapped_and_unc_comparison(
    mapped_drive: &str,
    unc_root: &str,
    mapped_remote: &str,
) -> Result<(), String> {
    let mut reporter = Reporter::create()?;
    reporter.line("PXEase protected-SMB source verification v1")?;
    let current_directory = env::current_dir()
        .map_err(|error| reporter.io_failure("query-current-directory", Path::new("."), &error))?;
    reporter.line(&format!(
        "launch-context current-directory=[{}] current-drive=[{}]",
        current_directory.display(),
        current_directory
            .components()
            .next()
            .map(|component| component.as_os_str().to_string_lossy())
            .unwrap_or_default()
    ))?;
    reporter.line(&format!(
        "network-provider-mapping local=[{mapped_drive}] remote=[{mapped_remote}] credentials=not-recorded"
    ))?;

    let mapped_root = PathBuf::from(format!("{mapped_drive}\\"));
    let unc_root = PathBuf::from(unc_root);
    let result = compare_source_layouts(&mapped_root, &unc_root, &mut reporter);
    match result {
        Ok(()) => {
            reporter.line(
                "diagnostic-stage-result=PASS stage=mapped-versus-unc both-identities-match",
            )?;
            Ok(())
        }
        Err(message) => {
            let _ = reporter.line(&format!(
                "diagnostic-stage-result=FAIL stage=mapped-versus-unc reason=[{message}]"
            ));
            Err(message)
        }
    }
}

fn confirm_mapped_image_absent(
    mapped_image: &Path,
    observation: std::io::Result<Metadata>,
    reporter: &mut Reporter,
) -> Result<(), String> {
    match observation {
        Ok(_) => {
            let message = format!(
                "mapped drive remained file-visible after detach path=[{}]",
                mapped_image.display()
            );
            reporter.line(&format!("operation-result=FAIL {message}"))?;
            return Err(message);
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            reporter.line(&format!(
                "mapped-drive-visibility=absent path=[{}] win32-status={} error-kind={:?}",
                mapped_image.display(),
                error.raw_os_error().unwrap_or(-1),
                error.kind()
            ))?;
        }
        Err(error) => {
            return Err(reporter.io_failure("query-detached-drive-visibility", mapped_image, &error));
        }
    }
    Ok(())
}

pub(super) fn verify_deviceless_unc_after_detach(
    mapped_drive: &str,
    unc_root: &str,
) -> Result<(), String> {
    let mut reporter = Reporter::append()?;
    reporter.line(
        "drive-detach network-provider-state=not-connected force=false deviceless-unc=retained",
    )?;
    let mapped_image = PathBuf::from(format!("{mapped_drive}\\sources\\install.wim"));
    let unc_root = PathBuf::from(unc_root);
    let visibility = fs::metadata(&mapped_image);
    let result = confirm_mapped_image_absent(&mapped_image, visibility, &mut reporter)
        .and_then(|()| verify_post_detach_unc(&unc_root, &mut reporter));
    match result {
        Ok(()) => {
            reporter.line(
                "diagnostic-stage-result=PASS stage=deviceless-unc-after-detach authenticated-unc=ready-for-setup",
            )?;
            Ok(())
        }
        Err(message) => {
            let _ = reporter.line(&format!(
                "diagnostic-result=FAIL stage=deviceless-unc-after-detach reason=[{message}]"
            ));
            Err(message)
        }
    }
}

pub(super) fn record_local_media_binding(
    observation: &MediaBindingObservation,
) -> Result<(), String> {
    let mut reporter = Reporter::append()?;
    reporter.line(&format!(
        "local-media-binding result=PASS container=[{}] media-root=[{}] setuphost-sha256={} marker-sha256={} attachment=read-only-permanent-lifetime install-image=protected-unc-only",
        observation.container_path.display(),
        observation.media_root,
        observation.setup_host_sha256,
        observation.marker_sha256
    ))?;
    reporter.line(
        "diagnostic-result=PASS temporary-drive=detached authenticated-unc=ready-for-setup local-media-layout=ready install-image=protected-unc-only",
    )
}

fn compare_source_layouts(
    mapped_root: &Path,
    unc_root: &Path,
    reporter: &mut Reporter,
) -> Result<(), String> {
    reporter.line(
        "diagnostic-policy boot-and-efi=recursive sources=top-level required-setup-files=explicit remote-media-layout=not-consumed",
    )?;
    for (directory, traversal) in [
        ("Boot", TreeTraversal::Recursive),
        ("Efi", TreeTraversal::Recursive),
        ("Sources", TreeTraversal::TopLevel),
    ] {
        let relative = Path::new(directory);
        let mapped = observe_tree("mapped", &mapped_root.join(relative), traversal, reporter)?;
        let unc = observe_tree("unc", &unc_root.join(relative), traversal, reporter)?;
        if mapped != unc {
            return Err(format!(
                "directory observations differ for [{directory}] mapped={mapped:?} unc={unc:?}"
            ));
        }
        reporter.line(&format!(
            "directory-comparison=PASS relative=[{directory}] traversal={} digest={} entries={} bytes={}",
            traversal.label(), mapped.digest, mapped.entry_count, mapped.byte_count
        ))?;
    }

    for relative in [
        PathBuf::from("setup.exe"),
        PathBuf::from("boot").join("bcd"),
        PathBuf::from("efi").join("boot").join("bootx64.efi"),
    ] {
        compare_file(mapped_root, unc_root, &relative, false, reporter)?;
    }
    compare_file(
        mapped_root,
        unc_root,
        &PathBuf::from("sources").join("install.wim"),
        true,
        reporter,
    )?;
    Ok(())
}

fn verify_post_detach_unc(unc_root: &Path, reporter: &mut Reporter) -> Result<(), String> {
    let _ = observe_tree(
        "unc-after-detach",
        &unc_root.join("Sources"),
        TreeTraversal::TopLevel,
        reporter,
    )?;
    for relative in [
        PathBuf::from("setup.exe"),
        PathBuf::from("boot").join("bcd"),
    ] {
        let _ = observe_file(
            "unc-after-detach",
            &unc_root.join(&relative),
            false,
            reporter,
        )?;
    }
    let _ = observe_file(
        "unc-after-detach",
        &unc_root.join("sources").join("install.wim"),
        true,
        reporter,
    )?;
    Ok(())
}

fn compare_file(
    mapped_root: &Path,
    unc_root: &Path,
    relative: &Path,
    install_image: bool,
    reporter: &mut Reporter,
) -> Result<(), String> {
    let mapped = observe_file(
        "mapped",
        &mapped_root.join(relative),
        install_image,
        reporter,
    )?;
    let unc = observe_file("unc", &unc_root.join(relative), install_image, reporter)?;
    if mapped != unc {
        return Err(format!(
            "file observations differ for [{}] mapped={mapped:?} unc={unc:?}",
            relative.display()
        ));
    }
    reporter.line(&format!(
        "file-comparison=PASS relative=[{}] bytes={} attributes=0x{:08x} ranges={}",
        relative.display(),
        mapped.byte_count,
        mapped.attributes,
        mapped.ranges.len()
    ))?;
    Ok(())
}

// Enforce the shared tree budget during enumeration, before buffering or sorting.
fn collect_directory_entries(
    directory: &Path,
    iterator: impl Iterator<Item = std::io::Result<fs::DirEntry>>,
    remaining: usize,
    reporter: &mut Reporter,
) -> Result<Vec<fs::DirEntry>, String> {
    let mut entries = Vec::new();
    for entry in iterator {
        let entry = entry
            .map_err(|error| reporter.io_failure("read-directory-entry", directory, &error))?;
        if entries.len() == remaining {
            let message = format!(
                "bounded directory walk exceeded {MAX_TREE_ENTRIES} entries at path=[{}]",
                entry.path().display()
            );
            reporter.line(&format!("operation-result=FAIL {message}"))?;
            return Err(message);
        }
        entries.push(entry);
    }
    entries.sort_by_key(|entry| entry.file_name().to_string_lossy().to_ascii_lowercase());
    Ok(entries)
}

fn observe_tree(
    identity: &str,
    root: &Path,
    traversal: TreeTraversal,
    reporter: &mut Reporter,
) -> Result<TreeObservation, String> {
    let root_metadata = fs::metadata(root)
        .map_err(|error| reporter.io_failure("query-directory-metadata", root, &error))?;
    if !root_metadata.is_dir() {
        let message = format!(
            "source layout path is not a directory path=[{}]",
            root.display()
        );
        reporter.line(&format!("operation-result=FAIL {message}"))?;
        return Err(message);
    }

    let mut stack = vec![root.to_path_buf()];
    let mut records = Vec::new();
    let mut directory_count = 0usize;
    let mut file_count = 0usize;
    let mut byte_count = 0u64;
    while let Some(directory) = stack.pop() {
        let iterator = fs::read_dir(&directory)
            .map_err(|error| reporter.io_failure("enumerate-directory", &directory, &error))?;
        let entries = collect_directory_entries(
            &directory,
            iterator,
            MAX_TREE_ENTRIES - records.len(),
            reporter,
        )?;
        for entry in entries {
            let path = entry.path();
            let file_type = entry
                .file_type()
                .map_err(|error| reporter.io_failure("query-entry-type", &path, &error))?;
            let metadata = entry
                .metadata()
                .map_err(|error| reporter.io_failure("query-entry-metadata", &path, &error))?;
            let relative = path.strip_prefix(root).map_err(|_| {
                format!(
                    "directory walker escaped its source root path=[{}]",
                    path.display()
                )
            })?;
            let kind = if file_type.is_dir() {
                directory_count += 1;
                if traversal == TreeTraversal::Recursive {
                    stack.push(path.clone());
                }
                "directory"
            } else if file_type.is_file() {
                file_count += 1;
                byte_count = byte_count.checked_add(metadata.len()).ok_or_else(|| {
                    "source layout byte count overflowed its diagnostic bound".to_owned()
                })?;
                "file"
            } else {
                "other"
            };
            records.push(format!(
                "{kind}\t{}\t{}\t{:08x}",
                relative.to_string_lossy(),
                metadata.len(),
                metadata_attributes(&metadata)
            ));
        }
    }
    records.sort();
    let mut digest = Sha256::new();
    for record in &records {
        digest.update(record.as_bytes());
        digest.update(b"\n");
    }
    let observation = TreeObservation {
        traversal,
        entry_count: records.len(),
        directory_count,
        file_count,
        byte_count,
        root_attributes: metadata_attributes(&root_metadata),
        digest: lowercase_hex(&digest.finalize()),
    };
    reporter.line(&format!(
        "directory-observation identity={identity} path=[{}] result=PASS traversal={} entries={} directories={} files={} bytes={} root-attributes=0x{:08x} digest={}",
        root.display(),
        observation.traversal.label(),
        observation.entry_count,
        observation.directory_count,
        observation.file_count,
        observation.byte_count,
        observation.root_attributes,
        observation.digest
    ))?;
    Ok(observation)
}

fn observe_file(
    identity: &str,
    path: &Path,
    install_image: bool,
    reporter: &mut Reporter,
) -> Result<FileObservation, String> {
    let metadata = fs::metadata(path)
        .map_err(|error| reporter.io_failure("query-file-metadata", path, &error))?;
    if !metadata.is_file() || metadata.len() == 0 {
        let message = format!(
            "source probe is not a non-empty regular file path=[{}]",
            path.display()
        );
        reporter.line(&format!("operation-result=FAIL {message}"))?;
        return Err(message);
    }
    let chunk_size = if install_image {
        INSTALL_IMAGE_RANGE_BYTES
    } else {
        metadata.len().min(REPRESENTATIVE_FILE_BYTES)
    };
    let offsets = if install_image {
        range_offsets(metadata.len(), chunk_size)
    } else {
        vec![0]
    };
    let mut file = File::open(path)
        .map_err(|error| reporter.io_failure("open-file-for-read", path, &error))?;
    let mut ranges = Vec::with_capacity(offsets.len());
    for offset in offsets {
        file.seek(SeekFrom::Start(offset))
            .map_err(|error| reporter.io_failure("seek-file-range", path, &error))?;
        let bytes_to_read = chunk_size.min(metadata.len() - offset) as usize;
        let mut bytes = vec![0u8; bytes_to_read];
        file.read_exact(&mut bytes)
            .map_err(|error| reporter.io_failure("read-file-range", path, &error))?;
        let sha256 = lowercase_hex(&Sha256::digest(&bytes));
        bytes.fill(0);
        reporter.line(&format!(
            "file-range identity={identity} path=[{}] result=PASS offset={offset} bytes={bytes_to_read} sha256={sha256}",
            path.display()
        ))?;
        ranges.push(RangeObservation {
            offset,
            byte_count: bytes_to_read,
            sha256,
        });
    }
    Ok(FileObservation {
        byte_count: metadata.len(),
        attributes: metadata_attributes(&metadata),
        ranges,
    })
}

fn range_offsets(file_size: u64, chunk_size: u64) -> Vec<u64> {
    if file_size <= chunk_size {
        return vec![0];
    }
    let middle = (file_size / 2).saturating_sub(chunk_size / 2);
    let end = file_size - chunk_size;
    let mut offsets = vec![0, middle, end];
    offsets.sort_unstable();
    offsets.dedup();
    offsets
}

fn format_io_error(operation: &str, path: &Path, error: &std::io::Error) -> String {
    format!(
        "operation={operation} path=[{}] win32-status={} error-kind={:?}",
        path.display(),
        error.raw_os_error().unwrap_or(-1),
        error.kind()
    )
}

fn lowercase_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut value = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        value.push(HEX[(byte >> 4) as usize] as char);
        value.push(HEX[(byte & 0x0f) as usize] as char);
    }
    value
}

#[cfg(windows)]
fn metadata_attributes(metadata: &Metadata) -> u32 {
    use std::os::windows::fs::MetadataExt;
    metadata.file_attributes()
}

#[cfg(not(windows))]
fn metadata_attributes(_metadata: &Metadata) -> u32 {
    0
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn install_image_ranges_cover_beginning_middle_and_end() {
        let size = 4_332_322_774u64;
        let offsets = range_offsets(size, INSTALL_IMAGE_RANGE_BYTES);
        assert_eq!(offsets.len(), 3);
        assert_eq!(offsets[0], 0);
        assert_eq!(offsets[1], size / 2 - INSTALL_IMAGE_RANGE_BYTES / 2);
        assert_eq!(offsets[2], size - INSTALL_IMAGE_RANGE_BYTES);
    }

    #[test]
    fn short_file_range_is_not_duplicated() {
        assert_eq!(range_offsets(1, INSTALL_IMAGE_RANGE_BYTES), vec![0]);
        assert_eq!(
            range_offsets(INSTALL_IMAGE_RANGE_BYTES, INSTALL_IMAGE_RANGE_BYTES),
            vec![0]
        );
    }

    fn diagnostic_fixture(label: &str) -> (PathBuf, Reporter) {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .expect("test clock must follow the Unix epoch")
            .as_nanos();
        let fixture = env::temp_dir().join(format!(
            "pxease-source-diagnostic-{label}-{}-{nonce}",
            std::process::id()
        ));
        fs::create_dir(&fixture).unwrap();
        let file = File::create_new(fixture.join("report.txt")).unwrap();
        (fixture, Reporter { file })
    }

    #[test]
    fn only_not_found_confirms_the_mapped_image_is_absent() {
        use std::io::{Error, ErrorKind};

        let (fixture, mut reporter) = diagnostic_fixture("visibility");
        let path = fixture.join("report.txt");
        assert!(confirm_mapped_image_absent(&path, fs::metadata(&path), &mut reporter).is_err());
        for kind in [
            ErrorKind::PermissionDenied,
            ErrorKind::TimedOut,
            ErrorKind::Interrupted,
        ] {
            let result = confirm_mapped_image_absent(&path, Err(Error::from(kind)), &mut reporter);
            let error = result.unwrap_err();
            assert!(error.contains("query-detached-drive-visibility"));
        }
        let absent = fixture.join("missing");
        confirm_mapped_image_absent(&absent, fs::metadata(&absent), &mut reporter).unwrap();
        drop(reporter);
        let log = fs::read_to_string(path).unwrap();
        fs::remove_dir_all(fixture).unwrap();
        assert_eq!(log.matches("mapped-drive-visibility=absent").count(), 1);
        assert_eq!(log.matches("operation-result=FAIL").count(), 4);
    }

    #[test]
    fn enumeration_stops_at_the_first_excess_entry() {
        let (fixture, mut reporter) = diagnostic_fixture("limit");
        fs::write(fixture.join("another.txt"), b"fixture").unwrap();
        let entries = || fs::read_dir(&fixture).unwrap();
        let exact = collect_directory_entries(&fixture, entries(), 2, &mut reporter).unwrap();
        assert_eq!(exact.len(), 2);
        drop(exact);

        // A later enumeration error must never be reached after exhausting the budget.
        let late_failure = Err(std::io::Error::other("enumerated past the bound"));
        let result = collect_directory_entries(
            &fixture,
            entries().chain([late_failure]),
            1,
            &mut reporter,
        );
        assert!(result.unwrap_err().contains("bounded directory walk exceeded"));
        let empty = collect_directory_entries(&fixture, entries().take(0), 0, &mut reporter);
        assert!(empty.unwrap().is_empty());
        let full = collect_directory_entries(&fixture, entries(), 0, &mut reporter);
        assert!(full.unwrap_err().contains("bounded directory walk exceeded"));

        // An error inside the budget must still be reported.
        let unreadable = [Err(std::io::Error::other("failed read"))];
        let within = collect_directory_entries(&fixture, unreadable.into_iter(), 1, &mut reporter);
        assert!(within.unwrap_err().contains("read-directory-entry"));
        drop(reporter);
        fs::remove_dir_all(fixture).unwrap();
    }

    #[test]
    fn top_level_observation_does_not_descend_into_optional_media_directories() {
        let (fixture, mut reporter) = diagnostic_fixture("traversal");
        let layout = fixture.join("layout");
        let nested = layout.join("replacementmanifests");
        fs::create_dir_all(&nested).expect("create diagnostic traversal fixture");
        fs::write(layout.join("install.wim"), b"wim").expect("write top-level fixture");
        fs::write(nested.join("optional.man"), b"manifest").expect("write nested fixture");

        let top_level = observe_tree(
            "test-top-level",
            &layout,
            TreeTraversal::TopLevel,
            &mut reporter,
        )
        .expect("observe top-level layout");
        let recursive = observe_tree(
            "test-recursive",
            &layout,
            TreeTraversal::Recursive,
            &mut reporter,
        )
        .expect("observe recursive layout");

        assert_eq!(top_level.traversal, TreeTraversal::TopLevel);
        assert_eq!(top_level.entry_count, 2);
        assert_eq!(top_level.directory_count, 1);
        assert_eq!(top_level.file_count, 1);
        assert_eq!(top_level.byte_count, 3);
        assert_eq!(recursive.traversal, TreeTraversal::Recursive);
        assert_eq!(recursive.entry_count, 3);
        assert_eq!(recursive.directory_count, 1);
        assert_eq!(recursive.file_count, 2);
        assert_eq!(recursive.byte_count, 11);

        drop(reporter);
        fs::remove_dir_all(&fixture).expect("remove diagnostic traversal fixture");
    }
}
