//! Addons by other authors ("externos"): not in this repo, installed from
//! CurseForge. Unlike ours, they are never updated by "Actualizar todo": each
//! install or update asks first, so the user can review the new version.
//!
//! The list is external-addons.json, in the root of the repo and published in
//! the `externos` release: adding an addon or a reviewed version means editing
//! that file, not releasing a new version of the app. The latest file of each
//! addon comes from the files list of the CurseForge website, which needs no API
//! key; the download is the website's own download link.

use std::collections::BTreeSet;
use std::fs;
use std::path::Path;

use serde::Deserialize;

use super::error::{Error, Result};
use super::installer::is_valid_addon_name;

/// A version reviewed in this repo (docs/Tareas): the exact CurseForge file
/// and the SHA-256 of its .zip. A download of that file must match it.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Reviewed {
    pub version: String,
    pub file_id: u64,
    pub sha256: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExternalAddon {
    /// Folder in Interface\AddOns (the zip must hold only this folder).
    pub name: String,
    pub title: String,
    pub author: String,
    pub project_id: u64,
    /// Release file names are `<prefix><version><suffix>.zip`. The version must
    /// read like the addon's `## Version`, because they are compared as text.
    pub file_prefix: String,
    pub file_suffix: String,
    /// Something the review found that the user should know before installing.
    #[serde(default)]
    pub note: Option<String>,
    /// Newest first.
    pub reviewed: Vec<Reviewed>,
}

#[derive(Deserialize)]
struct ListFile {
    addons: Vec<ExternalAddon>,
}

/// Parses and checks external-addons.json. One bad entry rejects the whole file
/// (scripts/check-external-addons.sh applies the same rules before publishing).
/// Unknown fields are ignored, so the file can grow without breaking old apps.
pub fn parse_list(json: &str) -> Result<Vec<ExternalAddon>> {
    let bad = |what: String| Error::Format(format!("lista de addons externos no válida: {what}"));
    let list: ListFile = serde_json::from_str(json.trim_start_matches('\u{feff}')).map_err(|e| bad(e.to_string()))?;
    let mut names = BTreeSet::new();
    for addon in &list.addons {
        if let Some(field) = addon.invalid_field() {
            return Err(bad(format!("{field} de «{}»", addon.name)));
        }
        // Windows folders ignore case.
        if !names.insert(addon.name.to_ascii_lowercase()) {
            return Err(bad(format!("«{}» repetido", addon.name)));
        }
    }
    Ok(list.addons)
}

/// The list to use, given the result of downloading it: the published one, which
/// is then saved in `cache`, or else the last one saved. The second value is why
/// the published one could not be used.
pub fn load_list(downloaded: Result<String>, cache: Option<&Path>) -> (Vec<ExternalAddon>, Option<Error>) {
    match downloaded.and_then(|json| parse_list(&json).map(|list| (json, list))) {
        Ok((json, list)) => {
            // Without a saved copy the app works the same while there is network.
            if let Some(cache) = cache {
                let _ = cache.parent().map_or(Ok(()), fs::create_dir_all).and_then(|()| fs::write(cache, json));
            }
            (list, None)
        }
        Err(e) => {
            let saved = cache.and_then(|c| fs::read_to_string(c).ok()).and_then(|json| parse_list(&json).ok());
            (saved.unwrap_or_default(), Some(e))
        }
    }
}

/// Text shown to the user: one line, not blank, not too long.
fn is_valid_text(text: &str, max: usize) -> bool {
    !text.trim().is_empty() && text.chars().count() <= max && !text.chars().any(|c| c.is_ascii_control())
}

fn is_valid_version(version: &str) -> bool {
    is_valid_addon_name(version) && version.len() <= 32
}

const CURSEFORGE_API: &str = "https://www.curseforge.com/api/v1/mods/";

