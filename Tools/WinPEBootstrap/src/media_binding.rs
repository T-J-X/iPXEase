#[cfg(windows)]
use sha2::{Digest, Sha256};
use std::path::PathBuf;
#[cfg(windows)]
use std::{fs, fs::File, io::Read, path::Path};

const MAXIMUM_CONTAINER_BYTES: u64 = 1_024 * 1_024 * 1_024;
const MINIMUM_ISO_BYTES: u64 = 34 * 1_024;
const CANONICAL_CONTAINER_FILENAME: &str = "pxease-media.iso";
#[cfg(any(windows, test))]
const WIMBOOT_INJECT_DIRECTORY: &str = r"X:\Windows\System32";

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct ExpectedMediaBinding {
    pub filename: String,
    pub container_bytes: u64,
    pub container_sha256: String,
    pub marker_bytes: u64,
    pub marker_sha256: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct MediaBindingObservation {
    pub container_path: PathBuf,
    pub media_root: String,
    pub setup_host_sha256: String,
    pub marker_sha256: String,
}

impl ExpectedMediaBinding {
    pub(super) fn validate(&self) -> Result<(), String> {
        if self.filename != CANONICAL_CONTAINER_FILENAME
            || self.filename.to_ascii_lowercase().ends_with(".wim")
            || self.container_bytes < MINIMUM_ISO_BYTES
            || self.container_bytes > MAXIMUM_CONTAINER_BYTES
            || !self.container_bytes.is_multiple_of(2_048)
            || self.marker_bytes == 0
            || self.marker_bytes > 4_096
            || !is_lowercase_sha256(&self.container_sha256)
            || !is_lowercase_sha256(&self.marker_sha256)
        {
            return Err("the local Windows media-binding contract is not canonical".into());
        }
        Ok(())
    }
}

#[cfg(any(windows, test))]
fn canonical_container_path(expected: &ExpectedMediaBinding) -> PathBuf {
    PathBuf::from(format!(
        r"{}\{}",
        WIMBOOT_INJECT_DIRECTORY, expected.filename
    ))
}

#[cfg(windows)]
pub(super) fn attach_and_verify(
    expected: &ExpectedMediaBinding,
) -> Result<MediaBindingObservation, String> {
    use std::{
        thread,
        time::{Duration, Instant},
    };

    expected.validate()?;
    let container_path = locate_container(expected)?;
    let x_setup_host = Path::new(r"X:\Sources\SetupHost.exe");
    let setup_host_metadata = fs::metadata(x_setup_host)
        .map_err(|error| format!("the local SetupHost identity is unavailable ({error})"))?;
    if !setup_host_metadata.is_file() || setup_host_metadata.len() == 0 {
        return Err("the local SetupHost identity is not a non-empty regular file".into());
    }
    let setup_host_sha256 = sha256_file(x_setup_host)?;

    let handle = open_iso(&container_path)?;
    let attach_status = unsafe {
        AttachVirtualDisk(
            handle,
            std::ptr::null(),
            ATTACH_VIRTUAL_DISK_FLAG_READ_ONLY | ATTACH_VIRTUAL_DISK_FLAG_PERMANENT_LIFETIME,
            0,
            &AttachVirtualDiskParameters {
                version: ATTACH_VIRTUAL_DISK_VERSION_1,
                reserved: 0,
            },
            std::ptr::null_mut(),
        )
    };
    if attach_status != ERROR_SUCCESS {
        unsafe {
            let _ = CloseHandle(handle);
        }
        return Err(format!(
            "Windows could not attach the read-only local Setup media layout (status={attach_status})"
        ));
    }

    let deadline = Instant::now() + Duration::from_secs(30);
    let mut observation = None;
    while Instant::now() < deadline {
        match locate_attached_media_root(expected, &container_path, &setup_host_sha256) {
            Ok(Some(found)) => {
                observation = Some(found);
                break;
            }
            Ok(None) => thread::sleep(Duration::from_millis(250)),
            Err(message) => {
                detach_and_close(handle);
                return Err(message);
            }
        }
    }
    let Some(observation) = observation else {
        detach_and_close(handle);
        return Err(
            "Windows attached the local Setup media container but did not expose its qualified volume"
                .into(),
        );
    };
    if unsafe { CloseHandle(handle) } == 0 {
        detach_and_close(handle);
        return Err("Windows could not retain the local Setup media attachment".into());
    }
    Ok(observation)
}

#[cfg(not(windows))]
pub(super) fn attach_and_verify(
    expected: &ExpectedMediaBinding,
) -> Result<MediaBindingObservation, String> {
    expected.validate()?;
    Err("Local Windows media attachment is only available in the WinPE target".into())
}

#[cfg(windows)]
fn locate_container(expected: &ExpectedMediaBinding) -> Result<PathBuf, String> {
    let path = canonical_container_path(expected);
    let metadata = fs::metadata(&path).map_err(|error| {
        format!(
            "wimboot did not expose the canonical local Setup media container [{}] ({error})",
            path.display()
        )
    })?;
    if !metadata.is_file() {
        return Err(format!(
            "the canonical local Setup media container is not a regular file [{}]",
            path.display()
        ));
    }
    if metadata.len() != expected.container_bytes {
        return Err(format!(
            "the canonical local Setup media container has the wrong size [{}] expected={} observed={}",
            path.display(),
            expected.container_bytes,
            metadata.len()
        ));
    }
    let observed_sha256 = sha256_file(&path)?;
    if observed_sha256 != expected.container_sha256 {
        return Err(format!(
            "the canonical local Setup media container failed SHA-256 verification [{}]",
            path.display()
        ));
    }
    Ok(path)
}

#[cfg(windows)]
fn locate_attached_media_root(
    expected: &ExpectedMediaBinding,
    container_path: &Path,
    setup_host_sha256: &str,
) -> Result<Option<MediaBindingObservation>, String> {
    let mut matches = Vec::new();
    for letter in b'C'..=b'Y' {
        if letter == b'X' {
            continue;
        }
        let root = format!("{}:", letter as char);
        let root_path = PathBuf::from(format!("{root}\\"));
        if !root_path.join("Boot").is_dir()
            || !root_path.join("Efi").is_dir()
            || !root_path.join("Sources").is_dir()
        {
            continue;
        }
        let marker = root_path.join("Sources").join("install.wim");
        let Ok(marker_metadata) = fs::metadata(&marker) else {
            continue;
        };
        if !marker_metadata.is_file() || marker_metadata.len() != expected.marker_bytes {
            continue;
        }
        let marker_sha256 = sha256_file(&marker)?;
        if marker_sha256 != expected.marker_sha256 {
            continue;
        }
        let setup_host = root_path.join("Sources").join("SetupHost.exe");
        let Ok(setup_host_metadata) = fs::metadata(&setup_host) else {
            continue;
        };
        if !setup_host_metadata.is_file()
            || setup_host_metadata.len() == 0
            || sha256_file(&setup_host)? != setup_host_sha256
        {
            continue;
        }
        if root_path.join("Sources").join("boot.wim").exists() {
            return Err("the local Setup media binding unexpectedly contains boot.wim".into());
        }
        matches.push(MediaBindingObservation {
            container_path: container_path.to_path_buf(),
            media_root: root,
            setup_host_sha256: setup_host_sha256.to_owned(),
            marker_sha256,
        });
    }
    if matches.len() > 1 {
        return Err("Windows exposed more than one exact local Setup media binding".into());
    }
    Ok(matches.pop())
}

#[cfg(windows)]
fn sha256_file(path: &Path) -> Result<String, String> {
    let mut file = File::open(path).map_err(|error| {
        format!(
            "could not open local media-binding file [{}] ({error})",
            path.display()
        )
    })?;
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; 1024 * 1024];
    loop {
        let count = file.read(&mut buffer).map_err(|error| {
            format!(
                "could not read local media-binding file [{}] ({error})",
                path.display()
            )
        })?;
        if count == 0 {
            break;
        }
        hasher.update(&buffer[..count]);
    }
    buffer.fill(0);
    Ok(lowercase_hex(&hasher.finalize()))
}

