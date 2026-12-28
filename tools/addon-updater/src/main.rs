//! AddonUpdater: installs and updates the wow-addons addons on the game PC, and
//! a few addons by other authors (core::external), each update asked first.
//!
//! It only touches files: Interface\AddOns (never while the game is running) and
//! the SavedVariables the game has already written. See docs/normas.md.

#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use addon_updater::chrome;
use addon_updater::core::external::{self, EXTERNAL_ADDONS, ExternalAddon, ExternalRelease};
use addon_updater::core::{Error, error_export, game_paths, installer, release, toc};
use addon_updater::settings::Settings;
use addon_updater::system;
use slint::{ComponentHandle, ModelRc, SharedString, VecModel, Weak};

slint::include_modules!();

const VERSION: &str = env!("CARGO_PKG_VERSION");

const ACTION_INSTALL: &str = "Instalar";
const ACTION_UPDATE: &str = "Actualizar";

const GAME_OPEN: &str = "El juego está abierto. Ciérralo y vuelve a pulsar el botón: con el juego abierto no se toca Interface\\AddOns.";
const NO_FOLDER: &str = "Elige la carpeta del juego con Examinar.";

#[derive(Default)]
struct State {
    settings: Settings,
    available: Option<BTreeMap<String, String>>,
    last_export: Option<PathBuf>,
    app_release: Option<release::AppRelease>,
    /// Latest CurseForge file of each external addon (empty until checked).
    externals: BTreeMap<&'static str, Result<ExternalRelease, String>>,
    /// External addon whose install question is on screen.
    pending_external: Option<&'static str>,
}

/// One addon to install: ours from the release, or an external one from CurseForge.
struct Job {
    name: String,
    external: Option<(&'static ExternalAddon, ExternalRelease)>,
}

impl Job {
    fn ours(name: String) -> Job {
        Job { name, external: None }
    }
}

#[derive(Clone)]
struct App {
    ui: Weak<MainWindow>,
    state: Arc<Mutex<State>>,
    client: Arc<release::Client>,
}

fn main() -> Result<(), slint::PlatformError> {
    // Leftover setup from a previous self-update.
    let _ = std::fs::remove_dir_all(update_dir());

    let ui = MainWindow::new()?;
    let app = App {
        ui: ui.as_weak(),
        state: Arc::new(Mutex::new(State { settings: Settings::load(), ..Default::default() })),
        client: Arc::new(release::Client::new(VERSION)),
    };
    ui.set_app_version(VERSION.into());
    wire_chrome(&ui);
    wire_actions(&ui, &app);

    app.ensure_game_dir();
    app.check();
    app.check_app_update();
    ui.run()
}

fn wire_chrome(ui: &MainWindow) {
    let w = ui.as_weak();
    ui.on_start_drag(move || {
        if let Some(ui) = w.upgrade() {
            chrome::start_drag(&ui);
        }
    });
    let w = ui.as_weak();
    ui.on_start_resize(move |edge| {
        if let Some(ui) = w.upgrade() {
            chrome::start_resize(&ui, edge);
        }
    });
    let w = ui.as_weak();
    ui.on_minimize(move || {
        if let Some(ui) = w.upgrade() {
            chrome::minimize(&ui);
        }
    });
    let w = ui.as_weak();
    ui.on_toggle_maximize(move || {
        if let Some(ui) = w.upgrade() {
            chrome::toggle_maximize(&ui);
            ui.set_is_maximized(ui.window().is_maximized());
        }
    });
    ui.on_close_window(|| {
        let _ = slint::quit_event_loop();
    });
    ui.on_open_repo(|| system::open_url(release::REPOSITORY));
}

fn wire_actions(ui: &MainWindow, app: &App) {
    let a = app.clone();
    ui.on_browse(move || a.browse());
    let a = app.clone();
    ui.on_check(move || a.check());
    let a = app.clone();
    ui.on_install(move |name| a.install(vec![Job::ours(name.to_string())]));
    let a = app.clone();
    // Only ours: external addons are updated one by one, after a question.
    ui.on_update_all(move || {
        let jobs = a.outdated_installed().into_iter().map(Job::ours).collect();
        a.install(jobs);
    });
    let a = app.clone();
    ui.on_install_external(move |name| a.ask_external(&name));
    let a = app.clone();
    ui.on_dialog_accepted(move || a.confirm_external());
    let a = app.clone();
    ui.on_dialog_closed(move || {
        a.state.lock().unwrap().pending_external = None;
        a.close_dialog();
    });
    let a = app.clone();
    ui.on_dialog_link_clicked(move || {
        let pending = a.state.lock().unwrap().pending_external;
        if let Some(addon) = pending.and_then(external::find) {
            system::open_url(&addon.page_url());
        }
    });
    let a = app.clone();
    ui.on_export_errors(move || a.export());
    let a = app.clone();
    ui.on_show_export(move || {
        let last = a.state.lock().unwrap().last_export.clone();
        if let Some(file) = last.filter(|f| f.exists()) {
            system::reveal_file(&file);
        }
    });
    let a = app.clone();
    ui.on_update_app(move || a.update_app());
}

impl App {
    fn game_dir(&self) -> Option<PathBuf> {
        self.state.lock().unwrap().settings.game_path.clone()
    }

