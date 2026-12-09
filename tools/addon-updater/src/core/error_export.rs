//! Builds a plain-text report of the `<Addon>Errors` SavedVariables (format 1 of
//! docs/Tareas/Registro de errores en los addons.md) found under `WTF\Account`.
//! Account folder names and the game path are replaced by placeholders.

use std::cmp::Ordering;
use std::fmt::Display;
use std::fs;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};

use chrono::{DateTime, TimeZone, Utc};

use super::error::Result;
use super::game_paths;
use super::lua_reader::{self, LuaKey, LuaTable, LuaValue};
use super::toc::read_text;

pub const SUFFIX: &str = "Errors";
const TAINT_TAIL_BYTES: u64 = 256 * 1024;

/// Line ending of the report: the one of the platform, as C#'s `AppendLine`.
const NL: &str = if cfg!(windows) { "\r\n" } else { "\n" };

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ExportResult {
    pub text: String,
    pub logs: usize,
    pub errors: usize,
    pub warnings: Vec<String>,
}

pub fn file_name<Tz: TimeZone>(now: &DateTime<Tz>) -> String
where
    Tz::Offset: Display,
{
    format!("wow-addons-errores-{}.txt", now.format("%Y%m%d-%H%M"))
}

/// Builds the report. `now` is shown in the header, and its time zone is the
/// one used for the error dates (pass `chrono::Local::now()` in the app).
pub fn build<Tz: TimeZone>(
    game_dir: &Path,
    include_taint_log: bool,
    now: &DateTime<Tz>,
    app_version: &str,
) -> Result<ExportResult>
where
    Tz::Offset: Display,
{
    let zone = now.timezone();
    let mut result = ExportResult::default();
    let mut body = String::new();
    let mut scrub_list: Vec<(String, String)> = Vec::new();
    let game_text = game_dir.to_string_lossy();
    let game_text = game_text.trim_end_matches(['\\', '/']);
    if !game_text.is_empty() {
        scrub_list.push((game_text.to_string(), "<JUEGO>".to_string()));
    }

    let accounts_dir = game_paths::accounts_dir(game_dir);
    let mut accounts: Vec<PathBuf> = Vec::new();
    if accounts_dir.is_dir() {
        for entry in fs::read_dir(&accounts_dir)? {
            let entry = entry?;
            let path = entry.path();
            if entry.file_type()?.is_dir() && path.join("SavedVariables").is_dir() {
                accounts.push(path);
            }
        }
    }
    accounts.sort_by(|a, b| cmp_ignore_case(&a.to_string_lossy(), &b.to_string_lossy()));

    if accounts.is_empty() {
        result.warnings.push(
            "No hay carpetas WTF\\Account\\<CUENTA>\\SavedVariables: ¿has entrado al juego con esta ruta?"
                .to_string(),
        );
    }

    for (i, account) in accounts.iter().enumerate() {
        let account_name = file_name_of(account);
        let label = if accounts.len() == 1 { "<CUENTA>".to_string() } else { format!("<CUENTA{}>", i + 1) };
        if account_name.chars().count() >= 3 {
            scrub_list.push((account_name, label.clone()));
        }

        let sv_dir = account.join("SavedVariables");
        let mut files: Vec<PathBuf> = Vec::new();
        for entry in fs::read_dir(&sv_dir)? {
            let entry = entry?;
            let path = entry.path();
            let is_lua = path
                .extension()
                .map(|e| e.to_string_lossy().eq_ignore_ascii_case("lua"))
                .unwrap_or(false);
            if is_lua && entry.file_type()?.is_file() {
                files.push(path);
            }
        }
        files.sort_by(|a, b| cmp_ignore_case(&a.to_string_lossy(), &b.to_string_lossy()));

        for file in files {
            let addon = file
                .file_stem()
                .map(|s| s.to_string_lossy().into_owned())
                .unwrap_or_default();
            let variable = format!("{addon}{SUFFIX}");

            let text = read_text(&file)?;
            if !text.contains(&variable) {
                continue;
            }

            let value = match lua_reader::read_assignments(&text) {
                Ok(all) => all.into_iter().filter(|(name, _)| *name == variable).map(|(_, v)| v).next_back(),
                Err(e) => {
                    result.warnings.push(format!("No se pudo leer {addon}.lua de {label}: {e}"));
                    continue;
                }
            };

            let Some(LuaValue::Table(log)) = value else {
                continue;
            };
            result.logs += 1;
            result.errors += append_log(&mut body, &addon, &label, &log, &zone);
        }
    }

    if include_taint_log {
        append_taint_log(&mut body, game_dir, &mut result)?;
    }

    let mut header = String::new();
    line(&mut header, "wow-addons · registro de errores");
    line(
        &mut header,
        &format!("Generado: {} · AddonUpdater {app_version}", now.format("%Y-%m-%d %H:%M:%S")),
    );
    line(
        &mut header,
        &format!("Registros: {} · Errores distintos: {}", result.logs, result.errors),
    );
    for w in &result.warnings {
        line(&mut header, &format!("Aviso: {w}"));
    }
    line(&mut header, "");

    result.text = scrub(&(header + &body), &scrub_list);
    for w in &mut result.warnings {
        *w = scrub(w, &scrub_list);
    }
    Ok(result)
}

