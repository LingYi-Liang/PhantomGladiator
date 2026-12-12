const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const createI18n = require('./test_i18n_runtime');
const sourceFile = process.argv.find(arg => arg.startsWith('--source='))?.slice('--source='.length);
const only = process.argv.find(arg => arg.startsWith('--case='))?.slice('--case='.length);
const source = fs.readFileSync(sourceFile || __dirname + '/prototype/real-runtime.js', 'utf8');
const flush = async () => { for (let i = 0; i < 30; i++) await Promise.resolve(); };
const deferred = () => { let resolve, reject; const promise = new Promise((a, b) => { resolve = a; reject = b; }); return { promise, resolve, reject }; };
const response = (data, ok = true) => ({ ok, status: ok ? 200 : 503, json: async () => data });
const status = (revision = 1, blue = 1) => ({
  csrf_token: 'token', game: { online: true, ready: true, game_session: 'session',
    values: { unit_keys_epoch: 'epoch', unit_keys_revision: String(revision), blue_count: String(blue) } },
  catalog: { total: 1 }, queue: [],
});
const catalog = code => ({ units: [{ id: '/Game/BP_Test.BP_Test_C', internal_name: 'BP_Test', spawnable: true,
  codex_entry_kind: 'primary', unit_shortcut: { key_code: code } }] });
function harness(handler, lang = 'zh') {
  let now = 0, serial = 0;
  const i18n = createI18n();i18n.set(lang);
  const timers = new Map(), requests = [];
  const visibility=[];
  const doc={ documentElement:{lang}, hidden:false, addEventListener(type,fn){if(type==='visibilitychange')visibility.push(fn);} };
  const context = { window: { PG_I18N: i18n }, document: doc, AbortController,
    Date: { now: () => 1000000 + now },
    setTimeout(fn, ms) { const id = ++serial; timers.set(id, { fn, at: now + ms }); return id; },
    clearTimeout(id) { timers.delete(id); },
    fetch(path, options) { const r = { path, options }; requests.push(r); return handler(path, options, requests); },
  };
  vm.runInNewContext(source, context);
  return {
    rt: context.window.PGRuntime, requests, i18n, setTimeout:context.setTimeout, clearTimeout:context.clearTimeout,
    hide(value){doc.hidden=value;visibility.forEach(fn=>fn());},
    async advance(ms) {
      const end = now + ms;
      while (true) {
        const next = [...timers].filter(([, t]) => t.at <= end).sort((a, b) => a[1].at - b[1].at)[0];
        if (!next) break;
        const [id, timer] = next; timers.delete(id); now = timer.at; timer.fn(); await flush();
      }
      now = end; await flush();
    },
  };
}

