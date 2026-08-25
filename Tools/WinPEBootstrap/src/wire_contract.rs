//! WinPE-side mirror of the small, versioned SMB handoff contract.
//!
//! The macOS implementation lives in PXECore. This module is intentionally
//! boring: it contains only byte-level constants and formatting shared across
//! the Rust/Swift boundary. Cryptography and Windows API calls stay outside
//! this protocol layer.

pub const PROTOCOL_VERSION: u8 = 1;
pub const BROKER_ROUTE_PREFIX: &str = "/v1/windows-smb-handoff/";
pub const TOKEN_HEADER: &str = "X-PXEase-Token";
pub const PUBLIC_KEY_BYTE_COUNT: usize = 32;
pub const HANDOFF_REQUEST_CONTENT_LENGTH: usize = PUBLIC_KEY_BYTE_COUNT;

pub fn broker_route(session: &str) -> String {
    format!("{BROKER_ROUTE_PREFIX}{session}")
}

pub fn unc(server_address: &str, share_name: &str) -> String {
    format!("\\\\{}\\{}", server_address, share_name)
}

pub fn associated_data(
    session: &str,
    binding: &str,
    server_address: &str,
    share_name: &str,
) -> Vec<u8> {
    format!("PXEase-Windows-SMB-v1\n{session}\n{binding}\n{server_address}\n{share_name}")
        .into_bytes()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wire_identity_is_stable() {
        assert_eq!(
            broker_route("C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"),
            "/v1/windows-smb-handoff/C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C"
        );
        assert_eq!(
            associated_data(
                "C0B6B013-1CB5-4B3F-805D-65DBEB2FB65C",
                "525400600735",
                "192.168.68.107",
                "PXEStudio-abc"
            ),
            b"PXEase-Windows-SMB-v1\nC0B6B013-1CB5-4B3F-805D-65DBEB2FB65C\n525400600735\n192.168.68.107\nPXEStudio-abc"
        );
        assert_eq!(
            unc("192.168.68.107", "PXEStudio-abc"),
            "\\\\192.168.68.107\\PXEStudio-abc"
        );
    }
}
