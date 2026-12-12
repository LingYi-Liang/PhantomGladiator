// Native window of the packaged app. It shows the app UI (panel/prototype, served by panel/backend.py
// with the bundled Python) in WebView2 and does what a web page cannot: find and prepare the game
// folder, launch the game, export a diagnostic report and install updates.
// C# 5 / .NET Framework 4.8, compiled by tools/package/build.py with the framework's own csc. The Nexus Mods build
// (/define:NEXUS) has no update check or download: see UpdateClient.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using Microsoft.Win32;

namespace PhantomGladiator
{
    static class Program
    {
        [STAThread]
        static void Main(string[] args)
        {
            // Started by an update or a restart: wait for the old process, or the single-instance check below
            // would find it still running and close this one.
            int oldPid;
            if (args.Length >= 2 && args[0] == "--wait-for" && int.TryParse(args[1], out oldPid))
            {
                try { using (var old = Process.GetProcessById(oldPid)) old.WaitForExit(30000); }
                catch (ArgumentException) { }
            }
            bool created;
            using (var mutex = new Mutex(true, "PhantomGladiator.App.v1", out created))
            {
                if (!created)
                {
                    Native.FocusWindow("PhantomGladiator.MainForm");
                    return;
                }
                try { UpdateClient.CleanUp(); }
                catch (Exception e)
                {
                    MessageBox.Show("更新恢复尚未完成。请关闭占用安装目录的程序后，重新打开助手。\n" + e.Message,
                        "PhantomGladiator", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return;
                }
                RunWindow();
            }
        }

        // The recovery bootstrap needs only framework assemblies, even while WebView2 files are being restored.
        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
        static void RunWindow()
        {
#if !NEXUS
            ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
#endif
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
        }
    }

    sealed class HostError : Exception
    {
        public readonly string Code;
        public readonly string[] Tried;
        public HostError(string code, string message, string[] tried = null) : base(message) { Code = code; Tried = tried; }
    }

    static class Paths
    {
        public static readonly string AppDir = Path.GetDirectoryName(Application.ExecutablePath);
        public static readonly string Bundle = Path.Combine(AppDir, "app");
        // PG_DATA_DIR lets a test run keep its settings and WebView2 profile away from the player's.
        public static readonly string Data = Environment.GetEnvironmentVariable("PG_DATA_DIR") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PhantomGladiator");
        public static string In(params string[] parts) { return Path.Combine(new[] { Data }.Concat(parts).ToArray()); }
    }

    // What this build installs: app/version.json, written by the build script.
    sealed class BuildInfo
    {
#if NEXUS
        public const string Channel = "nexus";
#else
        public const string Channel = "github";
#endif
        public string AppVersion = "0.0.0", ModBuild = "", VerifiedGameBuild = "", Repo = "";
        public List<string> Manifests = new List<string>();
        public Dictionary<string,string> ScriptHashes;

