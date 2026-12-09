using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

namespace AddonUpdater.Core
{
    /// <summary>
    /// Reads and writes flat JSON objects whose values are strings, e.g.
    /// {"RaidStyleFrames": "0.4.6"}. That is all versions.json and the settings
    /// file need, and .NET Framework has no JSON reader without extra references.
    /// </summary>
    public static class FlatJson
    {
        public static Dictionary<string, string> Parse(string json)
        {
            var result = new Dictionary<string, string>(StringComparer.Ordinal);
            int pos = 0;
            SkipSpace(json, ref pos);
            Expect(json, ref pos, '{');
            SkipSpace(json, ref pos);
            if (Peek(json, pos) == '}')
            {
                pos++;
                return EndOfInput(json, pos, result);
            }

            while (true)
            {
                SkipSpace(json, ref pos);
                string key = ReadString(json, ref pos);
                SkipSpace(json, ref pos);
                Expect(json, ref pos, ':');
                SkipSpace(json, ref pos);
                result[key] = ReadString(json, ref pos);
                SkipSpace(json, ref pos);
                char c = Peek(json, pos);
                pos++;
                if (c == '}') return EndOfInput(json, pos, result);
                if (c != ',') throw new FormatException($"JSON: expected ',' or '}}' at {pos - 1}");
            }
        }

        public static string Write(IEnumerable<KeyValuePair<string, string>> values)
        {
            var sb = new StringBuilder("{\n");
            bool first = true;
            foreach (var kv in values)
            {
                if (!first) sb.Append(",\n");
                first = false;
                sb.Append("  ").Append(Quote(kv.Key)).Append(": ").Append(Quote(kv.Value));
            }
            return sb.Append("\n}\n").ToString();
        }

        private static Dictionary<string, string> EndOfInput(string json, int pos, Dictionary<string, string> result)
        {
            SkipSpace(json, ref pos);
            if (pos < json.Length) throw new FormatException($"JSON: unexpected text at {pos}");
            return result;
        }

        private static char Peek(string s, int pos) => pos < s.Length ? s[pos] : '\0';

        private static void SkipSpace(string s, ref int pos)
        {
            while (pos < s.Length && (s[pos] == ' ' || s[pos] == '\t' || s[pos] == '\r' || s[pos] == '\n' || s[pos] == '﻿'))
            {
                pos++;
            }
        }

        private static void Expect(string s, ref int pos, char c)
        {
            if (Peek(s, pos) != c) throw new FormatException($"JSON: expected '{c}' at {pos}");
            pos++;
        }

        private static string ReadString(string s, ref int pos)
        {
            Expect(s, ref pos, '"');
            var sb = new StringBuilder();
            while (true)
            {
                if (pos >= s.Length) throw new FormatException("JSON: unfinished string");
                char c = s[pos++];
                if (c == '"') return sb.ToString();
                if (c != '\\')
                {
                    sb.Append(c);
                    continue;
                }
                if (pos >= s.Length) throw new FormatException("JSON: unfinished string");
                char e = s[pos++];
                switch (e)
                {
                    case '"': sb.Append('"'); break;
                    case '\\': sb.Append('\\'); break;
                    case '/': sb.Append('/'); break;
                    case 'b': sb.Append('\b'); break;
                    case 'f': sb.Append('\f'); break;
                    case 'n': sb.Append('\n'); break;
                    case 'r': sb.Append('\r'); break;
                    case 't': sb.Append('\t'); break;
                    case 'u':
                        if (pos + 4 > s.Length) throw new FormatException("JSON: bad \\u escape");
                        sb.Append((char)int.Parse(s.Substring(pos, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture));
                        pos += 4;
                        break;
                    default:
                        throw new FormatException($"JSON: bad escape at {pos - 1}");
                }
            }
        }

        private static string Quote(string value)
        {
            var sb = new StringBuilder("\"");
            foreach (char c in value ?? string.Empty)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 0x20) sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                        else sb.Append(c);
                        break;
                }
            }
            return sb.Append('"').ToString();
        }
    }
}
