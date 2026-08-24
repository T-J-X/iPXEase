use chacha20poly1305::{
    aead::{Aead, KeyInit, Payload},
    ChaCha20Poly1305, Nonce,
};
use hkdf::Hkdf;
use sha2::Sha256;
use std::{
    env,
    io::{Read, Write},
    net::{Ipv4Addr, SocketAddr, TcpStream},
    process::{Command, Stdio},
    str::FromStr,
    thread,
    time::{Duration, Instant},
};
use x25519_dalek::{PublicKey, StaticSecret};
use zeroize::Zeroize;

const PROTOCOL_VERSION: u8 = 1;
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
}

struct CredentialPayload {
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
    println!("PXEase authenticated SMB source mapped to {}", arguments.drive);
    Ok(())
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
    let port = next("--port")?.parse::<u16>().map_err(|_| "invalid broker port")?;
    let session = next("--session")?;
    let token = next("--token")?;
    let binding = next("--binding")?;
    let server = Ipv4Addr::from_str(&next("--server")?).map_err(|_| "invalid SMB address")?;
    let share = next("--share")?;
    let drive = next("--drive")?;
    if values.next().is_some()
        || !(1024..=65535).contains(&port)
        || !is_uuid(&session)
        || token.len() != 64
        || !token.bytes().all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
        || !is_safe_token(&binding, 128)
        || !share.starts_with("PXEStudio-")
        || share.len() != 42
        || !share[10..].bytes().all(|byte| byte.is_ascii_hexdigit() && !byte.is_ascii_uppercase())
        || drive.len() != 2
        || !drive.as_bytes()[0].is_ascii_uppercase()
        || drive.as_bytes()[1] != b':'
    {
        return Err("the handoff arguments are not canonical".into());
    }
    Ok(Arguments { host, port, session, token, binding, server, share, drive })
}

fn request_handoff(arguments: &Arguments, public_key: &[u8; 32]) -> Result<Vec<u8>, String> {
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
                return Err("the protected credential broker remained unreachable for 120 seconds".into());
            }
            Err(_) => {
                if !reported_wait {
                    eprintln!("PXEase is waiting for WinPE networking and the protected credential broker...");
                    reported_wait = true;
                }
                thread::sleep(BROKER_CONNECT_RETRY_INTERVAL);
            }
        }
    };
    stream.set_read_timeout(Some(Duration::from_secs(15))).map_err(|_| "could not bound broker reads")?;
    stream.set_write_timeout(Some(Duration::from_secs(15))).map_err(|_| "could not bound broker writes")?;
    let path = format!("/v1/windows-smb-handoff/{}", arguments.session);
    let head = format!(
        "POST {path} HTTP/1.1\r\nHost: {}:{}\r\nContent-Type: application/octet-stream\r\nX-PXEase-Token: {}\r\nConnection: close\r\nContent-Length: 32\r\n\r\n",
        arguments.host, arguments.port, arguments.token
    );
    stream.write_all(head.as_bytes()).map_err(|_| "could not send the handoff request")?;
    stream.write_all(public_key).map_err(|_| "could not send the ephemeral public key")?;
    stream.flush().map_err(|_| "could not finish the handoff request")?;

    let mut response = Vec::new();
    stream
        .take(MAX_RESPONSE_BYTES as u64)
        .read_to_end(&mut response)
        .map_err(|_| "could not read the handoff response")?;
    let separator = response
        .windows(4)
        .position(|window| window == b"\r\n\r\n")
        .ok_or("the broker returned malformed HTTP")?;
    let head = std::str::from_utf8(&response[..separator]).map_err(|_| "the broker returned malformed headers")?;
    let status = head.lines().next().unwrap_or_default();
    if status != "HTTP/1.1 200 OK" {
        return Err("the broker rejected this one-time client handoff".into());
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
    if response[0] != PROTOCOL_VERSION {
        return Err("the broker protocol version is unsupported".into());
    }
    let server_public: [u8; 32] = response[1..33].try_into().map_err(|_| "invalid server key")?;
    let nonce: [u8; 12] = response[33..45].try_into().map_err(|_| "invalid broker nonce")?;
    let peer = PublicKey::from(server_public);
    let shared = private_key.diffie_hellman(&peer);
    let aad = associated_data(arguments);
    let token_bytes = decode_hex_32(&arguments.token)?;
    let mut key = derive_handoff_key(shared.as_bytes(), &token_bytes, &aad)?;
    let cipher = ChaCha20Poly1305::new((&key).into());
    let mut plaintext = cipher
        .decrypt(Nonce::from_slice(&nonce), Payload { msg: &response[45..], aad: &aad })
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
    if data.first() != Some(&PROTOCOL_VERSION) {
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
        || password.bytes().any(|byte| byte == b'\r' || byte == b'\n' || byte == 0)
        || !unc.starts_with("\\\\")
    {
        return Err("the decrypted credential payload is invalid".into());
    }
    Ok(CredentialPayload { principal, password, unc })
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

fn map_share(arguments: &Arguments, credentials: &mut CredentialPayload) -> Result<(), String> {
    let expected_unc = format!("\\\\{}\\{}", arguments.server, arguments.share);
    if credentials.unc != expected_unc {
        return Err("the credential payload names a different SMB source".into());
    }
    let user_argument = format!("/user:{}", credentials.principal);
    let mut child = Command::new("net.exe")
        .args([
            "use",
            arguments.drive.as_str(),
            credentials.unc.as_str(),
            user_argument.as_str(),
            "*",
            "/persistent:no",
        ])
        .stdin(Stdio::piped())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|_| "WinPE could not start net.exe")?;
    let mut password_line = credentials.password.clone();
    password_line.push_str("\r\n");
    child
        .stdin
        .take()
        .ok_or("WinPE did not expose protected standard input")?
        .write_all(password_line.as_bytes())
        .map_err(|_| "WinPE could not pass the credential over protected standard input")?;
    password_line.zeroize();
    let status = child.wait().map_err(|_| "WinPE could not wait for SMB mapping")?;
    credentials.password.zeroize();
    if !status.success() {
        return Err("authenticated SMB mapping was rejected".into());
    }
    Ok(())
}

fn associated_data(arguments: &Arguments) -> Vec<u8> {
    format!(
        "PXEase-Windows-SMB-v1\n{}\n{}\n{}\n{}",
        arguments.session, arguments.binding, arguments.server, arguments.share
    )
    .into_bytes()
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
        && value.bytes().all(|byte| {
            byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_')
        })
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
        let client_private = decode_hex_32(
            "0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20",
        )
        .unwrap();
        let server_public = decode_hex_32(
            "0d799600f6ffaee2e121e6b8f7a05dc66874b51db3102d0d71f799a09cb4c461",
        )
        .unwrap();
        let token = decode_hex_32(
            "000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f",
        )
        .unwrap();
        let expected_shared = decode_hex_32(
            "53126e95ac6e407e8a412fdf82c87f1be45a2251edf9422ad00df2e83aaebd19",
        )
        .unwrap();
        let expected_key = decode_hex_32(
            "91088866879058786a730a03aac2e7fc91b28f9f73b22ea53c34aa7d1024508d",
        )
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
}
