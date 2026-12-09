using System;
using System.IO;
using System.Linq;

namespace AddonUpdater.Core
{
    /// <summary>Reads the version of an installed addon from its .toc file.</summary>
    public static class Toc
    {
        /// <summary>
        /// The .toc that names the addon: "&lt;Addon&gt;.toc" if it exists, otherwise the
        /// first .toc in the folder (alphabetical). Same rule as versions.json in ci.yml.
        /// </summary>
        public static string FindTocFile(string addonDir, string addonName)
        {
            if (!Directory.Exists(addonDir)) return null;
            string main = Path.Combine(addonDir, addonName + ".toc");
            if (File.Exists(main)) return main;
            return Directory.GetFiles(addonDir, "*.toc")
                .OrderBy(f => Path.GetFileName(f), StringComparer.Ordinal)
                .FirstOrDefault();
        }

        /// <summary>The "## Version:" value, or null if the addon is not installed or has none.</summary>
        public static string ReadInstalledVersion(string addonDir, string addonName)
        {
            string toc = FindTocFile(addonDir, addonName);
            return toc == null ? null : ParseVersion(File.ReadAllText(toc));
        }

        public static string ParseVersion(string tocText)
        {
            foreach (string raw in tocText.Split('\n'))
            {
                string line = raw.Trim();
                if (!line.StartsWith("##")) continue;
                string body = line.Substring(2).TrimStart();
                int colon = body.IndexOf(':');
                if (colon < 0) continue;
                if (string.Equals(body.Substring(0, colon).Trim(), "Version", StringComparison.OrdinalIgnoreCase))
                {
                    string version = body.Substring(colon + 1).Trim();
                    return version.Length > 0 ? version : null;
                }
            }
            return null;
        }
    }
}
