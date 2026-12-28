//! Downloads from the public releases by direct link: no GitHub API and no
//! token. The tag is named in the URL, so it does not depend on which release
//! GitHub marks as the latest one.
//!
//! - `latest`: one .zip per addon plus versions.json.
//! - `externos`: external-addons.json, the list of addons by other authors.
//! - `instalador`: the app itself, described by app.json.

use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Read};
use std::path::Path;
use std::time::Duration;

use serde::Deserialize;
use sha2::{Digest, Sha256};

use super::error::{Error, Result};
use super::external::{self, ExternalAddon, ExternalRelease};
use super::versions;

pub const REPOSITORY: &str = "https://github.com/danielperezmartinez/wow-addons";
pub const ADDONS_BASE: &str = "https://github.com/danielperezmartinez/wow-addons/releases/download/latest/";
pub const APP_BASE: &str = "https://github.com/danielperezmartinez/wow-addons/releases/download/instalador/";
/// Web page of the app release, for the user to open in the browser.
pub const APP_RELEASE: &str = "https://github.com/danielperezmartinez/wow-addons/releases/tag/instalador";
pub const APP_JSON_URL: &str = "https://github.com/danielperezmartinez/wow-addons/releases/download/instalador/app.json";
pub const EXTERNALS_JSON_URL: &str = "https://github.com/danielperezmartinez/wow-addons/releases/download/externos/external-addons.json";

const TIMEOUT: Duration = Duration::from_secs(60);
/// Whole download of a .zip: some external addons weigh over 200 MB. A stalled
/// connection still fails after `TIMEOUT` without data.
const DOWNLOAD_TIMEOUT: Duration = Duration::from_secs(30 * 60);

/// The app as published in the `instalador` release (its app.json).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct AppRelease {
    pub version: String,
    /// File name of the installer in the same release.
    pub setup: String,
    /// SHA-256 of the installer, in hex.
    pub sha256: String,
}

impl AppRelease {
    /// Parses and checks app.json.
    pub fn parse(json: &str) -> Result<AppRelease> {
        let json = json.trim_start_matches('\u{feff}');
        let app: AppRelease = serde_json::from_str(json)
            .map_err(|e| Error::Format(format!("app.json no válido: {e}")))?;
        if parse_version(&app.version).is_none() {
            return Err(Error::Format(format!("app.json no válido: versión «{}»", app.version)));
        }
        let plain_name = !app.setup.is_empty()
            && !app.setup.contains(['/', '\\', ':'])
            && app.setup.trim_matches('.').len() == app.setup.len();
        if !plain_name {
            return Err(Error::Format(format!("app.json no válido: instalador «{}»", app.setup)));
        }
        if app.sha256.len() != 64 || !app.sha256.bytes().all(|c| c.is_ascii_hexdigit()) {
            return Err(Error::Format("app.json no válido: sha256".to_string()));
        }
        Ok(app)
    }

    pub fn setup_url(&self) -> String {
        format!("{APP_BASE}{}", escape_data_string(&self.setup))
    }
}

/// Synchronous client; the UI calls it from a worker thread.
pub struct Client {
    agent: ureq::Agent,
}

impl Client {
    pub fn new(app_version: &str) -> Client {
        let config = ureq::Agent::config_builder()
            .timeout_global(Some(TIMEOUT))
            .timeout_per_read(Some(TIMEOUT))
            .user_agent(format!("wow-addons-AddonUpdater/{app_version}"))
            .http_status_as_error(false)
            .build();
        Client { agent: ureq::Agent::new_with_config(config) }
    }

    /// Addon name → version, from versions.json.
    pub fn versions(&self) -> Result<BTreeMap<String, String>> {
        let bytes = self.get_bytes(&format!("{ADDONS_BASE}versions.json"), "versions.json")?;
        versions::parse(&String::from_utf8_lossy(&bytes))
    }

