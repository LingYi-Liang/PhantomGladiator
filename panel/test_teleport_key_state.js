const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const uiFile = path.join(__dirname, 'prototype', 'teleport-page.js');
const source = fs.readFileSync(uiFile, 'utf8');
const deferred = () => { let resolve, reject; const promise = new Promise((yes,no)=>{resolve=yes;reject=no;}); return {promise,resolve,reject}; };
function node() {
  const events={},slots={}; let html='';
  return {addEventListener:(event,fn)=>{events[event]=fn;},events,
    get innerHTML(){return html;},set innerHTML(v){html=v;for (const k of Object.keys(slots))delete slots[k];},
    querySelector(sel){return html.includes('id="'+sel.slice(1)+'"') ? (slots[sel] ||= {innerHTML:''}) : null;},
    display(){return slots['#tp-groups']?.innerHTML || html;}};
}
(async()=>{
  const reads=[], state={arenaRosterSession:'game-a',teleport:{supported:true,keysRevision:1}};
  const groups=[{name:'Map',places:[{code:'TA',name:'A',kind:'dev'},{code:'TB',name:'B',kind:'dev'}]}];
  const keys = where => ({groups,keys:{[where]:{key_code:84,modifiers:0,active:true}}});
  const has = (el,id) => new RegExp('data-target="'+id+'"[^>]*>T</button>').test(el.display());
  const tick = async()=>{for(let i=0;i<12;i++)await Promise.resolve();};
  let el=node(),subscriber;
  const runtime={state,online:()=>true,teleport:{load(){const r=deferred();reads.push(r);return r.promise;}},
    subscribe:fn=>{subscriber=fn;}};
  const c={window:{PGRuntime:runtime},I18N:{add(){},lang:'zh',t:k=>k},
    document:{querySelector:()=>el,addEventListener(){}}};
  vm.runInNewContext(source,c);const mount=()=>c.window.PGTeleport.mount();
  let load=mount();await tick();reads[0].resolve(keys('TA'));await load;assert(has(el,'TA'));
  el=null;state.teleport.keysRevision=3;await subscriber({type:'state'});el=node();
  load=mount();await tick();assert.equal(reads.length,2);assert(!has(el,'TA'));
  reads[1].resolve(keys('TB'));await load;assert(has(el,'TB')&&!has(el,'TA'));
  await mount();assert.equal(reads.length,2,'revisiting unchanged state is local');
  const revision=state.teleport.keysRevision;
  state.arenaRosterSession='other-game';const older=subscriber({type:'state'});await tick();
  assert.equal(state.teleport.keysRevision,revision);assert.equal(reads.length,3,'new session with equal revision must reload');
  state.teleport.keysRevision++;const newer=subscriber({type:'state'});await tick();
  reads[3].resolve(keys('TA'));await newer;reads[2].resolve(keys('TB'));await older;
  assert(has(el,'TA')&&!has(el,'TB'),'late reply must not restore the old map key');
  state.teleport.keysRevision++;load=subscriber({type:'state'});await tick();
  reads[4].reject(Error('offline'));await load;assert(el.innerHTML.includes('tp.loadFailed'));assert(!has(el,'TA'));
  el.events.click({target:{closest:()=>({dataset:{tpAction:'reload'}})}});await tick();
  reads[5].resolve(keys('TB'));await tick();assert(has(el,'TB'));
  console.log('teleport key cache: PASS hidden revisions, duplicate mounts, equal-revision session change, stale reads and retry');
})().catch(e=>{console.error(e);process.exitCode=1;});