/// "1 vez" / "3 veces": the count as written in the report.
fn times(count: &str) -> String {
    if count == "1" { "1 vez".to_string() } else { format!("{count} veces") }
}

/// Appends one addon log and returns how many errors it holds.
pub fn append_log<Tz: TimeZone>(sb: &mut String, addon: &str, account: &str, log: &LuaTable, zone: &Tz) -> usize
where
    Tz::Offset: Display,
{
    line(sb, &format!("== {addon} · {account} =="));
    let format = log.get_number("format");
    let errors = log.get_table("errors");

    let (Some(1.0), Some(errors)) = (format, errors) else {
        let shown = format.map(num).unwrap_or_else(|| "sin 'format'".to_string());
        line(sb, &format!("Formato desconocido ({shown}); contenido tal cual:"));
        dump(sb, log, 1);
        line(sb, "");
        return 0;
    };

    let list = errors.array_part();
    let distinct = if list.len() == 1 {
        "1 error distinto".to_string()
    } else {
        format!("{} errores distintos", list.len())
    };
    line(
        sb,
        &format!(
            "Versión {} · build {} · formato 1 · {distinct}",
            log.get_str("version").unwrap_or("?"),
            log.get_str("build").unwrap_or("?"),
        ),
    );
    line(sb, "");

    for (i, item) in list.iter().enumerate() {
        let n = i + 1;
        let Some(e) = item.as_table() else {
            line(sb, &format!("[{n}] (entrada no válida)"));
            continue;
        };
        let combat = match e.get_bool("combat") {
            Some(true) => "sí",
            Some(false) => "no",
            None => "?",
        };
        line(
            sb,
            &format!(
                "[{n}] {} · primera {} · última {} · en combate: {combat}",
                times(&num(e.get_number("count").unwrap_or(1.0))),
                time(e.get_number("first"), zone),
                time(e.get_number("last"), zone),
            ),
        );
        line(sb, "Mensaje:");
        indent(sb, e.get_str("message").unwrap_or("(sin mensaje)"));
        if let Some(stack) = e.get_str("stack").filter(|s| !s.is_empty()) {
            line(sb, "Traza:");
            indent(sb, stack);
        }
        line(sb, "");
    }
    if list.is_empty() {
        line(sb, "(sin errores)");
        line(sb, "");
    }
    list.len()
}

