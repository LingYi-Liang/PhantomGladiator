"use strict";
// Prototype-only stand-in for panel/backend.py and the game. It keeps the real command names
// (spawn, select_unit, start, stop, clear_neutral, toggle_spectator, toggle_stat_match, toggle_camera,
// exit_camera, configure_keys, configure_unit_key, refresh_catalog) and the same job states, but uses timers
// instead of the file bridge. Nothing in this file touches the game.
const MockRuntime = (() => {
  const listeners = new Set();
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  // Equal stats mirrors stat_match.lua: the switch is saved (Runtime/stat-match-settings.tsv),
  // the baseline only lives while the game runs. Two spawn-stat sets are the ones read in game.
  const MATCH_KEY = "pg-proto.statMatch";
  const KNOWN_STATS = {
    BP_Monster_AHua_GuiTouDao: { hp: 9000, shachi: 800, atk: 70, satk: 33 },
    BP_Monster_MoTian: { hp: 12000, shachi: 1200, atk: 84, satk: 39.6 },
  };
  function statsFor(id) {
    if (KNOWN_STATS[id]) return KNOWN_STATS[id];
    let h = 0;
    for (const c of id) h = (h * 31 + c.charCodeAt(0)) >>> 0;
    const boss = PG_UNITS.find(u => u.id === id)?.boss;
    const atk = boss ? 55 + (h >> 5) % 40 : 18 + (h >> 5) % 25;
    return {
      hp: boss ? 6000 + (h % 10) * 900 : 800 + (h % 12) * 150,
      shachi: boss ? 600 + ((h >> 3) % 8) * 100 : 150 + ((h >> 3) % 6) * 50,
      atk,
      satk: Math.round(atk * (boss ? 4.5 : 4)) / 10,
    };
  }
  let savedMatch = false;
  try { savedMatch = localStorage.getItem(MATCH_KEY) === "true"; } catch { /* storage may be unavailable */ }
  // Summon difficulty mirrors spawn_difficulty.lua: saved like Runtime/spawn-difficulty.tsv; the game plays on Easy.
  const DIFF_KEY = "pg-proto.difficulty";
  let savedDiff = "FOLLOW";
  try { savedDiff = localStorage.getItem(DIFF_KEY) || "FOLLOW"; } catch { /* storage may be unavailable */ }
  // The summon level choice mirrors Runtime/spawn-level-settings.tsv: the mode, the custom level, each unit's pick.
  const LEVEL_KEY = "pg-proto.level";
  let savedLevel = {};
  try { savedLevel = JSON.parse(localStorage.getItem(LEVEL_KEY) || "{}") || {}; } catch { /* storage may be unavailable */ }
  // Fun features mirror fun_features.lua: player-only switches saved like Runtime/fun-features.tsv.
  const FUN_KEY = "pg-proto.fun";
  let savedFun = {};
  try { savedFun = JSON.parse(localStorage.getItem(FUN_KEY) || "{}") || {}; } catch { /* storage may be unavailable */ }
  // 不倒下 mirrors immortal_teams.lua: one saved switch per team (Runtime/immortal-teams.tsv).
  const IMMORTAL_KEY = "pg-proto.immortal";
  let savedImmortal = {};
  try { savedImmortal = JSON.parse(localStorage.getItem(IMMORTAL_KEY) || "{}") || {}; } catch { /* storage may be unavailable */ }
  // The on-screen clock switch mirrors battle_clock_hud.lua (Runtime/clock-hud.tsv).
  const CLOCK_HUD_KEY = "pg-proto.clockHud";
  let savedClockHud = false;
  try { savedClockHud = localStorage.getItem(CLOCK_HUD_KEY) === "true"; } catch { /* storage may be unavailable */ }
  // The execution camera switch mirrors execution_camera.lua (Runtime/execution-camera.tsv).
  const EXEC_CAM_KEY = "pg-proto.executionCamera";
  const COMPANION_EXEC_KEY = "pg-proto.companionExec";
  const UNIT_RULES_KEY = "pg-proto.unitRules";
  let savedUnitRules = {};
  try { savedUnitRules = JSON.parse(localStorage.getItem(UNIT_RULES_KEY)) || {}; } catch { /* storage may be unavailable */ }
  let savedCompanionExec = false;
  try { savedCompanionExec = localStorage.getItem(COMPANION_EXEC_KEY) === "true"; } catch { /* storage may be unavailable */ }
  let savedExecCam = false;
  try { savedExecCam = localStorage.getItem(EXEC_CAM_KEY) === "true"; } catch { /* storage may be unavailable */ }
  const poolKey = "pg-proto.monsterPools";
  let savedPools = { revision: 0, pools: [] };
  try { savedPools = JSON.parse(localStorage.getItem(poolKey) || "null") || savedPools; } catch { /* storage may be unavailable */ }
  const s = {
    monsterPools: savedPools,
    poolStatus: { scope: "demo", supported: false, keys: {}, error: "" },
    game: "ready",              // offline | connecting | notInMap | ready | mismatch
    gameRunning: true,          // the updater refuses to replace mod files while the game runs
    appVersion: "0.26.2",
    // ?channel=nexus previews the Nexus Mods build, which has no update check or download.
    channel: typeof location !== "undefined" && new URLSearchParams(location.search).get("channel") === "nexus" ? "nexus" : "github",
    modVersion: "0.26.2",
    blue: 0, red: 0, neutral: 0,  // alive (HP above 0), like blue_count / red_count / neutral_count
    companion: 0,               // companions follow the player and stay through "stop and clear" (companion_count)
    companionFailures: 0,
    // Fallen units stay registered until cleanup (arena_dead_count, neutral_owned_records).
    down: { blue: 0, red: 0, neutral: 0, companion: 0 },
    unreadable: 0,              // HP could not be read (arena_unreadable_count); not counted as alive or fallen
    freeCam: false,             // F6 observer camera: forces spectator on, locks HP, hides the player
    team: "blue",               // the game's current summon team (F2 cycles it)
    spectator: false,
    spectatorPhase: "",         // "" | "switching" | "restoring"
    // baseline: { id, hp, shachi, atk, satk } spawn stats; reset: cleared because the field emptied
    icons: {},                  // the prototype has no game pictures: cards show the first character
    unitNames: null,            // and no game names: units.js's Chinese names
    statMatch: { enabled: savedMatch, mode: savedMatch ? "match" : "game", modeSupported: true, baseline: null, matched: 0, failures: 0, reset: false, customCount: 0, customized: 0, rejected: [], rejectedCount: 0, values: {} },
    // level: FOLLOW | EASY | NORMAL | HARD | NIGHTMARE for new units; game: the game's own level
    difficulty: { level: savedDiff, game: "Easy", supported: true, failures: 0, skipped: 0, aiFailed: 0, summonLevel: 18, summonLevelUnit: "BP_Monster_BaiheDisciple_Knife" },
    // Where a summon's level comes from (HOME | HERE | CUSTOM) and each unit's places in the game, as the mod writes them.
    combo: { supported: true, on: false },
    level: { supported: true, mode: savedLevel.mode || "HOME", custom: savedLevel.custom ?? null, cycle: savedLevel.cycle ?? 0, homes: mockHomes(savedLevel.picks || {}) },
    // shachiState: off | locked | failed; guardState: off | waiting | ready | failed; deflects/dodges pressed so far
    fun: { supported: true, shachi: !!savedFun.shachi, deflect: !!savedFun.deflect, dodge: !!savedFun.dodge,
      shachiState: savedFun.shachi ? "locked" : "off", guardState: savedFun.deflect || savedFun.dodge ? "waiting" : "off", deflects: 0, dodges: 0 },
    // A side switched on here never loses a unit; locked counts the units held up right now.
    immortal: { supported: true, blue: !!savedImmortal.blue, red: !!savedImmortal.red, companion: !!savedImmortal.companion, locked: 0, failures: 0 },
    clock: { state: "", seconds: 0 },   // the fight's game seconds: running while fighting, ended once one side is out
    clockHud: { supported: true, on: savedClockHud, state: savedClockHud ? "waiting" : "off" },  // off | waiting | shown | failed
    executionCamera: { supported: true, on: savedExecCam, state: savedExecCam ? "waiting" : "off" },  // off | waiting | running
    companionExec: { supported: true, on: savedCompanionExec },
    companionGrabBlock: { supported:true, on:false },
    companionPass: { supported: true, on: true },
    companionMinionExec: { supported: true, on: false },
    offCombatRegen: { supported: true, on: false, state: "off", failures: 0 },
    companionManagerRevision: 0,
    companionStats: { supported: true, mode: "game", customCount: 0, customized: 0, failures: 0, rejected: [], rejectedCount: 0, values: {} },
    eyesKeysSupported:true,
    selfieKeysSupported:true,
    studioKeysSupported:true,
    selfie: { supported: true, studio: true, mode: "", on: false, ready: false, target: "", posed: 0, next: false },
    xboxKeysSupported:true,
    track: { eyesSupported:true, supported: true, on: false, framing: "side", resume: 3, target: "", targetClass: "", otherClass: "", targets: [] },
    unitRules: savedUnitRules,
    unitRulesSupported: true,
    remoteReflectSupported: true,
    xianzhePhantomSupported: true,
    menghuaStageSupported: true,
    fight: "idle",              // idle | fighting | ended
    winner: "",                 // blue | red | draw
    cleanup: "",                // "" | restore_pending (one more cleanup) | spawn_uncertain (restart the game)
    stopOutcome: "ok",          // ok | partial (next cleanup leaves one restore record) | stuck (every cleanup does)
    // The eight function keys (BINDING_NAMES in backend.py) start unbound; each is null or { code, mods }.
    dismissKeySupported: true,
    weatherKeysSupported:true,weather:{supported:true,choice:"map"},teleport:{supported:true,pending:false,canReturn:false,message:"",keysRevision:0,keys:{}},
    hunKeysSupported: true,
    battleMusic: { supported: true, mode: "NATIVE", track: "MOYUAN_P1", state: "native", message: "保留原版音乐", playing: 0 },
    keys: { toggle_photo: null, photo_panel: null, toggle_selfie: null, selfie_pose: null, selfie_next: null, selfie_shot: null, spawn: null, start: null, stop: null, refresh_catalog: null, toggle_camera: null, exit_camera: null, cycle_team: null, toggle_spectator: null, recall_companions: null, dismiss_companions: null, hun_blue: null, hun_red: null, hun_companion: null, hun_neutral: null, toggle_time_stop: null, toggle_track: null, track_pick: null, track_next: null },
    unitKeys: {},               // unitId -> { code, mods }
    nextOutcome: "ok",          // ok | error | uncertain | matchWarn | matchAbort (next spawn only)
    updateScenario: "available",// available | latest | offline
    scan: null,                 // { done, total } while a full scan runs
    synced: null,               // last select_unit payload the game confirmed
    // The queue (backend.py): commands the game has not answered. queueScenario "stuck" (demo panel) holds every new
    // command behind a leftover command file, as a player's queue was held up to v0.38.0, until it is cleared.
    queue: null,
    queueScenario: "ok",
    // 时停 and the free camera settings (free_camera.lua: Runtime/free-camera-settings.tsv).
    frozen: false,
    camSettings: { supported: true, speed: 900, turn: 100, smooth: 40 },
    installed: false,           // loader + mod present in the chosen game folder
  };
  const jobs = [];
  let seq = 270, fightTimer = null, scanTimer = null, clockTimer = null, releaseHeld = null;

  const emit = event => { for (const fn of listeners) fn(event || {}); };
  const online = () => ["notInMap", "ready", "mismatch"].includes(s.game);
  const ready = () => s.game === "ready" || s.game === "mismatch";
  const fail = code => Object.assign(new Error(code), { code });
  // Every unit the app still holds, alive or fallen; cleanup and the equal-stats reset go by this.
  const owned = () => s.blue + s.red + s.neutral + s.down.blue + s.down.red + s.down.neutral;   // companions are not the arena's

  // A few units' places in the game (native_levels.lua), with the default the mod would pick and the player's own pick.
  function mockHomes(picks) {
    const homes = {
      BP_Monster_YuCong_FirstTime: { default: 0, options: [{ level: 15, source: "native", map: "悲泣溪谷", part: "A", count: 1 }] },
      BP_Monster_AHua_GuiTouDao: { default: 0, options: [{ level: 3, source: "native", map: "悲泣溪谷", part: "C", count: 1 }] },
      BP_Monster_MaleThug_Sword_Blue: { default: 1, options: [{ level: 2, source: "native", map: "悲泣溪谷", part: "B", count: 4 }, { level: 3, source: "native", map: "悲泣溪谷", part: "C", count: 9 }, { level: 10, source: "native", map: "庞镇地区", part: "A", count: 2 }] },
      BP_Monster_BaiheDisciple_Knife: { default: 0, options: [{ level: 4, source: "native", map: "血色森林", part: "A", count: 4 }, { level: 7, source: "native", map: "陆家村地区", part: "A", count: 9 }, { level: 13, source: "native", map: "庞镇地区", part: "A", count: 4 }, { level: 18, source: "native", map: "梅谷湖", part: "", count: 2 }, { level: 19, source: "native", map: "梅谷湖", part: "B", count: 24 }] },
    };
    for (const [id, h] of Object.entries(homes)) {
      const level = picks[id], i = h.options.findIndex(o => o.level === level);
      if (level != null && i < 0) h.options.push({ level, source: "picked", map: "", part: "", count: 0 });
      h.picked = level == null ? null : i < 0 ? h.options.length - 1 : i;
    }
    return homes;
  }
  function saveLevel() {
    const picks = {};
    for (const [id, h] of Object.entries(s.level.homes)) if (h.picked != null) picks[id] = h.options[h.picked].level;
    try { localStorage.setItem(LEVEL_KEY, JSON.stringify({ mode: s.level.mode, custom: s.level.custom, cycle: s.level.cycle, picks })); } catch { /* ignore */ }
  }

  async function command(action, payload = {}) {
    if (!online()) throw fail("offline");
    if (["spawn", "start", "toggle_spectator"].includes(action) && !ready()) throw fail("notInMap");
    if (action === "toggle_camera" && !s.freeCam && !ready()) throw fail("notInMap");
    const job = { id: ++seq, action, payload, status: "pending", created: Date.now() };
    jobs.unshift(job);
    if (jobs.length > 50) jobs.pop();
    if (action === "toggle_spectator") s.spectatorPhase = s.spectator ? "restoring" : "switching";
    emit({ type: "job", job });
    if (s.queueScenario === "stuck") {
      const held = jobs.filter(j => j.status === "pending");
      s.queue = { count: held.length, since: s.queue?.since || Date.now(), code: "orphan_inbox", detail: "", stuck: true };
      emit({ type: "state", parts: new Set(["queue"]) });
      await new Promise(resolve => { const before = releaseHeld; releaseHeld = () => { before?.(); resolve(); }; });
      return job;
    }
    await wait(action === "select_unit" ? 240 : 600 + Math.random() * 500);
    apply(job);
    job.finished = Date.now();
    emit({ type: "job", job });
    return job;
  }

  const cmBase="active,5,1,1,game,1,auto_return,50,10";
  const cmPreview={ready:true,session:"preview",revision:0,inherited:true,profiles:{all:cmBase,mu:cmBase},units:[]};
  let cmSerial=0;
  function addPreview(path,dual) {
    const phase=path.includes("MuXiaoKui_P2")?"2":path.includes("MuXiaoKui")?"1":"0";
    cmPreview.units.push({id:"C"+(++cmSerial)+"-preview",path,phase,dual,revision:1,state:"following",profile:phase==="0"?cmPreview.profiles.all:cmPreview.profiles.mu});
  }
  function apply(job) {
    const p = job.payload;
    job.status = "succeeded";
    switch (job.action) {
      case "spawn": {
        if (s.cleanup) { job.status = "failed"; job.code = s.cleanup === "spawn_uncertain" ? "uncertainSpawn" : "unfinished"; return; }
        const outcome = s.nextOutcome;
        s.nextOutcome = "ok";
        if (outcome === "error") { job.status = "failed"; job.code = "spawnFailed"; return; }
        if (outcome === "uncertain") { job.status = "uncertain"; job.code = "noAck"; return; }
        const m = s.statMatch;
        m.reset = false;            // units are about to appear, so "the field was cleared" no longer holds
        if (m.mode === "custom" && p.team !== "companion") {
          s[p.team] += p.count; job.spawned = p.count; m.customized += p.count;
          const v = m.values;
          m.rejected = [["Health", "Health_Max"], ["Shield", "Shield_Max"], ["Shachi", "Shachi_Max"]].filter(([c, max]) => v[c] != null && v[max] != null && v[c] > v[max]).map(([c]) => c);
          m.rejectedCount = m.rejected.length;
          return;
        }
        if (m.enabled && outcome === "matchAbort") {
          // The rollback could not be confirmed: the batch stops and that unit stays for cleanup.
          s[p.team] += 1;
          job.spawned = 1;
          m.failures++;
          job.status = "failed";
          job.code = "matchAbort";
          return;
        }
        s[p.team] += p.count;
        job.spawned = p.count;
        if (p.team === "companion") { for(let i=0;i<p.count;i++) addPreview(p.unit_id,false);s.companionManagerRevision++;if (s.companionStats.mode === "custom") s.companionStats.customized += p.count; return; }
        if (!m.enabled) return;
        if (outcome === "matchWarn") { m.failures += p.count; job.warning = "matchFailed"; return; }
        if (!m.baseline) { m.baseline = { id: p.unit_id, ...statsFor(p.unit_id) }; m.matched += p.count - 1; }
        else m.matched += p.count;
        return;
      }
      case "select_unit":
        s.synced = { ...p };
        s.team = p.team;
        return;
      case "start":
        if (!s.blue || !s.red) { job.status = "failed"; job.code = "needBoth"; return; }
        startFight();
        return;
      case "stop":
        job.cleared = owned();
        clearTimeout(fightTimer);
        clearInterval(clockTimer);
        s.clock = { state: "", seconds: 0 };
        // Like arena_controller.lua: units go, but an unconfirmed restore leaves restore_pending.
        const partial = (s.stopOutcome === "partial" && job.cleared > 0) || s.stopOutcome === "stuck";
        if (s.stopOutcome === "partial") s.stopOutcome = "ok";
        Object.assign(s, { blue: 0, red: 0, neutral: 0, down: { blue: 0, red: 0, neutral: 0, companion: s.down.companion }, unreadable: 0, fight: "idle", winner: "", cleanup: partial ? "restore_pending" : "" });
        if (partial) { job.status = "failed"; job.code = "restorePending"; job.message = `清理读回：已失效/进入销毁=${job.cleared}，待确认=0；恢复确认=false`; }
        releaseBaseline();
        return;
      case "toggle_time_stop":
        // Outside the free camera it opens first, frozen; leaving the camera ends it.
        if (!s.freeCam) { setFreeCam(true); s.frozen = true; job.message = "已进入自由观战；时停：游戏已暂停，镜头照常移动"; return; }
        s.frozen = !s.frozen;
        job.message = s.frozen ? "时停：游戏已暂停，镜头照常移动" : "已解除时停";
        return;
      case "set_free_camera":
        Object.assign(s.camSettings, { speed: job.payload.speed, turn: job.payload.turn, smooth: job.payload.smooth });
        return;
      case "toggle_track":
      case "track_pick":
      case "track_next": {
        // Outside the free camera it opens first; the demo's field stands in for the units on it.
        if (job.action === "toggle_track" && s.track.on) {
          Object.assign(s.track, { on: false, target: "", targetClass: "", otherClass: "" });
          job.message = "镜头跟踪已关闭";
          return;
        }
        if (!s.freeCam) setFreeCam(true);
        const list = [["1001", "BP_Monster_MoTian_C", "blue"], ["1002", "BP_Monster_AHua_GuiTouDao_C", "red"]].map(([key, cls, team]) => ({ key, cls, team }));
        const at = list.findIndex(u => u.key === s.track.target);
        const chosen = list[job.action === "track_next" ? (at + 1) % list.length : Math.max(at, 0)], other = list.find(u => u !== chosen);
        Object.assign(s.track, { on: true, targets: list, target: chosen.key, targetClass: chosen.cls, otherClass: other.cls });
        job.message = "镜头跟踪已开启";
        return;
      }
      case "toggle_photo":
      case "toggle_selfie": {
        const duo = job.action === "toggle_selfie";
        const mode = duo ? "duo" : "free";
        if (s.selfie.on && s.selfie.mode === mode) { setFreeCam(false); return; }
        if (s.freeCam && !s.selfie.on || duo && !s.companion) {
          job.status = "failed";
          job.message = s.freeCam && !s.selfie.on ? "selfie.exitObserver" : "selfie.summonFirst";
          return;
        }
        setFreeCam(true);
        s.spectator = s.spectatorBeforeCam;
        s.frozen = true;
        Object.assign(s.selfie, { on: true, ready: true, mode, target: duo ? cmPreview.units[0]?.path || "" : "",
          posed: duo ? 2 : 0, style: 1, next: duo && s.companion > 1 });
        return;
      }
      case "photo_panel":
        if (!s.selfie.on) { job.status = "failed"; job.message = "selfie.notReady"; }
        return;
      case "selfie_pose":
        if (!s.selfie.ready) { job.status = "failed"; job.message = "selfie.notReady"; return; }
        s.selfie.style = (s.selfie.style + 1) % 3;
        s.selfie.posed = s.selfie.style ? 2 : 0;
        return;
      case "selfie_next": {
        if (!s.selfie.ready) { job.status = "failed"; job.message = "selfie.notReady"; return; }
        const at = cmPreview.units.findIndex(u => u.path === s.selfie.target);
        s.selfie.target = cmPreview.units[(at + 1) % cmPreview.units.length]?.path || "";
        return;
      }
      case "selfie_shot":
        if (!s.selfie.ready) { job.status = "failed"; job.message = "selfie.notReady"; return; }
        job.message = "selfie.shotSent";
        return;
      case "eyes_player": case "eyes_npc":
        s.freeCam=true;s.track.on=true;s.track.framing="eyes";return;
      case "set_camera_track": {
        const p = job.payload, chosen = s.track.targets.find(u => u.key === p.target);
        Object.assign(s.track, { framing: p.framing, resume: p.resume }, chosen ? { target: chosen.key, targetClass: chosen.cls, otherClass: s.track.targets.find(u => u !== chosen)?.cls || "" } : {});
        return;
      }
      case "repair_save":
        // save_repair.lua run(): one message, parts split by "；".
        job.message = "龙柱：卡在龙柱3（戏梦山庄），走到它附近自动补上；没问题：雷当、冷荼、其他单位写的剧情标记";
        return;
      case "manage_companion": {
        const [id,rev,verb,data]=p.unit_id.split("|"),u=cmPreview.units.find(u=>u.id===id);
        if (Number(rev)!==(u?.revision??cmPreview.revision)) {job.status="failed";return;}
        if (verb==="save" || verb==="inherit") {
          if (u) {u.profile=data;u.revision++;}
          else {cmPreview.profiles[id]=verb==="inherit"?cmPreview.profiles.all:data;cmPreview.revision++;
            if (id==="mu") cmPreview.inherited=verb==="inherit";if (cmPreview.inherited) cmPreview.profiles.mu=cmPreview.profiles.all;}
        } else if (u) {
          if (verb==="switch") {u.phase=u.phase==="1"?"2":"1";u.revision++;}
          u.state=verb==="wait"?"waiting":verb==="pose"&&u.state!=="pose"?"pose":"following";
        }
        s.companionManagerRevision++;emit({type:"state",parts:new Set(["companion"])});return;
      }
      case "summon_mu_companion":
        addPreview(cmPreview.profiles.mu.split(",")[6]==="second"?"BP_Monster_MuXiaoKui_P2":"BP_Monster_MuXiaoKui",true);
        s.companion++;s.companionManagerRevision++;job.spawned=1;emit({type:"state",parts:new Set(["companion"])});return;
      case "recall_companions":
        // companion.lua recall(): the live ones beside the player.
        job.message = s.companion ? `已召回 ${s.companion}/${s.companion} 个随从到身边` : "没有可召回的随从";
        return;
      case "dismiss_companions":
        cmPreview.units.length=0;s.companionManagerRevision++;
        job.cleared = s.companion + s.down.companion;
        s.companion = 0;
        s.down.companion = 0;
        return;
      case "clear_neutral":
        // Only the app's no-team units, fallen ones included; Blue, Red and a running fight stay as they are.
        job.cleared = s.neutral + s.down.neutral;
        s.neutral = 0;
        s.down.neutral = 0;
        releaseBaseline();
        return;
      case "set_boss_combos": s.combo = { supported: true, on: p.enabled }; return;
      case "set_weather": s.weather.choice=p.mode==="restore"?"map":p.mode;return;
      case "teleport": Object.assign(s.teleport,{canReturn:true,message:"已到达"});return;
      case "teleport_back": Object.assign(s.teleport,{canReturn:true,message:"传送前的位置：已到达"});return;
      case "configure_teleport_key":
        if (p.key_code) s.teleport.keys[p.place]={key_code:p.key_code,modifiers:p.modifiers||0,active:true,message:""}; else delete s.teleport.keys[p.place];
        s.teleport.keysRevision++;return;
      case "set_battle_music": Object.assign(s.battleMusic, p, { state: p.mode === "NATIVE" ? "native" : "waiting", message: "设置已保存，进入蓝红对战后生效" }); return;
      case "set_fun_feature": {
        const f = s.fun;
        f[p.feature.toLowerCase()] = p.enabled;
        f.shachiState = f.shachi ? "locked" : "off";
        f.guardState = f.deflect || f.dodge ? (f.deflects || f.dodges ? "ready" : "waiting") : "off";
        try { localStorage.setItem(FUN_KEY, JSON.stringify({ shachi: f.shachi, deflect: f.deflect, dodge: f.dodge })); } catch { /* ignore */ }
        return;
      }
      case "set_stat_mode": {
        const m = s.statMatch;
        Object.assign(m, { mode: p.mode, enabled: p.mode !== "game", baseline: null, matched: 0, failures: 0, reset: false, customized: 0, rejected: [], rejectedCount: 0 });
        if (p.mode === "custom") Object.assign(m, { values: { ...p.values }, customCount: Object.keys(p.values).length });
        return;
      }
      case "set_companion_stats": {
        const c = s.companionStats;
        Object.assign(c, { mode: p.mode, customized: 0, failures: 0, rejected: [], rejectedCount: 0 });
        if (p.mode === "custom") Object.assign(c, { values: { ...p.values }, customCount: Object.keys(p.values).length });
        return;
      }
      case "set_ai_params":
        s.aiParamValues = { ...p.values };
        return;
      case "set_clock_hud":
        s.clockHud = { supported: true, on: p.enabled, state: p.enabled ? (s.fight === "idle" ? "waiting" : "shown") : "off" };
        try { localStorage.setItem(CLOCK_HUD_KEY, String(p.enabled)); } catch { /* ignore */ }
        return;
      case "set_offcombat_regen":
        s.offCombatRegen = { supported: true, on: p.enabled, state: p.enabled ? "on" : "off", failures: 0 };
        return;
      case "set_execution_camera":
        s.executionCamera = { supported: true, on: p.enabled, state: p.enabled ? "waiting" : "off" };
        try { localStorage.setItem(EXEC_CAM_KEY, String(p.enabled)); } catch { /* ignore */ }
        return;
      case "set_companion_grab_block": s.companionGrabBlock={supported:true,on:p.enabled};return;
      case "set_companion_passage": s.companionPass = { supported: true, on: p.enabled }; return;
      case "set_companion_minion_executions": s.companionMinionExec = { supported: true, on: p.enabled }; return;
      case "set_companion_executions":
        s.companionExec = { supported: true, on: p.enabled };
        try { localStorage.setItem(COMPANION_EXEC_KEY, String(p.enabled)); } catch { /* ignore */ }
        return;
      case "set_unit_rule":
        (s.unitRules[p.unit] ||= {})[p.rule] = p.value;
        try { localStorage.setItem(UNIT_RULES_KEY, JSON.stringify(s.unitRules)); } catch { /* ignore */ }
        return;
      case "set_team_immortal":
        s.immortal[p.team] = p.enabled;
        try { localStorage.setItem(IMMORTAL_KEY, JSON.stringify({ blue: s.immortal.blue, red: s.immortal.red, companion: s.immortal.companion })); } catch { /* ignore */ }
        return;
      case "set_spawn_difficulty":
        s.difficulty.level = p.difficulty;
        try { localStorage.setItem(DIFF_KEY, p.difficulty); } catch { /* ignore */ }
        return;
      case "set_spawn_level":
        if (p.mode === "UNIT") {
          const picks = {};
          for (const [id, h] of Object.entries(s.level.homes)) if (h.picked != null) picks[id] = h.options[h.picked].level;
          if (p.level == null) delete picks[p.unit]; else picks[p.unit] = p.level;
          s.level.homes = mockHomes(picks);
        } else if (p.mode === "CYCLE") {
          s.level.cycle = p.level;
        } else {
          s.level.mode = p.mode;
          if (p.mode === "CUSTOM") s.level.custom = p.level;
        }
        saveLevel();
        return;
      case "toggle_stat_match":
        // Either direction re-picks the baseline; units already on the field keep their numbers.
        Object.assign(s.statMatch, { enabled: !s.statMatch.enabled, baseline: null, matched: 0, failures: 0, reset: false });
        try { localStorage.setItem(MATCH_KEY, String(s.statMatch.enabled)); } catch { /* ignore */ }
        return;
      case "toggle_spectator":
        if (s.spectator) {
          // Turning off restores the original hostility records before reporting "off".
          setTimeout(() => { s.spectator = false; s.spectatorPhase = ""; emit({ type: "spectator" }); }, 900);
        } else {
          s.spectator = true;
          s.spectatorPhase = "";
        }
        return;
      case "configure_keys":
        s.keys = { ...p.bindings };
        return;
      case "toggle_camera":
        setFreeCam(!s.freeCam);
        return;
      case "exit_camera":
        setFreeCam(false);
        return;
      case "configure_unit_key":
        if (p.code) s.unitKeys[p.unit_id] = { code: p.code, mods: p.mods, team: p.team || null, count: p.count || null };
        else delete s.unitKeys[p.unit_id];
        return;
      case "refresh_catalog":
        startScan();
        return;
    }
  }

  // stat_match.lua drops the baseline only once none of the app's units are left.
  function releaseBaseline() {
    const m = s.statMatch;
    if (owned() > 0 || !m.baseline) return;
    Object.assign(m, { baseline: null, matched: 0, failures: 0, reset: true });
  }

  function startFight() {
    clearTimeout(fightTimer);
    clearInterval(clockTimer);
    s.fight = "fighting";
    s.winner = "";
    // Wall-clock seconds here; the mod reports game seconds twice a second.
    const started = Date.now();
    s.clock = { state: "running", seconds: 0 };
    clockTimer = setInterval(() => {
      s.clock.seconds = (Date.now() - started) / 1000;
      emit({ type: "state", parts: new Set(["clock"]) });
    }, 1000);
    const tick = () => {
      if (s.fight !== "fighting") return;
      // A side that does not go down never loses a unit; with both sides held the fight runs on.
      const sides = ["blue", "red"].filter(team => !s.immortal[team]);
      if (s.blue && s.red && sides.length) {
        // The larger side is less likely to lose the next unit.
        const loser = sides.length === 1 ? sides[0] : Math.random() < s.red / (s.blue + s.red) ? "blue" : "red";
        s[loser]--;
        s.down[loser]++;
        emit({ type: "casualty" });
      }
      if (!s.blue || !s.red) {
        clearInterval(clockTimer);
        s.clock = { state: "ended", seconds: (Date.now() - started) / 1000 };
        s.fight = "ended";
        s.winner = s.blue ? "blue" : s.red ? "red" : "draw";
        emit({ type: "fightEnd", winner: s.winner });
        return;
      }
      fightTimer = setTimeout(tick, 1100 + Math.random() * 1400);
    };
    fightTimer = setTimeout(tick, 1500);
  }

  function startScan() {
    clearInterval(scanTimer);
    s.scan = { done: 0, total: 19736 };
    scanTimer = setInterval(() => {
      s.scan.done = Math.min(s.scan.total, s.scan.done + 600 + Math.floor(Math.random() * 900));
      if (s.scan.done >= s.scan.total) {
        clearInterval(scanTimer);
        s.scan = null;
        emit({ type: "scanDone" });
      } else emit({ type: "scan" });
    }, 220);
  }

  function launchGame() {
    if (online() || s.game === "connecting") return;
    s.game = "connecting";
    s.gameRunning = true;
    emit({ type: "game" });
    setTimeout(() => { s.game = "notInMap"; emit({ type: "game" }); }, 2200);
    setTimeout(() => { if (s.game === "notInMap") { s.game = "ready"; emit({ type: "game" }); } }, 5000);
  }

  function setGame(state) {
    s.game = state;
    if (state === "offline") {
      clearTimeout(fightTimer);
      clearInterval(clockTimer);
      s.clock = { state: "", seconds: 0 };
      Object.assign(s, { blue: 0, red: 0, neutral: 0, down: { blue: 0, red: 0, neutral: 0 }, unreadable: 0, fight: "idle", winner: "", cleanup: "", spectator: false, spectatorPhase: "", freeCam: false, synced: null });
      // The mod's memory is gone with the game; only the saved switch survives.
      Object.assign(s.statMatch, { baseline: null, matched: 0, failures: 0, reset: false });
    }
    s.modVersion = state === "mismatch" ? "0.25.4" : s.appVersion;
    emit({ type: "game" });
  }

  function cycleTeam() {
    if (!online()) return;
    s.team = { blue: "red", red: "neutral", neutral: "companion", companion: "blue" }[s.team];
    emit({ type: "teamKey", team: s.team });
  }

  // The player beats one of the no-team units in game (prototype demo only).
  function defeatSolo() {
    if (!s.neutral) return;
    s.neutral--;
    s.down.neutral++;
    emit({ type: "soloDown" });
  }

  // The observer camera turns spectator on for its lifetime, then puts it back the way it was.
  function setFreeCam(on) {
    if (on === s.freeCam) return;
    if (on) Object.assign(s, { freeCam: true, spectatorBeforeCam: s.spectator, spectator: true });
    else {
      Object.assign(s, { freeCam: false, frozen: false, spectator: s.spectatorBeforeCam });
      Object.assign(s.selfie, { on: false, ready: false, target: "", posed: 0, next: false });
    }
  }
  // The camera key pressed in game (prototype demo only).
  function toggleFreeCam() {
    if (!online()) return;
    setFreeCam(!s.freeCam);
    emit({ type: "freeCam" });
  }

  const update = {
    async check() {
      await wait(1200 + Math.random() * 600);
      if (s.updateScenario === "offline") throw Object.assign(fail("offline"), { tried: ["github", "cdn", "mirror"] });
      if (s.updateScenario === "latest") return { latest: true, version: s.appVersion };
      return {
        latest: false,
        version: "0.27.0",
        date: "2026-11-08T10:00:00+08:00",
        size: 19874816,
        lines: [
          { id: "parts", ms: 31 + Math.floor(Math.random() * 20) },
          { id: "cn1", ms: 38 + Math.floor(Math.random() * 20) },
          { id: "cn2", ms: 110 + Math.floor(Math.random() * 60) },
          { id: "github", ms: null },
        ],
      };
    },
    async selectVersion(version) {
      await wait(600);
      if (s.updateScenario === "offline") throw Object.assign(fail("offline"), { tried: ["github", "cdn", "mirror"] });
      return {
        latest: false,
        rollback: true,
        version,
        date: (window.PG_CHANGELOG || []).find(r => r.version === version)?.date || "",
        size: 20822497,
        lines: [
          { id: "parts", ms: 35 },
          { id: "cn1", ms: 42 },
          { id: "cn2", ms: 128 },
          { id: "github", ms: null },
        ],
      };
    },
    download(lineId, size, onProgress) {
      const rate = lineId === "github" ? 420000 : lineId === "cn2" ? 1900000 : 3600000;
      let done = 0, timer = null, cancelled = false, stop = null;
      const promise = new Promise((resolve, reject) => {
        stop = () => reject(fail("cancelled"));
        const step = () => {
          const speed = rate * (0.75 + Math.random() * 0.5);
          done = Math.min(size, done + speed / 5);
          onProgress({ done, total: size, speed });
          if (done >= size) resolve(); else timer = setTimeout(step, 200);
        };
        timer = setTimeout(step, 300);
      });
      return { promise, cancel() { cancelled = true; clearTimeout(timer); stop(); } };
    },
    async verify() { await wait(1000); return true; },
    async install() { await wait(1700); s.appVersion = "0.27.0"; s.modVersion = online() ? s.modVersion : "0.27.0"; return true; },
  };

  const setup = {
    async detectGame() {
      await wait(1500);
      return { path: "C:\\Program Files (x86)\\Steam\\steamapps\\common\\PBZ", store: "Steam", build: "26936481" };
    },
    async components() {
      await wait(700);
      return [
        { id: "game", ok: true, detail: "build 26936481" },
        { id: "loader", ok: s.installed, detail: "UE4SS 3.0.1" },
        { id: "mod", ok: s.installed, detail: "v" + s.appVersion },
      ];
    },
    async install(onProgress) {
      const steps = ["loader", "config", "mod"];
      for (let i = 0; i < steps.length; i++) {
        for (let k = 1; k <= 10; k++) {
          await wait(70 + Math.random() * 60);
          onProgress({ step: steps[i], ratio: (i * 10 + k) / (steps.length * 10) });
        }
      }
      s.installed = true;
    },
  };

  // backend.py clear_queue(): held commands fail as cleared by hand and the queue runs again.
  async function clearQueue() {
    await wait(250);
    const held = jobs.filter(j => j.status === "pending");
    for (const job of held) { job.status = "failed"; job.code = "cleared"; job.finished = Date.now(); emit({ type: "job", job }); }
    s.queue = null;
    s.queueScenario = "ok";
    const release = releaseHeld;
    releaseHeld = null;
    release?.();
    emit({ type: "state", parts: new Set(["queue"]) });
    emit({ type: "demo" });
    return { cleared: held.length, interrupted: 0, files_left: [] };
  }

  return {
    demo: true,
    hasHost: false,
    state: s,
    jobs,
    subscribe(fn) { listeners.add(fn); return () => listeners.delete(fn); },
    online,
    ready,
    owned,
    command,
    clearQueue,
    poolUnitId: member => member,
    poolUnitPath: id => id,
    async saveMonsterPools(pools, revision) {
      if (s.monsterPools.revision !== revision) throw new Error("怪物池已在另一处修改");
      s.monsterPools = { revision: revision + 1, pools };
      try { localStorage.setItem(poolKey, JSON.stringify(s.monsterPools)); } catch { /* storage may be unavailable */ }
      emit({ type: "state", parts: new Set(["poolConfig"]) });
      return s.monsterPools;
    },
    launchGame,
    setGame,
    cycleTeam,
    defeatSolo,
    toggleFreeCam,
    update,
    setup,
    teleport: { async load() { await wait(150); return { version: 1, keys: { ...s.teleport.keys }, groups: [
      { world: "PBZ_Zhengdaodaying_WP", name: "陆家村 · 正道大营", en: "Village of Lu · Mandate Encampment", places: [
        { code: "TDEMO000001", kind: "dev", name: "圣母娘娘庙", en: "Temple of the Merciful Lady" }, { code: "TDEMO000002", kind: "boss", name: "组织少主：沐小葵", en: "Mu Xiaokui, Young Mistress of the Order", level: 9 }] },
      { world: "PBZ_Duanhun_WP", name: "断魂山", en: "Mount Soulrend", places: [{ code: "TDEMO000003", kind: "boss", name: "龙体左殇", en: "Zuo Shang (Dragon Form)", level: 25 }] }] }; } },
    async aiParams() { await wait(150); return { values: { ...(s.aiParamValues || {}) } }; },
    async statSettings() { await wait(150); return { mode: s.statMatch.mode, values: { ...s.statMatch.values } }; },
    async companionManager() {
      const squad = JSON.parse(localStorage.getItem("pg.preview.squad") || '{"enabled":false,"revision":"0"}');
      return JSON.parse(JSON.stringify({...cmPreview, squad, ready:ready()}));
    },
    async saveCompanionSquad({enabled}) {
      const squad={enabled,revision:String(Date.now())};
      localStorage.setItem("pg.preview.squad",JSON.stringify(squad));
      s.companionSquad={revision:squad.revision,total:enabled?s.companion:0,state:enabled?"remembered":"off"};
      return squad;
    },
    async companionStats() { await wait(150); return { mode: s.companionStats.mode, values: { ...s.companionStats.values } }; },
    set(patch) { Object.assign(s, patch); emit({ type: "demo" }); },
  };
})();
window.PGRuntime = MockRuntime;
