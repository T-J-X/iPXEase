use chacha20poly1305::{
    ChaCha20Poly1305, Nonce,
    aead::{Aead, KeyInit, Payload},
};
use hkdf::Hkdf;
use sha2::Sha256;
use std::{
    env,
    io::{Read, Write},
    net::{Ipv4Addr, SocketAddr, TcpStream},
    str::FromStr,
    thread,
    time::{Duration, Instant},
};
use x25519_dalek::{PublicKey, StaticSecret};
use zeroize::Zeroize;

mod media_binding;
mod source_diagnostic;
mod wire_contract;

const MAX_RESPONSE_BYTES: usize = 8 * 1024;
const BROKER_READY_TIMEOUT: Duration = Duration::from_secs(120);
const BROKER_CONNECT_ATTEMPT_TIMEOUT: Duration = Duration::from_secs(3);
const BROKER_CONNECT_RETRY_INTERVAL: Duration = Duration::from_secs(2);

struct Arguments {
    host: Ipv4Addr,
    port: u16,
    session: String,
    token: String,
    binding: String,
    server: Ipv4Addr,
    share: String,
    drive: String,
    media: String,
    media_bytes: u64,
    media_sha256: String,
    marker_bytes: u64,
    marker_sha256: String,
}

struct CredentialPayload {
    // The principal is consumed by the Windows-only WNetAddConnection2W
    // path. Keep it in the cross-platform decrypted payload so the non-Windows
    // host test build still exercises the same parser without a false warning.
    #[cfg_attr(not(windows), allow(dead_code))]
    principal: String,
    password: String,
    unc: String,
}

impl Drop for CredentialPayload {
    fn drop(&mut self) {
        self.password.zeroize();
    }
}

