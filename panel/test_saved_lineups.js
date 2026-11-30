const assert=require("node:assert/strict"), fs=require("node:fs"), vm=require("node:vm");
const src=fs.readFileSync("panel/prototype/app.js","utf8");
const cut=(a,b)=>src.slice(src.indexOf(a),src.indexOf(b,src.indexOf(a)));
const ctx={ui:{busy:new Set(),roster:{blue:{},red:{},companion:{}}}, S:{arenaRosterSession:"world",statMatch:{mode:"game"},summonQueue:{on:false}},
  cmText:s=>s, t:s=>s,esc:String,ENTOURAGE_UNITS:new Set(["A"]),byId:new Map([["A",{name:"Alpha"}],["B",{name:"Beta"}]]),
  store:{get:(k,f)=>ctx.saved?.[k]||f,set:(k,v)=>(ctx.saved||={})[k]=structuredClone(v)},RT:{ready:()=>true,online:()=>true},
  closeDialog(){},toast(){},renderDock(){},teamName:String,rosterUnitId:u=>u.path.split(".").pop().replace(/_C$/,""),reasonText:(_,s)=>s};
vm.createContext(ctx);
vm.runInContext(cut("  let placement=null","  // ---------- Hotkey capture"),ctx);
const run=code=>vm.runInContext(code,ctx), unit=(id,team,extra={})=>({classPath:"/game/"+id+"."+id+"_C",team,...extra});
ctx.report={schema:1,statsMode:"custom",customValues:{Attack:12},units:[
  unit("A","blue",{formation:true}),unit("A","blue",{escort:true}),unit("B","blue",{summoned:true}),
  unit("B","red"),unit("B","red"),unit("B","red")]};
(async()=>{
 const plan=ctx.planFromReport(ctx.report);assert.equal(plan.items.length,2);assert.equal(plan.items[0].n,1);
 assert.equal(plan.items[0].formation,true);assert.equal(plan.items[1].n,3);assert.equal(plan.values.Attack,12);
 assert.equal(ctx.planFromReport({...ctx.report,truncated:true}),null);
 ctx.savePlans([{...plan,name:"test"}]);assert.equal(ctx.listPlans()[0].name,"test");
 const calls=[];let fail=true;
 ctx.RT.command=async(a,p)=>{calls.push([a,p]);if(a==="set_stat_mode")ctx.S.statMatch.mode=p.mode;if(a==="spawn" && p.team==="red" && fail)return {status:"failed",spawned:1,message:"partial"};
   return {status:"succeeded",spawned:p?.count||0}};
 ctx.RT.arenaRoster=async()=>({ready:true,editable:true,session:"world",units:[
   {team:"blue",path:"/game/A.A_C",formation:true,helper:false,state:"alive"},{team:"blue",path:"/game/A.A_C",helper:true,state:"alive"},
   {team:"red",path:"/game/B.B_C",helper:false,state:"alive"}]});
 await ctx.startPlacement(plan,true);
 assert.equal(run('placement.done["red|/game/b.b_c|null"]'),1);assert.equal(run("placement.error"),"partial");
 assert.equal(calls[2][1].formation,true);fail=false;await ctx.resumePlacement();
 assert.deepEqual(calls.map(c=>c[0]),["stop","set_stat_mode","spawn","spawn","spawn","start"]);
 assert.equal(calls[4][1].team,"red");assert.equal(calls[4][1].count,2);
 ctx.RT.command=async(a,p)=>a==="spawn"?{status:"uncertain"}:{status:"succeeded"};
 await ctx.startPlacement(plan,false);assert.equal(run("placement.uncertain"),true);
 let dup=0;ctx.RT.command=async()=>{dup++;};await ctx.resumePlacement();assert.equal(dup,0);
 console.log("PASS report → saved plan, entourage filtering, settings, partial receipt, retry missing only and uncertain outcome");
})().catch(e=>{console.error(e);process.exitCode=1});