    /// Runs `f` on the UI thread with the window, from any thread.
    fn on_ui(&self, f: impl FnOnce(&MainWindow, &App) + Send + 'static) {
        let app = self.clone();
        let _ = self.ui.upgrade_in_event_loop(move |ui| f(&ui, &app));
    }

    fn status(&self, text: impl Into<String>, error: bool) {
        let text = text.into();
        self.on_ui(move |ui, _| {
            ui.set_status(text.into());
            ui.set_status_is_error(error);
        });
    }

    fn dialog(&self, title: &str, text: impl Into<String>, error: bool) {
        let (title, text) = (title.to_string(), text.into());
        self.on_ui(move |ui, _| {
            ui.set_dialog_title(title.into());
            ui.set_dialog_text(text.into());
            ui.set_dialog_error(error);
            ui.set_dialog_accept(SharedString::new());
            ui.set_dialog_link(SharedString::new());
        });
    }

    fn close_dialog(&self) {
        if let Some(ui) = self.ui.upgrade() {
            ui.set_dialog_text(SharedString::new());
            ui.set_dialog_accept(SharedString::new());
            ui.set_dialog_link(SharedString::new());
        }
    }

    fn save_settings(&self) {
        if let Err(e) = self.state.lock().unwrap().settings.save() {
            self.status(format!("No se pudo guardar la configuración: {e}"), true);
        }
    }

    /// Without a valid saved folder, tries the default locations.
    fn ensure_game_dir(&self) {
        let valid = self.game_dir().is_some_and(|d| game_paths::looks_like_client(&d));
        if !valid {
            let found = game_paths::find_default();
            let changed = {
                let mut st = self.state.lock().unwrap();
                let changed = st.settings.game_path != found;
                st.settings.game_path = found.clone();
                changed && found.is_some()
            };
            if changed {
                self.save_settings();
            }
        }
        let path = self.game_dir().map(|p| p.display().to_string()).unwrap_or_default();
        if let Some(ui) = self.ui.upgrade() {
            ui.set_game_path(path.into());
        }
    }

    fn browse(&self) {
        let mut dialog = rfd::FileDialog::new().set_title("Elige la carpeta del juego: World of Warcraft\\_forever_ (o World of Warcraft)");
        if let Some(dir) = self.game_dir().filter(|d| d.is_dir()) {
            dialog = dialog.set_directory(dir);
        }
        let Some(chosen) = dialog.pick_folder() else { return };
        let Some(normalized) = game_paths::normalize(&chosen) else {
            self.dialog(
                "Carpeta no válida",
                "Esa carpeta no parece del juego: no tiene Interface, WTF ni Wow.exe.\n\nElige World of Warcraft\\_forever_.",
                true,
            );
            return;
        };
        self.state.lock().unwrap().settings.game_path = Some(normalized.clone());
        self.save_settings();
        if let Some(ui) = self.ui.upgrade() {
            ui.set_game_path(normalized.display().to_string().into());
        }
        self.fill_rows();
        self.status("Carpeta guardada.", false);
    }

