//! Reads the subset of Lua that WoW writes to SavedVariables files: a list of
//! top-level assignments (`Name = value`) whose values are literals or table
//! constructors. It never executes anything.

use std::collections::HashMap;
use std::fmt;
use std::hash::{Hash, Hasher};

/// A table key: string, number or boolean.
#[derive(Debug, Clone)]
pub enum LuaKey {
    Str(String),
    Num(f64),
    Bool(bool),
}

impl LuaKey {
    /// Bits used for equality and hashing: 0 and -0 are the same key, and so are all NaNs.
    fn num_bits(n: f64) -> u64 {
        if n == 0.0 {
            0.0f64.to_bits()
        } else if n.is_nan() {
            f64::NAN.to_bits()
        } else {
            n.to_bits()
        }
    }
}

impl PartialEq for LuaKey {
    fn eq(&self, other: &Self) -> bool {
        match (self, other) {
            (LuaKey::Str(a), LuaKey::Str(b)) => a == b,
            (LuaKey::Num(a), LuaKey::Num(b)) => Self::num_bits(*a) == Self::num_bits(*b),
            (LuaKey::Bool(a), LuaKey::Bool(b)) => a == b,
            _ => false,
        }
    }
}

impl Eq for LuaKey {}

impl Hash for LuaKey {
    fn hash<H: Hasher>(&self, state: &mut H) {
        match self {
            LuaKey::Str(s) => {
                0u8.hash(state);
                s.hash(state);
            }
            LuaKey::Num(n) => {
                1u8.hash(state);
                Self::num_bits(*n).hash(state);
            }
            LuaKey::Bool(b) => {
                2u8.hash(state);
                b.hash(state);
            }
        }
    }
}

impl From<&str> for LuaKey {
    fn from(s: &str) -> Self {
        LuaKey::Str(s.to_string())
    }
}

impl From<String> for LuaKey {
    fn from(s: String) -> Self {
        LuaKey::Str(s)
    }
}

impl From<f64> for LuaKey {
    fn from(n: f64) -> Self {
        LuaKey::Num(n)
    }
}

impl From<i32> for LuaKey {
    fn from(n: i32) -> Self {
        LuaKey::Num(f64::from(n))
    }
}

impl From<bool> for LuaKey {
    fn from(b: bool) -> Self {
        LuaKey::Bool(b)
    }
}

/// A value read from a SavedVariables file.
#[derive(Debug, Clone, PartialEq)]
pub enum LuaValue {
    Nil,
    Bool(bool),
    Num(f64),
    Str(String),
    Table(LuaTable),
}

impl LuaValue {
    pub fn as_str(&self) -> Option<&str> {
        match self {
            LuaValue::Str(s) => Some(s),
            _ => None,
        }
    }

    pub fn as_number(&self) -> Option<f64> {
        match self {
            LuaValue::Num(n) => Some(*n),
            _ => None,
        }
    }

    pub fn as_bool(&self) -> Option<bool> {
        match self {
            LuaValue::Bool(b) => Some(*b),
            _ => None,
        }
    }

    pub fn as_table(&self) -> Option<&LuaTable> {
        match self {
            LuaValue::Table(t) => Some(t),
            _ => None,
        }
    }

    pub fn is_nil(&self) -> bool {
        matches!(self, LuaValue::Nil)
    }
}

static NIL: LuaValue = LuaValue::Nil;

/// A Lua table that keeps its keys in insertion order. A key set to nil is
/// kept (as in the C# reader), so `get` answers nil for it and for missing keys.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct LuaTable {
    entries: Vec<(LuaKey, LuaValue)>,
    index: HashMap<LuaKey, usize>,
}

impl LuaTable {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn set(&mut self, key: impl Into<LuaKey>, value: LuaValue) {
        let key = key.into();
        match self.index.get(&key) {
            Some(&i) => self.entries[i].1 = value,
            None => {
                self.index.insert(key.clone(), self.entries.len());
                self.entries.push((key, value));
            }
        }
    }