    /// Downloads `<addon>.zip` to `destination`, creating its folder.
    pub fn download_addon(&self, addon_name: &str, destination: &Path) -> Result<()> {
        let url = format!("{ADDONS_BASE}{}.zip", escape_data_string(addon_name));
        self.download(&url, &format!("{addon_name}.zip"), destination)
    }

    /// The app.json of the `instalador` release.
    pub fn latest_app(&self) -> Result<AppRelease> {
        let bytes = self.get_bytes(APP_JSON_URL, "app.json")?;
        AppRelease::parse(&String::from_utf8_lossy(&bytes))
    }

    /// Downloads the installer to `destination` and checks its SHA-256; on a
    /// mismatch the file is deleted and the result is `Error::Checksum`.
    pub fn download_setup(&self, app: &AppRelease, destination: &Path) -> Result<()> {
        self.download(&app.setup_url(), &app.setup, destination)?;
        verify_sha256(destination, &app.sha256, &app.setup)
    }

    /// The published external-addons.json, not checked yet (see `external::load_list`).
    pub fn external_list(&self) -> Result<String> {
        let bytes = self.get_bytes(EXTERNALS_JSON_URL, "external-addons.json")?;
        Ok(String::from_utf8_lossy(&bytes).into_owned())
    }

    /// The newest stable file of an external addon on CurseForge.
    pub fn latest_external(&self, addon: &ExternalAddon) -> Result<ExternalRelease> {
        let bytes = self.get_bytes(&addon.files_url(), &format!("la lista de versiones de {}", addon.title))?;
        external::latest_from_json(addon, &String::from_utf8_lossy(&bytes))
    }

    /// Downloads one CurseForge file of an external addon to `destination` and
    /// checks it (see `verify_external`).
    pub fn download_external(&self, addon: &ExternalAddon, file: &ExternalRelease, destination: &Path) -> Result<()> {
        self.download(&addon.download_url(file.file_id), &file.file_name, destination)?;
        verify_external(addon, file, destination)
    }

    fn call(&self, url: &str, what: &str, timeout: Duration) -> Result<ureq::http::Response<ureq::Body>> {
        // Never reuse a cached copy: the releases are replaced in place.
        let response = self
            .agent
            .get(url)
            .config()
            .timeout_global(Some(timeout))
            .build()
            .header("Cache-Control", "no-cache, no-store")
            .header("Pragma", "no-cache")
            .call()
            .map_err(network_error)?;
        let status = response.status().as_u16();
        if !(200..300).contains(&status) {
            return Err(Error::Http { what: what.to_string(), status });
        }
        Ok(response)
    }

    fn get_bytes(&self, url: &str, what: &str) -> Result<Vec<u8>> {
        let mut response = self.call(url, what, TIMEOUT)?;
        response.body_mut().read_to_vec().map_err(network_error)
    }

    fn download(&self, url: &str, what: &str, destination: &Path) -> Result<()> {
        let response = self.call(url, what, DOWNLOAD_TIMEOUT)?;
        if let Some(parent) = destination.parent().filter(|p| !p.as_os_str().is_empty()) {
            fs::create_dir_all(parent)?;
        }
        let mut input = response.into_body().into_reader();
        let mut output = fs::File::create(destination)?;
        io::copy(&mut input, &mut output)?;
        Ok(())
    }
}

fn network_error(e: ureq::Error) -> Error {
    match e {
        ureq::Error::Timeout(_) => Error::Timeout,
        ureq::Error::Io(io) if io.kind() == io::ErrorKind::TimedOut => Error::Timeout,
        other => Error::Network(format!("Error de red: {other}")),
    }
}

/// Checks the SHA-256 of a file; on a mismatch deletes it and fails with
/// `Error::Checksum` (`what` names the file in the message).
pub fn verify_sha256(path: &Path, expected_hex: &str, what: &str) -> Result<()> {
    let mut file = fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        hasher.update(&buffer[..n]);
    }
    drop(file);
    let actual: String = hasher.finalize().iter().map(|b| format!("{b:02x}")).collect();
    if actual.eq_ignore_ascii_case(expected_hex.trim()) {
        return Ok(());
    }
    let _ = fs::remove_file(path);
    Err(Error::Checksum { file: what.to_string() })
}