    fn check(&self) {
        let Some(ui) = self.ui.upgrade() else { return };
        if ui.get_busy() {
            return;
        }
        ui.set_busy(true);
        ui.set_status("Comprobando la release latest…".into());
        ui.set_status_is_error(false);
        let app = self.clone();
        std::thread::spawn(move || {
            let result = app.client.versions();
            let externals: BTreeMap<_, _> = EXTERNAL_ADDONS
                .iter()
                .map(|addon| (addon.name, app.client.latest_external(addon).map_err(|e| e.to_string())))
                .collect();
            app.on_ui(move |ui, app| {
                app.state.lock().unwrap().externals = externals;
                let (mut text, error) = match result {
                    Ok(versions) => {
                        app.state.lock().unwrap().available = Some(versions);
                        app.fill_rows();
                        let pending = app.outdated_installed().len();
                        let text = if app.game_dir().is_none() {
                            NO_FOLDER.to_string()
                        } else if pending == 0 {
                            "Todo al día.".to_string()
                        } else if pending == 1 {
                            "1 addon con versión nueva.".to_string()
                        } else {
                            format!("{pending} addons con versión nueva.")
                        };
                        (text, false)
                    }
                    Err(e) => {
                        app.fill_rows();
                        (format!("No se pudo comprobar: {e}"), true)
                    }
                };
                text.push_str(&app.externals_summary());
                ui.set_status(text.into());
                ui.set_status_is_error(error);
                ui.set_busy(false);
            });
        });
    }

    /// Rebuilds the list from the release versions and what is on disk.
    fn fill_rows(&self) {
        let Some(ui) = self.ui.upgrade() else { return };
        let (game, available) = {
            let st = self.state.lock().unwrap();
            (st.settings.game_path.clone(), st.available.clone())
        };
        let rows = available.map(|a| rows_for(game.as_deref(), &a)).unwrap_or_default();
        ui.set_addons(ModelRc::new(VecModel::from(rows)));
        ui.set_externals(ModelRc::new(VecModel::from(self.external_rows())));
    }

    fn external_rows(&self) -> Vec<AddonItem> {
        let st = self.state.lock().unwrap();
        external_rows_for(st.settings.game_path.as_deref(), &st.externals)
    }

    /// What the status line adds about the external addons ("" if nothing).
    fn externals_summary(&self) -> String {
        let failed: Vec<&str> = {
            let st = self.state.lock().unwrap();
            EXTERNAL_ADDONS
                .iter()
                .filter(|a| st.externals.get(a.name).is_some_and(|r| r.is_err()))
                .map(|a| a.title)
                .collect()
        };
        let pending = self.external_rows().iter().filter(|r| r.action == ACTION_UPDATE).count();
        let mut text = String::new();
        if pending == 1 {
            text.push_str(" 1 addon externo con versión nueva: revísala antes de actualizar.");
        } else if pending > 1 {
            text.push_str(&format!(" {pending} addons externos con versión nueva: revísalas antes de actualizar."));
        }
        if !failed.is_empty() {
            text.push_str(&format!(" No se pudo consultar CurseForge para {}.", failed.join(", ")));
        }
        text
    }

