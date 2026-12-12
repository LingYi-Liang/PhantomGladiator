const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const i18n = require("./test_i18n_runtime")();
const uiDir = path.join(__dirname, "prototype");
const app = fs.readFileSync(path.join(uiDir, "app.js"), "utf8");
function part(start, end) {
  const from = app.indexOf(start), to = app.indexOf(end, from + start.length);
  assert(from >= 0 && to > from, start);
  return app.slice(from, to);
}
const previous = {"近距离进攻概率": 0.25, "立回-近距离闪避权重": 0};
const ui = {aiValues: {...previous}, busy:new Set(), page:'arena'};
const S = {arenaRosterSession:'first', poolStatus:{scope:'fixture'}};
const RT = {online:()=>true, aiParams:async()=>({values:{...previous}})};
let html, sent;
const context = vm.createContext({
  window: {}, ui, S, RT, dlg:null, toast() {}, I18N: i18n, t: (key, args) => i18n.t(key, args), esc: String, icon: () => "",
  openDialog: (_, body) => { html = body; }, closeDialog() {}, renderAi() {},
  async run(action, {payload}) { assert.equal(action, "set_ai_params"); sent = payload.values; return {status: "succeeded"}; },
});
vm.runInContext(fs.readFileSync(path.join(uiDir, "ai-params.js"), "utf8"), context);
vm.runInContext(part("  const AI_GROUPS =", "  function renderAi()") +
  "\nthis.choose = ({" + part('    "ai-preset":', '    "boss-combos":') + '})["ai-preset"];', context);

