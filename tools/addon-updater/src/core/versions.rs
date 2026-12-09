//! Flat JSON objects whose values are strings, e.g. `{"RaidStyleFrames": "0.4.6"}`.
//! That is all versions.json and the settings file need.

use std::collections::BTreeMap;

use super::error::{Error, Result};

/// Parses a flat object of strings. Any other value (number, null, nested
/// object…) is a format error, as in the C# FlatJson.
pub fn parse(json: &str) -> Result<BTreeMap<String, String>> {
    let json = json.trim_start_matches('\u{feff}');
    serde_json::from_str(json).map_err(|e| Error::Format(format!("JSON no válido: {e}")))
}

/// Writes the object with two-space indentation and a final newline.
pub fn serialize(values: &BTreeMap<String, String>) -> String {
    let mut text = serde_json::to_string_pretty(values).unwrap_or_else(|_| "{}".to_string());
    text.push('\n');
    text
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn json_round_trip() {
        let v = parse("{\"RaidStyleFrames\": \"0.4.6\", \"RosterReport\":\"0.2.1\"}\n").unwrap();
        assert_eq!(v["RaidStyleFrames"], "0.4.6", "json value");
        assert_eq!(v.len(), 2, "json count");
        let path = r#"C:\Games\World of Warcraft\_forever_ "x""#;
        let back = parse(&serialize(&BTreeMap::from([("gamePath".to_string(), path.to_string())]))).unwrap();
        assert_eq!(back["gamePath"], path, "json escapes");
        assert_eq!(parse("{ }").unwrap().len(), 0, "empty");
        assert!(matches!(parse("{\"a\": 1}"), Err(Error::Format(_))), "only strings");
    }

    #[test]
    fn rejects_garbage_and_accepts_bom() {
        assert!(parse("{\"a\": \"1\"} x").is_err());
        assert!(parse("[\"a\"]").is_err());
        assert!(parse("{\"a\": null}").is_err());
        assert_eq!(parse("\u{feff}{\"a\": \"1\"}").unwrap()["a"], "1");
        assert_eq!(serialize(&BTreeMap::from([("a".into(), "1".into())])), "{\n  \"a\": \"1\"\n}\n");
    }
}