    /// Shows the question before installing an external addon: who made it,
    /// which file, and whether that version was reviewed in the repo.
    fn ask_external(&self, name: &str) {
        let Some(ui) = self.ui.upgrade() else { return };
        if ui.get_busy() {
            return;
        }
        let Some(addon) = external::find(name) else { return };
        let Some(game) = self.game_dir() else {
            self.status(NO_FOLDER, false);
            return;
        };
        let latest = self.state.lock().unwrap().externals.get(addon.name).cloned();
        let file = match latest {
            Some(Ok(file)) => file,
            Some(Err(e)) => {
                self.status(format!("No se pudo consultar CurseForge para {}: {e}", addon.title), true);
                return;
            }
            None => {
                self.status("Pulsa Comprobar primero.", false);
                return;
            }
        };
        let installed = toc::read_installed_version(&game_paths::add_ons_dir(&game).join(addon.name), addon.name)
            .ok()
            .flatten();
        let verb = if installed.is_some() || game_paths::add_ons_dir(&game).join(addon.name).is_dir() {
            ACTION_UPDATE
        } else {
            ACTION_INSTALL
        };
        let review = match (addon.reviewed_file(file.file_id), addon.last_reviewed()) {
            (Some(_), _) => "Esta versión es la que se revisó en el repo.".to_string(),
            (None, Some(last)) => format!(
                "Esta versión NO está revisada en el repo (la última revisada es la {}). Antes de instalarla, mira en su página qué cambia y si trae algo sospechoso.",
                last.version
            ),
            (None, None) => "Esta versión NO está revisada en el repo.".to_string(),
        };
        let note = addon.note.map(|n| format!("\n\n{n}")).unwrap_or_default();
        let text = format!(
            "{} es un addon de otro autor ({}), y se descarga de CurseForge ({}{}).\n\n{review}{note}\n\nInstalada: {} · Nueva: {}",
            addon.title,
            addon.author,
            file.file_name,
            size_text(file.size),
            installed.as_deref().unwrap_or("—"),
            file.version,
        );
        self.state.lock().unwrap().pending_external = Some(addon.name);
        ui.set_dialog_title(format!("¿{verb} {} {}?", addon.title, file.version).into());
        ui.set_dialog_text(text.into());
        ui.set_dialog_error(false);
        ui.set_dialog_accept(verb.into());
        ui.set_dialog_link("Abrir su página en CurseForge".into());
    }

    /// The user said yes to the question of `ask_external`.
    fn confirm_external(&self) {
        let pending = self.state.lock().unwrap().pending_external.take();
        self.close_dialog();
        let Some(addon) = pending.and_then(external::find) else { return };
        let file = self.state.lock().unwrap().externals.get(addon.name).cloned();
        if let Some(Ok(file)) = file {
            self.install(vec![Job { name: addon.name.to_string(), external: Some((addon, file)) }]);
        }
    }

    /// Installed addons whose version differs from the release.
    fn outdated_installed(&self) -> Vec<String> {
        let (game, available) = {
            let st = self.state.lock().unwrap();
            (st.settings.game_path.clone(), st.available.clone())
        };
        available
            .map(|a| rows_for(game.as_deref(), &a))
            .unwrap_or_default()
            .into_iter()
            .filter(|r| r.action == ACTION_UPDATE)
            .map(|r| r.name.to_string())
            .collect()
    }

    fn install(&self, jobs: Vec<Job>) {
        let Some(ui) = self.ui.upgrade() else { return };
        if ui.get_busy() {
            return;
        }
        let Some(game) = self.game_dir() else {
            self.status(NO_FOLDER, false);
            return;
        };
        if jobs.is_empty() {
            self.status("No hay nada que actualizar.", false);
            return;
        }
        ui.set_busy(true);
        let app = self.clone();
        std::thread::spawn(move || {
            let mut done = Vec::new();
            let mut failed = Vec::new();
            for job in &jobs {
                let name = &job.name;
                // Checked before each addon: the game must not run while files change.
                match system::is_game_running() {
                    Ok(false) => {}
                    Ok(true) => {
                        app.dialog("Juego abierto", GAME_OPEN, true);
                        break;
                    }
                    Err(e) => {
                        app.dialog("No se pudo comprobar el juego", format!("No se pudo saber si el juego está abierto ({e}), así que no se ha tocado nada."), true);
                        break;
                    }
                }
                let size = job.external.as_ref().map(|(_, file)| size_text(file.size)).unwrap_or_default();
                app.status(format!("Descargando {name}{size}…"), false);
                let zip = game_paths::staging_dir(&game).join(format!("{name}.zip"));
                let download = match &job.external {
                    None => app.client.download_addon(name, &zip),
                    Some((addon, file)) => app.client.download_external(addon, file, &zip),
                };
                let result = download.and_then(|()| {
                    app.status(format!("Instalando {name}…"), false);
                    installer::install(&zip, &game, name)
                });
                let _ = std::fs::remove_file(&zip);
                match result {
                    Ok(()) => done.push(name.clone()),
                    Err(e) => failed.push(format!("{name}: {e}")),
                }
            }
            installer::clean_staging(&game);

            let mut summary = String::new();
            if !done.is_empty() {
                summary.push_str(&format!("Instalado: {}. ", done.join(", ")));
            }
            if !failed.is_empty() {
                summary.push_str(&format!("Fallo en {}", failed.join("; ")));
                app.dialog("No se pudo instalar", failed.join("\n"), true);
            }
            let summary = if summary.is_empty() { "Cancelado.".to_string() } else { summary.trim().to_string() };
            let error = !failed.is_empty();
            app.on_ui(move |ui, app| {
                app.fill_rows();
                ui.set_status(summary.into());
                ui.set_status_is_error(error);
                ui.set_busy(false);
            });
        });
    }

