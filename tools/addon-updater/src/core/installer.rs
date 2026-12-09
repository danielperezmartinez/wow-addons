//! Installs one addon from its release .zip into `Interface\AddOns`. The zip must
//! hold exactly one top folder named like the addon. The old folder is kept as a
//! backup until the new one is in place, and restored if anything fails.

use std::fs;
use std::io::{self, Read, Seek};
use std::path::{Path, PathBuf};

use zip::ZipArchive;

use super::error::{Error, Result};
use super::game_paths;

/// Addon names come from versions.json and become folder names: only letters,
/// digits, '_', '-' and '.', and never "." or "..".
pub fn is_valid_addon_name(name: &str) -> bool {
    if name.is_empty() || name.len() > 64 || name.trim_matches('.').is_empty() {
        return false;
    }
    name.bytes()
        .all(|c| c.is_ascii_alphanumeric() || c == b'_' || c == b'-' || c == b'.')
}

fn zip_error(e: zip::result::ZipError) -> Error {
    match e {
        zip::result::ZipError::Io(e) => e.into(),
        other => Error::InvalidData(format!("el .zip no es válido: {other}")),
    }
}

fn entry_names<R: Read + Seek>(zip: &ZipArchive<R>) -> Vec<String> {
    zip.file_names_raw()
        .map(|raw| String::from_utf8_lossy(raw).into_owned())
        .collect()
}

/// Fails with `InvalidData` if the zip is not a clean `<Addon>/...` archive.
pub fn validate<R: Read + Seek>(zip: &ZipArchive<R>, addon_name: &str) -> Result<()> {
    let prefix = format!("{addon_name}/");
    let mut files = 0;
    for raw in entry_names(zip) {
        let name = raw.replace('\\', "/");
        if name.starts_with('/') || name.contains(':') {
            return Err(Error::InvalidData(format!("ruta absoluta en el .zip: {name}")));
        }
        if name.split('/').any(|part| part == "..") {
            return Err(Error::InvalidData(format!("ruta con '..' en el .zip: {name}")));
        }
        if !name.starts_with(&prefix) {
            return Err(Error::InvalidData(format!(
                "el .zip trae algo fuera de {prefix}: {name}"
            )));
        }
        if !name.ends_with('/') {
            files += 1;
        }
    }
    if files == 0 {
        return Err(Error::InvalidData("el .zip está vacío".to_string()));
    }
    Ok(())
}

/// Installs or replaces the addon. The game must be closed.
pub fn install(zip_path: &Path, game_dir: &Path, addon_name: &str) -> Result<()> {
    if !is_valid_addon_name(addon_name) {
        return Err(Error::InvalidData(format!("nombre de addon no válido: {addon_name}")));
    }
    let add_ons = game_paths::add_ons_dir(game_dir);
    let staging = game_paths::staging_dir(game_dir);
    let fresh = staging.join("new");
    let backup = staging.join("old");
    let target = add_ons.join(addon_name);

    // A backup left by an interrupted run is the only copy of the addon: restore it.
    if backup.is_dir() {
        if target.is_dir() {
            delete_dir(&backup)?;
        } else {
            fs::create_dir_all(&add_ons)?;
            fs::rename(&backup, &target)?;
        }
    }
    delete_dir(&fresh)?;
    fs::create_dir_all(&fresh)?;

    let result = swap_in(zip_path, &fresh, &add_ons, &backup, &target, addon_name);

    // Never drop the backup unless an addon folder is in place.
    let cleanup = delete_dir(&fresh).and_then(|()| {
        if target.is_dir() {
            delete_dir(&backup)
        } else {
            Ok(())
        }
    });
    result?;
    cleanup.map_err(Error::from)
}

fn swap_in(
    zip_path: &Path,
    fresh: &Path,
    add_ons: &Path,
    backup: &Path,
    target: &Path,
    addon_name: &str,
) -> Result<()> {
    let file = fs::File::open(zip_path)?;
    let mut zip = ZipArchive::new(io::BufReader::new(file)).map_err(zip_error)?;
    validate(&zip, addon_name)?;
    extract(&mut zip, fresh)?;
    drop(zip);

    let extracted = fresh.join(addon_name);
    if !extracted.is_dir() {
        return Err(Error::InvalidData(format!("el .zip no trae la carpeta {addon_name}")));
    }

    fs::create_dir_all(add_ons)?;
    let had_old = target.is_dir();
    if had_old {
        fs::rename(target, backup)?;
    }
    if let Err(e) = fs::rename(&extracted, target) {
        if had_old && !target.is_dir() {
            fs::rename(backup, target)?;
        }
        return Err(e.into());
    }
    Ok(())
}

/// Removes the work folder after the last install, unless it still holds a backup.
pub fn clean_staging(game_dir: &Path) {
    let staging = game_paths::staging_dir(game_dir);
    if staging.join("old").is_dir() {
        return;
    }
    if staging.is_dir() {
        let _ = fs::remove_dir_all(&staging);
    }
}

/// Destination of a zip entry under `root`, or `None` if it would leave it.
fn entry_path(root: &Path, relative: &str) -> Option<PathBuf> {
    let mut path = root.to_path_buf();
    let mut depth = 0;
    for part in relative.split('/') {
        match part {
            "" | "." => {}
            ".." => return None,
            _ => {
                path.push(part);
                depth += 1;
            }
        }
    }
    (depth > 0).then_some(path)
}

