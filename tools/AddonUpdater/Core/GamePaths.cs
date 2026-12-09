using System;
using System.IO;

namespace AddonUpdater.Core
{
    /// <summary>Paths inside a game client folder such as "World of Warcraft\_forever_".</summary>
    public static class GamePaths
    {
        public const string ForeverFolder = "_forever_";

        /// <summary>Default locations tried when there is no saved setting.</summary>
        public static readonly string[] DefaultCandidates =
        {
            @"C:\Program Files (x86)\World of Warcraft\_forever_",
            @"C:\Program Files\World of Warcraft\_forever_",
        };

        public static string AddOnsDir(string gameDir) => Path.Combine(gameDir, "Interface", "AddOns");

        public static string AccountsDir(string gameDir) => Path.Combine(gameDir, "WTF", "Account");

        public static string TaintLog(string gameDir) => Path.Combine(gameDir, "Logs", "taint.log");

        /// <summary>
        /// Work folder for downloads and swaps. It sits next to AddOns (same drive, so
        /// folders can be moved) but outside it, so the game never loads it.
        /// </summary>
        public static string StagingDir(string gameDir) => Path.Combine(gameDir, "Interface", "AddonUpdater.tmp");

        /// <summary>A folder looks like a game client if it has Interface, WTF or a Wow*.exe.</summary>
        public static bool LooksLikeClient(string dir)
        {
            if (string.IsNullOrWhiteSpace(dir) || !Directory.Exists(dir)) return false;
            return Directory.Exists(Path.Combine(dir, "Interface"))
                || Directory.Exists(Path.Combine(dir, "WTF"))
                || Directory.GetFiles(dir, "Wow*.exe").Length > 0;
        }

        /// <summary>
        /// Accepts the client folder itself or the "World of Warcraft" folder above it
        /// (then it picks "_forever_"). Returns null if neither looks like a client.
        /// </summary>
        public static string Normalize(string chosen)
        {
            if (string.IsNullOrWhiteSpace(chosen)) return null;
            string dir = chosen.Trim().TrimEnd('\\', '/');
            if (dir.Length == 0 || !Directory.Exists(dir)) return null;

            string forever = Path.Combine(dir, ForeverFolder);
            if (!string.Equals(Path.GetFileName(dir), ForeverFolder, StringComparison.OrdinalIgnoreCase)
                && LooksLikeClient(forever))
            {
                return forever;
            }
            return LooksLikeClient(dir) ? dir : null;
        }

        public static string FindDefault()
        {
            foreach (string candidate in DefaultCandidates)
            {
                if (LooksLikeClient(candidate)) return candidate;
            }
            return null;
        }
    }
}