    fn export(&self) {
        let Some(ui) = self.ui.upgrade() else { return };
        if ui.get_busy() {
            return;
        }
        let Some(game) = self.game_dir() else {
            self.status(NO_FOLDER, false);
            return;
        };
        let taint = ui.get_include_taint();
        ui.set_busy(true);
        ui.set_status("Leyendo los registros de errores…".into());
        ui.set_status_is_error(false);
        let app = self.clone();
        std::thread::spawn(move || {
            let now = chrono::Local::now();
            let result = export_to_desktop(&game, taint, &now);
            app.on_ui(move |ui, app| {
                match result {
                    Ok((file, res)) => {
                        let warn = if res.warnings.is_empty() {
                            String::new()
                        } else {
                            format!(" Avisos: {} (dentro del fichero).", res.warnings.len())
                        };
                        let name = file.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
                        ui.set_status(
                            format!(
                                "Exportado en el Escritorio: {name} · {} · {}.{warn}",
                                plural(res.logs, "registro", "registros"),
                                plural(res.errors, "error", "errores"),
                            )
                            .into(),
                        );
                        ui.set_status_is_error(false);
                        ui.set_export_ready(true);
                        app.state.lock().unwrap().last_export = Some(file);
                    }
                    Err(e) => {
                        ui.set_status(format!("No se pudo exportar: {e}").into());
                        ui.set_status_is_error(true);
                    }
                }
                ui.set_busy(false);
            });
        });
    }

    /// Looks for a newer version of this app in the "instalador" release.
    fn check_app_update(&self) {
        let app = self.clone();
        std::thread::spawn(move || {
            // Quietly: a failure here only means no banner.
            let Ok(latest) = app.client.latest_app() else { return };
            if !release::is_newer(VERSION, &latest.version) {
                return;
            }
            let version = latest.version.clone();
            app.state.lock().unwrap().app_release = Some(latest);
            app.on_ui(move |ui, _| ui.set_app_update(version.into()));
        });
    }

