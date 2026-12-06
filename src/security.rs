use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use rcgen::{
    BasicConstraints, CertificateParams, DistinguishedName, DnType, IsCa, KeyPair, KeyUsagePurpose,
    SanType,
};
use std::{
    fs, io,
    net::{IpAddr, Ipv4Addr, Ipv6Addr},
    path::PathBuf,
};

use crate::config::data_dir;

#[derive(Clone)]
pub struct Credentials {
    token: String,
}

impl Credentials {
    pub fn load_or_create() -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        let path = data_dir().join("agent-token");
        if path.exists() {
            let token = fs::read_to_string(path)?.trim().to_owned();
            if token.len() < 32 {
                return Err("agent-token es inválido o demasiado corto".into());
            }
            return Ok(Self { token });
        }

        let mut bytes = [0_u8; 48];
        getrandom::fill(&mut bytes)
            .map_err(|error| format!("no se pudo generar entropía segura: {error}"))?;
        let token = URL_SAFE_NO_PAD.encode(bytes);
        write_secret(&path, token.as_bytes())?;
        Ok(Self { token })
    }

    pub fn accepts_bearer(&self, value: Option<&str>) -> bool {
        let Some(candidate) = value.and_then(|v| v.strip_prefix("Bearer ")) else {
            return false;
        };
        constant_time_eq(candidate.as_bytes(), self.token.as_bytes())
    }

    pub fn token(&self) -> &str {
        &self.token
    }
}

fn constant_time_eq(left: &[u8], right: &[u8]) -> bool {
    if left.len() != right.len() {
        return false;
    }
    left.iter()
        .zip(right)
        .fold(0_u8, |diff, (a, b)| diff | (a ^ b))
        == 0
}

pub fn cert_paths() -> (PathBuf, PathBuf) {
    let certs = data_dir().join("certs");
    (certs.join("localhost.crt"), certs.join("localhost.key"))
}

pub fn ensure_certificates() -> Result<PathBuf, Box<dyn std::error::Error + Send + Sync>> {
    let certs = data_dir().join("certs");
    fs::create_dir_all(&certs)?;
    let root_path = certs.join("root-ca.crt");
    let (server_cert_path, server_key_path) = cert_paths();
    if root_path.exists() && server_cert_path.exists() && server_key_path.exists() {
        return Ok(root_path);
    }

    let mut ca_params = CertificateParams::default();
    let mut ca_name = DistinguishedName::new();
    ca_name.push(DnType::CommonName, "Cuadra POS Local Root CA");
    ca_name.push(DnType::OrganizationName, "Cuadra ERP");
    ca_params.distinguished_name = ca_name;
    ca_params.is_ca = IsCa::Ca(BasicConstraints::Unconstrained);
    ca_params.key_usages = vec![
        KeyUsagePurpose::KeyCertSign,
        KeyUsagePurpose::CrlSign,
        KeyUsagePurpose::DigitalSignature,
    ];
    let ca_key = KeyPair::generate()?;
    let ca_cert = ca_params.self_signed(&ca_key)?;

    let mut leaf_params = CertificateParams::new(vec!["localhost".to_owned()])?;
    leaf_params
        .subject_alt_names
        .push(SanType::IpAddress(IpAddr::V4(Ipv4Addr::LOCALHOST)));
    leaf_params
        .subject_alt_names
        .push(SanType::IpAddress(IpAddr::V6(Ipv6Addr::LOCALHOST)));
    let mut leaf_name = DistinguishedName::new();
    leaf_name.push(DnType::CommonName, "localhost");
    leaf_name.push(DnType::OrganizationName, "Cuadra ERP");
    leaf_params.distinguished_name = leaf_name;
    leaf_params.key_usages = vec![
        KeyUsagePurpose::DigitalSignature,
        KeyUsagePurpose::KeyEncipherment,
    ];
    let leaf_key = KeyPair::generate()?;
    let leaf_cert = leaf_params.signed_by(&leaf_key, &ca_cert, &ca_key)?;

    fs::write(&root_path, ca_cert.pem())?;
    fs::write(&server_cert_path, leaf_cert.pem())?;
    write_secret(&server_key_path, leaf_key.serialize_pem().as_bytes())?;
    Ok(root_path)
}

pub fn install_local_ca() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let root = ensure_certificates()?;
    #[cfg(windows)]
    {
        if let Some(thumbprint) = windows_cert_thumbprint(&root)?
            && windows_root_store_has_thumbprint(&thumbprint)?
        {
            return Ok(());
        }
        let status = std::process::Command::new("certutil.exe")
            .args(["-f", "-addstore", "Root"])
            .arg(&root)
            .status()?;
        if !status.success() {
            if let Some(thumbprint) = windows_cert_thumbprint(&root)?
                && windows_root_store_has_thumbprint(&thumbprint)?
            {
                return Ok(());
            }
            return Err(format!("certutil terminó con {status}").into());
        }
    }
    #[cfg(not(windows))]
    tracing::warn!(path = %root.display(), "instale manualmente la CA local en este sistema");
    Ok(())
}

