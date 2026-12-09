using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;

namespace AddonUpdater.Core
{
    /// <summary>
    /// A Lua table as read from a SavedVariables file. Keys are strings, doubles or
    /// booleans; values are null, bool, double, string or LuaTable.
    /// </summary>
    public sealed class LuaTable
    {
        private readonly Dictionary<object, object> _fields = new Dictionary<object, object>();
        private readonly List<object> _order = new List<object>();

        public IEnumerable<object> Keys => _order;

        public int Count => _order.Count;

        public void Set(object key, object value)
        {
            key = NormalizeKey(key);
            if (!_fields.ContainsKey(key))
            {
                _order.Add(key);
            }
            _fields[key] = value;
        }

        public object Get(object key)
        {
            object value;
            return _fields.TryGetValue(NormalizeKey(key), out value) ? value : null;
        }

        public string GetString(string key) => Get(key) as string;

        public double? GetNumber(string key) => Get(key) is double d ? d : (double?)null;

        public bool? GetBool(string key) => Get(key) is bool b ? b : (bool?)null;

        public LuaTable GetTable(string key) => Get(key) as LuaTable;

        /// <summary>Values at keys 1..n, stopping at the first missing index.</summary>
        public List<object> ArrayPart()
        {
            var list = new List<object>();
            for (int i = 1; ; i++)
            {
                object value;
                if (!_fields.TryGetValue((double)i, out value) || value == null)
                {
                    return list;
                }
                list.Add(value);
            }
        }

        private static object NormalizeKey(object key)
        {
            if (key is int i) return (double)i;
            if (key is long l) return (double)l;
            return key;
        }
    }

    public sealed class LuaParseException : Exception
    {
        public LuaParseException(string message, int line) : base($"line {line}: {message}")
        {
            Line = line;
        }

        public int Line { get; }
    }

    /// <summary>
    /// Reads the subset of Lua that WoW writes to SavedVariables files: a list of
    /// top-level assignments ("Name = value") whose values are literals or table
    /// constructors. It never executes anything.
    /// </summary>
    public sealed class LuaReader
    {
        private readonly string _src;
        private int _pos;
        private int _line = 1;

        private LuaReader(string src)
        {
            _src = src ?? string.Empty;
            if (_src.Length > 0 && _src[0] == '﻿')
            {
                _pos = 1;
            }
        }

        /// <summary>Parses every top-level assignment, in file order.</summary>
        public static List<KeyValuePair<string, object>> ReadAssignments(string source)
        {
            var reader = new LuaReader(source);
            var result = new List<KeyValuePair<string, object>>();
            while (true)
            {
                reader.SkipSpace();
                if (reader.AtEnd) return result;
                if (reader.Peek() == ';')
                {
                    reader._pos++;
                    continue;
                }
                string name = reader.ReadName();
                if (name == null) throw reader.Error("expected a variable name");
                reader.SkipSpace();
                reader.Expect('=');
                object value = reader.ReadValue();
                result.Add(new KeyValuePair<string, object>(name, value));
            }
        }

        /// <summary>Parses a single value (for tests and small snippets).</summary>
        public static object ReadValue(string source)
        {
            var reader = new LuaReader(source);
            object value = reader.ReadValue();
            reader.SkipSpace();
            if (!reader.AtEnd) throw reader.Error("unexpected text after the value");
            return value;
        }

        private bool AtEnd => _pos >= _src.Length;

        private char Peek(int offset = 0)
        {
            int i = _pos + offset;
            return i < _src.Length ? _src[i] : '\0';
        }

        private LuaParseException Error(string message) => new LuaParseException(message, _line);

        private void Expect(char c)
        {
            SkipSpace();
            if (Peek() != c) throw Error($"expected '{c}'");
            _pos++;
        }