fn extract<R: Read + Seek>(zip: &mut ZipArchive<R>, destination: &Path) -> Result<()> {
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i).map_err(zip_error)?;
        let relative = String::from_utf8_lossy(entry.name_raw()).replace('\\', "/");
        let Some(path) = entry_path(destination, &relative) else {
            return Err(Error::InvalidData(format!(
                "ruta fuera de destino en el .zip: {relative}"
            )));
        };
        if relative.ends_with('/') {
            fs::create_dir_all(&path)?;
            continue;
        }
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        let mut out = fs::File::create(&path)?;
        io::copy(&mut entry, &mut out).map_err(|e| {
            if e.kind() == io::ErrorKind::InvalidData {
                Error::InvalidData(format!("el .zip está dañado: {e}"))
            } else {
                e.into()
            }
        })?;
    }
    Ok(())
}

fn delete_dir(dir: &Path) -> io::Result<()> {
    if dir.is_dir() {
        fs::remove_dir_all(dir)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::test_util::{make_zip, TempDir};
    use crate::core::toc::read_installed_version;

    fn version(addon: &Path) -> Option<String> {
        read_installed_version(addon, "Demo").unwrap()
    }

    fn is_invalid_data(r: Result<()>) -> bool {
        matches!(r, Err(Error::InvalidData(_)))
    }

    #[test]
    fn install_and_replace() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        let addon = game_paths::add_ons_dir(&game).join("Demo");
        let zip = make_zip(
            tmp.path(),
            &[("Demo/", None), ("Demo/Demo.toc", Some("## Version: 1.0\n")), ("Demo/Demo.lua", Some("-- v1\n"))],
        );
        install(&zip, &game, "Demo").unwrap();
        assert_eq!(version(&addon).as_deref(), Some("1.0"), "installed");

        fs::write(addon.join("Old.lua"), "stale").unwrap();
        let zip = make_zip(
            tmp.path(),
            &[("Demo/Demo.toc", Some("## Version: 1.1\n")), ("Demo/sub/Demo.lua", Some("-- v2\n"))],
        );
        install(&zip, &game, "Demo").unwrap();
        assert_eq!(version(&addon).as_deref(), Some("1.1"), "updated");
        assert!(!addon.join("Old.lua").exists(), "old files gone");
        assert!(addon.join("sub").join("Demo.lua").is_file(), "subfolder");
        clean_staging(&game);
        assert!(!game_paths::staging_dir(&game).exists(), "staging cleaned");
    }

    #[test]
    fn reject_bad_zips() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        let addon = game_paths::add_ons_dir(&game).join("Demo");
        install(&make_zip(tmp.path(), &[("Demo/Demo.toc", Some("## Version: 1.0\n"))]), &game, "Demo").unwrap();

        let bad = |entries: &[(&str, Option<&str>)], name: &str| install(&make_zip(tmp.path(), entries), &game, name);
        assert!(is_invalid_data(bad(&[("Demo/Demo.toc", Some("x")), ("Other/x.lua", Some("x"))], "Demo")), "other folder");
        assert!(is_invalid_data(bad(&[("Demo/../../evil.txt", Some("x"))], "Demo")), "dot dot");
        assert!(is_invalid_data(bad(&[("Demo/", None)], "Demo")), "empty");
        assert!(is_invalid_data(bad(&[("Demox/a.lua", Some("x"))], "Demo")), "prefix");
        assert!(is_invalid_data(bad(&[("../x.lua", Some("x"))], "..")), "bad name");
        assert!(is_valid_addon_name("RaidStyleFrames") && is_valid_addon_name("My_Addon-2.x"), "valid names");
        assert!(
            !is_valid_addon_name("..") && !is_valid_addon_name("a/b") && !is_valid_addon_name("a\\b") && !is_valid_addon_name(""),
            "invalid names"
        );
        assert_eq!(version(&addon).as_deref(), Some("1.0"), "old version kept");
        assert!(
            !game.join("evil.txt").exists() && !game.join("Interface").join("evil.txt").exists(),
            "nothing escaped"
        );
    }

    #[test]
    fn restore_leftover_backup() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        let backup = game_paths::staging_dir(&game).join("old");
        fs::create_dir_all(&backup).unwrap();
        fs::write(backup.join("Demo.toc"), "## Version: 0.9\n").unwrap();
        clean_staging(&game);
        assert!(backup.is_dir(), "clean_staging keeps a backup");
        assert!(is_invalid_data(install(&make_zip(tmp.path(), &[("Bad/x.lua", Some("x"))]), &game, "Demo")), "bad zip");
        assert_eq!(
            version(&game_paths::add_ons_dir(&game).join("Demo")).as_deref(),
            Some("0.9"),
            "backup restored"
        );
    }

    #[test]
    fn more_bad_zips() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        let bad = |entries: &[(&str, Option<&str>)]| install(&make_zip(tmp.path(), entries), &game, "Demo");
        assert!(is_invalid_data(bad(&[("/Demo/x.lua", Some("x"))])), "absolute");
        assert!(is_invalid_data(bad(&[("Demo/C:/x.lua", Some("x"))])), "drive letter");
        assert!(is_invalid_data(bad(&[("Demo\\..\\x.lua", Some("x"))])), "backslash dot dot");
        let not_zip = tmp.path().join("not.zip");
        fs::write(&not_zip, "hello").unwrap();
        assert!(is_invalid_data(install(&not_zip, &game, "Demo")), "not a zip");
        assert!(matches!(install(&tmp.path().join("missing.zip"), &game, "Demo"), Err(Error::Io(_))), "missing zip");
        assert!(!game_paths::add_ons_dir(&game).join("Demo").exists(), "nothing installed");
        assert!(!is_valid_addon_name(&"a".repeat(65)) && is_valid_addon_name(&"a".repeat(64)), "length");
        assert!(!is_valid_addon_name("...") && is_valid_addon_name(".a"), "dots");
    }
}