/// A downloaded external file must have the size CurseForge announced and, if
/// it is a version reviewed in the repo, that review's SHA-256. Otherwise the
/// file is deleted.
pub fn verify_external(addon: &ExternalAddon, file: &ExternalRelease, path: &Path) -> Result<()> {
    let size = fs::metadata(path)?.len();
    if file.size > 0 && size != file.size {
        let _ = fs::remove_file(path);
        return Err(Error::InvalidData(format!(
            "{} no tiene el tamaño que anuncia CurseForge ({size} frente a {} bytes): se ha borrado la descarga",
            file.file_name, file.size
        )));
    }
    match addon.reviewed_file(file.file_id) {
        Some(reviewed) => verify_sha256(path, &reviewed.sha256, &file.file_name),
        None => Ok(()),
    }
}

/// Dotted numeric version ("0.2.0", optional leading 'v'), or `None`.
fn parse_version(text: &str) -> Option<Vec<u64>> {
    let text = text.trim();
    let text = text.strip_prefix(['v', 'V']).unwrap_or(text);
    if text.is_empty() {
        return None;
    }
    text.split('.')
        .map(|part| {
            if part.is_empty() || !part.bytes().all(|c| c.is_ascii_digit()) {
                None
            } else {
                part.parse().ok()
            }
        })
        .collect()
}

/// True if `candidate` is a higher version than `current`. Missing parts count
/// as 0 ("0.2" == "0.2.0"); anything that is not dotted numbers is never newer.
pub fn is_newer(current: &str, candidate: &str) -> bool {
    let (Some(mut cur), Some(mut cand)) = (parse_version(current), parse_version(candidate)) else {
        return false;
    };
    let len = cur.len().max(cand.len());
    cur.resize(len, 0);
    cand.resize(len, 0);
    cand > cur
}

