//! Addons by other authors ("externos"): not in this repo, installed from
//! CurseForge. Unlike ours, they are never updated by "Actualizar todo": each
//! install or update asks first, so the user can review the new version.
//!
//! The list is fixed here (adding one means reviewing it and releasing a new
//! version of the app). The latest file comes from the files list of the
//! CurseForge website, which needs no API key; the download is the website's
//! own download link.

use serde::Deserialize;

use super::error::{Error, Result};
use super::installer::is_valid_addon_name;

/// A version reviewed in this repo (docs/Tareas): the exact CurseForge file
/// and the SHA-256 of its .zip. A download of that file must match it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Reviewed {
    pub version: &'static str,
    pub file_id: u64,
    pub sha256: &'static str,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ExternalAddon {
    /// Folder in Interface\AddOns (the zip must hold only this folder).
    pub name: &'static str,
    pub title: &'static str,
    pub author: &'static str,
    pub project_id: u64,
    /// Release file names are `<prefix><version>.zip`.
    pub file_prefix: &'static str,
    /// Newest first.
    pub reviewed: &'static [Reviewed],
}

pub const EXTERNAL_ADDONS: &[ExternalAddon] = &[ExternalAddon {
    name: "ForeverMogIt",
    title: "Forever MogIt",
    author: "sk0lu",
    project_id: 1821953,
    file_prefix: "ForeverMogIt-v",
    reviewed: &[
        Reviewed {
            version: "1.3.11",
            file_id: 10527139,
            sha256: "e35e25326a57e3b1db9209c52fcbfd233deffcf82843a59c3d597ca05b077fe2",
        },
        Reviewed {
            version: "1.3.3",
            file_id: 10207543,
            sha256: "7466d33cf59ecdabbfefc976764148afe00613864761ac2cf3a434d9d18bbd7c",
        },
    ],
}];

const CURSEFORGE_API: &str = "https://www.curseforge.com/api/v1/mods/";

pub fn find(name: &str) -> Option<&'static ExternalAddon> {
    EXTERNAL_ADDONS.iter().find(|a| a.name == name)
}

impl ExternalAddon {
    /// The project page (CurseForge redirects the short link to it).
    pub fn page_url(&self) -> String {
        format!("https://www.curseforge.com/projects/{}", self.project_id)
    }

    /// The newest files first, alphas left out.
    pub fn files_url(&self) -> String {
        format!(
            "{CURSEFORGE_API}{}/files?pageIndex=0&pageSize=20&sort=dateCreated&sortDescending=true&removeAlphas=true",
            self.project_id
        )
    }

    pub fn download_url(&self, file_id: u64) -> String {
        format!("{CURSEFORGE_API}{}/files/{file_id}/download", self.project_id)
    }

    /// The review of this exact file, if it was reviewed.
    pub fn reviewed_file(&self, file_id: u64) -> Option<&'static Reviewed> {
        self.reviewed.iter().find(|r| r.file_id == file_id)
    }

    /// The newest version reviewed in the repo.
    pub fn last_reviewed(&self) -> Option<&'static Reviewed> {
        self.reviewed.first()
    }
}

/// One release file on CurseForge, as the installer uses it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ExternalRelease {
    pub file_id: u64,
    pub file_name: String,
    pub version: String,
    /// Size in bytes announced by CurseForge (0 if unknown).
    pub size: u64,
}