        public static BuildInfo Load()
        {
            var info = new BuildInfo();
            var json = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(Paths.Bundle, "version.json"), Encoding.UTF8));
            info.AppVersion = (string)json["appVersion"];
            info.ModBuild = (string)json["modBuild"];
            info.VerifiedGameBuild = (string)json["verifiedGameBuild"];
            info.Repo = (string)json["repo"];
            object index;
            var files = json.TryGetValue("scriptHashes", out index) ? index as Dictionary<string,object> : null;
            if (files != null && files.ContainsKey("main.lua") && files.ContainsKey("config.lua") && files.ContainsKey("hook_registry.lua")
                && files.All(p => Regex.IsMatch(p.Key, @"\A[A-Za-z0-9_][A-Za-z0-9_-]{0,127}\.lua\z")
                    && p.Value is string && Regex.IsMatch((string)p.Value, @"\A[a-f0-9]{64}\z")))
                info.ScriptHashes = files.ToDictionary(p => p.Key, p => (string)p.Value, StringComparer.Ordinal);
            foreach (var m in (System.Collections.ArrayList)json["manifests"]) info.Manifests.Add((string)m);
            return info;
        }
    }

    sealed class Settings
    {
        public string GamePath = "";
        // Both channels share this preferences file; the offline Nexus host only preserves these values.
        public bool HotfixAcknowledged,HotfixEnabled;
        public Point? OverlayLocation;
        static string File_ { get { return Paths.In("settings.json"); } }

        public static Settings Load()
        {
            var s = new Settings();
            try
            {
                var json = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(File.ReadAllText(File_, Encoding.UTF8));
                object v;
                object x,y;
                if(json.TryGetValue("overlayX",out x) && x is int && json.TryGetValue("overlayY",out y) && y is int)
                    s.OverlayLocation=new Point((int)x,(int)y);
                if (json.TryGetValue("gamePath", out v) && v is string) s.GamePath = (string)v;
                s.HotfixAcknowledged=json.TryGetValue("hotfixAcknowledged",out v) && v is bool && (bool)v;
                s.HotfixEnabled=s.HotfixAcknowledged && json.TryGetValue("hotfixEnabled",out v) && v is bool && (bool)v;
            }
            catch (Exception) { }
            return s;
        }

        public void Save()
        {
            Directory.CreateDirectory(Paths.Data);
            var tmp = File_ + ".tmp";
            var values=new Dictionary<string,object>{{"gamePath",GamePath}};
            values["hotfixAcknowledged"]=HotfixAcknowledged;values["hotfixEnabled"]=HotfixEnabled;
            if(OverlayLocation.HasValue){values["overlayX"]=OverlayLocation.Value.X;values["overlayY"]=OverlayLocation.Value.Y;}
            File.WriteAllText(tmp, new JavaScriptSerializer().Serialize(values), new UTF8Encoding(false));
            if (File.Exists(File_)) File.Replace(tmp, File_, null); else File.Move(tmp, File_);
        }
    }

    // The page keeps its small preferences (language, theme, first-run guide, selections) in localStorage,
    // which belongs to the page's origin. That origin carries the backend port, and the port is a different
    // one whenever the preferred port is taken, so the values are also kept here and handed back at launch.
    static class UiState
    {
        const int MaxKeys = 256, MaxChars = 1024 * 1024;
        static string File_ { get { return Paths.In("ui-state.json"); } }

        internal static Dictionary<string, string> Clean(IDictionary<string, object> raw)
        {
            if (raw == null) throw new HostError("uiState", "界面设置格式不对，没有保存。");
            var clean = new Dictionary<string, string>();
            var total = 0;
            foreach (var pair in raw)
            {
                var value = pair.Value as string;
                if (value == null || pair.Key.Length == 0 || pair.Key.Length > 64) continue;
                total += pair.Key.Length + value.Length;
                if (clean.Count >= MaxKeys || total > MaxChars) throw new HostError("uiState", "界面设置过大，没有保存。");
                clean[pair.Key] = value;
            }
            return clean;
        }

        // Runs before any page script. null means nothing usable is saved yet; the page then sends what it has.
        internal static string LoadScript()
        {
            var literal = "null";
            try
            {
                var serializer = new JavaScriptSerializer { MaxJsonLength = 8 * MaxChars };
                literal = serializer.Serialize(Clean(serializer.Deserialize<Dictionary<string, object>>(File.ReadAllText(File_, Encoding.UTF8))));
            }
            catch (Exception) { }
            return "window.__pgUiState=" + literal + ";";
        }

        internal static void Save(IDictionary<string, object> raw)
        {
            var clean = Clean(raw);
            Directory.CreateDirectory(Paths.Data);
            var tmp = File_ + ".tmp";
            File.WriteAllText(tmp, new JavaScriptSerializer { MaxJsonLength = 8 * MaxChars }.Serialize(clean), new UTF8Encoding(false));
            if (File.Exists(File_)) File.Replace(tmp, File_, null); else File.Move(tmp, File_);
        }
    }

    // ---------- Game folder ----------
    sealed class GameInfo
    {
        public string Root, AppId = "", Build = "";
        public string SteamDir { get { return Path.Combine(Root, "platform", "steam"); } }
        public string Ue4ssDir { get { return Path.Combine(SteamDir, "ue4ss"); } }
        public string ModDir { get { return Path.Combine(Ue4ssDir, "Mods", "PhantomGladiator"); } }
        public string RuntimeDir { get { return Path.Combine(ModDir, "Runtime"); } }
    }

    static class GameLocator
    {
        static bool IsRoot(string dir) { return !string.IsNullOrEmpty(dir) && File.Exists(Path.Combine(dir, "platform", "steam", "PBZ.exe")); }

        // Accepts the game root, platform\steam, or any folder inside it the player may pick.
        public static GameInfo FromPath(string path)
        {
            if (string.IsNullOrWhiteSpace(path)) return null;
            string dir;
            try { dir = Path.GetFullPath(path.Trim().Trim('"')); } catch (Exception) { return null; }
            if (File.Exists(dir)) dir = Path.GetDirectoryName(dir);
            for (var d = dir; d != null; d = Path.GetDirectoryName(d))
                if (IsRoot(d)) return Describe(d);
            return null;
        }

        public static GameInfo Detect()
        {
            foreach (var lib in SteamLibraries())
            {
                var apps = Path.Combine(lib, "steamapps");
                if (!Directory.Exists(apps)) continue;
                foreach (var acf in Directory.GetFiles(apps, "appmanifest_*.acf"))
                {
                    var dir = Field(acf, "installdir");
                    if (dir != null && IsRoot(Path.Combine(apps, "common", dir))) return Describe(Path.Combine(apps, "common", dir));
                }
                if (IsRoot(Path.Combine(apps, "common", "PBZ"))) return Describe(Path.Combine(apps, "common", "PBZ"));
            }
            return null;
        }

        static GameInfo Describe(string root)
        {
            var info = new GameInfo { Root = root };
            var common = Path.GetDirectoryName(root);
            var apps = common == null ? null : Path.GetDirectoryName(common);
            if (apps != null && Directory.Exists(apps))
            {
                foreach (var acf in Directory.GetFiles(apps, "appmanifest_*.acf"))
                {
                    if (!string.Equals(Field(acf, "installdir"), Path.GetFileName(root), StringComparison.OrdinalIgnoreCase)) continue;
                    info.AppId = Field(acf, "appid") ?? "";
                    info.Build = Field(acf, "buildid") ?? "";
                    break;
                }
            }
            return info;
        }

        static string Field(string acf, string key)
        {
            try
            {
                var m = Regex.Match(File.ReadAllText(acf), "\"" + key + "\"\\s+\"([^\"]*)\"", RegexOptions.IgnoreCase);
                return m.Success ? m.Groups[1].Value : null;
            }
            catch (Exception) { return null; }
        }

        static IEnumerable<string> SteamLibraries()
        {
            var roots = new List<string>();
            foreach (var key in new[] { @"HKEY_CURRENT_USER\Software\Valve\Steam", @"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam", @"HKEY_LOCAL_MACHINE\SOFTWARE\Valve\Steam" })
            {
                foreach (var name in new[] { "SteamPath", "InstallPath" })
                {
                    var v = Registry.GetValue(key, name, null) as string;
                    if (!string.IsNullOrEmpty(v)) roots.Add(v.Replace('/', '\\'));
                }
            }
            var libs = new List<string>(roots);
            foreach (var root in roots)
            {
                var vdf = Path.Combine(root, "steamapps", "libraryfolders.vdf");
                if (!File.Exists(vdf)) continue;
                foreach (Match m in Regex.Matches(File.ReadAllText(vdf), "\"path\"\\s+\"([^\"]+)\""))
                    libs.Add(m.Groups[1].Value.Replace(@"\\", @"\"));
            }
            // Common library spots, for Steam installs the registry doesn't know about.
            foreach (var drive in DriveInfo.GetDrives().Where(d => d.DriveType == DriveType.Fixed && d.IsReady))
                foreach (var sub in new[] { "SteamLibrary", "Steam", @"Program Files (x86)\Steam", @"Program Files\Steam", "steam" })
                    libs.Add(Path.Combine(drive.RootDirectory.FullName, sub));
            return libs.Distinct(StringComparer.OrdinalIgnoreCase);
        }

        // Only a game started from this folder counts; another install (or the Steam launcher stub
        // elsewhere) must not block installing here. An unreadable process is assumed to be ours.
        public static bool Running(GameInfo g)
        {
            var processes=Process.GetProcessesByName("PBZ").Concat(Process.GetProcessesByName("PBZ-Win64-Shipping")).ToArray();
            try
            {
                var root=g==null?null:g.Root.TrimEnd(Path.DirectorySeparatorChar)+Path.DirectorySeparatorChar;
                foreach(var p in processes)
                    if(root==null || p.MainModule.FileName.StartsWith(root,StringComparison.OrdinalIgnoreCase))return true;
                return false;
            }
            catch(Exception){return true;}
            finally{foreach(var p in processes)p.Dispose();}
        }
    }

    // ---------- Install ----------
    static class Installer
    {
        static readonly object InstallGate = new object();
        static string Payload(params string[] parts) { return Path.Combine(new[] { Paths.Bundle, "payload" }.Concat(parts).ToArray()); }

        static bool SameFile(string a, string b)
        {
            if (!File.Exists(a) || !File.Exists(b)) return false;
            if (new FileInfo(a).Length != new FileInfo(b).Length) return false;
            using (var sha = SHA256.Create())
            using (var fa = File.OpenRead(a))
            using (var fb = File.OpenRead(b))
            {
                var ha = sha.ComputeHash(fa);
                return ha.SequenceEqual(sha.ComputeHash(fb));
            }
        }

        static Dictionary<string,string> InstallHashes()
        {
            var build = BuildInfo.Load();
            if (build.ScriptHashes == null)
                throw new HostError("install", "安装包的脚本清单缺失或损坏，请重新获取完整安装包。");
            var expected = build.ScriptHashes;
#if !NEXUS
            // The payload may already contain a valid cumulative hotfix. Its
            // receipt must be for this build and these exact original bytes.
            if (File.Exists(Path.Combine(Paths.Bundle, "hotfix-state.json")))
            {
                var patch = new Hotfix(Paths.Bundle, build.AppVersion).State().release;
                if (patch == null) throw new HostError("install", "无法核实已应用的热更新。");
                foreach (var entry in patch.files)
                {
                    string original;
                    if (!expected.TryGetValue(entry.name, out original) || original != entry.baseSha256)
                        throw new HostError("install", "热更新与当前安装包不匹配。");
                    expected[entry.name] = entry.sha256;
                }
            }
#endif
            return expected;
        }

        static void VerifyScripts(string root, Dictionary<string,string> hashes)
        {
            using (var sha = SHA256.Create())
            foreach (var pair in hashes)
            {
                var path = Path.Combine(root, pair.Key);
                if (!File.Exists(path)) throw new HostError("install", "缺少必需脚本 " + pair.Key + "，请重新获取完整安装包。");
                using (var stream = File.OpenRead(path))
                    if (stream.Length == 0 || BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "").ToLowerInvariant() != pair.Value)
                        throw new HostError("install", "脚本校验失败 " + pair.Key + "，请重新获取完整安装包。");
            }
        }

        // User settings and locally edited scripts are allowed. Do not hash every
        // game file on a component refresh, but never accept a missing/empty module.
        static string MissingScript(string root, BuildInfo build)
        {
            if (build.ScriptHashes == null) return "version.json";
            foreach (var file in build.ScriptHashes.Keys)
            {
                var info = new FileInfo(Path.Combine(root, file));
                if (!info.Exists || info.Length == 0) return file;
            }
            return null;
        }

        public static string InstalledModBuild(GameInfo g)
        {
            var main = Path.Combine(g.ModDir, "Scripts", "main.lua");
            if (!File.Exists(main)) return "";
            var m = Regex.Match(File.ReadAllText(main, Encoding.UTF8), "BUILD\\s*=\\s*\"([^\"]+)\"");
            return m.Success ? m.Groups[1].Value : "";
        }

        static bool ModListed(GameInfo g)
        {
            var txt = Path.Combine(g.Ue4ssDir, "Mods", "mods.txt");
            return File.Exists(txt) && File.ReadAllLines(txt).Any(l => Regex.IsMatch(l, @"^\s*PhantomGladiator\s*:\s*1\s*$"));
        }

        public static List<Dictionary<string, object>> Components(GameInfo g, BuildInfo build)
        {
            var list = new List<Dictionary<string, object>>();
            Func<string, bool, string, bool, Dictionary<string, object>> item = (id, ok, detail, warn) =>
                new Dictionary<string, object> { { "id", id }, { "ok", ok }, { "detail", detail }, { "warn", warn } };
            list.Add(item("game", g != null, g == null ? "" : (g.Build.Length > 0 ? "build " + g.Build : "Steam"), g != null && g.Build.Length > 0 && g.Build != build.VerifiedGameBuild));
            if (g == null) return list;
            var dll = Path.Combine(g.Ue4ssDir, "UE4SS.dll");
            var loaderOk = File.Exists(dll) && File.Exists(Path.Combine(g.SteamDir, "dwmapi.dll"));
            var ours = SameFile(dll, Payload("ue4ss", "ue4ss", "UE4SS.dll"));
            list.Add(item("loader", loaderOk, loaderOk ? (ours ? "UE4SS 3.0.1" : "UE4SS") : "", loaderOk && !ours));
            var configOk = SameFile(Path.Combine(g.Ue4ssDir, "MemberVariableLayout.ini"), Payload("gameconfig", "MemberVariableLayout.ini"))
                && Directory.GetFiles(Payload("gameconfig", "UE4SS_Signatures")).All(f => SameFile(Path.Combine(g.Ue4ssDir, "UE4SS_Signatures", Path.GetFileName(f)), f));
            list.Add(item("config", configOk, configOk ? "build " + build.VerifiedGameBuild : "", false));
            var installed = InstalledModBuild(g);
            var missing = installed == build.ModBuild ? MissingScript(Path.Combine(g.ModDir, "Scripts"), build) : null;
            var modOk = installed == build.ModBuild && missing == null && ModListed(g);
            var mod = item("mod", modOk, installed, false);
            if (missing != null) mod["missingScript"] = missing;
            mod["present"] = Directory.Exists(Path.Combine(g.ModDir, "Scripts"))
                || File.Exists(Path.Combine(g.ModDir, "enabled.txt")) || HasRegistration(g);
            list.Add(mod);
            return list;
        }

        public static bool ModInstalled(GameInfo g) { return g != null && File.Exists(Path.Combine(g.ModDir, "Scripts", "main.lua")); }

        static void CopyTree(string from, string to, Func<string, bool> overwrite)
        {
            foreach (var dir in Directory.GetDirectories(from, "*", SearchOption.AllDirectories))
                Directory.CreateDirectory(Path.Combine(to, dir.Substring(from.Length + 1)));
            Directory.CreateDirectory(to);
            foreach (var file in Directory.GetFiles(from, "*", SearchOption.AllDirectories))
            {
                var target = Path.Combine(to, file.Substring(from.Length + 1));
                if (File.Exists(target) && !overwrite(target)) continue;
                File.Copy(file, target, true);
            }
        }

        // Loader only when the game has none (another UE4SS may serve other mods); the game-specific
        // signatures always; the mod replaced as a whole, keeping its Runtime data.
        public static void Install(GameInfo g, Action<string, double> progress)
        {
            lock (InstallGate) InstallCore(g, progress);
        }

        static void InstallCore(GameInfo g, Action<string, double> progress)
        {
            if (GameLocator.Running(g)) throw new HostError("gameRunning", "请先关闭游戏再安装：游戏运行时组件文件被占用。");
            var source = Payload("mod", "PhantomGladiator", "Scripts");
            var hashes = InstallHashes();
            VerifyScripts(source, hashes);

            var scripts = Path.Combine(g.ModDir, "Scripts");
            var work = Path.Combine(g.ModDir, ".pg-install-" + Guid.NewGuid().ToString("N"));
            var prepared = Path.Combine(work, "Scripts");
            var previous = Path.Combine(work, "previous");
            var keepBackup = false;
            try
            {
                Directory.CreateDirectory(prepared);
                foreach (var name in hashes.Keys)
                    File.Copy(Path.Combine(source, name), Path.Combine(prepared, name));
                VerifyScripts(prepared, hashes);
                var config = Path.Combine(prepared, "config.lua");
                var lua = File.ReadAllText(config, Encoding.UTF8);
                var runtime = g.RuntimeDir.Replace('\\', '/').Replace("\"", "\\\"");
                var patched = Regex.Replace(lua, "^Config\\.RuntimePath\\s*=\\s*\"[^\"\\r\\n]*\"", m => "Config.RuntimePath = \"" + runtime + "\"", RegexOptions.Multiline);
                if (patched == lua && !lua.Contains("Config.RuntimePath = \"" + runtime + "\""))
                    throw new HostError("install", "config.lua 里没有找到 Config.RuntimePath，模组可能已更新格式。");
                var bytes = new UTF8Encoding(false).GetBytes(patched);
                File.WriteAllBytes(config, bytes);
                using (var sha = SHA256.Create())
                    hashes["config.lua"] = BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", "").ToLowerInvariant();

                InstallLoaderAndConfig(g, progress);
                progress("mod", 0.6);
                Directory.CreateDirectory(g.RuntimeDir);
                foreach (var seed in Directory.GetFiles(Payload("seed")))
                {
                    var target = Path.Combine(g.RuntimeDir, Path.GetFileName(seed));
                    if (!File.Exists(target)) File.Copy(seed, target);
                }
                var modsTxt = Path.Combine(g.Ue4ssDir, "Mods", "mods.txt");
                var lines = File.Exists(modsTxt) ? File.ReadAllLines(modsTxt).ToList() : new List<string>();
                var at = lines.FindIndex(l => Regex.IsMatch(l, @"^\s*PhantomGladiator\s*:"));
                if (at >= 0) lines[at] = "PhantomGladiator : 1"; else lines.Add("PhantomGladiator : 1");
                var preparedMods = Path.Combine(work, "mods.txt");
                File.WriteAllLines(preparedMods, lines, new UTF8Encoding(false));

                progress("mod", 0.8);
                if (GameLocator.Running(g)) throw new HostError("gameRunning", "请先关闭游戏再安装：游戏运行时组件文件被占用。");
                VerifyScripts(prepared, hashes);
                var hadPrevious = Directory.Exists(scripts);
                if (hadPrevious) Directory.Move(scripts, previous);
                var installed = false;
                try
                {
                    Directory.Move(prepared, scripts);
                    installed = true;
                    VerifyScripts(scripts, hashes);
                    if (File.Exists(modsTxt)) File.Replace(preparedMods, modsTxt, null);
                    else File.Move(preparedMods, modsTxt);
                }
                catch (Exception error)
                {
                    try
                    {
                        if (installed) Directory.Move(scripts, prepared);
                        if (hadPrevious) Directory.Move(previous, scripts);
                    }
                    catch (Exception rollback)
                    {
                        keepBackup = true;
                        throw new IOException("模组安装恢复未完成，文件已保留在 " + work, new AggregateException(error, rollback));
                    }
                    throw;
                }
            }
            finally
            {
                if (!keepBackup && Directory.Exists(work))
                    try { Directory.Delete(work, true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
            progress("mod", 1);
        }

        sealed class RegistrationEdit
        {
            public string Path, Staged, Backup;
            public byte[] Before, After;
        }

        // Directory.Move does not traverse a tree, but its source and destination
        // parents must both be real directories in the selected installation.
        static bool RegularPath(string path, bool directory)
        {
            FileAttributes attributes;
            try { attributes = File.GetAttributes(path); }
            catch (FileNotFoundException) { return false; }
            catch (DirectoryNotFoundException) { return false; }
            if ((attributes & FileAttributes.ReparsePoint) != 0 || ((attributes & FileAttributes.Directory) != 0) != directory)
                throw new HostError("uninstallPath", "无法确认卸载路径是实体文件或目录：" + path);
            return true;
        }

        static byte[] RemoveTextRegistration(byte[] data)
        {
            // For UTF-8 or legacy single-byte encodings, round-trip every non-ASCII
            // byte instead of re-encoding other mods' lines or newlines.
            var encoding = Encoding.GetEncoding(28591);
            var prefix = 0;
            if (data.Length >= 2 && data[0] == 0xff && data[1] == 0xfe) { encoding = Encoding.Unicode; prefix = 2; }
            else if (data.Length >= 2 && data[0] == 0xfe && data[1] == 0xff) { encoding = Encoding.BigEndianUnicode; prefix = 2; }
            else if (data.Length >= 3 && data[0] == 0xef && data[1] == 0xbb && data[2] == 0xbf) prefix = 3;
            var content = encoding.GetString(data, prefix, data.Length - prefix);
            var updated = Regex.Replace(content, @"^[ \t]*PhantomGladiator[ \t]*:[^\r\n]*(?:\r?\n|$)", "",
                RegexOptions.Multiline | RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
            return content == updated ? null : data.Take(prefix).Concat(encoding.GetBytes(updated)).ToArray();
        }

        static byte[] RemoveJsonRegistration(byte[] data)
        {
            var json = new JavaScriptSerializer();
            object[] rows;
            try { rows = json.DeserializeObject(new UTF8Encoding(false, true).GetString(data).TrimStart('\ufeff')) as object[]; }
            catch (ArgumentException) { return null; }
            catch (InvalidOperationException) { return null; }
            if (rows == null) return null;
            var kept = rows.Where(row =>
            {
                var values = row as Dictionary<string, object>;
                object name;
                return values == null || !values.TryGetValue("mod_name", out name)
                    || !string.Equals(name as string, "PhantomGladiator", StringComparison.OrdinalIgnoreCase);
            }).ToArray();
            return rows.Length == kept.Length ? null : new UTF8Encoding(false).GetBytes(json.Serialize(kept) + "\n");
        }

        static void PlanRegistration(List<RegistrationEdit> edits, string path, Func<byte[], byte[]> remove)
        {
            if (!RegularPath(path, false)) return;
            var before = File.ReadAllBytes(path);
            var after = remove(before);
            if (after != null) edits.Add(new RegistrationEdit { Path = path, Before = before, After = after });
        }

        static bool HasRegistration(GameInfo g)
        {
            var mods = Path.Combine(g.Ue4ssDir, "Mods");
            var edits = new List<RegistrationEdit>();
            try
            {
                PlanRegistration(edits, Path.Combine(mods, "mods.txt"), RemoveTextRegistration);
                PlanRegistration(edits, Path.Combine(mods, "mods.json"), RemoveJsonRegistration);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
            catch (HostError) { }
            return edits.Count > 0;
        }

        // The Runtime directory is also the player's data store. Keep it in place,
        // so a normal Install reconnects the player's existing data and keybinds.
        public static string Uninstall(GameInfo g)
        {
            lock (InstallGate) return UninstallCore(g);
        }

        static string UninstallCore(GameInfo g)
        {
            if (g == null) throw new HostError("notGame", "");
            if (GameLocator.Running(g)) throw new HostError("gameRunning", "请先关闭游戏再卸载模组。");
            var mods = Path.Combine(g.Ue4ssDir, "Mods");
            var platform = Path.GetDirectoryName(g.SteamDir);
            foreach (var parent in new[] { g.Root, platform, g.SteamDir, g.Ue4ssDir, mods })
                if (!RegularPath(parent, true)) return "";
            RegularPath(g.ModDir, true);
            var scripts = Path.Combine(g.ModDir, "Scripts");
            var enabled = Path.Combine(g.ModDir, "enabled.txt");
            var hasScripts = RegularPath(scripts, true);
            var hasEnabled = RegularPath(enabled, false);
            var edits = new List<RegistrationEdit>();
            PlanRegistration(edits, Path.Combine(mods, "mods.txt"), RemoveTextRegistration);
            PlanRegistration(edits, Path.Combine(mods, "mods.json"), RemoveJsonRegistration);
            if (!hasScripts && !hasEnabled && edits.Count == 0) return "";

            var backups = Path.Combine(g.SteamDir, "PhantomGladiator-backups");
            RegularPath(backups, true);
            var backup = Path.Combine(backups, DateTime.UtcNow.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(backup);
            foreach (var edit in edits)
            {
                edit.Staged = Path.Combine(backup, Path.GetFileName(edit.Path) + ".new");
                edit.Backup = Path.Combine(backup, Path.GetFileName(edit.Path) + ".before");
                File.WriteAllBytes(edit.Staged, edit.After);
            }

            var savedScripts = Path.Combine(backup, "Scripts");
            var savedEnabled = Path.Combine(backup, "enabled.txt");
            var movedScripts = false;
            var movedEnabled = false;
            try
            {
                if (GameLocator.Running(g)) throw new HostError("gameRunning", "请先关闭游戏再卸载模组。");
                if (hasScripts && RegularPath(scripts, true)) { Directory.Move(scripts, savedScripts); movedScripts = true; }
                if (hasEnabled && RegularPath(enabled, false)) { File.Move(enabled, savedEnabled); movedEnabled = true; }
                foreach (var edit in edits)
                {
                    if (!RegularPath(edit.Path, false) || !File.ReadAllBytes(edit.Path).SequenceEqual(edit.Before))
                        throw new IOException("卸载期间载入列表已变更，请重试。");
                    File.Replace(edit.Staged, edit.Path, edit.Backup);
                    if (!File.ReadAllBytes(edit.Path).SequenceEqual(edit.After))
                        throw new IOException("载入记录卸载读回失败。");
                }
                if ((movedScripts && (!RegularPath(savedScripts, true) || RegularPath(scripts, true)))
                    || (movedEnabled && (!RegularPath(savedEnabled, false) || RegularPath(enabled, false))))
                    throw new IOException("模组卸载读回失败。");
                return backup;
            }
            catch (Exception error)
            {
                var failures = new List<Exception>();
                Action<Action> rollback = restore =>
                {
                    try { restore(); } catch (Exception e) { failures.Add(e); }
                };
                foreach (var edit in edits.AsEnumerable().Reverse())
                {
                    rollback(() =>
                    {
                        if (!RegularPath(edit.Backup, false)) return;
                        if (!RegularPath(edit.Path, false))
                        {
                            File.Move(edit.Backup, edit.Path);
                            return;
                        }
                        var current = File.ReadAllBytes(edit.Path);
                        if (current.SequenceEqual(edit.Before)) return;
                        if (!current.SequenceEqual(edit.After))
                            throw new IOException("载入列表有外部改动：" + edit.Path);
                        File.Replace(edit.Backup, edit.Path, null);
                    });
                }
                if (movedEnabled) rollback(() => File.Move(savedEnabled, enabled));
                if (movedScripts) rollback(() => Directory.Move(savedScripts, scripts));
                if (failures.Count > 0)
                    throw new IOException("卸载未完成，已保留备份：" + backup, new AggregateException(new[] { error }.Concat(failures)));
                throw;
            }
        }

        static void InstallLoaderAndConfig(GameInfo g, Action<string, double> progress)
        {
            progress("loader", 0.05);
            if (!File.Exists(Path.Combine(g.Ue4ssDir, "UE4SS.dll")))
            {
                CopyTree(Payload("ue4ss", "ue4ss"), g.Ue4ssDir, t => false);
                File.Copy(Payload("ue4ss", "dwmapi.dll"), Path.Combine(g.SteamDir, "dwmapi.dll"), true);
            }
            else if (!File.Exists(Path.Combine(g.SteamDir, "dwmapi.dll")))
                File.Copy(Payload("ue4ss", "dwmapi.dll"), Path.Combine(g.SteamDir, "dwmapi.dll"), true);
            if (!Directory.Exists(Path.Combine(g.Ue4ssDir, "Mods", "shared")))
                CopyTree(Payload("ue4ss", "ue4ss", "Mods", "shared"), Path.Combine(g.Ue4ssDir, "Mods", "shared"), t => false);
            progress("config", 0.4);
            CopyTree(Payload("gameconfig"), g.Ue4ssDir, t => true);
        }
    }

    // ---------- Backend (panel/backend.py on the bundled Python) ----------
    sealed class Backend : IDisposable
    {
        Process process;
        IntPtr job = IntPtr.Zero;
        public int Port;
        public string Runtime;
        public string LastError = "";

        public Backend()
        {
            Port = FreePort(52088);
            try
            {
                job = Native.CreateKillOnCloseJob();
            }
            catch (Exception) { job = IntPtr.Zero; }
        }

        static int FreePort(int preferred)
        {
            foreach (var p in new[] { preferred, 0 })
            {
                try
                {
                    var l = new TcpListener(IPAddress.Loopback, p);
                    l.Start();
                    var port = ((IPEndPoint)l.LocalEndpoint).Port;
                    l.Stop();
                    return port;
                }
                catch (SocketException) { }
            }
            throw new HostError("port", "没有可用的本地端口。");
        }

        public bool Start(string runtimeDir)
        {
            Stop();
            Runtime = runtimeDir;
            LastError = "";
            Directory.CreateDirectory(Paths.In("logs"));
            var log = Paths.In("logs", "backend.log");
            var psi = new ProcessStartInfo
            {
                FileName = Path.Combine(Paths.Bundle, "python", "python.exe"),
                Arguments = "-I -X utf8 \"" + Path.Combine(Paths.Bundle, "backend", "backend.py") + "\" --runtime-dir \"" + runtimeDir + "\" --port " + Port + " --static-dir \"" + Path.Combine(Paths.Bundle, "ui") + "\"",
                WorkingDirectory = Path.Combine(Paths.Bundle, "backend"),
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardError = true,
                RedirectStandardOutput = true,
                StandardErrorEncoding = Encoding.UTF8,
                StandardOutputEncoding = Encoding.UTF8,
            };
            psi.EnvironmentVariables["PYTHONIOENCODING"] = "utf-8";
            psi.EnvironmentVariables["PG_DATA_DIR"] = Paths.Data;
            var sb = new StringBuilder();
            process = Process.Start(psi);
            if (job != IntPtr.Zero) Native.AssignProcessToJobObject(job, process.Handle);
            var p = process;
            DataReceivedEventHandler collect = (s, e) => {
                if(e.Data==null)return;
                lock(sb) {
                    const int capacity=65536;
                    var text=e.Data.Length>capacity-2 ? e.Data.Substring(e.Data.Length-(capacity-2)) : e.Data;
                    var overflow=sb.Length+text.Length+Environment.NewLine.Length-capacity;
                    if(overflow>0)sb.Remove(0,overflow);
                    sb.AppendLine(text);
                }
            };
            p.ErrorDataReceived += collect;
            p.OutputDataReceived += collect;
            p.BeginErrorReadLine();
            p.BeginOutputReadLine();
            var until = DateTime.UtcNow.AddSeconds(20);
            while (DateTime.UtcNow < until)
            {
                if (p.HasExited) break;
                if (Ping()) return true;
                Thread.Sleep(150);
            }
            p.WaitForExit(500);
            lock (sb) LastError = sb.ToString().Trim();
            try { File.AppendAllText(log, DateTime.Now.ToString("s") + " backend failed to start\r\n" + LastError + "\r\n", Encoding.UTF8); } catch (Exception) { }
            Stop();
            return false;
        }

        bool Ping()
        {
            try
            {
                var req = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + Port + "/api/catalog");
                req.Method = "HEAD";
                req.Timeout = 1000;
                req.Proxy = null;
                using (req.GetResponse()) return true;
            }
            catch (WebException e) { return e.Response != null; }
        }

        public void Stop()
        {
            if (process == null) return;
            try { if (!process.HasExited) { process.Kill(); process.WaitForExit(3000); } } catch (Exception) { }
            process.Dispose();
            process = null;
        }

        public void Dispose() { Stop(); }
    }

    // ---------- Updates ----------
#if !NEXUS
    // Downloads a package split into small files (a manifest's "parts", tools/release/parts.py) from whichever listed
    // source is fastest right now. A short speed test says little about a congested mirror, so the ranking comes from the
    // parts themselves: the first parts go to different sources, later ones to the fastest so far, and a part running far
    // behind the best source is dropped and fetched again from there. A part that fails, or fails its SHA-256, goes to
    // another source. Finished parts stay on disk, so a retry only fetches what is missing.
    sealed class PartDownload
    {
        public sealed class Part { public string Name; public long Size; public string Sha256; }
        public sealed class Source { public string Id, Url; public object Ms; public double Speed; public bool Sampled; public int Failures, Busy; }
        sealed class TooSlow : Exception { }
        sealed class StoppedByOther : Exception { }

        const int WorkerCount = 4, ExploreUntil = 3, SlowAfterMs = 3000;
        const double SlowFactor = 3;

        readonly List<Part> parts;
        readonly List<Source> sources;
        readonly string folder;
        readonly Func<bool> cancelled;
        readonly Action<long, long, double> progress;
        readonly object gate = new object();
        readonly Queue<int> waiting = new Queue<int>();
        readonly Dictionary<int, HashSet<Source>> tried = new Dictionary<int, HashSet<Source>>();
        readonly Dictionary<int, int> attempts = new Dictionary<int, int>();
        readonly Stopwatch reportClock = Stopwatch.StartNew();
        long total, done, lastDone, lastTick;
        bool stopped;

        public PartDownload(List<Part> parts, List<Source> sources, string folder, Func<bool> cancelled, Action<long, long, double> progress)
        {
            this.parts = parts;
            this.sources = sources;
            this.folder = folder;
            this.cancelled = cancelled;
            this.progress = progress;
        }

        public static string Sha256Of(string path)
        {
            using (var sha = SHA256.Create())
            using (var f = File.OpenRead(path))
                return BitConverter.ToString(sha.ComputeHash(f)).Replace("-", "").ToLowerInvariant();
        }

        public void Run()
        {
            Directory.CreateDirectory(folder);
            total = parts.Sum(p => p.Size);
            for (var i = 0; i < parts.Count; i++)
            {
                var have = Path.Combine(folder, parts[i].Name);
                if (File.Exists(have) && new FileInfo(have).Length == parts[i].Size && Sha256Of(have) == parts[i].Sha256) done += parts[i].Size;
                else waiting.Enqueue(i);
            }
            lastDone = done;
            var workers = Enumerable.Range(0, Math.Min(WorkerCount, Math.Max(1, waiting.Count))).Select(n => Task.Run(() => Work())).ToArray();
            try { Task.WaitAll(workers); }
            catch (AggregateException e)
            {
                var inner = e.Flatten().InnerExceptions;
                var known = inner.OfType<HostError>().OrderBy(x => x.Code == "cancelled" ? 0 : 1).FirstOrDefault();
                throw known ?? new HostError("download", inner[0].Message);
            }
            progress(done, total, 0);
        }

        void Work()
        {
            while (true)
            {
                int index;
                Source source;
                lock (gate)
                {
                    if (stopped) return;
                    if (cancelled()) { stopped = true; throw new HostError("cancelled", ""); }
                    if (waiting.Count == 0) return;
                    index = waiting.Dequeue();
                    source = Pick(index);
                    if (source == null) { stopped = true; throw new HostError("download", "所有下载节点都失败了。"); }
                    source.Busy++;
                }
                var read = new long[1];
                var clock = Stopwatch.StartNew();
                try
                {
                    Fetch(parts[index], source, clock, read);
                    lock (gate) { source.Busy--; Sample(source, read[0], clock); }
                }
                catch (HostError)
                {
                    lock (gate) { source.Busy--; stopped = true; }
                    throw;
                }
                catch (StoppedByOther)
                {
                    lock (gate) source.Busy--;
                    return;
                }
                catch (TooSlow)
                {
                    lock (gate) { source.Busy--; Sample(source, read[0], clock); done -= read[0]; waiting.Enqueue(index); }
                }
                catch (Exception)
                {
                    lock (gate) { source.Busy--; source.Failures++; done -= read[0]; waiting.Enqueue(index); }
                }
            }
        }

        // Called with the lock held. Null once a part has failed everywhere a few times over.
        Source Pick(int index)
        {
            int count;
            attempts.TryGetValue(index, out count);
            attempts[index] = count + 1;
            if (count >= sources.Count * 3) return null;
            HashSet<Source> used;
            if (!tried.TryGetValue(index, out used)) tried[index] = used = new HashSet<Source>();
            var open = sources.Where(s => !used.Contains(s)).ToList();
            if (open.Count == 0)
            {
                used.Clear();
                open = sources.ToList();
            }
            var fresh = open.Where(s => !s.Sampled && s.Failures == 0).OrderBy(s => s.Busy).ThenBy(s => s.Ms == null ? int.MaxValue : (int)s.Ms).FirstOrDefault();
            var measured = sources.Count(s => s.Sampled && s.Failures == 0);
            var pick = fresh != null && (measured < ExploreUntil || open.All(s => !s.Sampled))
                ? fresh
                : open.OrderByDescending(s => s.Speed / (1 + s.Failures)).First();
            used.Add(pick);
            return pick;
        }

        // Called with the lock held.
        void Sample(Source source, long bytes, Stopwatch clock)
        {
            var speed = bytes * 1000.0 / Math.Max(1, clock.ElapsedMilliseconds);
            source.Speed = source.Sampled ? (source.Speed + speed) / 2 : speed;
            source.Sampled = true;
        }

        void Fetch(Part part, Source source, Stopwatch clock, long[] read)
        {
            var req = (HttpWebRequest)WebRequest.Create(source.Url + part.Name);
            req.UserAgent = "PhantomGladiator";
            req.Timeout = 10000;
            req.ReadWriteTimeout = 15000;
            req.ServicePoint.ConnectionLimit = WorkerCount * 2;
            var temp = Path.Combine(folder, part.Name + ".tmp");
            using (var res = req.GetResponse())
            using (var input = res.GetResponseStream())
            using (var output = File.Create(temp))
            {
                var buffer = new byte[65536];
                int n;
                while ((n = input.Read(buffer, 0, buffer.Length)) > 0)
                {
                    output.Write(buffer, 0, n);
                    read[0] += n;
                    lock (gate)
                    {
                        if (cancelled()) { stopped = true; throw new HostError("cancelled", ""); }
                        if (stopped) throw new StoppedByOther();
                        done += n;
                        Report();
                        if (clock.ElapsedMilliseconds >= SlowAfterMs)
                        {
                            var speed = read[0] * 1000.0 / clock.ElapsedMilliseconds;
                            if (sources.Any(s => s != source && s.Sampled && s.Failures == 0 && s.Speed > speed * SlowFactor)) throw new TooSlow();
                        }
                    }
                }
            }
            if (read[0] != part.Size || Sha256Of(temp) != part.Sha256) throw new InvalidDataException("bad part " + part.Name);
            var target = Path.Combine(folder, part.Name);
            if (File.Exists(target)) File.Delete(target);
            File.Move(temp, target);
        }

        // Called with the lock held.
        void Report()
        {
            var now = reportClock.ElapsedMilliseconds;
            if (now - lastTick < 200) return;
            progress(done, total, Math.Max(0, done - lastDone) * 1000.0 / Math.Max(1, now - lastTick));
            lastTick = now;
            lastDone = done;
        }
    }
#endif

    sealed class UpdateClient
    {
#if NEXUS
        // Nexus Mods does not allow uploaded files that download updates, so this build has no update check, download
        // or install: new versions come from the mod page. The calls keep their shape and refuse without connecting.
        public UpdateClient(BuildInfo b) { }
        static HostError Off() { return new HostError("updatesOff", "这个版本不联网检查或下载更新。"); }
        public Dictionary<string, object> Check(string lang, bool manual = true) { throw Off(); }
        public Dictionary<string, object> SelectVersion(string version, string lang) { throw Off(); }
        public void Download(string line, Action<long, long, double> progress) { throw Off(); }
        public void Cancel() { }
        public void Verify() { throw Off(); }
        public void Install(GameInfo game=null) { throw Off(); }
#else
        const string FirstSafeSwapVersion = "0.40.10";
        readonly BuildInfo build;
        readonly bool preview;
        readonly string workDirectory;
        readonly string releaseApi;
        readonly string releasePage;
        Dictionary<string, object> manifest;
        List<PartDownload.Part> partFiles;
        List<PartDownload.Source> partSources;
        string downloaded;
        volatile bool cancel;
        bool switchingToStable;
        GameInfo migrationGame;

        public UpdateClient(BuildInfo b, bool preview = false, string releaseApi = null)
            : this(b, preview, releaseApi, null) { }

        internal UpdateClient(BuildInfo b, bool preview, string releaseApi, string releasePage)
        {
            build=b;
            this.preview=preview;
            workDirectory=Paths.In(preview ? "beta-updates" : "updates");
            var knownRepo = Regex.IsMatch(b.Repo ?? "", @"^[\w.-]+/[\w.-]+$");
            this.releaseApi = releaseApi ?? (knownRepo ? "https://api.github.com/repos/" + b.Repo + "/releases/latest" : null);
            this.releasePage = releasePage ?? (releaseApi == null && knownRepo ? "https://github.com/" + b.Repo + "/releases/latest" : null);
        }

        public void UseBetaOffer(BetaOffer offer)
        {
            if (!preview) throw new InvalidOperationException();
            switchingToStable=false;
            manifest=new Dictionary<string, object> {
                { "version", offer.Version }, { "modBuild", offer.Build },
                { "size", offer.Size }, { "sha256", offer.Sha256 },
                { "downloads", new System.Collections.ArrayList {
                    new Dictionary<string, object> { { "id", "github" }, { "url", offer.Url } }
                } }
            };
            downloaded=null;
        }

        static HttpWebRequest CreateUpdateRequest(string url, int timeout)
        {
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Timeout = timeout;
            req.ReadWriteTimeout = timeout;
            req.UserAgent = "PhantomGladiator";
            req.CachePolicy = new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            req.Headers[HttpRequestHeader.CacheControl] = "no-cache, no-store";
            req.Headers[HttpRequestHeader.Pragma] = "no-cache";
            return req;
        }

        static string Get(string url, int timeout)
        {
            using (var res = (HttpWebResponse)CreateUpdateRequest(url, timeout).GetResponse())
            using (var r = new StreamReader(res.GetResponseStream(), Encoding.UTF8))
                return r.ReadToEnd();
        }

        static string FreshUrl(string url)
        {
            var uri = new UriBuilder(url);
            uri.Query = (uri.Query.Length > 1 ? uri.Query.Substring(1) + "&" : "") + "pg_check=" + Guid.NewGuid().ToString("N");
            return uri.Uri.AbsoluteUri;
        }

        bool IsTestBuild
        {
            get { return !preview && !string.IsNullOrEmpty(build.AppVersion)
                && Regex.IsMatch(build.ModBuild ?? "", "^v?" + Regex.Escape(build.AppVersion) + @"-.+$"); }
        }

        static bool StableVersion(string version)
        { return Regex.IsMatch(version ?? "", @"^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$"); }

        static bool StableManifest(Dictionary<string, object> value)
        {
            object tag;
            return Installable(value) && StableVersion((string)value["version"])
                && (!value.TryGetValue("modBuild", out tag) || (tag as string) == "v" + (string)value["version"]);
        }

        static void Consider(ref Dictionary<string, object> best, Dictionary<string, object> value)
        {
            if (StableManifest(value) && (best == null || Newer((string)value["version"], (string)best["version"]))) best=value;
        }

        sealed class ReleaseInfo
        {
            public string Version;
            public Dictionary<string, object> Package;
        }

        static string StableReleaseVersion(string tag)
        {
            var version = tag.StartsWith("v", StringComparison.Ordinal) ? tag.Substring(1) : tag;
            return StableVersion(version) ? version : null;
        }

        ReleaseInfo FetchRelease()
        {
            try
            {
                if (string.IsNullOrEmpty(releaseApi)) return null;
                var data=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(Get(FreshUrl(releaseApi),6000));
                if (data == null || !data.ContainsKey("tag_name") || !(data["tag_name"] is string)
                    || !data.ContainsKey("draft") || !(data["draft"] is bool) || (bool)data["draft"]
                    || !data.ContainsKey("prerelease") || !(data["prerelease"] is bool) || (bool)data["prerelease"]) return null;
                var version = StableReleaseVersion((string)data["tag_name"]);
                if (version == null) return null;
                var result=new ReleaseInfo { Version=version };
                var assets=data.ContainsKey("assets") ? data["assets"] as System.Collections.ArrayList : null;
                if (assets == null) return result;
                var name="PhantomGladiator-"+version+"-win64.zip";
                var asset=assets.OfType<Dictionary<string,object>>().FirstOrDefault(a=>a.ContainsKey("name") && (a["name"] as string)==name);
                if (asset == null || !asset.ContainsKey("digest") || !(asset["digest"] is string)
                    || !Regex.IsMatch((string)asset["digest"],@"^sha256:[a-fA-F0-9]{64}$")
                    || !asset.ContainsKey("size") || Convert.ToInt64(asset["size"])<=0
                    || !asset.ContainsKey("browser_download_url")) return result;
                var url=asset["browser_download_url"] as string;
                Uri parsed;
                if (!Uri.TryCreate(url,UriKind.Absolute,out parsed) || (parsed.Scheme!="https" && parsed.Scheme!="http")) return result;
                var downloads=new System.Collections.ArrayList();
                if (url.StartsWith("https://github.com/",StringComparison.Ordinal))
                {
                    downloads.Add(new Dictionary<string,object>{{"id","cn1"},{"url","https://ghfast.top/"+url}});
                    downloads.Add(new Dictionary<string,object>{{"id","cn2"},{"url","https://gh-proxy.com/"+url}});
                }
                downloads.Add(new Dictionary<string,object>{{"id","github"},{"url",url}});
                result.Package=new Dictionary<string,object>{{"version",version},{"modBuild","v"+version},
                    {"date",data.ContainsKey("published_at") ? data["published_at"] : ""},
                    {"size",Convert.ToInt64(asset["size"])},{"sha256",((string)asset["digest"]).Substring(7).ToLowerInvariant()},
                    {"downloads",downloads}};
                return result;
            }
            catch (Exception) { return null; }
        }

        // The public latest page can confirm the stable tag when the API is unavailable.
        // Only the manifest or the API provides the package metadata needed to install.
        ReleaseInfo FetchReleasePage()
        {
            Uri page;
            if (!Uri.TryCreate(releasePage, UriKind.Absolute, out page)) return null;
            var tagPrefix = new Uri(page, "tag/").GetLeftPart(UriPartial.Path);
            try
            {
                var req = CreateUpdateRequest(FreshUrl(releasePage), 4000);
                req.AllowAutoRedirect = false;
                using (var res = (HttpWebResponse)req.GetResponse())
                {
                    var status = (int)res.StatusCode;
                    Uri target;
                    if (status < 300 || status >= 400 ||
                        !Uri.TryCreate(page, res.Headers[HttpResponseHeader.Location], out target)) return null;
                    var destination = target.GetLeftPart(UriPartial.Path);
                    if (!destination.StartsWith(tagPrefix, StringComparison.OrdinalIgnoreCase)) return null;
                    var version = StableReleaseVersion(destination.Substring(tagPrefix.Length));
                    return version == null ? null : new ReleaseInfo { Version = version };
                }
            }
            catch (WebException) { return null; }
        }

        Dictionary<string,object> Offer(Dictionary<string,object> value,string lang)
        {
            manifest=value;
            switchingToStable=IsTestBuild;
            var result=Describe(lang);
            if (switchingToStable) { result["switchToStable"]=true; result["currentBuild"]=build.ModBuild; }
            return result;
        }

        static int[] Ver(string v)
        {
            return Regex.Matches(v ?? "", @"\d+").Cast<Match>().Select(m => int.Parse(m.Value)).Concat(new[] { 0, 0, 0 }).Take(3).ToArray();
        }

        static bool Newer(string a, string b)
        {
            var x = Ver(a); var y = Ver(b);
            for (var i = 0; i < 3; i++) if (x[i] != y[i]) return x[i] > y[i];
            return false;
        }

        // A cached matching version is not proof that no new release exists. Retry independently through
        // versions.json and the latest stable release before reporting a confirmed current installation.
        public Dictionary<string, object> Check(string lang, bool manual = true)
        {
            var sources = build.Manifests.Select(entry => entry.Split(new[] { '|' }, 2)).ToList();
            var checks=new List<object>();
            var outcome="failed";
            manifest = null;
            downloaded=null;
            switchingToStable=false;
            try
            {
                Dictionary<string,object> best=null;
                var fetching=sources.Select(p=>Task.Run(()=>Fetch(p[1],true))).ToArray();
                var found=fetching.Select(t=>t.Result).ToArray();
                for (var i=0;i<found.Length;i++)
                {
                    Consider(ref best,found[i]);
                    checks.Add(new { source=sources[i][0],stage="fresh-latest",version=found[i]==null ? null : found[i]["version"] });
                }
                if (best!=null && Newer((string)best["version"],build.AppVersion))
                { outcome="available"; return Offer(best,lang); }
                var listed=sources.Select(p=>Task.Run(()=>FetchNewestListed(p[1]))).ToArray();
                var retry=sources.Select((p,i)=>Task.Run(()=>found[i]==null ? Fetch(p[1]) : null)).ToArray();
                var release = Task.Run(() =>
                {
                    var api = FetchRelease();
                    return new { Api = api, Page = api == null ? FetchReleasePage() : null };
                });
                for (var i=0;i<sources.Count;i++)
                {
                    var list=listed[i].Result;var fallback=retry[i].Result;
                    Consider(ref best,list);Consider(ref best,fallback);
                    checks.Add(new { source=sources[i][0],stage="fresh-versions",version=list==null ? null : list["version"] });
                    if (found[i]==null) checks.Add(new { source=sources[i][0],stage="plain-retry",version=fallback==null ? null : fallback["version"] });
                }
                var confirmation = release.Result;
                checks.Add(new { source="release",stage="stable-release",version=confirmation.Api == null ? null : confirmation.Api.Version });
                if (confirmation.Api == null && releasePage != null)
                    checks.Add(new { source="release-page",stage="stable-release",version=confirmation.Page == null ? null : confirmation.Page.Version });
                var verified = confirmation.Api ?? confirmation.Page;
                if (verified!=null && verified.Package!=null)
                {
                    if (best!=null && (string)best["version"]==verified.Version)
                    {
                        if (!string.Equals((string)best["sha256"],(string)verified.Package["sha256"],StringComparison.OrdinalIgnoreCase))
                        { if (best.ContainsKey("notes")) verified.Package["notes"]=best["notes"]; best=verified.Package; }
                    }
                    else Consider(ref best,verified.Package);
                }
                if (verified!=null && (best==null || Newer(verified.Version,(string)best["version"]))
                    && (Newer(verified.Version,build.AppVersion) || (manual && IsTestBuild)))
                    throw new HostError("updateUnconfirmed","发现了较新正式版，但下载信息暂未确认。",sources.Select(p=>p[0]).ToArray());
                if (best!=null && (Newer((string)best["version"],build.AppVersion) || (manual && IsTestBuild)))
                { outcome="available"; return Offer(best,lang); }
                if (verified!=null && Newer(verified.Version,build.AppVersion))
                    throw new HostError("updateUnconfirmed","发现了较新版本，但下载信息暂未确认。",sources.Select(p=>p[0]).ToArray());
                if (verified!=null && !(manual && IsTestBuild))
                {
                    outcome="latest-confirmed";
                    return new Dictionary<string,object>{{"latest",true},{"version",build.AppVersion},{"confirmed",true}};
                }
                throw new HostError(best==null && verified==null ? "offline" : "updateUnconfirmed","最新版本尚未确认。",sources.Select(p=>p[0]).ToArray());
            }
            catch (HostError e) { outcome=e.Code;manifest=null;throw; }
            finally
            {
                try
                {
                    Directory.CreateDirectory(Paths.Data);
                    File.WriteAllText(Paths.In("update-check.json"),new JavaScriptSerializer().Serialize(new {
                        schema=1,checkedUtc=DateTime.UtcNow.ToString("o"),appVersion=build.AppVersion,modBuild=build.ModBuild,
                        result=outcome,sources=checks }),new UTF8Encoding(false));
                }
                catch (Exception) { }
            }
        }

        // versions.json beside each latest.json lists the rollback packages. A stale source may omit new entries.
        public Dictionary<string, object> SelectVersion(string version, string lang)
        {
            manifest = null;
            downloaded = null;
            switchingToStable=false;
            var sources = build.Manifests.Select(entry => entry.Split(new[] { '|' }, 2)).ToList();
            var fetching = sources.Select(parts => Task.Run(() => FetchListed(parts[1].Replace("latest.json", "versions.json"), version))).ToArray();
            foreach (var task in fetching)
            {
                var found = task.Result;
                if (found != null && manifest == null) manifest = found;
            }
            if (manifest == null) throw new HostError("offline", "", sources.Select(parts => parts[0]).ToArray());
            if (!Newer(build.AppVersion, version))
            {
                manifest = null;
                throw new HostError("notOlder", "只能回退到比当前旧的版本。");
            }
            var described = Describe(lang);
            described["rollback"] = true;
            described["isolated"] = Newer(FirstSafeSwapVersion, version);
            return described;
        }

        // What the update dialog shows for the version in manifest.
        Dictionary<string, object> Describe(string lang)
        {
            ReadParts();
            var downloads = ((System.Collections.ArrayList)manifest["downloads"]).Cast<Dictionary<string, object>>().ToList();
            var answers = downloads.Select(d => Task.Run(() => Latency((string)d["url"]))).ToArray();
            var sourceAnswers = partSources == null ? new Task<object>[0] : partSources.Select(s => Task.Run(() => Latency(s.Url + partFiles[0].Name))).ToArray();
            Task.WaitAll(answers.Concat(sourceAnswers).Cast<Task>().ToArray());
            var lines = new List<object>();
            if (partSources != null)
            {
                for (var i = 0; i < partSources.Count; i++) partSources[i].Ms = sourceAnswers[i].Result;
                var answered = partSources.Where(s => s.Ms != null).Select(s => (int)s.Ms).ToList();
                lines.Add(new Dictionary<string, object> { { "id", "parts" }, { "ms", answered.Count > 0 ? (object)answered.Min() : null } });
            }
            for (var i = 0; i < downloads.Count; i++)
                lines.Add(new Dictionary<string, object> { { "id", downloads[i]["id"] }, { "ms", answers[i].Result } });
            object notes = new string[0];
            var all = manifest.ContainsKey("notes") ? manifest["notes"] as Dictionary<string, object> : null;
            if (all != null) notes = all.ContainsKey(lang) ? all[lang] : (all.ContainsKey("en") ? all["en"] : notes);
            return new Dictionary<string, object> { { "latest", false }, { "version", manifest["version"] }, { "date", manifest.ContainsKey("date") ? manifest["date"] : "" }, { "size", manifest["size"] }, { "notes", notes }, { "lines", lines } };
        }

        // The manifest's "parts", if it has usable ones. Anything off and the whole-file lines are used instead, as for a
        // release from before parts existed.
        void ReadParts()
        {
            partFiles = null;
            partSources = null;
            try
            {
                var parts = manifest.ContainsKey("parts") ? manifest["parts"] as Dictionary<string, object> : null;
                if (parts == null) return;
                var files = ((System.Collections.ArrayList)parts["files"]).Cast<Dictionary<string, object>>()
                    .Select(f => new PartDownload.Part { Name = (string)f["name"], Size = Convert.ToInt64(f["size"]), Sha256 = ((string)f["sha256"]).ToLowerInvariant() }).ToList();
                var sources = ((System.Collections.ArrayList)parts["sources"]).Cast<Dictionary<string, object>>()
                    .Select(s => new PartDownload.Source { Id = (string)s["id"], Url = (string)s["url"] }).ToList();
                if (files.Count == 0 || sources.Count == 0 || files.Sum(f => f.Size) != Convert.ToInt64(manifest["size"])) return;
                if (files.Any(f => !Regex.IsMatch(f.Name, @"^[\w.-]+$"))) return;
                partFiles = files;
                partSources = sources;
            }
            catch (Exception) { }
        }

        void DownloadParts(Action<long, long, double> progress)
        {
            cancel = false;
            var version = (string)manifest["version"];
            var updates = Paths.In("updates");
            Directory.CreateDirectory(updates);
            foreach (var stale in Directory.GetDirectories(updates, "parts-*"))
                if (Path.GetFileName(stale) != "parts-" + version) try { Directory.Delete(stale, true); } catch (Exception) { }
            var folder = Path.Combine(updates, "parts-" + version);
            new PartDownload(partFiles, partSources, folder, () => cancel, progress).Run();
            var target = Path.Combine(updates, "PhantomGladiator-" + version + ".zip");
            var joined = target + ".part";
            using (var output = File.Create(joined))
                foreach (var file in partFiles)
                    using (var input = File.OpenRead(Path.Combine(folder, file.Name))) input.CopyTo(output);
            if (File.Exists(target)) File.Delete(target);
            File.Move(joined, target);
            downloaded = target;
            try { Directory.Delete(folder, true); } catch (Exception) { }
        }

        // A manifest an update can be installed from (version, size, SHA-256 and download lines), or null.
        static Dictionary<string, object> Fetch(string url, bool fresh=false)
        {
            try
            {
                var found = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(Get(fresh ? FreshUrl(url) : url, 6000));
                return Installable(found) ? found : null;
            }
            catch (Exception) { return null; }
        }

        static Dictionary<string,object> FetchNewestListed(string url)
        {
            try
            {
                if (!url.Contains("latest.json")) return null;
                var data=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(
                    Get(FreshUrl(url.Replace("latest.json","versions.json")),6000));
                var versions=data!=null && data.ContainsKey("versions") ? data["versions"] as System.Collections.ArrayList : null;
                Dictionary<string,object> best=null;
                if (versions!=null) foreach (var version in versions.OfType<Dictionary<string,object>>()) Consider(ref best,version);
                return best;
            }
            catch (Exception) { return null; }
        }

        // The entry for one version in a versions.json, or null.
        static Dictionary<string, object> FetchListed(string url, string version)
        {
            try
            {
                var list = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(Get(url, 6000));
                var versions = list != null && list.ContainsKey("versions") ? list["versions"] as System.Collections.ArrayList : null;
                if (versions == null) return null;
                return versions.OfType<Dictionary<string, object>>().FirstOrDefault(found => Installable(found) && (string)found["version"] == version);
            }
            catch (Exception) { return null; }
        }

        static bool Installable(Dictionary<string, object> found)
        {
            return found != null && found.ContainsKey("version") && found["version"] is string && found.ContainsKey("sha256") && found["sha256"] is string
                && found.ContainsKey("size") && found.ContainsKey("downloads") && found["downloads"] is System.Collections.ArrayList;
        }

        static object Latency(string url)
        {
            try
            {
                var sw = Stopwatch.StartNew();
                var req = (HttpWebRequest)WebRequest.Create(url);
                req.Method = "HEAD";
                req.Timeout = 4000;
                req.UserAgent = "PhantomGladiator";
                using (req.GetResponse()) { }
                return (int)sw.ElapsedMilliseconds;
            }
            catch (Exception) { return null; }
        }

        public void Download(string line, Action<long, long, double> progress)
        {
            if (manifest == null) throw new HostError("offline", "");
            if (line == "parts" && partFiles != null)
            {
                DownloadParts(progress);
                return;
            }
            cancel = false;
            var size = Convert.ToInt64(manifest["size"]);
            var urls = ((System.Collections.ArrayList)manifest["downloads"]).Cast<Dictionary<string, object>>().ToList();
            var pick = urls.FirstOrDefault(d => (string)d["id"] == line) ?? urls.First();
            Directory.CreateDirectory(workDirectory);
            var target = Path.Combine(workDirectory, "PhantomGladiator-" + manifest["version"] + ".zip");
            var part = target + ".part";
            var req = (HttpWebRequest)WebRequest.Create((string)pick["url"]);
            req.UserAgent = "PhantomGladiator";
            req.Timeout = 15000;
            req.ReadWriteTimeout = 30000;
            using (var res = req.GetResponse())
            using (var input = res.GetResponseStream())
            using (var output = File.Create(part))
            {
                var buffer = new byte[81920];
                long done = 0, lastDone = 0;
                var clock = Stopwatch.StartNew();
                var lastTick = 0L;
                int n;
                while ((n = input.Read(buffer, 0, buffer.Length)) > 0)
                {
                    if (cancel) throw new HostError("cancelled", "");
                    if (preview && done + n > size) throw new HostError("verify","内测包超过签名清单中的大小。");
                    output.Write(buffer, 0, n);
                    done += n;
                    if (clock.ElapsedMilliseconds - lastTick >= 200)
                    {
                        var speed = (done - lastDone) * 1000.0 / Math.Max(1, clock.ElapsedMilliseconds - lastTick);
                        progress(done, size, speed);
                        lastTick = clock.ElapsedMilliseconds;
                        lastDone = done;
                    }
                }
                progress(done, size, 0);
            }
            if (File.Exists(target)) File.Delete(target);
            File.Move(part, target);
            downloaded = target;
        }

        public void Cancel() { cancel = true; }

        public void Verify()
        {
            if (downloaded == null) throw new HostError("verify", "");
            string hash;
            using (var sha = SHA256.Create())
            using (var f = File.OpenRead(downloaded))
                hash = BitConverter.ToString(sha.ComputeHash(f)).Replace("-", "").ToLowerInvariant();
            if (hash != ((string)manifest["sha256"]).ToLowerInvariant())
            {
                File.Delete(downloaded);
                downloaded = null;
                throw new HostError("badHash", "下载的文件校验不通过，已删除。请换一条线路重试。");
            }
        }

        // Older executables clean every .old entry at startup. Run them from a fresh directory on rollback.
        string InstallFiles()
        {
            if (downloaded == null) throw new HostError("verify", "");
            var staging = Path.Combine(workDirectory, "staging");
            if (Directory.Exists(staging)) Directory.Delete(staging, true);
            ZipFile.ExtractToDirectory(downloaded, staging);
            var root = Directory.GetFiles(staging, "PhantomGladiator.exe", SearchOption.AllDirectories).Select(Path.GetDirectoryName).FirstOrDefault();
            if (root == null || !Directory.Exists(Path.Combine(root, "app"))) throw new HostError("verify", "更新包内容不完整。");
            var version = (string)manifest["version"];
            var metadata = Path.Combine(root, "app", "version.json");
            var packaged = File.Exists(metadata) ? new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(
                File.ReadAllText(metadata, Encoding.UTF8)) : null;
            object packagedVersion;
            if (packaged == null || !packaged.TryGetValue("appVersion", out packagedVersion) || (packagedVersion as string) != version)
                throw new HostError("verify", "更新包的版本与所选版本不一致。");
            object packagedBuild;
            if (preview && (!packaged.TryGetValue("modBuild", out packagedBuild) || (packagedBuild as string) != (string)manifest["modBuild"]))
                throw new HostError("verify","内测包构建标记与签名清单不一致。");
            if (switchingToStable && (!packaged.TryGetValue("modBuild",out packagedBuild) || (packagedBuild as string)!="v"+version))
                throw new HostError("verify","目标包不是对应的正式构建，未替换当前内测版。");
            if (!preview && manifest.ContainsKey("modBuild")
                && (!packaged.TryGetValue("modBuild",out packagedBuild) || (packagedBuild as string)!=(manifest["modBuild"] as string)))
                throw new HostError("verify","更新包构建标记与正式清单不一致。");
            var installed = Paths.AppDir;
            if(!preview && Newer(version,build.AppVersion) && build.ModBuild=="v"+build.AppVersion &&
                packaged.TryGetValue("modBuild",out packagedBuild) && (packagedBuild as string)=="v"+version &&
                migrationGame!=null && Installer.ModInstalled(migrationGame) && File.Exists(Path.Combine(Paths.Bundle,"hotfix-base.json")))
            {
                var prior=new Hotfix(Paths.Bundle,build.AppVersion);
                if(Installer.InstalledModBuild(migrationGame)==build.ModBuild || prior.UpgradePending)
                    prior.HandOff(Path.Combine(root,"app"),version,Path.Combine(migrationGame.ModDir,"Scripts"));
            }
            try
            {
                if (preview || Newer(FirstSafeSwapVersion, version))
                {
                    var versions = Paths.In("versions");
                    Directory.CreateDirectory(versions);
                    var prefix = preview ? "PhantomGladiator-beta-" : "PhantomGladiator-";
                    installed = Path.Combine(versions, prefix + string.Join(".", Ver(version)) + "-" + Guid.NewGuid().ToString("N"));
                    Directory.Move(root, installed);
                }
                else AppSwap.Apply(root, installed);
            }
            catch (IOException e) { throw new HostError("install", "更新没有完成。\n" + e.Message); }
            return installed;
        }

        public void Install(GameInfo game=null)
        {
            migrationGame=game;
            var installed=InstallFiles();
            try
            {
                Process.Start(new ProcessStartInfo(Path.Combine(installed, "PhantomGladiator.exe"), "--wait-for " + Process.GetCurrentProcess().Id)
                    { UseShellExecute = false, WorkingDirectory = installed });
            }
            catch (Exception e) { throw new HostError("install", "版本已装好，但未能自动打开。可以从此目录运行 " + installed + "\n" + e.Message); }
        }
#endif

        // At start: what the last update set aside, and the updater.exe copy (with the DLLs it needed) that versions
        // before 0.37.6 ran from AppData. Anything still in use is left for the next start.
        public static void CleanUp()
        {
            AppSwap.Cleanup(Paths.AppDir);
            try
            {
                var updates = Paths.In("updates");
                if (!Directory.Exists(updates)) return;
                foreach (var file in Directory.GetFiles(updates, "*.exe").Concat(Directory.GetFiles(updates, "*.dll")))
                    try { File.Delete(file); } catch (Exception) { }
                var staging = Path.Combine(updates, "staging");
                if (Directory.Exists(staging)) try { Directory.Delete(staging, true); } catch (Exception) { }
            }
            catch (Exception) { }
        }
    }

    // ---------- Window ----------
    static class DesktopSkin
    {
        static string FilePath { get { return Paths.In("assistant-background.jpg"); } }
        public static string Load()
        {
            return File.Exists(FilePath) ? "data:image/jpeg;base64," + Convert.ToBase64String(File.ReadAllBytes(FilePath)) : "";
        }
        public static void Clear() { File.Delete(FilePath); }
        public static string Pick(Form owner, bool english)
        {
            using (var dlg = new OpenFileDialog {Title=english ? "Choose a background" : "选择背景图片",
                Filter="PNG / JPEG / BMP|*.png;*.jpg;*.jpeg;*.bmp", CheckFileExists=true})
            {
                if (dlg.ShowDialog(owner)!=DialogResult.OK) return null;
                return Import(dlg.FileName, english);
            }
        }

        internal static string Import(string source, bool english)
        {
            string temp=FilePath+"."+Guid.NewGuid().ToString("N")+".tmp";
            try
            {
                using (var input=File.OpenRead(source))
                {
                    if (input.Length>20*1024*1024) throw new IOException(english ? "Choose an image under 20 MB." : "请选择 20 MB 以内的图片。");
                    using (var image=Image.FromStream(input,true,false))
                    {
                        if ((long)image.Width*image.Height>40000000) throw new IOException(english ? "Image exceeds 40 megapixels." : "图片超过 4000 万像素。");
                        if (image.PropertyIdList.Contains(0x112))
                        {
                            byte[] tag=image.GetPropertyItem(0x112).Value;
                            if(tag.Length>=2)
                            {
                                var rotations=new[]{RotateFlipType.RotateNoneFlipNone,RotateFlipType.RotateNoneFlipX,
                                    RotateFlipType.Rotate180FlipNone,RotateFlipType.Rotate180FlipX,RotateFlipType.Rotate90FlipX,
                                    RotateFlipType.Rotate90FlipNone,RotateFlipType.Rotate270FlipX,RotateFlipType.Rotate270FlipNone};
                                int index=BitConverter.ToUInt16(tag,0)-1;
                                if(index>=0 && index<rotations.Length)image.RotateFlip(rotations[index]);
                            }
                        }
                        double scale=Math.Min(1.0,2048.0/Math.Max(image.Width,image.Height));
                        using (var bmp=new Bitmap(Math.Max(1,(int)(image.Width*scale)),Math.Max(1,(int)(image.Height*scale))))
                        {
                            using(var g=Graphics.FromImage(bmp))
                            {
                                g.Clear(Color.White);
                                g.InterpolationMode=System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                                g.DrawImage(image,new Rectangle(0,0,bmp.Width,bmp.Height));
                            }
                            Directory.CreateDirectory(Paths.Data);
                            bmp.Save(temp,System.Drawing.Imaging.ImageFormat.Jpeg);
                        }
                    }
                }
                if(File.Exists(FilePath)) File.Replace(temp,FilePath,null); else File.Move(temp,FilePath);
                return Load();
            }
            finally { if(File.Exists(temp)) File.Delete(temp); }
        }
    }

    // A shaped native window: gaps have no HWND hit area, including over another process.
    sealed class QuickOverlay : Form
    {
        readonly Label status=new Label();
        readonly Dictionary<string,Button> buttons=new Dictionary<string,Button>();
        readonly System.Windows.Forms.Timer timer=new System.Windows.Forms.Timer {Interval=650};
        readonly Func<Task<Dictionary<string,object>>> snapshot;
        bool reading;
        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr hwnd,int msg,IntPtr wp,IntPtr lp);
        protected override bool ShowWithoutActivation { get { return true; } }
        protected override CreateParams CreateParams { get { var p=base.CreateParams;p.ExStyle|=0x08000000;return p; } }
        public QuickOverlay(bool en, Func<Task<Dictionary<string,object>>> snapshot, Action<string> press)
        {
            this.snapshot=snapshot;FormBorderStyle=FormBorderStyle.None;ShowInTaskbar=false;TopMost=true;
            StartPosition=FormStartPosition.Manual;AutoScaleMode=AutoScaleMode.None;
            status.SetBounds(0,0,214,48);status.BackColor=Color.FromArgb(42,40,37);status.ForeColor=Color.White;
            status.Padding=new Padding(8,0,6,0);status.TextAlign=ContentAlignment.MiddleLeft;status.AutoEllipsis=true;
            status.Text=en?"Connecting…":"读取战场中…";status.Cursor=Cursors.SizeAll;
            status.MouseDown+=(s,e)=>{if(e.Button==MouseButtons.Left){ReleaseCapture();SendMessage(Handle,0xA1,(IntPtr)2,IntPtr.Zero);}};
            Controls.Add(status);
            string[] keys={"summon","start","recall","stop","return"};
            string[] labels=en?new[]{"Summon","Fight","Recall","Clear","Full app"}:new[]{"召唤","开战","召回","清场","返回助手"};
            int x=status.Right+6;
            for(int i=0;i<keys.Length;i++)
            {
                string key=keys[i];var button=new Button {Text=labels[i],FlatStyle=FlatStyle.Flat,TabStop=false,
                    BackColor=key=="return"?Color.FromArgb(129,46,37):Color.FromArgb(56,54,51),ForeColor=Color.White,
                    Enabled=key=="return"};
                button.FlatAppearance.BorderSize=0;button.SetBounds(x,6,key=="stop"?(en?108:84):(en?72:64),36);
                button.Click+=(s,e)=>{if(key=="return")Close();else press(key);};
                Controls.Add(button);buttons.Add(key,button);x=button.Right+6;
            }
            ClientSize=new Size(x-6,48);
            var mask=new Region();mask.MakeEmpty();foreach(Control c in Controls)mask.Union(c.Bounds);Region=mask;
            timer.Tick+=async(s,e)=>await RefreshState();Shown+=async(s,e)=>{timer.Start();await RefreshState();};
        }
        async Task RefreshState()
        {
            if(reading || IsDisposed)return;reading=true;
            try
            {
                var data=await snapshot();if(IsDisposed)return;
                object value;status.Text=data!=null && data.TryGetValue("text",out value)?Convert.ToString(value):"…";
                if(data!=null && data.TryGetValue("stopLabel",out value))buttons["stop"].Text=Convert.ToString(value);
                foreach(var pair in buttons) if(pair.Key!="return")
                    pair.Value.Enabled=data!=null && data.TryGetValue(pair.Key,out value) && true.Equals(value);
            }
            catch { if(!IsDisposed)foreach(var p in buttons)if(p.Key!="return")p.Value.Enabled=false; }
            finally {reading=false;}
        }
        protected override void Dispose(bool disposing){if(disposing)timer.Dispose();base.Dispose(disposing);}
    }

    sealed class MainForm : Form
    {
        readonly WebView2 web = new WebView2();
        readonly Backend backend = new Backend();
        readonly Settings settings = Settings.Load();
        readonly BuildInfo build = BuildInfo.Load();
        readonly UpdateClient updates;
        bool updateTransfer;
#if !NEXUS
        bool betaChecking;
        BetaOffer betaOffer;
        readonly Hotfix hotfix;
        Hotfix.Manifest appliedHotfix;
        CancellationTokenSource hotfixRequest;
        DateTime hotfixDue=DateTime.MinValue;
        int hotfixFailures;
        bool hotfixRecovery;
        bool upgradePending;
        string fullSync="";
        string hotfixStatus="idle";
#endif
        readonly System.Windows.Forms.Timer gameTimer = new System.Windows.Forms.Timer { Interval = 3000 };
        readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 16 * 1024 * 1024 };
        GameInfo game;
        bool gameRunning, gameFilesBusy;
        string lang = "zh";
        QuickOverlay overlay;
        bool shuttingDown;
        void ShowOverlay(bool english)
        {
            if(overlay!=null)return;
            var screen=Screen.FromControl(this).WorkingArea;
            var hud=new QuickOverlay(english,async ()=>{
                string state=await web.CoreWebView2.ExecuteScriptAsync("window.PGHud && PGHud.state()");
                return json.Deserialize<Dictionary<string,object>>(state);
            },async action=>{
                try {
                    if(action=="stop" && overlay!=null)overlay.Close();
                    await web.CoreWebView2.ExecuteScriptAsync("window.PGHud && PGHud.press("+json.Serialize(action)+")");
                } catch(Exception ex){Debug.WriteLine(ex.Message);}
            });
            overlay=hud;hud.Location=new Point(screen.Left+Math.Max(0,(screen.Width-hud.Width)/2),screen.Top+16);
            if(settings.OverlayLocation.HasValue){
                var pos=settings.OverlayLocation.Value;
                var area=Screen.FromPoint(pos).WorkingArea;
                hud.Location=new Point(Math.Max(area.Left,Math.Min(pos.X,area.Right-hud.Width)),
                    Math.Max(area.Top,Math.Min(pos.Y,area.Bottom-hud.Height)));
            }
            hud.Move += (s,e)=>settings.OverlayLocation=hud.Location;
            hud.FormClosing += (s,e)=>{settings.OverlayLocation=hud.Location;try{settings.Save();}catch(IOException ex){Debug.WriteLine(ex.Message);}};
            hud.FormClosed+=(s,e)=>{overlay=null;if(!shuttingDown){Show();Activate();Post(new Dictionary<string,object>{{"event","overlayClosed"}});}};
            hud.Show();Hide();
        }

        public MainForm()
        {
            updates = new UpdateClient(build);
#if !NEXUS
            hotfix=new Hotfix(Paths.Bundle,build.AppVersion);
            try
            {
                hotfixRecovery=hotfix.Pending;upgradePending=hotfix.UpgradePending;
                if(upgradePending)fullSync="pending";
                appliedHotfix=hotfix.State().release;
            }
            catch(Exception){hotfixStatus="error";}
#endif
            Text = "斗蛐蛐 · 影之刃零";
            Name = "PhantomGladiator.MainForm";
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch (Exception) { }
            var area = Screen.PrimaryScreen.WorkingArea;
            Size = new Size(Math.Min(1440, (int)(area.Width * 0.9)), Math.Min(900, (int)(area.Height * 0.9)));
            MinimumSize = new Size(960, 640);
            StartPosition = FormStartPosition.CenterScreen;
            BackColor = Color.FromArgb(243, 241, 236);
            web.Dock = DockStyle.Fill;
            web.DefaultBackgroundColor = BackColor;
            Controls.Add(web);
            Resize += (s, e) => { web.Visible = WindowState != FormWindowState.Minimized; };
            game = GameLocator.FromPath(settings.GamePath);
            if (game == null)
            {
                game = GameLocator.Detect();
                if (game != null) { settings.GamePath = game.Root; settings.Save(); }
            }
            gameTimer.Tick += (s, e) =>
            {
#if !NEXUS
                TickHotfix();
#endif
                if (WindowState == FormWindowState.Minimized) return;
                var running = GameLocator.Running(game);
                if (running == gameRunning) return;
                gameRunning = running;
                Post(new Dictionary<string, object> { { "event", "gameRunning" }, { "running", running } });
            };
        }

        protected override async void OnLoad(EventArgs e)
        {
            base.OnLoad(e);
            try
            {
                var env = await CoreWebView2Environment.CreateAsync(null, Paths.In("WebView2"));
                await web.EnsureCoreWebView2Async(env);
            }
            catch (WebView2RuntimeNotFoundException)
            {
                bool english = !System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName.Equals("zh", StringComparison.OrdinalIgnoreCase);
                if (MessageBox.Show(english ? "Microsoft WebView2 Runtime is required. Select OK to open the official download page." : "需要先安装微软的 WebView2 运行库（Windows 10/11 一般自带）。\n点“确定”打开微软官方下载页。", english ? "Phantom Gladiator" : "斗蛐蛐", MessageBoxButtons.OKCancel, MessageBoxIcon.Information) == DialogResult.OK)
                    OpenExternal("https://go.microsoft.com/fwlink/p/?LinkId=2124703");
                Close();
                return;
            }
            var core = web.CoreWebView2;
            core.Settings.AreDevToolsEnabled = Environment.GetEnvironmentVariable("PG_DEVTOOLS") == "1";
            core.Settings.AreDefaultContextMenusEnabled = core.Settings.AreDevToolsEnabled;
            core.Settings.IsStatusBarEnabled = false;
            core.Settings.IsZoomControlEnabled = false;
            core.DocumentTitleChanged += (s, a) => { if (!string.IsNullOrEmpty(core.DocumentTitle)) Text = core.DocumentTitle; };
            core.NewWindowRequested += (s, a) => { a.Handled = true; OpenExternal(a.Uri); };
            core.NavigationStarting += (s, a) =>
            {
                var uri = a.Uri ?? "";
                if (uri.StartsWith("http://127.0.0.1:" + backend.Port + "/") || uri.StartsWith("data:") || uri.StartsWith("about:")) return;
                a.Cancel = true;
                OpenExternal(uri);
            };
            core.WebMessageReceived += OnMessage;
            await core.AddScriptToExecuteOnDocumentCreatedAsync(UiState.LoadScript());
            gameRunning = GameLocator.Running(game);
            gameTimer.Start();
            await StartBackend();
        }

        string RuntimeDir()
        {
            if (game != null && (Installer.ModInstalled(game) || Directory.Exists(game.RuntimeDir))) return game.RuntimeDir;
            // Before the mod is in the game folder the page still needs a backend to load from.
            var fallback = Paths.In("Runtime");
            Directory.CreateDirectory(fallback);
            return fallback;
        }

        async Task StartBackend()
        {
            var runtime = RuntimeDir();
            var ok = await Task.Run(() => backend.Start(runtime));
            if (ok) { web.CoreWebView2.Navigate("http://127.0.0.1:" + backend.Port + "/"); return; }
            var busy = backend.LastError.Contains("已有面板后端");
            ShowError(busy ? "另一个斗蛐蛐助手或开发面板正在使用这份游戏数据。请先关闭它，再点“重试”。" : "助手后台没能启动。可以点“重试”；如果一直这样，请把下面的信息发给作者。",
                busy ? "" : backend.LastError);
        }

        // The backend is down, so this page cannot come from it.
        void ShowError(string message, string detail)
        {
            var html = "<!doctype html><meta charset=utf-8><body style=\"margin:0;font:14px/1.6 'Microsoft YaHei UI',sans-serif;background:#f3f1ec;color:#2a2620;display:grid;place-items:center;height:100vh\">"
                + "<div style=\"max-width:560px;padding:32px;background:#fff;border-radius:16px;box-shadow:0 8px 30px rgba(0,0,0,.08)\"><h2 style=\"margin:0 0 8px\">斗蛐蛐助手</h2><p>" + WebUtility.HtmlEncode(message) + "</p>"
                + (detail.Length > 0 ? "<pre style=\"white-space:pre-wrap;font-size:12px;background:#f6f4f0;padding:12px;border-radius:8px;max-height:200px;overflow:auto\">" + WebUtility.HtmlEncode(detail) + "</pre>" : "")
                + "<button onclick=\"chrome.webview.postMessage({id:0,method:'retry'})\" style=\"font:inherit;padding:8px 18px;border:0;border-radius:10px;background:#b5372a;color:#fff;cursor:pointer\">重试</button></div>";
            web.CoreWebView2.NavigateToString(html);
        }

        // Install and download report progress from worker threads. WebView2 may only be touched on the UI
        // thread ("CoreWebView2 can only be accessed from the UI thread"), even to check it, so a message from
        // any other thread is handed to the UI thread first.
        void Post(Dictionary<string, object> message)
        {
            if (InvokeRequired)
            {
                // Throws (ObjectDisposedException is one) once the window is closing; the message is dropped then.
                try { BeginInvoke((Action)(() => Post(message))); } catch (InvalidOperationException) { }
                return;
            }
            if (IsDisposed || web.IsDisposed || web.CoreWebView2 == null) return;
            web.CoreWebView2.PostWebMessageAsJson(json.Serialize(message));
        }

        void Progress(string task, Dictionary<string, object> data)
        {
            data["event"] = "progress";
            data["task"] = task;
            Post(data);
        }

        async void OnMessage(object sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            Dictionary<string, object> m;
            try { m = json.Deserialize<Dictionary<string, object>>(e.WebMessageAsJson); } catch (Exception) { return; }
            var id = m.ContainsKey("id") ? m["id"] : 0;
            var method = m.ContainsKey("method") ? m["method"] as string : "";
            if ((method=="loadSkin" || method=="pickSkin" || method=="clearSkin" || method=="showOverlay" || method=="setHotfix") &&
                !e.Source.StartsWith("http://127.0.0.1:"+backend.Port+"/",StringComparison.OrdinalIgnoreCase)) return;
            var p = m.ContainsKey("params") ? m["params"] as Dictionary<string, object> : null;
            if (p == null) p = new Dictionary<string, object>();
            try
            {
                var result = await Dispatch(method, p);
                Post(new Dictionary<string, object> { { "reply", id }, { "ok", true }, { "result", result } });
            }
            catch (Exception ex)
            {
                var he = ex as HostError;
                Post(new Dictionary<string, object> { { "reply", id }, { "ok", false }, { "error", new Dictionary<string, object> {
                    { "code", he != null ? he.Code : "host" }, { "message", ex.Message }, { "tried", he != null && he.Tried != null ? he.Tried : new string[0] } } } });
            }
        }

        Dictionary<string, object> GameDict(GameInfo g)
        {
            return new Dictionary<string, object> { { "path", g.Root }, { "store", "Steam" }, { "build", g.Build }, { "appId", g.AppId } };
        }

        void BeginUpdateTransfer()
        {
            if (updateTransfer || gameFilesBusy) throw new HostError("updateBusy","另一个更新或模组文件操作正在进行。");
            updateTransfer=true;
        }

        async Task<object> InstallAndRestart(UpdateClient client)
        {
            if (gameFilesBusy) throw new HostError("gameFilesBusy", "另一个模组文件操作正在进行。");
            if (gameRunning || (game!=null && GameLocator.Running(game)))
                throw new HostError("gameRunning","请先关闭游戏再更新。");
            var runtime=backend.Runtime;
            backend.Stop();
            Exception failed=null;
            var selectedGame=game;
            try { await Task.Run(() => client.Install(selectedGame)); }
            catch (Exception error) { failed=error; }
            if (failed!=null)
            {
                if (!string.IsNullOrEmpty(runtime)) await Task.Run(() => backend.Start(runtime));
                throw failed;
            }
            BeginInvoke((Action)Close);
            return null;
        }

#if !NEXUS
        object HotfixState()
        {
            return new { supported=true,acknowledged=settings.HotfixAcknowledged,enabled=settings.HotfixEnabled,
                revision=appliedHotfix!=null?appliedHotfix.revision:0,fullSync=fullSync,
                status=settings.HotfixAcknowledged && !settings.HotfixEnabled?"disabled":hotfixStatus,
                notes=appliedHotfix!=null?appliedHotfix.notes:new Dictionary<string,string[]>() };
        }
        string InstalledScripts(GameInfo g)
        {
            if(g==null)return null;
            var path=Path.Combine(g.ModDir,"Scripts");
            if(!Directory.Exists(path))return null;
            if(Installer.InstalledModBuild(g)!=build.ModBuild)throw new Hotfix.Deferred();
            return path;
        }
        async Task RecoverHotfix()
        {
            if(gameFilesBusy || updateTransfer || GameLocator.Running(null))
                throw new HostError("gameFilesBusy","脚本更新正在等待安全恢复。");
            gameFilesBusy=true;var g=game;
            try
            {
                await Task.Run(()=>{
                    string scripts=g==null?null:Path.Combine(g.ModDir,"Scripts");
                    var original=hotfix.JournalGame();
                    if(original!=null && Hotfix.DefinitelyMissing(original))scripts=null;
                    else if(original!=null && !String.Equals(original,scripts,StringComparison.OrdinalIgnoreCase))
                    {
                        var old=GameLocator.FromPath(original);
                        if(old==null || !String.Equals(Path.Combine(old.ModDir,"Scripts"),original,StringComparison.OrdinalIgnoreCase))throw new Hotfix.Deferred();
                        scripts=Path.Combine(old.ModDir,"Scripts");
                    }
                    hotfix.Recover(scripts,()=>GameLocator.Running(null));
                });
                hotfixRecovery=false;appliedHotfix=hotfix.State().release;
            }
            finally {gameFilesBusy=false;}
        }
        async void TickHotfix()
        {
            if(shuttingDown || hotfixRequest!=null || gameFilesBusy || updateTransfer || DateTime.UtcNow<hotfixDue ||
                build.ModBuild!="v"+build.AppVersion || (!upgradePending && !hotfixRecovery && !Hotfix.MayCheck(build.AppVersion,build.ModBuild,settings.HotfixAcknowledged,settings.HotfixEnabled)))return;
            var cancel=new CancellationTokenSource();hotfixRequest=cancel;var token=cancel.Token;
            try
            {
                if(hotfix.Pending)await RecoverHotfix();
                if(upgradePending)
                {
                    var selected=game;
                    if(selected==null || GameLocator.Running(null))throw new Hotfix.Deferred();
                    gameFilesBusy=true;
                    try { fullSync=await Task.Run(()=>hotfix.SyncUpgrade(Path.Combine(selected.ModDir,"Scripts"),()=>GameLocator.Running(null)))?"applied":""; }
                    finally {gameFilesBusy=false;}
                    upgradePending=false;hotfixFailures=0;
                }
                if(!Hotfix.MayCheck(build.AppVersion,build.ModBuild,settings.HotfixAcknowledged,settings.HotfixEnabled))return;
                var g=game;
                if(GameLocator.Running(null) || g!=null && !String.IsNullOrEmpty(g.Build) && g.Build!=build.VerifiedGameBuild)throw new Hotfix.Deferred();
                hotfixStatus="checking";
                var plan=await Task.Run(()=>{
                    if(!Hotfix.NetworkAllowed())throw new Hotfix.Deferred();
                    return hotfix.Prepare(token);
                });
                token.ThrowIfCancellationRequested();
                if(shuttingDown || !settings.HotfixEnabled || game!=g || gameFilesBusy || updateTransfer)throw new Hotfix.Deferred();
                bool changed=false;
                if(plan!=null)
                {
                    gameFilesBusy=true;
                    try
                    {
                        changed=await Task.Run(()=>{
                            if(!Hotfix.NetworkAllowed())throw new Hotfix.Deferred();
                            return hotfix.Apply(plan,InstalledScripts(g),()=>GameLocator.Running(null),token,Hotfix.NetworkAllowed);
                        });
                    }
                    finally {gameFilesBusy=false;}
                    appliedHotfix=hotfix.State().release;
                }
                hotfixStatus=changed?"applied":"current";hotfixFailures=0;hotfixDue=DateTime.UtcNow.AddMinutes(30);
            }
            catch(Exception ex)
            {
                try {hotfixRecovery=hotfix.Pending;} catch(Exception){hotfixRecovery=true;}
                if(!token.IsCancellationRequested)
                {
                    if(upgradePending)fullSync=ex is Hotfix.Deferred?"pending":ex is Hotfix.Changed?"localChanges":"error";
                    if(ex is Hotfix.Deferred){hotfixStatus="deferred";hotfixDue=DateTime.UtcNow.AddSeconds(15);}
                    else
                    {
                        hotfixStatus=ex is Hotfix.Changed?"localChanges":"error";
                        hotfixFailures=Math.Min(7,hotfixFailures+1);hotfixDue=DateTime.UtcNow.AddMinutes(Math.Min(60,1<<(hotfixFailures-1)));
                    }
                }
            }
            finally
            {
                hotfixRequest=null;cancel.Dispose();
                if(!shuttingDown && (!String.IsNullOrEmpty(fullSync) || settings.HotfixAcknowledged && settings.HotfixEnabled))
                    Post(new Dictionary<string,object>{{"event","hotfix"},{"state",HotfixState()}});
            }
        }
#endif
        async Task<object> Dispatch(string method, Dictionary<string, object> p)
        {
#if !NEXUS
            if ((method=="install" || method=="uninstall" || method=="launchGame" || method=="setGamePath" ||
                 method=="installUpdate" || method=="installBeta") && hotfix.Pending)
                await RecoverHotfix();
#endif
            switch (method)
            {
                case "loadSkin": return DesktopSkin.Load();
                case "pickSkin": return DesktopSkin.Pick(this,p.ContainsKey("lang") && Convert.ToString(p["lang"]).StartsWith("en"));
                case "clearSkin": DesktopSkin.Clear();return "";
                case "showOverlay": ShowOverlay(p.ContainsKey("lang") && Convert.ToString(p["lang"]).StartsWith("en"));return true;
                case "retry":
                    await StartBackend();
                    return null;
                case "info":
                    var info=new Dictionary<string, object> { { "appVersion", build.AppVersion }, { "modBuild", build.ModBuild }, { "channel", BuildInfo.Channel }, { "gamePath", game != null ? game.Root : "" }, { "gameRunning", gameRunning } };
#if !NEXUS
                    info["hotfix"]=HotfixState();
#endif
                    return info;
#if !NEXUS
                case "setHotfix":
                    object enabled;
                    if (!p.TryGetValue("enabled",out enabled) || !(enabled is bool)) throw new HostError("hotfixSettings","热修设置无效。");
                    bool oldEnabled=settings.HotfixEnabled, oldAck=settings.HotfixAcknowledged;
                    settings.HotfixAcknowledged=true;settings.HotfixEnabled=(bool)enabled;
                    try { settings.Save(); } catch { settings.HotfixEnabled=oldEnabled;settings.HotfixAcknowledged=oldAck;throw; }
                    if(hotfixRequest!=null)hotfixRequest.Cancel();
                    hotfixDue=DateTime.MinValue;hotfixFailures=0;
                    hotfixStatus=settings.HotfixEnabled?"idle":"disabled";
                    return HotfixState();
#endif
                case "detectGame":
                {
                    var found = await Task.Run(() => GameLocator.Detect());
                    if (found == null) throw new HostError("notFound", "");
                    return GameDict(found);
                }
                case "pickFolder":
                    using (var dialog = new FolderBrowserDialog { Description = p.ContainsKey("lang") && string.Equals(p["lang"] as string, "en", StringComparison.OrdinalIgnoreCase) ? "Select the Phantom Blade Zero installation folder (the one containing platform\\steam\\PBZ.exe)." : "选择《影之刃零》的安装文件夹（里面有 platform\\steam\\PBZ.exe）", ShowNewFolderButton = false })
                        return dialog.ShowDialog(this) == DialogResult.OK ? dialog.SelectedPath : null;
                case "pickAudio":
                    bool englishAudio = p.ContainsKey("lang") && string.Equals(p["lang"] as string, "en", StringComparison.OrdinalIgnoreCase);
                    using(var dialog=new OpenFileDialog { Title=englishAudio ? "Choose local boss music" : "选择 BOSS 本地音乐",Filter=(englishAudio ? "Audio files" : "音频文件")+"|*.mp3;*.wav;*.flac;*.aac;*.m4a;*.ogg;*.opus;*.wma;*.aiff;*.ape;*.alac;*.mka;*.ac3;*.amr|"+(englishAudio ? "All files" : "所有文件")+"|*.*",CheckFileExists=true,Multiselect=false })
                        return dialog.ShowDialog(this)==DialogResult.OK ? dialog.FileName : null;
                case "setGamePath":
                {
                    if (gameFilesBusy) throw new HostError("gameFilesBusy", "另一个模组文件操作正在进行。");
                    var g = GameLocator.FromPath(p.ContainsKey("path") ? p["path"] as string : "");
                    if (g == null) throw new HostError("notGame", "");
                    var restart = game == null || !string.Equals(g.Root, game.Root, StringComparison.OrdinalIgnoreCase);
                    game = g;
                    settings.GamePath = g.Root;
                    settings.Save();
                    if (restart && backend.Runtime != RuntimeDir()) await StartBackend();
                    return GameDict(g);
                }
                case "components":
                    return await Task.Run(() => Installer.Components(game, build));
                case "install":
                {
                    if (game == null) throw new HostError("notGame", "");
                    if (gameFilesBusy || updateTransfer) throw new HostError("gameFilesBusy", "另一个模组文件操作正在进行。");
                    var g = game;
                    gameFilesBusy = true;
                    try
                    {
                        await Task.Run(() => Installer.Install(g, (step, ratio) => Progress("install", new Dictionary<string, object> { { "step", step }, { "ratio", ratio } })));
                        if (backend.Runtime != RuntimeDir()) await StartBackend();
                        return null;
                    }
                    finally { gameFilesBusy = false; }
                }
                case "uninstall":
                {
                    if (gameFilesBusy || updateTransfer) throw new HostError("gameFilesBusy", "另一个模组文件操作正在进行。");
                    var g = game;
                    object path;
                    if (g == null || !p.TryGetValue("path", out path) || !string.Equals(path as string, g.Root, StringComparison.OrdinalIgnoreCase))
                        throw new HostError("uninstallGameChanged", "游戏目录已变更，请重新打开卸载窗口。");
                    gameFilesBusy = true;
                    try
                    {
                        var backup = await Task.Run(() => Installer.Uninstall(g));
                        return new Dictionary<string, object> { { "backup", backup } };
                    }
                    finally { gameFilesBusy = false; }
                }
                case "launchGame":
                    if (gameFilesBusy) throw new HostError("gameFilesBusy", "另一个模组文件操作正在进行。");
                    if (game == null) throw new HostError("notGame", "");
                    if (game.AppId.Length > 0) OpenExternal("steam://rungameid/" + game.AppId);
                    else Process.Start(new ProcessStartInfo(Path.Combine(game.SteamDir, "PBZ.exe")) { WorkingDirectory = game.SteamDir });
                    return null;
                case "openFolder":
                    Process.Start("explorer.exe", "\"" + (Installer.ModInstalled(game) ? game.RuntimeDir : Paths.Data) + "\"");
                    return null;
                case "exportReport":
                    return await Task.Run(() => ExportReport());
#if !NEXUS
                case "betaInstallation":
                    return ManualBeta.InstallationId();
                case "checkBeta":
                {
                    if (updateTransfer || betaChecking) throw new HostError("updateBusy","另一个更新操作正在进行。");
                    betaChecking=true;
                    betaOffer=null;
                    try
                    {
                        var code=p.ContainsKey("code") ? p["code"] as string : null;
                        betaOffer=await Task.Run(() => new ManualBeta().Check(code,ManualBeta.InstallationId(),DateTimeOffset.UtcNow.ToUnixTimeSeconds()));
                        return betaOffer.Describe();
                    }
                    finally { betaChecking=false; }
                }
                case "installBeta":
                {
                    var offer=betaOffer;
                    if (offer==null || !p.ContainsKey("id") || p["id"] as string!=offer.Id ||
                        DateTimeOffset.UtcNow.ToUnixTimeSeconds()>=offer.Expires)
                        throw new HostError("betaOffer","请重新检查指定内测版。");
                    if (gameRunning || (game!=null && GameLocator.Running(game)))
                        throw new HostError("gameRunning","请先关闭游戏再安装内测版。");
                    BeginUpdateTransfer();
                    try
                    {
                        var preview=new UpdateClient(build,true);
                        preview.UseBetaOffer(offer);
                        await Task.Run(() => {
                            preview.Download("github",(done,total,speed)=>{});
                            preview.Verify();
                        });
                        if (DateTimeOffset.UtcNow.ToUnixTimeSeconds()>=offer.Expires)
                            throw new HostError("betaOffer","内测授权已到期，请重新检查。");
                        return await InstallAndRestart(preview);
                    }
                    finally { updateTransfer=false; }
                }
#endif
                case "checkUpdate":
                    if (updateTransfer) throw new HostError("updateBusy","另一个更新操作正在进行。");
                    if (p.ContainsKey("lang")) lang = p["lang"] as string ?? lang;
                    return await Task.Run(() => updates.Check(lang, !(p.ContainsKey("silent") && p["silent"] is bool && (bool)p["silent"])));
                case "selectVersion":
                    if (updateTransfer) throw new HostError("updateBusy","另一个更新操作正在进行。");
                    if (p.ContainsKey("lang")) lang = p["lang"] as string ?? lang;
                    var wanted = p.ContainsKey("version") ? p["version"] as string : null;
                    return await Task.Run(() => updates.SelectVersion(wanted, lang));
                case "downloadUpdate":
                {
                    var line = p.ContainsKey("line") ? p["line"] as string : "";
                    BeginUpdateTransfer();
                    try
                    {
                        await Task.Run(() => updates.Download(line, (done, total, speed) =>
                            Progress("download", new Dictionary<string, object> { { "done", done }, { "total", total }, { "speed", speed } })));
                        return null;
                    }
                    finally { updateTransfer=false; }
                }
                case "cancelDownload":
                    updates.Cancel();
                    return null;
                case "verifyUpdate":
                    BeginUpdateTransfer();
                    try { await Task.Run(() => updates.Verify()); return null; }
                    finally { updateTransfer=false; }
                case "installUpdate":
                    BeginUpdateTransfer();
                    try { return await InstallAndRestart(updates); }
                    finally { updateTransfer=false; }
                case "saveUiState":
                    UiState.Save(p.ContainsKey("state") ? p["state"] as Dictionary<string, object> : null);
                    return null;
                case "restart":
                    Process.Start(new ProcessStartInfo(Application.ExecutablePath, "--wait-for " + Process.GetCurrentProcess().Id) { UseShellExecute = false });
                    BeginInvoke((Action)Close);
                    return null;
                default:
                    throw new HostError("unknown", method);
            }
        }

        // Logs the author needs to look into a problem, zipped onto the desktop.
        internal static ZipArchive CreateReportArchive(string directory, DateTime time, out string target)
        {
            var prefix = Path.Combine(directory, "斗蛐蛐诊断-" + time.ToString("yyyyMMdd-HHmmss"));
            for (var index = 0; index < 1000; index++)
            {
                target = prefix + (index == 0 ? "" : "-" + index) + ".zip";
                try { return ZipFile.Open(target, ZipArchiveMode.Create); }
                catch (IOException error)
                {
                    var code = error.HResult & 0xffff;
                    if ((code != 80 && code != 183 && code != 32) || !File.Exists(target)) throw;
                }
            }
            throw new IOException("同一时间的诊断报告过多，请稍后再导出。");
        }

        string ExportReport()
        {
            var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            string target;
            using (var zip = CreateReportArchive(desktop, DateTime.Now, out target))
            {
                Action<string, string> add = (file, name) =>
                {
                    if (!File.Exists(file)) return;
                    using (var src = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (var dst = zip.CreateEntry(name).Open())
                        src.CopyTo(dst);
                };
                add(Paths.In("logs", "backend.log"), "backend.log");
                add(Paths.In("update-check.json"), "update-check.json");
                using (var w = new StreamWriter(zip.CreateEntry("app.txt").Open(), new UTF8Encoding(false)))
                    w.Write("app " + build.AppVersion + " " + BuildInfo.Channel + "\r\nmod " + build.ModBuild + "\r\ngame " + (game != null ? game.Root + " build " + game.Build : "not found") + "\r\nwindows " + Environment.OSVersion + "\r\n");
                if (game != null)
                {
                    add(Path.Combine(game.Ue4ssDir, "UE4SS.log"), "UE4SS.log");
                    foreach (var name in new[] { "status.tsv", "ack.tsv", "command-journal.tsv", "function-keybinds-state.tsv", "spawn-attempts.tsv",
                        "ai-params-settings.tsv", "unit-rules.tsv", "function-keybinds.tsv", "unit-keybinds.tsv",
                        "monster-pools.tsv", "monster-pools-state.tsv", "spawn-level-settings.tsv", "summon-queue-settings.tsv", "offcombat-regen.tsv", "battle-music.tsv" })
                        add(Path.Combine(game.RuntimeDir, name), "Runtime/" + name);
                    if (Directory.Exists(game.RuntimeDir))
                        foreach (var run in Directory.GetFiles(game.RuntimeDir, "run-*.log").OrderByDescending(f => f).Take(2))
                            add(run, "Runtime/" + Path.GetFileName(run));
                }
            }
            return target;
        }

        static void OpenExternal(string uri)
        {
            if (uri == null) return;
            if (!(uri.StartsWith("https://") || uri.StartsWith("http://") || uri.StartsWith("steam://") ||
                uri.Equals("mailto:lingyi01525@gmail.com", StringComparison.OrdinalIgnoreCase))) return;
            try { Process.Start(new ProcessStartInfo(uri) { UseShellExecute = true }); } catch (Exception) { }
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            shuttingDown=true;if(overlay!=null)overlay.Close();
#if !NEXUS
            if(hotfixRequest!=null)hotfixRequest.Cancel();
#endif
            gameTimer.Stop();
            backend.Dispose();
            base.OnFormClosing(e);
        }
    }

    static class Native
    {
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attributes, string name);
        [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int infoClass, ref ExtendedLimits info, int length);
        [DllImport("kernel32.dll")] public static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd, int cmd);

        [StructLayout(LayoutKind.Sequential)]
        struct BasicLimits { public long PerProcessUserTimeLimit, PerJobUserTimeLimit; public uint LimitFlags; public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize; public uint ActiveProcessLimit; public UIntPtr Affinity; public uint PriorityClass, SchedulingClass; }
        [StructLayout(LayoutKind.Sequential)]
        struct IoCounters { public ulong ReadOperationCount, WriteOperationCount, OtherOperationCount, ReadTransferCount, WriteTransferCount, OtherTransferCount; }
        [StructLayout(LayoutKind.Sequential)]
        struct ExtendedLimits { public BasicLimits Basic; public IoCounters Io; public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed; }

        // The backend dies with this window even if the window crashes.
        public static IntPtr CreateKillOnCloseJob()
        {
            var job = CreateJobObject(IntPtr.Zero, null);
            var info = new ExtendedLimits();
            info.Basic.LimitFlags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            if (!SetInformationJobObject(job, 9, ref info, Marshal.SizeOf(typeof(ExtendedLimits)))) throw new Win32Exception();
            return job;
        }

        public static void FocusWindow(string name)
        {
            foreach (var p in Process.GetProcessesByName(Process.GetCurrentProcess().ProcessName))
            {
                if (p.Id == Process.GetCurrentProcess().Id || p.MainWindowHandle == IntPtr.Zero) continue;
                ShowWindow(p.MainWindowHandle, 9);
                SetForegroundWindow(p.MainWindowHandle);
            }
        }
    }

    sealed class Win32Exception : Exception { }
}
