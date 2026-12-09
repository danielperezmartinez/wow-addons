//! Small OS helpers. The app never reads or touches the running game: it only
//! looks at the process list to refuse writing while the game is open
//! (docs/normas.md).

use std::path::Path;
use std::process::Command;

/// Game client executables (Forever runs the retail executable, Wow.exe).
const GAME_PROCESSES: [&str; 6] = ["wow.exe", "wowt.exe", "wowb.exe", "wowclassic.exe", "wowclassict.exe", "wowclassicb.exe"];

/// `Ok(true)` if a game client is running. An error means "could not tell", and
/// the caller must then not write anything.
#[cfg(windows)]
pub fn is_game_running() -> std::io::Result<bool> {
    let out = hidden(Command::new("tasklist").args(["/FO", "CSV", "/NH"])).output()?;
    if !out.status.success() {
        return Err(std::io::Error::other("tasklist falló"));
    }
    Ok(running_in_tasklist(&String::from_utf8_lossy(&out.stdout)))
}

#[cfg(not(windows))]
pub fn is_game_running() -> std::io::Result<bool> {
    Ok(false) // the game only runs on Windows
}

/// Parses `tasklist /FO CSV /NH`: the first quoted field is the image name.
pub fn running_in_tasklist(csv: &str) -> bool {
    csv.lines()
        .filter_map(|line| line.trim_start().strip_prefix('"')?.split('"').next())
        .any(|image| GAME_PROCESSES.iter().any(|g| image.eq_ignore_ascii_case(g)))
}

/// Shows a file selected in the Explorer.
pub fn reveal_file(path: &Path) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let _ = Command::new("explorer.exe").raw_arg(format!("/select,\"{}\"", path.display())).spawn();
    }
    #[cfg(not(windows))]
    {
        if let Some(dir) = path.parent() {
            let _ = Command::new("xdg-open").arg(dir).spawn();
        }
    }
}

pub fn open_url(url: &str) {
    #[cfg(windows)]
    let _ = Command::new("explorer.exe").arg(url).spawn();
    #[cfg(not(windows))]
    let _ = Command::new("xdg-open").arg(url).spawn();
}

/// Starts the downloaded setup in update mode: silent, and it reopens the app
/// when it is done. The app must exit right after so its files can be replaced.
pub fn run_setup_update(setup: &Path) -> std::io::Result<()> {
    Command::new(setup).args(["/S", "/UPDATE"]).spawn().map(|_| ())
}

#[cfg(windows)]
fn hidden(cmd: &mut Command) -> &mut Command {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    cmd.creation_flags(CREATE_NO_WINDOW)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tasklist_detects_the_game() {
        let csv = "\"System Idle Process\",\"0\",\"Services\",\"0\",\"8 K\"\r\n\"Wow.exe\",\"4242\",\"Console\",\"1\",\"2.000.000 K\"\r\n";
        assert!(running_in_tasklist(csv));
        assert!(running_in_tasklist("\"WOWCLASSIC.EXE\",\"1\""));
    }

    #[test]
    fn tasklist_ignores_other_processes() {
        assert!(!running_in_tasklist("\"Wowza.exe\",\"1\"\r\n\"explorer.exe\",\"2\"\r\n"));
        assert!(!running_in_tasklist("INFO: No tasks are running which match the specified criteria."));
        assert!(!running_in_tasklist(""));
    }
}