    /// The value at `key`, or nil.
    pub fn get(&self, key: impl Into<LuaKey>) -> &LuaValue {
        match self.index.get(&key.into()) {
            Some(&i) => &self.entries[i].1,
            None => &NIL,
        }
    }

    pub fn get_str(&self, key: &str) -> Option<&str> {
        self.get(key).as_str()
    }

    pub fn get_number(&self, key: &str) -> Option<f64> {
        self.get(key).as_number()
    }

    pub fn get_bool(&self, key: &str) -> Option<bool> {
        self.get(key).as_bool()
    }

    pub fn get_table(&self, key: &str) -> Option<&LuaTable> {
        self.get(key).as_table()
    }

    /// Keys in insertion order.
    pub fn keys(&self) -> impl Iterator<Item = &LuaKey> {
        self.entries.iter().map(|(k, _)| k)
    }

    /// Entries in insertion order.
    pub fn iter(&self) -> impl Iterator<Item = (&LuaKey, &LuaValue)> {
        self.entries.iter().map(|(k, v)| (k, v))
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    /// Values at keys 1..n, stopping at the first missing or nil index.
    pub fn array_part(&self) -> Vec<&LuaValue> {
        let mut list = Vec::new();
        for i in 1.. {
            let value = self.get(f64::from(i));
            if value.is_nil() {
                return list;
            }
            list.push(value);
        }
        list
    }
}

/// A syntax error, with the 1-based line where it was found.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LuaParseError {
    pub message: String,
    pub line: usize,
}

impl fmt::Display for LuaParseError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "line {}: {}", self.line, self.message)
    }
}

impl std::error::Error for LuaParseError {}

type ParseResult<T> = Result<T, LuaParseError>;

/// Parses every top-level assignment, in file order.
pub fn read_assignments(source: &str) -> ParseResult<Vec<(String, LuaValue)>> {
    let mut reader = Reader::new(source);
    let mut result = Vec::new();
    loop {
        reader.skip_space()?;
        if reader.at_end() {
            return Ok(result);
        }
        if reader.peek() == b';' {
            reader.pos += 1;
            continue;
        }
        let Some(name) = reader.read_name() else {
            return Err(reader.error("expected a variable name"));
        };
        reader.skip_space()?;
        reader.expect(b'=')?;
        let value = reader.read_value()?;
        result.push((name, value));
    }
}

/// Parses a single value (for tests and small snippets).
pub fn read_value(source: &str) -> ParseResult<LuaValue> {
    let mut reader = Reader::new(source);
    let value = reader.read_value()?;
    reader.skip_space()?;
    if !reader.at_end() {
        return Err(reader.error("unexpected text after the value"));
    }
    Ok(value)
}

struct Reader<'a> {
    src: &'a str,
    bytes: &'a [u8],
    pos: usize,
    line: usize,
}

fn is_name_start(c: u8) -> bool {
    c == b'_' || c.is_ascii_alphabetic()
}

fn is_name_part(c: u8) -> bool {
    is_name_start(c) || c.is_ascii_digit()
}

impl<'a> Reader<'a> {
    fn new(src: &'a str) -> Self {
        let src = src.strip_prefix('\u{feff}').unwrap_or(src);
        Reader { src, bytes: src.as_bytes(), pos: 0, line: 1 }
    }

    fn at_end(&self) -> bool {
        self.pos >= self.bytes.len()
    }

    fn peek(&self) -> u8 {
        self.peek_at(0)
    }

    fn peek_at(&self, offset: usize) -> u8 {
        self.bytes.get(self.pos + offset).copied().unwrap_or(0)
    }

    /// The (possibly multi-byte) character at `pos`, for messages.
    fn char_at(&self, pos: usize) -> char {
        self.src.get(pos..).and_then(|s| s.chars().next()).unwrap_or('\0')
    }

    fn error(&self, message: impl Into<String>) -> LuaParseError {
        LuaParseError { message: message.into(), line: self.line }
    }