#[derive(Deserialize)]
struct FilesPage {
    data: Vec<CfFile>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CfFile {
    id: u64,
    project_id: u64,
    file_name: String,
    #[serde(default)]
    file_length: u64,
    /// 1 release, 2 beta, 3 alpha.
    release_type: u8,
    /// 4 = approved; missing counts as approved.
    #[serde(default)]
    status: Option<u32>,
}

/// The newest stable, approved file of `addon` in a CurseForge files page.
pub fn latest_from_json(addon: &ExternalAddon, json: &str) -> Result<ExternalRelease> {
    let page: FilesPage = serde_json::from_str(json.trim_start_matches('\u{feff}'))
        .map_err(|e| Error::Format(format!("lista de ficheros de CurseForge no válida: {e}")))?;
    let file = page
        .data
        .into_iter()
        .filter(|f| f.project_id == addon.project_id && f.release_type == 1 && f.status.unwrap_or(4) == 4)
        .max_by_key(|f| f.id)
        .ok_or_else(|| Error::Format(format!("CurseForge no tiene ninguna versión estable de {}", addon.title)))?;
    let version = version_from_file_name(addon, &file.file_name).ok_or_else(|| {
        Error::Format(format!("nombre de fichero inesperado en CurseForge: «{}»", file.file_name))
    })?;
    Ok(ExternalRelease { file_id: file.id, file_name: file.file_name, version, size: file.file_length })
}

/// `ForeverMogIt-v1.3.3.zip` → `1.3.3`. Only plain versions (digits, letters,
/// '.', '-', '_') are accepted, because the text is shown and compared.
fn version_from_file_name(addon: &ExternalAddon, file_name: &str) -> Option<String> {
    let version = file_name.strip_prefix(addon.file_prefix)?.strip_suffix(".zip")?;
    (is_valid_addon_name(version) && version.len() <= 32).then(|| version.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mogit() -> &'static ExternalAddon {
        find("ForeverMogIt").unwrap()
    }

    fn file(id: u64, name: &str, release_type: u8, status: u32) -> String {
        format!(
            "{{\"id\":{id},\"projectId\":1821953,\"fileName\":\"{name}\",\"displayName\":\"{name}\",\"fileLength\":287083,\"releaseType\":{release_type},\"status\":{status},\"gameVersions\":[\"1.60.1\"]}}"
        )
    }

    #[test]
    fn list_is_sane() {
        for addon in EXTERNAL_ADDONS {
            assert!(is_valid_addon_name(addon.name), "{}", addon.name);
            assert!(!addon.reviewed.is_empty(), "{} was never reviewed", addon.name);
            for r in addon.reviewed {
                assert_eq!(r.sha256.len(), 64);
                assert!(r.sha256.bytes().all(|c| c.is_ascii_hexdigit()));
            }
        }
        assert!(find("RaidStyleFrames").is_none());
        let m = mogit();
        assert_eq!(m.last_reviewed().unwrap().version, "1.3.11");
        assert_eq!(m.reviewed_file(10527139).unwrap().version, "1.3.11");
        assert_eq!(m.reviewed_file(10207543).unwrap().version, "1.3.3");
        assert!(m.reviewed_file(1).is_none());
    }

    #[test]
    fn urls() {
        let m = mogit();
        assert_eq!(
            m.download_url(10207543),
            "https://www.curseforge.com/api/v1/mods/1821953/files/10207543/download"
        );
        assert!(m.files_url().starts_with("https://www.curseforge.com/api/v1/mods/1821953/files?"));
        assert_eq!(m.page_url(), "https://www.curseforge.com/projects/1821953");
    }

    #[test]
    fn latest_is_the_newest_stable_file() {
        let json = format!(
            "{{\"data\":[{},{},{},{}]}}",
            file(10300000, "ForeverMogIt-v1.4.0-beta.zip", 2, 4),
            file(10207543, "ForeverMogIt-v1.3.3.zip", 1, 4),
            file(10250000, "ForeverMogIt-v1.3.4.zip", 1, 3),
            file(10174762, "ForeverMogIt-v1.3.2.zip", 1, 4),
        );
        let latest = latest_from_json(mogit(), &json).unwrap();
        assert_eq!(
            latest,
            ExternalRelease {
                file_id: 10207543,
                file_name: "ForeverMogIt-v1.3.3.zip".into(),
                version: "1.3.3".into(),
                size: 287083
            },
            "betas and files not approved are skipped"
        );
    }

    #[test]
    fn bad_lists() {
        let m = mogit();
        assert!(matches!(latest_from_json(m, "not json"), Err(Error::Format(_))));
        assert!(latest_from_json(m, "{\"data\":[]}").is_err(), "empty");
        let other = file(1, "ForeverMogIt-v9.zip", 1, 4).replace("1821953", "42");
        assert!(latest_from_json(m, &format!("{{\"data\":[{other}]}}")).is_err(), "other project");
        for name in ["Other-v1.0.zip", "ForeverMogIt-v1.0.rar", "ForeverMogIt-v.zip", "ForeverMogIt-v1/../x.zip"] {
            let json = format!("{{\"data\":[{}]}}", file(1, name, 1, 4));
            assert!(latest_from_json(m, &json).is_err(), "{name}");
        }
        let no_status = "{\"data\":[{\"id\":5,\"projectId\":1821953,\"fileName\":\"ForeverMogIt-v2.0.zip\",\"releaseType\":1}]}";
        let latest = latest_from_json(m, no_status).unwrap();
        assert_eq!((latest.version.as_str(), latest.size), ("2.0", 0));
    }
}
