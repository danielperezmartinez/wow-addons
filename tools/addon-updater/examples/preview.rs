//! Shows the main window with sample data, to review the look on any OS:
//! `cargo run --example preview`. It touches no files and no network.

use addon_updater::chrome;
use slint::{ModelRc, SharedString, VecModel};

slint::include_modules!();

fn item(name: &str, installed: &str, available: &str, state: AddonState, text: &str, action: &str) -> AddonItem {
    AddonItem {
        name: name.into(),
        installed: installed.into(),
        available: available.into(),
        state,
        state_text: text.into(),
        action: action.into(),
    }
}

fn main() -> Result<(), slint::PlatformError> {
    let window = MainWindow::new()?;
    window.set_app_version(env!("CARGO_PKG_VERSION").into());
    window.set_game_path(r"C:\Program Files (x86)\World of Warcraft\_forever_".into());
    window.set_app_update(if std::env::args().any(|a| a == "--update") { "0.2.1".into() } else { SharedString::new() });
    window.set_addons(ModelRc::new(VecModel::from(vec![
        item("RaidStyleFrames", "0.6.0", "0.6.1", AddonState::Outdated, "Versión nueva", "Actualizar"),
        item("RosterReport", "0.2.1", "0.2.1", AddonState::UpToDate, "Al día", ""),
        item("CDMPlus", "—", "0.1.0", AddonState::NotInstalled, "No instalado", "Instalar"),
    ])));
    window.set_status("1 addon(s) con versión nueva.".into());
    window.set_export_ready(true);

    let w = window.as_weak();
    window.on_start_drag(move || chrome::start_drag(&w.unwrap()));
    let w = window.as_weak();
    window.on_start_resize(move |edge| chrome::start_resize(&w.unwrap(), edge));
    let w = window.as_weak();
    window.on_minimize(move || chrome::minimize(&w.unwrap()));
    let w = window.as_weak();
    window.on_toggle_maximize(move || {
        let win = w.unwrap();
        chrome::toggle_maximize(&win);
        win.set_is_maximized(win.window().is_maximized());
    });
    window.on_close_window(|| {
        let _ = slint::quit_event_loop();
    });
    window.run()
}
