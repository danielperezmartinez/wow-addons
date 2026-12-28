//! End to end against the real public release: download every addon and install
//! it into a fake game folder. Needs network, so it is ignored by default:
//! `cargo test --test live_release -- --ignored`.

use addon_updater::core::{game_paths, installer, release, toc};

#[test]
#[ignore]
fn installs_every_addon_from_the_release() {
    let game = std::env::temp_dir().join(format!("addon-updater-live-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&game);
    std::fs::create_dir_all(game_paths::add_ons_dir(&game)).unwrap();
    std::fs::create_dir_all(game.join("WTF")).unwrap();
    assert!(game_paths::looks_like_client(&game));

    let client = release::Client::new("test");
    let versions = client.versions().expect("versions.json");
    assert!(!versions.is_empty());
    for (name, version) in &versions {
        let zip = game_paths::staging_dir(&game).join(format!("{name}.zip"));
        client.download_addon(name, &zip).expect("download");
        installer::install(&zip, &game, name).expect("install");
        let installed = toc::read_installed_version(&game_paths::add_ons_dir(&game).join(name), name).unwrap();
        assert_eq!(installed.as_deref(), Some(version.as_str()), "{name}");
        // A second install over the first one (update path) must work too.
        client.download_addon(name, &zip).expect("download again");
        installer::install(&zip, &game, name).expect("reinstall");
    }
    installer::clean_staging(&game);
    assert!(!game_paths::staging_dir(&game).exists());
    std::fs::remove_dir_all(&game).unwrap();
}

/// The external addons of the repo's external-addons.json: CurseForge's list answers, and the reviewed file
/// downloads, matches its SHA-256 and installs. `-- --ignored` as above.
#[test]
#[ignore]
fn external_addons_from_curseforge() {
    use addon_updater::core::external::{ExternalRelease, parse_list};

    let game = std::env::temp_dir().join(format!("addon-updater-live-ext-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&game);
    std::fs::create_dir_all(game_paths::add_ons_dir(&game)).unwrap();
    let client = release::Client::new("test");
    for addon in &parse_list(include_str!("../../../external-addons.json")).unwrap() {
        let latest = client.latest_external(addon).expect("CurseForge files list");
        eprintln!("{}: latest {} ({})", addon.name, latest.version, latest.file_name);
        let reviewed = addon.last_reviewed().unwrap();
        let file = ExternalRelease {
            file_id: reviewed.file_id,
            file_name: addon.file_name(&reviewed.version),
            version: reviewed.version.to_string(),
            size: 0,
        };
        let zip = game_paths::staging_dir(&game).join(format!("{}.zip", addon.name));
        client.download_external(addon, &file, &zip).expect("download with the reviewed SHA-256");
        installer::install(&zip, &game, &addon.name).expect("install");
        let installed = toc::read_installed_version(&game_paths::add_ons_dir(&game).join(&addon.name), &addon.name).unwrap();
        assert_eq!(installed.as_deref(), Some(reviewed.version.as_str()), "{}", addon.name);
    }
    installer::clean_staging(&game);
    std::fs::remove_dir_all(&game).unwrap();
}