        private void SkipSpace()
        {
            while (!AtEnd)
            {
                char c = Peek();
                if (c == '\n')
                {
                    _line++;
                    _pos++;
                }
                else if (c == ' ' || c == '\t' || c == '\r' || c == '\f' || c == '\v')
                {
                    _pos++;
                }
                else if (c == '-' && Peek(1) == '-')
                {
                    _pos += 2;
                    int level = LongBracketLevel();
                    if (level >= 0)
                    {
                        ReadLongBracket(level);
                    }
                    else
                    {
                        while (!AtEnd && Peek() != '\n') _pos++;
                    }
                }
                else
                {
                    return;
                }
            }
        }

        private static bool IsNameStart(char c) => c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');

        private static bool IsNamePart(char c) => IsNameStart(c) || (c >= '0' && c <= '9');

        private string ReadName()
        {
            if (!IsNameStart(Peek())) return null;
            int start = _pos;
            while (!AtEnd && IsNamePart(Peek())) _pos++;
            return _src.Substring(start, _pos - start);
        }

        private object ReadValue()
        {
            SkipSpace();
            if (AtEnd) throw Error("expected a value");
            char c = Peek();
            if (c == '{') return ReadTable();
            if (c == '"' || c == '\'') return ReadQuotedString();
            if (c == '[')
            {
                int level = LongBracketLevel();
                if (level >= 0) return ReadLongBracket(level);
                throw Error("unexpected '['");
            }
            if (c == '-' || c == '.' || (c >= '0' && c <= '9')) return ReadNumber();
            string name = ReadName();
            switch (name)
            {
                case "nil": return null;
                case "true": return true;
                case "false": return false;
                case "inf": return double.PositiveInfinity;
                case "nan": return double.NaN;
                case null: throw Error($"unexpected character '{c}'");
                default: throw Error($"unsupported expression '{name}'");
            }
        }

        private LuaTable ReadTable()
        {
            Expect('{');
            var table = new LuaTable();
            int nextIndex = 1;
            while (true)
            {
                SkipSpace();
                if (Peek() == '}')
                {
                    _pos++;
                    return table;
                }

                if (Peek() == '[' && LongBracketLevel() < 0)
                {
                    _pos++;
                    object key = ReadValue();
                    Expect(']');
                    Expect('=');
                    object value = ReadValue();
                    if (key == null) throw Error("table key is nil");
                    table.Set(key, value);
                }
                else if (IsNameStart(Peek()) && IsNamedField())
                {
                    string key = ReadName();
                    Expect('=');
                    table.Set(key, ReadValue());
                }
                else
                {
                    table.Set((double)nextIndex++, ReadValue());
                }

                SkipSpace();
                char sep = Peek();
                if (sep == ',' || sep == ';')
                {
                    _pos++;
                }
                else if (sep != '}')
                {
                    throw Error("expected ',' or '}' in table");
                }
            }
        }

        /// <summary>True if the name at the cursor is followed by '=' (not '==').</summary>
        private bool IsNamedField()
        {
            int savedPos = _pos;
            int savedLine = _line;
            ReadName();
            SkipSpace();
            bool named = Peek() == '=' && Peek(1) != '=';
            _pos = savedPos;
            _line = savedLine;
            return named;
        }

        private object ReadNumber()
        {
            bool negative = false;
            if (Peek() == '-')
            {
                negative = true;
                _pos++;
                SkipSpace();
            }

            if (negative && IsNameStart(Peek()))
            {
                string word = ReadName();
                if (word == "inf") return double.NegativeInfinity;
                throw Error($"unsupported expression '-{word}'");
            }

