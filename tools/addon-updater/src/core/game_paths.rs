//! Paths inside a game client folder such as `World of Warcraft\_forever_`.

use std::fs;
use std::path::{Path, PathBuf};

pub const FOREVER_FOLDER: &str = "_forever_";

/// Default locations tried when there is no saved setting.
pub const DEFAULT_CANDIDATES: [&str; 2] = [
    r"C:\Program Files (x86)\World of Warcraft\_forever_",
    r"C:\Program Files\World of Warcraft\_forever_",
];

pub fn add_ons_dir(game_dir: &Path) -> PathBuf {
    game_dir.join("Interface").join("AddOns")
}

pub fn accounts_dir(game_dir: &Path) -> PathBuf {
    game_dir.join("WTF").join("Account")
}

pub fn taint_log(game_dir: &Path) -> PathBuf {
    game_dir.join("Logs").join("taint.log")
}

/// Work folder for downloads and swaps. It sits next to AddOns (same drive, so
/// folders can be moved) but outside it, so the game never loads it.
pub fn staging_dir(game_dir: &Path) -> PathBuf {
    game_dir.join("Interface").join("AddonUpdater.tmp")
}

/// A folder looks like a game client if it has Interface, WTF or a Wow*.exe.
pub fn looks_like_client(dir: &Path) -> bool {
    if dir.as_os_str().is_empty() || !dir.is_dir() {
        return false;
    }
    if dir.join("Interface").is_dir() || dir.join("WTF").is_dir() {
        return true;
    }
    let Ok(entries) = fs::read_dir(dir) else {
        return false;
    };
    entries.flatten().any(|entry| {
        let name = entry.file_name().to_string_lossy().to_ascii_lowercase();
        name.starts_with("wow")
            && name.ends_with(".exe")
            && entry.file_type().map(|t| t.is_file()).unwrap_or(false)
    })
}

/// Accepts the client folder itself or the "World of Warcraft" folder above it
/// (then it picks `_forever_`). Returns `None` if neither looks like a client.
pub fn normalize(chosen: &Path) -> Option<PathBuf> {
    let text = chosen.to_string_lossy();
    let trimmed = text.trim().trim_end_matches(['\\', '/']);
    if trimmed.is_empty() {
        return None;
    }
    let dir = PathBuf::from(trimmed);
    if !dir.is_dir() {
        return None;
    }

    let is_forever = dir
        .file_name()
        .map(|n| n.to_string_lossy().eq_ignore_ascii_case(FOREVER_FOLDER))
        .unwrap_or(false);
    let forever = dir.join(FOREVER_FOLDER);
    if !is_forever && looks_like_client(&forever) {
        return Some(forever);
    }
    looks_like_client(&dir).then_some(dir)
}

pub fn find_default() -> Option<PathBuf> {
    DEFAULT_CANDIDATES
        .iter()
        .map(PathBuf::from)
        .find(|candidate| looks_like_client(candidate))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_util::TempDir;

    #[test]
    fn normalize_game_path() {
        let wow = TempDir::new();
        let forever = wow.path().join("_forever_");
        fs::create_dir_all(forever.join("WTF")).unwrap();
        assert_eq!(normalize(wow.path()), Some(forever.clone()), "parent folder picks _forever_");
        let with_sep = format!("{}{}", forever.display(), std::path::MAIN_SEPARATOR);
        assert_eq!(normalize(Path::new(&with_sep)), Some(forever.clone()), "client folder");
        let empty = TempDir::new();
        assert_eq!(normalize(empty.path()), None, "empty folder");
        assert_eq!(normalize(Path::new("")), None, "blank");
    }

    #[test]
    fn forever_name_is_case_insensitive() {
        let wow = TempDir::new();
        let forever = wow.path().join("_FOREVER_");
        fs::create_dir_all(forever.join("Interface")).unwrap();
        // The chosen folder is already the client: it must not look for a nested _forever_.
        fs::create_dir_all(forever.join("_forever_").join("WTF")).unwrap();
        assert_eq!(normalize(&forever), Some(forever.clone()));
    }

    #[test]
    fn client_detected_by_exe() {
        let dir = TempDir::new();
        assert!(!looks_like_client(dir.path()));
        fs::write(dir.path().join("WowClassic.EXE"), b"").unwrap();
        assert!(looks_like_client(dir.path()));
        assert!(!looks_like_client(&dir.path().join("missing")));
    }
}