/// Percent-encodes everything but the unreserved characters, like .NET's
/// `Uri.EscapeDataString`.
fn escape_data_string(text: &str) -> String {
    let mut out = String::new();
    for b in text.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_util::TempDir;

    const HELLO_SHA: &str = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824";

    #[test]
    fn newer_versions() {
        assert!(is_newer("0.2.0", "0.3.0"));
        assert!(is_newer("0.2.0", "0.2.1"));
        assert!(is_newer("0.9.9", "1.0.0"));
        assert!(is_newer("0.2.9", "0.2.10"), "numeric, not text");
        assert!(is_newer("0.2", "0.2.1"));
        assert!(is_newer("v0.2.0", "V0.2.1"));
        assert!(!is_newer("0.2.0", "0.2.0"));
        assert!(!is_newer("0.2.0", "0.2"), "missing parts are 0");
        assert!(!is_newer("0.3.0", "0.2.9"));
        assert!(!is_newer("0.2.0", "0.3.0-beta"), "not numeric");
        assert!(!is_newer("0.2.0", ""));
        assert!(!is_newer("0.2.0", "1..0"));
        assert!(!is_newer("garbage", "1.0.0"), "unknown current never updates");
    }

    #[test]
    fn app_json() {
        let json = format!(
            "{{\"version\":\"0.2.0\",\"setup\":\"AddonUpdater-Setup.exe\",\"sha256\":\"{HELLO_SHA}\"}}"
        );
        let app = AppRelease::parse(&json).unwrap();
        assert_eq!(app.version, "0.2.0");
        assert_eq!(app.setup, "AddonUpdater-Setup.exe");
        assert_eq!(app.sha256, HELLO_SHA);
        assert_eq!(
            app.setup_url(),
            "https://github.com/danielperezmartinez/wow-addons/releases/download/instalador/AddonUpdater-Setup.exe"
        );

        let bad = |version: &str, setup: &str, sha: &str| {
            AppRelease::parse(&format!("{{\"version\":\"{version}\",\"setup\":\"{setup}\",\"sha256\":\"{sha}\"}}"))
        };
        assert!(matches!(bad("x", "a.exe", HELLO_SHA), Err(Error::Format(_))), "bad version");
        assert!(bad("1.0", "../a.exe", HELLO_SHA).is_err(), "path in setup");
        assert!(bad("1.0", "a\\\\b.exe", HELLO_SHA).is_err(), "backslash in setup");
        assert!(bad("1.0", "..", HELLO_SHA).is_err(), "dots");
        assert!(bad("1.0", "", HELLO_SHA).is_err(), "empty setup");
        assert!(bad("1.0", "a.exe", "abc").is_err(), "short sha");
        assert!(bad("1.0", "a.exe", &"g".repeat(64)).is_err(), "not hex");
        assert!(AppRelease::parse("{\"version\":\"1.0\"}").is_err(), "missing fields");
        assert!(AppRelease::parse("not json").is_err());
    }

    #[test]
    fn sha_check() {
        let tmp = TempDir::new();
        let file = tmp.path().join("setup.exe");
        fs::write(&file, "hello").unwrap();
        verify_sha256(&file, &HELLO_SHA.to_uppercase(), "setup.exe").unwrap();
        assert!(file.is_file(), "kept when it matches");

        let wrong = "0".repeat(64);
        let err = verify_sha256(&file, &wrong, "setup.exe").unwrap_err();
        assert!(matches!(err, Error::Checksum { .. }));
        assert!(!file.exists(), "deleted on mismatch");
        assert!(err.to_string().starts_with("setup.exe no coincide"));
        assert!(matches!(verify_sha256(&file, &wrong, "setup.exe"), Err(Error::Io(_))), "missing file");
    }

    #[test]
    fn external_check() {
        let tmp = TempDir::new();
        let path = tmp.path().join("x.zip");
        let addon = ExternalAddon {
            name: "Demo".into(),
            title: "Demo".into(),
            author: "someone".into(),
            project_id: 1,
            file_prefix: "Demo-v".into(),
            file_suffix: "".into(),
            note: None,
            reviewed: vec![external::Reviewed { version: "1.0".into(), file_id: 7, sha256: HELLO_SHA.into() }],
        };
        let file = |id: u64, size: u64| ExternalRelease { file_id: id, file_name: "Demo-v1.0.zip".into(), version: "1.0".into(), size };

        fs::write(&path, "hello").unwrap();
        verify_external(&addon, &file(7, 5), &path).unwrap();
        verify_external(&addon, &file(8, 0), &path).unwrap();
        assert!(path.is_file(), "reviewed file kept, not reviewed one accepted");

        assert!(matches!(verify_external(&addon, &file(8, 6), &path), Err(Error::InvalidData(_))), "size");
        assert!(!path.exists(), "deleted on wrong size");

        fs::write(&path, "hellO").unwrap();
        assert!(matches!(verify_external(&addon, &file(7, 5), &path), Err(Error::Checksum { .. })), "reviewed file changed");
        assert!(!path.exists(), "deleted on wrong hash");
    }

    #[test]
    fn messages_and_urls() {
        assert_eq!(
            Error::Http { what: "versions.json".into(), status: 404 }.to_string(),
            "No se pudo descargar versions.json: HTTP 404 (¿se está publicando la release en este momento? prueba en un minuto)"
        );
        assert_eq!(
            Error::Http { what: "A.zip".into(), status: 500 }.to_string(),
            "No se pudo descargar A.zip: HTTP 500"
        );
        assert_eq!(Error::Timeout.to_string(), "tiempo de espera agotado");
        assert_eq!(escape_data_string("My Addon/ñ.x~"), "My%20Addon%2F%C3%B1.x~");
        assert!(ADDONS_BASE.starts_with(REPOSITORY) && APP_JSON_URL.starts_with(APP_BASE));
        assert!(APP_RELEASE.starts_with(REPOSITORY) && EXTERNALS_JSON_URL.starts_with(REPOSITORY));
        let _ = Client::new("0.2.0");
    }
}