fn is_lowercase_sha256(value: &str) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
}

#[cfg(windows)]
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
fn open_iso(path: &Path) -> Result<*mut std::ffi::c_void, String> {
    let mut wide_path: Vec<u16> = path
        .as_os_str()
        .to_string_lossy()
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let mut handle = std::ptr::null_mut();
    let status = unsafe {
        OpenVirtualDisk(
            &VirtualStorageType {
                device_id: VIRTUAL_STORAGE_TYPE_DEVICE_ISO,
                vendor_id: VIRTUAL_STORAGE_TYPE_VENDOR_MICROSOFT,
            },
            wide_path.as_ptr(),
            VIRTUAL_DISK_ACCESS_ATTACH_RO | VIRTUAL_DISK_ACCESS_DETACH,
            OPEN_VIRTUAL_DISK_FLAG_NONE,
            &OpenVirtualDiskParameters {
                version: OPEN_VIRTUAL_DISK_VERSION_1,
                rw_depth: 1,
            },
            &mut handle,
        )
    };
    wide_path.fill(0);
    if status != ERROR_SUCCESS || handle.is_null() {
        return Err(format!(
            "Windows could not open the local Setup ISO container (status={status})"
        ));
    }
    Ok(handle)
}

#[cfg(windows)]
fn detach_and_close(handle: *mut std::ffi::c_void) {
    unsafe {
        let _ = DetachVirtualDisk(handle, 0, 0);
        let _ = CloseHandle(handle);
    }
}

