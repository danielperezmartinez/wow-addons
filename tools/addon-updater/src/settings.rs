//! User settings in %APPDATA%\wow-addons\AddonUpdater.json (same file and key as
//! the C# version, so the saved game folder carries over).

use std::collections::BTreeMap;
use std::path::PathBuf;

use crate::core::versions;

const GAME_PATH_KEY: &str = "gamePath";

#[derive(Debug, Default, Clone)]
pub struct Settings {
    pub game_path: Option<PathBuf>,
}

fn config_file(name: &str) -> Option<PathBuf> {
    dirs::config_dir().map(|d| d.join("wow-addons").join(name))
}

fn file_path() -> Option<PathBuf> {
    config_file("AddonUpdater.json")
}

/// Last good copy of the published list of external addons, next to the settings.
pub fn external_list_cache() -> Option<PathBuf> {
    config_file("external-addons.json")
}

impl Settings {
    /// A missing or broken file just means "not configured yet".
    pub fn load() -> Settings {
        let Some(path) = file_path() else { return Settings::default() };
        let Ok(text) = std::fs::read_to_string(path) else { return Settings::default() };
        let Ok(values) = versions::parse(&text) else { return Settings::default() };
        Settings {
            game_path: values.get(GAME_PATH_KEY).filter(|p| !p.is_empty()).map(PathBuf::from),
        }
    }

    pub fn save(&self) -> std::io::Result<()> {
        let path = file_path().ok_or_else(|| std::io::Error::other("sin carpeta de configuración"))?;
        if let Some(dir) = path.parent() {
            std::fs::create_dir_all(dir)?;
        }
        let mut values = BTreeMap::new();
        let game = self.game_path.as_ref().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default();
        values.insert(GAME_PATH_KEY.to_string(), game);
        std::fs::write(path, versions::serialize(&values))
    }
}
