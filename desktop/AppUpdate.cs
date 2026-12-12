// Full updates are prepared on the installation volume. The entry executable is atomically
// replaced last so the desktop shortcut can always start recovery after an interrupted swap.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;

namespace PhantomGladiator
{
    static class AppSwap
    {
        const string Exe = "PhantomGladiator.exe";
        const string Prefix = ".pg-app-update-";
        const string LegacyPrefix = ".pg-app-swap-";
        const string LegacyComplete = "PhantomGladiatorAppSwapV1";
        const string Absent = "-";
        static readonly StringComparer Names = StringComparer.OrdinalIgnoreCase;

        sealed class Entry
        {
            public string Name, Before, After;
        }

        static FileAttributes? Attributes(string path)
        {
            try
            {
                var attributes = File.GetAttributes(path);
                if ((attributes & FileAttributes.ReparsePoint) != 0)
                    throw new IOException("更新遇到链接，已保留：" + path);
                return attributes;
            }
            catch (FileNotFoundException) { return null; }
            catch (DirectoryNotFoundException) { return null; }
        }

        static bool DirectoryKind(FileAttributes? value)
        { return value.HasValue && (value.Value & FileAttributes.Directory) != 0; }

        static string Hex(byte[] bytes)
        { return BitConverter.ToString(bytes).Replace("-", "").ToLowerInvariant(); }

        // Include entry types, names, empty directories and file contents. Never follow a junction.
        static string Signature(string path)
        {
            var attributes = Attributes(path);
            if (!attributes.HasValue) return Absent;
            using (var sha = SHA256.Create())
            {
                if (!DirectoryKind(attributes))
                    using (var file = File.OpenRead(path)) return "F" + Hex(sha.ComputeHash(file));
                using (var data = new MemoryStream())
                {
                    using (var writer = new BinaryWriter(data, Encoding.UTF8, true))
                        foreach (var child in Directory.GetFileSystemEntries(path).OrderBy(p => p, StringComparer.Ordinal))
                        {
                            writer.Write(Path.GetFileName(child));
                            writer.Write(Signature(child));
                        }
                    data.Position = 0;
                    return "D" + Hex(sha.ComputeHash(data));
                }
            }
        }

        static void Copy(string source, string target)
        {
            if (!DirectoryKind(Attributes(source))) { File.Copy(source, target); return; }
            Directory.CreateDirectory(target);
            foreach (var child in Directory.GetFileSystemEntries(source))
                Copy(child, Path.Combine(target, Path.GetFileName(child)));
        }

        static void Move(string source, string target)
        {
            if (DirectoryKind(Attributes(source))) Directory.Move(source, target);
            else File.Move(source, target);
        }

        static void Remove(string path)
        {
            var attributes = Attributes(path);
            if (DirectoryKind(attributes))
            {
                foreach (var child in Directory.GetFileSystemEntries(path)) Remove(child);
                Directory.Delete(path);
            }
            else if (attributes.HasValue) File.Delete(path);
        }

