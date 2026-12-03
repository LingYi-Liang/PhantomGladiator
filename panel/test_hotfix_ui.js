const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const uiDir = process.argv[2] || path.join(__dirname, 'prototype');
const runtime = fs.readFileSync(path.join(uiDir, 'real-runtime.js'), 'utf8');
const app = fs.readFileSync(path.join(uiDir, 'app.js'), 'utf8');
const i18n = require('./test_i18n_runtime')();
const flush = async () => { for (let i=0; i<15; i++) await Promise.resolve(); };
const state = (options={}) => ({supported:true,acknowledged:false,enabled:false,revision:0,status:'idle',notes:{zh:[],en:[]},...options});

function native() {
  const messages=[], events=[], http=[];
  let receive;
  const webview={addEventListener(type,fn){if(type==='message') receive=fn;},postMessage(msg){messages.push(msg);}};
  const context=vm.createContext({window:{chrome:{webview}},document:{hidden:false,documentElement:{lang:'en'},addEventListener(){}},
    setTimeout:()=>1,clearTimeout(){},Date,AbortController,fetch:async url=>{
      http.push(url);return {ok:true,json:async()=>({game:{},queue:[]})};
    }});
  vm.runInContext(runtime,context);
  const rt=context.window.PGRuntime;
  rt.subscribe(e=>events.push(e));
  const send = data=>receive({data});
  const reply = (request, result) => send({reply:request.id,ok:true,result});
  return {rt,send,reply,messages,events,http,
    async info(value,channel='github',gamePath=''){reply(messages.find(row=>row.method==='info'),{channel,appVersion:'0.41.0',modBuild:'v0.41.0',hotfix:value,gamePath});await flush();}
  };
}
function section(start,end) {
  const a=app.indexOf(start), b=app.indexOf(end,a+start.length);
  assert(a>=0 && b>a,start);return app.slice(a,b);
}
function view(h) {
  const notices=[],dialogs=[];
  const c=vm.createContext({ui:{busy:new Set(),onboarding:false},S:h.rt.state,RT:h.rt,I18N:i18n,t:(k,params)=>i18n.t(k,params),
    dlg:null,fromNexus:()=>h.rt.state.channel==='nexus',esc:x=>String(x).replaceAll('<','&lt;').replaceAll('>','&gt;'),icon:()=>'',
    $:()=>null,document:{hidden:false,body:{classList:{remove(){}}},contains:()=>false},showLanguageNotice(){},
    toast:n=>notices.push(n),openDialog:(kind,html)=>{dialogs.push({kind,html});c.dlg={kind,wrap:{remove(){}}};},
    setDialog:html=>{dialogs.at(-1).html=html;}});
  vm.runInContext(section('  function hotfixAvailable()', '  function settingsHTML()')+
    section('  function closeDialog(', '  // ---------- Toasts'),c);
  const listener=vm.runInContext('(event)=>{switch(event.type){'+section('      case "hotfix":','      case "state":')+'}}',c);
  h.rt.subscribe(listener);
  return {c,notices,dialogs};
}
(async()=>{
  for(const [cap,channel] of [[undefined,'github'],[state(),'nexus']]){
    const h=native();await h.info(cap,channel);const v=view(h);v.c.queueHotfixNotice();
    assert.equal(v.c.hotfixControlsHTML(),'');assert.equal(v.dialogs.length,0);
    await assert.rejects(h.rt.update.setHotfix(true),e=>e.code==='updatesOff');
    assert.deepEqual(h.messages.map(m=>m.method),['info']);assert(h.http.every(p=>p.startsWith('/api/')));
  }
  for(const lang of ['zh','en']){
    i18n.set(lang);
    const h=native();await h.info(state());const {c,notices,dialogs}=view(h);
    c.ui.onboarding=true;c.queueHotfixNotice();assert.equal(dialogs.length,0);
    c.ui.onboarding=false;c.ui.languageNotice='fr';c.showHotfixNotice();assert.equal(dialogs.length,0);
    c.ui.languageNotice=null;c.dlg={kind:'existing'};c.showHotfixNotice();assert.equal(c.dlg.kind,'existing');
    c.dlg=null;c.document.hidden=true;c.showHotfixNotice();assert.equal(dialogs.length,0);
    c.document.hidden=false;c.showHotfixNotice();c.queueHotfixNotice();
    assert.equal(dialogs.length,1);assert.equal(dialogs[0].kind,'hotfix-intro');
    for(const k of ['hotfix.introTitle','hotfix.enable','hotfix.keepOff','hotfix.introBody','hotfix.introChoice']) {
      assert(i18n.keys(lang).includes(k));assert(dialogs[0].html.includes(i18n.t(k)));
    }
    assert.deepEqual(h.messages.map(m=>m.method),['info']);
    if(lang==='zh') {
      c.closeDialog();const no=h.messages.at(-1);assert.deepEqual({...no.params},{enabled:false});
      h.reply(no,state({acknowledged:true,status:'disabled'}));await flush();
      c.queueHotfixNotice();assert.equal(dialogs.length,1);
    }
    const accepted=c.saveHotfixPreference(true);
    const yes=h.messages.at(-1);assert.equal(yes.method,'setHotfix');assert.equal(yes.params.enabled,true);
    h.reply(yes,state({acknowledged:true,enabled:true}));await accepted;
    assert.equal(c.dlg,null);c.queueHotfixNotice();assert.equal(dialogs.length,1);
    assert(c.hotfixControlsHTML().includes('aria-checked="true"'));
    const notes={zh:['修复阵营 <script>'],en:['Fixed allegiance <script>']};
    const committed=state({enabled:true,acknowledged:true,revision:2,status:'applied',notes});
    h.send({event:'hotfix',state:committed});h.send({event:'hotfix',state:committed});
    assert.equal(notices.length,1);assert.equal(notices[0].actions[0].action,'hotfix-notes');assert.equal(c.dlg,null);
    assert(c.hotfixControlsHTML().includes('data-action="hotfix-notes"'));
    assert(c.hotfixNotesHTML().includes(notes[lang][0].replace('<script>','&lt;script&gt;')));
    const off=c.saveHotfixPreference(false);h.reply(h.messages.at(-1),{...committed,enabled:false,status:'disabled'});await off;
    assert(c.hotfixControlsHTML().includes('aria-checked="false"'));
    assert(c.hotfixControlsHTML().includes('data-action="hotfix-notes"'));
    const failed=c.saveHotfixPreference(true);h.send({reply:h.messages.at(-1).id,ok:false,error:{code:'hotfixSettings'}});
    await failed;assert.equal(notices.at(-1).kind,'error');assert(!h.rt.state.hotfix.enabled);
    const next=native();await next.info(h.rt.state.hotfix);const again=view(next);again.c.queueHotfixNotice();
    assert.equal(again.dialogs.length,0);assert.equal(next.messages.length,1);
  }
  const startup=native(), patch=state({acknowledged:true,enabled:true,revision:4,status:'applied',notes:{zh:['修复'],en:['Fix']}});
  startup.send({event:'hotfix',state:patch});await startup.info(state({enabled:true,acknowledged:true}));assert.equal(startup.rt.state.hotfix.revision,4);
  const display=native();await display.info(state());const {c}=view(display);
  c.ui.update={phase:'ready',info:{version:'0.41.1'}};c.S.gameRunning=false;c.installedVersion=()=>'0.41.0';
  c.dlg={kind:'update'};c.renderTopbar=()=>{};let html;
  c.setDialog=body=>{html=body;};
  vm.runInContext(section('  function updateHTML()', '  async function checkUpdate(')+
    section('  async function installUpdate()', '  // ---------- History drawer'),c);
  for(const code of ['gameFilesBusy','gameRunning']){
    const attempt=c.installUpdate();
    assert.equal(c.ui.update.phase,'installing');
    const rpc=display.messages.at(-1);
    await c.installUpdate();assert.equal(display.messages.at(-1),rpc,'double click during install');
    display.send({reply:rpc.id,ok:false,error:{code}});await attempt;
    assert.equal(c.ui.update.phase,'ready');assert(html.includes(i18n.t('reason.'+code)));
    assert(html.includes('data-action="update-install"') && html.includes('data-action="dialog-close"'));
  }
  const retry=c.installUpdate();display.reply(display.messages.at(-1),true);await retry;assert.equal(c.ui.update.phase,'done');
  c.ui.update.phase='ready';c.updateHTML=()=>c.ui.update.phase;
  const invalid=c.installUpdate();display.send({reply:display.messages.at(-1).id,ok:false,error:{code:'verify'}});
  await invalid;assert.equal(c.ui.update.phase,'available');
  const full=native();await full.info(state({acknowledged:true,enabled:false,fullSync:'pending'}),'github','fixture');
  const previous=full.messages.at(-1);assert.equal(previous.method,'components');
  const after=view(full);assert(after.c.hotfixControlsHTML().includes(i18n.t('hotfix.full.pending')));
  full.send({event:'hotfix',state:state({acknowledged:true,enabled:false,fullSync:'applied'})});
  const current=full.messages.at(-1);assert.equal(current.method,'components');assert.notEqual(current.id,previous.id);
  full.reply(current,[{id:'mod',ok:true}]);await flush();full.reply(previous,[{id:'mod',ok:false}]);await flush();
  assert(full.rt.state.installed && after.c.hotfixControlsHTML().includes(i18n.t('hotfix.full.applied')));
  console.log('PASS first-use choice and dismissal, delayed host info, two languages, retained preference and notes, quiet receipts, Nexus/older hosts and full installation retry');
})().catch(e=>{console.error(e);process.exitCode=1;});
