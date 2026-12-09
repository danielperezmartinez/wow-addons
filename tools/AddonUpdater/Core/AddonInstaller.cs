using System;
using System.IO;
using System.IO.Compression;

namespace AddonUpdater.Core
{
    /// <summary>
    /// Installs one addon from its release .zip into Interface\AddOns. The zip must
    /// hold exactly one top folder named like the addon. The old folder is kept as a
    /// backup until the new one is in place, and restored if anything fails.
    /// </summary>
    public static class AddonInstaller
    {
        /// <summary>
        /// Addon names come from versions.json and become folder names: only letters,
        /// digits, '_', '-' and '.', and never "." or "..".
        /// </summary>
        public static bool IsValidAddonName(string name)
        {
            if (string.IsNullOrEmpty(name) || name.Length > 64 || name.Trim('.').Length == 0) return false;
            foreach (char c in name)
            {
                bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.';
                if (!ok) return false;
            }
            return true;
        }

        /// <summary>Throws InvalidDataException if the zip is not a clean "&lt;Addon&gt;/..." archive.</summary>
        public static void Validate(ZipArchive zip, string addonName)
        {
            string prefix = addonName + "/";
            int files = 0;
            foreach (ZipArchiveEntry entry in zip.Entries)
            {
                string name = entry.FullName.Replace('\\', '/');
                if (name.StartsWith("/") || name.IndexOf(':') >= 0)
                {
                    throw new InvalidDataException($"ruta absoluta en el .zip: {name}");
                }
                foreach (string part in name.Split('/'))
                {
                    if (part == "..") throw new InvalidDataException($"ruta con '..' en el .zip: {name}");
                }
                if (!name.StartsWith(prefix, StringComparison.Ordinal))
                {
                    throw new InvalidDataException($"el .zip trae algo fuera de {prefix}: {name}");
                }
                if (!name.EndsWith("/")) files++;
            }
            if (files == 0) throw new InvalidDataException("el .zip está vacío");
        }

        /// <summary>Installs or replaces the addon. The game must be closed.</summary>
        public static void Install(string zipPath, string gameDir, string addonName)
        {
            if (!IsValidAddonName(addonName)) throw new InvalidDataException($"nombre de addon no válido: {addonName}");
            string addOns = GamePaths.AddOnsDir(gameDir);
            string staging = GamePaths.StagingDir(gameDir);
            string fresh = Path.Combine(staging, "new");
            string backup = Path.Combine(staging, "old");
            string target = Path.Combine(addOns, addonName);

            // A backup left by an interrupted run is the only copy of the addon: restore it.
            if (Directory.Exists(backup))
            {
                if (Directory.Exists(target))
                {
                    DeleteDir(backup);
                }
                else
                {
                    Directory.CreateDirectory(addOns);
                    Directory.Move(backup, target);
                }
            }
            DeleteDir(fresh);
            Directory.CreateDirectory(fresh);

            try
            {
                using (ZipArchive zip = ZipFile.OpenRead(zipPath))
                {
                    Validate(zip, addonName);
                    Extract(zip, fresh);
                }

                string extracted = Path.Combine(fresh, addonName);
                if (!Directory.Exists(extracted)) throw new InvalidDataException($"el .zip no trae la carpeta {addonName}");

                Directory.CreateDirectory(addOns);
                bool hadOld = Directory.Exists(target);
                if (hadOld) Directory.Move(target, backup);
                try
                {
                    Directory.Move(extracted, target);
                }
                catch
                {
                    if (hadOld && !Directory.Exists(target)) Directory.Move(backup, target);
                    throw;
                }
            }
            finally
            {
                DeleteDir(fresh);
                // Never drop the backup unless an addon folder is in place.
                if (Directory.Exists(target)) DeleteDir(backup);
            }
        }

        /// <summary>Removes the work folder after the last install, unless it still holds a backup.</summary>
        public static void CleanStaging(string gameDir)
        {
            string staging = GamePaths.StagingDir(gameDir);
            try
            {
                if (Directory.Exists(Path.Combine(staging, "old"))) return;
                if (Directory.Exists(staging)) Directory.Delete(staging, true);
            }
            catch (IOException)
            {
            }
            catch (UnauthorizedAccessException)
            {
            }
        }

        private static void Extract(ZipArchive zip, string destination)
        {
            string root = Path.GetFullPath(destination);
            foreach (ZipArchiveEntry entry in zip.Entries)
            {
                string relative = entry.FullName.Replace('\\', '/');
                string path = Path.GetFullPath(Path.Combine(root, relative.Replace('/', Path.DirectorySeparatorChar)));
                if (!path.StartsWith(root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                {
                    throw new InvalidDataException($"ruta fuera de destino en el .zip: {relative}");
                }
                if (relative.EndsWith("/"))
                {
                    Directory.CreateDirectory(path);
                    continue;
                }
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                entry.ExtractToFile(path, true);
            }
        }

        private static void DeleteDir(string dir)
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, true);
        }
    }
}
