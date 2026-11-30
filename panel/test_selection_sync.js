const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const app = fs.readFileSync(__dirname + "/prototype/app.js", "utf8");
const section = (from, to) => app.slice(app.indexOf(from), app.indexOf(to, app.indexOf(from)));
const flush = async () => { for (let i = 0; i < 12; i++) await Promise.resolve(); };
function harness(respond) {
  const calls = [], timers = new Map();
  let now = 0, serial = 0;
  const s = { game: "ready", arenaRosterSession: "one", keys: {spawn:{code:1}}, summonLimits:{}, synced: null };
  const ui = { selectedId: "A", team: "blue", count: 1 };
  const c = { S:s,ui,selected:()=>ui.selectedId && {},renderSelection(){},icon:()=>"",keyCap:()=>"K",esc:String,
    t:(key,p)=>p?key+" "+Object.values(p).join(" "):key,tHtml:key=>key,reasonText:(code,msg)=>msg||code,
    setTimeout(fn, ms){const id=++serial;timers.set(id,{at:now+ms,fn});return id;},clearTimeout(id){timers.delete(id);},
    RT:{ready:()=>s.game==="ready",online:()=>s.game!=="offline",command:async(verb,payload)=>{
      const p={...payload};calls.push({verb,...p});return respond(p,calls.length,verb);
    }}
  };
  vm.createContext(c);
  vm.runInContext(section("  const synced =", "  const fieldTotal"),c);
  const begin=app.includes("  let syncRequest")?"  let syncRequest":"  function scheduleSync()";
  vm.runInContext(section(begin,"  // Translated text for known codes"),c);
  const hint=section("    let hint;", "    // Says what equal stats");
  vm.runInContext("function displayed(){const blocker='';"+hint+";return hint}",c);
  c.byId=new Map([["A",{name:"A"}]]);ui.busy=new Set();s.statMatch={};
  Object.assign(c,{cleanupBlocker:()=>"",teamName:x=>x,toast:()=>1});
  vm.runInContext(section("  async function summon(id", "\n  }")+"\n  }",c);
  async function advance(ms){
    const end=now+ms;await flush();
    for(;;){
      const ready=[...timers].filter(([,v])=>v.at<=end).sort((a,b)=>a[1].at-b[1].at);
      if(!ready.length)break;
      const [id,timer]=ready[0];timers.delete(id);now=timer.at;timer.fn();await flush();
    }
    now=end;
  }
  return {s,ui,calls,advance,run:x=>vm.runInContext(x,c),select(force=false){c.scheduleSync(force);},
    async snapshot(value){s.synced=value;c.scheduleSync();await flush();},
    get hint(){return c.displayed();}};
}
(async()=>{
  const yes={status:"succeeded"};
  let h=harness((p,n)=>{if(n===1)throw Object.assign(new Error("temporary"),{code:"readTimeout"});return yes;});
  h.select();await h.advance(1500);
  assert.equal(h.calls.length,2,"the failed selection must actually be sent again");
  await h.snapshot({unit_id:"A",team:"blue",count:1});await h.advance(10000);
  assert(h.hint.includes("sel.synced")&&!h.hint.includes("spinner"));
  assert.equal(h.calls.length,2);
  await h.snapshot({unit_id:"B",team:"red",count:2});await h.advance(1000);
  assert.equal(h.calls.length,2,"an explicit native hotkey choice must not start a tug of war");
  await h.snapshot(null);await h.advance(500);
  assert.equal(h.calls.length,3,"a cleared native selection should be restored once within the same session");
  await h.snapshot({unit_id:"A",team:"blue",count:1});

  h=harness(()=>yes);h.select();await h.advance(15000);
  assert.deepEqual(h.calls.map(x=>x.verb),["select_unit","select_unit"]);
  assert(h.hint.includes("retry-selection")&&!h.hint.includes("spinner"),"a receipt without the three matching game values must terminate");
  h.select(true);await h.advance(200);
  await h.snapshot({unit_id:"A",team:"blue",count:2});
  assert(!h.hint.includes("sel.synced"),"same unit with a different count must not confirm");
  await h.snapshot({unit_id:"A",team:"blue",count:1});
  assert(h.hint.includes("sel.synced")&&h.calls.length===3);

  h=harness(()=>({status:"failed",code:"rejected",message:"unit unavailable"}));h.select();await h.advance(30000);
  assert(h.hint.includes("unit unavailable")&&h.hint.includes("retry-selection")&&!h.hint.includes("spinner"));
  await h.snapshot({unit_id:"A",team:"blue",count:1});
  assert(h.hint.includes("sel.synced"),"late real readback supersedes the old warning");

  let settle;h=harness((p,n)=>n===1?new Promise(r=>settle=r):yes);
  h.s.synced={unit_id:"C",team:"red",count:3};h.select();await h.advance(250);
  h.ui.selectedId="B";h.select();h.ui.selectedId="C";h.ui.team="red";h.ui.count=3;h.select();
  await h.advance(900);assert.equal(h.calls.length,1);
  assert(!h.hint.includes("sel.synced"),"the old in-flight request can still overwrite the matching snapshot");
  settle(yes);await flush();await h.advance(500);
  assert.deepEqual(h.calls.map(a=>[a.unit_id,a.team,a.count]),[["A","blue",1],["C","red",3]]);
  await h.snapshot({unit_id:"C",team:"red",count:3});await h.advance(12000);assert.equal(h.calls.length,2);

  let old;h=harness((p,n)=>n===1?new Promise(r=>old=r):yes);
  h.select();await h.advance(250);h.s.game="offline";h.s.arenaRosterSession=null;h.select();
  h.s.game="ready";h.s.arenaRosterSession="two";h.ui.selectedId="D";h.select();await h.advance(250);
  await h.snapshot({unit_id:"D",team:"blue",count:1});old({status:"failed",message:"old"});await h.advance(10000);
  assert.equal(h.calls.length,2);assert(h.hint.includes("sel.synced")&&!h.hint.includes("old"));

  let loaded=false;h=harness(()=>{if(!loaded)throw Object.assign(new Error("catalog"),{code:"unknownUnit"});return yes;});
  h.select();await h.advance(15000);assert(!h.hint.includes("spinner"));
  loaded=true;h.s.summonLimits.A=100;h.run("selectionCatalogReady()");await h.advance(250);
  await h.snapshot({unit_id:"A",team:"blue",count:1});h.run("selectionCatalogReady()");await h.advance(10000);
  assert.equal(h.calls.length,3);assert(h.hint.includes("sel.synced"));

  h=harness((p,n,verb)=>verb==="spawn"?new Promise(()=>{}):{status:"failed",code:"rejected"});
  h.select();await h.advance(15000);h.run("summon()");await h.advance(20000);
  assert.deepEqual(h.calls.map(x=>x.verb),["select_unit","select_unit","spawn"]);
  assert.deepEqual(h.calls.at(-1),{verb:"spawn",unit_id:"A",team:"blue",count:1});
  assert(app.includes('"retry-selection":') && app.includes('p.has("catalog")'));
  console.log("PASS selection recovery, readback, retry, latest choice and session isolation; direct summon sent exactly once");
})().catch(e=>{console.error(e);process.exitCode=1;});
