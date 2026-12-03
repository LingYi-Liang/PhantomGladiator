using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Collections.Generic;
using System.Web.Script.Serialization;

namespace PhantomGladiator
{
    class HotfixTest
    {
        static readonly UTF8Encoding Utf8=new UTF8Encoding(false);
        static readonly JavaScriptSerializer Json=new JavaScriptSerializer();
        static void Check(bool ok,string text){if(!ok)throw new Exception(text);Console.WriteLine("PASS "+text);}
        static void Reject<T>(Action a,string why) where T:Exception
        {try{a();}catch(T){Console.WriteLine("PASS "+why);return;}throw new Exception(why);}
        static void Main(string[] args)
        {
            string bundle=Path.Combine(args[0],"app");
            Check(!Hotfix.MayCheck("0.40.29","v0.40.29",false,true) && !Hotfix.MayCheck("0.40.29","v0.40.29",true,false)
                && !Hotfix.MayCheck("0.40.29","v0.40.29-beta-1",true,true)
                && Hotfix.MayCheck("0.40.29","v0.40.29",true,true),"only acknowledged, enabled stable builds may check");
            var payload=Path.Combine(bundle,"payload","mod","PhantomGladiator","Scripts");var game=Path.Combine(args[0],"game");
            Directory.CreateDirectory(payload);Directory.CreateDirectory(game);
            string[] names={"alpha.lua","beta.lua"};var factory=new Dictionary<string,string>();
            foreach(var n in names)
            {
                foreach(var root in new[]{payload,game})File.WriteAllText(Path.Combine(root,n),"base",Utf8);
                factory[n]=Hotfix.Hash(Utf8.GetBytes("base"));
            }
            File.WriteAllText(Path.Combine(bundle,"hotfix-base.json"),Json.Serialize(factory));
            File.WriteAllText(Path.Combine(game,"config.lua"),"user",Utf8);
            string contents="patch";bool bad=false,offline=false;
            var m=new Hotfix.Manifest {schema=1,baseVersion="0.40.29",revision=1,commit=new string('a',40),
                notes=new Dictionary<string,string[]>{{"zh",new[]{"测试"}},{"en",new[]{"test"}}}};
            Func<string,Hotfix.Entry> entry=n=>new Hotfix.Entry{name=n,baseSha256=factory[n],sha256=Hotfix.Hash(Utf8.GetBytes(contents)),size=Utf8.GetByteCount(contents)};
            m.files=names.Select(entry).ToArray();
            var engine=new Hotfix(bundle,"0.40.29",(uri,limit,t)=>{
                if(offline)throw new IOException("offline");
                if(uri.AbsoluteUri==Hotfix.Feed)return Utf8.GetBytes(Json.Serialize(m));
                if(!uri.AbsoluteUri.StartsWith("https://raw.githubusercontent.com/LingYi-Liang/PhantomGladiator/"+m.commit+"/Mods/PhantomGladiator/Scripts/"))
                    throw new Exception("unexpected source");
                return Utf8.GetBytes(bad?"bad":contents);
            });
            var token=CancellationToken.None;
            Func<Hotfix.Plan> prep=()=>engine.Prepare(token);
            Func<bool> apply=()=>engine.Apply(prep(),game,()=>false,token);
            m.baseVersion="0.0.1";Check(prep()==null,"unrelated base ignored");m.baseVersion="0.40.29";
            foreach(var name in new[]{"../beta.lua","config.lua","CONFIG.LUA","update.exe","added.lua","Alpha.lua"})
            {
                m.files[0].name=name;Reject<InvalidDataException>(()=>prep(),"rejected "+name);
            }
            m.files=names.Select(entry).ToArray();m.files[1].name=names[0];
            Reject<InvalidDataException>(()=>prep(),"duplicate files rejected");
            m.files=names.Select(entry).ToArray();m.files[1].baseSha256=new string('0',64);
            Reject<InvalidDataException>(()=>prep(),"incorrect factory hash rejected");
            m.files=names.Select(entry).ToArray();bad=true;Reject<InvalidDataException>(()=>prep(),"corrupt target rejected before writes");bad=false;
            offline=true;Reject<IOException>(()=>prep(),"offline fetch leaves both folders alone");offline=false;
            var plan=prep();
            Reject<Hotfix.Deferred>(()=>engine.Apply(plan,game,()=>true,token),"running game defers all writes");
            Reject<Hotfix.Deferred>(()=>engine.Apply(plan,game,()=>false,token,()=>false),"metered connection defers installation");
            Check(!engine.Pending && engine.State().release==null,"deferred conditions leave no transaction");
            File.WriteAllText(Path.Combine(game,"beta.lua"),"edit");
            Reject<Hotfix.Changed>(()=>apply(),"one local edit protects the full revision");
            Check(File.ReadAllText(Path.Combine(payload,"alpha.lua"))=="base" && File.ReadAllText(Path.Combine(game,"beta.lua"))=="edit","local edit preserved");
            File.WriteAllText(Path.Combine(game,"beta.lua"),"base",Utf8);
            int checks=0;Reject<Hotfix.Deferred>(()=>engine.Apply(plan,game,()=>++checks>=3,token),"game appearing during apply leaves recovery journal");
            Check(engine.Pending && engine.State().release==null,"partial update has no receipt");
            engine.Recover(game,()=>false);
            Check(!engine.Pending && names.All(n=>File.ReadAllText(Path.Combine(game,n))=="base" && File.ReadAllText(Path.Combine(payload,n))=="base"),"startup rollback verified on both roots");
            Check(apply() && engine.State().release.revision==1,"applied revision on both roots");
            Check(!apply(),"same revision is idempotent");
            File.WriteAllText(Path.Combine(game,"beta.lua"),"base",Utf8);
            Check(apply() && File.ReadAllText(Path.Combine(game,"beta.lua"))=="patch","matching receipt reconciles a game installation on factory bytes");
            contents="next";m.revision=3;m.files=names.Select(entry).ToArray();
            Check(apply() && engine.State().release.revision==3,"can skip revisions");
            m.revision=2;Check(prep()==null,"stale revision ignored");
            m.revision=4;m.files=new[]{entry("alpha.lua")};
            Reject<InvalidDataException>(()=>prep(),"cumulative manifest cannot drop files");
            m.files=names.Select(entry).ToArray();contents="last";m.files=names.Select(entry).ToArray();plan=prep();checks=0;
            Reject<Hotfix.Deferred>(()=>engine.Apply(plan,game,()=>++checks>=4,token),"interrupted cumulative revision");
            File.WriteAllText(Path.Combine(game,"alpha.lua"),"new user edit",Utf8);engine.Recover(game,()=>false);
            Check(File.ReadAllText(Path.Combine(game,"alpha.lua"))=="new user edit" && File.ReadAllText(Path.Combine(payload,"alpha.lua"))=="next" &&
                File.ReadAllText(Path.Combine(game,"config.lua"))=="user" && engine.State().release.revision==3,"rollback keeps new local edits, config and prior revision");
            var cts=new CancellationTokenSource();cts.Cancel();
            Reject<OperationCanceledException>(()=>engine.Apply(plan,game,()=>false,cts.Token),"disabled run cannot commit");
            var nextBundle=Path.Combine(args[0],"next-app");
            var nextPayload=Path.Combine(nextBundle,"payload","mod","PhantomGladiator","Scripts");
            Directory.CreateDirectory(nextPayload);
            File.WriteAllText(Path.Combine(nextPayload,"alpha.lua"),"new full",Utf8);
            File.WriteAllText(Path.Combine(nextBundle,"hotfix-base.json"),Json.Serialize(new Dictionary<string,string>{
                {"alpha.lua",Hotfix.Hash(Utf8.GetBytes("new full"))}}),Utf8);
            var update=new Hotfix(nextBundle,"0.40.30");
            engine.HandOff(nextBundle,"0.40.30",game);
            Reject<Hotfix.Deferred>(()=>update.SyncUpgrade(Path.Combine(args[0],"wrong"),()=>false),"full sync is bound to the selected game");
            Reject<Hotfix.Changed>(()=>update.SyncUpgrade(game,()=>false),"local script modifications keep the complete old version");
            Check(File.ReadAllText(Path.Combine(game,"alpha.lua"))=="new user edit" && File.Exists(Path.Combine(game,"beta.lua")),"full sync preserved local official-file edits");
            File.WriteAllText(Path.Combine(game,"alpha.lua"),"next",Utf8);
            string extra=Path.Combine(game,"extra","own.lua");Directory.CreateDirectory(Path.GetDirectoryName(extra));File.WriteAllText(extra,"mine",Utf8);
            int probes=0;
            Reject<Hotfix.Deferred>(()=>update.SyncUpgrade(game,()=>++probes>=3),"game starting between directory moves restores old scripts");
            Check(File.ReadAllText(Path.Combine(game,"alpha.lua"))=="next" && File.ReadAllText(extra)=="mine" && update.UpgradePending,"complete old set retained after interruption");
            var intent=Json.Deserialize<Hotfix.UpgradeSource>(File.ReadAllText(Path.Combine(nextBundle,"hotfix-upgrade.json")));
            var work=Path.Combine(Path.GetDirectoryName(game),".pg-fullsync-"+intent.id);
            Directory.CreateDirectory(Path.Combine(work,"next"));Directory.Move(game,Path.Combine(work,"before"));
            Check(update.SyncUpgrade(game,()=>false) && File.ReadAllText(Path.Combine(game,"alpha.lua"))=="new full" && !File.Exists(Path.Combine(game,"beta.lua")) &&
                  File.ReadAllText(extra)=="mine" && File.ReadAllText(Path.Combine(game,"config.lua"))=="user" && !update.UpgradePending,"restart recovery migrates prior hotfix bytes, retains nested extras and custom config");
            Console.WriteLine("Windows current network eligible: "+Hotfix.NetworkAllowed());
        }
    }
}
