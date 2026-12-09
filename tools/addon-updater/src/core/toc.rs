//! Reads the version of an installed addon from its .toc file.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

/// The .toc that names the addon: `<Addon>.toc` if it exists, otherwise the
/// first .toc in the folder (ordinal order of the file names). Same rule as
/// versions.json in ci.yml.
pub fn find_toc_file(addon_dir: &Path, addon_name: &str) -> io::Result<Option<PathBuf>> {
    if !addon_dir.is_dir() {
        return Ok(None);
    }
    let main = addon_dir.join(format!("{addon_name}.toc"));
    if main.is_file() {
        return Ok(Some(main));
    }
    let mut tocs: Vec<(String, PathBuf)> = Vec::new();
    for entry in fs::read_dir(addon_dir)? {
        let entry = entry?;
        if !entry.file_type()?.is_file() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().into_owned();
        // Windows matches "*.toc" without case.
        if name.to_ascii_lowercase().ends_with(".toc") {
            tocs.push((name, entry.path()));
        }
    }
    tocs.sort_by(|a, b| a.0.cmp(&b.0));
    Ok(tocs.into_iter().next().map(|(_, path)| path))
}

/// The `## Version:` value, or `None` if the addon is not installed or has none.
pub fn read_installed_version(addon_dir: &Path, addon_name: &str) -> io::Result<Option<String>> {
    match find_toc_file(addon_dir, addon_name)? {
        None => Ok(None),
        Some(toc) => Ok(parse_version(&read_text(&toc)?)),
    }
}

pub fn parse_version(toc_text: &str) -> Option<String> {
    for raw in toc_text.split('\n') {
        let line = raw.trim();
        let Some(rest) = line.strip_prefix("##") else {
            continue;
        };
        let body = rest.trim_start();
        let Some(colon) = body.find(':') else {
            continue;
        };
        if body[..colon].trim().eq_ignore_ascii_case("Version") {
            let version = body[colon + 1..].trim();
            return (!version.is_empty()).then(|| version.to_string());
        }
    }
    None
}

/// Reads a text file as UTF-8 (invalid bytes become U+FFFD), without a BOM.
pub(crate) fn read_text(path: &Path) -> io::Result<String> {
    let bytes = fs::read(path)?;
    let text = String::from_utf8_lossy(&bytes);
    Ok(text.strip_prefix('\u{feff}').unwrap_or(&text).to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_util::TempDir;

    #[test]
    fn toc_version() {
        assert_eq!(
            parse_version("## Interface: 16001\r\n## Title: X\r\n## Version: 0.2.1\r\n\r\nX.lua\r\n").as_deref(),
            Some("0.2.1"),
            "version crlf"
        );
        assert_eq!(parse_version("## Title: X\n"), None, "no version");
        let dir = TempDir::new();
        fs::write(dir.path().join("Probe_Mainline.toc"), "## Version: 9\n").unwrap();
        fs::write(dir.path().join("Probe_Camelot.toc"), "## Version: 1\n").unwrap();
        assert_eq!(
            read_installed_version(dir.path(), "Probe").unwrap().as_deref(),
            Some("1"),
            "first toc alphabetically"
        );
        fs::write(dir.path().join("Probe.toc"), "## Version: 2\n").unwrap();
        assert_eq!(
            read_installed_version(dir.path(), "Probe").unwrap().as_deref(),
            Some("2"),
            "main toc wins"
        );
        assert_eq!(
            read_installed_version(&dir.path().join("missing"), "Probe").unwrap(),
            None,
            "not installed"
        );
    }

    #[test]
    fn version_key_is_case_insensitive_and_empty_is_none() {
        assert_eq!(parse_version("##version :  1.2 \n").as_deref(), Some("1.2"));
        assert_eq!(parse_version("## Version:\n## Version: 3\n"), None);
    }
}