#[cfg(windows)]
#[repr(C)]
#[derive(Clone, Copy)]
struct Guid {
    data1: u32,
    data2: u16,
    data3: u16,
    data4: [u8; 8],
}

#[cfg(windows)]
#[repr(C)]
struct VirtualStorageType {
    device_id: u32,
    vendor_id: Guid,
}

#[cfg(windows)]
#[repr(C)]
struct OpenVirtualDiskParameters {
    version: u32,
    rw_depth: u32,
}

#[cfg(windows)]
#[repr(C)]
struct AttachVirtualDiskParameters {
    version: u32,
    reserved: u32,
}

#[cfg(windows)]
const ERROR_SUCCESS: u32 = 0;
#[cfg(windows)]
const VIRTUAL_STORAGE_TYPE_DEVICE_ISO: u32 = 1;
#[cfg(windows)]
const VIRTUAL_STORAGE_TYPE_VENDOR_MICROSOFT: Guid = Guid {
    data1: 0xec98_4aec,
    data2: 0xa0f9,
    data3: 0x47e9,
    data4: [0x90, 0x1f, 0x71, 0x41, 0x5a, 0x66, 0x34, 0x5b],
};
#[cfg(windows)]
const VIRTUAL_DISK_ACCESS_ATTACH_RO: u32 = 0x0001_0000;
#[cfg(windows)]
const VIRTUAL_DISK_ACCESS_DETACH: u32 = 0x0004_0000;
#[cfg(windows)]
const OPEN_VIRTUAL_DISK_FLAG_NONE: u32 = 0;
#[cfg(windows)]
const OPEN_VIRTUAL_DISK_VERSION_1: u32 = 1;
#[cfg(windows)]
const ATTACH_VIRTUAL_DISK_VERSION_1: u32 = 1;
#[cfg(windows)]
const ATTACH_VIRTUAL_DISK_FLAG_READ_ONLY: u32 = 0x0000_0001;
#[cfg(windows)]
const ATTACH_VIRTUAL_DISK_FLAG_PERMANENT_LIFETIME: u32 = 0x0000_0004;

#[cfg(windows)]
#[link(name = "virtdisk")]
unsafe extern "system" {
    fn OpenVirtualDisk(
        virtual_storage_type: *const VirtualStorageType,
        path: *const u16,
        virtual_disk_access_mask: u32,
        flags: u32,
        parameters: *const OpenVirtualDiskParameters,
        handle: *mut *mut std::ffi::c_void,
    ) -> u32;

    fn AttachVirtualDisk(
        virtual_disk_handle: *mut std::ffi::c_void,
        security_descriptor: *const std::ffi::c_void,
        flags: u32,
        provider_specific_flags: u32,
        parameters: *const AttachVirtualDiskParameters,
        overlapped: *mut std::ffi::c_void,
    ) -> u32;

    fn DetachVirtualDisk(
        virtual_disk_handle: *mut std::ffi::c_void,
        flags: u32,
        provider_specific_flags: u32,
    ) -> u32;
}

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn CloseHandle(object: *mut std::ffi::c_void) -> i32;
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn expected_binding_rejects_noncanonical_container() {
        let valid_hash = "0".repeat(64);
        let expected = ExpectedMediaBinding {
            filename: CANONICAL_CONTAINER_FILENAME.into(),
            container_bytes: 2_048 * 64,
            container_sha256: valid_hash.clone(),
            marker_bytes: 96,
            marker_sha256: valid_hash,
        };
        assert!(expected.validate().is_ok());

        let mut invalid = expected.clone();
        invalid.filename = "install.wim".into();
        assert!(invalid.validate().is_err());

        let mut excluded_by_wimboot = expected.clone();
        excluded_by_wimboot.filename = "pxease-media.iso.wim".into();
        assert!(excluded_by_wimboot.validate().is_err());

        let mut invalid = expected;
        invalid.container_bytes += 1;
        assert!(invalid.validate().is_err());
    }

    #[test]
    fn canonical_binding_uses_wimboot_injection_path() {
        let valid_hash = "0".repeat(64);
        let expected = ExpectedMediaBinding {
            filename: CANONICAL_CONTAINER_FILENAME.into(),
            container_bytes: 2_048 * 64,
            container_sha256: valid_hash.clone(),
            marker_bytes: 96,
            marker_sha256: valid_hash,
        };

        assert_eq!(
            canonical_container_path(&expected),
            PathBuf::from(r"X:\Windows\System32\pxease-media.iso")
        );
        assert!(!expected.filename.to_ascii_lowercase().ends_with(".wim"));
    }
}