async function check() {
  const fields = context.window.PG_AI_PARAMS;
  const swing = fields.find(field => field.name === "玩家开始近战攻击-格挡权重");
  assert.match(swing.label.zh, /玩家/);
  assert.match(swing.label.en, /player/i);
  assert(!swing.tip.en.includes("0 means never"), "a branch weight cannot disable blocking in other branches");
  i18n.set("zh");
  await context.openAi();
  assert.equal(ui.aiDraft["立回-近距离闪避权重"], "0", "opening an old manual save must not change it");
  const dodgeDistanceRow = () => html.split("</label>").find(row => row.includes('data-field="闪避敌人近战攻击的距离"'));
  assert(dodgeDistanceRow().includes("厘米，100 = 1 米</small>"), "an unknown distance range shows only its unit");
  context.choose({dataset: {}});
  const all = {...ui.aiDraft};
  for (const key of ["近距离进攻概率", "中距离进攻概率", "远距离进攻概率", "重新规划-进攻欲望"]) assert.equal(all[key], "1", key);
  assert.equal(all["立回-近距离闪避权重"], "500", "full attack must not turn off close dodges");
  assert.equal(all["立回-中距离闪避权重"], "300", "full attack must not turn off mid-range dodges");
  assert.equal(all["玩家开始近战攻击-闪避权重"], "200");
  assert.equal(all["远程攻击发射-闪避权重"], "500");
  for (const event of ["玩家开始近战攻击", "远程攻击发射"]) {
    const dodge = Number(all[event + "-闪避权重"]);
    const block = Number(all[event + "-格挡权重"]), counter = Number(all[event + "-针对动作权重"]);
    assert(block > 0 && counter > 0 && dodge >= block + counter, event);
    assert.equal(all[event + "-无行为权重"], "0");
  }
  assert(Number(all["闪避敌人近战攻击的距离"]) > 0 && Number(all["玩家开始近战攻击-闪避距离"]) > 0);
  assert.equal(all["无视子弹开始事件"], "0");
  assert(Number(all["立回-退出立回距离"]) < Number(all["立回-近距离分界线"]));
  assert.deepEqual(Object.keys(all).sort(), Array.from(fields, field => field.name).sort());
  assert.deepEqual(ui.aiValues, previous, "preview must not replace the last saved settings");
  assert.equal(sent, undefined);
  assert(html.includes(">全部拉满</button>"));
  i18n.set("en"); context.aiDialog();
  assert(html.includes(">Max everything</button>"));
  assert(dodgeDistanceRow().includes("Centimeters, 100 = 1 m</small>"));

  ui.aiDraft = {"近距离进攻概率": "0.25"};
  context.choose({dataset: {group: "movement"}});
  assert.equal(ui.aiDraft["近距离进攻概率"], "0.25", "a group button must not replace another group's values");
  const movement = Array.from(fields).filter(field => field.group === "movement").map(field => field.name);
  assert.deepEqual(Object.keys(ui.aiDraft).sort(), [...movement, "近距离进攻概率"].sort());
  for (const group of ["attack", "range", "defense"]) context.choose({dataset: {group}});
  assert.deepEqual({...ui.aiDraft}, all, "combining the four groups is the same full preset");
  ui.aiDraft["玩家开始近战攻击-闪避权重"] = "155";
  await context.saveAi();
  assert.equal(sent["玩家开始近战攻击-闪避权重"], 155, "manual change after preview");
  assert.equal(sent["立回-近距离闪避权重"], 500);
  assert.equal(sent["中距离进攻概率"], 1);
  assert.equal(sent["无视子弹开始事件"], 0);
  assert.equal(Object.keys(sent).length, fields.length);
  context.aiDialog();
  assert.equal(ui.aiDraft["玩家开始近战攻击-闪避权重"], "155", "reopen the saved values");
  const defer=()=>{let resolve,reject;const promise=new Promise((yes,no)=>{resolve=yes;reject=no});return {promise,resolve,reject};};
  S.arenaRosterSession='slow';
  const delayed=defer();let calls=0;RT.aiParams=()=>{calls++;return delayed.promise;};
  const first=context.loadAiValues(), clicked=context.openAi();
  await Promise.resolve();
  assert.equal(calls,1);assert.notEqual(ui.aiDraftScope, JSON.stringify([true,'slow','fixture']));
  delayed.resolve({values:{...previous}});await first;await clicked;
  assert.equal(ui.aiDraft['立回-近距离闪避权重'],'0');
  ui.aiDraft['近距离进攻概率']='0.8';await context.saveAi();
  assert.equal(sent['立回-近距离闪避权重'],0);
  S.arenaRosterSession='unreadable';RT.aiParams=async()=>{throw Error('read failed')};
  const priorWrite=sent;await context.openAi();await context.saveAi();assert.equal(sent,priorWrite);
  RT.aiParams=async()=>({values:{...previous}});await context.openAi();
  assert.equal(ui.aiDraft['近距离进攻概率'],'0.25');
  S.arenaRosterSession='older';const slow=defer();RT.aiParams=()=>slow.promise;
  const old=context.openAi();await Promise.resolve();
  S.arenaRosterSession='newer';RT.aiParams=async()=>({values:{'近距离进攻概率':0.6}});await context.openAi();
  slow.resolve({values:{'近距离进攻概率':0.1}});await old;
  assert.equal(ui.aiDraft['近距离进攻概率'],'0.6');
  context.run=async()=>({status:'failed'});ui.aiDraft['近距离进攻概率']='0.9';await context.saveAi();
  await context.openAi();assert.equal(ui.aiDraft['近距离进攻概率'],'0.9','failed writes keep the draft');
  context.run=async()=>({status:'uncertain'});
  RT.aiParams=async()=>({values:{'近距离进攻概率':0.6,'中距离进攻概率':0.3}});
  await context.saveAi();
  assert.equal(ui.aiDraft['近距离进攻概率'],'0.9');
  assert.equal(ui.aiDraft['中距离进攻概率'],'0.3','a confirmed readback must preserve newer untouched settings before retry');
  console.log("PASS full AI preset, scoped group buttons, manual editing and combined numeric payload");
}
check().catch(error => { console.error(error); process.exitCode = 1; });
