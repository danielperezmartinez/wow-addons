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
    /// Release file names are `<prefix><version><suffix>.zip`. The version must
    /// read like the addon's `## Version`, because they are compared as text.
    pub file_prefix: &'static str,
    pub file_suffix: &'static str,
    /// Something the review found that the user should know before installing.
    pub note: Option<&'static str>,
    /// Newest first.
    pub reviewed: &'static [Reviewed],
}

pub const EXTERNAL_ADDONS: &[ExternalAddon] = &[
    ExternalAddon {
        name: "ForeverDungeonJournal",
        title: "DungeonJournal",
        author: "ExehnTV",
        project_id: 1707971,
        file_prefix: "DungeonJournal",
        file_suffix: "",
        note: Some(
            "Ojo: en las mazmorras calcula tu posición, un dato que el juego no da a los addons. Viene activado; se quita en sus opciones con «Desactivar la posición en directo».",
        ),
        reviewed: &[Reviewed {
            version: "4.0.3",
            file_id: 10662723,
            sha256: "01bb8b0b01a9a413f18a31e0e9c5298f1ff25496e64581f7f7a8cf82983430e5",
        }],
    },
    ExternalAddon {
        name: "ForeverMogIt",
        title: "Forever MogIt",
        author: "sk0lu",
        project_id: 1821953,
        file_prefix: "ForeverMogIt-v",
        file_suffix: "",
        note: None,
        reviewed: &[
            Reviewed {
                version: "1.3.14",
                file_id: 10658767,
                sha256: "26a5f402ef6f89a3b4d074c872a1662fb7329b5885c75cb291442826f887dc61",
            },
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
    },
    ExternalAddon {
        name: "OpenMap",
        title: "OpenMap",
        author: "jigrobbulus",
        project_id: 1735937,
        // Its `## Version` keeps the "v".
        file_prefix: "OpenMap-",
        file_suffix: "-forever",
        note: None,
        reviewed: &[Reviewed {
            version: "v0.8.19.2",
            file_id: 10415838,
            sha256: "c92e6148282f5e78794d8a0c396f19d0c2732885e881b68f962d50c4f5a6fe17",
        }],
    },
];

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

    /// The release file name of a version.
    pub fn file_name(&self, version: &str) -> String {
        format!("{}{version}{}.zip", self.file_prefix, self.file_suffix)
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
    /// Game versions the file is for ("1.60.1", "12.1.5"...).
    #[serde(default)]
    game_versions: Vec<String>,
}

/// Forever is 1.60 and later; the other clients (Classic Era 1.15, TBC 2.5,
/// retail 12.1...) may share the project. A file that names no version counts.
fn is_for_forever(versions: &[String]) -> bool {
    versions.is_empty()
        || versions.iter().any(|v| {
            v.strip_prefix("1.")
                .and_then(|rest| rest.split('.').next())
                .and_then(|minor| minor.parse::<u32>().ok())
                .is_some_and(|minor| minor >= 60)
        })
}

/// The newest stable, approved Forever file of `addon` in a CurseForge files page.
pub fn latest_from_json(addon: &ExternalAddon, json: &str) -> Result<ExternalRelease> {
    let page: FilesPage = serde_json::from_str(json.trim_start_matches('\u{feff}'))
        .map_err(|e| Error::Format(format!("lista de ficheros de CurseForge no válida: {e}")))?;
    let file = page
        .data
        .into_iter()
        .filter(|f| f.project_id == addon.project_id && f.release_type == 1 && f.status.unwrap_or(4) == 4)
        .filter(|f| is_for_forever(&f.game_versions))
        .max_by_key(|f| f.id)
        .ok_or_else(|| Error::Format(format!("CurseForge no tiene ninguna versión estable de {} para Forever", addon.title)))?;
    let version = version_from_file_name(addon, &file.file_name).ok_or_else(|| {
        Error::Format(format!("nombre de fichero inesperado en CurseForge: «{}»", file.file_name))
    })?;
    Ok(ExternalRelease { file_id: file.id, file_name: file.file_name, version, size: file.file_length })
}

/// `ForeverMogIt-v1.3.3.zip` → `1.3.3`. Only plain versions (digits, letters,
/// '.', '-', '_') are accepted, because the text is shown and compared.
fn version_from_file_name(addon: &ExternalAddon, file_name: &str) -> Option<String> {
    let version = file_name
        .strip_prefix(addon.file_prefix)?
        .strip_suffix(".zip")?
        .strip_suffix(addon.file_suffix)?;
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
        assert_eq!(m.last_reviewed().unwrap().version, "1.3.14");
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
    fn other_clients_are_skipped() {
        let file = |project: u64, id: u64, name: &str, game: &str| {
            format!(
                "{{\"id\":{id},\"projectId\":{project},\"fileName\":\"{name}\",\"fileLength\":5,\"releaseType\":1,\"status\":4,\"gameVersions\":[\"{game}\"]}}"
            )
        };
        let map = find("OpenMap").unwrap();
        let retail = file(1735937, 10415842, "OpenMap-v0.8.19.2-retail.zip", "12.1.5");
        let forever = file(1735937, 10415838, "OpenMap-v0.8.19.2-forever.zip", "1.60.1");
        let latest = latest_from_json(map, &format!("{{\"data\":[{retail},{forever}]}}")).unwrap();
        assert_eq!((latest.file_id, latest.version.as_str()), (10415838, "v0.8.19.2"), "retail is newer");
        assert_eq!(map.file_name(&latest.version), latest.file_name);
        assert!(latest_from_json(map, &format!("{{\"data\":[{retail}]}}")).is_err(), "only retail");

        let journal = find("ForeverDungeonJournal").unwrap();
        let era = file(1707971, 10700000, "DungeonJournalClassicEra.zip", "1.15.9");
        let forever = file(1707971, 10662723, "DungeonJournal4.0.3.zip", "1.60.1");
        let latest = latest_from_json(journal, &format!("{{\"data\":[{era},{forever}]}}")).unwrap();
        assert_eq!((latest.file_id, latest.version.as_str()), (10662723, "4.0.3"), "Classic Era is newer");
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