            int start = _pos;
            double value;
            if (Peek() == '0' && (Peek(1) == 'x' || Peek(1) == 'X'))
            {
                _pos += 2;
                int digits = _pos;
                while (!AtEnd && Uri.IsHexDigit(Peek())) _pos++;
                if (_pos == digits) throw Error("malformed number");
                value = 0;
                for (int i = digits; i < _pos; i++)
                {
                    value = value * 16 + Convert.ToInt32(_src[i].ToString(), 16);
                }
            }
            else
            {
                while (!AtEnd)
                {
                    char c = Peek();
                    bool exponentSign = (c == '+' || c == '-') && (_src[_pos - 1] == 'e' || _src[_pos - 1] == 'E');
                    if ((c >= '0' && c <= '9') || c == '.' || c == 'e' || c == 'E' || exponentSign)
                    {
                        _pos++;
                    }
                    else
                    {
                        break;
                    }
                }
                string text = _src.Substring(start, _pos - start);
                if (!double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out value))
                {
                    throw Error($"malformed number '{text}'");
                }
            }

            if (IsNamePart(Peek())) throw Error("malformed number");
            return negative ? -value : value;
        }

        private string ReadQuotedString()
        {
            char quote = Peek();
            _pos++;
            var bytes = new MemoryStream();
            var chunk = new StringBuilder();

            void Flush()
            {
                if (chunk.Length == 0) return;
                byte[] b = Encoding.UTF8.GetBytes(chunk.ToString());
                bytes.Write(b, 0, b.Length);
                chunk.Clear();
            }

            while (true)
            {
                if (AtEnd) throw Error("unfinished string");
                char c = Peek();
                _pos++;
                if (c == quote) break;
                if (c == '\n') throw Error("unfinished string");
                if (c != '\\')
                {
                    chunk.Append(c);
                    continue;
                }

                if (AtEnd) throw Error("unfinished string");
                char e = Peek();
                _pos++;
                switch (e)
                {
                    case 'n': chunk.Append('\n'); break;
                    case 't': chunk.Append('\t'); break;
                    case 'r': chunk.Append('\r'); break;
                    case 'a': chunk.Append('\a'); break;
                    case 'b': chunk.Append('\b'); break;
                    case 'f': chunk.Append('\f'); break;
                    case 'v': chunk.Append('\v'); break;
                    case '\\': chunk.Append('\\'); break;
                    case '"': chunk.Append('"'); break;
                    case '\'': chunk.Append('\''); break;
                    case '\n':
                        _line++;
                        chunk.Append('\n');
                        break;
                    case '\r':
                        if (Peek() == '\n') _pos++;
                        _line++;
                        chunk.Append('\n');
                        break;
                    default:
                        if (e >= '0' && e <= '9')
                        {
                            int code = e - '0';
                            for (int i = 0; i < 2 && Peek() >= '0' && Peek() <= '9'; i++)
                            {
                                code = code * 10 + (Peek() - '0');
                                _pos++;
                            }
                            if (code > 255) throw Error("escape sequence too large");
                            // Lua strings are bytes: decimal escapes are raw bytes of UTF-8 text.
                            Flush();
                            bytes.WriteByte((byte)code);
                        }
                        else
                        {
                            throw Error($"invalid escape '\\{e}'");
                        }
                        break;
                }
            }

            Flush();
            return Encoding.UTF8.GetString(bytes.ToArray());
        }

        /// <summary>Level of a long bracket "[==[" at the cursor, or -1 if there is none.</summary>
        private int LongBracketLevel()
        {
            if (Peek() != '[') return -1;
            int level = 0;
            while (Peek(1 + level) == '=') level++;
            return Peek(1 + level) == '[' ? level : -1;
        }

        private string ReadLongBracket(int level)
        {
            _pos += level + 2;
            // A newline right after the opening bracket is skipped, as in Lua.
            if (Peek() == '\r') _pos++;
            if (Peek() == '\n')
            {
                _pos++;
                _line++;
            }

            string close = "]" + new string('=', level) + "]";
            int end = _src.IndexOf(close, _pos, StringComparison.Ordinal);
            if (end < 0) throw Error("unfinished long string or comment");
            string text = _src.Substring(_pos, end - _pos);
            foreach (char c in text)
            {
                if (c == '\n') _line++;
            }
            _pos = end + close.Length;
            return text;
        }
    }
}
