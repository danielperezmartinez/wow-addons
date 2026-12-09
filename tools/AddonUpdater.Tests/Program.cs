using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using AddonUpdater.Core;

internal static class Program
{
    private static int _failures;
    private static int _checks;

    private static int Main()
    {
        Run(nameof(LuaMultiline), LuaMultiline);
        Run(nameof(LuaOneLineAndEscapes), LuaOneLineAndEscapes);
        Run(nameof(LuaNumbersAndComments), LuaNumbersAndComments);
        Run(nameof(LuaErrors), LuaErrors);
        Run(nameof(JsonRoundTrip), JsonRoundTrip);
        Run(nameof(TocVersion), TocVersion);
        Run(nameof(NormalizeGamePath), NormalizeGamePath);
        Run(nameof(InstallAndReplace), InstallAndReplace);
        Run(nameof(RejectBadZips), RejectBadZips);
        Run(nameof(RestoreLeftoverBackup), RestoreLeftoverBackup);
        Run(nameof(ExportErrors), ExportErrors);

        try
        {
            Directory.Delete(TempRoot, true);
        }
        catch (IOException)
        {
        }

        Console.WriteLine(_failures == 0 ? $"OK: {_checks} comprobaciones" : $"FALLOS: {_failures} de {_checks}");
        return _failures == 0 ? 0 : 1;
    }

    // Shape written by the game: ["key"] = value, "-- [n]" after array items.
    private const string GameSample = @"
RaidStyleFramesErrors = {
[""format""] = 1,
[""addon""] = ""RaidStyleFrames"",
[""version""] = ""0.4.6"",
[""build""] = ""1.60.1 71037"",
[""errors""] = {
{
[""message""] = ""Interface/AddOns/RaidStyleFrames/RaidStyleFrames.lua:10: attempt to index a nil value"",
[""stack""] = ""[string \""@Interface/AddOns/RaidStyleFrames/RaidStyleFrames.lua\""]:10: in function <...>\n[C]: ?"",
[""first""] = 1764590000,
[""last""] = 1764590300,
[""count""] = 3,
[""combat""] = true,
}, -- [1]
{
[""message""] = ""second"",
[""count""] = 1,
[""combat""] = false,
}, -- [2]
},
}
RaidStyleFramesDB = {
[""scale""] = 1.25,
}
";

    private static void LuaMultiline()
    {
        var all = LuaReader.ReadAssignments(GameSample);
        Equal(2, all.Count, "two assignments");
        var log = (LuaTable)all[0].Value;
        Equal("RaidStyleFramesErrors", all[0].Key, "name");
        Equal(1.0, log.GetNumber("format"), "format");
        Equal("0.4.6", log.GetString("version"), "version");
        var errors = log.GetTable("errors").ArrayPart();
        Equal(2, errors.Count, "errors");
        var first = (LuaTable)errors[0];
        Equal(true, first.GetBool("combat"), "combat");
        Equal(3.0, first.GetNumber("count"), "count");
        True(first.GetString("stack").Contains("\"@Interface") && first.GetString("stack").Contains("\n[C]: ?"), "stack escapes");
        Equal(1.25, ((LuaTable)all[1].Value).GetNumber("scale"), "float");
    }

    private static void LuaOneLineAndEscapes()
    {
        string src = "XErrors = { format = 1, errors = { { message = 'it''s', stack = \"a\\\\b\\t\\226\\128\\166\" }; }, }";
        src = src.Replace("'it''s'", "'it\\'s'");
        var x = (LuaTable)LuaReader.ReadAssignments(src)[0].Value;
        var e = (LuaTable)x.GetTable("errors").ArrayPart()[0];
        Equal("it's", e.GetString("message"), "single quotes");
        Equal("a\\b\t\u2026", e.GetString("stack"), "escapes and utf-8 bytes");
        Equal("ñandú ok", LuaReader.ReadValue("\"ñandú ok\""), "raw utf-8");
        Equal("line1\nline2", LuaReader.ReadValue("[[\nline1\nline2]]"), "long string");
        Equal("a]]b", LuaReader.ReadValue("[==[a]]b]==]"), "long string level");
    }