fn main() {
    if let Err(message) = run() {
        eprintln!("PXEase protected SMB handoff failed: {message}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let arguments = parse_arguments()?;
    let mut private_bytes = [0u8; 32];
    getrandom::fill(&mut private_bytes).map_err(|_| "WinPE could not create an ephemeral key")?;
    let private_key = StaticSecret::from(private_bytes);
    private_bytes.zeroize();
    let public_key = PublicKey::from(&private_key);

    let response = request_handoff(&arguments, public_key.as_bytes())?;
    let mut credentials = decrypt_response(&arguments, &private_key, &response)?;
    map_share(&arguments, &mut credentials)?;
    println!(
        "PXEase authenticated SMB source mapped to {}",
        arguments.drive
    );
    let handoff = (|| {
        let mapped_remote = query_mapped_remote_windows(&arguments.drive)?;
        if !mapped_remote
            .trim_end_matches('\\')
            .eq_ignore_ascii_case(credentials.unc.trim_end_matches('\\'))
        {
            return Err(
                "the authenticated drive mapping resolves to a different SMB source".into(),
            );
        }
        source_diagnostic::run_mapped_and_unc_comparison(
            &arguments.drive,
            &credentials.unc,
            &mapped_remote,
        )?;
        verify_smb_install_image_read_access(&arguments)?;
        println!(
            "PXEase authenticated SMB install image read access verified on {}",
            arguments.drive
        );
        verify_local_setup_execute_access()?;
        println!("PXEase local Windows Setup entry point execute access verified at X:\\setup.exe");

        detach_mapped_share_windows(&arguments.drive)?;
        source_diagnostic::verify_deviceless_unc_after_detach(&arguments.drive, &credentials.unc)?;
        let media = media_binding::attach_and_verify(&media_binding::ExpectedMediaBinding {
            filename: arguments.media.clone(),
            container_bytes: arguments.media_bytes,
            container_sha256: arguments.media_sha256.clone(),
            marker_bytes: arguments.marker_bytes,
            marker_sha256: arguments.marker_sha256.clone(),
        })?;
        source_diagnostic::record_local_media_binding(&media)?;
        println!(
            "PXEase protected SMB verification complete: {} detached; authenticated UNC and local media layout are ready",
            arguments.drive
        );
        Ok(())
    })();
    if handoff.is_err() {
        cleanup_share_windows(&arguments.drive, &credentials.unc);
    }
    handoff
}

fn parse_arguments() -> Result<Arguments, String> {
    let mut values = env::args().skip(1);
    let mut next = |name: &str| -> Result<String, String> {
        match (values.next(), values.next()) {
            (Some(flag), Some(value)) if flag == name => Ok(value),
            _ => Err(format!("missing or out-of-order argument {name}")),
        }
    };
    let host = Ipv4Addr::from_str(&next("--host")?).map_err(|_| "invalid broker address")?;
    let port = next("--port")?
        .parse::<u16>()
        .map_err(|_| "invalid broker port")?;
    let session = next("--session")?;
    let token = next("--token")?;
    let binding = next("--binding")?;
    let server = Ipv4Addr::from_str(&next("--server")?).map_err(|_| "invalid SMB address")?;
    let share = next("--share")?;
    let drive = next("--drive")?;
    let media = next("--media")?;
    let media_bytes = next("--media-bytes")?
        .parse::<u64>()
        .map_err(|_| "invalid local media byte count")?;
    let media_sha256 = next("--media-sha256")?;
    let marker_bytes = next("--marker-bytes")?
        .parse::<u64>()
        .map_err(|_| "invalid media marker byte count")?;
    let marker_sha256 = next("--marker-sha256")?;
    if values.next().is_some()
        || !(1024..=65535).contains(&port)
        || !is_uuid(&session)
        || token.len() != 64
        || !token
            .bytes()
            .all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
        || !is_safe_token(&binding, 128)
        || !share.starts_with("PXEStudio-")
        || share.len() != 42
        || !share[10..]
            .bytes()
            .all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
        || drive.len() != 2
        || !drive.as_bytes()[0].is_ascii_uppercase()
        || drive.as_bytes()[1] != b':'
    {
        return Err("the handoff arguments are not canonical".into());
    }
    media_binding::ExpectedMediaBinding {
        filename: media.clone(),
        container_bytes: media_bytes,
        container_sha256: media_sha256.clone(),
        marker_bytes,
        marker_sha256: marker_sha256.clone(),
    }
    .validate()?;
    Ok(Arguments {
        host,
        port,
        session,
        token,
        binding,
        server,
        share,
        drive,
        media,
        media_bytes,
        media_sha256,
        marker_bytes,
        marker_sha256,
    })
}

fn request_handoff(
    arguments: &Arguments,
    public_key: &[u8; wire_contract::PUBLIC_KEY_BYTE_COUNT],
) -> Result<Vec<u8>, String> {
    // wimboot can transfer control before WinPE has completed DHCP. Retry the
    // protected local broker connection within a strict bound so a healthy
    // e1000e adapter is not mistaken for a missing broker during that window.
    let broker_address = SocketAddr::from((arguments.host, arguments.port));
    let deadline = Instant::now() + BROKER_READY_TIMEOUT;
    let mut reported_wait = false;
    let mut stream = loop {
        match TcpStream::connect_timeout(&broker_address, BROKER_CONNECT_ATTEMPT_TIMEOUT) {
            Ok(stream) => break stream,
            Err(_) if Instant::now() >= deadline => {
                return Err(
                    "the protected credential broker remained unreachable for 120 seconds".into(),
                );
            }
            Err(_) => {
                if !reported_wait {
                    eprintln!(
                        "PXEase is waiting for WinPE networking and the protected credential broker..."
                    );
                    reported_wait = true;
                }
                thread::sleep(BROKER_CONNECT_RETRY_INTERVAL);
            }
        }
    };
    stream
        .set_read_timeout(Some(Duration::from_secs(15)))
        .map_err(|_| "could not bound broker reads")?;
    stream
        .set_write_timeout(Some(Duration::from_secs(15)))
        .map_err(|_| "could not bound broker writes")?;
    let path = wire_contract::broker_route(&arguments.session);
    let head = format!(
        "POST {path} HTTP/1.1\r\nHost: {}:{}\r\nContent-Type: application/octet-stream\r\n{}: {}\r\nConnection: close\r\nContent-Length: {}\r\n\r\n",
        arguments.host,
        arguments.port,
        wire_contract::TOKEN_HEADER,
        arguments.token,
        wire_contract::HANDOFF_REQUEST_CONTENT_LENGTH
    );
    stream
        .write_all(head.as_bytes())
        .map_err(|_| "could not send the handoff request")?;
    stream
        .write_all(public_key)
        .map_err(|_| "could not send the ephemeral public key")?;
    stream
        .flush()
        .map_err(|_| "could not finish the handoff request")?;

    let mut response = Vec::new();
    stream
        .take(MAX_RESPONSE_BYTES as u64)
        .read_to_end(&mut response)
        .map_err(|_| "could not read the handoff response")?;
    let separator = response
        .windows(4)
        .position(|window| window == b"\r\n\r\n")
        .ok_or("the broker returned malformed HTTP")?;
    let head = std::str::from_utf8(&response[..separator])
        .map_err(|_| "the broker returned malformed headers")?;
    let status = head.lines().next().unwrap_or_default();
    if status != "HTTP/1.1 200 OK" {
        let reason = head
            .lines()
            .find_map(|line| line.strip_prefix("x-pxease-rejection:"))
            .map(str::trim)
            .filter(|value| {
                value
                    .chars()
                    .all(|character| character.is_ascii_lowercase() || character == '-')
            })
            .unwrap_or("unspecified");
        return Err(format!(
            "the broker rejected this one-time client handoff ({}; reason={reason})",
            status
        ));
    }
    let body = response[(separator + 4)..].to_vec();
    if body.len() < 1 + 32 + 12 + 16 || body.len() > 4096 {
        return Err("the encrypted handoff payload has an invalid size".into());
    }
    Ok(body)
}

fn decrypt_response(
    arguments: &Arguments,
    private_key: &StaticSecret,
    response: &[u8],
) -> Result<CredentialPayload, String> {
    if response[0] != wire_contract::PROTOCOL_VERSION {
        return Err("the broker protocol version is unsupported".into());
    }
    let server_public: [u8; 32] = response[1..33]
        .try_into()
        .map_err(|_| "invalid server key")?;
    let nonce: [u8; 12] = response[33..45]
        .try_into()
        .map_err(|_| "invalid broker nonce")?;
    let peer = PublicKey::from(server_public);
    let shared = private_key.diffie_hellman(&peer);
    let aad = wire_contract::associated_data(
        &arguments.session,
        &arguments.binding,
        &arguments.server.to_string(),
        &arguments.share,
    );
    let token_bytes = decode_hex_32(&arguments.token)?;
    let mut key = derive_handoff_key(shared.as_bytes(), &token_bytes, &aad)?;
    let cipher = ChaCha20Poly1305::new((&key).into());
    let mut plaintext = cipher
        .decrypt(
            Nonce::from_slice(&nonce),
            Payload {
                msg: &response[45..],
                aad: &aad,
            },
        )
        .map_err(|_| "the broker response failed authenticated decryption")?;
    key.zeroize();
    let parsed = parse_credential_payload(&plaintext);
    plaintext.zeroize();
    parsed
}

fn derive_handoff_key(
    shared_secret: &[u8; 32],
    one_time_token: &[u8; 32],
    associated_data: &[u8],
) -> Result<[u8; 32], String> {
    // CryptoKit's SharedSecret.hkdfDerivedSymmetricKey passes the supplied
    // salt bytes directly into HKDF-Extract. Hashing the token first changes
    // the protocol key and makes every otherwise-valid broker response fail
    // ChaChaPoly authentication.
    let hkdf = Hkdf::<Sha256>::new(Some(one_time_token), shared_secret);
    let mut key = [0u8; 32];
    hkdf.expand(associated_data, &mut key)
        .map_err(|_| "could not derive the handoff key")?;
    Ok(key)
}

fn parse_credential_payload(data: &[u8]) -> Result<CredentialPayload, String> {
    if data.first() != Some(&wire_contract::PROTOCOL_VERSION) {
        return Err("the credential payload version is unsupported".into());
    }
    let mut offset = 1usize;
    let principal = take_string(data, &mut offset, 128)?;
    let password = take_string(data, &mut offset, 256)?;
    let unc = take_string(data, &mut offset, 256)?;
    if offset != data.len()
        || !is_safe_token(&principal, 128)
        || password.is_empty()
        || password.len() > 256
        || password
            .bytes()
            .any(|byte| byte == b'\r' || byte == b'\n' || byte == 0)
        || !unc.starts_with("\\\\")
    {
        return Err("the decrypted credential payload is invalid".into());
    }
    Ok(CredentialPayload {
        principal,
        password,
        unc,
    })
}

fn take_string(data: &[u8], offset: &mut usize, maximum: usize) -> Result<String, String> {
    if data.len().saturating_sub(*offset) < 2 {
        return Err("the credential payload is truncated".into());
    }
    let length = u16::from_be_bytes([data[*offset], data[*offset + 1]]) as usize;
    *offset += 2;
    if length == 0 || length > maximum || data.len().saturating_sub(*offset) < length {
        return Err("the credential payload length is invalid".into());
    }
    let value = std::str::from_utf8(&data[*offset..*offset + length])
        .map_err(|_| "the credential payload is not UTF-8")?
        .to_owned();
    *offset += length;
    Ok(value)
}

#[cfg(windows)]
#[repr(C)]
struct NetResourceW {
    dw_scope: u32,
    dw_type: u32,
    dw_display_type: u32,
    dw_usage: u32,
    lp_local_name: *mut u16,
    lp_remote_name: *mut u16,
    lp_comment: *mut u16,
    lp_provider: *mut u16,
}

#[cfg(windows)]
const RESOURCETYPE_DISK: u32 = 0x00000001;

#[cfg(windows)]
const CONNECT_TEMPORARY: u32 = 0x00000004;

#[cfg(windows)]
#[link(name = "mpr")]
unsafe extern "system" {
    fn WNetAddConnection2W(
        resource: *const NetResourceW,
        password: *const u16,
        username: *const u16,
        flags: u32,
    ) -> u32;

    fn WNetCancelConnection2W(name: *const u16, flags: u32, force: i32) -> u32;

    fn WNetGetConnectionW(local_name: *const u16, remote_name: *mut u16, length: *mut u32) -> u32;
}

#[cfg(windows)]
const GENERIC_READ: u32 = 0x80000000;
#[cfg(windows)]
const GENERIC_EXECUTE: u32 = 0x20000000;
#[cfg(windows)]
const FILE_SHARE_READ: u32 = 0x00000001;
#[cfg(windows)]
const FILE_SHARE_WRITE: u32 = 0x00000002;
#[cfg(windows)]
const FILE_SHARE_DELETE: u32 = 0x00000004;
#[cfg(windows)]
const OPEN_EXISTING: u32 = 3;
#[cfg(windows)]
const FILE_ATTRIBUTE_NORMAL: u32 = 0x00000080;
#[cfg(windows)]
const INVALID_HANDLE_VALUE: *mut std::ffi::c_void = -1isize as *mut std::ffi::c_void;

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn CreateFileW(
        file_name: *const u16,
        desired_access: u32,
        share_mode: u32,
        security_attributes: *const std::ffi::c_void,
        creation_disposition: u32,
        flags_and_attributes: u32,
        template_file: *mut std::ffi::c_void,
    ) -> *mut std::ffi::c_void;

    fn CloseHandle(object: *mut std::ffi::c_void) -> i32;
    fn ReadFile(
        file: *mut std::ffi::c_void,
        buffer: *mut std::ffi::c_void,
        bytes_to_read: u32,
        bytes_read: *mut u32,
        overlapped: *mut std::ffi::c_void,
    ) -> i32;
    fn GetLastError() -> u32;
}

#[cfg(windows)]
fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

#[cfg(windows)]
fn add_share_windows(
    remote: &str,
    local: Option<&str>,
    username: &str,
    password: &str,
) -> Result<(), u32> {
    let mut local_name = local.map(wide);
    let mut remote_name = wide(remote);
    let mut username = wide(username);
    let mut password = wide(password);
    let resource = NetResourceW {
        dw_scope: 0,
        dw_type: RESOURCETYPE_DISK,
        dw_display_type: 0,
        dw_usage: 0,
        // Microsoft documents a NULL local name as a deviceless connection.
        // That connection retains the authenticated UNC identity after the
        // temporary drive-letter redirection is removed before Setup starts.
        lp_local_name: local_name
            .as_mut()
            .map_or(std::ptr::null_mut(), |value| value.as_mut_ptr()),
        lp_remote_name: remote_name.as_mut_ptr(),
        lp_comment: std::ptr::null_mut(),
        lp_provider: std::ptr::null_mut(),
    };
    let status = unsafe {
        WNetAddConnection2W(
            &resource,
            password.as_ptr(),
            username.as_ptr(),
            CONNECT_TEMPORARY,
        )
    };
    password.fill(0);
    username.fill(0);
    remote_name.fill(0);
    if let Some(local_name) = &mut local_name {
        local_name.fill(0);
    }
    if status == 0 { Ok(()) } else { Err(status) }
}

#[cfg(windows)]
fn cancel_connection_windows(name: &str, force: bool) -> Result<(), u32> {
    let mut wide_name = wide(name);
    let status =
        unsafe { WNetCancelConnection2W(wide_name.as_ptr(), 0, if force { 1 } else { 0 }) };
    wide_name.fill(0);
    if status == 0 { Ok(()) } else { Err(status) }
}

#[cfg(windows)]
fn cancel_connection_if_present_windows(name: &str, force: bool) {
    const ERROR_NOT_CONNECTED: u32 = 2_250;
    if let Err(status) = cancel_connection_windows(name, force)
        && status != ERROR_NOT_CONNECTED
    {
        eprintln!("PXEase SMB cleanup returned status {status}");
    }
}

#[cfg(windows)]
fn query_mapped_remote_windows(drive: &str) -> Result<String, String> {
    let mut local_name = wide(drive);
    let mut remote_name = vec![0u16; 512];
    let mut length = remote_name.len() as u32;
    let status =
        unsafe { WNetGetConnectionW(local_name.as_ptr(), remote_name.as_mut_ptr(), &mut length) };
    local_name.fill(0);
    if status != 0 {
        remote_name.fill(0);
        return Err(format!(
            "Windows could not resolve the authenticated drive mapping (status={status})"
        ));
    }
    let end = remote_name
        .iter()
        .position(|value| *value == 0)
        .unwrap_or(remote_name.len());
    let result = String::from_utf16(&remote_name[..end])
        .map_err(|_| "Windows returned a malformed drive mapping".to_owned());
    remote_name.fill(0);
    result
}

#[cfg(windows)]
fn detach_mapped_share_windows(drive: &str) -> Result<(), String> {
    cancel_connection_windows(drive, false).map_err(|status| {
        format!(
            "Windows could not remove the temporary SMB drive redirection without forcing open handles (status={status})"
        )
    })?;
    const ERROR_NOT_CONNECTED: u32 = 2_250;
    let mut local_name = wide(drive);
    let mut remote_name = vec![0u16; 512];
    let mut length = remote_name.len() as u32;
    let status =
        unsafe { WNetGetConnectionW(local_name.as_ptr(), remote_name.as_mut_ptr(), &mut length) };
    local_name.fill(0);
    remote_name.fill(0);
    if status != ERROR_NOT_CONNECTED {
        return Err(format!(
            "Windows still reports a source drive redirection after detach (status={status})"
        ));
    }
    Ok(())
}

#[cfg(windows)]
fn cleanup_share_windows(drive: &str, remote: &str) {
    cancel_connection_if_present_windows(drive, true);
    cancel_connection_if_present_windows(remote, true);
}

#[cfg(windows)]
fn verify_smb_install_image_read_access(arguments: &Arguments) -> Result<(), String> {
    let mut image_path = wide(&format!("{}\\sources\\install.wim", arguments.drive));
    let handle = unsafe {
        CreateFileW(
            image_path.as_ptr(),
            GENERIC_READ,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
            std::ptr::null(),
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL,
            std::ptr::null_mut(),
        )
    };
    if handle == INVALID_HANDLE_VALUE {
        let status = unsafe { GetLastError() };
        image_path.fill(0);
        return Err(format!(
            "Windows denied read access to the authenticated install image (status={status})"
        ));
    }
    image_path.fill(0);

    let mut byte = [0u8; 1];
    let mut bytes_read = 0u32;
    let read_status = unsafe {
        ReadFile(
            handle,
            byte.as_mut_ptr().cast(),
            1,
            &mut bytes_read,
            std::ptr::null_mut(),
        )
    };
    byte.fill(0);
    if read_status == 0 || bytes_read != 1 {
        let status = unsafe { GetLastError() };
        unsafe {
            let _ = CloseHandle(handle);
        }
        return Err(format!(
            "Windows could not read the authenticated install image (status={status}, bytes={bytes_read})"
        ));
    }
    if unsafe { CloseHandle(handle) } == 0 {
        let status = unsafe { GetLastError() };
        return Err(format!(
            "Windows could not close the authenticated install image probe (status={status})"
        ));
    }
    Ok(())
}

#[cfg(not(windows))]
fn verify_smb_install_image_read_access(_arguments: &Arguments) -> Result<(), String> {
    Err("Windows install image read access is only available in the WinPE target".into())
}

#[cfg(windows)]
fn verify_local_setup_execute_access() -> Result<(), String> {
    let mut setup_path = wide("X:\\setup.exe");
    let handle = unsafe {
        CreateFileW(
            setup_path.as_ptr(),
            GENERIC_READ | GENERIC_EXECUTE,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
            std::ptr::null(),
            OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL,
            std::ptr::null_mut(),
        )
    };
    if handle == INVALID_HANDLE_VALUE {
        let status = unsafe { GetLastError() };
        setup_path.fill(0);
        return Err(format!(
            "Windows denied execute access to the local Setup engine (status={status})"
        ));
    }
    setup_path.fill(0);
    if unsafe { CloseHandle(handle) } == 0 {
        let status = unsafe { GetLastError() };
        return Err(format!(
            "Windows could not close the local Setup execute probe (status={status})"
        ));
    }
    Ok(())
}

#[cfg(not(windows))]
fn verify_local_setup_execute_access() -> Result<(), String> {
    Err("Local Windows Setup execute access is only available in the WinPE target".into())
}

#[cfg(windows)]
const SMB_MAP_TIMEOUT: Duration = Duration::from_secs(60);
#[cfg(windows)]
const SMB_MAP_RETRY_INTERVAL: Duration = Duration::from_secs(2);

#[cfg(windows)]
fn map_share(arguments: &Arguments, credentials: &mut CredentialPayload) -> Result<(), String> {
    let expected_unc = wire_contract::unc(&arguments.server.to_string(), &arguments.share);
    if credentials.unc != expected_unc {
        return Err("the credential payload names a different SMB source".into());
    }
    // WNetAddConnection2W is the native Windows network-provider API behind
    // `net use`. Establish the deviceless UNC connection first, then add the
    // temporary Z: redirection with the same principal. Setup needs the former
    // after the latter has proved mapping/read access and is removed. Passing
    // the decrypted secret directly avoids an interactive password prompt.
    // The password remains in process memory only and is zeroized after each
    // API call; it is never placed in a command line, batch file, or log.
    let usernames = mapping_usernames(arguments.server, &credentials.principal);
    cancel_connection_if_present_windows(&arguments.drive, true);
    cancel_connection_if_present_windows(&credentials.unc, true);
    let deadline = Instant::now() + SMB_MAP_TIMEOUT;
    let mut last_statuses = Vec::new();
    let mut reported_wait = false;
    while Instant::now() < deadline {
        last_statuses.clear();
        for username in &usernames {
            cancel_connection_if_present_windows(&arguments.drive, true);
            cancel_connection_if_present_windows(&credentials.unc, true);
            if let Err(status) =
                add_share_windows(&credentials.unc, None, username, &credentials.password)
            {
                last_statuses.push(status);
                continue;
            }
            match add_share_windows(
                &credentials.unc,
                Some(&arguments.drive),
                username,
                &credentials.password,
            ) {
                Ok(()) => {
                    credentials.password.zeroize();
                    return Ok(());
                }
                Err(status) => {
                    last_statuses.push(status);
                    cancel_connection_if_present_windows(&arguments.drive, true);
                    cancel_connection_if_present_windows(&credentials.unc, true);
                }
            }
        }
        if !reported_wait {
            eprintln!("PXEase is waiting for Windows SMB network provider to connect...");
            reported_wait = true;
        }
        thread::sleep(SMB_MAP_RETRY_INTERVAL);
    }
    credentials.password.zeroize();
    Err(format!(
        "authenticated SMB mapping was rejected by Windows network provider after 60s (status codes: {last_statuses:?})"
    ))
}

#[cfg(not(windows))]
fn query_mapped_remote_windows(_drive: &str) -> Result<String, String> {
    Err("Windows drive mapping inspection is only available in the WinPE target".into())
}

#[cfg(not(windows))]
fn detach_mapped_share_windows(_drive: &str) -> Result<(), String> {
    Err("Windows drive mapping detach is only available in the WinPE target".into())
}

#[cfg(not(windows))]
fn cleanup_share_windows(_drive: &str, _remote: &str) {}

#[cfg(not(windows))]
fn map_share(arguments: &Arguments, credentials: &mut CredentialPayload) -> Result<(), String> {
    let expected_unc = wire_contract::unc(&arguments.server.to_string(), &arguments.share);
    if credentials.unc != expected_unc {
        return Err("the credential payload names a different SMB source".into());
    }
    credentials.password.zeroize();
    Err("Windows SMB mapping is only available in the WinPE target".into())
}

#[cfg(any(windows, test))]
fn mapping_usernames(server: Ipv4Addr, principal: &str) -> Vec<String> {
    // macOS local SMB accounts authenticate most reliably without a domain
    // prefix. Keep the server-qualified and local-dot forms as bounded compatibility
    // retries for providers that require an explicit authority.
    let qualified = format!("{server}\\{principal}");
    let dot_qualified = format!(".\\{principal}");
    if qualified == principal {
        vec![principal.to_owned()]
    } else {
        vec![principal.to_owned(), qualified, dot_qualified]
    }
}

fn decode_hex_32(value: &str) -> Result<[u8; 32], String> {
    let mut output = [0u8; 32];
    if value.len() != 64 {
        return Err("invalid one-time token".into());
    }
    for (index, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        output[index] = (hex_value(pair[0])? << 4) | hex_value(pair[1])?;
    }
    Ok(output)
}

fn hex_value(byte: u8) -> Result<u8, String> {
    match byte {
        b'0'..=b'9' => Ok(byte - b'0'),
        b'a'..=b'f' => Ok(byte - b'a' + 10),
        _ => Err("invalid one-time token".into()),
    }
}

fn is_safe_token(value: &str, maximum: usize) -> bool {
    !value.is_empty()
        && value.len() <= maximum
        && value
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_'))
}

fn is_uuid(value: &str) -> bool {
    value.len() == 36
        && value.bytes().enumerate().all(|(index, byte)| {
            if matches!(index, 8 | 13 | 18 | 23) {
                byte == b'-'
            } else {
                byte.is_ascii_hexdigit()
            }
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn handoff_key_matches_swift_cryptokit_vector() {
        let client_private =
            decode_hex_32("0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20")
                .unwrap();
        let server_public =
            decode_hex_32("0d799600f6ffaee2e121e6b8f7a05dc66874b51db3102d0d71f799a09cb4c461")
                .unwrap();
        let token =
            decode_hex_32("000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f")
                .unwrap();
        let expected_shared =
            decode_hex_32("53126e95ac6e407e8a412fdf82c87f1be45a2251edf9422ad00df2e83aaebd19")
                .unwrap();
        let expected_key =
            decode_hex_32("91088866879058786a730a03aac2e7fc91b28f9f73b22ea53c34aa7d1024508d")
                .unwrap();
        let aad = b"PXEase-Windows-SMB-v1\n01234567-89AB-CDEF-0123-456789ABCDEF\n525400600755\n192.168.68.107\nPXEStudio-0123456789abcdef0123456789abcdef";

        let private_key = StaticSecret::from(client_private);
        let peer = PublicKey::from(server_public);
        let shared = private_key.diffie_hellman(&peer);

        assert_eq!(shared.as_bytes(), &expected_shared);
        assert_eq!(
            derive_handoff_key(shared.as_bytes(), &token, aad).unwrap(),
            expected_key
        );
    }

    #[test]
    fn smb_mapping_qualifies_the_server_account_before_plain_fallback() {
        assert_eq!(
            mapping_usernames(Ipv4Addr::new(192, 168, 68, 107), "_pxesmbworker"),
            vec![
                "_pxesmbworker".to_owned(),
                "192.168.68.107\\_pxesmbworker".to_owned(),
                ".\\_pxesmbworker".to_owned(),
            ]
        );
    }
}