(async () => {
  if (!only || only === 'poolAndClear') {
    const pool = {id:'x',name:'Pool',team:'blue',count:1,key_code:0,modifiers:0,unit_ids:['/Game/Test.Test_C']};
    for (const scenario of ['ok','pending','body','cut','invalid','rejected','scope']) {
      const blocked = deferred(), inspect = deferred();
      let posts=0,requireRead=false,scope='A';
      const h=harness((path,opts)=>{
        if (opts.method==='POST') {
          posts++;
          if(scenario==='pending')return blocked.promise;
          if(scenario==='body')return Promise.resolve({ok:true,json:()=>blocked.promise});
          if(scenario==='cut')return Promise.resolve({ok:true,json:async()=>{throw SyntaxError('truncated')}});
          if(scenario==='invalid')return Promise.resolve(response({}));
          if(scenario==='rejected')return Promise.resolve(response({error:'denied'},false));
          if(scenario==='scope')return blocked.promise;
          return Promise.resolve(response(path==='/api/queue/clear'?{cleared:2,interrupted:0,files_left:[]}:{revision:2,pools:[pool]}));
        }
        if(path==='/api/monster-pools') return requireRead?inspect.promise:Promise.resolve(response({revision:1,pools:[pool]}));
        if(path.startsWith('/api/status')){
          const v=status();v.runtime_dir=scope;v.monster_pools={revision:1,keys:{}};return Promise.resolve(response(v));
        }
        return Promise.resolve(response({}));
      });
      await flush();requireRead=true;
      let saveSettled=false, clearSettled=false;
      const saved=h.rt.saveMonsterPools([pool],1).then(x=>x,e=>e).finally(()=>{saveSettled=true;});
      if(scenario==='scope'){
        scope='B';await h.advance(500);inspect.resolve(response({revision:1,pools:[pool]}));await flush();
        blocked.resolve(response({revision:2,pools:[pool]}));await saved;assert.equal(h.rt.state.monsterPools.revision,1);
        continue;
      }
      const cleared=h.rt.clearQueue().then(x=>x,e=>e).finally(()=>{clearSettled=true;});
      await flush();
      if(scenario==='pending'||scenario==='body')await h.advance(15100);
      assert(saveSettled && clearSettled, 'the fake clock passed the submission deadline with a control still pending');
      const a=await saved, c=await cleared;
      if(scenario==='ok'){assert.equal(a.revision,2);assert.equal(c.cleared,2);}
      else if(scenario==='rejected'){assert.equal(a.code,'rejected');assert.equal(c.code,'rejected');}
      else {
        assert.equal(a.code,'submissionUnknown');assert.equal(c.code,'submissionUnknown');
        assert.equal(h.rt.state.monsterPools,null,'pool revision must be re-read');
        inspect.resolve(response({revision:2,pools:[pool]}));await flush();assert.equal(h.rt.state.monsterPools.revision,2);
        blocked.resolve(response({}));await flush();assert.equal(posts,2,'no automatic POST retry');
      }
      for(const r of h.requests.filter(r=>r.options.method==='POST'))assert(r.options.signal);
    }
  }

  if (!only || only === 'poolAndClear') {
    // After an ambiguous POST both controls require a newly issued, successful GET.
    const poll=deferred(), poolReadback=deferred(); let checking=false, posts=0;
    const p={id:'a',name:'A',unit_ids:[]};
    const h=harness((url,options)=>{
      if(options.method==='POST'){posts++;return Promise.resolve(response({}));}
      if(url.startsWith('/api/status')) {
        const reply=status();reply.runtime_dir='A';reply.monster_pools={revision:1,keys:{}};
        if(checking)return poll.promise;
        return Promise.resolve(response(reply));
      }
      if(url==='/api/monster-pools')return checking?poolReadback.promise:Promise.resolve(response({revision:1,pools:[p]}));
      return Promise.resolve(response({}));
    });
    await flush();checking=true;
    const [a,c]=await Promise.all([h.rt.saveMonsterPools([p],1).catch(e=>e),h.rt.clearQueue().catch(e=>e)]);
    assert.equal(a.code,'submissionUnknown');assert.equal(c.code,'submissionUnknown');
    await Promise.all([h.rt.saveMonsterPools([p],1).catch(e=>assert.equal(e.code,'submissionUnknown')),
      h.rt.clearQueue().catch(e=>assert.equal(e.code,'submissionUnknown'))]);
    assert.equal(posts,2,'repeat clicks cannot write while readback is outstanding');
    const reply=status();reply.runtime_dir='A';reply.monster_pools={revision:1,keys:{}};poll.resolve(response(reply));
    poolReadback.resolve(response({revision:1,pools:[p]}));await h.advance(500);await flush();
    await Promise.all([h.rt.saveMonsterPools([p],1).catch(()=>{}),h.rt.clearQueue().catch(()=>{})]);
    assert.equal(posts,4,'a new manual click is allowed after fresh confirmation');
    const app = fs.readFileSync(__dirname+'/prototype/app.js','utf8');
    const pick=(start,end)=>app.slice(app.indexOf(start),app.indexOf(end,app.indexOf(start)+1));
    const draft={revision:1,scope:'A',pools:[p]}, alerts=[];
    const ctx={S:{poolStatus:{scope:'A'},arenaRosterSession:'a'},ui:{page:'other',poolDraft:draft,busy:new Set()},
      RT:h.rt,dlg:null,toast:x=>alerts.push(x),renderPage(){},poolDraftStale:()=>false,t:k=>k,reasonText:(k,s)=>s||k};
    vm.runInNewContext(pick('  async function savePoolList()', '  async function summonFromPool(')+
      pick('  async function clearQueue()', '  function openHistory()'),ctx);
    await ctx.savePoolList();await ctx.clearQueue();
    assert.equal(ctx.ui.poolDraft,draft);assert.equal(ctx.ui.busy.size,0);
    assert.equal(alerts.length,2);assert(alerts.every(x=>x.kind==='warning' && x.title==='history.state.uncertain'));
  }

  if (!only || only === 'catalogIdentity') {
    let online=false, generation=1, reads=0, value=1;
    const delayed=deferred();
    const h=harness(path=>{
      if(path==='/api/status') {
        const reply=status(); reply.game.online=online; reply.catalog_revision=generation;
        reply.game.values.current_unit='/Game/BP_Test.BP_Test_C';
        reply.game.values.current_team='blue'; reply.game.values.current_count='1';
        return Promise.resolve(response(reply));
      }
      if(path==='/api/catalog') {
        reads++;
        if(generation===2)return delayed.promise;
        const data=catalog(65);
        data.units[0].class_path=data.units[0].id; data.units[0].max_count=value;
        return Promise.resolve(response(data));
      }
      return Promise.resolve(response({}));
    });
    await flush(); online=true; await h.advance(500);
    assert.equal(h.rt.state.synced?.unit_id,'BP_Test','reconnecting with the same session must restore catalog eligibility');
    value=4; generation=2; await h.advance(500);
    assert.equal(h.rt.lineupUnit('/Game/BP_Test.BP_Test_C'),null,'stale saved-lineup paths must not be usable during replacement');
    const data=catalog(66); data.units[0].class_path=data.units[0].id;data.units[0].max_count=value;
    delayed.resolve(response(data)); await flush();
    assert.equal(h.rt.state.summonLimits.BP_Test,4);
    await h.advance(1000); assert.equal(reads,3,'unchanged content must not reload');
  }
  if (!only || only === 'duplicateKey') {
    const primary=catalog(65).units[0], duplicate={...primary,id:'/Other/BP_Test.BP_Test_C',codex_entry_kind:'secondary',unit_shortcut:{key_code:66}};
    const h=harness(path=>Promise.resolve(response(path==='/api/status'?status():path==='/api/catalog'?{units:[duplicate,primary]}:{})));
    await flush();
    assert.equal(h.rt.poolUnitPath('BP_Test'),primary.id);
    assert.equal(h.rt.state.unitKeys.BP_Test?.code,65,'card shortcut must belong to the exact unit the card summons');
  }
  if (!only || only === 'queueTotal') {
    const h=harness(path=>{
      if(path!=='/api/status')return Promise.resolve(response({}));
      const r=status(); r.waiting_commands={count:125,oldest_created:900};
      r.queue=Array.from({length:100},(_,i)=>({id:i+26,action:'start',status:'queued',created:1000}));
      return Promise.resolve(response(r));
    });
    await flush();
    assert.equal(h.rt.state.queue.count,125);assert.equal(h.rt.state.queue.since,900000);assert(h.rt.state.queue.stuck);
  }
  if (!only || only === 'winner') {
    let values = {arena_battle_active:'true', blue_count:'1', red_count:'1', arena_winner:'pending'};
    const h = harness(path => {
      if (path === '/api/status') {
        const reply = status(); Object.assign(reply.game.values, values);
        return Promise.resolve(response(reply));
      }
      return Promise.resolve(response(path === '/api/catalog' ? catalog(65) : {}));
    });
    await flush();
    const winners = [];
    h.rt.subscribe(event => { if (event.type === 'fightEnd') winners.push(event.winner); });
    values = {...values, blue_count:'0', red_count:'0', arena_unreadable_count:'1'};
    await h.advance(500);
    assert.equal(h.rt.state.fight, 'fighting'); assert.equal(h.rt.state.winner, '');
    values = {...values, blue_count:'1', arena_unreadable_count:'0', arena_winner:'blue'};
    await h.advance(500); await h.advance(500);
    assert.equal(h.rt.state.fight, 'ended'); assert.deepEqual(winners, ['blue']);
  }
  if (!only || only === 'selection') {
    const late = deferred(), sent = [];
    let confirm = true, selection = null;
    const h = harness((path,opts) => {
      if (path.startsWith('/api/status')) {
        const snapshot = status();
        if (selection) Object.assign(snapshot.game.values, {current_unit:selection.unit_id, current_team:selection.team, current_count:String(selection.count)});
        return Promise.resolve(response(snapshot));
      }
      if (path === '/api/catalog') return late.promise;
      if (path === '/api/command') {
        const body = JSON.parse(opts.body); sent.push(body);
        if (confirm) selection = body;
        return Promise.resolve(response({id:sent.length}));
      }
      return Promise.resolve(response({}));
    });
    await flush();
    const app = fs.readFileSync(__dirname+'/prototype/app.js','utf8');
    const ui = {selectedId:'BP_Test',team:'red',count:2};
    const c = {ui,RT:h.rt,S:h.rt.state,selected:()=>ui.selectedId,renderSelection(){},setTimeout:h.setTimeout,clearTimeout:h.clearTimeout};
    vm.createContext(c);
    const from=app.includes('  let syncRequest')?'  let syncRequest':'  function scheduleSync()';
    vm.runInContext(app.slice(app.indexOf(from),app.indexOf('  // Translated text for known codes',app.indexOf(from))),c);
    h.rt.subscribe(e=>{
      if (e.type==='game'||e.parts?.has('sel')) c.scheduleSync();
      if (e.parts?.has('catalog')) c.selectionCatalogReady();
    });
    c.scheduleSync();await h.advance(1400);
    assert.equal(sent.length,0,'no class has been resolved yet');
    const entries=catalog(66);
    entries.units.push({...entries.units[0],id:'/Game/Other/BP_Test.BP_Test_C',codex_entry_kind:'alias'});
    late.resolve(response(entries));await flush();await h.advance(10000);
    assert.equal(sent.length,1,'a late real catalog must resume the selected card');
    assert.deepEqual(sent[0],{action:'select_unit',unit_id:'/Game/BP_Test.BP_Test_C',team:'red',count:2});
    assert.deepEqual({...h.rt.state.synced},{unit_id:'BP_Test',team:'red',count:2});
    assert.equal(vm.runInContext('syncRequest.pending',c),false,'native selection readback suffices when the receipt is missing');
    selection={...selection,unit_id:'/Game/Other/BP_Test.BP_Test_C'};await h.advance(550);
    assert.equal(h.rt.state.synced,null,'a different class with the same short name is not the selected card');
    selection={...selection,unit_id:'/game/BP_Test.BP_Test_C'};await h.advance(550);
    assert.equal(h.rt.state.synced.unit_id,'BP_Test','Unreal path casing must not prevent confirmation');
    confirm=false;ui.count=4;c.scheduleSync();await h.advance(18000);
    assert.equal(sent.length,3,'two selection attempts total for the unacknowledged new count');
    assert.equal(vm.runInContext('syncRequest.pending',c),false,'a missing real-runtime receipt must have a deadline');
    assert(sent.every(r=>r.action==='select_unit'));
  }
  if (!only || only==='hidden') {
    const h=harness(()=>Promise.resolve(response(status())));await flush();
    const count=()=>h.requests.filter(r=>r.path.startsWith('/api/status')).length;
    const before=count();h.hide(true);await h.advance(10000);
    assert.equal(count(),before,'a minimized idle window should not fetch or redraw status');
    h.hide(false);await h.advance(0);assert.equal(count(),before+1,'restoring should refresh immediately');
    await h.advance(500);assert.equal(count(),before+2,'one foreground polling chain');
    let ack=false;
    const busy=harness((path,opts)=>{
      if (opts?.method==='POST') return Promise.resolve(response({id:63}));
      const data=status();
      if(ack) data.queue=[{id:63,action:'start',status:'succeeded',payload:{}}];
      return Promise.resolve(response(data));
    });
    await flush();const pending=busy.rt.command('start');await flush();busy.hide(true);await busy.advance(500);
    assert(busy.requests.some(r=>r.path.includes('watch=63')),'pending operations still collect receipts while minimized');
    ack=true;await busy.advance(500);assert.equal((await pending).status,'succeeded');
    const settled=busy.requests.length;await busy.advance(3000);assert.equal(busy.requests.length,settled);
  }
  if (!only || only === 'timeouts') for (const bodyOnly of [false, true]) {
    let polls = 0;
    const delayed = deferred();
    const h = harness(path => {
      if (path === '/api/status') {
        polls++;
        if (polls === 2) return bodyOnly ? Promise.resolve({ ok: true, json: () => delayed.promise }) : delayed.promise;
        return Promise.resolve(response(status(1, polls === 1 ? 1 : 2)));
      }
      return Promise.resolve(response(path === '/api/catalog' ? catalog(65) : {}));
    });
    await flush(); assert.equal(h.rt.state.game, 'ready');
    await h.advance(500); assert.equal(polls, 2);
    await h.advance(5000);
    assert.equal(h.rt.state.game, 'offline', `hung ${bodyOnly ? 'JSON body' : 'fetch'} must expire stale ready state`);
    await h.advance(500);
    assert.equal(h.rt.state.game, 'ready'); assert.equal(h.rt.state.blue, 2);
    delayed.resolve(bodyOnly ? status(1, 99) : response(status(1, 99))); await flush();
    assert.equal(h.rt.state.blue, 2, 'late timed-out status must not overwrite the recovered state');
  }

  if (!only || only === 'catalog') {
  const first = deferred(), second = deferred(); let revision = 1, catalogs = 0;
  const h = harness(path => {
    if (path === '/api/status') return Promise.resolve(response(status(revision)));
    if (path === '/api/catalog') return ++catalogs === 1 ? first.promise : second.promise;
    return Promise.resolve(response({}));
  });
  await flush(); revision = 2; await h.advance(500); assert.equal(catalogs, 2);
  let catalogRepaints = 0;
  h.rt.subscribe(event => { if (event.parts?.has('grid')) catalogRepaints++; });
  second.resolve(response(catalog(66))); await flush(); assert.equal(h.rt.state.unitKeys.BP_Test.code, 66);
  first.resolve(response(catalog(65))); await flush();
  assert.equal(h.rt.state.unitKeys.BP_Test.code, 66, 'older catalog response must not revert a newer key revision');
  assert.equal(catalogRepaints, 1, 'an obsolete catalog must not trigger an additional grid rebuild');
  }

  if (!only || only === 'retry') {
  let retryCatalogs = 0;
  const retry = harness(path => {
    if (path === '/api/status') return Promise.resolve(response(status()));
    if (path === '/api/catalog') return Promise.resolve(++retryCatalogs === 1 ? response({}, false) : response(catalog(67)));
    return Promise.resolve(response({}));
  });
  await flush(); await retry.advance(500);
  assert.equal(retryCatalogs, 2, 'temporary catalog HTTP errors must retry without requiring a session/key change');
  assert.equal(retry.rt.state.unitKeys.BP_Test.code, 67);
  }
  if (!only || only === 'invalid') {
    let polls = 0;
    const invalid = harness(path => Promise.resolve(response(path === '/api/status' ? (++polls === 1 ? status() : null) : {})));
    await flush(); await invalid.advance(2000);
    assert.equal(invalid.rt.state.game, 'offline', 'successful HTTP with invalid data must not reset the failure counter');
  }
  if (!only || only === 'i18n') {
    for (const lang of ['zh', 'en', 'ja', 'fr', 'de', 'es']) {
      const pending = deferred();
      const h = harness(path => path === '/api/ai-params' ? pending.promise : Promise.resolve(response(
        path === '/api/status' ? status() : path === '/api/catalog' ? catalog(65) : {})), lang);
      await flush();const failed = h.rt.aiParams().then(() => null, error => error);
      await h.advance(5000);const error = await failed;
      assert.equal(error.code, 'readTimeout');assert.equal(error.detail, h.i18n.t('reason.readTimeout'), lang);
      for (const key of ['reason.readTimeout', 'reason.submissionUnknown', 'reason.statApplyAbort', 'runtime14.httpRejected', 'runtime14.commandLimit',
        'runtime14.poolsReadFailed', 'runtime14.poolsSaveFailed', 'runtime14.unitMissing', 'runtime14.catalogReadFailed']) {
        assert(h.i18n.keys(lang).includes(key), `${lang}: missing ${key}`);
        const text = h.i18n.t(key, { status: 503, n: 100, unit: 'TestUnit' });
        assert.notEqual(text, key);assert(!/\{\w+\}/.test(text), `${lang}: unfilled parameter in ${key}`);
      }
    }
  }
  console.log('runtime_resilience: PASS (hung reads expire and recover, late status/catalog ignored, catalog HTTP retry)');
})().catch(error => { console.error(error); process.exitCode = 1; });