    fn expect(&mut self, c: u8) -> ParseResult<()> {
        self.skip_space()?;
        if self.peek() != c {
            return Err(self.error(format!("expected '{}'", c as char)));
        }
        self.pos += 1;
        Ok(())
    }

    fn skip_space(&mut self) -> ParseResult<()> {
        while !self.at_end() {
            let c = self.peek();
            if c == b'\n' {
                self.line += 1;
                self.pos += 1;
            } else if matches!(c, b' ' | b'\t' | b'\r' | 0x0c | 0x0b) {
                self.pos += 1;
            } else if c == b'-' && self.peek_at(1) == b'-' {
                self.pos += 2;
                match self.long_bracket_level() {
                    Some(level) => {
                        self.read_long_bracket(level)?;
                    }
                    None => {
                        while !self.at_end() && self.peek() != b'\n' {
                            self.pos += 1;
                        }
                    }
                }
            } else {
                return Ok(());
            }
        }
        Ok(())
    }

    fn read_name(&mut self) -> Option<String> {
        if !is_name_start(self.peek()) {
            return None;
        }
        let start = self.pos;
        while !self.at_end() && is_name_part(self.peek()) {
            self.pos += 1;
        }
        Some(self.src[start..self.pos].to_string())
    }

    fn read_value(&mut self) -> ParseResult<LuaValue> {
        self.skip_space()?;
        if self.at_end() {
            return Err(self.error("expected a value"));
        }
        let c = self.peek();
        if c == b'{' {
            return Ok(LuaValue::Table(self.read_table()?));
        }
        if c == b'"' || c == b'\'' {
            return Ok(LuaValue::Str(self.read_quoted_string()?));
        }
        if c == b'[' {
            return match self.long_bracket_level() {
                Some(level) => Ok(LuaValue::Str(self.read_long_bracket(level)?)),
                None => Err(self.error("unexpected '['")),
            };
        }
        if c == b'-' || c == b'.' || c.is_ascii_digit() {
            return Ok(LuaValue::Num(self.read_number()?));
        }
        match self.read_name().as_deref() {
            Some("nil") => Ok(LuaValue::Nil),
            Some("true") => Ok(LuaValue::Bool(true)),
            Some("false") => Ok(LuaValue::Bool(false)),
            Some("inf") => Ok(LuaValue::Num(f64::INFINITY)),
            Some("nan") => Ok(LuaValue::Num(f64::NAN)),
            Some(name) => Err(self.error(format!("unsupported expression '{name}'"))),
            None => Err(self.error(format!("unexpected character '{}'", self.char_at(self.pos)))),
        }
    }

    fn read_table(&mut self) -> ParseResult<LuaTable> {
        self.expect(b'{')?;
        let mut table = LuaTable::new();
        let mut next_index = 1.0;
        loop {
            self.skip_space()?;
            if self.peek() == b'}' {
                self.pos += 1;
                return Ok(table);
            }

            if self.peek() == b'[' && self.long_bracket_level().is_none() {
                self.pos += 1;
                let key = self.read_value()?;
                self.expect(b']')?;
                self.expect(b'=')?;
                let value = self.read_value()?;
                let key = match key {
                    LuaValue::Nil => return Err(self.error("table key is nil")),
                    LuaValue::Bool(b) => LuaKey::Bool(b),
                    LuaValue::Num(n) => LuaKey::Num(n),
                    LuaValue::Str(s) => LuaKey::Str(s),
                    // WoW never writes table keys; the C# reader kept them by reference.
                    LuaValue::Table(_) => return Err(self.error("table key is a table")),
                };
                table.set(key, value);
            } else if is_name_start(self.peek()) && self.is_named_field()? {
                let key = self.read_name().unwrap_or_default();
                self.expect(b'=')?;
                let value = self.read_value()?;
                table.set(key, value);
            } else {
                let value = self.read_value()?;
                table.set(next_index, value);
                next_index += 1.0;
            }

            self.skip_space()?;
            let sep = self.peek();
            if sep == b',' || sep == b';' {
                self.pos += 1;
            } else if sep != b'}' {
                return Err(self.error("expected ',' or '}' in table"));
            }
        }
    }

