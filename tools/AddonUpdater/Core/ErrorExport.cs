using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace AddonUpdater.Core
{
    public sealed class ErrorExportResult
    {
        public string Text { get; set; }
        public int Logs { get; set; }
        public int Errors { get; set; }
        public List<string> Warnings { get; } = new List<string>();
    }

    /// <summary>
    /// Builds a plain-text report of the "&lt;Addon&gt;Errors" SavedVariables (format 1 of
    /// docs/Tareas/Registro de errores en los addons.md) found under WTF\Account.
    /// Account folder names and the game path are replaced by placeholders.
    /// </summary>
    public static class ErrorExport
    {
        public const string Suffix = "Errors";
        private const int TaintTailBytes = 256 * 1024;

        public static string FileName(DateTime now) =>
            "wow-addons-errores-" + now.ToString("yyyyMMdd-HHmm", CultureInfo.InvariantCulture) + ".txt";

        public static ErrorExportResult Build(string gameDir, bool includeTaintLog, DateTime now, TimeZoneInfo zone, string appVersion)
        {
            var result = new ErrorExportResult();
            var body = new StringBuilder();
            var scrub = new List<KeyValuePair<string, string>>();
            if (!string.IsNullOrEmpty(gameDir)) scrub.Add(new KeyValuePair<string, string>(gameDir.TrimEnd('\\', '/'), "<JUEGO>"));

            string accountsDir = GamePaths.AccountsDir(gameDir);
            string[] accounts = Directory.Exists(accountsDir)
                ? Directory.GetDirectories(accountsDir)
                    .Where(d => Directory.Exists(Path.Combine(d, "SavedVariables")))
                    .OrderBy(d => d, StringComparer.OrdinalIgnoreCase)
                    .ToArray()
                : new string[0];

            if (accounts.Length == 0)
            {
                result.Warnings.Add("No hay carpetas WTF\\Account\\<CUENTA>\\SavedVariables: ¿has entrado al juego con esta ruta?");
            }

            for (int i = 0; i < accounts.Length; i++)
            {
                string accountName = Path.GetFileName(accounts[i]);
                string label = accounts.Length == 1 ? "<CUENTA>" : $"<CUENTA{i + 1}>";
                if (accountName.Length >= 3) scrub.Add(new KeyValuePair<string, string>(accountName, label));

                string svDir = Path.Combine(accounts[i], "SavedVariables");
                foreach (string file in Directory.GetFiles(svDir, "*.lua").OrderBy(f => f, StringComparer.OrdinalIgnoreCase))
                {
                    if (!string.Equals(Path.GetExtension(file), ".lua", StringComparison.OrdinalIgnoreCase)) continue;
                    string addon = Path.GetFileNameWithoutExtension(file);
                    string variable = addon + Suffix;

                    string text = ReadShared(file);
                    if (text.IndexOf(variable, StringComparison.Ordinal) < 0) continue;

                    object value;
                    try
                    {
                        value = LuaReader.ReadAssignments(text)
                            .Where(a => a.Key == variable)
                            .Select(a => a.Value)
                            .LastOrDefault();
                    }
                    catch (LuaParseException e)
                    {
                        result.Warnings.Add($"No se pudo leer {addon}.lua de {label}: {e.Message}");
                        continue;
                    }

                    if (!(value is LuaTable log)) continue;
                    result.Logs++;
                    result.Errors += AppendLog(body, addon, label, log, zone);
                }
            }

            if (includeTaintLog) AppendTaintLog(body, gameDir, result);

            var header = new StringBuilder();
            header.AppendLine("wow-addons · registro de errores");
            header.AppendLine($"Generado: {now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture)} · AddonUpdater {appVersion}");
            header.AppendLine($"Registros: {result.Logs} · Errores distintos: {result.Errors}");
            foreach (string w in result.Warnings) header.AppendLine("Aviso: " + w);
            header.AppendLine();

            result.Text = Scrub(header.ToString() + body.ToString(), scrub);
            for (int i = 0; i < result.Warnings.Count; i++) result.Warnings[i] = Scrub(result.Warnings[i], scrub);
            return result;
        }

        /// <summary>Appends one addon log and returns how many errors it holds.</summary>
        public static int AppendLog(StringBuilder sb, string addon, string account, LuaTable log, TimeZoneInfo zone)
        {
            sb.AppendLine($"== {addon} · {account} ==");
            double? format = log.GetNumber("format");
            LuaTable errors = log.GetTable("errors");

            if (format != 1 || errors == null)
            {
                sb.AppendLine($"Formato desconocido ({(format.HasValue ? Num(format.Value) : "sin 'format'")}); contenido tal cual:");
                Dump(sb, log, 1);
                sb.AppendLine();
                return 0;
            }

            List<object> list = errors.ArrayPart();
            sb.AppendLine($"Versión {log.GetString("version") ?? "?"} · build {log.GetString("build") ?? "?"} · formato 1 · {list.Count} errores distintos");
            sb.AppendLine();

            int n = 0;
            foreach (object item in list)
            {
                n++;
                if (!(item is LuaTable e))
                {
                    sb.AppendLine($"[{n}] (entrada no válida)");
                    continue;
                }
                bool? combat = e.GetBool("combat");
                sb.AppendLine($"[{n}] {Num(e.GetNumber("count") ?? 1)} veces · primera {Time(e.GetNumber("first"), zone)} · última {Time(e.GetNumber("last"), zone)} · en combate: {(combat == true ? "sí" : combat == false ? "no" : "?")}");
                sb.AppendLine("Mensaje:");
                Indent(sb, e.GetString("message") ?? "(sin mensaje)");
                string stack = e.GetString("stack");
                if (!string.IsNullOrEmpty(stack))
                {
                    sb.AppendLine("Traza:");
                    Indent(sb, stack);
                }
                sb.AppendLine();
            }
            if (list.Count == 0) sb.AppendLine("(sin errores)").AppendLine();
            return list.Count;
        }

        public static string Time(double? seconds, TimeZoneInfo zone)
        {
            if (!seconds.HasValue || double.IsNaN(seconds.Value) || double.IsInfinity(seconds.Value)) return "?";
            try
            {
                DateTimeOffset utc = DateTimeOffset.FromUnixTimeSeconds((long)seconds.Value);
                return TimeZoneInfo.ConvertTime(utc, zone).ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture);
            }
            catch (ArgumentOutOfRangeException)
            {
                return Num(seconds.Value);
            }
        }

        public static string Scrub(string text, IEnumerable<KeyValuePair<string, string>> replacements)
        {
            // Longest first, so the game path is replaced before an account name inside it.
            foreach (var r in replacements.OrderByDescending(r => r.Key.Length))
            {
                text = ReplaceIgnoreCase(text, r.Key, r.Value);
                text = ReplaceIgnoreCase(text, r.Key.Replace('\\', '/'), r.Value);
            }
            return text;
        }

        private static string ReplaceIgnoreCase(string text, string find, string replacement)
        {
            if (string.IsNullOrEmpty(find)) return text;
            var sb = new StringBuilder();
            int start = 0;
            while (true)
            {
                int i = text.IndexOf(find, start, StringComparison.OrdinalIgnoreCase);
                if (i < 0) break;
                sb.Append(text, start, i - start).Append(replacement);
                start = i + find.Length;
            }
            return sb.Append(text, start, text.Length - start).ToString();
        }

        private static void AppendTaintLog(StringBuilder sb, string gameDir, ErrorExportResult result)
        {
            string path = GamePaths.TaintLog(gameDir);
            if (!File.Exists(path))
            {
                result.Warnings.Add("No hay Logs\\taint.log (se activa en el juego con /console taintLog 1).");
                return;
            }

            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                long skip = Math.Max(0, stream.Length - TaintTailBytes);
                stream.Seek(skip, SeekOrigin.Begin);
                using (var reader = new StreamReader(stream, Encoding.UTF8))
                {
                    sb.AppendLine(skip > 0 ? $"== taint.log (últimos {TaintTailBytes / 1024} KB) ==" : "== taint.log ==");
                    sb.AppendLine(reader.ReadToEnd().Replace("\r\n", "\n").Replace("\n", Environment.NewLine));
                }
            }
        }

        private static string ReadShared(string path)
        {
            using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (var reader = new StreamReader(stream, Encoding.UTF8))
            {
                return reader.ReadToEnd();
            }
        }

        private static void Indent(StringBuilder sb, string text)
        {
            foreach (string line in text.Replace("\r\n", "\n").Split('\n'))
            {
                sb.Append("    ").AppendLine(line);
            }
        }

        private static string Num(double d) => d.ToString("0.###", CultureInfo.InvariantCulture);

        private static void Dump(StringBuilder sb, LuaTable table, int depth)
        {
            if (depth > 6)
            {
                sb.Append(' ', depth * 2).AppendLine("…");
                return;
            }
            foreach (object key in table.Keys)
            {
                object value = table.Get(key);
                string k = key is double d ? $"[{Num(d)}]" : key.ToString();
                if (value is LuaTable child)
                {
                    sb.Append(' ', depth * 2).Append(k).AppendLine(" = {");
                    Dump(sb, child, depth + 1);
                    sb.Append(' ', depth * 2).AppendLine("}");
                }
                else
                {
                    string v = value == null ? "nil"
                        : value is string s ? "\"" + s.Replace("\n", "\\n") + "\""
                        : value is bool b ? (b ? "true" : "false")
                        : Num((double)value);
                    sb.Append(' ', depth * 2).Append(k).Append(" = ").AppendLine(v);
                }
            }
        }
    }
}