    private static void LuaNumbersAndComments()
    {
        var t = (LuaTable)LuaReader.ReadValue("{ -- comment\n 1, -2.5, 0x1F, 1e-05, 3E+2, --[[ block ]] true, nil, [10] = \"ten\", [\"a b\"] = false, inf, -inf }");
        Equal(1.0, t.Get(1), "1");
        Equal(-2.5, t.Get(2), "-2.5");
        Equal(31.0, t.Get(3), "hex");
        Equal(1e-05, t.Get(4), "exp");
        Equal(300.0, t.Get(5), "exp+");
        Equal(true, t.Get(6), "bool");
        Equal(null, t.Get(7), "nil");
        Equal("ten", t.Get(10), "[10]");
        Equal(false, t.Get("a b"), "string key");
        Equal(double.PositiveInfinity, t.Get(8), "inf");
        Equal(double.NegativeInfinity, t.Get(9), "-inf");
        Equal(6, t.ArrayPart().Count, "array part stops at nil");
    }

    private static void LuaErrors()
    {
        Throws<LuaParseException>(() => LuaReader.ReadAssignments("X = { 1, 2"), "unfinished table");
        Throws<LuaParseException>(() => LuaReader.ReadAssignments("X = \"abc"), "unfinished string");
        Throws<LuaParseException>(() => LuaReader.ReadAssignments("X = os.exit()"), "no code");
        Throws<LuaParseException>(() => LuaReader.ReadAssignments("X = { a = b }"), "no variables");
        try
        {
            LuaReader.ReadAssignments("X = {\n1,\n2\n3 }");
            True(false, "missing comma throws");
        }
        catch (LuaParseException e)
        {
            Equal(4, e.Line, "error line");
        }
    }

    private static void JsonRoundTrip()
    {
        var v = FlatJson.Parse("{\"RaidStyleFrames\": \"0.4.6\", \"RosterReport\":\"0.2.1\"}\n");
        Equal("0.4.6", v["RaidStyleFrames"], "json value");
        Equal(2, v.Count, "json count");
        var back = FlatJson.Parse(FlatJson.Write(new Dictionary<string, string> { { "gamePath", "C:\\Games\\World of Warcraft\\_forever_ \"x\"" } }));
        Equal("C:\\Games\\World of Warcraft\\_forever_ \"x\"", back["gamePath"], "json escapes");
        Equal(0, FlatJson.Parse("{ }").Count, "empty");
        Throws<FormatException>(() => FlatJson.Parse("{\"a\": 1}"), "only strings");
    }

    private static void TocVersion()
    {
        Equal("0.2.1", Toc.ParseVersion("## Interface: 16001\r\n## Title: X\r\n## Version: 0.2.1\r\n\r\nX.lua\r\n"), "version crlf");
        Equal(null, Toc.ParseVersion("## Title: X\n"), "no version");
        string dir = NewTemp();
        File.WriteAllText(Path.Combine(dir, "Probe_Mainline.toc"), "## Version: 9\n");
        File.WriteAllText(Path.Combine(dir, "Probe_Camelot.toc"), "## Version: 1\n");
        Equal("1", Toc.ReadInstalledVersion(dir, "Probe"), "first toc alphabetically");
        File.WriteAllText(Path.Combine(dir, "Probe.toc"), "## Version: 2\n");
        Equal("2", Toc.ReadInstalledVersion(dir, "Probe"), "main toc wins");
        Equal(null, Toc.ReadInstalledVersion(Path.Combine(dir, "missing"), "Probe"), "not installed");
    }

    private static void NormalizeGamePath()
    {
        string wow = NewTemp();
        string forever = Path.Combine(wow, "_forever_");
        Directory.CreateDirectory(Path.Combine(forever, "WTF"));
        Equal(forever, GamePaths.Normalize(wow), "parent folder picks _forever_");
        Equal(forever, GamePaths.Normalize(forever + Path.DirectorySeparatorChar), "client folder");
        Equal(null, GamePaths.Normalize(NewTemp()), "empty folder");
        Equal(null, GamePaths.Normalize(""), "blank");
    }