    /// True if the name at the cursor is followed by '=' (not '==').
    fn is_named_field(&mut self) -> ParseResult<bool> {
        let (saved_pos, saved_line) = (self.pos, self.line);
        self.read_name();
        self.skip_space()?;
        let named = self.peek() == b'=' && self.peek_at(1) != b'=';
        self.pos = saved_pos;
        self.line = saved_line;
        Ok(named)
    }

    fn read_number(&mut self) -> ParseResult<f64> {
        let mut negative = false;
        if self.peek() == b'-' {
            negative = true;
            self.pos += 1;
            self.skip_space()?;
        }

        if negative && is_name_start(self.peek()) {
            let word = self.read_name().unwrap_or_default();
            if word == "inf" {
                return Ok(f64::NEG_INFINITY);
            }
            return Err(self.error(format!("unsupported expression '-{word}'")));
        }

        let start = self.pos;
        let value = if self.peek() == b'0' && (self.peek_at(1) == b'x' || self.peek_at(1) == b'X') {
            self.pos += 2;
            let digits = self.pos;
            while !self.at_end() && self.peek().is_ascii_hexdigit() {
                self.pos += 1;
            }
            if self.pos == digits {
                return Err(self.error("malformed number"));
            }
            self.bytes[digits..self.pos]
                .iter()
                .fold(0.0, |acc, &d| acc * 16.0 + f64::from((d as char).to_digit(16).unwrap_or(0)))
        } else {
            while !self.at_end() {
                let c = self.peek();
                let prev = if self.pos > 0 { self.bytes[self.pos - 1] } else { 0 };
                let exponent_sign = (c == b'+' || c == b'-') && (prev == b'e' || prev == b'E');
                if c.is_ascii_digit() || c == b'.' || c == b'e' || c == b'E' || exponent_sign {
                    self.pos += 1;
                } else {
                    break;
                }
            }
            let text = &self.src[start..self.pos];
            match text.parse::<f64>() {
                Ok(v) => v,
                Err(_) => return Err(self.error(format!("malformed number '{text}'"))),
            }
        };

        if is_name_part(self.peek()) {
            return Err(self.error("malformed number"));
        }
        Ok(if negative { -value } else { value })
    }

    fn read_quoted_string(&mut self) -> ParseResult<String> {
        let quote = self.peek();
        self.pos += 1;
        // Lua strings are bytes: decimal escapes are raw bytes of UTF-8 text.
        let mut bytes: Vec<u8> = Vec::new();
        loop {
            if self.at_end() {
                return Err(self.error("unfinished string"));
            }
            let c = self.peek();
            self.pos += 1;
            if c == quote {
                break;
            }
            if c == b'\n' {
                return Err(self.error("unfinished string"));
            }
            if c != b'\\' {
                bytes.push(c);
                continue;
            }

            if self.at_end() {
                return Err(self.error("unfinished string"));
            }
            let e = self.peek();
            self.pos += 1;
            match e {
                b'n' => bytes.push(b'\n'),
                b't' => bytes.push(b'\t'),
                b'r' => bytes.push(b'\r'),
                b'a' => bytes.push(0x07),
                b'b' => bytes.push(0x08),
                b'f' => bytes.push(0x0c),
                b'v' => bytes.push(0x0b),
                b'\\' => bytes.push(b'\\'),
                b'"' => bytes.push(b'"'),
                b'\'' => bytes.push(b'\''),
                b'\n' => {
                    self.line += 1;
                    bytes.push(b'\n');
                }
                b'\r' => {
                    if self.peek() == b'\n' {
                        self.pos += 1;
                    }
                    self.line += 1;
                    bytes.push(b'\n');
                }
                b'0'..=b'9' => {
                    let mut code = u32::from(e - b'0');
                    for _ in 0..2 {
                        if !self.peek().is_ascii_digit() {
                            break;
                        }
                        code = code * 10 + u32::from(self.peek() - b'0');
                        self.pos += 1;
                    }
                    let Ok(byte) = u8::try_from(code) else {
                        return Err(self.error("escape sequence too large"));
                    };
                    bytes.push(byte);
                }
                _ => {
                    let ch = self.char_at(self.pos - 1);
                    return Err(self.error(format!("invalid escape '\\{ch}'")));
                }
            }
        }
        Ok(String::from_utf8_lossy(&bytes).into_owned())
    }

