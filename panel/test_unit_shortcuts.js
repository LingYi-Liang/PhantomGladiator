const assert=require('node:assert/strict');
const keys=require('./static/unit_shortcuts.js');
assert.equal(keys.keyCode({code:'KeyQ'}),81);
assert.equal(keys.keyCode({code:'Digit3'}),51);
assert.equal(keys.keyCode({code:'Numpad3'}),99);
assert.equal(keys.keyCode({code:'F12'}),123);
assert.equal(keys.keyCode({code:'Unidentified'}),null);
assert.equal(keys.label(81,5),'Ctrl+Shift+Q');
assert.equal(keys.label(99,0),'Num3');
const owner={id:'unit-a',display_name:'斧老大：彭猛',unit_shortcut:{key_code:51,modifiers:1}};
assert(keys.conflict('unit-b',51,1,[owner]).includes('斧老大：彭猛'));
assert.equal(keys.conflict('unit-b',51,4,[owner]),'','different modifier chords can coexist');
assert.equal(keys.conflict('unit-a',51,0,[owner]),'','rebinding the same unit is permitted');
assert(keys.conflict('unit-b',116,0,[],{key_stop:'F5'}).includes('停止并清理'));
assert.equal(keys.conflict('unit-b',113,0),'','an unassigned former fixed key is available');
assert(keys.conflict('unit-b',113,0,[],{key_cycle_team:'VK_113_MOD_0'}).includes('切换召唤队伍'));
assert(keys.conflict('unit-b',117,0,[],{}, {toggle_camera:{key_code:117,modifiers:0}}).includes('自由观战'));
assert(keys.systemConflict(82,1).includes('UE4SS'));
assert.equal(keys.conflict('unit-b',0,0,[owner]),'','clearing never conflicts');
assert.equal(keys.conflict('unit-b',52,0,[owner]),'');
console.log('unit_shortcuts: PASS (physical keyboard codes, number pad distinction, modifier labels)');

(async()=>{
  const fs=require('node:fs'), vm=require('node:vm');
  const source=fs.readFileSync(process.argv.find(v=>v.startsWith('--source='))?.slice(9)||__dirname+'/prototype/app.js','utf8');
  const between=(start,end)=>source.slice(source.indexOf(start),source.indexOf(end,source.indexOf(start)));
  const timers=new Map(), jobs=[], notices=[];
  let serial=0, outcome='succeeded';
  const c={ui:{selectedId:'chief',team:'red',count:2},S:{unitKeys:{chief:{code:65,mods:0,team:'blue',count:1}},arenaRosterSession:'s1'},
    RT:{online:()=>true,async command(action,payload){jobs.push(payload);return {status:outcome,message:'game receipt'};}},
    byId:new Map([['chief',{name:'Chief'}]]),setTimeout:fn=>{timers.set(++serial,fn);return serial;},clearTimeout:id=>timers.delete(id),
    t:k=>k,toast:n=>notices.push(n),reasonText:(code,msg)=>msg,renderSelection(){},renderGrid(){},renderPage(){},$:()=>null};
  vm.createContext(c);
  vm.runInContext(between('  function followUnitKey()', '  const hudReceipt')+
    '\nvar keyActions={'+between('    "unitkey-remove":','    "key-capture":')+'};',c);
  const runTimers=async()=>{const list=[...timers.values()];timers.clear();for(const fn of list)await fn();};
  c.followUnitKey();await c.keyActions['unitkey-remove']({dataset:{id:'chief'}});await runTimers();
  assert.deepEqual(jobs.map(v=>v.code),[0],'an earlier team/count timer re-bound a removed key');
  c.followUnitKey();c.S.unitKeys.chief={code:66,mods:1};await runTimers();
  assert.equal(jobs.length,1,'a stale automatic follow overwrote a new chord');
  for(const status of ['failed','uncertain']){
    outcome=status;await c.keyActions['unitkey-remove']({dataset:{id:'chief'}});
    assert.equal(notices.at(-1).kind,status==='uncertain'?'warning':'error','removal must report the game receipt');
  }
  console.log('unit_shortcuts: PASS ordered removal and confirmed feedback');
})().catch(e=>{console.error(e);process.exitCode=1;});