/// Seconds since the epoch as a local date, "?" if missing, the number itself
/// if it is out of the date range.
pub fn time<Tz: TimeZone>(seconds: Option<f64>, zone: &Tz) -> String
where
    Tz::Offset: Display,
{
    let Some(seconds) = seconds.filter(|s| s.is_finite()) else {
        return "?".to_string();
    };
    // Same range as .NET's DateTimeOffset: years 1 to 9999.
    const MIN: f64 = -62_135_596_800.0;
    const MAX: f64 = 253_402_300_799.0;
    let whole = seconds.trunc();
    if !(MIN..=MAX).contains(&whole) {
        return num(seconds);
    }
    match Utc.timestamp_opt(whole as i64, 0).single() {
        Some(utc) => utc.with_timezone(zone).format("%Y-%m-%d %H:%M:%S").to_string(),
        None => num(seconds),
    }
}

/// Replaces every pair (find → placeholder), longest first, ignoring case and
/// also with '/' instead of '\'.
pub fn scrub(text: &str, replacements: &[(String, String)]) -> String {
    let mut sorted: Vec<&(String, String)> = replacements.iter().collect();
    // Longest first, so the game path is replaced before an account name inside it.
    sorted.sort_by_key(|r| std::cmp::Reverse(r.0.chars().count()));
    let mut text = text.to_string();
    for (find, replacement) in sorted {
        text = replace_ignore_case(&text, find, replacement);
        text = replace_ignore_case(&text, &find.replace('\\', "/"), replacement);
    }
    text
}

fn fold(c: char) -> char {
    let mut upper = c.to_uppercase();
    match (upper.next(), upper.next()) {
        (Some(u), None) => u,
        _ => c,
    }
}

fn cmp_ignore_case(a: &str, b: &str) -> Ordering {
    a.chars().map(fold).cmp(b.chars().map(fold))
}

fn replace_ignore_case(text: &str, find: &str, replacement: &str) -> String {
    if find.is_empty() {
        return text.to_string();
    }
    let find: Vec<char> = find.chars().map(fold).collect();
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    'outer: while !rest.is_empty() {
        let mut chars = rest.char_indices();
        let mut matched = 0;
        let mut end = 0;
        for (idx, c) in chars.by_ref() {
            if fold(c) != find[matched] {
                break;
            }
            matched += 1;
            if matched == find.len() {
                end = idx + c.len_utf8();
                break;
            }
        }
        if matched == find.len() {
            out.push_str(replacement);
            rest = &rest[end..];
            continue 'outer;
        }
        let first = rest.chars().next().map(char::len_utf8).unwrap_or(1);
        out.push_str(&rest[..first]);
        rest = &rest[first..];
    }
    out
}

fn append_taint_log(sb: &mut String, game_dir: &Path, result: &mut ExportResult) -> Result<()> {
    let path = game_paths::taint_log(game_dir);
    if !path.is_file() {
        result
            .warnings
            .push("No hay Logs\\taint.log (se activa en el juego con /console taintLog 1).".to_string());
        return Ok(());
    }

    let mut file = fs::File::open(&path)?;
    let len = file.metadata()?.len();
    let skip = len.saturating_sub(TAINT_TAIL_BYTES);
    file.seek(SeekFrom::Start(skip))?;
    let mut bytes = Vec::new();
    file.read_to_end(&mut bytes)?;
    let text = String::from_utf8_lossy(&bytes);
    let text = if skip == 0 { text.strip_prefix('\u{feff}').unwrap_or(&text) } else { &text };

    if skip > 0 {
        line(sb, &format!("== taint.log (últimos {} KB) ==", TAINT_TAIL_BYTES / 1024));
    } else {
        line(sb, "== taint.log ==");
    }
    line(sb, &text.replace("\r\n", "\n").replace('\n', NL));
    Ok(())
}