    /// Level of a long bracket `[==[` at the cursor, or `None` if there is none.
    fn long_bracket_level(&self) -> Option<usize> {
        if self.peek() != b'[' {
            return None;
        }
        let mut level = 0;
        while self.peek_at(1 + level) == b'=' {
            level += 1;
        }
        (self.peek_at(1 + level) == b'[').then_some(level)
    }

    fn read_long_bracket(&mut self, level: usize) -> ParseResult<String> {
        self.pos += level + 2;
        // A newline right after the opening bracket is skipped, as in Lua.
        if self.peek() == b'\r' {
            self.pos += 1;
        }
        if self.peek() == b'\n' {
            self.pos += 1;
            self.line += 1;
        }

        let close = format!("]{}]", "=".repeat(level));
        let Some(offset) = self.src[self.pos..].find(&close) else {
            return Err(self.error("unfinished long string or comment"));
        };
        let end = self.pos + offset;
        let text = self.src[self.pos..end].to_string();
        self.line += text.bytes().filter(|&b| b == b'\n').count();
        self.pos = end + close.len();
        Ok(text)
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    // Shape written by the game: ["key"] = value, "-- [n]" after array items.
    pub(crate) const GAME_SAMPLE: &str = r#"
RaidStyleFramesErrors = {
["format"] = 1,
["addon"] = "RaidStyleFrames",
["version"] = "0.4.6",
["build"] = "1.60.1 71037",
["errors"] = {
{
["message"] = "Interface/AddOns/RaidStyleFrames/RaidStyleFrames.lua:10: attempt to index a nil value",
["stack"] = "[string \"@Interface/AddOns/RaidStyleFrames/RaidStyleFrames.lua\"]:10: in function <...>\n[C]: ?",
["first"] = 1764590000,
["last"] = 1764590300,
["count"] = 3,
["combat"] = true,
}, -- [1]
{
["message"] = "second",
["count"] = 1,
["combat"] = false,
}, -- [2]
},
}
RaidStyleFramesDB = {
["scale"] = 1.25,
}
"#;

    fn table(v: &LuaValue) -> &LuaTable {
        v.as_table().expect("a table")
    }

    #[test]
    fn lua_multiline() {
        let all = read_assignments(GAME_SAMPLE).unwrap();
        assert_eq!(all.len(), 2, "two assignments");
        let log = table(&all[0].1);
        assert_eq!(all[0].0, "RaidStyleFramesErrors", "name");
        assert_eq!(log.get_number("format"), Some(1.0), "format");
        assert_eq!(log.get_str("version"), Some("0.4.6"), "version");
        let errors = log.get_table("errors").unwrap().array_part();
        assert_eq!(errors.len(), 2, "errors");
        let first = table(errors[0]);
        assert_eq!(first.get_bool("combat"), Some(true), "combat");
        assert_eq!(first.get_number("count"), Some(3.0), "count");
        let stack = first.get_str("stack").unwrap();
        assert!(stack.contains("\"@Interface") && stack.contains("\n[C]: ?"), "stack escapes");
        assert_eq!(table(&all[1].1).get_number("scale"), Some(1.25), "float");
    }

    #[test]
    fn lua_one_line_and_escapes() {
        let src = r#"XErrors = { format = 1, errors = { { message = 'it\'s', stack = "a\\b\t\226\128\166" }; }, }"#;
        let all = read_assignments(src).unwrap();
        let x = table(&all[0].1);
        let e = table(x.get_table("errors").unwrap().array_part()[0]);
        assert_eq!(e.get_str("message"), Some("it's"), "single quotes");
        assert_eq!(e.get_str("stack"), Some("a\\b\t\u{2026}"), "escapes and utf-8 bytes");
        assert_eq!(read_value("\"ñandú ok\"").unwrap(), LuaValue::Str("ñandú ok".into()), "raw utf-8");
        assert_eq!(read_value("[[\nline1\nline2]]").unwrap(), LuaValue::Str("line1\nline2".into()), "long string");
        assert_eq!(read_value("[==[a]]b]==]").unwrap(), LuaValue::Str("a]]b".into()), "long string level");
    }

    #[test]
    fn lua_numbers_and_comments() {
        let v = read_value(
            "{ -- comment\n 1, -2.5, 0x1F, 1e-05, 3E+2, --[[ block ]] true, nil, [10] = \"ten\", [\"a b\"] = false, inf, -inf }",
        )
        .unwrap();
        let t = table(&v);
        assert_eq!(t.get(1), &LuaValue::Num(1.0), "1");
        assert_eq!(t.get(2), &LuaValue::Num(-2.5), "-2.5");
        assert_eq!(t.get(3), &LuaValue::Num(31.0), "hex");
        assert_eq!(t.get(4), &LuaValue::Num(1e-05), "exp");
        assert_eq!(t.get(5), &LuaValue::Num(300.0), "exp+");
        assert_eq!(t.get(6), &LuaValue::Bool(true), "bool");
        assert_eq!(t.get(7), &LuaValue::Nil, "nil");
        assert_eq!(t.get(10), &LuaValue::Str("ten".into()), "[10]");
        assert_eq!(t.get("a b"), &LuaValue::Bool(false), "string key");
        assert_eq!(t.get(8), &LuaValue::Num(f64::INFINITY), "inf");
        assert_eq!(t.get(9), &LuaValue::Num(f64::NEG_INFINITY), "-inf");
        assert_eq!(t.array_part().len(), 6, "array part stops at nil");
    }

    #[test]
    fn lua_errors() {
        assert!(read_assignments("X = { 1, 2").is_err(), "unfinished table");
        assert!(read_assignments("X = \"abc").is_err(), "unfinished string");
        assert!(read_assignments("X = os.exit()").is_err(), "no code");
        assert!(read_assignments("X = { a = b }").is_err(), "no variables");
        let e = read_assignments("X = {\n1,\n2\n3 }").expect_err("missing comma throws");
        assert_eq!(e.line, 4, "error line");
    }

    #[test]
    fn lua_more_shapes() {
        // Keys are normalized: 1 and 1.0 are the same key; overwriting keeps the order.
        let v = read_value("{ [1] = 'a', [1.0] = 'b', x = 1, [true] = 2, ['x'] = 3 }").unwrap();
        let t = table(&v);
        assert_eq!(t.len(), 3);
        assert_eq!(t.get(1), &LuaValue::Str("b".into()));
        assert_eq!(t.get(true), &LuaValue::Num(2.0));
        assert_eq!(t.get_number("x"), Some(3.0));
        assert!(read_value("{ [nil] = 1 }").is_err());
        assert!(read_value("'\\256'").is_err());
        assert!(read_value("'\\q'").is_err());
        assert!(read_value("0x").is_err());
        assert!(read_value("12abc").is_err());
        assert_eq!(read_value("-- c\n- 5").unwrap(), LuaValue::Num(-5.0));
        assert_eq!(read_value(".5").unwrap(), LuaValue::Num(0.5));
        assert!(read_value("nan").unwrap().as_number().unwrap().is_nan());
        assert_eq!(read_assignments("\u{feff}A = 1; B = 'x'").unwrap().len(), 2);
        let e = read_assignments("A = 1\n\n= 2").unwrap_err();
        assert_eq!(e.to_string(), "line 3: expected a variable name");
    }
}
