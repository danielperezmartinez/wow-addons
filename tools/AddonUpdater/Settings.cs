using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using AddonUpdater.Core;

namespace AddonUpdater
{
    /// <summary>User settings in %APPDATA%\wow-addons\AddonUpdater.json.</summary>
    internal sealed class Settings
    {
        private const string GamePathKey = "gamePath";

        public string GamePath { get; set; }

        private static string FilePath => Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "wow-addons", "AddonUpdater.json");

        public static Settings Load()
        {
            var settings = new Settings();
            try
            {
                if (File.Exists(FilePath))
                {
                    Dictionary<string, string> values = FlatJson.Parse(File.ReadAllText(FilePath, Encoding.UTF8));
                    string path;
                    if (values.TryGetValue(GamePathKey, out path)) settings.GamePath = path;
                }
            }
            catch (Exception e) when (e is IOException || e is FormatException || e is UnauthorizedAccessException)
            {
                // A broken settings file just means "not configured yet".
            }
            return settings;
        }

        public void Save()
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
            var values = new Dictionary<string, string> { { GamePathKey, GamePath ?? string.Empty } };
            File.WriteAllText(FilePath, FlatJson.Write(values), new UTF8Encoding(false));
        }
    }
}