impl ExternalAddon {
    /// The first field with a value that is not acceptable, if any.
    fn invalid_field(&self) -> Option<&'static str> {
        let reviewed_ok = |r: &Reviewed| {
            is_valid_version(&r.version)
                && r.file_id > 0
                && r.sha256.len() == 64
                && r.sha256.bytes().all(|c| matches!(c, b'0'..=b'9' | b'a'..=b'f'))
        };
        let newest_first = self.reviewed.windows(2).all(|w| w[0].file_id > w[1].file_id);
        let checks = [
            // Windows drops a final dot, so "X." would be the folder of "X".
            ("name", is_valid_addon_name(&self.name) && !self.name.ends_with('.')),
            ("title", is_valid_text(&self.title, 64)),
            ("author", is_valid_text(&self.author, 64)),
            ("note", self.note.as_deref().is_none_or(|n| is_valid_text(n, 600))),
            ("projectId", self.project_id > 0),
            ("filePrefix", is_valid_addon_name(&self.file_prefix)),
            ("fileSuffix", self.file_suffix.is_empty() || is_valid_addon_name(&self.file_suffix)),
            ("reviewed", !self.reviewed.is_empty() && newest_first && self.reviewed.iter().all(reviewed_ok)),
        ];
        checks.iter().find(|(_, ok)| !ok).map(|(field, _)| *field)
    }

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
    pub fn reviewed_file(&self, file_id: u64) -> Option<&Reviewed> {
        self.reviewed.iter().find(|r| r.file_id == file_id)
    }

    /// The newest version reviewed in the repo.
    pub fn last_reviewed(&self) -> Option<&Reviewed> {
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
        .strip_prefix(addon.file_prefix.as_str())?
        .strip_suffix(".zip")?
        .strip_suffix(addon.file_suffix.as_str())?;
    is_valid_version(version).then(|| version.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_util::TempDir;

    fn addon(name: &str, project_id: u64, prefix: &str, suffix: &str, reviewed: &[(&str, u64)]) -> ExternalAddon {
        ExternalAddon {
            name: name.into(),
            title: name.into(),
            author: "someone".into(),
            project_id,
            file_prefix: prefix.into(),
            file_suffix: suffix.into(),
            note: None,
            reviewed: reviewed
                .iter()
                .map(|(v, id)| Reviewed { version: v.to_string(), file_id: *id, sha256: "a".repeat(64) })
                .collect(),
        }
    }

    fn mogit() -> ExternalAddon {
        addon("ForeverMogIt", 1821953, "ForeverMogIt-v", "", &[("1.3.14", 10658767), ("1.3.11", 10527139)])
    }

    /// A list with one valid addon, after replacing `from` with `to` in it.
    fn list_with(from: &str, to: &str) -> String {
        let sha = "a".repeat(64);
        let json = format!(
            r#"{{"addons":[{{"name":"Demo","title":"The demo","author":"someone","projectId":7,"filePrefix":"Demo-v","fileSuffix":"","reviewed":[{{"version":"1.1","fileId":9,"sha256":"{sha}"}},{{"version":"1.0","fileId":8,"sha256":"{sha}"}}]}}]}}"#
        );
        assert!(json.contains(from), "{from}");
        json.replacen(from, to, 1)
    }

    fn file(id: u64, name: &str, release_type: u8, status: u32) -> String {
        format!(
            "{{\"id\":{id},\"projectId\":1821953,\"fileName\":\"{name}\",\"displayName\":\"{name}\",\"fileLength\":287083,\"releaseType\":{release_type},\"status\":{status},\"gameVersions\":[\"1.60.1\"]}}"
        )
    }

    /// The file of the repo, whatever it lists today.
    #[test]
    fn published_list_is_valid() {
        parse_list(include_str!("../../../../external-addons.json")).unwrap();
    }

    #[test]
    fn list_is_checked() {
        let list = parse_list(&list_with("Demo", "Demo")).unwrap();
        assert_eq!(list.len(), 1);
        assert_eq!((list[0].project_id, &list[0].note), (7, &None));
        assert_eq!(list[0].last_reviewed().unwrap().version, "1.1");
        assert_eq!(list[0].reviewed_file(8).unwrap().version, "1.0");
        assert!(list[0].reviewed_file(1).is_none());
        let extra = parse_list(&list_with("\"projectId\"", "\"note\":\"Ojo\",\"future\":[1],\"projectId\"")).unwrap();
        assert_eq!(extra[0].note.as_deref(), Some("Ojo"), "note read, unknown field ignored");

        for (from, to) in [
            ("\"Demo\"", "\"../Demo\""),
            ("\"Demo\"", "\"Demo.\""),
            ("\"Demo\"", "\"\""),
            ("The demo", " "),
            ("The demo", "The\\ndemo"),
            ("someone", ""),
            ("\"projectId\":7", "\"projectId\":0"),
            ("\"projectId\":7", "\"projectId\":-7"),
            ("\"projectId\":7,", ""),
            ("Demo-v", "Demo/"),
            ("\"fileSuffix\":\"\"", "\"fileSuffix\":\"?x\""),
            ("\"1.1\"", "\"1 1\""),
            ("\"fileId\":9", "\"fileId\":8"),
            ("\"fileId\":9", "\"fileId\":3"),
            ("aaaa", "aaa"),
            ("aaaa", "aaag"),
            ("aaaa", "aaaA"),
        ] {
            assert!(matches!(parse_list(&list_with(from, to)), Err(Error::Format(_))), "{from} → {to}");
        }
        assert!(parse_list("not json").is_err());
        assert!(parse_list("{}").is_err());

        let entry = list_with("Demo", "Demo");
        let entry = entry.strip_prefix("{\"addons\":[").unwrap().strip_suffix("]}").unwrap();
        let twice = format!("{{\"addons\":[{entry},{}]}}", entry.replacen("\"Demo\"", "\"DEMO\"", 1));
        assert!(parse_list(&twice).unwrap_err().to_string().contains("repetido"));
        let never = without_reviews(entry);
        assert!(parse_list(&never).is_err(), "never reviewed");
    }

    fn without_reviews(entry: &str) -> String {
        let at = entry.find("\"reviewed\":[").unwrap();
        format!("{{\"addons\":[{}\"reviewed\":[]}}]}}", &entry[..at])
    }

    #[test]
    fn last_good_list_is_kept() {
        let tmp = TempDir::new();
        let cache = tmp.path().join("new folder").join("external-addons.json");
        let (list, error) = load_list(Err(Error::Timeout), Some(&cache));
        assert!(list.is_empty() && matches!(error, Some(Error::Timeout)), "nothing saved yet");

        let (list, error) = load_list(Ok(list_with("Demo", "Demo")), Some(&cache));
        assert!(list.len() == 1 && error.is_none());
        let (list, error) = load_list(Err(Error::Timeout), Some(&cache));
        assert!(list.len() == 1 && error.is_some(), "saved copy without network");
        let (list, error) = load_list(Ok("broken".into()), Some(&cache));
        assert!(list.len() == 1 && error.is_some(), "a bad file does not replace the saved copy");
        assert!(parse_list(&fs::read_to_string(&cache).unwrap()).is_ok());

        fs::write(&cache, "broken").unwrap();
        assert!(load_list(Err(Error::Timeout), Some(&cache)).0.is_empty(), "the saved copy is checked too");
        assert_eq!(load_list(Ok(list_with("Demo", "Demo")), None).0.len(), 1, "no place to save");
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
        let latest = latest_from_json(&mogit(), &json).unwrap();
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
        let map = addon("OpenMap", 1735937, "OpenMap-", "-forever", &[]);
        let retail = file(1735937, 10415842, "OpenMap-v0.8.19.2-retail.zip", "12.1.5");
        let forever = file(1735937, 10415838, "OpenMap-v0.8.19.2-forever.zip", "1.60.1");
        let latest = latest_from_json(&map, &format!("{{\"data\":[{retail},{forever}]}}")).unwrap();
        assert_eq!((latest.file_id, latest.version.as_str()), (10415838, "v0.8.19.2"), "retail is newer");
        assert_eq!(map.file_name(&latest.version), latest.file_name);
        assert!(latest_from_json(&map, &format!("{{\"data\":[{retail}]}}")).is_err(), "only retail");

        let journal = addon("ForeverDungeonJournal", 1707971, "DungeonJournal", "", &[]);
        let era = file(1707971, 10700000, "DungeonJournalClassicEra.zip", "1.15.9");
        let forever = file(1707971, 10662723, "DungeonJournal4.0.3.zip", "1.60.1");
        let latest = latest_from_json(&journal, &format!("{{\"data\":[{era},{forever}]}}")).unwrap();
        assert_eq!((latest.file_id, latest.version.as_str()), (10662723, "4.0.3"), "Classic Era is newer");
    }

    #[test]
    fn bad_lists() {
        let m = mogit();
        assert!(matches!(latest_from_json(&m, "not json"), Err(Error::Format(_))));
        assert!(latest_from_json(&m, "{\"data\":[]}").is_err(), "empty");
        let other = file(1, "ForeverMogIt-v9.zip", 1, 4).replace("1821953", "42");
        assert!(latest_from_json(&m, &format!("{{\"data\":[{other}]}}")).is_err(), "other project");
        for name in ["Other-v1.0.zip", "ForeverMogIt-v1.0.rar", "ForeverMogIt-v.zip", "ForeverMogIt-v1/../x.zip"] {
            let json = format!("{{\"data\":[{}]}}", file(1, name, 1, 4));
            assert!(latest_from_json(&m, &json).is_err(), "{name}");
        }
        let no_status = "{\"data\":[{\"id\":5,\"projectId\":1821953,\"fileName\":\"ForeverMogIt-v2.0.zip\",\"releaseType\":1}]}";
        let latest = latest_from_json(&m, no_status).unwrap();
        assert_eq!((latest.version.as_str(), latest.size), ("2.0", 0));
    }
}
