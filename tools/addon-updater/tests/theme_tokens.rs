//! Keeps the look in one place: colors, gradients, images and fonts may only be
//! written in ui/theme.slint. Every other .slint file must read them from Theme.

use std::path::{Path, PathBuf};

fn slint_files(dir: &Path, out: &mut Vec<PathBuf>) {
    for entry in std::fs::read_dir(dir).unwrap() {
        let path = entry.unwrap().path();
        if path.is_dir() {
            slint_files(&path, out);
        } else if path.extension().is_some_and(|e| e == "slint") {
            out.push(path);
        }
    }
}

/// Finds a `#` followed by 3 to 8 hex digits that ends there (a color literal).
fn has_hex_color(line: &str) -> bool {
    let bytes = line.as_bytes();
    bytes.iter().enumerate().any(|(i, &b)| {
        if b != b'#' {
            return false;
        }
        let digits = bytes[i + 1..].iter().take_while(|c| c.is_ascii_hexdigit()).count();
        let next = bytes.get(i + 1 + digits).copied().unwrap_or(b' ');
        (3..=8).contains(&digits) && !next.is_ascii_alphanumeric() && next != b'-'
    })
}

#[test]
fn look_is_only_defined_in_theme() {
    let ui = Path::new(env!("CARGO_MANIFEST_DIR")).join("ui");
    let mut files = Vec::new();
    slint_files(&ui, &mut files);
    assert!(files.len() > 2, "no .slint files found");

    let forbidden = ["rgb(", "rgba(", "hsv(", "Colors.", "@linear-gradient", "@radial-gradient", "@conic-gradient", "@image-url"];
    let mut problems = Vec::new();
    for file in files.iter().filter(|f| f.file_name().unwrap() != "theme.slint") {
        let text = std::fs::read_to_string(file).unwrap();
        for (n, line) in text.lines().enumerate() {
            let code = line.split("//").next().unwrap();
            let font_literal = code.contains("font-family:") && code.contains('"');
            if has_hex_color(code) || font_literal || forbidden.iter().any(|f| code.contains(f)) {
                problems.push(format!("{}:{}: {}", file.strip_prefix(&ui).unwrap().display(), n + 1, line.trim()));
            }
        }
    }
    assert!(problems.is_empty(), "look written outside ui/theme.slint (use Theme):\n{}", problems.join("\n"));
}

#[test]
fn detector_sees_colors() {
    assert!(has_hex_color("background: #1c140e;"));
    assert!(has_hex_color("color: #fff;"));
    assert!(has_hex_color("color: #ffffff80"));
    assert!(!has_hex_color("text: \"issue #12a-b\";"));
    assert!(!has_hex_color("x: 3px;"));
}