    private static void InstallAndReplace()
    {
        string game = NewTemp();
        string addon = Path.Combine(GamePaths.AddOnsDir(game), "Demo");
        string zip = MakeZip(("Demo/", null), ("Demo/Demo.toc", "## Version: 1.0\n"), ("Demo/Demo.lua", "-- v1\n"));
        AddonInstaller.Install(zip, game, "Demo");
        Equal("1.0", Toc.ReadInstalledVersion(addon, "Demo"), "installed");

        File.WriteAllText(Path.Combine(addon, "Old.lua"), "stale");
        zip = MakeZip(("Demo/Demo.toc", "## Version: 1.1\n"), ("Demo/sub/Demo.lua", "-- v2\n"));
        AddonInstaller.Install(zip, game, "Demo");
        Equal("1.1", Toc.ReadInstalledVersion(addon, "Demo"), "updated");
        True(!File.Exists(Path.Combine(addon, "Old.lua")), "old files gone");
        True(File.Exists(Path.Combine(addon, "sub", "Demo.lua")), "subfolder");
        AddonInstaller.CleanStaging(game);
        True(!Directory.Exists(GamePaths.StagingDir(game)), "staging cleaned");
    }

    private static void RejectBadZips()
    {
        string game = NewTemp();
        string addon = Path.Combine(GamePaths.AddOnsDir(game), "Demo");
        AddonInstaller.Install(MakeZip(("Demo/Demo.toc", "## Version: 1.0\n")), game, "Demo");

        Throws<InvalidDataException>(() => AddonInstaller.Install(MakeZip(("Demo/Demo.toc", "x"), ("Other/x.lua", "x")), game, "Demo"), "other folder");
        Throws<InvalidDataException>(() => AddonInstaller.Install(MakeZip(("Demo/../../evil.txt", "x")), game, "Demo"), "dot dot");
        Throws<InvalidDataException>(() => AddonInstaller.Install(MakeZip(("Demo/", null)), game, "Demo"), "empty");
        Throws<InvalidDataException>(() => AddonInstaller.Install(MakeZip(("Demox/a.lua", "x")), game, "Demo"), "prefix");
        Throws<InvalidDataException>(() => AddonInstaller.Install(MakeZip(("../x.lua", "x")), game, ".."), "bad name");
        True(AddonInstaller.IsValidAddonName("RaidStyleFrames") && AddonInstaller.IsValidAddonName("My_Addon-2.x"), "valid names");
        True(!AddonInstaller.IsValidAddonName("..") && !AddonInstaller.IsValidAddonName("a/b") && !AddonInstaller.IsValidAddonName("a\\b") && !AddonInstaller.IsValidAddonName(""), "invalid names");
        Equal("1.0", Toc.ReadInstalledVersion(addon, "Demo"), "old version kept");
        True(!File.Exists(Path.Combine(game, "evil.txt")) && !File.Exists(Path.Combine(game, "Interface", "evil.txt")), "nothing escaped");
    }

    private static void RestoreLeftoverBackup()
    {
        string game = NewTemp();
        string backup = Path.Combine(GamePaths.StagingDir(game), "old");
        Directory.CreateDirectory(backup);
        File.WriteAllText(Path.Combine(backup, "Demo.toc"), "## Version: 0.9\n");
        AddonInstaller.CleanStaging(game);
        True(Directory.Exists(backup), "CleanStaging keeps a backup");
        Throws<InvalidDataException>(() => AddonInstaller.Install(MakeZip(("Bad/x.lua", "x")), game, "Demo"), "bad zip");
        Equal("0.9", Toc.ReadInstalledVersion(Path.Combine(GamePaths.AddOnsDir(game), "Demo"), "Demo"), "backup restored");
    }