fn file_name_of(path: &Path) -> String {
    path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

fn line(sb: &mut String, text: &str) {
    sb.push_str(text);
    sb.push_str(NL);
}

fn indent(sb: &mut String, text: &str) {
    for l in text.replace("\r\n", "\n").split('\n') {
        sb.push_str("    ");
        line(sb, l);
    }
}

/// A number as .NET's "0.###": up to three decimals, no trailing zeros.
fn num(d: f64) -> String {
    if d.is_nan() {
        return "NaN".to_string();
    }
    if d.is_infinite() {
        return if d > 0.0 { "Infinity" } else { "-Infinity" }.to_string();
    }
    let mut s = format!("{d:.3}");
    if s.contains('.') {
        while s.ends_with('0') {
            s.pop();
        }
        if s.ends_with('.') {
            s.pop();
        }
    }
    if s == "-0" { "0".to_string() } else { s }
}

fn dump(sb: &mut String, table: &LuaTable, depth: usize) {
    let pad = " ".repeat(depth * 2);
    if depth > 6 {
        line(sb, &format!("{pad}…"));
        return;
    }
    for (key, value) in table.iter() {
        let k = match key {
            LuaKey::Num(d) => format!("[{}]", num(*d)),
            LuaKey::Str(s) => s.clone(),
            LuaKey::Bool(b) => if *b { "True" } else { "False" }.to_string(),
        };
        match value {
            LuaValue::Table(child) => {
                line(sb, &format!("{pad}{k} = {{"));
                dump(sb, child, depth + 1);
                line(sb, &format!("{pad}}}"));
            }
            LuaValue::Nil => line(sb, &format!("{pad}{k} = nil")),
            LuaValue::Str(s) => line(sb, &format!("{pad}{k} = \"{}\"", s.replace('\n', "\\n"))),
            LuaValue::Bool(b) => line(sb, &format!("{pad}{k} = {b}")),
            LuaValue::Num(d) => line(sb, &format!("{pad}{k} = {}", num(*d))),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::lua_reader::tests::GAME_SAMPLE;
    use crate::core::test_util::TempDir;
    use chrono::FixedOffset;

    fn at(offset_hours: i32) -> DateTime<FixedOffset> {
        FixedOffset::east_opt(offset_hours * 3600)
            .unwrap()
            .with_ymd_and_hms(2026, 12, 9, 10, 30, 0)
            .unwrap()
    }

    #[test]
    fn export_errors() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        let sv = game_paths::accounts_dir(&game).join("TESTACCOUNT").join("SavedVariables");
        fs::create_dir_all(&sv).unwrap();
        fs::write(sv.join("RaidStyleFrames.lua"), GAME_SAMPLE).unwrap();
        fs::write(sv.join("RosterReport.lua"), "RosterReportDB = { [\"chars\"] = {} }\n").unwrap();
        fs::write(sv.join("Broken.lua"), "BrokenErrors = { format = 1, errors = {\n").unwrap();
        fs::write(sv.join("Other.lua.bak"), "OtherErrors = { format = 1, errors = {} }\n").unwrap();
        let game_text = game.to_string_lossy().into_owned();
        fs::write(
            sv.join("Future.lua"),
            format!(
                "FutureErrors = {{ format = 2, items = {{ \"TESTACCOUNT at {}\" }} }}\n",
                game_text.replace('\\', "\\\\")
            ),
        )
        .unwrap();
        fs::create_dir_all(game.join("Logs")).unwrap();
        fs::write(
            game.join("Logs").join("taint.log"),
            "12/9 10:00:00 Global variable X tainted by RaidStyleFrames\n",
        )
        .unwrap();

        let r = build(&game, true, &at(0), "0.1.0").unwrap();
        assert_eq!(r.logs, 2, "logs (format 1 and unknown format)");
        assert_eq!(r.errors, 2, "errors");
        assert_eq!(r.warnings.len(), 1, "warning for the broken file");
        assert!(r.text.contains("== RaidStyleFrames · <CUENTA> =="), "section");
        assert!(
            r.text.contains("[1] 3 veces · primera 2025-12-01 11:53:20 · última 2025-12-01 11:58:20 · en combate: sí"),
            "first error line"
        );
        assert!(r.text.contains("    [C]: ?"), "stack indented");
        assert!(r.text.contains("Formato desconocido (2)"), "unknown format dumped");
        assert!(r.text.contains("tainted by RaidStyleFrames"), "taint log");
        assert!(!r.text.contains("Other"), "skips .lua.bak");
        assert!(!r.text.contains("TESTACCOUNT"), "account name scrubbed");
        assert!(!r.text.contains(&game_text), "game path scrubbed");
        assert!(r.text.contains("<JUEGO>"), "game placeholder");
        assert_eq!(file_name(&at(0)), "wow-addons-errores-20261209-1030.txt", "file name");

        let empty_dir = TempDir::new();
        let empty = build(empty_dir.path(), false, &chrono::Local::now(), "0.1.0").unwrap();
        assert_eq!(empty.logs, 0, "no WTF");
        assert_eq!(empty.warnings.len(), 1, "warning without WTF");
    }

    #[test]
    fn plurals_header_and_time_zone() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        let sv = game_paths::accounts_dir(&game).join("ACC").join("SavedVariables");
        fs::create_dir_all(&sv).unwrap();
        fs::write(
            sv.join("Demo.lua"),
            "DemoErrors = { format = 1, version = '1.0', errors = { { message = 'boom', count = 1, first = 0 } } }\n",
        )
        .unwrap();

        let r = build(&game, true, &at(2), "0.2.0").unwrap();
        assert_eq!((r.logs, r.errors), (1, 1));
        assert!(r.text.starts_with(&format!(
            "wow-addons · registro de errores{NL}Generado: 2026-12-09 10:30:00 · AddonUpdater 0.2.0{NL}Registros: 1 · Errores distintos: 1{NL}Aviso: No hay Logs\\taint.log"
        )));
        assert!(r.text.contains("Versión 1.0 · build ? · formato 1 · 1 error distinto"), "singular count");
        assert!(
            r.text.contains("[1] 1 vez · primera 1970-01-01 02:00:00 · última ? · en combate: ?"),
            "singular times and zone: {}",
            r.text
        );
        assert!(r.text.contains(&format!("Mensaje:{NL}    boom{NL}")));
        assert!(!r.text.contains("Traza:"));
    }

    #[test]
    fn several_accounts_and_scrub() {
        let tmp = TempDir::new();
        let game = tmp.path().join("game");
        for account in ["bbb", "AAA"] {
            let sv = game_paths::accounts_dir(&game).join(account).join("SavedVariables");
            fs::create_dir_all(&sv).unwrap();
            fs::write(sv.join("X.lua"), format!("XErrors = {{ format = 1, errors = {{}}, who = '{account}' }}\n")).unwrap();
        }
        let r = build(&game, false, &at(0), "0.2.0").unwrap();
        assert!(r.text.contains("== X · <CUENTA1> ==") && r.text.contains("== X · <CUENTA2> =="));
        assert!(r.text.find("<CUENTA1>").unwrap() < r.text.find("<CUENTA2>").unwrap());
        assert!(r.text.contains("(sin errores)"));
        assert!(!r.text.contains("bbb") && !r.text.contains("AAA"));

        let pairs = vec![
            (r"C:\WoW\_forever_".to_string(), "<JUEGO>".to_string()),
            ("Acc".to_string(), "<CUENTA>".to_string()),
        ];
        assert_eq!(scrub(r"c:\wow\_FOREVER_\WTF\ACC and C:/WoW/_forever_/x", &pairs), r"<JUEGO>\WTF\<CUENTA> and <JUEGO>/x");
        assert_eq!(replace_ignore_case("ñÑ-ñ", "Ñ", "x"), "xx-x");
    }

    #[test]
    fn numbers_and_times() {
        assert_eq!(num(1764590000.0), "1764590000");
        assert_eq!(num(1.25), "1.25");
        assert_eq!(num(2.0), "2");
        assert_eq!(num(0.12345), "0.123");
        assert_eq!(num(-0.0), "0");
        assert_eq!(time(None, &Utc), "?");
        assert_eq!(time(Some(f64::NAN), &Utc), "?");
        assert_eq!(time(Some(1e15), &Utc), "1000000000000000");
        assert_eq!(time(Some(1764590000.9), &Utc), "2025-12-01 11:53:20");
        assert_eq!(times("1"), "1 vez");
        assert_eq!(times("2.5"), "2.5 veces");
    }
}