    fn update_app(&self) {
        let Some(ui) = self.ui.upgrade() else { return };
        if ui.get_busy() {
            return;
        }
        let Some(latest) = self.state.lock().unwrap().app_release.clone() else { return };
        ui.set_busy(true);
        ui.set_status(format!("Descargando el instalador {}…", latest.version).into());
        ui.set_status_is_error(false);
        let app = self.clone();
        std::thread::spawn(move || {
            let dest = update_dir().join(&latest.setup);
            let result = std::fs::create_dir_all(dest.parent().unwrap_or(Path::new(".")))
                .map_err(Error::from)
                .and_then(|()| app.client.download_setup(&latest, &dest))
                .and_then(|()| system::run_setup_update(&dest).map_err(Error::from));
            app.on_ui(move |ui, app| match result {
                // The setup replaces the app's files and reopens it: leave now.
                Ok(()) => {
                    let _ = slint::quit_event_loop();
                }
                Err(e) => {
                    ui.set_busy(false);
                    ui.set_status(format!("No se pudo actualizar el instalador: {e}").into());
                    ui.set_status_is_error(true);
                    app.dialog("No se pudo actualizar", e.to_string(), true);
                }
            });
        });
    }
}

fn export_to_desktop(
    game: &Path,
    taint: bool,
    now: &chrono::DateTime<chrono::Local>,
) -> addon_updater::core::Result<(PathBuf, error_export::ExportResult)> {
    let result = error_export::build(game, taint, now, VERSION)?;
    let desktop = dirs::desktop_dir().or_else(dirs::home_dir).ok_or_else(|| Error::InvalidData("no se encuentra el Escritorio".into()))?;
    let file = desktop.join(error_export::file_name(now));
    // UTF-8 with BOM, so Notepad shows the accents right (as the C# version did).
    let mut bytes = vec![0xEF, 0xBB, 0xBF];
    bytes.extend_from_slice(result.text.as_bytes());
    std::fs::write(&file, bytes)?;
    Ok((file, result))
}

/// Where the self-update downloads the new setup.
fn update_dir() -> PathBuf {
    std::env::temp_dir().join("wow-addons-update")
}

/// ", 226 MB" for a big download, "" for the small or unknown ones.
fn size_text(bytes: u64) -> String {
    let mb = bytes / 1_000_000;
    if mb >= 10 { format!(", {mb} MB") } else { String::new() }
}

fn plural(n: usize, one: &str, many: &str) -> String {
    if n == 1 { format!("1 {one}") } else { format!("{n} {many}") }
}

/// One row per addon of the release, compared with what is installed.
fn rows_for(game: Option<&Path>, available: &BTreeMap<String, String>) -> Vec<AddonItem> {
    let mut names: Vec<&String> = available.keys().filter(|n| installer::is_valid_addon_name(n)).collect();
    names.sort_by_key(|n| n.to_lowercase());
    names
        .into_iter()
        .map(|name| {
            let available_version = &available[name];
            let addon_dir = game.map(|g| game_paths::add_ons_dir(g).join(name));
            let installed = addon_dir.as_deref().and_then(|d| toc::read_installed_version(d, name).ok().flatten());
            let (state, text, action) = match (game, &installed) {
                (None, _) => (AddonState::NoFolder, "Sin carpeta", ""),
                (Some(_), None) if addon_dir.as_deref().is_some_and(Path::is_dir) => (AddonState::NoVersion, "Sin versión", ACTION_UPDATE),
                (Some(_), None) => (AddonState::NotInstalled, "No instalado", ACTION_INSTALL),
                (Some(_), Some(v)) if v == available_version => (AddonState::UpToDate, "Al día", ""),
                (Some(_), Some(_)) => (AddonState::Outdated, "Versión nueva", ACTION_UPDATE),
            };
            AddonItem {
                name: name.as_str().into(),
                installed: installed.unwrap_or_else(|| "—".into()).into(),
                available: available_version.as_str().into(),
                state,
                state_text: text.into(),
                action: action.into(),
            }
        })
        .collect()
}

/// One row per external addon, compared with what is installed. Without an
/// answer from CurseForge there is nothing to offer.
fn external_rows_for(
    game: Option<&Path>,
    latest: &BTreeMap<&'static str, Result<ExternalRelease, String>>,
) -> Vec<AddonItem> {
    EXTERNAL_ADDONS
        .iter()
        .map(|addon| {
            let addon_dir = game.map(|g| game_paths::add_ons_dir(g).join(addon.name));
            let installed = addon_dir.as_deref().and_then(|d| toc::read_installed_version(d, addon.name).ok().flatten());
            let file = latest.get(addon.name).and_then(|r| r.as_ref().ok());
            let (state, text, action) = match (game, file, &installed) {
                (None, _, _) => (AddonState::NoFolder, "Sin carpeta", ""),
                (Some(_), None, _) => (AddonState::NoData, "Sin datos", ""),
                (Some(_), Some(_), None) if addon_dir.as_deref().is_some_and(Path::is_dir) => (AddonState::NoVersion, "Sin versión", ACTION_UPDATE),
                (Some(_), Some(_), None) => (AddonState::NotInstalled, "No instalado", ACTION_INSTALL),
                (Some(_), Some(f), Some(v)) if *v == f.version => (AddonState::UpToDate, "Al día", ""),
                (Some(_), Some(_), Some(_)) => (AddonState::Outdated, "Versión nueva", ACTION_UPDATE),
            };
            AddonItem {
                name: addon.name.into(),
                installed: installed.unwrap_or_else(|| "—".into()).into(),
                available: file.map(|f| f.version.as_str()).unwrap_or("—").into(),
                state,
                state_text: text.into(),
                action: action.into(),
            }
        })
        .collect()
}
