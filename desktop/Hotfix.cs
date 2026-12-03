#if !NEXUS
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace PhantomGladiator
{
    // Each revision is cumulative against the Lua bytes shipped in this build. The manifest cannot supply URLs or paths.
    sealed class Hotfix
    {
        const int ManifestLimit=131072, FileLimit=4*1024*1024, TotalLimit=32*1024*1024;
        const string Repo="https://raw.githubusercontent.com/LingYi-Liang/PhantomGladiator/";
        public const string Feed=Repo+"main/release/safe/hotfix.json";
        static readonly UTF8Encoding Utf8=new UTF8Encoding(false,true);
        readonly string bundle,payload,version;
        readonly Func<Uri,int,CancellationToken,byte[]> fetch;
        string Ledger { get { return Path.Combine(bundle,"hotfix-state.json"); } }
        string Journal { get { return Path.Combine(bundle,"hotfix-pending.json"); } }

        internal class Entry
        {
            public string name { get;set; }
            public string baseSha256 { get;set; }
            public string sha256 { get;set; }
            public int size { get;set; }
        }
        internal class Manifest
        {
            public int schema { get;set; }
            public string baseVersion { get;set; }
            public int revision { get;set; }
            public string commit { get;set; }
            public Dictionary<string,string[]> notes { get;set; }
            public Entry[] files { get;set; }
        }
        internal class Change
        {
            public string name { get;set; }
            public bool game { get;set; }
            public string before { get;set; }
            public string after { get;set; }
        }
        internal class Transaction
        {
            public string id { get;set; }
            public string baseVersion { get;set; }
            public string gameScripts { get;set; }
            public List<Change> changes { get;set; }
        }
        internal class Receipt
        {
            public string id { get;set; }
            public Manifest release { get;set; }
        }
        internal class UpgradeSource
        {
            public string id {get;set;}
            public string from {get;set;}
            public string to {get;set;}
            public string installed {get;set;}
            public Dictionary<string,string> original {get;set;}
            public Dictionary<string,string> hot {get;set;}
        }
        internal class Plan
        {
            public Manifest Release;
            public Dictionary<string,byte[]> Bytes=new Dictionary<string,byte[]>(StringComparer.Ordinal);
        }
        internal class Changed : Exception {}
        internal class Deferred : Exception {}
        static JavaScriptSerializer Json() { return new JavaScriptSerializer {MaxJsonLength=512*1024,RecursionLimit=12}; }
        static void Require(bool ok) { if(!ok)throw new InvalidDataException("Invalid hotfix metadata or content."); }
        internal static string Hash(byte[] bytes)
        {
            using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(bytes)).Replace("-","").ToLowerInvariant();
        }
        static bool IsHash(string value) { return value!=null && Regex.IsMatch(value,@"\A[a-f0-9]{64}\z"); }
        static bool IsName(string name)
        {
            return name!=null && Regex.IsMatch(name,@"\A[A-Za-z0-9_][A-Za-z0-9_-]{0,127}\.lua\z") &&
                !name.Equals("config.lua",StringComparison.OrdinalIgnoreCase);
        }
        static void SafePath(string path)
        {
            for(string p=Path.GetFullPath(path);p!=null;p=Path.GetDirectoryName(p))
            {
                try { Require((File.GetAttributes(p)&FileAttributes.ReparsePoint)==0); }
                catch(FileNotFoundException){} catch(DirectoryNotFoundException){}
            }
        }
        static byte[] Read(string path,int limit)
        {
            SafePath(path);
            using(var f=File.OpenRead(path)){Require(f.Length<=limit);return Limited(f,limit,CancellationToken.None);}
        }
        static byte[] Limited(Stream s,int limit,CancellationToken token,bool checkNetwork=false)
        {
            using(var buffer=new MemoryStream())
            {
                var block=new byte[16384];int n;var nextCheck=DateTime.UtcNow.AddSeconds(1);
                while((n=s.Read(block,0,block.Length))!=0)
                {
                    token.ThrowIfCancellationRequested();Require(buffer.Length+n<=limit);
                    if(checkNetwork && DateTime.UtcNow>=nextCheck)
                    {
                        if(!NetworkAllowed())throw new Deferred();
                        nextCheck=DateTime.UtcNow.AddSeconds(1);
                    }
                    buffer.Write(block,0,n);
                }
                return buffer.ToArray();
            }
        }
        static byte[] Fetch(Uri uri,int limit,CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            if(!NetworkAllowed())throw new Deferred();
            var req=(HttpWebRequest)WebRequest.Create(uri);
            req.AllowAutoRedirect=false;req.Timeout=8000;req.ReadWriteTimeout=8000;req.UserAgent="PhantomGladiator-Hotfix";
            req.CachePolicy=new System.Net.Cache.RequestCachePolicy(System.Net.Cache.RequestCacheLevel.NoCacheNoStore);
            using(token.Register(req.Abort))
            using(var r=(HttpWebResponse)req.GetResponse())
            using(var s=r.GetResponseStream())
            {Require(r.StatusCode==HttpStatusCode.OK && r.ContentLength<=limit);return Limited(s,limit,token,true);}
        }
        public Hotfix(string appBundle,string baseVersion,Func<Uri,int,CancellationToken,byte[]> downloader=null)
        {
            bundle=Path.GetFullPath(appBundle);version=baseVersion;
            payload=Path.Combine(bundle,"payload","mod","PhantomGladiator","Scripts");fetch=downloader??Fetch;
        }
        internal static bool MayCheck(string version,string build,bool acknowledged,bool enabled)
        {
            return acknowledged && enabled && version!=null && Regex.IsMatch(version,@"\A\d{1,4}\.\d{1,4}\.\d{1,4}\z") && build=="v"+version;
        }
        internal static bool NetworkAllowed()
        {
            // Use Windows' Internet profile, including mobile/WLAN cost and the OS background-data restriction.
            try
            {
                const string suffix=", Windows, ContentType=WindowsRuntime";
                var ni=Type.GetType("Windows.Networking.Connectivity.NetworkInformation"+suffix,true);
                var pt=Type.GetType("Windows.Networking.Connectivity.ConnectionProfile"+suffix,true);
                var ct=Type.GetType("Windows.Networking.Connectivity.ConnectionCost"+suffix,true);
                var profile=ni.GetMethod("GetInternetConnectionProfile").Invoke(null,null);
                if(profile==null || Convert.ToInt32(pt.GetMethod("GetNetworkConnectivityLevel").Invoke(profile,null))!=3)return false;
                var cost=pt.GetMethod("GetConnectionCost").Invoke(profile,null);
                return Convert.ToInt32(ct.GetProperty("NetworkCostType").GetValue(cost,null))==1 &&
                    !new[]{"Roaming","OverDataLimit","ApproachingDataLimit","BackgroundDataUsageRestricted"}.Any(p=>(bool)ct.GetProperty(p).GetValue(cost,null));
            }
            catch(Exception){return false;}
        }
        Dictionary<string,string> Factory()
        {
            var raw=Json().Deserialize<Dictionary<string,string>>(Utf8.GetString(Read(Path.Combine(bundle,"hotfix-base.json"),ManifestLimit)));
            Require(raw!=null && raw.Count>0 && raw.All(p=>IsName(p.Key)&&IsHash(p.Value)));
            return new Dictionary<string,string>(raw,StringComparer.Ordinal);
        }
        public Receipt State()
        {
            SafePath(Ledger);
            if(!File.Exists(Ledger))return new Receipt();
            var state=Json().Deserialize<Receipt>(Utf8.GetString(Read(Ledger,512*1024)));
            Require(state!=null && state.release!=null && state.release.baseVersion==version && ValidId(state.id));
            Validate(state.release,Factory());return state;
        }
        static bool ValidId(string id) { Guid g;return Guid.TryParseExact(id,"N",out g); }
        void Validate(Manifest m,Dictionary<string,string> factory)
        {
            Require(m!=null && m.schema==1 && m.baseVersion==version && m.revision>=0 && m.files!=null && m.files.Length<=factory.Count);
            if(m.revision==0)Require(m.files.Length==0);
            else Require(m.commit!=null && Regex.IsMatch(m.commit,@"\A[a-f0-9]{40}\z") && m.files.Length>0);
            var unique=new HashSet<string>(StringComparer.OrdinalIgnoreCase);long total=0;
            foreach(var f in m.files)
            {
                string baseHash;Require(f!=null && IsName(f.name) && unique.Add(f.name) && factory.TryGetValue(f.name,out baseHash) &&
                    baseHash==f.baseSha256 && IsHash(f.sha256) && f.size>0 && f.size<=FileLimit);
                total+=f.size;
            }
            Require(total<=TotalLimit);
            if(m.notes==null)m.notes=new Dictionary<string,string[]>();
            Require(m.notes.All(p=>(p.Key=="zh" || p.Key=="en") && p.Value!=null && p.Value.Length<=100 && p.Value.All(t=>t!=null && t.Length<=2000)));
        }
        static void Compatible(Manifest next,Manifest prior)
        {
            if(prior==null)return;
            Require(next.revision>=prior.revision);
            foreach(var old in prior.files)
            {
                var current=next.files.SingleOrDefault(f=>f.name==old.name);
                Require(current!=null);
                if(next.revision==prior.revision)Require(old.sha256==current.sha256 && old.size==current.size);
            }
            if(next.revision==prior.revision)Require(next.commit==prior.commit && next.files.Length==prior.files.Length);
        }
        public Plan Prepare(CancellationToken token)
        {
            token.ThrowIfCancellationRequested();
            byte[] manifest=fetch(new Uri(Feed),ManifestLimit,token);Require(manifest!=null && manifest.Length<=ManifestLimit);
            var serializer=Json();var fields=serializer.Deserialize<Dictionary<string,object>>(Utf8.GetString(manifest));
            Require(fields!=null && fields.ContainsKey("schema") && fields["schema"] is int && (int)fields["schema"]==1 &&
                fields.ContainsKey("baseVersion") && fields["baseVersion"] is string &&
                fields.ContainsKey("revision") && fields["revision"] is int && fields.ContainsKey("files"));
            var m=serializer.ConvertToType<Manifest>(fields);
            if(m.baseVersion!=version)return null;
            Validate(m,Factory());var prior=State().release;
            if(prior!=null && m.revision<prior.revision)return null;
            Compatible(m,prior);if(m.revision==0)return null;
            var plan=new Plan{Release=m};
            foreach(var f in m.files)
            {
                token.ThrowIfCancellationRequested();
                string path=Path.Combine(payload,f.name);
                SafePath(path);
                if(!File.Exists(path) || new FileInfo(path).Length>FileLimit)throw new Changed();
                var bytes=Read(path,FileLimit);var actual=Hash(bytes);
                var old=prior==null?null:prior.files.FirstOrDefault(x=>x.name==f.name);
                if(actual!=f.sha256)
                {
                    if(actual!=(old==null?f.baseSha256:old.sha256))throw new Changed();
                    bytes=fetch(new Uri(Repo+m.commit+"/Mods/PhantomGladiator/Scripts/"+f.name),f.size,token);
                }
                Require(bytes!=null && bytes.Length==f.size && Hash(bytes)==f.sha256);
                var lua=Utf8.GetString(bytes);Require(lua.IndexOf('\0')<0);
                if(f.name=="main.lua")
                {
                    var match=Regex.Match(lua,"(?m)^\\s*local BUILD\\s*=\\s*\"([^\"]+)\"");
                    Require(match.Success && match.Groups[1].Value=="v"+version);
                }
                plan.Bytes.Add(f.name,bytes);
            }
            return plan;
        }
        static void Atomic(string path,byte[] bytes)
        {
            SafePath(path);
            var tmp=Path.Combine(Path.GetDirectoryName(path),".pg-"+Guid.NewGuid().ToString("N")+".tmp");
            try
            {
                using(var f=new FileStream(tmp,FileMode.CreateNew,FileAccess.Write,FileShare.None))
                { f.Write(bytes,0,bytes.Length);f.Flush(true); }
                if(File.Exists(path))File.Replace(tmp,path,null);else File.Move(tmp,path);
            }
            finally { if(File.Exists(tmp))File.Delete(tmp); }
        }
        string Stage(Transaction t) { Require(ValidId(t.id));return Path.Combine(bundle,".pg-hotfix-"+t.id); }
        string Target(Change c,string gameScripts)
        {
            Require(IsName(c.name) && (!c.game || !String.IsNullOrEmpty(gameScripts)));
            return Path.Combine(c.game?gameScripts:payload,c.name);
        }
        string Backup(Transaction t,int index) { return Path.Combine(Stage(t),index.ToString()+".bak"); }
        void Cleanup(Transaction t)
        {
            // Remove only known backup files. Unknown contents stay on disk.
            for(int i=0;i<t.changes.Count;i++){var path=Backup(t,i);SafePath(path);if(File.Exists(path))File.Delete(path);}
            string dir=Stage(t);SafePath(dir);if(Directory.Exists(dir) && !Directory.EnumerateFileSystemEntries(dir).Any())Directory.Delete(dir);
        }
        public bool Pending {get {SafePath(Journal);return File.Exists(Journal);} }
        string UpgradeMarker {get {return Path.Combine(bundle,"hotfix-upgrade.json");}}
        public bool UpgradePending {get {SafePath(UpgradeMarker);return File.Exists(UpgradeMarker);}}
        public void HandOff(string nextBundle,string nextVersion,string installed)
        {
            // Called only after the regular updater verified the complete target ZIP and its version.
            if(installed==null || !Directory.Exists(installed) || !File.Exists(Path.Combine(nextBundle,"hotfix-base.json")))return;
            SafePath(installed);Require(!Pending);
            UpgradeSource source;
            if(UpgradePending)
            {
                source=Json().Deserialize<UpgradeSource>(Utf8.GetString(Read(UpgradeMarker,512*1024)));
                Require(source!=null && source.to==version && String.Equals(source.installed,Path.GetFullPath(installed),StringComparison.OrdinalIgnoreCase));
                Require(ValidId(source.id));
                if(Directory.Exists(Path.Combine(Path.GetDirectoryName(source.installed),".pg-fullsync-"+source.id)))
                    throw new IOException("上一次脚本切换仍在恢复中。");
                source.id=Guid.NewGuid().ToString("N");
                source.to=nextVersion;
            }
            else
            {
                var receipt=State().release;
                source=new UpgradeSource{id=Guid.NewGuid().ToString("N"),from=version,to=nextVersion,installed=Path.GetFullPath(installed),
                    original=Factory(),hot=receipt==null?new Dictionary<string,string>():receipt.files.ToDictionary(f=>f.name,f=>f.sha256)};
            }
            Atomic(Path.Combine(nextBundle,"hotfix-upgrade.json"),Utf8.GetBytes(Json().Serialize(source)));
        }
        static string FileHash(string path)
        {
            SafePath(path);
            using(var f=File.OpenRead(path))using(var sha=SHA256.Create())
                return BitConverter.ToString(sha.ComputeHash(f)).Replace("-","").ToLowerInvariant();
        }
        static Dictionary<string,string> Snapshot(string path)
        {
            var result=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
            var todo=new Stack<string>();todo.Push(path);
            while(todo.Count!=0)
            {
                var dir=todo.Pop();SafePath(dir);
                foreach(var f in Directory.GetFileSystemEntries(dir))
                {
                    SafePath(f);var relative=f.Substring(path.Length+1);
                    if(Directory.Exists(f)){result.Add(relative,null);todo.Push(f);}
                    else result.Add(relative,FileHash(f));
                }
            }
            return result;
        }
        static bool EqualSnapshot(Dictionary<string,string> a,Dictionary<string,string> b)
        {
            return a.Count==b.Count && a.All(p=>{string h;return b.TryGetValue(p.Key,out h) && p.Value==h;});
        }
        static void RemoveWork(string dir)
        {
            SafePath(dir);
            if(!Directory.Exists(dir))return;
            foreach(var f in Directory.GetFileSystemEntries(dir))
            {
                SafePath(f);
                if(Directory.Exists(f))RemoveWork(f);else File.Delete(f);
            }
            Directory.Delete(dir);
        }
        public bool SyncUpgrade(string selectedScripts,Func<bool> gameRunning)
        {
            var move=Json().Deserialize<UpgradeSource>(Utf8.GetString(Read(UpgradeMarker,512*1024)));
            Require(move!=null && ValidId(move.id) && move.to==version && move.original!=null && move.hot!=null &&
                move.original.All(p=>IsName(p.Key) && IsHash(p.Value)) && move.hot.All(p=>move.original.ContainsKey(p.Key) && IsHash(p.Value)));
            if(!String.Equals(selectedScripts,move.installed,StringComparison.OrdinalIgnoreCase) || gameRunning())throw new Deferred();
            var scripts=Path.GetFullPath(selectedScripts);SafePath(scripts);
            var work=Path.Combine(Path.GetDirectoryName(scripts),".pg-fullsync-"+move.id);
            SafePath(work);var previous=Path.Combine(work,"before");var next=Path.Combine(work,"next");SafePath(previous);SafePath(next);
            if(Directory.Exists(previous))
            {
                if(!Directory.Exists(scripts))Directory.Move(previous,scripts);
                else if(!Directory.Exists(next)){RemoveWork(work);File.Delete(UpgradeMarker);return true;}
                else throw new Changed();
            }
            if(!Directory.Exists(scripts)){File.Delete(UpgradeMarker);return false;} // user removed the mod
            if(Directory.Exists(work))RemoveWork(work);
            var old=Snapshot(scripts);var fresh=Factory();
            if(fresh.All(p=>old.ContainsKey(p.Key) && old[p.Key]==p.Value) &&
                move.original.Keys.All(n=>fresh.ContainsKey(n) || !old.ContainsKey(n)))
            {File.Delete(UpgradeMarker);return true;} // manual install already completed it
            foreach(var known in move.original)
            {
                string actual,patched;
                if(!old.TryGetValue(known.Key,out actual) || actual!=known.Value &&
                   !(move.hot.TryGetValue(known.Key,out patched) && actual==patched))throw new Changed();
            }
            foreach(var f in fresh)
                if(!move.original.ContainsKey(f.Key) && old.ContainsKey(f.Key))throw new Changed();
            Directory.CreateDirectory(next);
            try
            {
                foreach(var f in old.Where(p=>!move.original.ContainsKey(p.Key)))
                {
                    var target=Path.Combine(next,f.Key);
                    if(f.Value==null){Directory.CreateDirectory(target);continue;}
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    File.Copy(Path.Combine(scripts,f.Key),target);
                    if(FileHash(target)!=f.Value)throw new Changed();
                }
                foreach(var f in fresh)
                {
                    var from=Path.Combine(payload,f.Key);SafePath(from);
                    var target=Path.Combine(next,f.Key);File.Copy(from,target);
                    Require(FileHash(target)==f.Value);
                }
                if(!EqualSnapshot(Snapshot(scripts),old))throw new Changed();
                if(gameRunning())throw new Deferred();
                Directory.Move(scripts,previous);
                try
                {
                    if(!EqualSnapshot(Snapshot(previous),old))throw new Changed();
                    if(gameRunning())throw new Deferred();
                    Directory.Move(next,scripts);
                }
                catch { if(!Directory.Exists(scripts))Directory.Move(previous,scripts);throw; }
            }
            finally {if(!Directory.Exists(previous))RemoveWork(work);}
            RemoveWork(work);File.Delete(UpgradeMarker);return true;
        }
        public string JournalGame()
        {
            var t=Json().Deserialize<Transaction>(Utf8.GetString(Read(Journal,512*1024)));
            Require(t!=null && ValidId(t.id) && t.baseVersion==version);
            return t.gameScripts;
        }
        internal static bool DefinitelyMissing(string path)
        {
            try {File.GetAttributes(path);return false;}
            catch(DirectoryNotFoundException){return true;}
            catch(FileNotFoundException){return true;}
        }
        public void Recover(string gameScripts,Func<bool> gameRunning)
        {
            if(!Pending)return;
            var t=Json().Deserialize<Transaction>(Utf8.GetString(Read(Journal,512*1024)));
            Require(t!=null && t.baseVersion==version && ValidId(t.id) && t.changes!=null);
            var factory=Factory();
            Require(t.changes.Count<=factory.Count*2 && t.changes.All(c=>c!=null && IsName(c.name) && factory.ContainsKey(c.name) && IsHash(c.before) && IsHash(c.after)));
            var state=State();
            if(state.id!=t.id)
            {
                foreach(var c in t.changes)
                {
                    var old=state.release==null?null:state.release.files.FirstOrDefault(f=>f.name==c.name);
                    Require(c.before==factory[c.name] || old!=null && c.before==old.sha256);
                }
                bool missing=gameScripts==null && !String.IsNullOrEmpty(t.gameScripts) && DefinitelyMissing(t.gameScripts);
                if(!missing && t.changes.Any(c=>c.game) && !String.Equals(gameScripts,t.gameScripts,StringComparison.OrdinalIgnoreCase))throw new Deferred();
                if(gameRunning())throw new Deferred();
                for(int i=t.changes.Count-1;i>=0;i--)
                {
                    var c=t.changes[i];if(c.game && missing)continue;
                    var target=Target(c,gameScripts);SafePath(target);
                    // An edit or deletion since the interruption belongs to the player.
                    if(!File.Exists(target) || new FileInfo(target).Length>FileLimit || Hash(Read(target,FileLimit))!=c.after)continue;
                    var before=Read(Backup(t,i),FileLimit);Require(Hash(before)==c.before);
                    if(gameRunning())throw new Deferred();
                    Atomic(target,before);
                }
            }
            Cleanup(t);File.Delete(Journal);
        }
        public bool Apply(Plan plan,string gameScripts,Func<bool> gameRunning,CancellationToken token,Func<bool> networkAllowed=null)
        {
            token.ThrowIfCancellationRequested();Require(!Pending);
            var m=plan.Release;var factory=Factory();Validate(m,factory);
            var prior=State().release;Compatible(m,prior);
            var t=new Transaction{id=Guid.NewGuid().ToString("N"),baseVersion=version,gameScripts=gameScripts,changes=new List<Change>()};
            var originals=new List<byte[]>();
            foreach(var f in m.files)
            {
                var old=prior==null?null:prior.files.FirstOrDefault(x=>x.name==f.name);
                Require(plan.Bytes[f.name].Length==f.size && Hash(plan.Bytes[f.name])==f.sha256);
                foreach(bool game in gameScripts==null?new[]{false}:new[]{false,true})
                {
                    var c=new Change{name=f.name,game=game,after=f.sha256};var path=Target(c,gameScripts);SafePath(path);
                    if(!File.Exists(path) || new FileInfo(path).Length>FileLimit)throw new Changed();
                    var before=Read(path,FileLimit);c.before=Hash(before);
                    if(c.before==c.after)continue;
                    if(c.before!=(old==null?f.baseSha256:old.sha256) && !(game && c.before==f.baseSha256))throw new Changed();
                    t.changes.Add(c);originals.Add(before);
                }
            }
            if(t.changes.Count==0 && prior!=null && prior.revision==m.revision)return false;
            if(gameRunning() || networkAllowed!=null && !networkAllowed())throw new Deferred();
            var stage=Stage(t);SafePath(stage);
            try
            {
                // The durable journal also owns staging files if power is lost while backups are prepared.
                token.ThrowIfCancellationRequested();Atomic(Journal,Utf8.GetBytes(Json().Serialize(t)));
                Directory.CreateDirectory(stage);
                for(int i=0;i<originals.Count;i++)Atomic(Backup(t,i),originals[i]);
                for(int i=0;i<t.changes.Count;i++)
                {
                    token.ThrowIfCancellationRequested();if(gameRunning() || networkAllowed!=null && !networkAllowed())throw new Deferred();
                    var c=t.changes[i];var target=Target(c,gameScripts);
                    if(Hash(Read(target,FileLimit))!=c.before)throw new Changed();
                    Atomic(target,plan.Bytes[c.name]);Require(Hash(Read(target,FileLimit))==c.after);
                }
                token.ThrowIfCancellationRequested();
                Atomic(Ledger,Utf8.GetBytes(Json().Serialize(new Receipt{id=t.id,release=m})));
            }
            catch
            {
                if(Pending)Recover(gameScripts,gameRunning);else Cleanup(t);
                throw;
            }
            Cleanup(t);File.Delete(Journal);return true;
        }
    }
}
#endif