pub fn uninstall_local_ca() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    #[cfg(windows)]
    {
        let root_path = data_dir().join("certs").join("root-ca.crt");
        if root_path.exists()
            && let Some(thumbprint) = windows_cert_thumbprint(&root_path)?
        {
            windows_remove_root_by_thumbprint(&thumbprint)?;
        }
    }
    #[cfg(not(windows))]
    {
        let _ = data_dir();
    }
    Ok(())
}

#[cfg(windows)]
fn windows_cert_thumbprint(
    path: &std::path::Path,
) -> Result<Option<String>, Box<dyn std::error::Error + Send + Sync>> {
    let output = std::process::Command::new("certutil.exe")
        .args(["-hashfile"])
        .arg(path)
        .arg("SHA1")
        .output()?;
    if !output.status.success() {
        return Err(format!("certutil -hashfile terminó con {}", output.status).into());
    }
    let text = String::from_utf8_lossy(&output.stdout);
    Ok(parse_certutil_sha1_thumbprint(&text))
}

fn parse_certutil_sha1_thumbprint(stdout: &str) -> Option<String> {
    for line in stdout.lines() {
        let candidate = line.trim();
        if candidate.is_empty() || candidate.contains("hash") || candidate.contains("CertUtil") {
            continue;
        }
        let hex: String = candidate
            .split_whitespace()
            .flat_map(|part| part.chars())
            .filter(|ch| ch.is_ascii_hexdigit())
            .collect::<String>()
            .to_ascii_uppercase();
        if hex.len() == 40 {
            return Some(hex);
        }
    }
    None
}

#[cfg(windows)]
fn windows_root_store_has_thumbprint(
    thumbprint: &str,
) -> Result<bool, Box<dyn std::error::Error + Send + Sync>> {
    let output = std::process::Command::new("certutil.exe")
        .args(["-store", "Root"])
        .output()?;
    if !output.status.success() {
        return Err(format!("certutil -store terminó con {}", output.status).into());
    }
    let text = String::from_utf8_lossy(&output.stdout).to_ascii_uppercase();
    Ok(text.contains(&thumbprint.to_ascii_uppercase()))
}

#[cfg(windows)]
fn windows_remove_root_by_thumbprint(
    thumbprint: &str,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let formatted = thumbprint
        .chars()
        .collect::<Vec<_>>()
        .chunks(2)
        .map(|pair| pair.iter().collect::<String>())
        .collect::<Vec<_>>()
        .join(" ");
    let status = std::process::Command::new("certutil.exe")
        .args(["-delstore", "Root"])
        .arg(&formatted)
        .status()?;
    if status.success() || status.code() == Some(0x80092004_u32 as i32) {
        return Ok(());
    }
    Err(format!("certutil -delstore terminó con {status}").into())
}

fn write_secret(path: &std::path::Path, contents: &[u8]) -> io::Result<()> {
    use std::io::Write;
    let mut options = fs::OpenOptions::new();
    options.write(true).create_new(true);
    let mut file = options.open(path)?;
    file.write_all(contents)?;
    file.sync_all()?;
    restrict_to_service(path)
}

#[cfg(windows)]
fn restrict_to_service(path: &std::path::Path) -> io::Result<()> {
    let user = match (std::env::var("USERDOMAIN"), std::env::var("USERNAME")) {
        (Ok(domain), Ok(name)) => format!("{domain}\\{name}:F"),
        (_, Ok(name)) => format!("{name}:F"),
        _ => "SYSTEM:F".to_owned(),
    };
    let status = std::process::Command::new("icacls.exe")
        .arg(path)
        .args(["/inheritance:r", "/grant:r", "SYSTEM:F", "Administrators:F"])
        .arg(user)
        .status()?;
    if status.success() {
        Ok(())
    } else {
        Err(io::Error::other("icacls no pudo proteger el secreto"))
    }
}

#[cfg(not(windows))]
fn restrict_to_service(path: &std::path::Path) -> io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))
}

#[cfg(test)]
mod tests {
    use super::{constant_time_eq, parse_certutil_sha1_thumbprint};

    #[test]
    fn compares_tokens() {
        assert!(constant_time_eq(b"secret", b"secret"));
        assert!(!constant_time_eq(b"secret", b"other!"));
        assert!(!constant_time_eq(b"short", b"longer"));
    }

    #[test]
    fn parses_thumbprint_from_certutil_output() {
        let sample = "\
SHA1 hash of file:
aa bb cc dd ee ff 00 11 22 33 44 55 66 77 88 99 aa bb cc dd ee ff
CertUtil: -hashfile command completed successfully.";
        assert_eq!(
            parse_certutil_sha1_thumbprint(sample),
            Some("AABBCCDDEEFF00112233445566778899AABBCCDDEEFF".to_owned())
        );
    }
}