        static bool Owned(string install, string work)
        {
            try
            {
                var attributes = File.GetAttributes(work);
                if ((attributes & FileAttributes.ReparsePoint) != 0) return false;
                var marker = Path.Combine(work, "owner");
                var info = new FileInfo(marker);
                return info.Exists && (info.Attributes & FileAttributes.ReparsePoint) == 0 && info.Length <= 32768
                    && String.Equals(File.ReadAllText(marker), Owner(install, work), StringComparison.OrdinalIgnoreCase);
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        static bool SafeName(string name)
        {
            return name.Length > 0 && name != "." && name != ".." && name == Path.GetFileName(name)
                && name.IndexOfAny(Path.GetInvalidFileNameChars()) < 0 && !name.EndsWith(".") && !name.EndsWith(" ")
                && !name.StartsWith(Prefix, StringComparison.OrdinalIgnoreCase)
                && !name.StartsWith(LegacyPrefix, StringComparison.OrdinalIgnoreCase)
                && !name.StartsWith(".pg-app-retired-", StringComparison.OrdinalIgnoreCase);
        }

        static bool ValidSignature(string value)
        {
            return value == Absent || value.Length == 65 && (value[0] == 'D' || value[0] == 'F')
                && value.Skip(1).All(c => "0123456789abcdef".IndexOf(c) >= 0);
        }

        static string Owner(string install, string work)
        { return "PhantomGladiatorAppSwapV2\n" + Path.GetFullPath(install) + "\n" + Path.GetFileName(work); }

        static void Publish(string path, string value)
        {
            var bytes = Encoding.UTF8.GetBytes(value);
            var temp = path + ".tmp";
            // A crash during a previous attempt may have left the unpublished marker here.
            Attributes(temp);
            using (var file = new FileStream(temp, FileMode.Create, FileAccess.Write, FileShare.None))
            { file.Write(bytes, 0, bytes.Length); file.Flush(true); }
            File.Move(temp, path);
        }

        static List<Entry> ReadPlan(string work)
        {
            var plan = Path.Combine(work, "plan");
            if (DirectoryKind(Attributes(plan)) || new FileInfo(plan).Length > 1024 * 1024)
                throw new IOException("更新记录无法核验：" + work);
            var names = new HashSet<string>(Names);
            var entries = new List<Entry>();
            foreach (var line in File.ReadAllLines(plan, Encoding.UTF8))
            {
                var fields = line.Split('\t');
                if (fields.Length != 3 || !SafeName(fields[0]) || !names.Add(fields[0])
                    || !ValidSignature(fields[1]) || !ValidSignature(fields[2]) || fields[2] == Absent)
                    throw new IOException("更新记录无法核验：" + work);
                entries.Add(new Entry { Name = fields[0], Before = fields[1], After = fields[2] });
            }
            if (entries.Count == 0 || !Names.Equals(entries[entries.Count - 1].Name, Exe)
                || entries[entries.Count - 1].Before[0] != 'F' || entries[entries.Count - 1].After[0] != 'F')
                throw new IOException("更新记录缺少启动文件：" + work);
            return entries;
        }

        static void CleanFinished(string work, List<Entry> entries)
        {
            // Leave unexplained contents (including a modified backup) for the user to recover.
            try
            {
                foreach (var folder in new[] { "before", "next" })
                {
                    var dir = Path.Combine(work, folder);
                    if (!DirectoryKind(Attributes(dir))) continue;
                    foreach (var entry in entries)
                    {
                        var path = Path.Combine(dir, entry.Name);
                        var actual = Signature(path);
                        if (actual != Absent && actual == (folder == "before" ? entry.Before : entry.After)) Remove(path);
                    }
                    if (Directory.GetFileSystemEntries(dir).Length != 0) return;
                    Directory.Delete(dir);
                }
                // Move the whole retired transaction out of the active namespace before removing
                // its metadata; another interruption must never turn a completed swap into a rollback.
                var retired = Path.Combine(Path.GetDirectoryName(work), ".pg-app-retired-" + Path.GetFileName(work).Substring(Prefix.Length));
                Directory.Move(work, retired);
                CleanMetadata(retired);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        static void CleanMetadata(string retired)
        {
            foreach (var name in new[] { "plan", "done", "done.tmp", "owner" })
            {
                var file = Path.Combine(retired, name);
                if (Attributes(file).HasValue && !DirectoryKind(Attributes(file))) File.Delete(file);
            }
            if (Directory.GetFileSystemEntries(retired).Length == 0) Directory.Delete(retired);
        }

        static void Rollback(string install, string work, List<Entry> entries)
        {
            for (int i = entries.Count - 1; i >= 0; --i)
            {
                var entry = entries[i];
                var target = Path.Combine(install, entry.Name);
                var saved = Path.Combine(work, "before", entry.Name);
                var next = Path.Combine(work, "next", entry.Name);
                var active = Signature(target);
                var old = Signature(saved);
                if (active == entry.Before) continue;
                if (old != entry.Before || (active != Absent && active != entry.After))
                    throw new IOException("更新恢复遇到其它改动，文件已保留：" + work);
                if (active != Absent && Signature(next) != Absent)
                    throw new IOException("安装目录在更新过程中被修改，文件已保留：" + work);
                if (active != Absent && active[0] == 'F' && old != Absent && old[0] == 'F')
                    File.Replace(saved, target, null);
                else
                {
                    if (active != Absent)
                    {
                        Move(target, next);
                        if (Signature(next) != entry.After)
                        {
                            Move(next, target);
                            throw new IOException("恢复期间文件发生变化，原位保留：" + target);
                        }
                    }
                    if (old != Absent) Move(saved, target);
                }
            }
            Publish(Path.Combine(work, "done"), "rollback");
            CleanFinished(work, entries);
        }

        // The optional progress callback is also used to stop the real updater at precise
        // durable boundaries in the Windows restart tests.
        public static void Apply(string from, string to) { ApplyWithProgress(from, to, null); }

        internal static void ApplyWithProgress(string from, string to, Action<string> progress)
        {
            to = Path.GetFullPath(to);
            Cleanup(to);
            var work = Path.Combine(to, Prefix + Guid.NewGuid().ToString("N"));
            var next = Path.Combine(work, "next");
            var before = Path.Combine(work, "before");
            Directory.CreateDirectory(work);
            var entries = new List<Entry>();
            bool armed = false;
            try
            {
                Publish(Path.Combine(work, "owner"), Owner(to, work));
                Directory.CreateDirectory(next);
                Directory.CreateDirectory(before);
                if (!DirectoryKind(Attributes(from))) throw new IOException("找不到已解压的更新包。");
                foreach (var source in Directory.GetFileSystemEntries(from)
                    .OrderBy(p => Names.Equals(Path.GetFileName(p), Exe)).ThenBy(p => p, StringComparer.Ordinal))
                {
                    var name = Path.GetFileName(source);
                    if (!SafeName(name)) throw new IOException("更新包包含未知入口：" + name);
                    var staged = Path.Combine(next, name);
                    Copy(source, staged);
                    var signature = Signature(staged);
                    if (signature != Signature(source)) throw new IOException("更新文件校验失败：" + name);
                    entries.Add(new Entry { Name = name, Before = Signature(Path.Combine(to, name)), After = signature });
                }
                if (entries.Count == 0 || !Names.Equals(entries[entries.Count - 1].Name, Exe)
                    || entries[entries.Count - 1].Before[0] != 'F' || entries[entries.Count - 1].After[0] != 'F')
                    throw new IOException("更新缺少可替换的启动文件。");
                Publish(Path.Combine(work, "plan"), String.Join("\n", entries.Select(e => e.Name + "\t" + e.Before + "\t" + e.After)));
                armed = true;
                if (progress != null) progress("prepared");
                foreach (var entry in entries)
                {
                    var target = Path.Combine(to, entry.Name);
                    var saved = Path.Combine(before, entry.Name);
                    var staged = Path.Combine(next, entry.Name);
                    if (Signature(target) != entry.Before) throw new IOException("更新期间文件发生变化：" + target);
                    if (entry.Before == entry.After) continue;
                    if (entry.Before[0] == 'F' && entry.After[0] == 'F')
                        File.Replace(staged, target, saved);
                    else
                    {
                        if (entry.Before != Absent)
                        {
                            Move(target, saved);
                            if (progress != null) progress("saved " + entry.Name);
                        }
                        Move(staged, target);
                    }
                    if (progress != null) progress("installed " + entry.Name);
                }
                Publish(Path.Combine(work, "done"), "installed");
            }
            catch (Exception e)
            {
                try
                {
                    if (armed) Rollback(to, work, entries);
                    else Remove(work); // our unpublished preparation never modified the installation
                }
                catch (Exception recovery) { throw new IOException("更新恢复未完成，备份已保留：" + work, new AggregateException(e, recovery)); }
                throw new IOException(e.Message, e);
            }
        }

        static void Recover(string install, string work)
        {
            if (Owned(install, work))
            {
                var before = Path.Combine(work, "before");
                var next = Path.Combine(work, "next");
                Attributes(before); Attributes(next);
                if (!Attributes(Path.Combine(work, "plan")).HasValue)
                {
                    // No plan was published, so no live entry was moved. Only clear our own preparation.
                    if (DirectoryKind(Attributes(before)) && Directory.GetFileSystemEntries(before).Length != 0) return;
                    if (DirectoryKind(Attributes(next))) Remove(next);
                    if (DirectoryKind(Attributes(before))) Directory.Delete(before);
                    foreach (var name in new[] { "plan.tmp", "owner" }) File.Delete(Path.Combine(work, name));
                    if (Directory.GetFileSystemEntries(work).Length == 0) Directory.Delete(work);
                    return;
                }
                var entries = ReadPlan(work);
                var done = Path.Combine(work, "done");
                if (Attributes(done).HasValue)
                {
                    var marker = File.ReadAllText(done);
                    if (marker == "installed" || marker == "rollback") CleanFinished(work, entries);
                    else throw new IOException("更新完成记录无法核验：" + work);
                    return;
                }
                // The executable was the last replacement. A crash before writing "done" may
                // already have installed a complete new version, including the running executable.
                if (entries.All(e => Signature(Path.Combine(install, e.Name)) == e.After))
                {
                    Publish(done, "installed");
                    CleanFinished(work, entries);
                }
                else Rollback(install, work, entries);
            }
        }

        public static void Cleanup(string dir)
        {
            dir = Path.GetFullPath(dir);
            foreach (var work in Directory.GetDirectories(dir, Prefix + "*"))
            {
                Guid id;
                if (Guid.TryParseExact(Path.GetFileName(work).Substring(Prefix.Length), "N", out id)) Recover(dir, work);
            }
            foreach (var work in Directory.GetDirectories(dir, LegacyPrefix + "*"))
            {
                Guid id;
                if (!Guid.TryParseExact(Path.GetFileName(work).Substring(LegacyPrefix.Length), "N", out id)) continue;
                try
                {
                    var previous = Path.Combine(work, "files");
                    var marker = Path.Combine(work, "complete");
                    if (!DirectoryKind(Attributes(work)) || !Attributes(marker).HasValue || File.ReadAllText(marker) != LegacyComplete) continue;
                    Remove(previous);
                    if (Directory.GetFileSystemEntries(work).Length == 1) { File.Delete(marker); Directory.Delete(work); }
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }
    }
}