    private static void ExportErrors()
    {
        string game = NewTemp();
        string sv = Path.Combine(GamePaths.AccountsDir(game), "TESTACCOUNT", "SavedVariables");
        Directory.CreateDirectory(sv);
        File.WriteAllText(Path.Combine(sv, "RaidStyleFrames.lua"), GameSample);
        File.WriteAllText(Path.Combine(sv, "RosterReport.lua"), "RosterReportDB = { [\"chars\"] = {} }\n");
        File.WriteAllText(Path.Combine(sv, "Broken.lua"), "BrokenErrors = { format = 1, errors = {\n");
        File.WriteAllText(Path.Combine(sv, "Other.lua.bak"), "OtherErrors = { format = 1, errors = {} }\n");
        File.WriteAllText(Path.Combine(sv, "Future.lua"), "FutureErrors = { format = 2, items = { \"TESTACCOUNT at " + game.Replace("\\", "\\\\") + "\" } }\n");
        Directory.CreateDirectory(Path.Combine(game, "Logs"));
        File.WriteAllText(Path.Combine(game, "Logs", "taint.log"), "12/9 10:00:00 Global variable X tainted by RaidStyleFrames\n");

        var r = ErrorExport.Build(game, true, new DateTime(2026, 12, 9, 10, 30, 0), TimeZoneInfo.Utc, "0.1.0");
        Equal(2, r.Logs, "logs (format 1 and unknown format)");
        Equal(2, r.Errors, "errors");
        Equal(1, r.Warnings.Count, "warning for the broken file");
        True(r.Text.Contains("== RaidStyleFrames · <CUENTA> =="), "section");
        True(r.Text.Contains("[1] 3 veces · primera 2025-12-01 11:53:20 · última 2025-12-01 11:58:20 · en combate: sí"), "first error line");
        True(r.Text.Contains("    [C]: ?"), "stack indented");
        True(r.Text.Contains("Formato desconocido (2)"), "unknown format dumped");
        True(r.Text.Contains("tainted by RaidStyleFrames"), "taint log");
        True(!r.Text.Contains("Other"), "skips .lua.bak");
        True(!r.Text.Contains("TESTACCOUNT"), "account name scrubbed");
        True(!r.Text.Contains(game), "game path scrubbed");
        True(r.Text.Contains("<JUEGO>"), "game placeholder");
        Equal("wow-addons-errores-20261209-1030.txt", ErrorExport.FileName(new DateTime(2026, 12, 9, 10, 30, 0)), "file name");

        var empty = ErrorExport.Build(NewTemp(), false, DateTime.Now, TimeZoneInfo.Utc, "0.1.0");
        Equal(0, empty.Logs, "no WTF");
        Equal(1, empty.Warnings.Count, "warning without WTF");
    }

    // --- helpers ---

    private static string MakeZip(params (string Name, string Content)[] entries)
    {
        string path = Path.Combine(NewTemp(), "a.zip");
        using (var zip = ZipFile.Open(path, ZipArchiveMode.Create))
        {
            foreach (var (name, content) in entries)
            {
                var entry = zip.CreateEntry(name);
                if (content == null) continue;
                using (var w = new StreamWriter(entry.Open(), new UTF8Encoding(false))) w.Write(content);
            }
        }
        return path;
    }

    private static readonly string TempRoot = Path.Combine(Path.GetTempPath(), "AddonUpdater.Tests-" + Guid.NewGuid().ToString("N"));

    private static string NewTemp()
    {
        string dir = Path.Combine(TempRoot, Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(dir);
        return dir;
    }

    private static void Run(string name, Action test)
    {
        try
        {
            test();
        }
        catch (Exception e)
        {
            _failures++;
            Console.WriteLine($"FALLO {name}: excepción {e}");
        }
    }

    private static void True(bool condition, string what)
    {
        _checks++;
        if (condition) return;
        _failures++;
        Console.WriteLine($"FALLO: {what}");
    }

    private static void Equal(object expected, object actual, string what)
    {
        _checks++;
        if (Equals(expected, actual)) return;
        _failures++;
        Console.WriteLine($"FALLO: {what}: esperado <{expected}>, obtenido <{actual}>");
    }

    private static void Throws<T>(Action action, string what) where T : Exception
    {
        _checks++;
        try
        {
            action();
        }
        catch (T)
        {
            return;
        }
        catch (Exception e)
        {
            _failures++;
            Console.WriteLine($"FALLO: {what}: excepción {e.GetType().Name} en vez de {typeof(T).Name}");
            return;
        }
        _failures++;
        Console.WriteLine($"FALLO: {what}: no lanzó {typeof(T).Name}");
    }
}
