"use strict";
// The player-facing app. Game data comes from window.PGRuntime: MockRuntime in the clickable
// prototype, RealRuntime (backend.py + native window) in the packaged app. Both share one interface.
(() => {
  const RT = window.PGRuntime, S = RT.state;
  const t = (key, params) => I18N.t(key, params);
  const $ = (sel, root = document) => root.querySelector(sel);
  const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
  const esc = value => String(value ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const icon = (name, cls = "") => `<svg class="icon ${cls}" aria-hidden="true"><use href="#i-${name}"/></svg>`;
  const kbd = (label, cls = "") => `<kbd class="kbd ${cls}">${esc(label)}</kbd>`;
  // Escapes a translated template and fills {slots} with trusted HTML (keycaps, links).
  const tHtml = (key, slots) => esc(t(key)).replace(/\{(\w+)\}/g, (m, k) => slots[k] ?? m);
  // localStorage belongs to one origin, and the native window's origin carries the backend port, which is
  // a different one whenever the preferred port is taken. The native window therefore keeps a copy of these
  // keys in its own data folder and hands it back as window.__pgUiState before any page script runs.
  const STORE_PREFIX = "pg-proto.";
  const storeHost = window.chrome && window.chrome.webview;
  const storeKeys = () => Object.keys(localStorage).filter(k => k.startsWith(STORE_PREFIX));
  let storePushQueued = false;
  function pushStore() {
    if (!storeHost || storePushQueued) return;
    storePushQueued = true;
    queueMicrotask(() => {
      storePushQueued = false;
      try {
        const state = {};
        for (const k of storeKeys()) state[k.slice(STORE_PREFIX.length)] = localStorage.getItem(k);
        storeHost.postMessage({ id: "ui-state", method: "saveUiState", params: { state } });
      } catch { /* the next write sends the whole state again */ }
    });
  }
  function restoreStore() {
    if (!storeHost) return;
    try {
      // A reload inside one run stays on the same origin, whose storage is newer than the copy handed over at launch.
      if (sessionStorage.getItem("pg-ui-state") === "1") return;
      sessionStorage.setItem("pg-ui-state", "1");
      const saved = window.__pgUiState;
      if (!saved || typeof saved !== "object") { pushStore(); return; }
      storeKeys().forEach(k => localStorage.removeItem(k));
      for (const [k, raw] of Object.entries(saved)) if (typeof raw === "string") localStorage.setItem(STORE_PREFIX + k, raw);
    } catch { /* storage may be unavailable */ }
  }
  restoreStore();
  const store = {
    get(key, fallback) { try { const raw = localStorage.getItem(STORE_PREFIX + key); return raw === null ? fallback : JSON.parse(raw); } catch { return fallback; } },
    set(key, value) { try { localStorage.setItem(STORE_PREFIX + key, JSON.stringify(value)); pushStore(); } catch { /* storage may be unavailable */ } },
    clear() { try { storeKeys().forEach(k => localStorage.removeItem(k)); pushStore(); } catch { /* ignore */ } },
  };

  // The Hun page (hun-page.js) shows its summon keys with this page's key capture.
  window.PGHunKeys = { html: action => hunKeyHTML(action) };
  const REPO = "https://github.com/LingYi-Liang/PhantomGladiator";
  const BILI = "https://space.bilibili.com/10010098";
  // The Nexus Mods build (S.channel "nexus") checks and downloads no updates: new versions come from this page.
  const NEXUS = "https://www.nexusmods.com/phantombladezero/mods/363";
  const fromNexus = () => S.channel === "nexus";
  // Function keys accepted by backend.py (BINDING_NAMES); all of them start unbound.
  const SELFIE_KEYS = ["toggle_photo", "toggle_selfie", "photo_panel", "selfie_pose", "selfie_next", "selfie_shot"];
  const DIRECTOR_KEYS = ["toggle_cinema", "cycle_battle_hud"];
  const KEY_ICONS = { toggle_cinema: "video", cycle_battle_hud: "sliders", toggle_photo: "video", photo_panel: "sliders", toggle_selfie: "video", selfie_pose: "swap", selfie_next: "user-plus", selfie_shot: "video", spawn: "user-plus", start: "play", stop: "trash", cycle_team: "swap", toggle_camera: "video", exit_camera: "x", toggle_spectator: "shield", refresh_catalog: "scan", recall_companions: "zap", dismiss_companions: "trash", hun_blue: "user-plus", hun_red: "user-plus", hun_companion: "shield", hun_neutral: "swords", toggle_time_stop: "stop", toggle_track: "target", track_pick: "target", track_next: "arrow-right" };
  const KEY_GROUPS = [["fight", ["spawn", "start", "stop", "cycle_team"]], ["watch", ["eyes_player","eyes_npc","toggle_camera", "exit_camera", "toggle_time_stop", "toggle_spectator", "toggle_track", "track_pick", "track_next", ...DIRECTOR_KEYS]], ["companion", ["recall_companions", "dismiss_companions"]], ["hun", ["hun_blue", "hun_red", "hun_companion", "hun_neutral"]]];
  KEY_GROUPS.push(["weather", I18N.weatherKeys], ["selfie", SELFIE_KEYS]);
  const NO_KEYS = Object.fromEntries(Object.keys(KEY_ICONS).map(action => [action, null]));
  const VK_CODES = { Space: 32, Pause: 19, CapsLock: 20, NumLock: 144, ScrollLock: 145, Backquote: 192, NumpadEnter: 13, Tab: 9, Enter: 13, Backspace: 8, Delete: 46, Insert: 45, Home: 36, End: 35, PageUp: 33, PageDown: 34, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, Minus: 189, Equal: 187, BracketLeft: 219, BracketRight: 221, Backslash: 220, Semicolon: 186, Quote: 222, Comma: 188, Period: 190, Slash: 191, NumpadAdd: 107, NumpadSubtract: 109, NumpadMultiply: 106, NumpadDivide: 111, NumpadDecimal: 110 };
  const VK_NAMES = { 8: "Backspace", 9: "Tab", 13: "Enter", 32: "Space", 33: "PageUp", 34: "PageDown", 35: "End", 36: "Home", 37: "←", 38: "↑", 39: "→", 40: "↓", 45: "Insert", 46: "Delete", 106: "Num*", 107: "Num+", 109: "Num-", 110: "Num.", 111: "Num/", 186: ";", 187: "=", 188: ",", 189: "-", 190: ".", 191: "/", 219: "[", 220: "\\", 221: "]", 222: "'" };
  const BEGINNER_ID = "BP_Monster_MaleThug_Sword_Blue";
  const TEAMS = ["blue", "red", "neutral", "companion"];

  // ---------- Units ----------
  function initialOf(name) {
    const parts = name.split(/[：:.．]/).filter(Boolean);
    let tail = parts[parts.length - 1] || name;
    if (parts.length > 1 && tail.replace(/[“”"「」]/g, "").length <= 1) tail = parts[0];
    const clean = tail.replace(/[“”"「」『』（）()\s—\-，,]/g, "");
    return (clean || name).charAt(0);
  }
  const UNITS = PG_UNITS.map(u => ({ ...u, zhName: u.name, zhSource: u.source, zhMap: u.map, zhChName: u.chName, initial: initialOf(u.name), search: u.name.toLowerCase() }));
  const byId = new Map(UNITS.map(u => [u.id, u]));
  window.PGUnitName = id => byId.get(id)?.name;
  const buildChapters = () => [...new Map(UNITS.map(u => [u.ch, { ch: u.ch, name: u.chName, map: u.map }])).values()].sort((a, b) => a.ch - b.ch);
  let CHAPTERS = buildChapters();
  // Names from the player's own game, in its language (codex_catalog_export.lua via /api/unit-names), over the
  // Chinese ones units.js ships; the Chinese name stays searchable. The game gives a few different units one name
  // (Zuo Shang in the prologue and at the end), so those also show their map, as team lists show only the name.
  let namesKey = "";
  function applyNames(data) {
    const english = I18N.lang === "en";
    const sameLanguage = english ? /^en(?:[-_]|$)/i.test(data?.lang || "") : /^zh(?:[-_]|$)/i.test(data?.lang || "");
    const key = I18N.lang + "|" + (sameLanguage ? JSON.stringify(data.units) : "");
    if (key === namesKey) return;
    namesKey = key;
    const uses = new Map();
    const label = (value, fallback) => value && !(english && /[\u3400-\u9fff]/u.test(value)) ? value : fallback;
    for (const u of UNITS) {
      const n = sameLanguage ? data.units?.[u.id] : null;
      u.name = label(u.dragonTrial ? null : n?.name, english ? u.enName : u.zhName);
      u.map = label(n?.map, english ? u.enMap : u.zhMap);
      u.chName = label(n?.chapter, english ? u.enChapter || "" : u.zhChName);
      u.source = english ? u.enSource || u.zhSource : u.zhSource;
      u.initial = initialOf(u.name);
      uses.set(u.name, (uses.get(u.name) || 0) + 1);
    }
    for (const u of UNITS) {
      const place = u.map || u.chName;
      if (uses.get(u.name) > 1 && place) u.name = /[　-鿿＀-￯]/.test(u.name) ? `${u.name}（${place}）` : `${u.name} (${place})`;
      const searchName = u.name === u.zhName ? u.name : `${u.name} ${u.zhName}`;
      u.search = (u.dragonTrial ? `${searchName} ${t("longzhu.sites")}` : searchName).toLowerCase();
    }
    CHAPTERS = buildChapters();
  }

  // ---------- State ----------
  const detectedOriginal = I18N.detect();
  const detected = { ...detectedOriginal, lang: PGLanguageSupport.resolve(detectedOriginal.lang) };
  const savedPool = store.get("monsterPool", []);
  const ui = {
    page: "arena",
    langMode: store.get("langMode", "auto"),
    lang: "zh",
    theme: store.get("theme", "light"),
    query: "",
    type: "all",
    chapter: "all",
    selectedId: store.get("selected", null),
    legacyPool: Array.isArray(savedPool) ? [...new Set(savedPool.filter(id => typeof id === "string"))] : [],
    poolQuery: "", poolId: "", poolDraft: null, poolKeyError: "",
    poolMemberCounts: new Map(Object.entries(store.get("poolMemberCounts", {}) || {}).filter(([key, n]) => key.length <= 1024 && Number.isInteger(n) && n >= 1 && n <= 100).slice(-6144)),
    poolPick: { type: "all", chapter: "all", query: "", checked: new Set() },   // the "add units" dialog
    // The arena dock shows one group of sections at a time: summon | rules | view.
    dockTab: ["summon", "rules", "view"].includes(store.get("dockTab")) ? store.get("dockTab") : "summon",
    manualBeta: null,
    team: "blue",
    count: 1,
    roster: { blue: {}, red: {}, neutral: {}, companion: {} },
    lastSolo: null,           // { id, count } of the latest no-team summon, for "summon again"
    busy: new Set(),
    // Per stat set ("arena", "companion"): the values being edited, the tab shown before Apply, whether the saved values were read.
    statDrafts: {},
    statTab: {},
    statLoaded: {}, statPending: {}, statLoadError: {},
    statDialogSet: "arena",
    capture: null,            // { kind: "global", action } | { kind: "unit", id }
    keyNote: null,            // { action, type: "err"|"conflict"|"ok", text, key, other }
    unitKeyError: "",
    seenFailures: 0,
    lastCounts: { blue: 0, red: 0 },
    settings: { autoUpdate: store.get("autoUpdate", true), allUnits: store.get("allUnits", false), tech: store.get("tech", false) },
    gamePath: store.get("gamePath", "C:\\Program Files (x86)\\Steam\\steamapps\\common\\PBZ"),
    detecting: false,
    repairReport: null,       // the save-repair button's last report: lines, problems first
    installing: null,
    update: { phase: "idle", info: null, line: "auto", progress: null, error: null, lastChecked: store.get("lastChecked", 0) },
    onboarding: !store.get("onboarded", false),
    onb: { step: 0, detect: "idle", game: null, comps: null },
    demoOpen: false,
    historyOpen: false,
  };
  const requestedLanguage = ui.langMode === "auto" ? detectedOriginal.lang : store.get("lang", detectedOriginal.lang);
  ui.lang = PGLanguageSupport.resolve(requestedLanguage);
  ui.languageNotice = PGLanguageSupport.notices[requestedLanguage] && store.get("languageSupportNotice", "") !== PGLanguageSupport.version ? requestedLanguage : null;
  I18N.set(ui.lang);
  applyNames(S.unitNames);
  if (!byId.has(ui.selectedId)) ui.selectedId = null;
  if (RT.demo) {
    if (ui.onboarding) S.game = "offline";
    S.installed = !ui.onboarding;
  }
  const gamePath = () => S.gamePath || ui.gamePath;

  // ---------- Formatting ----------
  const locale = () => I18N.locale();
  const fmtNum = n => new Intl.NumberFormat(locale()).format(n);
  const fmtBytes = n => `${new Intl.NumberFormat(locale(), { maximumFractionDigits: 1, minimumFractionDigits: 1 }).format(n / 1048576)} MB`;
  const fmtDate = iso => new Intl.DateTimeFormat(locale(), { dateStyle: "medium" }).format(new Date(iso));
  const fmtSeconds = s => new Intl.NumberFormat(locale(), { style: "unit", unit: "second", unitDisplay: "long", maximumFractionDigits: 0 }).format(Math.max(1, Math.round(s)));
  function fmtAgo(ts) {
    const diff = Math.round((ts - Date.now()) / 1000), rtf = new Intl.RelativeTimeFormat(locale(), { numeric: "auto" });
    if (Math.abs(diff) < 60) return rtf.format(Math.min(0, diff), "second");
    if (Math.abs(diff) < 3600) return rtf.format(Math.round(diff / 60), "minute");
    if (Math.abs(diff) < 86400) return rtf.format(Math.round(diff / 3600), "hour");
    return rtf.format(Math.round(diff / 86400), "day");
  }
  const teamName = team => t("team." + team);
  const speciesName = sp => t("species." + sp);
  const chapterName = ch => (ch === 0 ? t("chapter.prologue") : t("chapter.n", { n: ch }));
  const unitMeta = u => u.dragonTrial ? t("longzhu.level", { n: u.trialLevel }) : [speciesName(u.species), (u.sourceKey ? t(u.sourceKey) : u.source) || (u.ch === 0 ? chapterName(0) : u.map)].join(" · ");
  const langName = id => id === "zh" && I18N.lang === "en" ? "Simplified Chinese" : I18N.LANGS.find(l => l.id === id)?.name || id;

  // ---------- Keys ----------
  function vkFromEvent(e) {
    if (/^Key[A-Z]$/.test(e.code)) return e.code.charCodeAt(3);
    if (/^Digit\d$/.test(e.code)) return Number(e.code.slice(5)) + 48;
    if (/^Numpad\d$/.test(e.code)) return Number(e.code.slice(6)) + 96;
    if (/^F\d{1,2}$/.test(e.code)) { const n = Number(e.code.slice(1)); if (n >= 1 && n <= 24) return 111 + n; }
    return VK_CODES[e.code] || null;
  }
  function vkLabel(code, mods = 0) {
    const pad = window.PGXbox?.label(code, mods);
    if (pad) return pad;
    const base = (code >= 65 && code <= 90) || (code >= 48 && code <= 57) ? String.fromCharCode(code)
      : code >= 96 && code <= 105 ? "Num" + (code - 96)
      : code >= 112 && code <= 135 ? "F" + (code - 111)
      : VK_NAMES[code] || "VK" + code;
    return [(mods & 1) && "Ctrl", (mods & 2) && "Alt", (mods & 4) && "Shift", base].filter(Boolean).join("+");
  }
  const keyLabel = b => (b ? vkLabel(b.code, b.mods) : "");
  // What a unit key summons: its own team and count, or (keys saved before that) the current selection.
  const unitKeyUses = k => (!k.team ? t("keys.unit.follow") : k.team === "neutral" ? t("keys.unit.usesNeutral", { n: k.count || 1 })
    : k.team === "companion" ? t("keys.unit.usesCompanion", { n: k.count || 1 }) : t("keys.unit.uses", { team: teamName(k.team), n: k.count || 1 }));
  const keyCap = (b, cls = "") => (b ? kbd(keyLabel(b), cls) : "");
  // Combos the game or Windows already own: the same list as binding_system_owner() in backend.py.
  function systemOwner(code, mods) {
    if (code === 121 || code === 192) return "console";
    if (code === 91 || code === 92) return "win";
    if (code === 82 && mods & 1) return "reload";
    if (code === 115 && mods & 2) return "altF4";
    if (code === 9 && mods & 2) return "altTab";
    if (code === 46 && (mods & 3) === 3) return "cad";
    return "";
  }
  function keyOwner(code, mods, { action, unitId, poolId } = {}) {
    const same = k => k?.code === code && (k.mods || 0) === mods;
    const fn = Object.keys(S.keys).find(a => a !== action && same(S.keys[a]));
    if (fn) return { kind: "action", action: fn };
    const unit = Object.entries(S.unitKeys).find(([id, k]) => id !== unitId && same(k));
    if (unit) return { kind: "unit", id: unit[0] };
    const pools = ui.page === "pool" ? poolList() : S.monsterPools?.pools || [];
    const pool = pools.find(p => p.id !== poolId && p.key_code === code && p.modifiers === mods);
    return pool ? { kind: "pool", pool } : null;
  }
  const poolClash = pool => t("pool.keyClash", { key: vkLabel(pool.key_code, pool.modifiers), name: pool.name });
  function readCapture(e) {
    if (e.metaKey) return { error: t("keys.err.win") };
    const code = vkFromEvent(e);
    if (!code) return { error: t("keys.err.unknown") };
    const mods = (e.ctrlKey ? 1 : 0) | (e.altKey ? 2 : 0) | (e.shiftKey ? 4 : 0);
    const owner = systemOwner(code, mods);
    return owner ? { error: t("keys.err.system", { key: vkLabel(code, mods), owner: t("keys.sys." + owner) }) } : { code, mods };
  }
  function clashText(key, theirs, owner) {
    return t("keys.clash.same", { key: keyLabel(key), theirs: keyLabel(theirs), owner });
  }

  // ---------- Filters ----------
  function filteredUnits(ignoreType = false) {
    const q = ui.query.trim().toLowerCase();
    return UNITS.filter(u =>
      (ignoreType || ui.type === "all" || (ui.type === "boss") === u.boss) &&
      (ui.chapter === "all" || String(u.ch) === ui.chapter) &&
      (!q || u.search.includes(q)));
  }
  function highlight(text, q) {
    const i = q ? text.toLowerCase().indexOf(q) : -1;
    if (i < 0) return esc(text);
    return esc(text.slice(0, i)) + "<mark>" + esc(text.slice(i, i + q.length)) + "</mark>" + esc(text.slice(i + q.length));
  }

  // ---------- Status helpers ----------
  const selected = () => byId.get(ui.selectedId) || null;
  function connState() {
    switch (S.game) {
      case "offline": return { cls: "is-off", text: t("conn.offline") };
      case "connecting": return { cls: "is-busy", text: t("conn.connecting") };
      case "notInMap": return { cls: "is-warn", text: t("conn.notInMap") };
      case "mismatch": return { cls: "is-error", text: t("conn.mismatch") };
      default: return { cls: "is-ready", text: t("conn.ready") };
    }
  }
  // kind picks the wording: "sel" (summon) or "field" (start a fight).
  function gameBlocker(kind) {
    if (S.game === "offline" || S.game === "connecting") return t(kind + ".blocked.offline");
    if (S.game === "notInMap") return t(kind + ".blocked.notInMap");
    return "";
  }
  // The mod refuses new units until an unfinished cleanup is done (or, after an unknown spawn, a restart).
  const cleanupBlocker = () => (S.cleanup === "spawn_uncertain" ? t("sel.blocked.uncertain") : S.cleanup ? t("sel.blocked.unfinished") : "");
  function summonBlocker() {
    return selected() ? gameBlocker("sel") || cleanupBlocker() : t("sel.blocked.noUnit");
  }
  const synced = () => !!S.synced && S.synced.unit_id === ui.selectedId && S.synced.team === ui.team && S.synced.count === ui.count;
  const fieldTotal = () => RT.owned();
  const summonsWaiting = () => S.summonQueue?.on && (S.summonQueue.waiting || S.summonQueue.transit || S.summonQueue.running);

  // ---------- Overlays ----------
  const overlays = $("#overlays");
  let pop = null, dlg = null, arenaRosterView = null;
  function openPopover(anchor, html, { cls = "", align = "start", role = "menu" } = {}) {
    closePopover();
    const el = document.createElement("div");
    el.className = "popover " + cls;
    el.setAttribute("role", role);
    el.innerHTML = html;
    overlays.appendChild(el);
    const r = anchor.getBoundingClientRect(), w = el.offsetWidth, h = el.offsetHeight;
    let left = align === "end" ? r.right - w : align === "center" ? r.left + r.width / 2 - w / 2 : r.left;
    left = Math.max(8, Math.min(left, innerWidth - w - 8));
    const top = r.bottom + h + 8 > innerHeight ? Math.max(8, r.top - h - 6) : r.bottom + 6;
    Object.assign(el.style, { left: left + "px", top: top + "px" });
    anchor.setAttribute("aria-expanded", "true");
    pop = { el, anchor };
    (el.querySelector(".menu-item[aria-checked='true'], .menu-item, button") || el).focus?.();
  }
  function closePopover(restore = false) {
    if (!pop) return;
    pop.el.remove();
    pop.anchor.setAttribute("aria-expanded", "false");
    if (restore) pop.anchor.focus();
    pop = null;
  }
  function openDialog(kind, html, cls = "") {
    closePopover();
    closeDialog(false);
    const wrap = document.createElement("div");
    wrap.innerHTML = `<div class="backdrop" data-action="dialog-dismiss"></div><div class="dialog-wrap"><div class="dialog ${cls}" id="dialog" role="dialog" aria-modal="true" aria-labelledby="dlg-title" tabindex="-1">${html}</div></div>`;
    overlays.appendChild(wrap);
    dlg = { kind, wrap, prev: document.activeElement };
    document.body.classList.add("has-dialog");
    const target = wrap.querySelector("[data-autofocus]") || wrap.querySelector(".dialog-foot .btn-primary:not(:disabled), .dialog-foot .btn:not(:disabled)") || $("#dialog");
    target.focus();
  }
  function setDialog(html) {
    if (!dlg) return;
    const box = $("#dialog");
    box.innerHTML = html;
    // Content swaps (checking → available → done) keep keyboard users on the next sensible control.
    if (!box.contains(document.activeElement) || document.activeElement === box) (box.querySelector("[data-autofocus]") || box).focus();
  }
  // Download ticks touch only the bar and numbers, so focus and screen readers are not disturbed 5× a second.
  function patchDownload() {
    const u = ui.update, p = u.progress, bar = $("#dialog .progress > i"), meta = $$("#dialog .progress-meta span");
    if (u.phase !== "downloading" || !bar || meta.length < 2) return false;
    bar.style.width = (p.done / p.total * 100).toFixed(1) + "%";
    meta[0].textContent = `${fmtBytes(p.done)} / ${fmtBytes(p.total)} · ${fmtBytes(p.speed)}/s`;
    meta[1].textContent = t("update.eta", { time: fmtSeconds((p.total - p.done) / Math.max(p.speed, 1)) });
    return true;
  }
  function closeDialog(restore = true) {
    if (!dlg) return;
    const { wrap, prev, kind } = dlg;
    dlg = null;
    wrap.remove();
    document.body.classList.remove("has-dialog");
    if (kind === "update" && ui.update.dl) { ui.update.dl.cancel(); ui.update.dl = null; ui.update.phase = "available"; }
    if (kind === "language-support" && restore && ui.languageNotice) {
      ui.languageNotice = null;
      store.set("languageSupportNotice", PGLanguageSupport.version);
      store.set("lang", ui.lang);
      scheduleAutoUpdate();
    }
    if (kind==="companion-manager") { cm=null; ui.statDrafts.companion=null; }
    if (kind === "hotfix-intro" && !S.hotfix?.acknowledged && !ui.busy.has("setHotfix")) {
      if (restore) saveHotfixPreference(false);
      else ui.hotfixNoticePending = true;
    }
    const arenaTeam = kind === "arena-roster" ? arenaRosterView?.origin : null;
    if (kind === "arena-roster") arenaRosterView = null;
    if (restore && prev && document.contains(prev)) prev.focus();
    else if (restore && arenaTeam) document.querySelector('.side-manage[data-team="' + arenaTeam + '"]')?.focus();
    else if (restore && kind==="companion-manager") (document.querySelector('[data-action="'+(prev?.dataset?.action || "cm-open")+'"]') || document.querySelector('[data-action="cm-open"]'))?.focus();
    if (restore && kind !== "language-support") showLanguageNotice();
    if (restore && ui.hotfixNoticePending) showHotfixNotice();
  }

  // ---------- Toasts ----------
  let toastSeq = 0;
  const TOAST_ICONS = { success: "check", error: "x", warning: "alert", info: "info" };
  function toast({ id, kind = "info", title, body = "", actions = [], timeout }) {
    const tid = id || ++toastSeq;
    let el = $(`[data-toast="${tid}"]`);
    if (!el) {
      el = document.createElement("div");
      el.dataset.toast = tid;
      $("#toasts").appendChild(el);
      const all = $$("#toasts .toast:not(.is-leaving)");
      if (all.length > 4) dismissToast(all[0].dataset.toast);
    }
    el.className = `toast toast-${kind}`;
    el.setAttribute("role", kind === "error" ? "alert" : "status");
    el.innerHTML = `<div class="toast-icon">${kind === "pending" ? '<span class="spinner"></span>' : icon(TOAST_ICONS[kind])}</div>
      <div class="toast-main"><div class="toast-title">${esc(title)}</div>${body ? `<div class="toast-body">${esc(body)}</div>` : ""}
      ${actions.length ? `<div class="toast-actions">${actions.map(a => `<button class="btn-link" type="button" data-action="${a.action}" data-toast-id="${tid}">${esc(a.label)}</button>`).join("")}</div>` : ""}</div>
      <button class="icon-btn icon-btn-sm" type="button" data-action="toast-close" data-toast-id="${tid}" aria-label="${esc(t("common.close"))}">${icon("x", "icon-sm")}</button>`;
    clearTimeout(el._timer);
    const ms = timeout ?? (kind === "pending" ? 0 : kind === "error" ? 9000 : kind === "warning" ? 7000 : 4200);
    if (ms) el._timer = setTimeout(() => dismissToast(tid), ms);
    return tid;
  }
  function dismissToast(id) {
    const el = $(`[data-toast="${id}"]`);
    if (!el || el.classList.contains("is-leaving")) return;
    el.classList.add("is-leaving");
    setTimeout(() => el.remove(), 200);
  }

  // ---------- Shell ----------
  function applyStatic() {
    const lang = I18N.LANGS.find(l => l.id === ui.lang);
    document.documentElement.lang = lang.html;
    document.documentElement.dataset.theme = ui.theme;
    document.title = `${t("app.title")} · ${t("app.subtitle")}`;
    $$("[data-i18n]").forEach(el => { el.textContent = t(el.dataset.i18n); });
    $$("[data-i18n-attr]").forEach(el => {
      el.dataset.i18nAttr.split(";").forEach(pair => { const [attr, key] = pair.split(":"); el.setAttribute(attr, t(key)); });
    });
  }
  const visibleFailureCount = () => RT.jobs.filter(j => j.action !== "select_unit" && (j.status === "failed" || j.status === "uncertain")).length;
  function renderTopbar() {
    const c = connState();
    $("#conn-pill").className = "conn-pill " + c.cls;
    $("#conn-text").textContent = c.text;
    $("#lang-label").textContent = langName(ui.lang);
    const toDark = ui.theme !== "dark";
    $("#btn-theme").innerHTML = icon(toDark ? "moon" : "sun");
    $("#btn-theme").setAttribute("aria-label", t(toDark ? "header.themeDark" : "header.themeLight"));
    $("#btn-theme").title = t(toDark ? "header.themeDark" : "header.themeLight");
    $("#update-dot").hidden = !(ui.update.info && !ui.update.info.latest && !ui.update.info.rollback && ui.update.phase !== "done");
    $("#btn-update .btn-update-label").textContent = t(fromNexus() ? "about.checkNexus" : "header.update");
    const failures = visibleFailureCount() - ui.seenFailures;
    $("#history-badge").hidden = failures <= 0 || ui.historyOpen;
    $("#history-badge").textContent = failures;
  }
  function renderRail() {
    $$(".nav-item").forEach(b => { if (b.dataset.page === ui.page) b.setAttribute("aria-current", "page"); else b.removeAttribute("aria-current"); });
  }
  function renderAll() {
    applyStatic();
    renderTopbar();
    renderRail();
    renderPage();
    if (ui.onboarding) renderOnboarding();
    if (ui.demoOpen) renderDemo();
    if (dlg?.kind === "update") setDialog(updateHTML());
    if (dlg?.kind === "history") setDialog(historyHTML());
    if (dlg?.kind === "support-image" || dlg?.kind === "patreon-image") setDialog(supportImageHTML(dlg.kind === "patreon-image"));
  }
  function go(page) {
    if (ui.capture) cancelCapture();
    ui.page = page;
    renderRail();
    renderPage();
    // Only a real navigation fades in; re-renders of the same page stay still.
    $("#content .page")?.classList.add("is-entering");
    $("#grid")?.classList.add("is-entering");
  }
  function renderPage() {
    const content = $("#content");
    document.body.classList.toggle("has-dock", ui.page === "arena");
    if (ui.page === "arena") {
      content.innerHTML = arenaHTML();
      renderToolbar();
      renderGrid();
      renderDock();
      return;
    }
    const html = { hotkeys: hotkeysHTML, fun: funHTML, settings: settingsHTML, about: aboutHTML, pool: poolPageHTML, support: supportHTML, hun: () => window.PGHun.html(), teleport: () => window.PGTeleport.html() }[ui.page]();
    content.innerHTML = `<div class="page page-scroll scroll">${html}</div>`;
    if (ui.page === "pool") renderPoolSummon();
    if (ui.page === "settings") renderBattleMusicState();
    if (ui.page === "hun") window.PGHun.mount();
    if (ui.page === "teleport") window.PGTeleport.mount();
  }

  // ---------- Arena: catalog ----------
  function arenaHTML() {
    return `<div class="page arena">
      <section class="catalog-col scroll" id="catalog-col" aria-labelledby="arena-title">
        <div class="catalog-head">
          <div><h1 class="page-title" id="arena-title">${esc(t("arena.title"))}</h1><p class="page-sub">${esc(t("arena.subtitle"))}</p></div>
          <label class="search">${icon("search")}
            <input id="search" type="search" autocomplete="off" spellcheck="false" placeholder="${esc(t("search.placeholder"))}" aria-label="${esc(t("search.placeholder"))}" value="${esc(ui.query)}">
            <span class="search-end" id="search-end"></span>
          </label>
        </div>
        <div class="toolbar" id="toolbar"></div>
        <div id="grid" role="list"></div>
      </section>
      <aside class="dock" id="dock" data-tab="${ui.dockTab}" aria-label="${esc(t("dock.label"))}">
        <div class="dock-tabs" id="dock-tabs" role="tablist" aria-label="${esc(t("dock.label"))}"></div>
        <div class="dock-scroll scroll" id="dock-scroll">
          <div id="dock-banner"></div>
          <section class="dock-section" data-tab="summon" id="dock-sel"></section>
          <section class="dock-section" data-tab="summon" id="dock-solo" aria-labelledby="solo-title"></section>
          <section class="dock-section" data-tab="summon" id="dock-companion" aria-labelledby="companion-title"></section>
          <section class="dock-section" data-tab="rules" id="dock-diff" aria-labelledby="diff-title"></section>
          <section class="dock-section" data-tab="rules" id="dock-match" aria-labelledby="match-title"></section>
          <section class="dock-section" data-tab="rules" id="dock-ai" aria-labelledby="ai-title"></section>
          <section class="dock-section" data-tab="rules" id="dock-queue"></section>
          <section class="dock-section" data-tab="view" id="dock-view"></section>
        </div>
        <section class="dock-footer" id="dock-battle" aria-label="${esc(t("field.title"))}"></section>
      </aside>
    </div>`;
  }
  function renderSearchEnd() {
    const end = $("#search-end");
    if (!end) return;
    end.innerHTML = ui.query
      ? `<button class="icon-btn icon-btn-sm" type="button" data-action="clear-search" aria-label="${esc(t("search.clear"))}">${icon("x", "icon-sm")}</button>`
      : kbd("/");
  }
  function renderToolbar() {
    const bar = $("#toolbar");
    if (!bar) return;
    renderSearchEnd();
    const base = filteredUnits(true), shown = filteredUnits().length;
    const counts = { all: base.length, minion: base.filter(u => !u.boss).length, boss: base.filter(u => u.boss).length };
    const chapterOptions = CHAPTERS.map(c => {
      const n = UNITS.filter(u => u.ch === c.ch).length;
      const label = c.ch === 0 ? chapterName(0) : `${chapterName(c.ch)} · ${c.name}`;
      return `<option value="${c.ch}" ${ui.chapter === String(c.ch) ? "selected" : ""}>${esc(label)}（${n}）</option>`;
    }).join("");
    bar.innerHTML = `
      <div class="seg" role="radiogroup" aria-label="${esc(t("filter.type"))}">
        ${["all", "minion", "boss"].map(k => `<button class="seg-btn" type="button" role="radio" aria-checked="${ui.type === k}" data-action="type" data-type="${k}">${k === "boss" ? icon("crown", "icon-sm") : ""}${esc(t("filter." + k))}<span class="count">${counts[k]}</span></button>`).join("")}
      </div>
      <select class="select" id="chapter" aria-label="${esc(t("filter.chapter"))}">
        <option value="all">${esc(t("filter.allChapters"))}</option>${chapterOptions}
      </select>
      ${ui.settings.allUnits ? `<span class="chip chip-amber">${icon("flask")}${esc(t("filter.allUnitsOn"))}</span>` : ""}
      <span class="toolbar-end" aria-live="polite">${esc(t("grid.count", { n: shown }))}</span>`;
  }
  // Units whose card carries a rule (set_unit_rule, unit_rules.lua). lock: a death lock with an end of its own, so not 冷荼's
  // staged fight or 荆野's, whose lock goes when he gets off his horse. phantom: 虚化 that no NPC can break.
  const UNIT_RULE_OF = {
    BP_Monster_MoTian: "lock", BP_Monster_PengMeng_Axe: "lock", BP_Monster_GreatBladeMan: "lock", BP_Monster_LeiDang: "lock",
    BP_Monster_ChiLian_P2: "lock", BP_Monster_GuiChai_Red_P2: "lock", BP_Monster_Vessel_Child: "lock",
    BP_Monster_FemaleDoll_QinNv: "phantom", BP_Monster_FemaleDoll_QinNv_Ice: "phantom", BP_Monster_YanQianSui: "phantom", BP_Monster_GuWanYue: "phantom",
    BP_Monster_MoTian_LongZhu_01: "phantom", BP_Monster_FemaleVessel_YuZan: "phantom", BP_Monster_XuKong: "phantom", BP_Monster_XianZhe: "phantom", BP_Monster_MengHua: "menghua_stage",
  };
  const ENTOURAGE_UNITS = new Set(["BP_Monster_GuiChai_Red", "BP_Monster_HuoTongRen_Fist", "BP_Monster_Maddoctor_Elite", "BP_Monster_HuaShan_Blue", "BP_Monster_HuaShan_RedTroop_BigBro", "BP_Monster_HuaShan_JianOu", "BP_Monster_EMei_Sword_JianZhen", "BP_Monster_JadeMaskMan", "BP_Monster_FemaleVessel_YuZan", "BP_Monster_CanQu_BiHai", "BP_Monster_Danghui", "BP_Monster_XiaoXue"]);
  const UNIT_RULE_VALUES = { entourage: ["off","on"], lock: ["execute", "kill"], phantom: ["off", "keep"], remote_reflect: ["keep", "off"], menghua_stage: ["keep", "skip"] };
  const REMOTE_REFLECT_NATIVE = {
    BP_Monster_JingYe: "shieldReflect.native.jingye",
    BP_Monster_MaleThug_Club_Yellow_Shield: "shieldReflect.native.thug",
    BP_Monster_MaleThug_Club_Yellow_Shield_Teaching: "shieldReflect.native.teaching",
  };
  function remoteReflectTip(id) {
    const native = REMOTE_REFLECT_NATIVE[id];
    if (!native) return "";
    return [native, "shieldReflect.exclusions", "shieldReflect.possible", "shieldReflect.effect"].map(key => t(key)).join("\n");
  }
  const xukongDodgeRule = (id, rule) => id === "BP_Monster_XuKong" && rule === "phantom";
  const xianzhePhantomRule = (id, rule) => id === "BP_Monster_XianZhe" && rule === "phantom";
  const unitRuleDefault = (id, rule) => rule === "entourage" && id === "BP_Monster_GuiChai_Red" ? "on" : xukongDodgeRule(id, rule) || xianzhePhantomRule(id, rule) || (id === "BP_Monster_MoTian_LongZhu_01" && rule === "phantom") ? "keep" : UNIT_RULE_VALUES[rule][0];
  const unitRuleValue = (id, rule) => S.unitRules?.[id]?.[rule] || unitRuleDefault(id, rule);
  const entourageLabels = { BP_Monster_Maddoctor_Elite: "unitRule.doctor.", BP_Monster_GuiChai_Red: "unitRule.fire.", BP_Monster_HuoTongRen_Fist: "unitRule.copper." };
  const unitRuleLabel = (id, rule, value) => rule === "execution_minions" ? (value.startsWith("off_") ? t("minionRule.noExecute") : `${t("minionRule.autoExecute")} ${Number(value.split("_")[1])}%`)
    : xianzhePhantomRule(id, rule) ? t("xianzhePhantom." + (value === "off" ? "off" : "keep"))
    : rule === "entourage" ? t((entourageLabels[id] || "unitRule.entourage.") + value)
    : rule === "menghua_stage" ? t("menghuaStage." + (value === "skip" ? "skip" : "keep"))
    : rule === "remote_reflect" ? t("shieldReflect." + value) : xukongDodgeRule(id, rule)
    ? (value === "off" ? t("unit.permanent.off") : t("unit.permanent.on"))
    : t(`unitRule.${rule}.${value}`);
  function unitRuleHTML(u) {
    const rule = UNIT_RULE_OF[u.id];
    if (RT.online() && !S.unitRulesSupported) return "";
    if (u.id === "BP_Monster_MoTian_LongZhu_01" && RT.online() && !S.longzhuProtectionSupported) return "";
    if (xianzhePhantomRule(u.id, rule) && RT.online() && !S.xianzhePhantomSupported) return "";
    if (rule === "menghua_stage" && RT.online() && !S.menghuaStageSupported) return "";
    let html = "";
    if (rule) {
      const value = unitRuleValue(u.id, rule), changed = value !== unitRuleDefault(u.id, rule);
      const tip = rule === "menghua_stage"
        ? t("menghuaStage.tip")
        : xianzhePhantomRule(u.id, rule)
        ? t("xianzhePhantom.tip")
        : u.id === "BP_Monster_MoTian_LongZhu_01" ? t("longzhuProtection.tip")
        : xukongDodgeRule(u.id, rule)
        ? t("unit.permanent.help")
        : t(`unitRule.${rule}.tip`);
      html = `<button class="card-rule${changed ? " is-changed" : ""}" type="button" tabindex="-1" data-action="unit-rule" data-id="${u.id}" data-rule="${rule}" aria-busy="${ui.busy.has("set_unit_rule")}" title="${esc(tip)}">${esc(unitRuleLabel(u.id, rule, value))}</button>`;
      if (rule === "menghua_stage") {
        const skip = value === "skip", busy = ui.busy.has("set_unit_rule");
        html = `<button class="card-rule card-reflect${changed ? " is-changed" : ""}" type="button" role="switch" aria-checked="${skip}" aria-busy="${busy}" tabindex="${u.id === ui.selectedId ? 0 : -1}" data-action="unit-rule" data-id="${u.id}" data-rule="${rule}" title="${esc(tip)}" aria-label="${esc(t("menghuaStage.label"))}" ${busy ? "disabled" : ""}><span>${esc(unitRuleLabel(u.id, rule, value))}</span><span class="card-reflect-knob" aria-hidden="true"></span></button>`;
      }
    }
    if (REMOTE_REFLECT_NATIVE[u.id] && (!RT.online() || S.remoteReflectSupported)) {
      const off = unitRuleValue(u.id, "remote_reflect") === "off";
      const busy = ui.busy.has("set_unit_rule");
      html += `<button class="card-rule card-reflect${off ? " is-changed" : ""}" type="button" tabindex="${u.id === ui.selectedId ? 0 : -1}" role="switch" aria-checked="${off}" aria-busy="${busy}" data-action="unit-rule" data-id="${u.id}" data-rule="remote_reflect" title="${esc(remoteReflectTip(u.id))}" aria-label="${esc(t("shieldReflect.label", { name: u.name }))}" ${busy ? "disabled" : ""}><span>${esc(unitRuleLabel(u.id, "remote_reflect", off ? "off" : "keep"))}</span><span class="card-reflect-knob" aria-hidden="true"></span></button>`;
    }
    const doctor = u.id === "BP_Monster_Maddoctor_Elite";
    const fireCopper = u.id === "BP_Monster_GuiChai_Red" || u.id === "BP_Monster_HuoTongRen_Fist";
    if (ENTOURAGE_UNITS.has(u.id) && (!RT.online() || (S.entourageSupported && (!doctor || S.doctorRitualSupported) && (!fireCopper || S.fireCopperSupported)))) {
      const value = unitRuleValue(u.id, "entourage"), on = value === "on";
      const label = entourageLabels[u.id] || "unitRule.entourage.";
      html += `<button type="button" class="card-rule card-reflect${value !== unitRuleDefault(u.id, "entourage") ? " is-changed" : ""}" role="switch" aria-checked="${on}" tabindex="${u.id===ui.selectedId ? 0 : -1}" data-action="unit-rule" data-id="${esc(u.id)}" data-rule="entourage" ${RT.online() && !ui.busy.has("set_unit_rule") ? "" : "disabled"} title="${esc(t(label + "tip"))}">${esc(t(label + value))}</button>`;
    }
    if (u.boss && (!RT.online() || S.executionMinionsSupported)) {
      const value=S.unitRules?.[u.id]?.execution_minions || "on_100";
      const label=value.startsWith("off_") ? t("minionRule.executeOff") : `${t("minionRule.executeChance")}${Number(value.split("_")[1])}%`;
      html += `<button class="card-rule${value!=="on_100" ? " is-changed" : ""}" type="button" tabindex="${u.id===ui.selectedId ? 0 : -1}" data-action="execution-options" data-id="${esc(u.id)}" title="${t("minionRule.executeTip")}">${esc(label)}</button>`;
    }
    return html;
  }
  function openExecutionOptions(id) {
    const unit=byId.get(id);if(!unit?.boss)return;
    const value=S.unitRules?.[id]?.execution_minions || "on_100", chance=Number(value.split("_")[1]);
    openDialog("execution-options",`<div class="dialog-head"><h2>${esc(unit.name)} ${t("minionRule.executeTitle")}</h2><button class="icon-btn" data-action="dialog-close" aria-label="${t("hun.close")}">×</button></div><div class="dialog-body"><label class="row"><span>${t("minionRule.executeAllow")}</span><input id="execution-minions-on" type="checkbox" ${value.startsWith("on_") ? "checked" : ""}></label><label class="row"><span>${t("minionRule.chance")}</span><input class="input" id="execution-minions-chance" type="number" min="0" max="100" step="1" value="${chance}"></label><p class="muted">${t("minionRule.chanceHint")}</p></div><div class="dialog-foot"><button class="btn btn-primary" data-action="execution-options-save" data-id="${esc(id)}">${t("minionRule.save")}</button></div>`);
  }
  async function saveExecutionOptions(id) {
    const chance=$("#execution-minions-chance")?.value;
    if(!/^\d{1,3}$/.test(chance || "") || Number(chance)>100 || ui.busy.has("set_unit_rule"))return;
    const value=($("#execution-minions-on").checked ? "on_" : "off_")+Number(chance);
    await run("set_unit_rule",{payload:{unit:id,rule:"execution_minions",value},ok:()=>t("minionRule.saved")});
    renderGrid();
  }
  async function toggleUnitRule(id, rule) {
    if (ui.busy.has("set_unit_rule")) return;
    const [first, second] = UNIT_RULE_VALUES[rule];
    const value = unitRuleValue(id, rule) === first ? second : first;
    const request = run("set_unit_rule", { payload: { unit: id, rule, value }, ok: () => unitRuleLabel(id, rule, value) });
    renderGrid();
    try { await request; } finally { renderGrid(); }
  }
  function cardHTML(u, q, focusable) {
    const sel = u.id === ui.selectedId, key = S.unitKeys[u.id];
    const chips = [
      u.status === "verified" || u.status === "spawn" ? `<span class="chip chip-green">${icon("check-circle")}${esc(t("badge.verified"))}</span>` : "",
      u.status === "special" ? `<span class="chip chip-red">${icon("alert")}${esc(t("badge.special"))}</span>` : "",
      u.variant ? `<span class="chip">${esc(t("badge.variant", { i: u.variant, n: u.variants }))}</span>` : "",
    ].join("");
    return `<div class="unit-card${sel ? " is-selected" : ""}" role="listitem" data-id="${u.id}">
      <button class="card-main" type="button" data-action="select" data-id="${u.id}" tabindex="${focusable ? 0 : -1}" aria-pressed="${sel}" aria-keyshortcuts="B R N" aria-label="${esc(u.name)}${u.boss ? " · BOSS" : ""}">
        <span class="avatar sp-${u.species}${u.boss ? " is-boss" : ""}${artClass(u)}">
          ${avatarArt(u)}<span class="avatar-initial" aria-hidden="true">${esc(u.initial)}</span>
          ${u.boss ? `<span class="avatar-tag">${icon("crown")}BOSS</span>` : ""}
          ${key ? `<span class="avatar-key${key.team ? " key-" + key.team : ""}">${kbd(vkLabel(key.code, key.mods))}</span>` : ""}
          ${sel ? `<span class="avatar-check">${icon("check")}</span>` : ""}
        </span>
        <span class="unit-body">
          <span class="card-name">${highlight(u.name, q)}</span>
          <span class="card-meta">${esc(unitMeta(u))}</span>
          ${chips ? `<span class="card-chips">${chips}</span>` : ""}
        </span>
      </button>
      ${unitRuleHTML(u)}
      <div class="card-quick">
        <button class="quick-btn quick-blue" type="button" tabindex="-1" data-action="quick" data-team="blue" data-id="${u.id}" title="${esc(t("card.quickTitle", { n: ui.count, team: teamName("blue") }))}">${icon("plus")}${esc(teamName("blue"))}</button>
        <button class="quick-btn quick-red" type="button" tabindex="-1" data-action="quick" data-team="red" data-id="${u.id}" title="${esc(t("card.quickTitle", { n: ui.count, team: teamName("red") }))}">${icon("plus")}${esc(teamName("red"))}</button>
      </div>
    </div>`;
  }
  // The codex bust the mod saved on this PC (codex_icons.lua), over the species colour; the name's first
  // character until it exists, or if it fails to load (see the error listener below).
  const artClass = u => (S.icons?.[u.id] ? " has-art" : "");
  const avatarArt = u => (S.icons?.[u.id] ? `<img class="avatar-art" src="${esc(S.icons[u.id])}" alt="" loading="lazy" decoding="async" draggable="false">` : "");
  function renderGrid({ animate = false } = {}) {
    const grid = $("#grid");
    if (!grid) return;
    grid.classList.toggle("is-entering", animate);
    const list = filteredUnits(), q = ui.query.trim().toLowerCase();
    if (!list.length) {
      grid.innerHTML = `<div class="empty"><span class="empty-icon">${icon("search")}</span><h3>${esc(t("grid.empty.title"))}</h3><p>${esc(t("grid.empty.body"))}</p><button class="btn btn-secondary btn-sm" type="button" data-action="clear-filters">${esc(t("filter.clear"))}</button></div>`;
      return;
    }
    const focusId = list.some(u => u.id === ui.selectedId) ? ui.selectedId : list[0].id;
    const groups = new Map();
    for (const u of list) { if (!groups.has(u.ch)) groups.set(u.ch, []); groups.get(u.ch).push(u); }
    grid.innerHTML = [...groups].map(([ch, units]) => {
      const c = CHAPTERS.find(x => x.ch === ch);
      return `<section class="group" aria-label="${esc(chapterName(ch))}">
        <div class="group-head"><h3>${esc(ch === 0 ? chapterName(0) : `${chapterName(ch)} · ${c.name}`)}</h3>${ch === 0 ? "" : `<span class="group-map">${esc(c.map)}</span>`}<span class="group-count">${fmtNum(units.length)}</span></div>
        <div class="unit-grid">${units.map(u => cardHTML(u, q, u.id === focusId)).join("")}</div>
      </section>`;
    }).join("");
  }
  function markSelection() {
    const grid = $("#grid"); if (!grid) return;
    const previous = $(".unit-card.is-selected", grid);
    const selected = $(`.unit-card[data-id="${CSS.escape(ui.selectedId)}"]`, grid);
    if (previous !== selected) for (const card of [previous, selected]) {
      if (!card) continue;
      const on = card === selected, main = card.querySelector(".card-main");
      card.classList.toggle("is-selected", on);
      main.setAttribute("aria-pressed", on);
      for (const rule of $$('[role="switch"], [data-action="execution-options"]', card)) rule.tabIndex = on ? 0 : -1;
      const avatar = card.querySelector(".avatar"), check = avatar.querySelector(".avatar-check");
      if (on && !check) avatar.insertAdjacentHTML("beforeend", `<span class="avatar-check">${icon("check")}</span>`);
      if (!on && check) check.remove();
    }
    const focusable = selected?.querySelector(".card-main") || $(".card-main", grid);
    const current = $('.card-main[tabindex="0"]', grid);
    if (current !== focusable) {
      if (current) current.tabIndex = -1;
      if (focusable) focusable.tabIndex = 0;
    }
  }
  function selectUnit(id, { scroll = false } = {}) {
    ui.selectedId = id;
    ui.unitKeyError = "";
    const own = S.unitKeys[id];
    if (own?.team) { ui.team = own.team; ui.count = own.count || ui.count; }
    store.set("selected", id);
    showDockTab("summon");
    markSelection();
    renderSelection();
    scheduleSync();
    if (scroll) $(`.unit-card[data-id="${id}"]`)?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  }
  function moveGridFocus(from, dir) {
    const cards = $$(".card-main", $("#grid")), i = cards.indexOf(from);
    if (i < 0) return;
    let target = null;
    if (dir === "ArrowLeft") target = cards[i - 1];
    else if (dir === "ArrowRight") target = cards[i + 1];
    else {
      const r = from.getBoundingClientRect(), cx = r.left + r.width / 2, down = dir === "ArrowDown";
      let best = Infinity;
      for (const c of cards) {
        const cr = c.getBoundingClientRect();
        if (down ? cr.top <= r.top + 4 : cr.top >= r.top - 4) continue;
        const score = Math.abs(cr.top - r.top) * 4 + Math.abs(cr.left + cr.width / 2 - cx);
        if (score < best) { best = score; target = c; }
      }
    }
    if (!target) return;
    const current = $('.card-main[tabindex="0"]', $("#grid"));
    if (current !== target) {
      if (current) current.tabIndex = -1;
      target.tabIndex = 0;
    }
    target.focus();
    target.scrollIntoView({ block: "nearest" });
  }

  // ---------- Arena: dock ----------
  // The dock's three tabs. Every section stays rendered; styles.css shows the ones of the chosen tab.
  const DOCK_TABS = [["summon", "dock.summon", "user-plus"], ["rules", "dock.rules", "sliders"], ["view", "dock.view", "video"]];
  function renderDockTabs() {
    const el = $("#dock-tabs");
    if (!el) return;
    const waiting = S.summonQueue?.on ? (S.summonQueue.waiting || 0) + (S.summonQueue.transit || 0) : 0;
    const marks = { rules: S.summonQueue?.on ? `<span class="count">${esc(t("dock.queued"))}${waiting ? " " + waiting : ""}</span>` : "",
      view: S.freeCam ? `<span class="tab-dot" title="${esc(t("dock.observing"))}"></span>` : "" };
    el.innerHTML = DOCK_TABS.map(([id, label, glyph]) => `<button class="seg-btn" type="button" role="tab" id="dock-tab-${id}" aria-selected="${ui.dockTab === id}" aria-controls="dock-scroll" data-action="dock-tab" data-tab="${id}">${icon(glyph, "icon-sm")}${esc(t(label))}${marks[id] || ""}</button>`).join("");
  }
  function showDockTab(tab) {
    if (ui.dockTab === tab) return;
    ui.dockTab = tab;
    store.set("dockTab", tab);
    const dock = $("#dock");
    if (!dock) return;
    dock.dataset.tab = tab;
    renderDockTabs();
    $("#dock-scroll").scrollTop = 0;
  }
  function renderDock() {
    renderDockTabs();
    renderBanner();
    renderSummonQueueSettings();
    renderSelection();
    renderSolo();
    renderCompanion();
    renderDifficulty();
    renderMatch();
    renderBattle();
    renderView();
  }
  function renderBanner() {
    const el = $("#dock-banner");
    if (!el) return;
    const map = {
      offline: ["amber", "gamepad", "banner.offline.title", "banner.offline.body", `<button class="btn btn-secondary btn-sm" type="button" data-action="launch-game">${icon("gamepad", "icon-sm")}${esc(t("conn.launch"))}</button>`],
      connecting: ["blue", "", "banner.connecting.title", "banner.connecting.body", ""],
      notInMap: ["amber", "monitor", "banner.notInMap.title", "banner.notInMap.body", ""],
      mismatch: ["red", "alert", "banner.mismatch.title", "", `<button class="btn btn-secondary btn-sm" type="button" data-action="nav" data-page="settings">${icon("download", "icon-sm")}${esc(t("conn.updateMod"))}</button>`],
      modUpdate: ["amber", "download", "conn.mismatch", "banner.modUpdate.body", `<button class="btn btn-secondary btn-sm" type="button" data-action="nav" data-page="settings">${icon("download", "icon-sm")}${esc(t("conn.updateMod"))}</button>`],
    }[modOutdated() && S.game === "offline" ? "modUpdate" : S.game];
    let html = "";
    if (map) {
      const [tone, ic, title, body, action] = map;
      const text = S.game === "mismatch" ? t("conn.hint.mismatch", { mod: S.modVersion, app: S.expectedBuild || S.appVersion }) : t(body);
      html = `<div class="callout callout-${tone} dock-banner">${ic ? icon(ic) : '<span class="spinner"></span>'}<div class="callout-body"><strong>${esc(t(title))}</strong><span>${esc(text)}</span>${action ? `<div class="callout-actions">${action}</div>` : ""}</div></div>`;
    }
    el.innerHTML = html + queueBannerHTML();
  }
  // Commands the game has not taken for a while (backend.py), with what holds them and the way to clear them.
  function queueBannerHTML() {
    const q = S.queue;
    if (!q?.stuck || !RT.online()) return "";
    const key = "queue.reason." + q.code, reason = q.code ? t(key) : "";
    const text = t("queue.wait", { n: q.count, s: Math.max(1, Math.round((Date.now() - q.since) / 1000)) }) + (reason && reason !== key ? " " + reason : "");
    const busy = ui.busy.has("clearQueue");
    return `<div class="callout callout-amber dock-banner">${icon("alert")}<div class="callout-body"><strong>${esc(t("queue.title"))}</strong><span>${esc(text)}</span>
      <div class="callout-actions"><button class="btn btn-primary btn-sm" type="button" data-action="clear-queue" ${busy ? "disabled" : ""}>${busy ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("trash", "icon-sm")}${esc(t("queue.clear"))}</button>
      <button class="btn btn-secondary btn-sm" type="button" data-action="open-history">${esc(t("history.open"))}</button></div></div></div>`;
  }
  function statusNote(u) {
    const map = { verified: ["verified", "check-circle"], spawn: ["spawn", "info"], experimental: ["experimental", "flask"], special: ["special", "alert"] };
    const [cls, ic] = map[u.status];
    const note = [u.sourceKey ? t(u.sourceKey) : u.source, u.noteKey ? t(u.noteKey) : (I18N.lang === "en" ? u.enNote : u.note) || t("status." + u.status)].filter(Boolean).join("。");
    return `<div class="status-note status-${cls}">${icon(ic)}<span>${esc(note)}</span></div>`;
  }
  function renderSelection() {
    const el = $("#dock-sel");
    if (!el) return;
    const u = selected();
    if (!u) {
      const b = byId.get(BEGINNER_ID);
      el.innerHTML = `<div class="dock-title">${esc(t("sel.title"))}</div>
        <div class="empty" style="padding:8px 0 4px"><span class="empty-icon">${icon("target")}</span><h3>${esc(t("sel.empty.title"))}</h3><p>${esc(t("sel.empty.body"))}</p></div>
        ${b ? `<div class="callout callout-green" style="margin-top:12px">${icon("sparkles")}<div class="callout-body"><strong>${esc(t("sel.tip.title"))}</strong><span>${esc(t("sel.tip.body", { name: b.name }))}</span><div class="callout-actions"><button class="btn btn-secondary btn-sm" type="button" data-action="select" data-id="${b.id}" data-scroll="1">${esc(t("sel.tip.action", { name: b.name }))}</button></div></div></div>` : ""}`;
      return;
    }
    const blocker = summonBlocker(), busy = ui.busy.has("spawn");
    const label = busy ? t("sel.summoning") : ui.team === "neutral" ? t("sel.summonNeutral", { n: ui.count })
      : ui.team === "companion" ? t("sel.summonCompanion", { n: ui.count }) : t("sel.summonTo", { n: ui.count, team: teamName(ui.team) });
    const btnTone = { blue: "btn-blue", red: "btn-red", neutral: "btn-neutral", companion: "btn-companion" }[ui.team];
    let hint;
    if (blocker) hint = `${icon("info")}<span>${esc(blocker)}</span>`;
    else if (synced() && !syncRequest?.mustWrite && S.keys.spawn) hint = `<span class="sync-ok">${icon("check-circle")}</span><span>${tHtml("sel.synced", { key: keyCap(S.keys.spawn) })}</span>`;
    else if (synced() && !syncRequest?.mustWrite) hint = `<span class="sync-ok">${icon("check-circle")}</span><span>${esc(t("sel.synced.nokey"))}</span><button class="btn-link" type="button" data-action="nav" data-page="hotkeys">${esc(t("sel.synced.setKey"))}</button>`;
    else if (syncRequest?.pending) hint = `<span class="spinner" style="width:12px;height:12px"></span><span>${esc(t("sel.syncing"))}</span>`;
    else {
      const issue = syncRequest?.issue;
      const message = issue ? t("sel.syncFailed", {reason: reasonText(issue.code, issue.detail)}) : t("sel.syncUnconfirmed");
      hint = `<span>${esc(message)}</span><button class="btn-link" type="button" data-action="retry-selection">${esc(t("common.retry"))}</button>`;
    }
    // Says what equal stats will do to this summon before the player clicks.
    const m = S.statMatch, base = m.baseline && byId.get(m.baseline.id), own = S.companionStats;
    const matchLine = RT.online() && !blocker && ui.team === "companion"
      ? own.mode === "custom" && own.supported ? `<button class="match-line" type="button" data-action="companion-stats-focus">${icon("sliders")}<span>${esc(t("stats.next.custom", { n: own.customCount }))}</span></button>` : ""
      : m.mode === "match" && RT.online() && !blocker
      ? `<button class="match-line" type="button" data-action="match-focus">${icon("scale")}<span>${esc(base ? t("match.next.match", { name: base.name }) : t("match.next.baseline"))}</span></button>`
      : m.mode === "custom" && RT.online() && !blocker
      ? `<button class="match-line" type="button" data-action="match-focus">${icon("sliders")}<span>${esc(t("stats.next.custom", { n: m.customCount }))}</span></button>`
      : "";
    // A no-team unit keeps the game's hostility, but spectator mode (or the F6 camera) stops it attacking the player.
    const soloLine = ui.team === "neutral" && S.spectator && RT.online() && !blocker
      ? `<div class="solo-line">${icon("shield", "icon-sm")}<span>${esc(t("sel.soloSpectator"))}</span></div>`
      : "";
    const key = S.unitKeys[u.id], capturing = ui.capture?.kind === "unit" && ui.capture.id === u.id;
    el.innerHTML = `<div class="dock-title">${esc(t("sel.title"))}${u.boss ? `<span class="chip chip-gold">${icon("crown")}BOSS</span>` : ""}</div>
      <div class="sel-head">
        <span class="avatar sp-${u.species}${u.boss ? " is-boss" : ""}${artClass(u)}">${avatarArt(u)}<span class="avatar-initial" aria-hidden="true">${esc(u.initial)}</span></span>
        <div style="min-width:0"><div class="sel-name">${esc(u.name)}</div>
          <div class="sel-meta"><span>${esc(speciesName(u.species))}</span><span>·</span><span>${esc(u.dragonTrial ? unitMeta(u) : u.ch === 0 ? chapterName(0) : `${chapterName(u.ch)} ${u.map}`)}</span>${u.variant ? `<span class="chip">${esc(t("badge.variant", { i: u.variant, n: u.variants }))}</span>` : ""}</div>
        </div>
      </div>
      ${statusNote(u)}
      ${ui.settings.tech ? `<div class="tech">${esc(t("sel.internal"))}: ${esc(u.id)}</div>` : ""}
      <div class="field">
        <div class="field-label">${esc(t("sel.team"))}<small>${esc(t("sel.teamHelp." + ui.team))}</small></div>
        <div class="team-seg" role="radiogroup" aria-label="${esc(t("sel.team"))}">
          ${TEAMS.map(team => `<button class="team-btn team-${team}" type="button" role="radio" aria-checked="${ui.team === team}" data-action="team" data-team="${team}"><span class="team-dot"></span>${esc(teamName(team))}</button>`).join("")}
        </div>
      </div>
      <div class="field">
        <div class="field-label">${esc(t("sel.count"))}<small>${esc(t("sel.countHelp"))}</small></div>
        <div class="count-row">
          <div class="stepper">
            <button type="button" data-action="count-dec" aria-label="${esc(t("sel.countDec"))}" ${ui.count <= 1 ? "disabled" : ""}>${icon("minus")}</button>
            <input id="count-input" type="text" inputmode="numeric" value="${ui.count}" aria-label="${esc(t("sel.count"))}">
            <button type="button" data-action="count-inc" aria-label="${esc(t("sel.countInc"))}" ${ui.count >= MAX_COUNT ? "disabled" : ""}>${icon("plus")}</button>
          </div>
          <div class="count-presets">${[1, 5, 10, 50].map(n => `<button class="preset" type="button" data-action="count-preset" data-n="${n}" aria-pressed="${ui.count === n}">${n}</button>`).join("")}</div>
        </div>
      </div>
      ${levelField(u)}
      <div class="summon-wrap">
        <button class="btn btn-lg btn-block ${btnTone}" type="button" data-action="summon" ${blocker || busy ? "disabled" : ""} aria-keyshortcuts="Control+Enter">
          ${busy ? '<span class="spinner"></span>' : icon("user-plus")}<span>${esc(label)}</span>${busy ? "" : keyCap(S.keys.spawn)}
        </button>
        <div class="hint-line" aria-live="polite">${hint}</div>
        ${matchLine}${soloLine}
      </div>
      <div class="unitkey-line">
        <span class="unitkey-label">${esc(t("sel.unitKey"))}${key && !capturing ? `<small>${esc(unitKeyUses(key))}</small>` : ""}</span>
        <span style="display:flex;gap:4px;align-items:center">
          <button class="unitkey-btn${capturing ? " is-capturing" : ""}" type="button" data-action="unitkey-capture" data-id="${u.id}" ${RT.online() ? "" : "disabled"} title="${esc(t("sel.unitKeyHelp"))}">
            ${capturing ? esc(t("sel.unitKeyCapture")) : key ? `${icon("keyboard", "icon-sm")}${esc(vkLabel(key.code, key.mods))}` : `${icon("plus", "icon-sm")}${esc(t("sel.unitKeyBind"))}`}
          </button>
          ${key && !capturing ? `<button class="icon-btn icon-btn-sm" type="button" data-action="unitkey-remove" data-id="${u.id}" aria-label="${esc(t("keys.unit.remove"))}" title="${esc(t("keys.unit.remove"))}">${icon("x", "icon-sm")}</button>` : ""}
        </span>
      </div>
      ${ui.unitKeyError ? `<div class="inline-error">${icon("alert")}<span>${esc(ui.unitKeyError)}</span></div>` : ""}`;
  }
  // No-team units (team "neutral" in backend.py) keep the game's own hostility, so this is how a
  // player fights a boss themselves. Counted and cleaned up apart from Blue and Red, like the old panel.
  const soloAgainLabel = () => {
    const u = byId.get(ui.lastSolo?.id);
    return u ? t("solo.again", { name: u.name }) + (ui.lastSolo.count > 1 ? ` ×${ui.lastSolo.count}` : "") : "";
  };
  function renderSolo() {
    const el = $("#dock-solo");
    if (!el) return;
    const alive = S.neutral, down = S.down.neutral, held = alive + down, online = RT.online();
    const busy = ui.busy.has("clear_neutral") || ui.busy.has("solo-again");
    const chips = Object.entries(ui.roster.neutral)
      .map(([id, n]) => `<span class="roster-item" title="${esc(byId.get(id)?.name)} ×${n}"><span>${esc(byId.get(id)?.name)}</span><b>×${n}</b></span>`).join("");
    // Boss practice: once everything here is down, one click clears the bodies and summons the same unit again.
    const again = ui.lastSolo && alive === 0 && down > 0
      ? `<button class="btn btn-secondary btn-sm" type="button" data-action="solo-again" title="${esc(t("solo.againHint"))}" ${RT.ready() && !busy && !ui.busy.has("spawn") ? "" : "disabled"}>${icon("refresh", "icon-sm")}<span>${esc(soloAgainLabel())}</span></button>`
      : "";
    const use = !held && ui.team !== "neutral"
      ? `<button class="btn btn-secondary btn-sm" type="button" data-action="team" data-team="neutral">${esc(t("solo.use"))}</button>`
      : "";
    const warn = online && S.spectator && alive > 0
      ? `<div class="solo-warn">${icon("shield", "icon-sm")}<span>${esc(t("solo.spectatorWarn"))}</span>${S.freeCam ? "" : `<button class="btn-link" type="button" data-action="spectator" ${ui.busy.has("toggle_spectator") || S.spectatorPhase ? "disabled" : ""}>${esc(t("solo.spectatorOff"))}</button>`}</div>`
      : "";
    el.innerHTML = `<div class="dock-title"><span id="solo-title">${esc(teamName("neutral"))}</span></div>
      ${held
        ? `<div class="side-chips solo-roster">${chips}</div>
           <div class="solo-stats">${esc(t("solo.stats", { alive: fmtNum(alive), down: fmtNum(down) }))}</div>`
        : `<p class="solo-desc">${esc(t("solo.desc"))}</p>`}
      ${warn}
      <div class="solo-actions">${again}${use}
        <button class="btn btn-ghost btn-sm solo-clear" type="button" data-action="clear-neutral" ${online && held && !busy ? "" : "disabled"}>${ui.busy.has("clear_neutral") ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("trash", "icon-sm")}<span>${esc(t("solo.clear"))}</span></button>
      </div>
      ${held ? `<p class="solo-note">${esc(t("solo.clearNote"))}</p>` : ""}`;
  }
  // Companions (team "companion", companion.lua): they follow the player with the game's own helper-NPC follow
  // state and fight on the player's side. "Stop and clear" leaves them; only dismissing removes them.
  const cmText = (zh, en) => I18N.lang === "en" ? en : zh;
  const cmDefault = "active,5,1,1,game,1,auto_return,50,10";
  const cmKeys = ["behavior", "distance", "unstuck", "targetable", "regen", "rate", "policy", "threshold", "delay"];
  const cmTabs = () => ({ follow: cmText("跟随与战斗", "Follow and combat"), recovery: cmText("恢复与属性", "Recovery and stats"), form: cmText("形态切换", "Forms") });
  let cm = null;
  function cmScope() {
    return cm?.data?.units.find(u => u.id === cm.scope);
  }
  function cmDraft() {
    if (!cm.drafts.has(cm.scope)) {
      const unit = cmScope(), wire = unit?.profile || cm.data?.profiles?.[cm.scope] || cmDefault;
      cm.drafts.set(cm.scope, { values: Object.fromEntries(wire.split(",").map((v, i) => [cmKeys[i], v])),
        revision: unit?.revision ?? cm.data?.revision ?? 0, dirty: false });
    }
    return cm.drafts.get(cm.scope);
  }
  function cmName(unit) {
    const id = unit.path.split(".").pop()?.replace(/_C$/, "");
    return (byId.get(id)?.name || (unit.phase === "1" || unit.phase === "2" ? cmText("沐小葵", "Mu Xiaokui") : id)) + " · " + unit.id.split("-")[0];
  }
  function cmStatus(unit) {
    const states = { down: ["已倒下", "Down"], combat: ["交战", "In combat"], busy: ["等待安全时机", "Waiting for a safe moment"], following: ["跟随", "Following"],
      waiting: ["原地待命", "Holding position"], pose: ["合影动作", "Posing"], changed: ["形态已切换", "Form changed"], retry: ["暂缓切换", "Switch deferred"],
      phase_pending: ["等待形态切换", "Waiting to change form"], cleanup: ["等待回收确认", "Waiting for cleanup"], unknown: ["状态尚未读回", "State unavailable"] };
    return unit ? cmText(...(states[unit.state] || states.unknown)) + (unit.issue ? " · " + (I18N.lang==="en" ? "Form change was not confirmed" : unit.issue) : "") : "";
  }
  function cmPoll() {
    if (!cm || dlg?.kind !== "companion-manager") return;
    if (cm.revision === S.companionManagerRevision && cm.game === S.game) return;
    cm.revision = S.companionManagerRevision; cm.game = S.game;
    cmLoad(cm);
  }
  function cmLoad(view, redraw = false) {
    if (!view || view !== cm || dlg?.kind !== "companion-manager" || !RT.companionManager) return Promise.resolve(false);
    view.needsRead = true;
    view.needsDraw ||= redraw;
    if (view.reading) return view.reading;
    async function refresh() {
      let ok = false;
      while (view.needsRead && cm === view) {
        view.needsRead = false;
        try {
          const data = await RT.companionManager();
          if (cm !== view || dlg?.kind !== "companion-manager") return false;
          const old = view.data, oldUnit = cmScope();
          if (view.readError) {view.readError=false;cmMessage(cmText("已重新读取随从名单","Companion list reloaded"));}
          const retry = $("#cm-read-retry"); if (retry) retry.hidden = true;
          view.data = data;
          const unit = cmScope(), draft = view.drafts.get(view.scope);
          const revision = unit?.revision ?? data.revision;
          const loadedChange = draft && !draft.dirty && draft.revision !== revision;
          if (!old) view.drafts.clear();
          else if (loadedChange) view.drafts.delete(view.scope);
          if (!old || view.needsDraw || old.ready !== data.ready || Boolean(oldUnit) !== Boolean(unit) || loadedChange) cmDraw();
          else {
            const changedList = old.units.length !== data.units.length || data.units.some((u,i) => u.id !== old.units[i].id || u.path !== old.units[i].path);
            const select = $("#cm-scope");
            if (select && changedList) select.innerHTML = cmOptions();
            const state = $("#cm-state"), text = cmStatus(unit);
            if (state && state.textContent !== text) state.textContent = text;
          }
          view.needsDraw = false;
          if (!["all","mu"].includes(view.scope) && !unit) cmMessage(cmText("这名随从已离场", "This companion has left"));
          ok = true;
        } catch {
          ok = false;
          if (cm === view) {
            view.readError=true;cmMessage(cmText("无法读取随从设置", "Could not read companion settings"));
            const retry=$("#cm-read-retry");if (retry) retry.hidden=false;
          }
        }
      }
      return ok;
    }
    view.reading = refresh().finally(() => { view.reading = null; });
    return view.reading;
  }
  function cmMessage(text) { const el = $("#cm-feedback"); if (cm) cm.feedback = text; if (el) el.textContent = text; }
  function cmOptions() {
    const entries = [["all",cmText("全部随从默认", "All companion defaults")],["mu",cmText("沐小葵 · 角色配置", "Mu Xiaokui · character profile")],
      ...(cm.data?.units || []).map(u => [u.id,cmName(u)])];
    if (!entries.some(([k]) => k === cm.scope)) entries.push([cm.scope,cmText("已离场", "Left the map")]);
    return entries.map(([k,v]) => '<option value="'+esc(k)+'" '+(k===cm.scope?'selected':'')+'>'+esc(v)+'</option>').join("");
  }
  function cmButton(verb,title,enabled=true) {
    return '<button type="button" class="btn btn-secondary btn-sm" data-action="cm-command" data-cm-write data-verb="'+verb+'" '+(enabled?'':'disabled')+'>'+esc(title)+'</button>';
  }
  function cmHTML() {
    const unit=cmScope(), global=cm.scope==="all", role=cm.scope==="mu", draft=cmDraft(), v=draft.values;
    const available=Boolean(cm.data?.ready && RT.ready() && (global || role || unit) && !cm.sending);
    const input=(key,label,choices) => '<label class="cm-field"><span>'+esc(label)+'</span><select data-cm="'+key+'" '+(!available?'disabled':'')+'>'+
      choices.map(([k,zh,en])=>'<option value="'+k+'" '+(v[key]===k?'selected':'')+'>'+esc(cmText(zh,en))+'</option>').join("")+'</select></label>';
    const num=(k,label,min,max) => '<div class="cm-field"><label for="cm-'+k+'">'+esc(label)+'</label><div class="cm-step">'+
      '<button type="button" data-action="cm-step" data-for="'+k+'" data-by="-1" aria-label="'+esc(cmText("减少","Decrease")+' '+label)+'" '+(!available?'disabled':'')+'>−</button>'+
      '<input type="number" step="1" min="'+min+'" max="'+max+'" id="cm-'+k+'" data-cm="'+k+'" value="'+esc(v[k])+'" '+(!available?'disabled':'')+'>'+
      '<button type="button" data-action="cm-step" data-for="'+k+'" data-by="1" aria-label="'+esc(cmText("增加","Increase")+' '+label)+'" '+(!available?'disabled':'')+'>+</button></div></div>';
    let body="";
    if (cm.tab==="follow") {
      body=input("behavior",cmText("交战方式","Combat behavior"),[["active","主动迎敌","Seek enemies"],["assist","受攻击时反击","Defend when attacked"],["peace","和平跟随","Peaceful follow"]])+
        num("distance",cmText("跟随距离（米）","Follow distance (m)"),2,25)+
        input("unstuck",cmText("自动脱困传送","Automatic rescue teleport"),[["1","开启","On"],["0","关闭","Off"]])+
        input("targetable",cmText("敌人可以选中这名随从","Enemies can target this companion"),[["1","按游戏规则","Game rules"],["2","无阵营召唤敌人优先选中","Preferred by summoned no-team enemies"],["0","阻止新仇恨","Prevent new aggro"]]);
      if (global) body+='<div id="cm-global-combat">'+companionSquadRow()+companionPassRow()+companionGrabRow()+companionExecRow()+companionMinionExecRow()+'</div>';
      if (unit) body+='<div class="solo-actions">'+cmButton("wait",cmText("原地待命","Hold position"),available)+cmButton("follow",cmText("恢复跟随","Resume following"),available)+cmButton("recall",cmText("召回这名随从","Recall this companion"),available)+
        (unit.phase!=="0"?cmButton("pose",cmText("播放 / 取消合影动作","Play / cancel photo pose"),available):"")+'</div>';
    } else if (cm.tab==="recovery") {
      body=input("regen",cmText("脱战回血","Out-of-combat healing"),[["game","按游戏规则","Game rules"],["custom","自定义速率","Custom rate"]]);
      if (v.regen==="custom") body+=num("rate",cmText("每秒回复最大生命（%）","Max HP restored per second (%)"),0,10)+
        num("delay",cmText("连续脱战等待（秒）","Uninterrupted time out of combat (s)"),2,120)+
        '<p class="diff-desc">'+esc(cmText("擂台规则开启「禁止脱战回血」时，暂停自定义回复。","Custom healing pauses while the arena rule blocks out-of-combat healing."))+'</p>';
      if (global) body+='<div id="cm-immortal">'+guardHTML("companion")+'</div>'+companionStatsBlock();
    } else {
      body=input("policy",cmText("双阶段随从策略","Dual-form policy"),[["auto_return","自动切换，脱战恢复少主","Automatic, return after combat"],["auto_stay","自动切换，保留铁玉女王","Automatic, stay in second form"],["manual","手动切换","Manual"],["first","固定少主","Lock first form"],["second","固定铁玉女王","Lock second form"]]);
      if (v.policy.startsWith("auto")) body+=num("threshold",cmText("少主变身生命阈值（%）","First-form HP threshold (%)"),1,99);
      if (v.policy==="auto_return") body+=num("delay",cmText("连续脱战等待（秒）","Uninterrupted time out of combat (s)"),2,120);
      body+='<p class="diff-desc">'+esc(cmText("生命阈值由助手设置。铁玉女王需满足原有剧情进度保护。现有两张卡仍可单独召唤。","The HP threshold is a mod setting. The second form requires the existing story-progress check. Both original cards remain available."))+'</p>';
      if (role) body+=cmButton("summon",cmText("按已保存配置召唤双阶段沐小葵","Summon dual-form Mu Xiaokui with saved settings"),available && !draft.dirty);
      if (unit && unit.dual && unit.profile.split(",")[6]==="manual") body+=cmButton("switch",cmText("切换当前形态","Switch current form"),available && !draft.dirty);
    }
    const tabs=Object.entries(cmTabs()).filter(([k])=>k!=="form"||role||unit?.dual);
    const blurb=global?cmText("新随从采用这些默认值。下方通行、处决和不倒下开关仍作用于场上全部随从。","New companions use these defaults. Passage, executions and Undying apply to all current companions."):
      role?cmText("少主和铁玉女王共享这份配置。保存后用于下次召唤。","Both forms share this profile. Saved changes apply to future summons."):cmText("仅调整这名场上随从。遣散或换图后失效。","Changes apply to this companion until dismissal or map change.");
    return '<div class="dialog-head"><h2 id="dlg-title">'+esc(cmText("随从设置","Companion settings"))+'</h2><button type="button" class="icon-btn" data-action="dialog-close" aria-label="'+esc(t("common.close"))+'">'+icon("x")+'</button></div>'+
      '<div class="dialog-body cm-body"><label class="cm-field"><span>'+esc(cmText("设置对象","Settings for"))+'</span><select id="cm-scope" data-autofocus>'+cmOptions()+'</select></label>'+
      '<p class="diff-desc">'+esc(blurb)+' <span id="cm-state">'+esc(cmStatus(unit))+'</span></p><div class="seg cm-tabs">'+tabs.map(([k,v])=>'<button class="seg-btn" type="button" data-action="cm-tab" data-tab="'+k+'" aria-pressed="'+(k===cm.tab)+'">'+esc(v)+'</button>').join("")+'</div>'+
      body+'</div><div class="dialog-foot cm-foot"><span id="cm-feedback" role="status">'+esc(cm.feedback || (!available?cmText("进入地图后可应用设置","Enter a map to apply settings"):""))+'</span>'+
      '<span id="cm-read-retry" '+(cm.readError?'':'hidden')+'><button type="button" class="btn btn-secondary btn-sm" data-action="cm-read">'+esc(cmText("重新读取名单","Retry companion list"))+'</button></span>'+
      (draft.dirty?'<button type="button" class="btn btn-ghost btn-sm" data-action="cm-reload">'+esc(cmText("重新载入已保存值","Reload saved values"))+'</button>':"")+
      (role&&cm.data?.inherited===false?cmButton("inherit",cmText("恢复继承默认","Inherit defaults"),available):"")+cmButton("save",unit?cmText("应用到这名随从","Apply to this companion"):cmText("保存默认配置","Save defaults"),available)+'</div>';
  }
  function cmDraw(focus) {
    if (!cm || dlg?.kind!=="companion-manager") return;
    const scroll=$("#dialog .dialog-body")?.scrollTop || 0;
    const active=document.activeElement;
    const field=active?.dataset?.field || active?.dataset?.cm;
    const selection=active?.type==="text" ? [active.selectionStart,active.selectionEnd] : null;
    setDialog(cmHTML());
    const target=focus ? $("#dialog "+focus) : field ? $('#dialog [data-field="'+CSS.escape(field)+'"], #dialog [data-cm="'+CSS.escape(field)+'"]') : null;
    if (target) { target.focus({preventScroll:true});if (selection && target.type==="text") target.setSelectionRange(...selection); }
    if ($("#dialog .dialog-body")) $("#dialog .dialog-body").scrollTop=scroll;
  }
  function cmOpen(tab="follow",scope="all") {
    ui.statLoadError.companion=false;
    cm={tab,scope,data:null,drafts:new Map(),feedback:"",sending:false,revision:S.companionManagerRevision,game:S.game};
    ui.statDialogSet="companion";
    openDialog("companion-manager",cmHTML(),"dialog-wide");
    cmLoad(cm,true);
  }
  async function cmCommand(verb) {
    if (!cm || cm.sending || !cm.data?.ready) return;
    const view=cm, who=view.scope, draft=cmDraft();
    if (verb==="save" && ($("#dialog").querySelector("input:invalid") || Object.values(draft.values).some(v=>v===""))) { cmMessage(cmText("请填写范围内的整数","Enter whole numbers within the displayed limits"));return; }
    const data=verb==="save"?cmKeys.map(k=>draft.values[k]).join(","):"";
    view.sending=true;
    const result=await run(verb==="summon"?"summon_mu_companion":"manage_companion",{
      payload:verb==="summon"?{}:{unit_id:[who,draft.revision,verb,data].join("|")},ok:()=>cmText("随从指令已完成","Companion command completed")});
    view.sending=false;
    if (cm!==view || dlg?.kind!=="companion-manager") return;
    if (result?.status==="succeeded") {
      if (!draft.dirty || cmKeys.map(k=>draft.values[k]).join(",")===data) view.drafts.delete(who);
      cmMessage(verb==="save"?(cmScope()?cmText("实例配置已接收，将在安全时机执行","Instance settings accepted; actions wait for a safe moment"):cmText("已保存，下次召唤生效","Saved for the next summon")):cmText("指令已完成","Command completed"));
      await cmLoad(view,true);
    } else cmMessage(I18N.lang==="en"?cmText("指令未完成","Command was not confirmed"):result?.message||cmText("指令未完成","Command was not confirmed"));
  }
  function renderCompanion() {
    const el = $("#dock-companion");
    if (!el) return;
    const alive = S.companion, down = S.down.companion, held = alive + down, online = RT.online();
    const busy = ui.busy.has("dismiss_companions"), recalling = ui.busy.has("recall_companions");
    const chips = Object.entries(ui.roster.companion)
      .map(([id, n]) => `<span class="roster-item" title="${esc(byId.get(id)?.name)} ×${n}"><span>${esc(byId.get(id)?.name)}</span><b>×${n}</b></span>`).join("");
    const use = !held && ui.team !== "companion"
      ? `<button class="btn btn-secondary btn-sm" type="button" data-action="team" data-team="companion">${esc(t("companion.use"))}</button>`
      : "";
    const warn = online && held && S.companionFailures
      ? `<div class="solo-warn">${icon("alert", "icon-sm")}<span>${esc(t("companion.followWarn"))}</span></div>`
      : "";
    const restoreTyping = keepTyping(el);
    el.innerHTML = `<div class="dock-title"><span id="companion-title">${esc(teamName("companion"))}</span></div>
      ${held
        ? `<div class="side-chips companion-roster">${chips}</div>
           <div class="solo-stats">${esc(t("companion.stats", { alive: fmtNum(alive), down: fmtNum(down) }))}</div>`
        : `<p class="solo-desc">${esc(t("companion.desc"))}</p>`}
      ${warn}
      <div class="solo-actions">${use}
        <button type="button" class="btn btn-secondary btn-sm" data-action="cm-open">${icon("sliders","icon-sm")}${esc(cmText("随从设置","Companion settings"))}</button>
        ${/^BP_Monster_MuXiaoKui(?:_P2)?$/.test(ui.selectedId) ? '<button type="button" class="btn btn-secondary btn-sm" data-action="cm-mu">'+esc(cmText("双阶段沐小葵","Dual-form Mu Xiaokui"))+'</button>' : ""}
        ${held ? `<button class="btn btn-secondary btn-sm" type="button" data-action="recall-companions" ${online && alive && !recalling ? "" : "disabled"}>${recalling ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("zap", "icon-sm")}<span>${esc(t("companion.recall"))}</span>${keyCap(S.keys.recall_companions)}</button>` : ""}
        <button class="btn btn-ghost btn-sm solo-clear" type="button" data-action="dismiss-companions" ${online && held && !busy ? "" : "disabled"}>${busy ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("trash", "icon-sm")}<span>${esc(t("companion.dismiss"))}</span></button>
      </div>
      ${held ? `<p class="solo-note">${esc(t("companion.recallNote"))} ${esc(t("companion.note"))}</p>` : ""}`;
    restoreTyping();
    if (dlg?.kind==="companion-manager" && cm) {
      cmPoll();
      for (const [id,html] of [["cm-global-combat",()=>companionSquadRow()+companionPassRow()+companionGrabRow()+companionExecRow()+companionMinionExecRow()],["cm-immortal",()=>guardHTML("companion")]]) {
        const part=document.getElementById(id); if (!part) continue;
        const scratch=document.createElement("div");scratch.innerHTML=html();
        const fresh=scratch.querySelectorAll("button"),active=part.querySelectorAll("button");
        active.forEach((b,i)=>{ const newButton=fresh[i];if(!newButton)return;
          for(const attr of ["aria-checked","aria-busy","aria-pressed","disabled","class"]) if(newButton.hasAttribute(attr)) b.setAttribute(attr,newButton.getAttribute(attr));else b.removeAttribute(attr);
          const row=b.closest(".control-row"),next=newButton.closest(".control-row");
          if(row&&next){row.className=next.className;row.querySelector(".control-desc").textContent=next.querySelector(".control-desc").textContent;}
        });
      }
    }
  }
  // The companions' own spawn stats (set_companion_stats): apart from the arena's, and the game's numbers or the player's only.
  function companionStatsBlock() {
    const m = S.companionStats, online = RT.online(), busy = ui.busy.has("set_companion_stats");
    if (ui.statTab.companion && ui.statTab.companion === m.mode) ui.statTab.companion = null;
    const tab = ui.statTab.companion || m.mode, usable = online && !busy && m.supported;
    const desc = busy ? t("match.switching") : !online ? t("match.desc.offline") : !m.supported ? t("fun.old")
      : t(tab === "custom" ? "companion.statsDesc.custom" : "companion.statsDesc.game");
    const view=cm;
    if (tab==="custom" && online && m.supported && !ui.statLoaded.companion && !ui.statPending.companion && !ui.statLoadError.companion) {
      loadStatValues("companion").then(() => { if (cm===view && cm?.tab==="recovery" && !$("#dialog .stat-input:focus")) cmDraw(); });
    }
    return `<div class="companion-stats">
        <div class="control-title" id="companion-stats-title">${esc(t("companion.statsTitle"))}</div>
        <div class="seg stat-seg" role="radiogroup" aria-labelledby="companion-stats-title">${["game", "custom"].map(mode =>
          `<button class="seg-btn" type="button" role="radio" aria-checked="${tab === mode}" data-action="stats-mode" data-set="companion" data-mode="${mode}" ${usable ? "" : "disabled"}>${esc(t("stats.mode." + mode))}</button>`).join("")}</div>
        <p class="diff-desc">${esc(desc)}</p>
         ${tab==="custom" && online && ui.statLoadError.companion ? statRetry("companion") : ""}
        ${tab === "custom" && online && m.supported && ui.statLoaded.companion ? '<input class="stat-filter" type="search" placeholder="'+esc(t("stats.filter"))+'" aria-label="'+esc(t("stats.filter"))+'">'+statGroupsHTML("companion")+'<p class="stat-filter-none" hidden>'+esc(t("stats.filter.none"))+'</p><button class="btn btn-primary" type="button" data-action="stats-apply" data-set="companion" '+(usable?'':'disabled')+'>'+esc(t("stats.apply"))+'</button><p class="diff-desc">'+esc(t("companion.statsNote"))+'</p>' : ""}
      </div>`;
  }
  // Whether companions may execute bosses (set_companion_executions, companion_executions.lua); off, only the player does.
  function companionExecRow() {
    const h = S.companionExec, busy = ui.busy.has("set_companion_executions"), shown = h.on && h.supported;
    const desc = !h.supported && RT.online() ? t("fun.old") : t(h.on ? "companion.exec.on" : "companion.exec.desc");
    return `<div class="control-row${shown ? " is-on" : ""}">
          <span class="control-icon">${icon("swords")}</span>
          <div class="control-main"><div class="control-title">${esc(t("companion.exec"))}</div><div class="control-desc">${esc(desc)}</div></div>
          <button class="switch" type="button" role="switch" aria-checked="${h.on}" aria-busy="${busy}" data-action="companion-executions" aria-label="${esc(t("companion.exec"))}" ${RT.online() && h.supported && !busy ? "" : "disabled"}></button>
        </div>`;
  }
  // Whether the player walks through companions (set_companion_passage, companion_passage.lua); off, they block as in the game.
  function companionSquadRow() {
    const pref=cm?.data?.squad, busy=!!cm?.squadSaving, on=!!pref?.enabled;
    const label=cmText("恢复上次随从队伍","Restore last companion squad");
    const live=RT.online() && S.companionSquad?.revision===pref?.revision ? S.companionSquad : null;
    let desc=cmText("记住亲手召唤的角色和数量。重进游戏或换图后分批召回，遣散全部会清空记录。","Remember the companions you summon and how many of each. They return gradually after restarting or changing maps. Dismiss all clears the party.");
    if (on && live) {
      const state=live.state, n=fmtNum(live.total);
      if (state==="restoring") desc=cmText("正在分批恢复 "+n+" 名随从。","Restoring your squad of "+n+" companions.");
      else if (state==="partial" || state==="uncertain") desc=cmText("部分随从未能确认，本图已停止补召。队伍保留到下次进图。","Some companions could not be confirmed. The saved squad will be tried again on the next map.");
      else if (state==="save_error" || state==="read_error") desc=cmText("队伍文件读写未确认，已暂停自动恢复。","Automatic restoration is paused because the squad file could not be verified.");
      else if (state==="remembered") desc=cmText("已记住 "+n+" 名随从。","Remembered "+n+" companions. ")+desc;
    } else if (cm?.data && !pref) desc=cmText("无法读取队伍恢复设置","Squad restoration settings could not be read.");
    else if (on && RT.online() && !S.companionSquad) desc=cmText("设置已保存，更新游戏端模组后生效。","Preference saved. Update the in-game mod to use it.");
    return `<div class="control-row${on?" is-on":""}"><span class="control-icon">${icon("users")}</span><div class="control-main"><div class="control-title">${esc(label)}</div><div class="control-desc">${esc(desc)}</div></div>
      <button class="switch" type="button" role="switch" aria-checked="${on}" aria-busy="${busy}" data-action="cm-squad" aria-label="${esc(label)}" ${pref && RT.saveCompanionSquad && !busy ? "" : "disabled"}></button></div>`;
  }
  async function cmToggleSquad() {
    const view=cm, pref=view?.data?.squad;
    if (!pref || view.squadSaving || !RT.saveCompanionSquad) return;
    view.squadSaving=true;renderCompanion();
    try {
      const saved=await RT.saveCompanionSquad({enabled:!pref.enabled,revision:pref.revision});
      if (cm!==view) return;
      view.data.squad=saved;
      cmMessage(saved.enabled?cmText("已保存，将在游戏地图就绪后恢复队伍","Saved. Your squad will return when the map is ready."):cmText("已关闭自动恢复","Automatic squad restoration is off."));
    } catch {
      if (cm===view) cmMessage(cmText("保存结果未确认，正在重新读取","Save result unconfirmed. Reloading the preference."));
    } finally {
      if (cm===view) {
        await cmLoad(view);
        view.squadSaving=false;
        if (cm===view) renderCompanion();
      }
    }
  }
  function companionGrabRow() {
    const state=S.companionGrabBlock || {}, label=cmText("禁用随从投技","Disable companion grabs");
    return `<div class="control-row${state.on ? " is-on" : ""}"><span class="control-icon">${icon("users")}</span>
      <div class="control-main"><div class="control-title">${label}</div><div class="control-desc">${cmText("限制随从发起新的抓取。已开始的动作会播完，处决使用独立设置。","Prevents new companion grabs. Moves in progress finish normally. Executions use their own settings.")}</div></div>
      <button type="button" class="switch" role="switch" aria-checked="${!!state.on}" aria-label="${label}" data-action="companion-grabs" ${!RT.online() || !state.supported || ui.busy.has("set_companion_grab_block") ? "disabled" : ""}></button></div>`;
  }
  function companionPassRow() {
    const h = S.companionPass || { supported: false, on: false }, busy = ui.busy.has("set_companion_passage"), shown = h.on && h.supported;
    const desc = !h.supported && RT.online() ? t("fun.old") : t(h.on ? "companion.pass.on" : "companion.pass.desc");
    return `<div class="control-row${shown ? " is-on" : ""}">
          <span class="control-icon">${icon("users")}</span>
          <div class="control-main"><div class="control-title">${esc(t("companion.pass"))}</div><div class="control-desc">${esc(desc)}</div></div>
          <button class="switch" type="button" role="switch" aria-checked="${h.on}" aria-busy="${busy}" data-action="companion-passage" aria-label="${esc(t("companion.pass"))}" ${RT.online() && h.supported && !busy ? "" : "disabled"}></button>
        </div>`;
  }
  function toggleCompanionPass() {
    const enabled = !(S.companionPass && S.companionPass.on);
    run("set_companion_passage", { payload: { enabled }, ok: () => t(enabled ? "toast.companionPass.on" : "toast.companionPass.off") });
  }
  // Whether companions also execute minions (set_companion_minion_executions, companion_executions.lua); off, minions stay the player's.
  function companionMinionExecRow() {
    const h = S.companionMinionExec || { supported: false, on: false }, busy = ui.busy.has("set_companion_minion_executions"), shown = h.on && h.supported;
    const desc = !h.supported && RT.online() ? t("fun.old") : t(h.on ? "companion.minionExec.on" : "companion.minionExec.desc");
    return `<div class="control-row${shown ? " is-on" : ""}">
          <span class="control-icon">${icon("swords")}</span>
          <div class="control-main"><div class="control-title">${esc(t("companion.minionExec"))}</div><div class="control-desc">${esc(desc)}</div></div>
          <button class="switch" type="button" role="switch" aria-checked="${h.on}" aria-busy="${busy}" data-action="companion-minion-executions" aria-label="${esc(t("companion.minionExec"))}" ${RT.online() && h.supported && !busy ? "" : "disabled"}></button>
        </div>`;
  }
  function toggleCompanionMinionExec() {
    const enabled = !(S.companionMinionExec && S.companionMinionExec.on);
    run("set_companion_minion_executions", { payload: { enabled }, ok: () => t(enabled ? "toast.companionMinionExec.on" : "toast.companionMinionExec.off") });
  }
  function toggleCompanionExec() {
    const enabled = !S.companionExec.on;
    run("set_companion_executions", { payload: { enabled }, ok: () => t(enabled ? "toast.companionExec.on" : "toast.companionExec.off") });
  }
  async function soloAgain() {
    const last = ui.lastSolo;
    if (!last || ui.busy.has("solo-again")) return;
    ui.busy.add("solo-again");
    try {
      const job = await run("clear_neutral");
      if (job?.status !== "succeeded") return;
      ui.roster.neutral = {};
      await summon(last.id, "neutral", last.count);
    } finally {
      ui.busy.delete("solo-again");
      renderSolo();
    }
  }
  // Summon difficulty (set_spawn_difficulty, spawn_difficulty.lua): units summoned from now on use the
  // chosen level's numbers through their own per-difficulty configs; FOLLOW keeps the game's level.
  const DIFFICULTIES = ["FOLLOW", "EASY", "NORMAL", "HARD", "NIGHTMARE"];
  const GAME_LEVELS = { Handicapped: "HANDICAPPED", Easy: "EASY", Normal: "NORMAL", Hard: "HARD", Nightmare: "NIGHTMARE" };
  const diffName = level => t("diff." + level);
  function renderDifficulty() {
    const el = $("#dock-diff");
    if (!el) return;
    const d = S.difficulty, online = RT.online(), busy = ui.busy.has("set_spawn_difficulty");
    const level = busy ? ui.diffWanted : d.level, game = GAME_LEVELS[d.game];
    const usable = online && d.supported && !busy;
    const desc = busy ? t("match.switching") : !online ? t("diff.desc.offline") : !d.supported ? t("diff.desc.old")
      : level === "FOLLOW" ? t("diff.desc.follow") : t("diff.desc.set", { name: diffName(level) });
    const label = v => (v === "FOLLOW" && game ? t("diff.followNow", { name: diffName(game) }) : diffName(v));
    const notes = [];
    if (usable && level !== "FOLLOW") notes.push(`<div class="match-note">${icon("info", "icon-sm")}<span>${esc(t("diff.note"))}</span></div>`);
    if (d.failures) notes.push(`<div class="match-warn">${icon("alert", "icon-sm")}<span>${esc(t("diff.failures", { n: d.failures }))}</span><button class="btn-link" type="button" data-action="open-history">${esc(t("history.open"))}</button></div>`);
    if (d.aiFailed) notes.push(`<div class="match-warn">${icon("alert", "icon-sm")}<span>${esc(t("diff.aiFailed"))}</span></div>`);
    else if (usable && level !== "FOLLOW" && d.skipped) notes.push(`<div class="match-note">${icon("info", "icon-sm")}<span>${esc(t("diff.skipped", { n: d.skipped }))}</span></div>`);
    el.innerHTML = `<div class="dock-title"><span id="diff-title">${esc(t("diff.title"))}</span></div>
      <select class="select diff-select" id="diff-select" aria-labelledby="diff-title" aria-describedby="diff-desc" ${usable ? "" : "disabled"}>${DIFFICULTIES.map(v => `<option value="${v}"${v === level ? " selected" : ""}>${esc(label(v))}</option>`).join("")}</select>
      <p class="diff-desc" id="diff-desc">${esc(desc)}</p>
      ${notes.join("")}
      ${levelBlock()}`;
  }
  // Summon level (set_spawn_level, home_levels.lua): each unit's own level in the game (HOME, the default), the level
  // of the map enemies near the player (HERE), or one level for every summon (CUSTOM).
  const LEVEL_MODES = ["HOME", "HERE", "CUSTOM"];
  const CYCLE_CHOICES = Array.from({ length: 8 }, (_, i) => "cycle." + i);
  function levelBlock() {
    const L = S.level, online = RT.online(), busy = ui.busy.has("set_spawn_level");
    const mode = ui.levelDraft || L.mode, usable = online && L.supported && !busy;
    const desc = !online ? t("diff.desc.offline") : !L.supported ? t("level.desc.old")
      : mode === "CUSTOM" && L.mode !== "CUSTOM" ? t("level.desc.customDraft") : t("level.desc." + mode, { n: L.custom });
    const last = online && S.difficulty.summonLevel != null ? `<p class="diff-desc diff-level">${esc(t("diff.level", { n: S.difficulty.summonLevel }))}</p>` : "";
    const custom = mode === "CUSTOM" ? `<div class="level-custom">
        <input class="stat-input" id="level-custom" type="text" inputmode="numeric" value="${esc(ui.levelCustom ?? L.custom ?? "")}" placeholder="1–${LEVEL_MAX}" aria-label="${esc(t("level.custom"))}" ${usable ? "" : "disabled"}>
        <button class="btn btn-secondary btn-sm" type="button" data-action="level-apply" ${usable ? "" : "disabled"}>${esc(t("level.apply"))}</button>
      </div>` : "";
    const cycle = L.cycle != null ? `<div class="dock-title level-title"><span id="spawn-cycle-title">${esc(t("cycle.title"))}</span></div>
      <select class="select diff-select" id="spawn-cycle" aria-labelledby="spawn-cycle-title" aria-describedby="spawn-cycle-help" ${usable && mode !== "CUSTOM" ? "" : "disabled"}>
        ${CYCLE_CHOICES.map((name, i) => `<option value="${i}"${L.cycle === i ? " selected" : ""}>${esc(t(name))}</option>`).join("")}
      </select>
      <p class="diff-desc" id="spawn-cycle-help">${mode === "CUSTOM" ? t("cycle.custom") : t("cycle.help")}</p>` : "";
    return `<div class="dock-title level-title"><span id="level-title">${esc(t("level.title"))}</span></div>
      <select class="select diff-select" id="level-mode" aria-labelledby="level-title" aria-describedby="level-desc" ${usable ? "" : "disabled"}>${LEVEL_MODES.map(v => `<option value="${v}"${v === mode ? " selected" : ""}>${esc(t("level.mode." + v))}</option>`).join("")}</select>
      ${custom}
      <p class="diff-desc" id="level-desc">${esc(desc)}</p>
      ${cycle}
      ${last}
      ${ui.levelError ? `<div class="inline-error">${icon("alert")}<span>${esc(ui.levelError)}</span></div>` : ""}`;
  }
  const LEVEL_MAX = 60;
  function setLevelMode(mode) {
    if (!LEVEL_MODES.includes(mode)) return;
    ui.levelError = "";
    // A custom level needs a number first; the choice waits in the box until the player applies one.
    if (mode === "CUSTOM" && S.level.custom == null) { ui.levelDraft = "CUSTOM"; renderDifficulty(); $("#level-custom")?.focus(); return; }
    ui.levelDraft = null;
    if (mode === S.level.mode) { renderDifficulty(); return; }
    sendLevel(mode, mode === "CUSTOM" ? S.level.custom : null);
  }
  function applyCustomLevel(text) {
    const n = Number(String(text ?? "").trim());
    if (!Number.isInteger(n) || n < 1 || n > LEVEL_MAX) { ui.levelError = t("level.bad", { max: LEVEL_MAX }); renderDifficulty(); return; }
    ui.levelError = "";
    ui.levelCustom = null;
    sendLevel("CUSTOM", n);
  }
  async function sendLevel(mode, level) {
    const job = await run("set_spawn_level", { payload: { mode, level },
      ok: () => ({ title: mode === "CYCLE" ? t("cycle.changed") + t(CYCLE_CHOICES[level])
        : t("toast.level.set", { name: mode === "CUSTOM" ? t("level.customN", { n: level }) : t("level.mode." + mode) }),
        body: t("toast.level.body") }) });
    if (job?.status === "succeeded") ui.levelDraft = null;
    renderDifficulty();
    renderSelection();
  }
  function setSpawnCycle(cycle) {
    if (!CYCLE_CHOICES[cycle] || S.level.cycle == null || cycle === S.level.cycle || S.level.mode === "CUSTOM") return;
    sendLevel("CYCLE", cycle);
  }
  // One place's label: the map and its part, the level, and how many of the game's spawners put the unit there.
  const levelPlace = o => [o.map, o.part].filter(Boolean).join(" ") || t("level.somewhere");
  const levelLabel = o => t("level.option", { place: levelPlace(o), n: o.level }) + (o.count > 1 ? " · " + t("level.spawners", { n: o.count }) : "");
  // The selected unit's level in HOME mode: the default place, or one the player picks from where the game puts it.
  function levelField(u) {
    const L = S.level;
    if (!RT.online() || !L.supported) return "";
    if (L.mode !== "HOME") return `<div class="level-line">${icon("info", "icon-sm")}<span>${esc(L.mode === "CUSTOM" ? t("level.now.CUSTOM", { n: L.custom }) : t("level.now.HERE"))}</span></div>`;
    const h = L.homes[u.id];
    if (!h || !h.options.length) return `<div class="level-line">${icon("info", "icon-sm")}<span>${esc(t("level.none"))}</span></div>`;
    const def = h.default != null ? h.options[h.default] : null, picked = h.picked ?? -1, busy = ui.busy.has("set_spawn_level");
    const options = [`<option value=""${picked < 0 ? " selected" : ""}>${esc(def ? t("level.default", { label: levelLabel(def) }) : t("level.defaultNone"))}</option>`,
      ...h.options.map((o, i) => `<option value="${o.level}"${i === picked ? " selected" : ""}>${esc(o.source === "picked" ? t("level.pickedOnly", { n: o.level }) : levelLabel(o))}</option>`)];
    return `<div class="field">
        <div class="field-label"><span id="home-level-label">${esc(t("level.home"))}</span><small>${esc(t("level.homeHelp"))}</small></div>
        <select class="select" id="home-level" data-id="${esc(u.id)}" aria-labelledby="home-level-label" ${busy ? "disabled" : ""}>${options.join("")}</select>
      </div>`;
  }
  async function setHomeLevel(id, value) {
    const u = byId.get(id), level = value === "" ? null : Number(value);
    const h = S.level.homes[id], picked = h && h.picked != null ? h.options[h.picked].level : null;
    if (!u || level === picked) return;
    await run("set_spawn_level", { payload: { mode: "UNIT", unit: id, level },
      ok: () => ({ title: t("toast.level.unit", { name: u.name, label: level == null ? t("level.backToDefault") : t("level.levelN", { n: level }) }), body: t("toast.level.body") }) });
    renderSelection();
  }
  function setDifficulty(level) {
    if (!DIFFICULTIES.includes(level) || level === S.difficulty.level) return;
    ui.diffWanted = level;
    run("set_spawn_difficulty", { payload: { difficulty: level }, ok: () => ({ title: level === "FOLLOW" ? t("toast.diff.follow") : t("toast.diff.set", { name: diffName(level) }), body: t("toast.diff.body") }) });
  }
  // The equal-stats card mirrors the stat_match_* status: baseline unit, its spawn stats, matched/failed counts.
  const fmtStat = n => new Intl.NumberFormat(locale(), { maximumFractionDigits: 1 }).format(n);
  // Spawn stats (set_stat_mode, stat_match.lua): the game's numbers, the first unit's (equal stats), or the
  // player's own values for the fields they fill in; empty fields keep the unit's own value.
  const STAT_CORE = [["Health_Max", "hp"], ["Shachi_Max", "shachi"], ["Attack", "atk"], ["ShachiAttack", "satk"]];
  // Every attribute of the game's attribute set (backend.py STAT_FIELDS, character_stats.lua Stats.allFields),
  // grouped for the dialog. A family group's rows are its seven multipliers.
  const STAT_PREFIXES = ["Amplification", "DealtVulnerabilityMultiplier", "DealtReductionMultiplier", "Resistance", "TakenAdditiveMultiplier", "TakenVulnerabilityMultiplier", "TakenReductionMultiplier"];
  const STAT_DAMAGE = ["Physical", "PhysicalSharp", "PhysicalBlunt", "Elemental", "Fire", "Toxin", "Ice", "Aqua", "Lightning", "Blood", "Chaos", "ImpactShachi", "ReflectShachi"];
  // Status buildup: Amplification_<family>, the other six <prefix>_<family>Accumulation.
  const STAT_BUILDUP = ["ElementalAccumulation", "Ignite", "Poison", "Frost", "Electrified", "Bleed", "BloodBurst", "Water"];
  const buildupField = (prefix, family) => prefix + "_" + (prefix === "Amplification" || family === "ElementalAccumulation" ? family : family + "Accumulation");
  const STAT_GROUPS = [
    { key: "core", fields: STAT_CORE.map(([f]) => f) },
    // Damage is worked out from these (stat_match.lua); the core four move them by the same ratio.
    { key: "lv1", fields: ["Health_Max_Lv1", "Shachi_Max_Lv1", "Attack_Lv1", "ShachiAttack_Lv1", "Infliction_Max_Lv1"] },
    { key: "health", fields: ["Health", "Health_Min", "Shield", "Shield_Max"] },
    { key: "shachi", fields: ["Shachi", "Shachi_Min", "ShachiRegen", "ShachiRegenCooldown", "HeavyAttack_ShachiCostReduction", "BreakDurationAdditionalMultiplier"] },
    { key: "defense", fields: [...STAT_PREFIXES.slice(3).map(p => p + "_Poise"), "Resistance_BreakDamageAdditionalMultiplier", ...STAT_PREFIXES.slice(4).map(p => p + "_BreakDamage"), ...STAT_PREFIXES.map(p => p + "_DefenceShachi")] },
    { key: "weapon", fields: ["Health", "Shachi", "Strength", "Ranged", "Magic", "Martial", "Summon"].map(w => "Resistance_ShachiWeapon" + w) },
    ...STAT_DAMAGE.map(family => ({ key: family, family, fields: STAT_PREFIXES.map(p => p + "_" + family) })),
    { key: "status", fields: ["Infliction_Max", "StatusInflictionDecrementRate", ...["Ignite", "Poison", "Frost", "Thunder", "Electrified", "Bleed", "BloodBurst", "Water"].map(x => x + "_Accumulation")] },
    ...STAT_BUILDUP.flatMap(family => [{ key: family, family, fields: STAT_PREFIXES.map(p => buildupField(p, family)) },
      // Frost buildup and frost duration are separate native attributes.
      ...(family === "Frost" ? [{ key: "FrostDuration", family: "FrostDuration", fields: STAT_PREFIXES.slice(3).map(p => p + "_FrostDuration") }] : [])]),
    { key: "ultimate", fields: ["UltimateCharge", "UltimateCharge_Max", "UltimateChargeCount", "UltimateChargeCount_Max", "UltimateChargeAdditiveRate", "UltimateChargeGainRateMultiplier", "SpiritShadow", "SpiritShadow_Max", "Awakening", "Awakening_Max"] },
    { key: "execution", fields: ["ExecutionExecutorNormalHealthThreshold", "ExecutionExecutorBreakHealthThreshold", "ExecutionTargetNormalHealthThreshold", "ExecutionTargetBreakHealthThreshold"] },
    { key: "movement", fields: ["WalkSpeed", "JogSpeed", "SprintSpeed", "CrouchSpeed", "FinalWalkSpeed"] },
    { key: "other", fields: ["Level", "MindDustAdditiveMultiplier", "PowerScore", "XP", "Coin", "Corrosion"] },
  ];
  const groupHeading = g => g.family ? "stats.family." + g.family : "stats.group." + g.key;
  // field -> [heading key or null, own key]: "family · multiplier", or a name of its own.
  const STAT_META = new Map();
  for (const g of STAT_GROUPS) for (const field of g.fields) {
    const core = STAT_CORE.find(([f]) => f === field);
    const multiplier = field.match(/^([A-Za-z]+)_(Poise|BreakDamage|DefenceShachi)$/);
    const weapon = field.match(/^Resistance_ShachiWeapon(\w+)$/);
    const buildup = field.match(/^(\w+)_Accumulation$/);
    STAT_META.set(field, core ? [null, "stats.core." + core[1]]
      : g.family ? [groupHeading(g), "stats.prefix." + field.split("_")[0]]
      : field === "Resistance_BreakDamageAdditionalMultiplier" ? ["stats.family.BreakDamage", "stats.prefix.Resistance"]
      : multiplier ? ["stats.family." + multiplier[2], "stats.prefix." + multiplier[1]]
      : weapon ? ["stats.group.weapon", "stats.weapon." + weapon[1]]
      : buildup ? ["stats.family." + buildup[1], "stats.current"]
      : [null, "stats.field." + field]);
  }
  function statLabel(field) {
    const [head, own] = STAT_META.get(field) || [null, null];
    if (!own) return field;
    return head ? t(head) + " · " + t(own) : t(own);
  }
  function statValueError(field, n) {
    if (!Number.isFinite(n) || Math.abs(n) > 1e9) return t("stats.invalid", {name: statLabel(field)});
    if (["Health", "Health_Max", "Shachi_Max", "Attack"].includes(field) && n <= 0) return t("stats.positive", {name: statLabel(field)});
    if (["Shachi", "ShachiAttack"].includes(field) && n < 0) return t("stats.nonneg", {name: statLabel(field)});
    return "";
  }
  window.PGStatLabels = {label: statLabel, groups: STAT_GROUPS, heading: g => t(groupHeading(g)), valueError: statValueError};
  // In its own family's group a row needs only the multiplier's name.
  const rowLabel = (field, g) => { const [head, own] = STAT_META.get(field); return head && head === groupHeading(g) ? t(own) : statLabel(field); };
  // Two sets of spawn stats share this form: the arena's, and the companions' own.
  const statSet = set => set === "companion"
    ? { action: "set_companion_stats", state: S.companionStats, load: () => RT.companionStats(), render: () => { renderCompanion(); if (cm?.tab==="recovery") cmDraw(); }, toasts: "toast.companionStats." }
    : { action: "set_stat_mode", state: S.statMatch, load: () => RT.statSettings(), render: renderMatch, toasts: "toast.stats." };
  // The draft the player edits: every saved value, as text; empty means "keep the unit's own".
  function statDraft(set = "arena") {
    if (!ui.statDrafts[set]) ui.statDrafts[set] = Object.fromEntries(Object.entries(statSet(set).state.values || {}).map(([k, v]) => [k, String(v)]));
    return ui.statDrafts[set];
  }
  function statRetry(set) {
    return '<p role="status">'+esc(cmText("属性读取失败","Could not load stats"))+' <button type="button" class="btn btn-secondary btn-sm" data-action="stats-retry" data-set="'+set+'">'+esc(cmText("重新读取","Retry"))+'</button></p>';
  }
  function loadStatValues(set = "arena") {
    if (ui.statPending[set]) return ui.statPending[set];
    ui.statLoadError[set]=false;
    const st = statSet(set), before = { ...ui.statDrafts[set] };
    async function load() {
      try {
        const saved = await st.load(); st.state.values = saved.values || {};
        const edited = Object.entries(ui.statDrafts[set] || {}).filter(([k,v]) => before[k] !== v);
        if (!Object.keys(before).length) {
          const values=Object.entries(st.state.values).map(([key,v])=>[key,String(v)]);
          ui.statDrafts[set]=Object.assign(Object.fromEntries(values),Object.fromEntries(edited));
        }
        ui.statLoaded[set]=true;
        return true;
      } catch {
        ui.statLoaded[set]=false; ui.statLoadError[set]=true;
        return false;
      }
    }
    ui.statPending[set]=load().finally(()=>{ delete ui.statPending[set]; });
    return ui.statPending[set];
  }
  // Numbers from the draft; null with a reason when a field cannot be sent.
  function statValues(set = "arena") {
    const values = {};
    for (const [field, text] of Object.entries(statDraft(set))) {
      const raw = String(text).trim();
      if (!raw) continue;
      const n = Number(raw);
      const error = statValueError(field, n);
      if (error) return [null, error];
      values[field] = n;
    }
    return Object.keys(values).length ? [values] : [null, t("stats.empty")];
  }
  async function setStatMode(mode, set = "arena") {
    const st = statSet(set);
    if (mode === "custom") {
      // Saved values switch at once; with none yet the form opens and Apply switches.
      if (!st.state.customCount) { ui.statTab[set] = "custom"; await loadStatValues(set); st.render(); return; }
      if (!await loadStatValues(set)) { ui.statTab[set]="custom"; st.render(); return; }
      const [values] = statValues(set);
      if (!values) { ui.statTab[set] = "custom"; st.render(); return; }
      return applyStats(values, set);
    }
    ui.statTab[set] = null;
    run(st.action, { payload: { mode }, ok: () => ({ title: t(st.toasts + mode), body: t("toast.stats.body") }) });
  }
  async function applyStats(values, set = "arena") {
    if (!values) {
      const [checked, why] = statValues(set);
      if (!checked) { toast({ kind: "error", title: why }); return; }
      values = checked;
    }
    const st = statSet(set);
    const job = await run(st.action, { payload: { mode: "custom", values }, ok: () => ({ title: t(st.toasts + "custom", { n: Object.keys(values).length }), body: t("toast.stats.body") }) });
    if (job?.status === "succeeded") { ui.statTab[set] = null; statSet(set).state.values = values; ui.statDrafts[set] = null; st.render(); renderSelection(); }
  }
  function statGroupsHTML(set) {
    const draft = statDraft(set);
    const filled = f => String(draft[f] ?? "").trim() !== "";
    return STAT_GROUPS.map(g => `<details class="stat-group" data-group="${g.key}" ${g.key === "core" || g.fields.some(filled) ? "open" : ""}>
      <summary><span class="stat-group-name">${esc(t(groupHeading(g)))}</span><span class="stat-group-count">${g.fields.filter(filled).length}/${g.fields.length}</span>${icon("chevron-down", "chev")}</summary>
      ${g.fields.map(field => `<label class="stat-row" data-search="${esc((statLabel(field) + " " + field).toLowerCase())}"><span class="stat-row-name">${esc(rowLabel(field, g))}<small class="mono">${esc(field)}</small></span>
        <input class="stat-input" type="text" inputmode="decimal" data-field="${field}" value="${esc(draft[field] ?? "")}" placeholder="${esc(t("stats.placeholder"))}" aria-label="${esc(statLabel(field))}"></label>`).join("")}</details>`).join("");
  }
  function statsDialog(set = "arena") {
    ui.statDialogSet = set;
    if (set==="companion") { cmOpen("recovery");return; }
    const groups=statGroupsHTML(set);
    openDialog("stats", `<div class="dialog-head"><span class="row-icon">${icon("sliders")}</span><h2 id="dlg-title">${esc(t(set === "companion" ? "companion.statsDialog" : "stats.dialog.title"))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body"><p class="stat-dialog-desc">${esc(t("stats.dialog.desc"))}</p>
        <input class="stat-filter" type="search" placeholder="${esc(t("stats.filter"))}" aria-label="${esc(t("stats.filter"))}">
        ${groups}<p class="stat-filter-none" hidden>${esc(t("stats.filter.none"))}</p></div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="stats-clear">${esc(t("stats.dialog.clear"))}</button><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.cancel"))}</button><button class="btn btn-primary" type="button" data-action="stats-save" data-autofocus>${esc(t("stats.dialog.save"))}</button></div>`);
  }
  // AI 行为参数 (set_ai_params, ai_params.lua): blank keeps what the game gave each unit.
  const AI_GROUPS = ["attack", "range", "movement", "defense"];
  // Native attack decisions and incoming-attack reactions are separate. Within a reaction, weights compete.
  const AI_PRESET = {
    attack: {
      "近距离进攻概率": 1, "中距离进攻概率": 1, "远距离进攻概率": 1, "目标在受击状态进攻概率": 1, "咋呼概率": 0,
      "重新规划-进攻欲望": 1, "重新规划-起攻权重": 120, "重新规划-摸奖权重": 150, "重新规划-牵制权重": 100,
      "重新规划-打差合概率": 1, "事件反应-打差合概率": 1, "事件反应-反蓄力动作概率": 1,
      "autocombo权重": 200, "非autocombo权重": 300, "重新规划-全部攻击距离不满足时保底起攻": 1,
    },
    range: {
      "进攻-起攻最大距离": 9999, "进攻-摸奖最小距离": 0, "进攻-摸奖最大距离": 1400, "进攻-牵制最小距离": 500,
      "重新规划-差合最小距离": 0, "重新规划-差合最大距离": 1400, "尝试远程攻击的距离": 2000, "格挡后-反击距离": 800,
    },
    movement: {
      // Native median distance bands leave room for close footwork before returning to attack.
      "立回-退出立回距离": 400, "立回-近距离分界线": 700, "立回-远距离分界线": 1200, "立回-超远距离分界线": 2500,
      "立回-近距离二人转权重": 100, "立回-近距离远离权重": 0, "立回-近距离闪避权重": 500,
      "立回-中距离二人转权重": 0, "立回-中距离靠近权重": 100, "立回-中距离远离权重": 0, "立回-中距离闪避权重": 300,
      "立回-远距离二人转权重": 0, "立回-远距离靠近权重": 200,
      "立回-近距离二人转最小持续时间": 0.5, "立回-近距离二人转最大持续时间": 1,
      "立回-中距离二人转最小持续时间": 0.5, "立回-中距离二人转最大持续时间": 1,
      "立回-远距离二人转最小持续时间": 0.2, "立回-远距离二人转最大持续时间": 0.8,
    },
    defense: {
      "玩家开始近战攻击-格挡权重": 100, "玩家开始近战攻击-闪避权重": 200, "玩家开始近战攻击-无行为权重": 0, "玩家开始近战攻击-针对动作权重": 100,
      "玩家开始近战攻击-格挡距离": 1500, "玩家开始近战攻击-闪避距离": 1200, "闪避敌人近战攻击的距离": 1200,
      "远程攻击发射-格挡权重": 100, "远程攻击发射-闪避权重": 500, "远程攻击发射-无行为权重": 0, "远程攻击发射-针对动作权重": 100, "无视子弹开始事件": 0,
      "玩家靠近-抢招权重": 50, "玩家靠近-闪避后撤权重": 50, "玩家靠近-无行为权重": 0,
      "受击-转格挡概率": 1, "受击-允许转格挡计数": 1, "受击-正面脱离计数": 1, "受击-背面脱离计数": 1,
      "重新规划-不进攻时闪避概率": 1, "重新规划-不进攻时闪避最大距离": 300, "玩家开始远程攻击-反制概率": 1, "减帧时允许格挡": 1,
    },
  };
  const aiLabel = p => p.label[I18N.lang] || p.label.en || p.label.zh;
  const aiTip = p => p.tip[I18N.lang] || p.tip.en || p.tip.zh;
  function aiUnit(p) {
    if (p.unit === "cm" && p.range == null) return t("ai.unit.cmScale");
    return t("ai.unit." + p.unit, { range: p.range });
  }
  let aiRead = null;
  const aiScope = () => JSON.stringify([RT.online(), S.arenaRosterSession || "", S.poolStatus?.scope || ""]);
  function loadAiValues(retry = false) {
    const scope = aiScope();
    if (!RT.online()) return Promise.resolve(false);
    if (aiRead?.scope === scope && (aiRead.pending || aiRead.ready || !retry))
      return aiRead.pending || Promise.resolve(aiRead.ready);
    const read = {scope, ready:false, error:""};
    aiRead = read;
    read.pending = Promise.resolve().then(() => RT.aiParams()).then(reply => {
      if (aiRead !== read || scope !== aiScope()) return false;
      const values = reply?.values;
      if (!values || typeof values !== "object" || Array.isArray(values) || !Object.values(values).every(Number.isFinite))
        throw new Error(t("ai.readFailed"));
      ui.aiValues = values;
      read.ready = true;
      return true;
    }).catch(error => {
      read.error = error.detail || error.message || t("ai.readFailed");
      return false;
    }).finally(() => { read.pending = null; if (aiRead === read) renderAi(); });
    return read.pending;
  }
  async function openAi() {
    const scope = aiScope(), previousDialog = dlg;
    if (!await loadAiValues(true) || scope !== aiScope() || dlg !== previousDialog || ui.page !== "arena") return;
    if (ui.aiDraftScope !== scope || !ui.aiKeepDraft) ui.aiDraft = null;
    ui.aiDraftScope = scope;
    ui.aiKeepDraft = false;
    aiDialog();
  }
  function aiDialog() {
    ui.aiDraft = ui.aiDraft || Object.fromEntries(Object.entries(ui.aiValues || {}).map(([k, v]) => [k, String(v)]));
    const draft = ui.aiDraft, list = window.PG_AI_PARAMS || [];
    const filled = p => String(draft[p.name] ?? "").trim() !== "";
    const groups = AI_GROUPS.map(g => {
      const rows = list.filter(p => p.group === g);
      return `<details class="stat-group" data-group="${g}" ${g === "attack" || rows.some(filled) ? "open" : ""}>
        <summary><span class="stat-group-name">${esc(t("ai.group." + g))}</span><span class="stat-group-count">${rows.filter(filled).length}/${rows.length}</span>${icon("chevron-down", "chev")}</summary>
        ${rows.map(p => `<label class="stat-row" data-search="${esc((aiLabel(p) + " " + aiTip(p) + " " + p.name).toLowerCase())}"><span class="stat-row-name"><span class="ai-row-title"><span class="ai-tip" title="${esc(aiTip(p))}" aria-label="${esc(aiTip(p))}">${icon("info", "icon-sm")}</span><span>${esc(aiLabel(p))}</span></span><small class="mono">${esc(aiUnit(p))}</small></span>
          <input class="stat-input ai-input" type="text" inputmode="decimal" data-field="${esc(p.name)}" value="${esc(draft[p.name] ?? "")}" placeholder="${esc(t("stats.placeholder"))}" aria-label="${esc(aiLabel(p))}"></label>`).join("")}
      </details>`;
    }).join("");
    openDialog("ai", `<div class="dialog-head"><span class="row-icon">${icon("sliders")}</span><h2 id="dlg-title">${esc(t("ai.dialog.title"))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body"><p class="stat-dialog-desc">${esc(t("ai.dialog.desc"))}</p>
        <p class="field-hint">${esc(t("ai.maxPresetHint"))}</p>
        <div class="stat-actions ai-presets"><button class="btn btn-secondary btn-sm" type="button" data-action="ai-preset" title="${esc(t("ai.preset.tip"))}">${esc(t("ai.preset"))}</button>${AI_GROUPS.map(g => `<button class="btn btn-ghost btn-sm" type="button" data-action="ai-preset" data-group="${g}" title="${esc(t("ai.preset." + g + ".tip"))}">${esc(t("ai.preset." + g))}</button>`).join("")}</div>
        <input class="stat-filter" type="search" placeholder="${esc(t("stats.filter"))}" aria-label="${esc(t("stats.filter"))}">
        ${groups}<p class="stat-filter-none" hidden>${esc(t("stats.filter.none"))}</p></div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="ai-clear">${esc(t("stats.dialog.clear"))}</button><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.cancel"))}</button><button class="btn btn-primary" type="button" data-action="ai-save">${esc(t("ai.save"))}</button></div>`);
  }
  async function saveAi() {
    const scope = aiScope(), editor = dlg;
    if (ui.busy.has("set_ai_params")) return;
    if (ui.aiDraftScope !== scope || aiRead?.scope !== scope || !aiRead.ready || !RT.online()) {
      toast({kind:"warning", title:t("ai.readFailed"), body:t("ai.reopen")});
      if (ui.aiDraftScope === scope) await loadAiValues(true);
      return;
    }
    const values = {}, kinds = new Map((window.PG_AI_PARAMS || []).map(p => [p.name, p]));
    for (const [name, text] of Object.entries(ui.aiDraft || {})) {
      const raw = String(text).trim();
      if (!raw) continue;
      const number = Number(raw), p = kinds.get(name);
      if (!p || !Number.isFinite(number) || (p.kind === "bool" && number !== 0 && number !== 1) || (p.kind === "int" && !Number.isInteger(number))) {
        toast({ kind: "error", title: t("ai.invalid", { name: p ? aiLabel(p) : name }) });
        return;
      }
      values[name] = number;
    }
    const draft = {...ui.aiDraft}, baseline = {...ui.aiValues}, count = Object.keys(values).length;
    const job = await run("set_ai_params", { payload: { values }, ok: () => ({ title: count ? t("toast.ai.saved", { n: count }) : t("toast.ai.cleared"), body: t("toast.ai.body") }) });
    if (scope !== aiScope()) return;
    if (job?.status === "succeeded") {
      ui.aiValues = values;
      if (JSON.stringify(draft) === JSON.stringify(ui.aiDraft)) {
        ui.aiDraft = null;
        if (dlg === editor) closeDialog();
      }
    } else {
      ui.aiKeepDraft = true;
      if (job?.status === "uncertain") {
        aiRead = null;
        if (await loadAiValues() && ui.aiDraftScope === scope && scope === aiScope() && ui.aiDraft) {
          // Refresh untouched fields without replacing edits made during the request.
          for (const key of new Set([...Object.keys(baseline), ...Object.keys(ui.aiValues)])) {
            if (String(ui.aiDraft[key] ?? "") !== String(baseline[key] ?? "")) continue;
            if (Object.hasOwn(ui.aiValues, key)) ui.aiDraft[key] = String(ui.aiValues[key]);
            else delete ui.aiDraft[key];
          }
          if (dlg === editor && dlg?.kind === "ai") {
            for (const input of dlg.wrap.querySelectorAll(".ai-input")) input.value = ui.aiDraft[input.dataset.field] ?? "";
          }
        }
      }
    }
    renderAi();
  }
  function renderAi() {
    const el = $("#dock-ai");
    if (!el) return;
    if (!RT.online()) aiRead = null;
    else if (aiRead?.scope !== aiScope()) loadAiValues();
    const count = Object.keys(ui.aiValues || {}).length, busy = ui.busy.has("set_ai_params");
    const summary = aiRead?.pending ? t("ai.reading") : aiRead?.error ? t("ai.readFailed") : t(count && aiRead?.ready ? "ai.count" : "ai.count.none", { n: count });
    el.innerHTML = `<div class="dock-head"><h3 id="ai-title">${esc(t("ai.title"))}</h3></div>
      <p class="muted" style="font-size:12.5px;margin:0 0 8px">${esc(summary)}</p>
      <p class="field-hint">${esc(t("ai.maxPresetHint"))}</p>
      <button class="btn btn-secondary btn-sm" type="button" data-action="ai-open" ${RT.online() && !busy && !aiRead?.pending ? "" : "disabled"}>${icon("sliders", "icon-sm")}${esc(t(aiRead?.error ? "common.retry" : "ai.edit"))}</button>
      <div class="control-row${S.combo?.on ? " is-on" : ""}" style="margin-top:10px">
        <span class="control-icon">${icon("swap")}</span>
        <div class="control-main"><div class="control-title">${esc(t("ai.combo"))}</div><div class="control-desc">${esc(t("ai.combo.desc"))}</div></div>
        <button class="switch" type="button" role="switch" aria-checked="${!!S.combo?.on}" data-action="boss-combos" aria-label="${esc(t("ai.combo"))}" ${RT.online() && S.combo?.supported && !ui.busy.has("set_boss_combos") ? "" : "disabled"}></button>
      </div>${offCombatRegenRow()}`;
  }
  function offCombatRegenRow() {
    const h = S.offCombatRegen || {}, busy = ui.busy.has("set_offcombat_regen");
    const description = t(!RT.online() ? "offcombatRegen.offline" : !h.supported ? "offcombatRegen.unsupported"
      : h.on && h.state === "failed" ? "offcombatRegen.failed"
      : h.on && h.state === "waiting" ? "offcombatRegen.waiting"
      : h.on ? "offcombatRegen.on" : "offcombatRegen.off");
    return `<div class="control-row${h.on ? " is-on" : ""}" style="margin-top:10px">
      <span class="control-icon">${icon("shield")}</span><div class="control-main"><div class="control-title">${esc(t("offcombatRegen.title"))}</div><div class="control-desc">${esc(description)}</div></div>
      <button class="switch" type="button" role="switch" aria-checked="${!!h.on}" aria-busy="${busy}" data-action="offcombat-regen" aria-label="${esc(t("offcombatRegen.title"))}" title="${esc(t("offcombatRegen.tip"))}" ${RT.online() && h.supported && !busy ? "" : "disabled"}></button></div>`;
  }
  // Status updates re-render a card; this keeps the field being typed in.
  function keepTyping(el) {
    const active = document.activeElement;
    const typing = el.contains(active) && active.classList.contains("stat-input") ? { field: active.dataset.field, start: active.selectionStart, end: active.selectionEnd } : null;
    return () => {
      const again = typing && el.querySelector(`.stat-input[data-field="${typing.field}"]`);
      if (again) { again.focus(); again.setSelectionRange(typing.start, typing.end); }
    };
  }
  // The custom form of either set: the four main values, the rest in the dialog.
  function statForm(set, busy, usable) {
    const m = statSet(set).state, own = set === "companion", tag = own ? ' data-set="companion"' : "", draft = statDraft(set);
    const others = Object.keys(draft).filter(f => !STAT_CORE.some(([c]) => c === f) && String(draft[f]).trim()).length;
    const applied = m.customized ? t(own ? "companion.statsApplied" : "stats.applied", { n: m.customized }) : t(own ? "companion.statsApplied.none" : "stats.applied.none");
    return `<div class="match-card stat-card">
        <div class="stat-grid">${STAT_CORE.map(([field, key]) => `<label class="stat-field"><span>${esc(t("stats.core." + key))}</span>
          <input class="stat-input" type="text" inputmode="decimal"${tag} data-field="${field}" value="${esc(draft[field] ?? "")}" placeholder="${esc(t("stats.placeholder"))}" ${busy ? "disabled" : ""}></label>`).join("")}</div>
        <div class="stat-actions"><button class="btn-link" type="button" data-action="stats-all"${tag}>${icon("sliders", "icon-sm")}${esc(others ? t("stats.all.more", { n: others }) : t("stats.all"))}</button>
          <button class="btn btn-primary btn-sm" type="button" data-action="stats-apply"${tag} ${usable ? "" : "disabled"}>${esc(t("stats.apply"))}</button></div>
        ${m.mode === "custom" ? `<div class="match-foot">${icon("check-circle", "icon-sm")}<span>${esc(applied)}</span></div>` : ""}
        ${m.rejected.length && m.mode === "custom" ? `<div class="match-warn">${icon("alert", "icon-sm")}<span>${esc(t("stats.rejected", { n: m.rejectedCount || m.rejected.length, names: m.rejected.slice(0, 4).map(statLabel).join("、") + (m.rejected.length > 4 ? "…" : "") }))}</span></div>` : ""}
        ${m.failures && m.mode === "custom" ? `<div class="match-warn">${icon("alert", "icon-sm")}<span>${esc(t("match.failures", { n: m.failures }))}</span><button class="btn-link" type="button" data-action="open-history">${esc(t("history.open"))}</button></div>` : ""}
        <p class="stat-note">${esc(t(own ? "companion.statsNote" : "stats.note"))}</p>
      </div>`;
  }
  function renderMatch() {
    renderAi();
    const el = $("#dock-match");
    if (!el) return;
    const m = S.statMatch, online = RT.online(), busy = ui.busy.has("set_stat_mode") || ui.busy.has("toggle_stat_match");
    if (ui.statTab.arena && ui.statTab.arena === m.mode) ui.statTab.arena = null;
    const tab = ui.statTab.arena || m.mode;
    const usable = online && !busy && m.modeSupported;
    const desc = busy ? t("match.switching") : !online ? t("match.desc.offline") : !m.modeSupported ? t("fun.old")
      : tab === "match" ? t("match.desc.on") : tab === "custom" ? t("stats.desc.custom") : t("stats.desc.game");
    const seg = `<div class="seg stat-seg" role="radiogroup" aria-labelledby="match-title">${["game", "match", "custom"].map(mode =>
      `<button class="seg-btn" type="button" role="radio" aria-checked="${tab === mode}" data-action="stats-mode" data-mode="${mode}" ${usable ? "" : "disabled"}>${esc(t("stats.mode." + mode))}</button>`).join("")}</div>`;
    if (tab === "custom" && online && m.modeSupported && !ui.statLoaded.arena && !ui.statPending.arena && !ui.statLoadError.arena) loadStatValues().then(renderMatch);
    const restoreTyping = keepTyping(el);
    let card = "";
    if (tab === "custom" && online && m.modeSupported) {
      card = ui.statLoadError.arena ? statRetry("arena") : statForm("arena", busy, usable);
    } else if (m.mode === "match" && tab === "match" && online && !busy) {
      const base = m.baseline && byId.get(m.baseline.id);
      const failures = m.failures
        ? `<div class="match-warn">${icon("alert", "icon-sm")}<span>${esc(t("match.failures", { n: m.failures }))}</span><button class="btn-link" type="button" data-action="open-history">${esc(t("history.open"))}</button></div>`
        : "";
      const stats = base ? [["hp", m.baseline.hp], ["shachi", m.baseline.shachi], ["atk", m.baseline.atk], ["satk", m.baseline.satk]] : [];
      card = base
        ? `<div class="match-card">
            <div class="match-base">
              <span class="avatar sp-${base.species}${base.boss ? " is-boss" : ""}${artClass(base)}">${avatarArt(base)}<span class="avatar-initial" aria-hidden="true">${esc(base.initial)}</span></span>
              <div class="match-base-main"><div class="match-base-name">${esc(base.name)}</div><div class="match-base-sub">${esc(t("match.baseline.sub"))}</div></div>
              <span class="chip chip-green">${icon("scale")}${esc(t("match.baseline"))}</span>
            </div>
            <dl class="match-stats">${stats.map(([k, v]) => `<div><dt>${esc(t("match.stat." + k))}</dt><dd>${esc(fmtStat(v))}</dd></div>`).join("")}</dl>
            <div class="match-foot">${icon("check-circle", "icon-sm")}<span>${esc(m.matched ? t("match.matched", { n: m.matched }) : t("match.matched.none"))}</span></div>
            ${failures}
          </div>`
        : `<div class="match-card is-waiting">
            <div class="match-base">
              <span class="match-slot">${icon("scale")}</span>
              <div class="match-base-main"><div class="match-base-name">${esc(t("match.waiting.title"))}</div><div class="match-base-sub">${esc(t("match.waiting.body"))}</div></div>
            </div>
            ${m.reset ? `<div class="match-note">${icon("refresh", "icon-sm")}<span>${esc(t("match.waiting.reset"))}</span></div>` : ""}
            ${failures}
          </div>`;
    }
    el.innerHTML = `<div class="dock-title"><span id="match-title">${esc(t("stats.title"))}</span><button class="title-link" type="button" data-action="match-rules">${icon("help", "icon-sm")}${esc(t("match.rules"))}</button></div>
      ${seg}
      <p class="diff-desc">${esc(desc)}</p>
      ${card}`;
    restoreTyping();
  }
  function matchRulesDialog() {
    const rules = (prefix, n) => `<ol class="rule-list">${Array.from({ length: n }, (_, i) => `<li>${esc(t(prefix + (i + 1)))}</li>`).join("")}</ol>`;
    openDialog("match", `<div class="dialog-head"><span class="row-icon">${icon("scale")}</span><h2 id="dlg-title">${esc(t("stats.rules.title"))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body">
        <h3 class="rule-head">${esc(t("stats.mode.game"))}</h3><p class="rule-text">${esc(t("stats.rules.game"))}</p>
        <h3 class="rule-head">${esc(t("stats.mode.match"))}</h3>${rules("match.rules.", 8)}
        <h3 class="rule-head">${esc(t("stats.mode.custom"))}</h3>${rules("stats.rules.custom.", 7)}
      </div>
      <div class="dialog-foot"><button class="btn btn-primary" type="button" data-action="dialog-close" data-autofocus>${esc(t("common.gotIt"))}</button></div>`, "dialog-sm");
  }
  // What equal stats did to a batch, read from the status change the same way the real panel will.
  function matchNote(before, n) {
    const m = S.statMatch, base = m.baseline && byId.get(m.baseline.id);
    if (m.mode !== "match" || !base) return "";
    if (!before.baseline) return n > 1 ? t("toast.summon.baselineMore", { n: n - 1 }) : t("toast.summon.baseline");
    return m.matched > before.matched ? t("toast.summon.matched", { name: base.name }) : "";
  }
  function rosterAvailable() {
    return RT.ready() && S.arenaRosterRevision != null;
  }

  function rosterUnitId(unit) {
    return unit.path.split("/").pop().split(".")[0];
  }

  function arenaRosterHTML(view) {
    const data = view.data, current = data?.ready && data.session === S.arenaRosterSession;
    const editable = current && data.editable && S.fight !== "fighting";
    const units = current ? data.units.filter(unit => unit.team === view.team && !view.removed.has(unit.id)) : [];
    const tabs = ["blue", "red"].map(team => `<button class="seg-btn" type="button" aria-pressed="${team === view.team}" data-action="arena-roster-team" data-team="${team}"><span class="team-dot" style="background:var(--${team})"></span>${esc(teamName(team))}</button>`).join("");
    const rows = units.map(unit => {
      const item = byId.get(rosterUnitId(unit)), name = item?.name || rosterUnitId(unit);
      const label = name + " #" + unit.ordinal;
      const health = unit.hp == null ? "" : " · " + t("field.rosterHP", { n: fmtNum(unit.hp) });
      const state = t("field.rosterState." + unit.state);
      return `<div class="arena-roster-row">
        <span class="avatar sp-${item?.species || "GuaiMian"}${item ? artClass(item) : ""}">${item ? avatarArt(item) : ""}<span class="avatar-initial" aria-hidden="true">${esc(item?.initial || "?")}</span></span>
        <div class="row-main"><div class="row-title">${esc(label)}</div><div class="row-desc">${esc(state + health)}</div></div>
        <button class="btn btn-secondary btn-sm arena-remove" type="button" data-action="arena-roster-remove" data-id="${esc(unit.id)}" aria-label="${esc(t("field.rosterRemoveNamed", { name: label }))}" ${editable && !view.pending ? "" : "disabled"}>${esc(t(view.pending === unit.id ? "field.rosterRemoving" : "field.rosterRemove"))}</button>
      </div>`;
    }).join("");
    const unavailable = view.error ? "field.rosterReadFailed" : data ? "field.rosterWaiting" : "field.rosterLoading";
    const retry = view.error || (data && !current);
    return `<div class="dialog-head"><h2 id="dlg-title">${esc(t("field.rosterManage"))}</h2>
        <button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body arena-roster-body">
        <div class="seg arena-roster-tabs" role="group" aria-label="${esc(t("field.rosterTeam"))}">${tabs}</div>
        ${current ? `<p class="muted arena-roster-note">${esc(t(editable ? "field.rosterScope" : "field.rosterReadOnly"))}</p>
          ${rows ? `<div class="arena-roster-list">${rows}</div>` : `<p class="arena-roster-empty">${esc(t("field.emptySide"))}</p>`}`
          : `<p class="arena-roster-empty">${esc(t(unavailable))}</p>${retry ? `<button type="button" class="btn btn-secondary btn-sm" data-action="arena-roster-retry">${esc(t("field.rosterRetry"))}</button>` : ""}`}
        <div class="arena-roster-feedback" role="status">${esc(view.feedback)}</div>
      </div>`;
  }

  function drawArenaRoster(view) {
    if (view !== arenaRosterView || dlg?.kind !== "arena-roster") return;
    const scroll = $("#dialog .dialog-body")?.scrollTop || 0;
    const active = document.activeElement;
    const action = active?.dataset.action, id = active?.dataset.id, side = active?.dataset.team;
    setDialog(arenaRosterHTML(view));
    const target = action === "arena-roster-remove" && id
      ? $("#dialog [data-id='" + CSS.escape(id) + "']:not(:disabled)") || $("#dialog .arena-roster-tabs [aria-pressed='true']")
      : action === "arena-roster-team" && side ? $("#dialog .arena-roster-tabs [data-team='" + side + "']")
      : action === "dialog-close" ? $("#dialog [data-action='dialog-close']") : null;
    target?.focus({ preventScroll: true });
    $("#dialog .dialog-body").scrollTop = scroll;
  }

  function loadArenaRoster(view) {
    if (!view || view !== arenaRosterView || !RT.arenaRoster) return;
    view.needsRead = true;
    if (view.reading) return view.reading;
    async function refresh() {
      while (view.needsRead && view === arenaRosterView) {
        view.needsRead = false;
        try {
          const data = await RT.arenaRoster();
          if (view !== arenaRosterView) return;
          if (view.session !== data.session) {
            view.session = data.session;
            view.feedback = "";
            view.removed.clear();
          }
          if (!view.error && view.data?.session === data.session && view.data?.revision === data.revision
            && view.data?.ready === data.ready && view.lastFight === S.fight) continue;
          view.data = data;
          view.lastFight = S.fight;
          view.error = false;
        } catch {
          if (view !== arenaRosterView) return;
          view.data = null;
          view.error = true;
        }
        drawArenaRoster(view);
      }
    }
    view.reading = refresh().finally(() => { view.reading = null; });
    return view.reading;
  }

  function openArenaRoster(team) {
    if (!rosterAvailable() || !["blue", "red"].includes(team)) return;
    const view = { team, origin: team, data: null, pending: null, removed: new Set(), feedback: "" };
    openDialog("arena-roster", arenaRosterHTML(view), "dialog-wide");
    arenaRosterView = view;
    loadArenaRoster(view);
  }

  async function removeArenaRosterUnit(id) {
    const view = arenaRosterView;
    const data = view?.data;
    if (!data?.ready || !data.editable || view.pending || data.session !== S.arenaRosterSession || S.fight === "fighting") return;
    const unit = data.units.find(row => row.id === id && row.team === view.team && !view.removed.has(id));
    if (!unit) return;
    const unitId = rosterUnitId(unit), name = (byId.get(unitId)?.name || unitId) + " #" + unit.ordinal;
    view.pending = id;
    view.feedback = "";
    drawArenaRoster(view);
    try {
      const job = await run("remove_arena_unit", { payload: { unit_id: data.session + "|" + id } });
      if (job?.status === "succeeded" && data.session === S.arenaRosterSession) {
        view.removed.add(id);
        const team = ui.roster[unit.team], count = team[unitId] || 0;
        if (count === 1) delete team[unitId];
        else if (count > 1) team[unitId] = count - 1;
        view.feedback = t("field.rosterRemoved", { name });
        renderBattle();
      }
    } finally {
      view.pending = null;
      drawArenaRoster(view);
      loadArenaRoster(view);
    }
  }

  function rosterHTML(team) {
    const entries = Object.entries(ui.roster[team]);
    if (!entries.length) return `<div class="side-chips"><span class="roster-empty">${esc(t("field.emptySide"))}</span></div>`;
    const shown = entries.slice(0, 2).map(([id, n]) => `<span class="roster-item" title="${esc(byId.get(id)?.name)} ×${n}"><span>${esc(byId.get(id)?.name)}</span><b>×${n}</b></span>`).join("");
    const rest = entries.slice(2);
    const more = rest.length ? `<button class="roster-item roster-more" type="button" aria-haspopup="dialog" data-action="arena-roster-open" data-team="${team}" aria-label="${esc(t("field.rosterMore", { n: rest.length }))}" ${rosterAvailable() ? "" : "disabled"}>+${rest.length}</button>` : "";
    return `<div class="side-chips">${shown}${more}</div>`;
  }
  // 不倒下 (set_team_immortal, immortal_teams.lua): the units of a side switched on keep their HP.
  function guardHTML(team) {
    const on = S.immortal[team], busy = ui.busy.has("immortal_" + team);
    return `<button class="side-guard${on ? " is-on" : ""}" type="button" role="switch" aria-checked="${on}" aria-busy="${busy}" data-action="immortal-toggle" data-team="${team}" title="${esc(t("immortal.hint"))}" ${RT.online() && S.immortal.supported && !busy ? "" : "disabled"}>${icon("shield", "icon-sm")}<span>${esc(t("immortal.name"))}</span></button>`;
  }
  async function toggleImmortal(team) {
    if (!["blue", "red", "companion"].includes(team)) return;
    const enabled = !S.immortal[team], name = teamName(team);
    // With both sides held up nobody can win; say so, but an endless show fight is allowed.
    const both = enabled && team !== "companion" && S.immortal[team === "blue" ? "red" : "blue"];
    await run("set_team_immortal", { busyKey: "immortal_" + team, payload: { team, enabled },
      ok: () => ({ title: t(enabled ? "toast.immortal.on" : "toast.immortal.off", { team: name }), ...(both ? { body: t("toast.immortal.both", { stop: t("field.stop") }) } : {}) }) });
  }
  // Game seconds from arena_controller.lua, shown as m:ss.
  const fmtClock = seconds => { const s = Math.max(0, Math.floor(seconds)); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`; };
  function renderClock() {
    const el = $("#battle-clock");
    if (el) el.lastChild.textContent = fmtClock(S.clock.seconds);
  }
  function renderBattle() {
    const el = $("#dock-battle");
    if (!el) return;
    const summoned = team => Object.values(ui.roster[team]).reduce((a, b) => a + b, 0);
    const relay = S.summonQueue?.on && S.summonQueue?.mode && S.summonQueue.mode !== "TIMED";
    const fighting = relay ? S.summonQueue.relayStarted : S.fight === "fighting";
    const relayReady = relay && !S.summonQueue.relayStarted && S.blue + S.summonQueue.blueReserve > 0 && S.red + S.summonQueue.redReserve > 0;
    // Once someone summons into the beaten side again, the result gives way to a new start.
    const showResult = S.fight === "ended" && !(S.blue > 0 && S.red > 0) && !relayReady;
    const side = team => `<div class="side side-${team}${showResult && S.winner === team ? " is-winner" : ""}${showResult && S.winner && S.winner !== team ? " is-loser" : ""}">
        <div class="side-head">
          <div class="side-name"><span class="team-dot" style="background:var(--${team})"></span>${esc(teamName(team))}</div>
          <button class="side-manage" type="button" aria-haspopup="dialog" data-action="arena-roster-open" data-team="${team}" aria-label="${esc(t("field.rosterManageTeam", { team: teamName(team) }))}" ${rosterAvailable() ? "" : "disabled"}>${esc(t("field.rosterManage"))}${icon("chevron-right", "icon-sm")}</button>
        </div>
        <div class="side-count" id="count-${team}">${S[team]}</div>
        <div class="side-sub">${esc(t("field.aliveOf", { n: summoned(team) }))}</div>
        ${rosterHTML(team)}
        ${guardHTML(team)}
      </div>`;
    // Fallen units stay in the world until cleanup; unreadable ones are neither alive nor fallen.
    const fallen = S.down.blue + S.down.red;
    const im = S.immortal;
    const guardWarning = (key, n, warn) => n > 0 ? `<span${warn ? ' class="field-note-warn"' : ""}>${icon(warn ? "alert" : "info", "icon-sm")}${esc(t(key, {n:fmtNum(n)}))}</span>` : "";
    const guardNote = im.unprotected == null
      ? guardWarning("immortal.history", im.failures, false)
      : guardWarning("immortal.unprotected", im.unprotected, true) + guardWarning("immortal.restoring", im.pendingRestore, true);
    const note = fallen || S.unreadable || guardNote
      ? `<div class="field-note">${fallen ? `<span>${esc(t("field.down", { n: fmtNum(fallen) }))}</span>` : ""}${S.unreadable ? `<span class="field-note-warn" title="${esc(t("field.unreadableHelp"))}">${icon("alert", "icon-sm")}${esc(t("field.unreadable", { n: fmtNum(S.unreadable) }))}</span>` : ""}${guardNote}</div>`
      : "";
    const time = S.clock.state === "ended" ? ` · ${t("field.time", { time: fmtClock(S.clock.seconds) })}` : "";
    const startBlocked = gameBlocker("field") || (fighting || relayReady ? "" : !(S.blue > 0 && S.red > 0) ? t("field.needBoth") : "");
    const startBusy = ui.busy.has("start");
    const rematchable = !relay && (RT.latestMatchReport || Object.keys(ui.roster.blue).length && Object.keys(ui.roster.red).length);
    const stopDisabled = !canClear();
    const unfinished = S.cleanup && RT.online()
      ? S.cleanup === "spawn_uncertain"
        ? `<div class="callout callout-red field-callout">${icon("alert")}<div class="callout-body"><strong>${esc(t("field.uncertain.title"))}</strong><span>${esc(t("field.uncertain.body"))}</span></div></div>`
        : `<div class="callout callout-amber field-callout">${icon("alert")}<div class="callout-body"><strong>${esc(t("field.unfinished.title"))}</strong><span>${esc(t("field.unfinished.body"))}</span><div class="callout-actions"><button class="btn btn-primary btn-sm" type="button" data-action="stop-again" ${ui.busy.has("stop") ? "disabled" : ""}>${ui.busy.has("stop") ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("trash", "icon-sm")}${esc(t("field.unfinished.again"))}</button></div></div></div>`
      : "";
    const actions = showResult
      ? `<div class="result-banner"><span class="trophy">${icon("trophy")}</span><div><strong>${esc(t("field.winner." + S.winner))}</strong><p>${esc((S.winner === "draw" ? t("field.result.draw") : t("field.result.left", { n: S[S.winner] })) + time)}</p></div></div>
        <div class="result-actions">${rematchable ? `<button class="btn btn-primary btn-sm" type="button" data-action="rematch" ${S.summonQueue?.on || ui.busy.has("rematch") ? "disabled" : ""}>${icon("refresh", "icon-sm")}${esc(t(S.summonQueue?.on ? "spawnQueue.disableFailed" : "field.rematch"))}</button>` : ""}<button class="btn btn-secondary btn-sm" type="button" data-action="stop">${icon("trash", "icon-sm")}${esc(t("field.cleanup"))}</button></div>`
      : `<div class="battle-actions">
          <button class="btn btn-lg btn-block btn-primary" type="button" data-action="start" ${startBlocked || fighting || startBusy ? "disabled" : ""}>
            ${startBusy ? '<span class="spinner"></span>' : fighting ? '<span class="dot" style="background:var(--red);animation:pulse 1s infinite"></span>' : icon("play")}<span>${esc(relay ? t(fighting ? "queueSettings.running" : "queueSettings.start") : fighting ? t("field.fighting") : t("field.start"))}</span>${fighting || startBusy ? "" : keyCap(S.keys.start)}
          </button>
          ${startBlocked ? `<p class="reason">${esc(startBlocked)}</p>` : fighting ? `<p class="reason">${esc(t("field.fightingHint"))}</p>` : ""}
        </div>`;
    const clock = fighting && S.clock.state === "running"
      ? `<span class="battle-clock" id="battle-clock" title="${esc(t("field.clockHint"))}">${icon("clock", "icon-sm")}<span>${esc(fmtClock(S.clock.seconds))}</span></span>` : "";
    el.innerHTML = `<div class="dock-title"><span style="display:flex;align-items:center;gap:8px">${esc(t("field.title"))}<span class="phase phase-${S.fight}">${esc(t("field.phase." + S.fight))}</span>${clock}</span>
        <button class="btn btn-ghost stop-btn" type="button" data-action="stop" ${stopDisabled ? "disabled" : ""} title="${esc(t("field.stopHint"))}">${ui.busy.has("stop") ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("trash", "icon-sm")}${esc(clearLabel())}${keyCap(S.keys.stop)}</button></div>
      <div class="scoreboard">${side("blue")}<div class="vs">VS</div>${side("red")}</div>
      ${RT.latestMatchReport ? `<div class="match-report-entry"><button class="btn btn-secondary btn-sm" type="button" data-action="match-report-open">${icon("info", "icon-sm")}${esc(t("matchReport.title"))}</button> <button class="btn btn-secondary btn-sm" data-action="lineups">${esc(cmText("阵容收藏","Saved lineups"))}</button></div>` : ""}
      ${placementBanner()}${note}${unfinished}
      ${actions}`;
    for (const team of ["blue", "red"]) {
      if (ui.lastCounts[team] !== S[team]) $(`#count-${team}`)?.classList.add("count-bump");
      ui.lastCounts[team] = S[team];
    }
  }
  const MATCH_STATS = [
    "Health", "Health_Max", "Shachi", "Shachi_Max", "Attack", "ShachiAttack",
    "Health_Max_Lv1", "Shachi_Max_Lv1", "Attack_Lv1", "ShachiAttack_Lv1",
    "Resistance_Physical", "TakenReductionMultiplier_Physical", "TakenVulnerabilityMultiplier_Physical",
    "Resistance_Poise", "Resistance_ImpactShachi", "Resistance_DefenceShachi",
  ];
  const MATCH_CORE_STATS = ["Health_Max", "Shachi_Max", "Attack", "ShachiAttack"];
  const reportNumber = value => typeof value === "number" && Number.isFinite(value);
  const reportText = value => typeof value === "string" && value.trim() ? value
    : reportNumber(value) ? new Intl.NumberFormat(locale(), { maximumFractionDigits: 6 }).format(value)
      : t("matchReport.unknown");

  function reportChoice(prefix, value) {
    if (typeof value !== "string" || !value) return t("matchReport.unknown");
    const key = prefix + value;
    const label = t(key);
    return label === key ? value : label;
  }
  function reportDifficulty(value) {
    return reportChoice("diff.", typeof value === "string" ? value.toUpperCase() : value);
  }
  function reportName(unit) {
    const id = typeof unit.classPath === "string" ? unit.classPath.split(".").pop().replace(/_C$/, "") : "";
    return byId.get(id)?.name || id || t("matchReport.unknown");
  }
  function reportNg(value) {
    return reportNumber(value) ? t("matchReport.ngN", { n: reportText(value) }) : t("matchReport.unknown");
  }
  function reportMetadata(report) {
    const recorded = typeof report.createdAt === "string" ? Date.parse(report.createdAt) : NaN;
    return [
      [t("matchReport.map"), reportText(report.map)],
      [t("matchReport.saveNg"), reportNg(report.saveNg)],
      [t("matchReport.levelMode"), reportChoice("level.mode.", report.levelMode)],
      [t("matchReport.statsMode"), reportChoice("stats.mode.", report.statsMode)],
      [t("matchReport.defaultDifficulty"), reportDifficulty(report.defaultDifficulty)],
      [t("matchReport.build"), reportText(report.build)],
      ...(Number.isFinite(recorded) ? [[t("matchReport.created"), new Date(recorded).toLocaleString(locale())]] : []),
    ];
  }
  function reportUnitFields(unit) {
    const fields = [
      [t("matchReport.combatLevel"), reportText(unit.combatLevel)],
      [t("matchReport.unitNg"), reportNg(unit.ng)],
      [t("matchReport.unitDifficulty"), reportDifficulty(unit.difficulty)],
      [t("matchReport.levelSource"), reportChoice("matchReport.levelSource.", unit.levelSource)],
      [t("matchReport.spawnLevel"), reportText(unit.spawnLevel)],
    ];
    const optional = ["originalLevel", "requestedLevel", "preparedLevel", "levelBase", "difficultyOffset", "cycleBonus",
      "levelMap", "levelArea", "levelReference", "referenceCycle", "classPath", "combatConfig"];
    for (const key of optional) {
      const value = unit[key];
      if (reportNumber(value) || typeof value === "string" && value) {
        fields.push([t("matchReport." + key), reportText(value)]);
      }
    }
    if (unit.spawnDifficulty) fields.push([t("matchReport.spawnDifficulty"), reportDifficulty(unit.spawnDifficulty)]);
    if (unit.statsMode) fields.push([t("matchReport.statsMode"), reportChoice("stats.mode.", unit.statsMode)]);
    if (typeof unit.levelWriteVerified === "boolean") {
      fields.push([t("matchReport.levelReadback"), t(unit.levelWriteVerified ? "matchReport.verified" : "matchReport.unverified")]);
    }
    if (typeof unit.formation === "boolean") {
      fields.push([t("matchReport.formation"), t(unit.formation ? "matchReport.formationOn" : "matchReport.formationOff")]);
    }
    if (unit.storyLink === "keep" || unit.storyLink === "skip") {
      fields.push([t("matchReport.storyLink"), t("matchReport.storyLink." + unit.storyLink)]);
    }
    return fields;
  }
  function reportStatRows(unit) {
    return MATCH_STATS.flatMap(key => {
      const value = unit.stats?.[key];
      const curve = unit.levelCurve?.[key];
      if (!value && !curve) return [];
      const modifiers = Array.isArray(curve?.mods) ? curve.mods : [];
      const parts = modifiers.filter(mod => mod && typeof mod === "object").map(mod =>
        [mod.source, mod.type, mod.value].filter(part => typeof part === "string" || reportNumber(part)).join(" "));
      return [{ name: t("matchReport.attr." + key), applied: reportText(value?.current), base: reportText(value?.base),
        curve: curve && (reportNumber(curve.raw) || reportNumber(curve.adjusted))
          ? t("matchReport.curveRead", { level: reportText(curve.level), raw: reportText(curve.raw), adjusted: reportText(curve.adjusted) })
          : "", mods: parts.filter(Boolean) }];
    });
  }
  function matchUnits(report, team) {
    return report.units.filter(unit => unit && typeof unit === "object" && unit.team === team);
  }
  function reportFieldList(fields) {
    return fields.map(([key, value]) => '<div><dt>' + esc(key) + '</dt><dd>' + esc(value) + '</dd></div>').join("");
  }
  function reportRole(unit) {
    return [unit.reserve && t("matchReport.reserve"), unit.escort && t("matchReport.escort"),
      unit.summoned && t("matchReport.summoned")].filter(Boolean).join(" · ");
  }
  function matchUnitHTML(unit) {
    const stats = reportStatRows(unit);
    const rows = stats.map(row => '<tr><th scope="row">' + esc(row.name) + '</th><td>' + esc(row.applied) +
      '</td><td>' + esc(row.base) + '</td><td>' + esc([row.curve, ...row.mods].filter(Boolean).join(" · ") || "–") + '</td></tr>').join("");
    const title = reportName(unit);
    const role = reportRole(unit);
    return '<article class="match-unit"><h4>' + esc(title) + (role ? '<small>' + esc(role) + '</small>' : '') + '</h4>' +
      '<dl class="match-unit-meta">' + reportFieldList([
        [t("matchReport.combatLevel"), reportText(unit.combatLevel)],
        [t("matchReport.unitNg"), reportNg(unit.ng)],
        [t("matchReport.unitDifficulty"), reportDifficulty(unit.difficulty)],
      ]) + '</dl><dl class="match-unit-stats">' + reportFieldList(MATCH_CORE_STATS.map(key =>
        [t("matchReport.attr." + key), reportText(unit.stats?.[key]?.current)])) + '</dl>' +
      '<details class="match-unit-detail"><summary>' + esc(t("matchReport.detail")) + '</summary>' +
      '<dl class="match-unit-meta">' + reportFieldList(reportUnitFields(unit).slice(3)) + '</dl>' +
      (rows ? '<div class="match-stat-scroll"><table class="match-stat-table"><thead><tr><th>' + esc(t("matchReport.attribute")) +
        '</th><th>' + esc(t("matchReport.applied")) + '</th><th>' + esc(t("matchReport.base")) + '</th><th>' +
        esc(t("matchReport.curve")) + '</th></tr></thead><tbody>' + rows + '</tbody></table></div>' : '') + '</details></article>';
  }
  function matchOutcome(report) {
    const outcome = report.result;
    if (!outcome || typeof outcome !== "object" || !["blue", "red", "draw"].includes(outcome.winner)) return "";
    const name = t("field.winner." + outcome.winner);
    return reportNumber(outcome.seconds) ? name + " · " + fmtClock(outcome.seconds) : name;
  }
  function reportDamageLines(report) {
    const formula = report.damageFormula;
    if (!formula?.npcPhysicalBase) return [];
    const lines = [t("matchReport.damagePhysical")];
    if (formula.npcShachiBase) lines.push(t("matchReport.damageShachi"));
    for (const team of ["blue", "red"]) {
      const example = formula.examples?.[team];
      if (!example) continue;
      const source = matchUnits(report, team).find(unit => unit.slot === example.attackerSlot);
      const target = matchUnits(report, team === "blue" ? "red" : "blue").find(unit => unit.slot === example.defenderSlot);
      if (!source || !target) continue;
      const values = [];
      const term = (label, amount, fraction) => t(label) + " " + reportText(amount) +
        (reportNumber(fraction) ? " (" + reportText(fraction * 100) + "%)" : "");
      if (reportNumber(example.npcPhysicalBase)) values.push(term("matchReport.physicalTerm", example.npcPhysicalBase, example.npcPhysicalRatio));
      if (reportNumber(example.npcShachiBase)) values.push(term("matchReport.shachiTerm", example.npcShachiBase, example.npcShachiRatio));
      if (values.length) lines.push(teamName(team) + " " + reportName(source) + " → " + reportName(target) + " · " + values.join(" · "));
    }
    lines.push(t("matchReport.damageLimit"));
    return lines;
  }
  function matchReportHTML(report, status) {
    const head = '<div class="dialog-head"><h2 id="dlg-title">' + esc(t("matchReport.title")) + '</h2></div>';
    const close = '<button class="btn btn-ghost" type="button" data-action="dialog-close" data-autofocus>' + esc(t("common.done")) + '</button>';
    if (!report) {
      return head + '<div class="dialog-body"><p role="status">' + esc(t("matchReport." + status)) +
        '</p></div><div class="dialog-foot">' + close + (status === "error"
          ? '<button class="btn btn-secondary" type="button" data-action="match-report-open">' + esc(t("matchReport.retry")) + '</button>'
          : '') + '</div>';
    }
    const outcome = matchOutcome(report);
    const columns = ["blue", "red"].map(team => {
      const units = matchUnits(report, team);
      return '<section class="match-team match-team-' + team + '"><h3>' + esc(teamName(team)) +
        '</h3>' + (units.length ? units.map(matchUnitHTML).join("") : '<p class="muted">' + esc(t("matchReport.noUnits")) + '</p>') + '</section>';
    });
    const damage = reportDamageLines(report);
    const formula = damage.length
      ? '<section class="match-formula"><h3>' + esc(t("matchReport.damageTitle")) + '</h3>' +
        damage.map(line => '<p>' + esc(line) + '</p>').join("") + '</section>' : "";
    return head + '<div class="dialog-body match-report"><p class="muted">' + esc(t("matchReport.snapshot")) + '</p>' +
      '<dl class="match-summary">' + reportFieldList(reportMetadata(report)) + '</dl>' +
      (outcome ? '<p class="match-outcome">' + esc(outcome) + '</p>' : '') +
      (report.truncated === true ? '<p class="muted">' + esc(t("matchReport.truncated")) + '</p>' : '') +
      '<div class="match-columns">' + columns.join("") + '</div>' + formula + '</div><div class="dialog-foot">' + close +
      '<button class="btn btn-secondary" type="button" data-action="lineup-save">'+esc(cmText("收藏本局阵容","Save lineup"))+'</button>'+
      '<button class="btn btn-secondary" type="button" data-action="match-report-copy">'  + esc(t("matchReport.copy")) +
      '</button><button class="btn btn-primary" type="button" data-action="match-report-save">' + esc(t("matchReport.save")) + '</button></div>';
  }
  async function openMatchReport() {
    if (typeof RT.latestMatchReport !== "function") return;
    if (dlg?.kind === "match-report") setDialog(matchReportHTML(null, "loading"));
    else openDialog("match-report", matchReportHTML(null, "loading"), "dialog-wide match-report-dialog");
    const owner = dlg;
    try {
      const report = await RT.latestMatchReport();
      if (dlg !== owner) return;
      owner.report = report?.schema === 1 && Array.isArray(report.units) ? report : null;
      setDialog(matchReportHTML(owner.report, "empty"));
    } catch {
      if (dlg === owner) setDialog(matchReportHTML(null, "error"));
    }
  }
  function reportCopyText(report) {
    const field = ([key, value]) => key + " · " + value;
    const lines = [t("matchReport.title"), t("matchReport.snapshot"), ...reportMetadata(report).map(field)];
    const result = matchOutcome(report);
    if (result) lines.push(result);
    for (const team of ["blue", "red"]) {
      lines.push("", teamName(team));
      for (const unit of matchUnits(report, team)) {
        lines.push([reportName(unit), reportRole(unit)].filter(Boolean).join(" · "), ...reportUnitFields(unit).map(field));
        for (const row of reportStatRows(unit)) {
          lines.push([field([row.name, row.applied]), field([t("matchReport.base"), row.base]), row.curve, ...row.mods]
            .filter(Boolean).join(" · "));
        }
      }
    }
    const damage = reportDamageLines(report);
    if (damage.length) lines.push("", t("matchReport.damageTitle"), ...damage);
    return lines.join("\n");
  }
  function copyMatchReport() {
    if (dlg?.kind === "match-report" && dlg.report) return copyText(reportCopyText(dlg.report), false);
  }
  function saveMatchReport() {
    if (dlg?.kind !== "match-report" || !dlg.report) return;
    const link = document.createElement("a");
    const blob = new Blob([JSON.stringify(dlg.report, null, 2) + "\n"], { type: "application/json" });
    const url = URL.createObjectURL(blob);
    link.href = url;
    link.download = "PhantomGladiator-match-report.json";
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }
  function selfieRow() {
    const photo = S.selfie;
    if (RT.online() && !photo.supported) return "";
    const busy = ui.busy.has("selfie"), canEnter = RT.ready() && S.companion > 0 && !S.freeCam;
    const status = photo.on
      ? photo.ready ? t("selfie.ready", { name: trackUnitName(photo.target) || t("selfie.companion"), n: photo.posed }) : t("selfie.preparing")
      : photo.message ? reasonText("", photo.message)
      : S.freeCam ? t("selfie.exitObserver")
      : S.companion ? t("selfie.hint") : t("selfie.summonFirst");
    const button = (action, text, enabled) => `<button class="btn btn-secondary btn-sm" type="button" data-action="selfie-command" data-command="${action}" ${enabled && !busy ? "" : "disabled"}>${esc(text)}${keyCap(S.keys[action])}</button>`;
    if (photo.studio) {
      return `<div class="control-row${photo.on ? " is-on" : ""}">
        <span class="control-icon">${icon("video")}</span>
        <div class="control-main">
          <div class="control-title">${esc(t(photo.on ? (photo.mode === "duo" ? "photo.duo" : "photo.standard") : "photo.title"))}</div>
          <div class="control-desc" role="status">${esc(t("photo.inGame"))}</div>
        </div>
        ${photo.on ? button(photo.mode === "duo" ? "toggle_selfie" : "toggle_photo", t("photo.leave"), RT.online()) : ""}
      </div>
      ${photo.on ? "" : `<div class="stat-actions">
        ${button("toggle_photo", t("photo.standard"), RT.ready() && !S.freeCam)}
        ${button("toggle_selfie", t("photo.duo"), canEnter)}
      </div>`}`;
    }
    return `<div class="control-row${photo.on ? " is-on" : ""}">
      <span class="control-icon">${icon("video")}</span>
      <div class="control-main">
        <div class="control-title">${esc(t("selfie.title"))}</div>
        <div class="control-desc" role="status">${esc(status)}</div>
      </div>
      ${button("toggle_selfie", t(photo.on ? "selfie.exit" : "selfie.enter"), photo.on ? RT.online() : canEnter)}
    </div>
    ${photo.on ? `${photo.ready ? `<p class="control-desc">${esc(t("selfie.controlHint"))}</p>` : ""}<div class="stat-actions">
      ${button("selfie_pose", t("selfie.pose"), photo.ready)}
      ${button("selfie_next", t("selfie.next"), photo.ready && photo.next)}
      ${button("selfie_shot", t("selfie.shot"), photo.ready)}
    </div>` : ""}`;
  }
  function renderView() {
    const el = $("#dock-view");
    if (!el) return;
    if (S.selfie.on) {
      el.innerHTML = `<div class="dock-title">${esc(t("view.title"))}</div><div class="control-list">${selfieRow()}</div>`;
      return;
    }
    const phase = S.spectatorPhase, on = S.spectator, cam = S.freeCam;
    // While the F6 camera runs it owns spectator mode, so the switch waits until the camera exits.
    const desc = cam ? t("view.spectator.byCam") : phase === "switching" ? t("view.spectator.switching") : phase === "restoring" ? t("view.spectator.restoring") : t(on ? "view.spectator.on" : "view.spectator.desc");
    // Entering needs the player in a map; leaving only needs the game connected (backend.py rules).
    const camBusy = ui.busy.has("toggle_camera") || ui.busy.has("exit_camera");
    const camBtn = cam
      ? `<button class="btn btn-secondary btn-sm" type="button" data-action="camera-exit" ${RT.online() && !camBusy ? "" : "disabled"}>${ui.busy.has("exit_camera") ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("x", "icon-sm")}${esc(t("view.freecam.exit"))}</button>`
      : `<button class="btn btn-secondary btn-sm" type="button" data-action="camera-enter" ${RT.ready() && !camBusy ? "" : "disabled"}>${ui.busy.has("toggle_camera") ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("video", "icon-sm")}${esc(t("view.freecam.enter"))}</button>`;
    el.innerHTML = `<div class="dock-title">${esc(t("view.title"))}</div>
      <div class="control-list">
        ${selfieRow()}
        <div class="control-row${cam ? " is-on" : ""}">
          <span class="control-icon">${icon("video")}</span>
          <div class="control-main"><div class="control-title">${esc(t("view.freecam"))}${cam ? `<span class="chip chip-green">${esc(t("view.freecam.active"))}</span>` : keyCap(S.keys.toggle_camera)}</div><div class="control-desc">${esc(t(cam ? "view.freecam.on" : "view.freecam.desc"))}</div>${keyLineHTML("toggle_camera")}</div>
          ${camBtn}
        </div>
        ${timeStopRow()}
        ${trackRow()}
        ${directorRows()}
        ${attackFlashRows()}
        ${camSettingsHTML()}
        <div class="control-row${on && !phase ? " is-on" : ""}">
          <span class="control-icon">${icon("shield")}</span>
          <div class="control-main"><div class="control-title">${esc(t("view.spectator"))}${keyCap(S.keys.toggle_spectator)}</div><div class="control-desc">${esc(desc)}</div>${keyLineHTML("toggle_spectator")}</div>
          <button class="switch" type="button" role="switch" aria-checked="${on}" aria-busy="${!!phase}" data-action="spectator" aria-label="${esc(t("view.spectator"))}" ${RT.ready() && !phase && !cam ? "" : "disabled"}></button>
        </div>
        ${clockHudRow()}
        ${executionCameraRow()}
        ${executionAppearanceRow()}
      </div>`;
  }
  function attackFlashRows() {
    const flash = S.attackFlash || {};
    return ["red", "blue"].map(color => {
      const on = flash[color] === true;
      const busy = ui.busy.has("attack-flash-" + color);
      const title = t("view.attackFlash." + color);
      const desc = color === "red" ? t(RT.online() && !flash.supported ? "fun.old" : "view.attackFlash.desc") : "";
      return `<div class="control-row${on ? " is-on" : ""}">
        <span class="control-icon">${icon("zap")}</span>
        <div class="control-main"><div class="control-title">${esc(title)}</div>${desc ? `<div class="control-desc">${esc(desc)}</div>` : ""}</div>
        <button class="switch" type="button" role="switch" aria-checked="${on}" aria-busy="${busy}" data-action="attack-flash" data-color="${color}" aria-label="${esc(title)}" ${RT.online() && flash.supported && !busy ? "" : "disabled"}></button>
      </div>`;
    }).join("");
  }
  function directorRows() {
    const cinema = S.cinema, hud = S.battleHud;
    const cinemaBusy = ui.busy.has("toggle_cinema");
    const hudBusy = ui.busy.has("cycle_battle_hud");
    const hasPair = S.blue > 0 && S.red > 0;
    const canStart = RT.ready() && hasPair && !S.frozen;
    const canSwitchCinema = (cinema?.active ? RT.online() : canStart) && !cinemaBusy;
    const shot = cinema?.shot ? t("view.cinema.shot." + cinema.shot) : t("view.cinema.active");
    const cinemaDesc = cinema?.active ? shot : t(S.frozen ? "view.cinema.unfreeze" : hasPair ? "view.cinema.desc" : "view.cinema.needsPair");
    return `${cinema?.supported ? `<div class="control-row${cinema.active ? " is-on" : ""}">
      <span class="control-icon">${icon("video")}</span>
      <div class="control-main">
        <div class="control-title">${esc(t("view.cinema"))}${keyCap(S.keys.toggle_cinema)}</div>
        <div class="control-desc">${esc(cinemaDesc)}</div>
        ${S.cinemaKeysSupported ? keyLineHTML("toggle_cinema") : ""}
      </div>
      <button class="btn btn-secondary btn-sm" type="button" data-action="director-cinema" aria-busy="${cinemaBusy}" ${canSwitchCinema ? "" : "disabled"}>${esc(t(cinema.active ? "view.cinema.stop" : "view.cinema.start"))}</button>
    </div>` : ""}
    ${hud?.supported ? `<div class="control-row">
      <span class="control-icon">${icon("sliders")}</span>
      <div class="control-main">
        <div class="control-title">${esc(t("view.battleHud"))}${keyCap(S.keys.cycle_battle_hud)}</div>
        <div class="control-desc" role="status">${esc(t("view.battleHud.mode." + hud.mode))}</div>
        ${S.cinemaKeysSupported ? keyLineHTML("cycle_battle_hud") : ""}
      </div>
      <button class="btn btn-secondary btn-sm" type="button" data-action="director-hud" aria-busy="${hudBusy}" ${RT.ready() && !hudBusy ? "" : "disabled"}>${esc(t("view.battleHud.cycle"))}</button>
    </div>` : ""}`;
  }
  // 时停 (toggle_time_stop, free_camera.lua): the game stands still and the free camera keeps moving; outside the
  // camera it opens first. Leaving the camera ends it.
  // A function key set in the row that uses it: the hotkeys page's capture, drawn here, a clash too, with its swap.
  function keyLineHTML(action) {
    const capturing = ui.capture?.kind === "global" && ui.capture.action === action && ui.capture.host === "view";
    const note = ui.keyNote?.action === action && ui.keyNote.host === "view" ? ui.keyNote : savedKeyError(action);
    const body = capturing
      ? `<span class="capture-box">${icon("keyboard", "icon-sm")}${esc(t("keys.capture"))}</span><button class="btn-link" type="button" data-action="key-cancel">${esc(t("common.cancel"))}</button>`
      : note?.type === "saving"
        ? `<span class="spinner" style="width:12px;height:12px"></span><span class="muted">${esc(t("keys.saving"))}</span>`
        : `<button class="btn-link" type="button" data-action="key-capture" data-key-action="${action}" data-key-host="view" ${RT.online() && !ui.keysSaving ? "" : "disabled"}>${icon("keyboard", "icon-sm")}${esc(t(S.keys[action] ? "view.key.change" : "view.key.set"))}</button>`;
    const noteHTML = note?.type === "conflict"
      ? `<div class="key-note err">${esc(note.text)} <button class="btn-link" type="button" data-action="key-swap">${icon("swap", "icon-sm")} ${esc(t(S.keys[action] ? "keys.swap" : "keys.take"))}</button></div>`
      : note?.type === "err" ? `<div class="key-note err">${esc(note.text)}</div>` : "";
    return `<div class="control-key">${body}</div>${noteHTML}`;
  }
  function timeStopRow() {
    const on = S.frozen, busy = ui.busy.has("toggle_time_stop"), supported = S.camSettings.supported;
    const usable = (S.freeCam ? RT.online() : RT.ready()) && supported && !busy;
    const desc = !supported && RT.online() ? t("fun.old") : t(on ? "view.timeStop.on" : "view.timeStop.desc");
    return `<div class="control-row${on ? " is-on" : ""}">
          <span class="control-icon">${icon("stop")}</span>
          <div class="control-main"><div class="control-title">${esc(t("view.timeStop"))}${on ? `<span class="chip chip-green">${esc(t("view.timeStop.active"))}</span>` : keyCap(S.keys.toggle_time_stop)}</div><div class="control-desc">${esc(desc)}</div>${keyLineHTML("toggle_time_stop")}</div>
          <button class="switch" type="button" role="switch" aria-checked="${on}" aria-busy="${busy}" data-action="time-stop" aria-label="${esc(t("view.timeStop"))}" ${usable ? "" : "disabled"}></button>
        </div>`;
  }
  // 镜头跟踪 (toggle_track, set_camera_track, camera_track.lua): the free camera follows a unit and keeps its opponent in the
  // picture; outside the camera it opens first. Leaving the camera ends it.
  const TRACK_FRAMINGS = ["side", "shoulder", "orbit"];
  const trackUnitName = cls => { const id = (cls || "").replace(/_C$/, ""); return byId.get(id)?.name || id; };
  function trackRow() {
    const h = S.track, busy = ui.busy.has("toggle_track"), usable = (S.freeCam ? RT.online() : RT.ready()) && h.supported && !busy;
    const desc = !h.supported && RT.online() ? t("fun.old")
      : h.on && h.framing==="eyes" ? t("eyes.watching",{name:h.targets.some(u=>u.key===h.target && u.team==="player") ? t("eyes.player") : trackUnitName(h.targetClass)})
      : h.on ? t("view.track.on", { name: trackUnitName(h.targetClass), other: h.otherClass ? trackUnitName(h.otherClass) : t("view.track.noOther") }) : t("view.track.desc");
    const save = usable || (h.supported && RT.online());
    const targetName = u => u.team === "player" ? t("eyes.player") : trackUnitName(u.cls) + " · " + teamName(u.team);
    const list = h.targets.some(u => u.key === h.target) ? h.targets : [];
    return `<div class="control-row${h.on ? " is-on" : ""}">
          <span class="control-icon">${icon("target")}</span>
          <div class="control-main"><div class="control-title">${esc(t("view.track"))}${h.on ? `<span class="chip chip-green">${esc(t("view.track.active"))}</span>` : keyCap(S.keys.toggle_track)}</div><div class="control-desc">${esc(desc)}</div>${keyLineHTML("toggle_track")}</div>
          <button class="switch" type="button" role="switch" aria-checked="${h.on}" aria-busy="${busy}" data-action="track-toggle" aria-label="${esc(t("view.track"))}" ${usable ? "" : "disabled"}></button>
        </div>
        <details class="cam-settings track-settings"${ui.trackSettingsOpen || h.on ? " open" : ""}><summary>${icon("sliders", "icon-sm")}<span>${esc(t("view.track.title"))}</span>${icon("chevron-down", "icon-sm cam-chevron")}</summary>
        <div class="cam-settings-body">
          ${h.on && list.length ? `<label class="cam-setting"><span>${esc(t("view.track.target"))}</span><span></span><select class="select track-select" id="track-target" aria-label="${esc(t("view.track.target"))}">${list.map(u => `<option value="${esc(u.key)}"${u.key === h.target ? " selected" : ""}>${esc(targetName(u))}</option>`).join("")}</select></label>` : ""}
          <label class="cam-setting"><span>${esc(t("view.track.framing"))}</span><span></span><select class="select track-select" id="track-framing" aria-label="${esc(t("view.track.framing"))}" ${save ? "" : "disabled"}>${(h.eyesSupported ? [...TRACK_FRAMINGS,"eyes"] : TRACK_FRAMINGS).map(v => `<option value="${v}"${v === h.framing ? " selected" : ""}>${esc(t("view.track.framing." + v))}</option>`).join("")}</select></label>
          ${h.eyesSupported || !RT.online() ? `<div class="cam-settings-foot"><span>${esc(t("eyes.hint"))}</span></div>
          <div class="stat-actions">${["eyes_player","eyes_npc"].map(action => `<button type="button" class="btn btn-secondary btn-sm" data-action="${action}" ${usable ? "" : "disabled"}>${esc(t("keys.action."+action))}</button>`).join("")}</div>` : ""}
          <label class="cam-setting"><span>${esc(t("view.track.resume"))}</span><output id="track-resume-value">${esc(trackResumeText(h.resume))}</output>
            <input class="cam-range" type="range" id="track-resume" min="0" max="10" step="1" value="${h.resume}" ${save ? "" : "disabled"} aria-label="${esc(t("view.track.resume"))}"></label>
          <div class="cam-settings-foot"><span>${esc(t("view.track.hint"))}</span></div>
          <div class="control-key-list">${keyLineTitled("track_pick")}${keyLineTitled("track_next")}</div>
        </div></details>`;
  }
  const trackResumeText = seconds => seconds ? t("view.track.resumeValue", { n: seconds }) : t("view.track.resumeOff");
  function keyLineTitled(action) {
    return `<div class="track-key"><span>${esc(t("keys.action." + action))}${keyCap(S.keys[action])}</span>${keyLineHTML(action)}</div>`;
  }
  // One command carries all three. A change made while the last one is on its way goes next instead of being dropped.
  function saveTrack(change) {
    ui.trackChange = { ...ui.trackChange, ...change };
    clearTimeout(ui.trackTimer);
    ui.trackTimer = setTimeout(sendTrack, 250);
  }
  function sendTrack() {
    if (ui.busy.has("set_camera_track")) { ui.trackTimer = setTimeout(sendTrack, 250); return; }
    const h = S.track, change = ui.trackChange;
    ui.trackChange = null;
    run("set_camera_track", { payload: { framing: h.framing, resume: h.resume, ...change } });
  }
  // The free camera's speed, turn and smoothing (set_free_camera); a slider saves when it is let go.
  const CAM_DEFAULTS = { speed: 900, turn: 100, smooth: 40 };
  const CAM_RANGES = { speed: [100, 5000, 100], turn: [20, 300, 10], smooth: [0, 100, 5] };
  function camValue(key, value) {
    if (key === "speed") return t("view.cam.speedValue", { n: (value / 100).toFixed(1) });
    if (key === "smooth" && !value) return t("view.cam.off");
    return value + "%";
  }
  function camSettingsHTML() {
    const c = S.camSettings, usable = RT.online() && c.supported;
    const range = key => {
      const [min, max, step] = CAM_RANGES[key];
      return `<label class="cam-setting"><span>${esc(t("view.cam." + key))}</span><output id="cam-${key}-value">${esc(camValue(key, c[key]))}</output>
        <input class="cam-range" type="range" data-cam="${key}" min="${min}" max="${max}" step="${step}" value="${c[key]}" ${usable ? "" : "disabled"} aria-label="${esc(t("view.cam." + key))}"></label>`;
    };
    return `<details class="cam-settings"${ui.camSettingsOpen ? " open" : ""}><summary>${icon("sliders", "icon-sm")}<span>${esc(t("view.cam.title"))}</span>${icon("chevron-down", "icon-sm cam-chevron")}</summary>
        <div class="cam-settings-body">${range("speed")}${range("turn")}${range("smooth")}
          <div class="cam-settings-foot"><span>${esc(t("view.cam.hint"))}</span><button class="btn-link" type="button" data-action="cam-reset" ${usable ? "" : "disabled"}>${esc(t("view.cam.reset"))}</button></div></div></details>`;
  }
  function saveCamSettings(values) {
    clearTimeout(ui.camTimer);
    ui.camTimer = setTimeout(() => run("set_free_camera", { payload: values }), 250);
  }
  function camSliderValues() {
    const out = { ...CAM_DEFAULTS, ...S.camSettings };
    for (const input of document.querySelectorAll(".cam-range")) out[input.dataset.cam] = Number(input.value);
    return { speed: out.speed, turn: out.turn, smooth: out.smooth };
  }
  // The fight time at the top centre of the game screen (set_clock_hud, battle_clock_hud.lua).
  function clockHudRow() {
    const h = S.clockHud, busy = ui.busy.has("set_clock_hud"), shown = h.on && h.supported;
    const desc = !h.supported && RT.online() ? t("fun.old") : h.on && h.state === "failed" ? t("view.clockHud.failed")
      : h.on && h.state === "shown" ? t("view.clockHud.shown") : t(h.on ? "view.clockHud.on" : "view.clockHud.desc");
    return `<div class="control-row${shown ? " is-on" : ""}">
          <span class="control-icon">${icon("clock")}</span>
          <div class="control-main"><div class="control-title">${esc(t("view.clockHud"))}</div><div class="control-desc">${esc(desc)}</div></div>
          <button class="switch" type="button" role="switch" aria-checked="${h.on}" aria-busy="${busy}" data-action="clock-hud" aria-label="${esc(t("view.clockHud"))}" ${RT.online() && h.supported && !busy ? "" : "disabled"}></button>
        </div>`;
  }
  function toggleClockHud() {
    const enabled = !S.clockHud.on;
    run("set_clock_hud", { payload: { enabled }, ok: () => t(enabled ? "toast.clockHud.on" : "toast.clockHud.off") });
  }
  // When a monster executes a locked boss, the view plays that execution's own camera (set_execution_camera,
  // execution_camera.lua); off, the view stays as it is.
  function executionCameraRow() {
    const h = S.executionCamera, busy = ui.busy.has("set_execution_camera"), shown = h.on && h.supported;
    const desc = !h.supported && RT.online() ? t("fun.old") : h.on && h.state === "running" ? t("view.execCam.running")
      : t(h.on ? "view.execCam.on" : "view.execCam.desc");
    return `<div class="control-row${shown ? " is-on" : ""}">
          <span class="control-icon">${icon("swords")}</span>
          <div class="control-main"><div class="control-title">${esc(t("view.execCam"))}</div><div class="control-desc">${esc(desc)}</div></div>
          <button class="switch" type="button" role="switch" aria-checked="${h.on}" aria-busy="${busy}" data-action="execution-camera" aria-label="${esc(t("view.execCam"))}" ${RT.online() && h.supported && !busy ? "" : "disabled"}></button>
        </div>`;
  }
  function toggleExecutionCamera() {
    const enabled = !S.executionCamera.on;
    run("set_execution_camera", { payload: { enabled }, ok: () => t(enabled ? "toast.execCam.on" : "toast.execCam.off") });
  }

  function executionAppearanceRow() {
    const mode = S.executionAppearance || {};
    const on = mode.on === true;
    const busy = ui.busy.has("set_execution_appearance");
    const title = t("view.execAppearance");
    const hint = t("view.execAppearance.hint");
    return `<div class="control-row${on ? " is-on" : ""}" title="${esc(hint)}">
      <span class="control-icon">${icon("swords")}</span>
      <div class="control-main"><div class="control-title">${esc(title)}${icon("help", "icon-sm")}</div></div>
      <span class="visually-hidden" id="exec-appearance-hint">${esc(hint)}</span>
      <button class="switch" type="button" role="switch" data-action="execution-appearance" aria-checked="${on}" aria-busy="${busy}" aria-label="${esc(title)}" aria-describedby="exec-appearance-hint" ${RT.online() && mode.supported && !busy ? "" : "disabled"}></button>
    </div>`;
  }

  // ---------- Commands ----------
  let syncRequest = null, syncFlight = null;
  function sameSelection(a, b) {
    return !!a && !!b && a.unit_id === b.unit_id && a.team === b.team && a.count === b.count;
  }
  function confirmSelection(r) {
    if (r !== syncRequest || r.mustWrite || !sameSelection(r.value, S.synced)) return false;
    clearTimeout(r.timer);
    r.pending = false;
    r.issue = null;
    r.confirmed = true;
    return true;
  }
  function queueSelection(r, delay) {
    clearTimeout(r.timer);
    r.pending = true;
    r.timer = setTimeout(() => sendSelection(r), delay);
  }
  function retrySelection(r, issue) {
    if (r !== syncRequest || confirmSelection(r)) return;
    r.issue = issue;
    if (r.attempts < 2) queueSelection(r, 750);
    else r.pending = false;
    renderSelection();
  }
  async function sendSelection(r) {
    if (r !== syncRequest || syncFlight || confirmSelection(r)) return;
    syncFlight = r;
    r.attempts++;
    let job;
    try { job = await RT.command("select_unit", r.value); }
    catch (e) { job = {status:"failed", code:e?.code, message:e?.detail || e?.message}; }
    if (syncFlight !== r) return;
    syncFlight = null;
    if (syncRequest !== r) {
      if (syncRequest?.pending) queueSelection(syncRequest, 0);
      return;
    }
    r.mustWrite = false;
    if (confirmSelection(r) || !r.pending) { renderSelection(); return; }
    if (job?.status === "succeeded") {
      // The receipt and the selected unit/team/count can arrive on different status polls.
      r.timer = setTimeout(() => retrySelection(r, null), 1800);
    } else {
      retrySelection(r, {code:job?.code || (job?.message ? "rejected" : "noAck"), detail:job?.message || ""});
    }
  }
  function scheduleSync(force = false) {
    const value = RT.ready() && selected() ? {unit_id:ui.selectedId, team:ui.team, count:ui.count} : null;
    const session = S.arenaRosterSession || "";
    if (syncFlight && syncFlight.session !== session) syncFlight = null;
    if (!force && syncRequest?.session === session && sameSelection(syncRequest.value, value)) {
      const r = syncRequest;
      if (!confirmSelection(r) && r.confirmed && !r.pending && !S.synced && S.selectionEmpty !== false && !r.repairedLoss) {
        // The current game session can clear its selection on cleanup. Leave a different
        // explicit in-game choice alone, but repopulate an empty selection once.
        r.repairedLoss = true;
        r.attempts = 0;
        queueSelection(r, 250);
        renderSelection();
      }
      return;
    }
    if (syncRequest) clearTimeout(syncRequest.timer);
    syncRequest = null;
    if (!value) return;
    // Serialize choices. An earlier request can still overwrite the selection the game currently reports.
    const r = {value,session,attempts:0,mustWrite:!!syncFlight,pending:false,issue:null};
    syncRequest = r;
    if (!confirmSelection(r)) queueSelection(r, 200);
    renderSelection();
  }
  function selectionCatalogReady() {
    const r = syncRequest;
    if (r?.issue?.code === "unknownUnit" && !r.catalogRetried && S.summonLimits?.[r.value.unit_id] && !syncFlight) {
      r.catalogRetried = true;
      queueSelection(r, 0);
      renderSelection();
    }
  }
  // Translated text for known codes; otherwise the game's or backend's own answer, which is Chinese.
  function reasonText(code, detail = "") {
    const keyConflict = /(?:^|：)([^：]+) 已被其它Mod或UE4SS占用$/.exec(detail);
    if (keyConflict) return t("keys.externalConflict", { key: keyConflict[1] });
    if (/^(?:weather|eyes|selfie|photo)\.[A-Za-z]+$/.test(detail)) return t(detail);
    const translatedDetail = PGLanguageSupport.message(detail);
    if (translatedDetail !== detail) return translatedDetail;
    const queueDetail = queueSettingsMessage(detail);
    if (queueDetail !== detail) return queueDetail;
    if (detail && (!code || code === "rejected" || code === "host" || code === "submissionUnknown")) return I18N.combatMessage(detail);
    return t("reason." + (code || "unknown"));
  }
  async function summon(id = ui.selectedId, team = ui.team, count = ui.count) {
    const u = byId.get(id);
    if (!u) return;
    if (!RT.ready()) { toast({ kind: "warning", title: gameBlocker("sel") || t("sel.blocked.notInMap") }); return; }
    if (cleanupBlocker()) { toast({ kind: "warning", title: cleanupBlocker() }); return; }
    if (S.summonQueue?.on) {
      try {
        const job = await RT.command("queue_spawn", { unit_id: id, team, count });
        if (job.status === "failed" || job.status === "uncertain") {
          toast({ id: "summon-queue-intake", kind: "warning", title: t("spawnQueue.unconfirmed"), body: reasonText(job.code, job.message) });
        } else {
          toast({ id: "summon-queue-intake", kind: "info", title: t("spawnQueue.sent"), body: t("spawnQueue.sentHelp") });
        }
        return job;
      } catch (error) {
        toast({ id: "summon-queue-intake", kind: "error", title: t("spawnQueue.failed"), body: reasonText(error.code, error.detail) });
      }
      return;
    }
    ui.busy.add("spawn");
    renderSelection();
    const tid = toast({ kind: "pending", title: t("toast.summon.pending", { name: u.name, n: count, team: teamName(team) }) });
    const before = { baseline: S.statMatch.baseline?.id, matched: S.statMatch.matched };
    try {
      const job = await RT.command("spawn", { unit_id: id, team, count });
      // A failed batch can still leave units behind (equal stats stops mid-batch); they count until cleaned up.
      if (job.spawned) ui.roster[team][id] = (ui.roster[team][id] || 0) + job.spawned;
      if (job.spawned && team === "neutral") ui.lastSolo = { id, count };
      if (job.status === "succeeded" && job.warning === "matchFailed") {
        toast({ id: tid, kind: "warning", title: t("toast.summon.matchWarn", { name: u.name, n: job.spawned }), body: t("toast.summon.matchWarn.body", { n: job.spawned }), actions: [{ label: t("history.open"), action: "open-history" }] });
      } else if (job.status === "succeeded") {
        const title = team === "neutral" ? t("toast.summon.okNeutral", { name: u.name, n: job.spawned })
          : team === "companion" ? t("toast.summon.okCompanion", { name: u.name, n: job.spawned }) : t("toast.summon.ok", { name: u.name, n: job.spawned, team: teamName(team) });
        toast({ id: tid, kind: "success", title, body: matchNote(before, job.spawned) });
      } else if (job.status === "uncertain") {
        toast({ id: tid, kind: "warning", title: t("toast.summon.uncertainTitle"), body: t("toast.summon.uncertain"), actions: [{ label: t("history.open"), action: "open-history" }] });
      } else {
        toast({ id: tid, kind: "error", title: t("toast.summon.fail", { name: u.name }), body: reasonText(job.code, job.message), actions: [{ label: t("history.open"), action: "open-history" }] });
      }
      return job;
    } catch (error) {
      toast({ id: tid, kind: "error", title: t("toast.notSent"), body: reasonText(error.code, error.detail) });
      return {status:"failed",message:error.detail||error.message};
    } finally {
      ui.busy.delete("spawn");
      renderDock();
    }
  }
  async function run(action, { busyKey = action, pendingTitle, ok, failed, payload } = {}) {
    if (ui.busy.has(busyKey)) return null;
    ui.busy.add(busyKey);
    renderDock();
    const tid = pendingTitle ? toast({ kind: "pending", title: pendingTitle }) : undefined;
    try {
      const job = await RT.command(action, payload);
      if (job.status === "succeeded") {
        const done = ok?.(job);
        if (done) toast({ id: tid, kind: "success", ...(typeof done === "string" ? { title: done } : done) });
        else if (tid) dismissToast(tid);
      }
      else toast({ id: tid, kind: job.status === "uncertain" ? "warning" : "error", title: t(job.status === "uncertain" ? "history.state.uncertain" : "toast.failed"), body: reasonText(job.code, job.message), ...failed?.(job) });
      return job;
    } catch (error) {
      toast({ id: tid, kind: "error", title: t("toast.notSent"), body: reasonText(error.code, error.detail) });
      return null;
    } finally {
      ui.busy.delete(busyKey);
      renderDock();
    }
  }
  function canClear() {
    return RT.online() && (fieldTotal()>0 || S.fight!=="idle" || !!S.cleanup || !!summonsWaiting()) && !ui.busy.has("stop");
  }
  function clearLabel() {
    if (S.cleanup) return cmText("继续清理","Retry clear");
    if (!fieldTotal() && summonsWaiting()) return cmText("取消排队","Cancel queue");
    return t("field.stop");
  }
  function confirmStop() {
    // Nothing left to remove: only the unfinished part of the last cleanup, no need to confirm.
    if (fieldTotal() === 0 && !summonsWaiting()) { stopAll(); return; }
    openDialog("confirm", `<div class="dialog-head"><h2 id="dlg-title">${esc(t("stop.confirmTitle"))}</h2></div>
      <div class="dialog-body"><p>${esc(t("stop.confirmBody", { n: fieldTotal() }))}</p>${summonsWaiting() ? `<p>${esc(cmText("同时取消排队请求","Queued requests to cancel"))} · ${Number(S.summonQueue.waiting||0)+Number(S.summonQueue.transit||0)}${S.summonQueue.running ? cmText("（另有一项执行中）"," (+ one in progress)") : ""}</p>` : ""}${S.statMatch.baseline ? `<p class="dialog-note">${icon("scale", "icon-sm")}<span>${esc(t("stop.matchReset"))}</span></p>` : ""}</div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.cancel"))}</button><button class="btn btn-danger-solid" type="button" data-action="stop-confirm" data-autofocus>${icon("trash", "icon-sm")}${esc(t("field.stop"))}</button></div>`, "dialog-sm");
  }
  async function stopAll() {
    closeDialog();
    if (ui.busy.has("stop")) return;
    abandonPlacement();
    ui.busy.add("stop");
    renderDock();
    const tid = toast({ kind: "pending", title: t("toast.stop.pending") });
    try {
      let job = await RT.command("stop");
      const cleared = job.cleared || 0;
      // arena_controller.lua restores before it destroys, so a unit still alive at that moment leaves
      // one record that only the next pass can drop. That pass destroys nothing; do it in this click.
      if (job.code === "restorePending") job = await RT.command("stop");
      if (job.status === "succeeded") toast({ id: tid, kind: "success", title: t("toast.stop.ok", { n: cleared }) });
      else if (S.cleanup && S.cleanup !== "spawn_uncertain") toast({ id: tid, kind: "warning", title: t("toast.stop.partial"), body: t("toast.stop.partial.body"), actions: [{ label: t("field.unfinished.again"), action: "stop-again" }] });
      else toast({ id: tid, kind: job.status === "uncertain" ? "warning" : "error", title: t("toast.failed"), body: reasonText(job.code, job.message) });
      if (job.status === "succeeded" || RT.owned() === 0) ui.roster = { blue: {}, red: {}, neutral: {}, companion: ui.roster.companion };
    } catch (error) {
      toast({ id: tid, kind: "error", title: t("toast.notSent"), body: reasonText(error.code, error.detail) });
    } finally {
      ui.busy.delete("stop");
      renderDock();
    }
  }
  let placement=null, previewPlan=null;
  const planKey = item => [item.team,(item.path||item.id).toLowerCase(),String(item.formation)].join("|");
  function planFromReport(report) {
    if (!report || report.schema!==1 || report.truncated || report.relay?.enabled || !Array.isArray(report.units)) return null;
    const rows=new Map();
    for (const u of report.units) {
      if (u.escort || u.summoned || u.reserve || !["blue","red"].includes(u.team)) continue;
      const id=u.classPath?.split(".").pop()?.replace(/_C$/,"");
      if (!id) return null;
      const row={id,path:u.classPath,team:u.team,n:0,formation:ENTOURAGE_UNITS.has(id) && typeof u.formation==="boolean" ? u.formation : null};
      const key=planKey(row);
      if (!rows.has(key)) rows.set(key,row);
      rows.get(key).n++;
    }
    const items=[...rows.values()];
    const base=report.baselineUnit?.split(".").pop()?.replace(/_C$/,"");
    if (base) items.sort((a,b)=>Number(b.id===base)-Number(a.id===base));
    const mode=["match","custom","game"].includes(report.statsMode)?report.statsMode:"game";
    return ["blue","red"].every(team=>items.some(r=>r.team===team)) ?
      {items,mode,values:mode==="custom" && report.customValues && !Array.isArray(report.customValues)?report.customValues:null} : null;
  }
  function planText(item) {
    const rule=item.formation==null?"":item.formation?cmText(" · 带队"," · entourage"):cmText(" · 单体"," · solo");
    return teamName(item.team)+" · "+(byId.get(item.id)?.name || item.id)+" ×"+item.n+rule;
  }
  function listPlans() { const v=store.get("savedLineups",[]);return Array.isArray(v)?v:[]; }
  function savePlans(v) {
    store.set("savedLineups",v);
    if (JSON.stringify(listPlans())!==JSON.stringify(v)) throw Error(cmText("未能保存阵容","Could not save lineup"));
  }
  function planPreview(plan,save) {
    previewPlan=plan;
    if (!plan) { toast({kind:"warning",title:cmText("需要完整的普通对局开场记录","A complete non-relay opening lineup is required")});return; }
    const name=plan.name || plan.items.slice(0,2).map(r=>byId.get(r.id)?.name || r.id).join(" / ");
    const title=save?cmText("收藏本局阵容","Save this lineup"):cmText("摆场预览","Lineup preview");
    openDialog("lineup-preview",`<div class="dialog-head"><h2 id="dlg-title">${esc(title)}</h2></div><div class="dialog-body">
      ${save?`<label>${cmText("阵容名称","Lineup name")} <input id="lineup-name" maxlength="64" value="${esc(name.slice(0,64))}"></label>`:`<h3>${esc(name)}</h3>`}
      <p>${esc(t("stats.mode."+plan.mode))}${plan.mode==="custom" && !plan.values?cmText(" · 沿用当前自定义数值"," · uses current custom values"):""}</p>
      <ul>${plan.items.map(r=>"<li>"+esc(planText(r))+"</li>").join("")}</ul>
      ${save?"":`<p>${cmText("将清理当前擂台，按以上阵容摆场。","This clears the current arena and places the lineup shown above.")}</p>`}
      </div><div class="dialog-foot"><button class="btn btn-ghost" data-action="dialog-close">${esc(t("common.cancel"))}</button>
      <button class="btn btn-primary" data-action="${save?"lineup-commit":"lineup-place"}" ${!save && (!RT.ready() || S.summonQueue?.on || ui.busy.has("rematch"))?"disabled":""}>${save?cmText("保存","Save"):S.summonQueue?.on?t("spawnQueue.disableFailed"):cmText("确认摆场","Place lineup")}</button></div>`);
  }
  function openPlans() {
    const rows=listPlans();
    openDialog("lineups",`<div class="dialog-head"><h2 id="dlg-title">${cmText("阵容收藏","Saved lineups")}</h2></div><div class="dialog-body">
      ${rows.length?rows.map((p,i)=>`<div class="row"><div class="row-main">${esc(p.name)}</div><button class="btn btn-secondary" data-action="lineup-preview" data-index="${i}">${cmText("预览","Preview")}</button>
      <button class="btn btn-ghost" data-action="lineup-delete" data-index="${i}">${cmText("移除","Remove")}</button></div>`).join(""):cmText("在「最近一场对局」中收藏开场阵容。","Save an opening lineup from Latest Match.")}</div>
      <div class="dialog-foot"><button class="btn btn-primary" data-action="dialog-close">${esc(t("common.close"))}</button></div>`);
  }
  let restoredPlacementSession=null;
  function checkpoint(p, inFlight=false) {
    store.set("lineupInProgress",p?{...p,inFlight}:null);
  }
  function restorePlacement() {
    const session=S.arenaRosterSession;
    if(!session || restoredPlacementSession===session)return;
    restoredPlacementSession=session;
    if(placement?.session===session)return;
    const saved=store.get("lineupInProgress",null);
    placement=saved?.session===session && Array.isArray(saved.plan?.items) && saved.done ? saved:null;
    if(placement){
      placement.uncertain=placement.uncertain || placement.inFlight;
      placement.error=placement.uncertain ? cmText("上一次操作的回执未确认，请核对后重新摆场","Previous outcome unconfirmed. Inspect before starting over.") :
        cmText("上次摆场尚未完成，请核对名册后继续","Previous placement unfinished. Resume after checking the roster.");
    }
  }
  function abandonPlacement() {
    if (placement) {
      placement={...placement,uncertain:false,phase:"clear",done:{},error:cmText("已停止摆场，可重新开始","Placement stopped. You can restart.")};
      checkpoint(placement);
    }
  }
  function placementBanner() {
    restorePlacement();
    if (!placement || placement.session!==S.arenaRosterSession || !placement.error) return "";
    const row=placement.plan.items.find(r=>(placement.done[planKey(r)]||0)<r.n);
    const missing=row?planText({...row,n:row.n-(placement.done[planKey(row)]||0)}):cmText("阵容已齐","Lineup complete");
    return `<div class="callout callout-amber"><div class="callout-body"><strong>${esc(missing)}</strong><span>${esc(placement.error)}</span>
      <div class="callout-actions"><button class="btn btn-primary btn-sm" data-action="placement-resume" ${placement.uncertain || ui.busy.has("rematch") || S.summonQueue?.on?"disabled":""}>${cmText("继续","Resume")}</button>
      <button class="btn btn-secondary btn-sm" data-action="placement-restart" ${ui.busy.has("rematch")?"disabled":""}>${cmText("重新摆场…","Start over…")}</button></div></div></div>`;
  }
  function startPlacement(plan,fight) {
    if (ui.busy.has("rematch") || !RT.ready() || S.summonQueue?.on) return;
    if (!plan?.items?.length || plan.items.some(r=>r.path && RT.lineupUnit ? !RT.lineupUnit(r.path) : !byId.has(r.id) || (S.summonLimits && !S.summonLimits[r.id]))) {
      toast({kind:"warning",title:cmText("阵容中有当前目录不可召唤的角色","This lineup contains an unavailable fighter")}); return;
    }
    placement={plan,fight,session:S.arenaRosterSession,phase:"clear",done:{},error:"",uncertain:false};
    restoredPlacementSession=placement.session;checkpoint(placement);closeDialog();return resumePlacement();
  }
  async function resumePlacement() {
    const p=placement;
    if (!p || p.uncertain || ui.busy.has("rematch") || !RT.ready() || S.summonQueue?.on) return;
    const current=()=>{if (p!==placement || p.session!==S.arenaRosterSession || !RT.ready() || S.summonQueue?.on)
      throw Error(cmText("会话或队列状态已变化","Session or queue state changed"));};
    const send=async(action,payload)=>{current();const j=await RT.command(action,payload);current();return j;};
    const expect=j=>{if(j.status!=="succeeded")throw Error(reasonText(j.code,j.detail||j.message));};
    ui.busy.add("rematch");
    const retry=!!p.error && p.phase==="spawn";p.error="";
    const tid=toast({kind:"pending",title:p.fight?t("toast.rematch.pending"):cmText("正在摆场…","Placing lineup…")});
    renderDock();
    try {
      if (p.phase==="clear") {
        let j=await send("stop");if(j.code==="restorePending")j=await send("stop");expect(j);
        ui.roster={blue:{},red:{},neutral:{},companion:ui.roster.companion};p.done={};p.phase="settings";
      }
      if (p.phase==="settings") {
        const mode=p.plan.mode;
        if (mode!==S.statMatch.mode || (mode==="custom" && p.plan.values)) {
          const values=mode==="custom"?(p.plan.values || (await RT.statSettings()).values):undefined;
          expect(await send("set_stat_mode",{mode,values}));
        }
        p.phase="spawn";checkpoint(p);
      }
      if (retry && RT.arenaRoster) {
        const live=await RT.arenaRoster();current();
        if (!live.ready || !live.editable || live.session!==p.session) throw Error(cmText("等待当前地图名册就绪","Waiting for the current roster"));
        const actual={};
        for(const u of live.units){
          if(u.helper===true)continue;
          if(u.helper!==false || u.state!=="alive")throw Error(cmText("场上有未确认或倒地单位，请检查阵容","Check the unconfirmed or downed fighters"));
          const id=rosterUnitId(u),formation=ENTOURAGE_UNITS.has(id)?u.formation:null;
          const matched=p.plan.items.find(r=>r.team===u.team && (r.path?r.path.toLowerCase()===u.path.toLowerCase():r.id===id) &&
            (r.formation===null || r.formation===formation));
          if(!matched)throw Error(cmText("场上有原阵容以外的单位，请检查后重新摆场","Unexpected fighter on the field. Inspect before starting over."));
          const key=planKey(matched);
          actual[key]=(actual[key]||0)+1;
        }
        if(Object.keys(actual).some(k=>!p.plan.items.some(r=>planKey(r)===k)) ||
          p.plan.items.some(r=>(actual[planKey(r)]||0)!==(p.done[planKey(r)]||0)))
          throw Error(cmText("名册与回执不一致，请稍后重试或重新摆场","Roster differs from receipts. Retry after refresh or start over."));
        if(S.statMatch.mode!==p.plan.mode && Object.keys(actual).length)
          throw Error(cmText("数值模式已更改，请重新摆场","Stat mode changed; start over to reapply it."));
        p.done=actual;
      }
      for(const row of p.plan.items){
        const key=planKey(row);
        while((p.done[key]||0)<row.n){
          const n=Math.min(8,RT.lineupUnit?.(row.path)?.limit || S.summonLimits?.[row.id] || 8,row.n-(p.done[key]||0));
          toast({id:tid,kind:"pending",title:cmText("正在召唤","Summoning"),body:planText({...row,n})});
          const payload={team:row.team,unit_id:row.id,count:n};
          if(row.path)payload.class_path=row.path;
          if(typeof row.formation==="boolean")payload.formation=row.formation;
          checkpoint(p,true);
          let j;try {j=await send("spawn",payload);}catch(e){p.uncertain=true;throw e;}
          const count=j.spawned;
          if(j.status==="uncertain" || !Number.isInteger(count) || count<0 || count>n){p.uncertain=true;throw Error(cmText("召唤结果未知，请核对后重新摆场","Unknown spawn outcome. Inspect the field before starting over."));}
          p.done[key]=(p.done[key]||0)+count;
          ui.roster[row.team][row.id]=(ui.roster[row.team][row.id]||0)+count;
          checkpoint(p);expect(j);if(count!==n)throw Error(cmText("仅部分单位到场","Only part of the batch arrived"));
        }
      }
      if(p.fight){
        checkpoint(p,true);
        let result;
        try {result=await send("start");}catch(e){p.uncertain=true;throw e;}
        if(result.status==="uncertain")p.uncertain=true;
        expect(result);
      }
      placement=null;checkpoint(null);toast({id:tid,kind:"success",title:p.fight?t("toast.rematch.ok"):cmText("阵容已摆好","Lineup placed")});
    }catch(e){if(placement===p){p.error=e.message||String(e);checkpoint(p);toast({id:tid,kind:"warning",title:p.fight?t("toast.rematch.fail"):cmText("摆场未完成","Placement incomplete"),body:p.error});}}
    finally{ui.busy.delete("rematch");renderDock();}
  }
  async function rematch() {
    if (S.summonQueue?.on || ui.busy.has("rematch"))return;
    if(placement?.session===S.arenaRosterSession && placement?.error)return resumePlacement();
    const session=S.arenaRosterSession;
    let plan=null;
    if(RT.latestMatchReport){
      try {
        const report=await RT.latestMatchReport();
        if(report?.session && report.session===session){
          plan=planFromReport(report);
          if(!plan){planPreview(null,false);return;}
        }
      }
      catch(e){toast({kind:"error",title:t("matchReport.error")});return;}
    }
    if(session!==S.arenaRosterSession)return;
    if(!plan){
      const items=["blue","red"].flatMap(team=>Object.entries(ui.roster[team]).map(([id,n])=>({id,n,team,
        formation:ENTOURAGE_UNITS.has(id)?unitRuleValue(id,"entourage")==="on":null})));
      const base=S.statMatch.baseline?.id;items.sort((a,b)=>Number(b.id===base)-Number(a.id===base));
      if(!["blue","red"].every(t=>items.some(x=>x.team===t)))return;
      plan={items,mode:S.statMatch.mode,values:null};
    }
    return startPlacement(plan,true);
  }

  // ---------- Hotkey capture ----------
  function startCapture(target) {
    if (target.kind === "global" && keyNeedsUpdate(target.action)) return;
    ui.capture = target;
    ui.keyNote = null;
    ui.unitKeyError = "";
    ui.poolKeyError = "";
    rerenderCaptureHost();
    if (S.xboxKeysSupported) window.PGXbox.capture(() => ui.capture === target && S.xboxKeysSupported, binding => {
      if (target.kind === "global") handleGlobalCapture(null, binding);
      else if (target.kind === "pool") handlePoolCapture(null, binding);
      else handleUnitCapture(null, binding);
    }, cancelCapture);
  }
  function cancelCapture() {
    const host = ui.capture;
    ui.capture = null;
    if (host) rerenderCaptureHost(host);
  }
  // A function key captured in the 观战 card (host "view") redraws only that card, not the whole arena page.
  function rerenderCaptureHost(host = ui.capture) {
    if (!host) return;
    if (host.kind === "unit") renderSelection();
    else if (host.kind === "pool" && ui.page === "pool") renderPage();
    else if (host.host === "view") renderView();
    else if (host.host === "hun") window.PGHun?.keysChanged?.();
    else if (ui.page === "hotkeys") renderPage();
  }
  // Redraws where a function key is shown: the 观战 card, the Hun page's summon keys, or the hotkeys page.
  function redrawKeyHost(host) {
    if (host === "view") renderView();
    else if (host === "hun") window.PGHun?.keysChanged?.();
    else renderPage();
  }
  // configure_keys always carries all the bindings; action names the row that shows the result
  // (none for "clear all", which reports in a toast), host the card it is in.
  async function saveGlobalKeys(bindings, note, action = ui.capture?.action, host = ui.capture?.host || "") {
    ui.capture = null;
    ui.keyNote = action ? { action, host, type: "saving" } : null;
    ui.keysSaving = true;
    redrawKeyHost(host);
    let ok = false, text;
    try {
      const job = await RT.command("configure_keys", { bindings });
      ok = job.status === "succeeded";
      text = ok ? note : reasonText(job.code, job.message);
    } catch (error) {
      text = reasonText(error.code, error.detail);
    }
    ui.keysSaving = false;
    // Set in the 观战 card: a toast says it worked; the row keeps only a problem.
    if (action && host === "view") {
      ui.keyNote = ok ? null : { action, host, type: "err", text };
      if (ok) toast({ kind: "success", title: note });
    } else if (action) ui.keyNote = { action, host, type: ok ? "ok" : "err", text };
    else toast({ kind: ok ? "success" : "error", title: ok ? note : t("toast.failed"), body: ok ? "" : text });
    if (host === "view") renderView();
    else if (host === "hun") window.PGHun?.keysChanged?.();
    else if (ui.page === "hotkeys") renderPage();
  }
  function handleGlobalCapture(e, got = readCapture(e)) {
    const { action, host = "" } = ui.capture;
    const redraw = () => redrawKeyHost(host);
    // An unusable key keeps the box listening, so the player can just press another one.
    const refuse = text => { ui.keyNote = { action, host, type: "err", text }; redraw(); };
    if (got.error) { refuse(got.error); return; }
    const label = vkLabel(got.code, got.mods), mine = S.keys[action];
    if (mine && mine.code === got.code && mine.mods === got.mods) { cancelCapture(); return; }
    const owner = keyOwner(got.code, got.mods, { action });
    if (owner?.kind === "pool") { refuse(poolClash(owner.pool)); return; }
    if (owner?.kind === "unit") { refuse(clashText(got, S.unitKeys[owner.id], t("keys.owner.unit", { name: byId.get(owner.id)?.name || owner.id })) + t("keys.clash.unitFix")); return; }
    if (owner) {
      ui.keyNote = { action, host, type: "conflict", key: got, other: owner.action, text: clashText(got, S.keys[owner.action], t("keys.owner.action", { action: t("keys.action." + owner.action) })) };
      ui.capture = null;
      redraw();
      return;
    }
    saveGlobalKeys({ ...S.keys, [action]: got }, t("toast.key.saved", { action: t("keys.action." + action), key: label }));
  }
  async function handleUnitCapture(e, got = readCapture(e)) {
    const id = ui.capture.id, u = byId.get(id);
    if (got.error) { ui.unitKeyError = got.error; renderSelection(); return; }
    const { code, mods } = got;
    const owner = keyOwner(code, mods, { unitId: id });
    const reason = owner?.kind === "unit" ? clashText(got, S.unitKeys[owner.id], t("keys.owner.unit", { name: byId.get(owner.id)?.name || owner.id })) + t("keys.clash.unitFix")
      : owner?.kind === "pool" ? poolClash(owner.pool)
      : owner ? clashText(got, S.keys[owner.action], t("keys.owner.action", { action: t("keys.action." + owner.action) })) + t("keys.clash.actionFix") : "";
    ui.capture = null;
    if (reason) { ui.unitKeyError = reason; renderSelection(); return; }
    ui.unitKeyError = "";
    if (ui.selectedId === id) clearTimeout(ui.unitKeyTimer);
    renderSelection();
    try {
      const job = await RT.command("configure_unit_key", { unit_id: id, code, mods, team: ui.team, count: ui.count });
      if (job.status === "succeeded") toast({ kind: "success", title: t("toast.unitKey.saved", { name: u.name, key: vkLabel(code, mods) }) });
      else {
        ui.unitKeyError = reasonText(job.code, job.message);
        toast({ kind: job.status === "uncertain" ? "warning" : "error", title: t(job.status === "uncertain" ? "history.state.uncertain" : "toast.failed"), body: ui.unitKeyError });
      }
    } catch (error) {
      toast({ kind: "error", title: t("toast.notSent"), body: reasonText(error.code, error.detail) });
    }
    renderSelection();
    if ($("#grid")) renderGrid();
  }

  // ---------- Hotkeys page ----------
  function keyRowHTML(action) {
    const usable = RT.online() && !keyNeedsUpdate(action);
    const capturing = ui.capture?.kind === "global" && ui.capture.action === action;
    const transient = ui.keyNote?.action === action ? ui.keyNote : null;
    const note = transient && transient.type !== "ok" ? transient : savedKeyError(action) || transient;
    let noteHTML = "";
    if (capturing && note?.type === "err") noteHTML = `<div class="key-note err">${esc(note.text)}</div>`;
    else if (note?.type === "conflict") noteHTML = `<div class="key-note err">${esc(note.text)} <button class="btn-link" type="button" data-action="key-swap">${icon("swap", "icon-sm")} ${esc(t(S.keys[action] ? "keys.swap" : "keys.take"))}</button></div>`;
    else if (note?.type === "ok") noteHTML = `<div class="key-note ok">${icon("check", "icon-sm")} ${esc(note.text)}</div>`;
    else if (note?.type === "err") noteHTML = `<div class="key-note err">${esc(note.text)}</div>`;
    const side = capturing
      ? `<span class="capture-box">${icon("keyboard", "icon-sm")}${esc(t("keys.capture"))}</span><button class="btn btn-ghost btn-sm" type="button" data-action="key-cancel">${esc(t("common.cancel"))}</button>`
      : note?.type === "saving"
        ? `<span class="spinner"></span><span class="muted">${esc(t("keys.saving"))}</span>`
        : `${S.keys[action] ? keyCap(S.keys[action], "kbd-lg") : `<span class="key-unbound">${esc(t("keys.unbound"))}</span>`}
          <button class="btn btn-secondary btn-sm" type="button" data-action="key-capture" data-key-action="${action}" ${usable && !ui.keysSaving ? "" : "disabled"}>${esc(t(S.keys[action] ? "keys.change" : "keys.set"))}</button>
          ${S.keys[action] ? `<button class="icon-btn icon-btn-sm" type="button" data-action="key-clear" data-key-action="${action}" ${usable && !ui.keysSaving ? "" : "disabled"} aria-label="${esc(t("keys.clear"))}" title="${esc(t("keys.clear"))}">${icon("x", "icon-sm")}</button>` : ""}`;
    return `<div class="row key-row${capturing ? " is-capturing" : ""}${note?.type === "conflict" || (capturing && note?.type === "err") ? " has-error" : ""}">
      <span class="row-icon">${icon(KEY_ICONS[action] || "keyboard")}</span>
      <div class="row-main"><div class="row-title">${esc(t("keys.action." + action))}</div><div class="row-desc">${esc(t("keys.desc." + action))}</div>${RT.online() && keyNeedsUpdate(action) ? `<div class="key-note err">${esc(t(DIRECTOR_KEYS.includes(action) ? "cinema.update" : SELFIE_KEYS.includes(action) ? "selfie.update" : action.startsWith("eyes_") ? "eyes.update" : action.startsWith("weather_") ? "weather.update" : action === "dismiss_companions" ? "keys.dismiss.update" : "keys.hun.update"))}</div>` : ""}${noteHTML}</div>
      <div class="row-side">${side}</div>
    </div>`;
  }
  // One function key as a compact control beside a Hun summon button; the capture, clash and save
  // handling is the same as a row of the hotkeys page (host "hun" redraws only the Hun page's keys).
  function hunKeyHTML(action) {
    const needsUpdate = keyNeedsUpdate(action), usable = RT.online() && !needsUpdate && !ui.keysSaving;
    const capturing = ui.capture?.kind === "global" && ui.capture.action === action && ui.capture.host === "hun";
    const note = ui.keyNote?.action === action && ui.keyNote.host === "hun" ? ui.keyNote : savedKeyError(action);
    const key = S.keys[action];
    let control;
    if (capturing) control = `<span class="capture-box">${icon("keyboard", "icon-sm")}${esc(t("keys.capture"))}</span><button class="btn-link" type="button" data-action="key-cancel">${esc(t("common.cancel"))}</button>`;
    else if (note?.type === "saving") control = `<span class="spinner"></span>`;
    else control = `<button class="hun-key${key ? " is-set" : ""}" type="button" data-action="key-capture" data-key-action="${action}" data-key-host="hun" ${usable ? "" : "disabled"} title="${esc(needsUpdate ? t("keys.hun.update") : t(key ? "keys.change" : "keys.set"))}">${key ? keyCap(key) : `${icon("keyboard", "icon-sm")}<span>${t("minionRule.hotkey")}</span>`}</button>${key ? `<button class="icon-btn icon-btn-sm" type="button" data-action="key-clear" data-key-action="${action}" data-key-host="hun" ${usable ? "" : "disabled"} aria-label="${esc(t("keys.clear"))}" title="${esc(t("keys.clear"))}">${icon("x", "icon-sm")}</button>` : ""}`;
    let message = "";
    if (note?.type === "conflict") message = `<div class="key-note err">${esc(note.text)} <button class="btn-link" type="button" data-action="key-swap">${icon("swap", "icon-sm")} ${esc(t(key ? "keys.swap" : "keys.take"))}</button></div>`;
    else if (note?.type === "err") message = `<div class="key-note err">${esc(note.text)}</div>`;
    return { control, message, needsUpdate: RT.online() && needsUpdate };
  }
  // A function key the game in use cannot take yet: only a newer mod knows these actions.
  function savedKeyError(action) {
    const k = S.keys[action];
    if (!k?.error || !RT.online()) return null;
    const conflict = /^(.+) 已被其它Mod或UE4SS占用$/.exec(k.error);
    const text = conflict ? t("keys.externalConflict", { key: conflict[1] })
      : I18N.lang === "zh" ? k.error : t("keys.savedInactive", { key: keyLabel(k) });
    return { type: "err", text };
  }
  function keyNeedsUpdate(action) { return (DIRECTOR_KEYS.includes(action) && !S.cinemaKeysSupported) || ((action === "toggle_photo" || action === "photo_panel") && !S.studioKeysSupported) || (SELFIE_KEYS.includes(action) && !S.selfieKeysSupported) || (action.startsWith("eyes_") && !S.eyesKeysSupported) || (action.startsWith("weather_") && !S.weatherKeysSupported) || (action === "dismiss_companions" && !S.dismissKeySupported) || (/^hun_/.test(action) && !S.hunKeysSupported); }
  function hotkeysHTML() {
    const unitKeys = Object.entries(S.unitKeys), bound = Object.values(S.keys).filter(Boolean).length;
    return `<div class="stack">
      <div class="page-head"><div><h1 class="page-title">${esc(t("keys.title"))}</h1><p class="page-sub">${esc(t("keys.subtitle"))}</p></div>
        <button class="btn btn-ghost btn-sm" type="button" data-action="keys-clear-all" ${RT.online() && bound && !ui.keysSaving ? "" : "disabled"}>${icon("trash", "icon-sm")}${esc(t("keys.clearAll"))}</button></div>
      ${RT.online() ? "" : `<div class="callout callout-amber">${icon("gamepad")}<div class="callout-body"><strong>${esc(t("keys.offline.title"))}</strong><span>${esc(t("keys.offline.body"))}</span></div></div>`}
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("keys.global"))}</h2><span class="chip">${esc(t("keys.boundCount", { n: bound, total: Object.keys(S.keys).length }))}</span></div><p class="card-desc">${esc(t("keys.global.desc"))}</p>
        ${KEY_GROUPS.map(([group, actions]) => `<div class="section-label key-group">${esc(t("keys.group." + group))}</div><div class="rows">${actions.map(keyRowHTML).join("")}</div>`).join("")}</section>
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("keys.unit"))}</h2><span class="chip">${fmtNum(unitKeys.length)}</span></div><p class="card-desc">${esc(t("keys.unit.desc"))}</p>
        <div class="rows" style="margin-top:10px">${unitKeys.length ? unitKeys.map(([id, k]) => {
          const u = byId.get(id);
          return `<div class="row unitkey-item"><span class="avatar sp-${u?.species || "GuaiMian"}${u ? artClass(u) : ""}">${u ? avatarArt(u) : ""}<span class="avatar-initial">${esc(u?.initial || "?")}</span></span><div class="row-main"><div class="row-title">${esc(u?.name || id)}</div><div class="row-desc">${k.team ? `<span class="team-dot" style="background:var(--${k.team})"></span>` : ""}${esc(unitKeyUses(k))}</div></div><div class="row-side">${kbd(vkLabel(k.code, k.mods), "kbd-lg")}<button class="icon-btn icon-btn-sm" type="button" data-action="unitkey-remove" data-id="${id}" aria-label="${esc(t("keys.unit.remove"))}" title="${esc(t("keys.unit.remove"))}">${icon("x", "icon-sm")}</button></div></div>`;
        }).join("") : `<div class="row"><div class="row-main"><div class="row-desc">${esc(t("keys.unit.empty"))}</div></div><div class="row-side"><button class="btn btn-secondary btn-sm" type="button" data-action="nav" data-page="arena">${icon("swords", "icon-sm")}${esc(t("keys.unit.go"))}</button></div></div>`}</div></section>
      <details class="advanced"><summary><span class="row-icon">${icon("scan")}</span><div class="row-main"><div class="row-title">${esc(t("keys.advanced"))}</div><div class="row-desc">${esc(t("keys.advanced.desc"))}</div></div>${icon("chevron-down", "chev")}</summary>
        <div class="rows">${keyRowHTML("refresh_catalog")}</div></details>
    </div>`;
  }

  // ---------- Settings page ----------
  function compState(ok) { return ok ? `<span class="state-icon state-ok">${icon("check")}</span>` : `<span class="state-icon state-missing">${icon("alert")}</span>`; }
  // The mod is installed but is not the build this app ships (after an app update).
  const modOutdated = () => !!S.components?.some(c => c.id === "mod" && !c.ok && !c.missingScript && c.detail);
  function componentsHTML(showUninstall = false) {
    const removable = showUninstall && RT.setup?.uninstall && S.components?.some(c => c.id === "mod" && c.present);
    const uninstallBusy = !!uninstallView?.pending;
    const comps = (S.components || [{ id: "game", ok: !!gamePath(), detail: gamePath() ? "Steam" : "" }, { id: "loader", ok: S.installed, detail: "UE4SS 3.0.1" }, { id: "mod", ok: S.installed, detail: "v" + S.modVersion }]).map(c => [c.id, c.ok, c.missingScript || c.detail, c.warn, c.missingScript]);
    const missing = comps.some(c => !c[1]);
    return `<div class="comp-list">${comps.map(([id, ok, detail, warn, missingScript]) => `<div class="comp">${compState(ok)}<span class="comp-name">${esc(t("comp." + id))}<small>${esc(detail)}</small></span>${warn ? `<span class="chip chip-amber">${esc(t("comp.untested"))}</span>` : ""}<span class="${ok ? "muted" : ""}" style="font-size:12.5px">${esc(t(ok ? "comp.ok" : id === "mod" && detail && !missingScript ? "comp.outdated" : "comp.missing"))}</span></div>`).join("")}</div>
      ${ui.installing ? `<div style="margin-top:10px"><div class="progress"><i style="width:${Math.round(ui.installing.ratio * 100)}%"></i></div><div class="progress-meta"><span>${esc(t("comp.installing", { step: t("comp." + ui.installing.step) }))}</span><span>${Math.round(ui.installing.ratio * 100)}%</span></div></div>`
        : (missing || removable) ? `<div class="callout-actions">
          ${missing ? `<button class="btn btn-primary btn-sm" type="button" data-action="install-components" ${uninstallBusy ? "disabled" : ""}>${icon("download", "icon-sm")}${esc(t("comp.install"))}</button>` : ""}
          ${removable ? `<button class="btn btn-danger btn-sm" type="button" data-action="uninstall-components" ${uninstallBusy ? "disabled" : ""}>${icon("trash", "icon-sm")}${esc(t("comp.uninstall"))}</button>` : ""}
        </div>` : ""}`;
  }

  let uninstallView = null;
  function uninstallHTML(view) {
    const closeLabel = view.pending ? "common.close" : view.result ? "common.done" : "common.cancel";
    const close = `<button class="btn btn-secondary" type="button" data-action="dialog-close" data-autofocus>${esc(t(closeLabel))}</button>`;
    const backup = view.result?.backup;
    const stopped = S.gameRunning ? `<p class="inline-error">${esc(t("comp.uninstall.closeGame"))}</p>` : "";
    return `<div class="dialog-head"><h2 id="dlg-title">${esc(t(view.result ? "comp.uninstall.done" : "comp.uninstall"))}</h2></div>
      <div class="dialog-body">
        <p>${esc(t(view.result ? "comp.uninstall.doneBody" : "comp.uninstall.body"))}</p>
        ${view.result
          ? (backup ? `<p class="muted">${esc(t("comp.uninstall.backup"))}</p><div class="path-field"><span title="${esc(backup)}">${esc(backup)}</span></div>` : "")
          : `<div class="path-field">${icon("folder", "icon-sm")}<span title="${esc(view.path)}">${esc(view.path)}</span></div>
            ${stopped}${view.error ? `<p class="inline-error" role="status">${esc(view.error)}</p>` : ""}`}
      </div>
      <div class="dialog-foot">${close}
        ${view.result ? "" : `<button class="btn btn-danger-solid" type="button" data-action="uninstall-confirm" ${view.pending || S.gameRunning ? "disabled" : ""}>${esc(t(view.pending ? "comp.uninstall.busy" : "comp.uninstall"))}</button>`}
      </div>`;
  }

  function openUninstall() {
    if (!S.gamePath || ui.installing || uninstallView?.pending || !RT.setup?.uninstall) return;
    uninstallView = { path: S.gamePath, pending: false, result: null, error: "" };
    openDialog("uninstall", uninstallHTML(uninstallView), "dialog-sm");
  }

  async function confirmUninstall() {
    const view = uninstallView;
    if (dlg?.kind !== "uninstall" || !view || view.pending || view.result || S.gameRunning) return;
    view.pending = true;
    view.error = "";
    setDialog(uninstallHTML(view));
    try {
      view.result = await RT.setup.uninstall(view.path);
      if (dlg?.kind !== "uninstall") toast({ kind: "success", title: t("comp.uninstall.done") });
    } catch (error) {
      view.error = reasonText(error.code, error.detail);
      if (dlg?.kind !== "uninstall") toast({ kind: "error", title: t("comp.uninstall.failed"), body: view.error });
    } finally {
      view.pending = false;
      if (ui.page === "settings") renderPage();
      if (dlg?.kind === "uninstall" && uninstallView === view) setDialog(uninstallHTML(view));
    }
  }
  // ---------- Fun features (fun_features.lua) ----------
  // Player-only switches; the mod saves them, so they show the game's answer and wait for it to connect.
  const FUN = [["SHACHI", "shachi", "zap"], ["DEFLECT", "deflect", "shield"], ["DODGE", "dodge", "swap"]];
  function funState(feature) {
    const f = S.fun;
    if (feature === "SHACHI") return f.shachiState === "locked" ? ["green", t("fun.state.locked")]
      : f.shachiState === "failed" ? ["amber", t("fun.state.failed")] : ["", t("fun.state.waitMap")];
    if (f.guardState === "failed") return ["amber", t("fun.state.failed")];
    if (f.guardState === "off") return ["", t("fun.state.waitMap")];
    const n = feature === "DEFLECT" ? f.deflects : f.dodges;
    return n ? ["green", t(feature === "DEFLECT" ? "fun.state.deflects" : "fun.state.dodges", { n })] : ["", t("fun.state.waiting")];
  }
  function weatherHTML() {
    const state = S.weather || {}, selected = ui.weatherDraft || "clear_skies";
    const usable = RT.ready() && state.supported && !ui.busy.has("set_weather");
    const binding = S.keys["weather_" + selected];
    return `<section class="card"><div class="card-head"><h2 class="card-title">${esc(t("weather.title"))}</h2></div><div class="card-body">
      <p class="muted">${esc(t(!RT.ready() ? "weather.noWorld" : !state.supported ? "weather.update" : "weather.hint"))}</p>
      <div class="music-controls"><select class="select" id="weather-mode" aria-label="${esc(t("weather.title"))}">${I18N.weatherPresets.map(id => `<option value="${id}" ${id === selected ? "selected" : ""}>${esc(t("weather."+id))}</option>`).join("")}</select>
      <button class="btn btn-primary btn-sm" data-action="weather-apply" ${usable ? "" : "disabled"}>${esc(t("weather.apply"))}</button>
      <button class="btn btn-secondary btn-sm" data-action="weather-bind" ${RT.online() && S.weatherKeysSupported ? "" : "disabled"}>${esc(t("weather.bind"))} ${binding ? keyCap(binding) : ""}</button>
      <button class="btn btn-ghost btn-sm" data-action="weather-restore" ${usable && state.choice && state.choice !== "map" ? "" : "disabled"}>${esc(t("weather.restore"))}</button></div>
      <p class="muted">${esc(t("weather.status", {name:t("weather."+(state.choice || "map"))}))}</p></div></section>`;
  }
  async function setWeather(mode) {
    const request = run("set_weather", {payload:{mode}, ok:() => t(mode === "restore" ? "weather.map" : "weather.applied")});
    if (ui.page === "fun") renderPage();
    try { await request; } finally { if (ui.page === "fun") renderPage(); }
  }
  function funHTML() {
    const f = S.fun, online = RT.online(), usable = online && f.supported;
    const callout = !online ? ["info", "fun.offline"] : !f.supported ? ["alert", "fun.old"] : null;
    const rows = FUN.map(([feature, key, ic]) => {
      const on = f[key], busy = ui.busy.has("fun_" + feature);
      const [tone, text] = on && usable ? funState(feature) : ["", ""];
      return `<div class="row"><span class="row-icon">${icon(ic)}</span>
        <div class="row-main"><div class="row-title">${esc(t("fun." + feature + ".name"))}</div><div class="row-desc">${esc(t("fun." + feature + ".desc"))}</div>
          ${text ? `<div class="fun-state${tone ? " is-" + tone : ""}">${tone === "green" ? icon("check-circle", "icon-sm") : tone === "amber" ? icon("alert", "icon-sm") : icon("clock", "icon-sm")}<span>${esc(text)}</span></div>` : ""}</div>
        <button class="switch" type="button" role="switch" aria-checked="${on}" aria-busy="${busy}" data-action="fun-toggle" data-feature="${feature}" aria-label="${esc(t("fun." + feature + ".name"))}" ${usable && !busy ? "" : "disabled"}></button></div>`;
    }).join("");
    return `<div class="stack">
      <div class="page-head"><div><h1 class="page-title">${esc(t("fun.title"))}</h1><p class="page-sub">${esc(t("fun.subtitle"))}</p></div></div>
      ${callout ? `<div class="callout${callout[0] === "alert" ? " callout-amber" : ""}">${icon(callout[0])}<div class="callout-body"><span>${esc(t(callout[1]))}</span></div></div>` : ""}
      <section class="card"><div class="rows">${rows}</div></section>
      ${weatherHTML()}
      <p class="muted" style="font-size:12.5px">${esc(t("fun.note"))}</p>
    </div>`;
  }
  async function toggleFun(feature) {
    const key = FUN.find(([f]) => f === feature)?.[1];
    if (!key) return;
    const enabled = !S.fun[key], name = t("fun." + feature + ".name");
    const busyKey = "fun_" + feature;
    const pending = run("set_fun_feature", { busyKey, payload: { feature, enabled }, ok: () => t(enabled ? "toast.fun.on" : "toast.fun.off", { name }) });
    if (ui.page === "fun") renderPage();
    await pending;
    if (ui.page === "fun") renderPage();
  }
  // The save-repair report (save_repair.lua) comes in Chinese, one part per "；". In Chinese the parts are shown as they
  // come; in the other languages each known part is said in that language, unit and place names staying the game's.
  const REPAIR_NAMES = { "龙柱": "repair.name.longzhu", "雷当": "repair.name.leidang", "冷荼": "repair.name.lengtu", "其他单位写的剧情标记": "repair.name.others" };
  const repairList = text => text.split("、").map(name => {
    const many = /^其他单位的标记 (\d+) 条$/.exec(name);
    return many ? t("repair.name.othersN", { n: many[1] }) : REPAIR_NAMES[name] ? t(REPAIR_NAMES[name]) : name;
  }).join(t("repair.sep"));
  const REPAIR_LINES = [
    [/^没发现模组造成的存档问题/, () => t("repair.none")],
    [/^龙柱：卡在龙柱(\d+)（(.+)），走到它附近自动补上$/, m => t("repair.pillar.stuck", { n: m[1], map: m[2] })],
    [/^龙柱：已补好/, () => t("repair.pillar.fixed")],
    [/^龙柱：补写没成功/, () => t("repair.pillar.failed")],
    [/^雷当：已被记成打过(（读不到这一战打完没有）)?，/, m => t("repair.leidang.pending", { note: m[1] ? t("repair.leidang.unread") : "" })],
    [/^雷当：已关掉一阶段刷怪点/, () => t("repair.leidang.fixed")],
    [/^冷荼：阶段进度可能是模组写的/, () => t("repair.lengtu.armedMaybe")],
    [/^冷荼：阶段进度是模组写的/, () => t("repair.lengtu.armed")],
    [/^冷荼：已清掉/, () => t("repair.lengtu.cleared")],
    [/^冷荼：清阶段进度没成功/, () => t("repair.lengtu.failed")],
    [/^沐小葵：/, () => t("repair.react.muxiaokui")],
    [/^马车战：钩者/, () => t("repair.react.hookman")],
    [/^马车战：两个枪鬼差/, () => t("repair.react.gunners")],
    [/^没问题：(.+)$/, m => t("repair.fine", { list: repairList(m[1]) })],
    [/^读不到：(.+)（进游戏世界几秒后再点）$/, m => t("repair.unread", { list: repairList(m[1]) })],
  ];
  function repairLine(line) {
    if (I18N.lang === "zh") return line;
    for (const [pattern, say] of REPAIR_LINES) {
      const m = pattern.exec(line);
      if (m) return say(m);
    }
    return line;
  }
  function queueSettingsMessage(message = "") {
    const exact = {
      "等待存活状态读回": "queueSettings.message.waitAlive",
      "接力进行中，等待本方当前批次全部阵亡或退场": "queueSettings.message.waitWave",
      "接力模式未开启": "queueSettings.error.notEnabled",
      "接力已开始": "queueSettings.error.started",
      "参战存活状态未读回，暂不开始接力": "queueSettings.error.unread",
      "接力需要蓝红双方的首发或候补": "queueSettings.error.teams",
      "请先关闭排队，再切换模式或每批人数；关闭会取消候补": "queueSettings.error.modeActive",
      "排队设置保存未确认，旧设置继续生效": "queueSettings.error.save",
    };
    if (typeof exact[message] === "string") return t(exact[message]);
    if (message === "排队召唤已开启" || message === "排队召唤已关闭") return t("spawnQueue.changed");
    if (message === "间隔须为0.05–600秒，每批人数须为1–100") return t("queueSettings.invalid");
    let match = /^接力结束：(蓝方|红方)已无在场单位和候补$/.exec(message);
    if (match) return t("queueSettings.message.finished", { team: teamName(match[1] === "蓝方" ? "blue" : "red") });
    match = /^已入队，待执行 (\d+) 条$/.exec(message);
    if (match) return t("queueSettings.message.queued", { n: match[1] });
    match = /^已取消 (\d+) 条游戏内待执行召唤$/.exec(message);
    if (match) return t("queueSettings.message.cancelled", { reason: t("queueSettings.reason.cleared"), n: match[1] });
    match = /^(.*)，已取消 (\d+) 条待执行召唤$/.exec(message);
    if (match) {
      const reasons = { "首批存活未确认，未自动重复生成": "initialUnknown", "开战未确认，接力停止，已生成单位保留": "startFailed",
        "战斗已停止，取消剩余接力": "stopped", "游戏会话变化或尚未就绪": "session", "清空召唤队列": "cleared",
        "停止并清理": "cleared", "排队召唤已关闭": "disabled", "排队召唤已开启": "enabled" };
      let reason = typeof reasons[match[1]] === "string" ? t("queueSettings.reason." + reasons[match[1]]) : match[1];
      if (match[1].startsWith("召唤未完成：")) reason = t("queueSettings.reason.incomplete", { detail: match[1].slice(6) });
      return t("queueSettings.message.cancelled", { reason, n: match[2] });
    }
    return message;
  }
  function summonQueueSettingsHTML() {
    const q = S.summonQueue || {};
    const busy = ui.busy.has("set_summon_queue") || ui.busy.has("cancel_summon_queue") || ui.busy.has("configure_summon_queue");
    const unavailable = !RT.online() ? t("spawnQueue.offline")
      : !q.supported ? t("spawnQueue.old")
      : !q.on && !q.ready ? t("spawnQueue.notReady") : "";
    return `<div class="dock-title">${esc(t("spawnQueue.title"))}</div>
      <div class="control-list">
        ${q.settingsSupported ? `<div class="control-row"><div class="control-main"><div class="control-title">${esc(t("queueSettings.mode." + (["TIMED", "SINGLE", "WAVE"].includes(q.mode) ? q.mode : "TIMED")))}</div><div class="control-desc">${esc(t(q.mode === "WAVE" ? "queueSettings.summaryWave" : "queueSettings.summary", { seconds: q.intervalMs / 1000, blue: q.blueSlots, red: q.redSlots }))}</div></div><button class="btn btn-secondary btn-sm" data-action="queue-settings" ${busy ? "disabled" : ""}>${esc(t("queueSettings.configure"))}</button></div>` : ""}
        <div class="control-row${q.on ? " is-on" : ""}">
          <span class="control-icon">${icon("history")}</span>
          <div class="control-main"><div class="control-title">${esc(t("spawnQueue.ordered"))}<span class="chip chip-amber">${esc(t("common.experimental"))}</span></div>
            <div class="control-desc">${esc(t(q.settingsSupported ? (q.mode !== "TIMED" ? "queueSettings.relayHelp" : "queueSettings.timedHelp") : "spawnQueue.help"))}</div>
            ${unavailable ? `<div class="control-desc" id="summon-queue-unavailable">${esc(unavailable)}</div>` : ""}
          </div>
          <button class="switch" type="button" role="switch" aria-label="${esc(t("spawnQueue.enable"))}" aria-checked="${!!q.on}"
            ${unavailable ? 'aria-describedby="summon-queue-unavailable"' : ""} data-action="toggle-summon-queue"
            ${busy || unavailable ? "disabled" : ""}></button>
        </div>
        ${q.on ? `<div class="control-row">
          <span class="control-icon">${q.running ? '<span class="spinner" style="width:14px;height:14px"></span>' : icon("clock")}</span>
          <div class="control-main"><div class="control-title">${esc(q.settingsSupported && q.mode !== "TIMED" ? t("queueSettings.reserves", { blue: q.blueReserve, red: q.redReserve, generated: q.generated }) : t("spawnQueue.progress", { waiting: q.waiting, transit: q.transit, completed: q.completed }))}</div>
            <div class="control-desc">${esc(q.running ? t("spawnQueue.working") : queueSettingsMessage(q.message))}</div></div>
          <button class="btn btn-secondary btn-sm" type="button" data-action="cancel-summon-queue"
            ${busy || !RT.online() || !(q.waiting || q.transit) ? "disabled" : ""}>${esc(t("spawnQueue.cancel"))}</button></div>` : ""}
      </div>`;
  }

  function renderSummonQueueSettings() {
    const section = $("#dock-queue");
    if (section) section.innerHTML = summonQueueSettingsHTML();
    renderDockTabs();
  }

  async function changeSummonQueue(action, payload) {
    const result = run(action, { payload, ok: job => queueSettingsMessage(job.message) || t("spawnQueue.changed") });
    renderSummonQueueSettings();
    await result;
    renderSummonQueueSettings();
  }

  function openQueueSettings() {
    const q = S.summonQueue;
    if (!q?.settingsSupported) return;
    openDialog("queue-settings", `<div class="dialog-head"><h2 id="dlg-title">${esc(t("queueSettings.title"))}</h2><button class="icon-btn" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body stack">
        <label>${esc(t("queueSettings.modeLabel"))} <select id="queue-mode" ${q.on ? "disabled" : ""}>${["TIMED", "SINGLE", "WAVE"].map(v => `<option value="${v}" ${q.mode===v?"selected":""}>${esc(t("queueSettings.mode." + v))}</option>`).join("")}</select></label>
        <label>${esc(t("queueSettings.intervalLabel"))} <input id="queue-seconds" type="number" min="0.05" max="600" step="0.05" value="${q.intervalMs/1000}"></label>
        <div class="callout">${esc(t("queueSettings.intro"))}</div>
        <label>${esc(t("queueSettings.blueSlots"))} <input id="queue-blue" type="number" min="1" max="100" value="${q.blueSlots}" ${q.on ? "disabled" : ""}></label>
        <label>${esc(t("queueSettings.redSlots"))} <input id="queue-red" type="number" min="1" max="100" value="${q.redSlots}" ${q.on ? "disabled" : ""}></label>
        <p class="muted">${esc(t("queueSettings.details"))}</p>
      </div><div class="dialog-foot"><button class="btn btn-primary" data-action="queue-settings-save">${esc(t("common.save"))}</button></div>`);
  }
  async function saveQueueSettings() {
    const payload = { mode: $("#queue-mode").value, interval_ms: Math.round(Number($("#queue-seconds").value)*1000), blue_slots: Number($("#queue-blue").value), red_slots: Number($("#queue-red").value) };
    if (!Number.isInteger(payload.interval_ms) || payload.interval_ms<50 || payload.interval_ms>600000 || [payload.blue_slots,payload.red_slots].some(n=>!Number.isInteger(n)||n<1||n>100)) {
      toast({kind:"warning",title:t("queueSettings.invalid")});return;
    }
    const job = await run("configure_summon_queue", {payload, ok: () => t("queueSettings.saved", { seconds: payload.interval_ms / 1000 })});
    if (job?.status === "succeeded") closeDialog();
  }

  // ---------- Monster pool page ----------
  // A pool is a named set of units with a team, a count and a hotkey (monster_pool_keys.lua). Pressing the key, or
  // "summon once" here, draws each of the pool's units on its own. Edits stay in ui.poolDraft until Save.
  function poolList() {
    if (ui.poolDraft) return ui.poolDraft.pools;
    if (!S.monsterPools) return [];
    if (S.monsterPools.revision > 0) return S.monsterPools.pools;
    return [{ id: "pool-default", name: t("pool.default"), team: ui.team, count: ui.count,
      key_code: 0, modifiers: 0, unit_ids: ui.legacyPool }];
  }

  function selectedPool() {
    const pools = poolList();
    return pools.find(p => p.id === ui.poolId) || pools[0];
  }

  function poolDraftStale() {
    const draft = ui.poolDraft;
    return !!(draft && (draft.scope !== S.poolStatus.scope || draft.revision !== S.monsterPools?.revision ||
      (S.poolStatus.revision || 0) > draft.revision));
  }

  function editPoolList() {
    if (!S.monsterPools || poolDraftStale() || ui.busy.has("pool-save")) return null;
    if (!ui.poolDraft) ui.poolDraft = { scope: S.poolStatus.scope, revision: S.monsterPools.revision,
      pools: poolList().map(p => ({ ...p, unit_ids: [...p.unit_ids] })) };
    return ui.poolDraft.pools;
  }

  function updatePool(changes) {
    const id = selectedPool()?.id, pools = id && editPoolList();
    const pool = pools?.find(p => p.id === id);
    if (pool) Object.assign(pool, changes);
  }

  function poolKeyStatus(pool) {
    if (!pool?.key_code) return "";
    const previous = S.monsterPools?.pools.find(p => p.id === pool.id);
    if (!previous || pool.key_code !== previous.key_code || pool.modifiers !== previous.modifiers) return t("pool.afterSave");
    if (!RT.online()) return t("pool.connectRegister");
    if (!S.poolStatus.supported) return t("pool.old");
    if (S.poolStatus.revision !== S.monsterPools.revision) return t("pool.waitRegister");
    const status = S.poolStatus.keys[pool.id];
    return status?.active ? t("pool.registered")
      : status?.message || t("pool.waitRegister");
  }

  const POOL_TEAM_HINT = { blue: "pool.team.blue", red: "pool.team.red", neutral: "pool.team.neutral", companion: "pool.team.companion" };
  const poolMemberIds = pool => pool.unit_ids.map(RT.poolUnitId);
  const poolCountScope = () => S.poolStatus?.scope || "local";
  const poolMemberCountKey = (pool, id) => JSON.stringify([poolCountScope(), pool.id, id]);
  const poolMemberOverride = (pool, id) => ui.poolMemberCounts?.get(poolMemberCountKey(pool, id));
  const poolMemberCount = (pool, id) => Math.max(0, Math.min(poolMemberOverride(pool, id) ?? pool.count, poolRoom(id)));
  function savePoolMemberCount(pool, id, value) {
    if (!pool || !poolMemberIds(pool).includes(id)) return false;
    const text = String(value).trim(), n = text === "" ? null : Number(text);
    if (n !== null && (!/^\d+$/.test(text) || !Number.isInteger(n) || n < 1 || n > 100)) return false;
    const next = new Map(ui.poolMemberCounts || []), key = poolMemberCountKey(pool, id);
    if (n === null) next.delete(key); else { next.delete(key); next.set(key, n); }
    while (next.size > 6144) next.delete(next.keys().next().value);
    const saved = Object.fromEntries(next);
    store.set("poolMemberCounts", saved);
    if (JSON.stringify(store.get("poolMemberCounts", null)) !== JSON.stringify(saved)) return false;
    ui.poolMemberCounts = next;
    return true;
  }
  // Units a pool can hold: the mod must know the unit's path in the game.
  const poolAddable = u => RT.demo || RT.poolUnitPath(u.id) !== u.id;

  function poolItemMeta(pool) {
    return t("pool.meta", { team: teamName(pool.team), count: pool.count, kinds: pool.unit_ids.length });
  }

  function poolListHTML(pools, pool, frozen) {
    return `<div class="pool-list" role="listbox" aria-label="${esc(t("nav.pool"))}">${pools.map(p => `<button class="pool-item${p.id === pool?.id ? " is-selected" : ""}" type="button" role="option" aria-selected="${p.id === pool?.id}" data-action="pool-open" data-id="${esc(p.id)}">
        <span class="team-dot" style="background:var(--${p.team})"></span>
        <span class="pool-item-main"><span class="pool-item-name">${esc(p.name || t("pool.unnamed"))}</span><span class="pool-item-meta">${esc(poolItemMeta(p))}</span></span>
        ${p.key_code ? kbd(vkLabel(p.key_code, p.modifiers)) : `<span class="pool-item-nokey">${esc(t("pool.noKey"))}</span>`}
      </button>`).join("")}
      <button class="pool-item pool-item-new" type="button" data-action="pool-new" ${!S.monsterPools || frozen || pools.length >= 24 ? "disabled" : ""}>${icon("plus", "icon-sm")}<span>${esc(t("pool.new"))}</span></button>
    </div>`;
  }

  function poolMembersHTML(pool, disabled) {
    if (!pool.unit_ids.length) return `<div class="pool-empty">${icon("grid")}<p>${esc(t("pool.empty"))}</p></div>`;
    return `<div class="pool-members">${pool.unit_ids.map(member => {
      const id = RT.poolUnitId(member), u = byId.get(id);
      const count = poolMemberCount(pool, id);
      return `<div class="pool-member${u?.boss ? " is-boss" : ""}"><span class="avatar sp-${u?.species || "GuaiMian"}${u ? artClass(u) : ""}">${u ? avatarArt(u) : ""}<span class="avatar-initial">${esc(u?.initial || "?")}</span></span>
        <span class="pool-member-name" title="${esc(u?.name || id)}">${esc(u?.name || id)}</span>
        <button class="icon-btn icon-btn-sm" type="button" data-action="pool-remove" data-id="${esc(member)}" aria-label="${esc(t("pool.remove"))} ${esc(u?.name || id)}" title="${esc(t("pool.remove"))}" ${disabled}>${icon("x", "icon-sm")}</button>
        <div class="pool-member-actions"><label class="pool-member-count">数量<input type="number" min="1" max="100" step="1" data-pool-member-count="${esc(id)}" value="${poolMemberOverride(pool, id) ?? ""}" placeholder="${t("poolCard.poolDefault")} ${pool.count}" aria-label="${esc(u?.name || id)} ${t("poolCard.countHint")}" ${disabled}></label>
        <button class="btn btn-secondary btn-sm" type="button" data-action="pool-member-summon" data-id="${esc(id)}" data-pool-id="${esc(pool.id)}" data-pool-scope="${esc(poolCountScope())}" title="${t("poolCard.oneTip")}" disabled>${count ? `${t("poolCard.summon")} ×${count}` : t("poolCard.summonOne")}</button></div></div>`;
    }).join("")}</div>`;
  }

  function poolPageHTML() {
    const pools = poolList(), pool = selectedPool();
    const busy = ui.busy.has("pool-save");
    const frozen = busy || poolDraftStale();
    const disabled = frozen ? "disabled" : "";
    const capturing = ui.capture?.kind === "pool" && ui.capture.id === pool?.id;
    const detail = pool ? `<div class="pool-detail">
        <section class="card">
          <div class="pool-head">
            <input class="pool-name" id="pool-name" value="${esc(pool.name)}" maxlength="48" placeholder="${esc(t("pool.name"))}" aria-label="${esc(t("pool.nameLabel"))}" ${disabled}>
            <button class="btn btn-ghost btn-sm" type="button" data-action="pool-duplicate" title="${esc(t("pool.duplicateHelp"))}" ${frozen || pools.length >= 24 ? "disabled" : ""}>${icon("copy", "icon-sm")}${esc(t("common.copy"))}</button>
            <button class="btn btn-ghost btn-sm" type="button" data-action="pool-delete" ${disabled}>${icon("trash", "icon-sm")}${esc(t("common.delete"))}</button>
          </div>
          <div class="pool-fields">
            <div class="field">
              <div class="field-label">${esc(t("pool.to"))}<small id="pool-team-hint">${esc(t(POOL_TEAM_HINT[pool.team]))}</small></div>
              <div class="team-seg" role="radiogroup" aria-label="${esc(t("pool.team"))}">
                ${TEAMS.map(team => `<button class="team-btn team-${team}" type="button" role="radio" aria-checked="${pool.team === team}" data-action="pool-team" data-team="${team}" ${disabled}><span class="team-dot"></span>${esc(teamName(team))}</button>`).join("")}
              </div>
            </div>
            <div class="field">
              <div class="field-label">${esc(t("pool.each"))}<small>${esc(t("pool.eachHelp"))}</small></div>
              <div class="count-row">
                <div class="stepper">
                  <button type="button" data-action="pool-count-step" data-step="-1" aria-label="${esc(t("common.decrease"))}" ${frozen || pool.count <= 1 ? "disabled" : ""}>${icon("minus")}</button>
                  <input id="pool-count" type="text" inputmode="numeric" value="${pool.count}" aria-label="${esc(t("pool.countLabel"))}" ${disabled}>
                  <button type="button" data-action="pool-count-step" data-step="1" aria-label="${esc(t("common.increase"))}" ${frozen || pool.count >= 100 ? "disabled" : ""}>${icon("plus")}</button>
                </div>
                <div class="count-presets">${[1, 3, 5, 10].map(n => `<button class="preset" type="button" data-action="pool-count-set" data-n="${n}" aria-pressed="${pool.count === n}" ${disabled}>${n}</button>`).join("")}</div>
              </div>
            </div>
            <div class="field">
              <div class="field-label">${esc(t("pool.hotkey"))}<small>${esc(t("pool.hotkeyHelp"))}</small></div>
              <div class="pool-key">
                <button class="${capturing ? "capture-box" : "btn btn-secondary btn-sm"}" type="button" data-action="pool-key" ${disabled}>${capturing ? t("pool.capture")
                  : pool.key_code ? kbd(vkLabel(pool.key_code, pool.modifiers)) + `<span>${esc(t("common.change"))}</span>` : icon("keyboard", "icon-sm") + t("pool.bind")}</button>
                ${pool.key_code && !capturing ? `<button class="btn btn-ghost btn-sm" type="button" data-action="pool-unbind" ${disabled}>${esc(t("pool.unbind"))}</button>` : ""}
                <span id="pool-key-status" class="pool-key-status"></span>
              </div>
              ${ui.poolKeyError ? `<div class="key-note err">${esc(ui.poolKeyError)}</div>` : ""}
            </div>
          </div>
          <div class="pool-try">
            <button class="btn btn-primary" type="button" id="pool-summon" data-action="pool-summon" disabled>${icon("zap", "icon-sm")}${esc(t("pool.summon"))}</button>
            <span id="pool-summon-note" class="muted"></span>
          </div>
        </section>
        <section class="card">
          <div class="card-head"><h2 class="card-title">${esc(t("pool.members"))}<span class="chip">${esc(t("pool.kinds", { n: pool.unit_ids.length }))}</span></h2>
            <div class="row-side">
              ${pool.unit_ids.length ? `<button class="btn btn-ghost btn-sm" type="button" data-action="pool-clear" ${disabled}>${esc(t("common.clear"))}</button>` : ""}
              <button class="btn btn-secondary btn-sm" type="button" data-action="pool-add-open" ${frozen || pool.unit_ids.length >= 256 ? "disabled" : ""}>${icon("plus", "icon-sm")}${esc(t("pool.add"))}</button>
            </div></div>
          ${poolMembersHTML(pool, disabled)}
        </section>
      </div>` : `<div class="pool-detail"><section class="card"><div class="pool-empty">${icon("grid")}<p>${S.monsterPools ? t("pool.none") : t("pool.loading")}</p></div></section></div>`;
    return `<div class="pool-page">
      <div class="page-head"><div><h1 class="page-title">${esc(t("nav.pool"))}</h1><p class="page-sub">${esc(t("pool.help"))}</p></div></div>
      <div class="pool-savebar" id="pool-savebar" hidden>
        <span id="pool-edit-note"></span>
        <button class="btn btn-ghost btn-sm" type="button" id="pool-discard" data-action="pool-discard" disabled>${esc(t("common.discard"))}</button>
        <button class="btn btn-primary btn-sm" type="button" id="pool-save" data-action="pool-save" disabled>${busy ? t("common.saving") : t("common.save")}</button>
      </div>
      <div class="pool-cols">${poolListHTML(pools, pool, frozen)}${detail}</div>
    </div>`;
  }

  // How many of a unit one summon may hold right now; 0 when it cannot be summoned.
  const poolRoom = id => (!byId.has(id) ? 0 : RT.demo ? 100 : S.summonLimits?.[id] || 0);
  function poolCandidates(pool) {
    return pool ? [...new Set(poolMemberIds(pool))].filter(id => poolRoom(id) > 0) : [];
  }
  // The same draw as monster_pool_keys.lua: each unit on its own, never more of a member than one summon allows.
  function poolDraw(pool, random = Math.random) {
    const choices = poolCandidates(pool), drawn = new Map();
    for (let i = 0; i < pool.count && choices.length; i++) {
      const at = Math.floor(random() * choices.length), id = choices[at];
      drawn.set(id, (drawn.get(id) || 0) + 1);
      if (drawn.get(id) >= poolRoom(id)) choices.splice(at, 1);
    }
    return [...drawn];
  }

  function poolSummonBlocker(pool, choices) {
    return ui.poolDraft ? t("pool.saveFirst") : (!RT.ready() || S.summonQueue?.ready === false) ? t("pool.needMap")
      : cleanupBlocker() || (ui.busy.has("spawn") || ui.busy.has("pool-summon") ? t("pool.working") : !choices.length ? t("pool.noneAllowed") : "");
  }
  function poolMemberBlocker(pool, id) {
    if (!pool || !poolMemberIds(pool).includes(id)) return t("poolCard.missing");
    return poolSummonBlocker(pool, poolCandidates(pool).filter(member => member === id));
  }

  function renderPoolSummon() {
    const pool = selectedPool(), button = $("#pool-summon");
    const stale = poolDraftStale();
    const save = $("#pool-save"), discard = $("#pool-discard"), editNote = $("#pool-edit-note"), bar = $("#pool-savebar");
    if (save) save.disabled = !ui.poolDraft || stale || ui.busy.has("pool-save");
    if (discard) discard.disabled = !ui.poolDraft || ui.busy.has("pool-save");
    const note = S.poolStatus.error ||
      (stale ? t("pool.stale")
        : ui.poolDraft ? t("pool.unsaved") : !S.monsterPools ? t("pool.loading") : "");
    if (editNote) editNote.textContent = note;
    if (bar) { bar.hidden = !note; bar.classList.toggle("is-error", !!(S.poolStatus.error || stale)); }
    if ($("#pool-key-status")) $("#pool-key-status").textContent = poolKeyStatus(pool);
    for (const single of $$("[data-action='pool-member-summon']")) {
      const id = single.dataset.id, input = single.closest(".pool-member")?.querySelector("[data-pool-member-count]");
      const count = pool && poolMemberCount(pool, id);
      single.disabled = !pool || !!poolMemberBlocker(pool, id) || input?.getAttribute("aria-invalid") === "true";
      single.textContent = count ? `${t("poolCard.summon")} ×${count}` : t("poolCard.summonOne");
      if (input && pool) input.placeholder = `${t("poolCard.poolDefault")} ${pool.count}`;
    }
    if (!button) return;
    const reason = poolSummonBlocker(pool, poolCandidates(pool));
    button.disabled = !!reason;
    if ($("#pool-summon-note")) $("#pool-summon-note").textContent = reason;
  }

  function createPool(from) {
    const pools = editPoolList();
    if (!pools || pools.length >= 24) return;
    const id = "pool-" + Date.now().toString(36) + Math.random().toString(36).slice(2, 10);
    const taken = name => pools.some(p => p.name === name);
    let name, n = 1;
    if (from) { name = from.name + t("pool.copySuffix"); while (taken(name)) name = from.name + t("pool.copySuffixCounter") + ++n; name = name.slice(0, 48); }
    else { while (taken(t("pool.namePrefix") + n)) n++; name = t("pool.namePrefix") + n; }
    // A copy keeps the members, team and count; a key belongs to one pool only.
    pools.push(from ? { ...from, id, name, key_code: 0, modifiers: 0, unit_ids: [...from.unit_ids] }
      : { id, name, team: "neutral", count: 1, key_code: 0, modifiers: 0, unit_ids: [] });
    ui.poolId = id; ui.poolKeyError = ""; ui.poolQuery = "";
    renderPage();
    $("#pool-name")?.select();
  }

  function deletePool() {
    const id = selectedPool()?.id, pools = id && editPoolList();
    if (!pools) return;
    pools.splice(pools.findIndex(p => p.id === id), 1);
    ui.poolId = ""; ui.poolKeyError = "";
    renderPage();
  }

  // ids: one unit id or several to add; or one member to remove.
  function changePool(ids, add) {
    const pool = selectedPool();
    if (!pool) return;
    if (!add) { updatePool({ unit_ids: pool.unit_ids.filter(member => member !== ids) }); renderPage(); return; }
    const have = new Set(poolMemberIds(pool)), members = [...pool.unit_ids];
    for (const id of [].concat(ids)) {
      if (members.length >= 256) break;
      if (!byId.has(id) || have.has(id)) continue;
      have.add(id);
      members.push(RT.poolUnitPath(id));
    }
    if (members.length === pool.unit_ids.length) return;
    updatePool({ unit_ids: members });
    renderPage();
  }

  function setPoolCount(n) {
    const count = Math.max(1, Math.min(100, Math.trunc(Number(n)) || 1));
    if (count === selectedPool()?.count) return;
    updatePool({ count });
    renderPage();
  }

  // ---------- Monster pool: the "add units" dialog ----------
  function poolPickUnits() {
    const pick = ui.poolPick, query = pick.query.trim().toLowerCase();
    return UNITS.filter(u => poolAddable(u) && (pick.type === "all" || (pick.type === "boss") === !!u.boss) &&
      (pick.chapter === "all" || String(u.ch) === pick.chapter) &&
      (!query || (u.name + " " + (u.zhName || "") + " " + u.id).toLowerCase().includes(query)));
  }
  function poolPickListHTML() {
    const pool = selectedPool(), have = new Set(pool ? poolMemberIds(pool) : []), pick = ui.poolPick;
    return poolPickUnits().map(u => {
      const inPool = have.has(u.id);
      return `<button class="pool-pick-item" type="button" role="option" aria-selected="${inPool || pick.checked.has(u.id)}" data-action="pool-pick-toggle" data-id="${esc(u.id)}" ${inPool ? "disabled" : ""}>
        <span class="avatar sp-${u.species}${u.boss ? " is-boss" : ""}${artClass(u)}">${avatarArt(u)}<span class="avatar-initial">${esc(u.initial || "?")}</span></span>
        <span class="pool-pick-main"><span class="pool-pick-name">${esc(u.name)}</span><span class="pool-pick-meta">${u.boss ? "BOSS · " : ""}${esc(u.map || chapterName(u.ch))}</span></span>
        <span class="pool-pick-state">${inPool ? t("pool.inPool") : icon("check", "icon-sm")}</span></button>`;
    }).join("") || `<p class="pool-pick-none">${esc(t("pool.noMatches"))}</p>`;
  }
  function poolPickFootHTML() {
    const pool = selectedPool(), have = new Set(pool ? poolMemberIds(pool) : []), pick = ui.poolPick;
    const open = poolPickUnits().filter(u => !have.has(u.id)), room = 256 - (pool?.unit_ids.length || 0);
    const unchecked = open.filter(u => !pick.checked.has(u.id)).length, n = pick.checked.size;
    return `<span class="muted grow">${n ? t("pool.selected", { n }) : t("pool.pickHint")}${n > room ? t("pool.room", { n: room }) : ""}</span>
      ${n ? `<button class="btn btn-ghost" type="button" data-action="pool-pick-none">${esc(t("pool.clearSelection"))}</button>` : ""}
      <button class="btn btn-secondary" type="button" data-action="pool-pick-all" ${unchecked ? "" : "disabled"}>${esc(t("pool.selectAll", { n: open.length }))}</button>
      <button class="btn btn-primary" type="button" data-action="pool-pick-add" ${n ? "" : "disabled"}>${esc(n ? t("pool.addCount", { n: Math.min(n, room) }) : t("pool.addButton"))}</button>`;
  }
  function poolPickHTML() {
    const pool = selectedPool(), pick = ui.poolPick;
    const base = UNITS.filter(poolAddable);
    const counts = { all: base.length, minion: base.filter(u => !u.boss).length, boss: base.filter(u => u.boss).length };
    const chapters = CHAPTERS.map(c => {
      const label = c.ch === 0 ? chapterName(0) : `${chapterName(c.ch)} · ${c.name}`;
      return `<option value="${c.ch}" ${pick.chapter === String(c.ch) ? "selected" : ""}>${esc(label)}</option>`;
    }).join("");
    return `<div class="dialog-head"><h2 id="dlg-title">${esc(t("pool.addTitle", { name: pool?.name || "" }))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="pool-pick-bar">
        <div class="seg" role="radiogroup" aria-label="${esc(t("filter.type"))}">
          ${["all", "minion", "boss"].map(k => `<button class="seg-btn" type="button" role="radio" aria-checked="${pick.type === k}" data-action="pool-pick-type" data-type="${k}">${k === "boss" ? icon("crown", "icon-sm") : ""}${esc(t("filter." + k))}<span class="count">${counts[k]}</span></button>`).join("")}
        </div>
        <select class="select" id="pool-pick-chapter" aria-label="${esc(t("filter.chapter"))}"><option value="all">${esc(t("filter.allChapters"))}</option>${chapters}</select>
        <label class="search">${icon("search")}<input id="pool-search" type="search" autocomplete="off" spellcheck="false" placeholder="${esc(t("pool.search"))}" aria-label="${esc(t("pool.search"))}" value="${esc(pick.query)}" data-autofocus></label>
      </div>
      <div class="pool-pick-list scroll" id="pool-pick-list" role="listbox" aria-multiselectable="true" aria-label="${esc(t("pool.addable"))}">${poolPickListHTML()}</div>
      <div class="dialog-foot" id="pool-pick-foot">${poolPickFootHTML()}</div>`;
  }
  function openPoolPick() {
    if (!selectedPool() || !editPoolList()) return;
    ui.poolPick = { type: "all", chapter: "all", query: "", checked: new Set() };
    openDialog("pool-pick", poolPickHTML(), "dialog-wide");
  }
  // Filters redraw the list; a tick only touches its own row and the footer, so the list keeps its scroll position.
  function refreshPoolPick({ list = true } = {}) {
    if (dlg?.kind !== "pool-pick") return;
    if (list) { $("#pool-pick-list").innerHTML = poolPickListHTML(); $("#pool-pick-list").scrollTop = 0; }
    $("#pool-pick-foot").innerHTML = poolPickFootHTML();
  }
  function togglePoolPick(el) {
    const checked = ui.poolPick.checked, id = el.dataset.id;
    if (checked.has(id)) checked.delete(id); else checked.add(id);
    el.setAttribute("aria-selected", String(checked.has(id)));
    refreshPoolPick({ list: false });
  }
  function setPoolPickType(type) {
    ui.poolPick.type = type;
    $$("#dialog [data-action='pool-pick-type']").forEach(b => b.setAttribute("aria-checked", String(b.dataset.type === type)));
    refreshPoolPick();
  }
  function checkAllPoolPick(on) {
    const pool = selectedPool(), have = new Set(pool ? poolMemberIds(pool) : []);
    if (on) poolPickUnits().forEach(u => { if (!have.has(u.id)) ui.poolPick.checked.add(u.id); });
    else ui.poolPick.checked.clear();
    refreshPoolPick({ list: false });
    $$("#pool-pick-list .pool-pick-item:not(:disabled)").forEach(b => b.setAttribute("aria-selected", String(ui.poolPick.checked.has(b.dataset.id))));
  }
  function addPoolPick() {
    // In the catalog's own order, whatever order they were ticked in.
    const ids = UNITS.filter(u => ui.poolPick.checked.has(u.id)).map(u => u.id);
    closeDialog();
    changePool(ids, true);
  }

  function handlePoolCapture(e, got = readCapture(e)) {
    const { id } = ui.capture;
    const refuse = text => { ui.poolKeyError = text; renderPage(); };
    if (got.error) { refuse(got.error); return; }
    if (selectedPool()?.id !== id) { cancelCapture(); return; }
    const owner = keyOwner(got.code, got.mods, { poolId: id });
    if (owner?.kind === "pool") { refuse(poolClash(owner.pool)); return; }
    if (owner?.kind === "unit") {
      refuse(clashText(got, S.unitKeys[owner.id], t("keys.owner.unit", { name: byId.get(owner.id)?.name || owner.id }))); return;
    }
    if (owner) {
      refuse(clashText(got, S.keys[owner.action], t("keys.owner.action", { action: t("keys.action." + owner.action) }))); return;
    }
    ui.capture = null;
    ui.poolKeyError = "";
    updatePool({ key_code: got.code, modifiers: got.mods });
    renderPage();
  }

  async function savePoolList() {
    if (!ui.poolDraft || poolDraftStale() || ui.busy.has("pool-save")) return;
    const draft = ui.poolDraft;
    const { revision, pools } = draft;
    if (pools.some(pool => !pool.name.trim())) {
      toast({ kind: "error", title: t("pool.needName") }); return;
    }
    ui.busy.add("pool-save");
    renderPage();
    try {
      await RT.saveMonsterPools(pools, revision);
      if (ui.poolDraft !== draft || draft.scope !== S.poolStatus.scope) return;
      ui.poolDraft = null;
      toast({ kind: "success", title: t("pool.saved") });
    } catch (error) {
      const unknown = error.code === "submissionUnknown";
      toast({ kind: unknown ? "warning" : "error", title: t(unknown ? "history.state.uncertain" : "pool.saveFailed"), body: reasonText(error.code, error.detail || error.message) });
    } finally {
      ui.busy.delete("pool-save");
      if (ui.page === "pool") renderPage();
    }
  }

  async function summonFromPool() {
    const pool = selectedPool();
    if (poolSummonBlocker(pool, poolCandidates(pool))) return;
    ui.busy.add("pool-summon");
    renderPoolSummon();
    // One summon per kind drawn, like the pool's key.
    try { for (const [id, count] of poolDraw(pool)) await summon(id, pool.team, count); }
    finally { ui.busy.delete("pool-summon"); renderPoolSummon(); }
  }
  async function summonPoolMember(id, poolId, scope) {
    const pool = selectedPool();
    if (!pool || pool.id !== poolId || poolCountScope() !== scope || poolMemberBlocker(pool, id)) return;
    const count = poolMemberCount(pool, id);
    if (!count) return;
    ui.busy.add("pool-summon");
    renderPoolSummon();
    try { await summon(id, pool.team, count); }
    finally { ui.busy.delete("pool-summon"); renderPoolSummon(); }
  }

  function betaDialogHTML() {
    const v = ui.manualBeta;
    const busy = v.checking || v.installing;
    const header = `<div class="dialog-head"><h2 id="dlg-title">${esc(t("beta.checkTitle"))}</h2>
      <button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>`;
    const identity = v.installation ? `<p class="muted">${esc(t("beta.identity"))} <code>${esc(v.installation)}</code>
      <button class="btn-link" type="button" data-action="copy-beta-id">${esc(t("common.copy"))}</button></p>` : "";
    const error = v.error ? `<p class="callout callout-amber">${esc(v.error)}</p>` : "";
    const notes = v.offer ? releaseNotes(v.offer) : [];
    const hasNotes = Array.isArray(notes) && notes.length > 0 && notes.every(n => typeof n === "string");
    const offer = v.offer ? `<div class="callout callout-green"><div class="callout-body"><strong>${esc(t("beta.offer"))} ${esc(v.offer.version)}</strong>
      <span>${esc(v.offer.build)} · ${fmtBytes(v.offer.size)}</span>${!hasNotes && v.offer.note ? `<span>${esc(v.offer.note)}</span>` : ""}</div></div>
      ${hasNotes ? `<div class="section-label">${esc(t("update.notes"))}</div>${updateNoteList(notes)}` : ""}` : "";
    return header + `<div class="dialog-body">${identity}${error}${offer}
      <p>${esc(t("beta.help"))}</p>
      <input id="manual-beta-code" type="password" autocomplete="off" maxlength="16384"
        placeholder="${store.get("manualBetaInvite", "") ? t("beta.savedCode") : t("beta.pasteCode")}" style="width:100%" ${busy ? "disabled" : ""}>
      </div><div class="dialog-foot">
      <button class="btn btn-secondary" type="button" data-action="check-manual-beta" ${busy || !v.installation ? "disabled" : ""}>${v.checking ? t("beta.checking") : t("beta.check")}</button>
      ${v.offer ? `<button class="btn btn-primary" type="button" data-action="install-manual-beta"
        ${busy || S.gameRunning ? "disabled" : ""}>${v.installing ? t("beta.downloading") : S.gameRunning ? t("beta.closeGame") : t("beta.install")}</button>` : ""}
      </div>`;
  }

  function renderBetaDialog(view) {
    if (ui.manualBeta === view && dlg?.kind === "beta") setDialog(betaDialogHTML());
  }

  async function checkManualBeta(code) {
    const view = ui.manualBeta;
    if (!view?.installation || view.checking || view.installing) return;
    code = code || $("#manual-beta-code")?.value?.trim() || store.get("manualBetaInvite", "");
    if (typeof code !== "string" || !code.trim()) {
      view.error = t("beta.needCode");
      renderBetaDialog(view);
      return;
    }
    view.checking = true;
    view.offer = null;
    view.error = "";
    renderBetaDialog(view);
    try {
      view.offer = await RT.beta.check(code.trim());
      store.set("manualBetaInvite", code.trim());
    } catch (error) {
      view.error = reasonText(error.code, error.detail);
    } finally {
      view.checking = false;
      renderBetaDialog(view);
    }
  }

  async function openManualBeta() {
    if (!RT.beta || fromNexus()) return;
    const view = { installation: "", offer: null, checking: true, installing: false, error: "" };
    ui.manualBeta = view;
    openDialog("beta", betaDialogHTML(), "dialog-sm");
    try {
      view.installation = await RT.beta.installation();
    } catch (error) {
      view.error = reasonText(error.code, error.detail);
    } finally {
      view.checking = false;
      renderBetaDialog(view);
    }
    if (ui.manualBeta === view && dlg?.kind === "beta" && view.installation && store.get("manualBetaInvite", "")) {
      await checkManualBeta(store.get("manualBetaInvite", ""));
    }
  }

  async function installManualBeta() {
    const view = ui.manualBeta;
    if (!view?.offer || view.checking || view.installing || S.gameRunning) return;
    view.installing = true;
    view.error = "";
    renderBetaDialog(view);
    try {
      await RT.beta.install(view.offer.id);
    } catch (error) {
      view.error = reasonText(error.code, error.detail);
    } finally {
      view.installing = false;
      renderBetaDialog(view);
    }
  }

  function languageNoticeBody(notice) {
    return `<div class="language-support-copy" lang="${notice.html}"><p>${esc(notice.body)}</p><p>${esc(notice.fallback)}</p>
      <p><a href="${REPO}/issues/new" target="_blank" rel="noopener noreferrer">${esc(notice.issue)}</a><br>
      <a href="mailto:${esc(PGLanguageSupport.email)}">${esc(notice.email)}: ${esc(PGLanguageSupport.email)}</a></p></div>`;
  }
  function languageSupportHTML() {
    return `<div class="language-support" id="language-support"><h3>${esc(t("languageSupport.heading"))}</h3><p class="muted">${esc(t("languageSupport.intro"))}</p>
      ${Object.values(PGLanguageSupport.notices).map(n => `<details lang="${n.html}"><summary>${esc(n.name)} — ${esc(n.title)}</summary>${languageNoticeBody(n)}</details>`).join("")}</div>`;
  }
  function showLanguageNotice() {
    if (!ui.languageNotice || ui.onboarding || dlg) return;
    const notice = PGLanguageSupport.notices[ui.languageNotice];
    openDialog("language-support", `<div class="dialog-head" lang="${notice.html}"><h2 id="dlg-title">${esc(notice.title)}</h2></div>
      <div class="dialog-body">${languageNoticeBody(notice)}</div><div class="dialog-foot" lang="${notice.html}"><button class="btn btn-primary" type="button" data-action="dialog-close">${esc(notice.close)}</button></div>`);
    $("#dialog").lang = notice.html;
  }
  function battleMusicHTML() {
    const saved = S.battleMusic || { mode: "NATIVE", track: "MOYUAN_P1" }, draft = ui.musicDraft || saved;
    const usable = RT.online() && saved.supported && !ui.busy.has("set_battle_music");
    return `<section class="card"><div class="card-head"><h2 class="card-title">${t("arenaMusic.music")}</h2></div><div class="card-body">
      <p class="muted">${t("arenaMusic.musicHint")}</p>
      <div class="music-controls"><label>${t("arenaMusic.mode")}<select class="select" id="battle-music-mode" ${usable ? "" : "disabled"}>${[["NATIVE",t("arenaMusic.native")],["AUTO",t("arenaMusic.auto")],["TRACK",t("arenaMusic.track")],["LOCAL",`${t("arenaMusic.local")} BOSS`]].map(([id, name]) => `<option value="${id}" ${draft.mode === id ? "selected" : ""}>${name}</option>`).join("")}</select></label>
      <label>${t("arenaMusic.trackLabel")}<select class="select" id="battle-music-track" ${usable && draft.mode === "TRACK" ? "" : "disabled"}>${musicTrackOptions(draft.track)}</select></label>
      <button class="btn btn-secondary" type="button" id="battle-music-save" data-action="battle-music-save" ${usable ? "" : "disabled"}>${t("arenaMusic.saveMusic")}</button></div>
      <p id="battle-music-status" class="muted" aria-live="polite"></p>${window.PGLocalAudio?.html() || ""}</div></section>`;
  }
  function musicTrackOptions(selectedTrack) {
    const groups = new Map();
    for (const row of window.PG_MUSIC_TRACKS || []) {
      if (!groups.has(row.group)) groups.set(row.group, []);
      groups.get(row.group).push(`<option value="${esc(row.id)}" ${selectedTrack === row.id ? "selected" : ""}>${esc(musicName(row))}</option>`);
    }
    return Array.from(groups, ([group, options]) => {
      const items = options.join("");
      return group ? `<optgroup label="${esc(t("musicGroup." + group))}">${items}</optgroup>` : items;
    }).join("");
  }
  function musicName(row) {
    return I18N.lang === "en" ? t("musicTrack." + row.id) : row.label;
  }
  function renderBattleMusicState() {
    const status = $("#battle-music-status"); if (!status) return;
    const music = S.battleMusic || {}, usable = RT.online() && music.supported && !ui.busy.has("set_battle_music");
    status.textContent = !RT.online() ? t("arenaMusic.offline") : !music.supported ? t("arenaMusic.update") : I18N.combatMessage(music.message) || t("arenaMusic.idle");
    for (const id of ["#battle-music-mode", "#battle-music-save"]) if ($(id)) $(id).disabled = !usable;
    if ($("#battle-music-track")) $("#battle-music-track").disabled = !usable || $("#battle-music-mode").value !== "TRACK";
    window.PGLocalAudio?.render();
  }
  async function saveBattleMusic() {
    if (!RT.online() || !S.battleMusic?.supported || ui.busy.has("set_battle_music")) return;
    const mode = $("#battle-music-mode")?.value, track = $("#battle-music-track")?.value;
    if (!["NATIVE", "AUTO", "TRACK", "LOCAL"].includes(mode) || !(window.PG_MUSIC_TRACKS || []).some(row => row.id === track)) return;
    ui.musicDraft = { mode, track };
    const result = run("set_battle_music", { payload: { mode, track }, ok: () => t("arenaMusic.savedMusic") });
    renderBattleMusicState();
    try { await result; } finally { renderBattleMusicState(); }
  }
  let wallpaper=false, changingSkin=false;
  function applySkin(value) {
    if (value===null || value===undefined) return;
    if (value && (typeof value!=="string" || !/^data:image\/jpeg;base64,[a-zA-Z0-9+/=]+$/.test(value))) return;
    wallpaper=!!value;
    document.documentElement.classList.toggle("has-wallpaper",wallpaper);
    if (wallpaper) document.documentElement.style.setProperty("--desktop-wallpaper",'url("'+value+'")');
    else document.documentElement.style.removeProperty("--desktop-wallpaper");
    if (ui.page==="settings") renderPage();
  }
  async function changeSkin(method) {
    if (changingSkin || !RT.appearance) return;
    changingSkin=true;
    try { applySkin(await RT.appearance[method]()); }
    catch(e){ toast({kind:"error",title:cmText("背景图片读取失败","Could not load the background"),body:e.message}); }
    finally { changingSkin=false; }
  }
  function desktopControls() {
    if (!RT.appearance) return "";
    return `<div class="skin-controls">
      <button type="button" class="btn btn-secondary" data-action="pick-skin">${cmText("选择背景图片","Choose background image")}</button>
      ${wallpaper ? `<button type="button" class="btn btn-ghost" data-action="clear-skin">${cmText("移除背景","Remove background")}</button>` : ""}
      <button type="button" class="btn btn-primary" data-action="show-overlay">${esc(t("desktop.overlay"))}</button></div>
      <p class="muted">${cmText("置顶操作条适用于窗口化或无边框游戏。拖动状态栏可移动，点「返回助手」恢复完整面板。","Use floating controls over a windowed or borderless game. Drag the status area to move them, or choose Full app to return.")}</p>`;
  }
  // Script revisions are installed by the native host; the WebView only displays its persisted decision and receipts.
  function hotfixAvailable() {
    return !fromNexus() && S.hotfix?.supported === true && typeof RT.update?.setHotfix === "function";
  }
  function hotfixControlsHTML() {
    if (!hotfixAvailable()) return "";
    const h = S.hotfix, saving = ui.busy.has("setHotfix");
    const status = ["checking", "current", "applied", "deferred", "localChanges", "error"].includes(h.status) ? h.status : "idle";
    const description = !h.enabled ? t("hotfix.off") : (S.expectedBuild || "").includes("-beta-") ? t("hotfix.preview") : t("hotfix." + status);
    const full = ["pending", "applied", "localChanges", "error"].includes(h.fullSync) ? t("hotfix.full." + h.fullSync) : "";
    return `<div class="row"><div class="row-main"><div class="row-title">${esc(t("hotfix.title"))}</div><div class="row-desc">${esc(description)}</div></div>
      <button class="switch" type="button" role="switch" aria-checked="${h.enabled === true}" aria-label="${esc(t("hotfix.title"))}" data-action="hotfix-toggle" ${saving ? "disabled" : ""}></button></div>
      ${full ? `<div class="row"><span class="row-desc">${esc(full)}</span></div>` : ""}
      ${h.revision > 0 ? `<div class="row"><span class="row-title">${esc(t("hotfix.revision", { n: h.revision }))}</span>
        <button class="btn btn-secondary btn-sm" type="button" data-action="hotfix-notes">${esc(t("hotfix.view"))}</button></div>` : ""}`;
  }
  function refreshHotfixControls() {
    const el = $("#hotfix-controls");
    if (!el) return;
    const active = el.contains(document.activeElement) && document.activeElement.dataset.action;
    el.innerHTML = hotfixControlsHTML();
    if (active) el.querySelector(`[data-action="${active}"]`)?.focus();
  }
  function showHotfixNotice() {
    if (!ui.hotfixNoticePending || !hotfixAvailable() || S.hotfix.acknowledged || ui.onboarding ||
        ui.languageNotice || dlg || document.hidden || ui.busy.has("setHotfix")) return;
    ui.hotfixNoticePending = false;
    openDialog("hotfix-intro", `<div class="dialog-head"><h2 id="dlg-title">${esc(t("hotfix.introTitle"))}</h2></div>
      <div class="dialog-body"><p>${esc(t("hotfix.introBody"))}</p><p>${esc(t("hotfix.introChoice"))}</p>
      ${(S.expectedBuild || "").includes("-beta-") ? `<p class="muted">${esc(t("hotfix.previewHint"))}</p>` : ""}</div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="hotfix-off">${esc(t("hotfix.keepOff"))}</button>
      <button class="btn btn-primary" type="button" data-action="hotfix-on">${esc(t("hotfix.enable"))}</button></div>`, "dialog-sm");
  }
  function queueHotfixNotice() {
    if (!hotfixAvailable() || S.hotfix.acknowledged || dlg?.kind === "hotfix-intro" || ui.busy.has("setHotfix")) return;
    ui.hotfixNoticePending = true;
    showHotfixNotice();
  }
  async function saveHotfixPreference(enabled) {
    if (!hotfixAvailable() || ui.busy.has("setHotfix")) return;
    ui.busy.add("setHotfix");
    refreshHotfixControls();
    try {
      await RT.update.setHotfix(enabled);
      ui.hotfixNoticePending = false;
      if (dlg?.kind === "hotfix-intro") closeDialog();
    } catch {
      toast({ kind: "error", title: t("hotfix.saveFailed") });
    } finally {
      ui.busy.delete("setHotfix");
      refreshHotfixControls();
    }
  }
  function hotfixNotesHTML() {
    const h = S.hotfix, lang = I18N.lang === "en" ? "en" : "zh";
    const notes = h.notes?.[lang] || [];
    return `<div class="dialog-head"><h2 id="dlg-title">${esc(t("hotfix.revision", { n: h.revision }))}</h2>
      <button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body"><ul class="notes">${notes.map(line => `<li>${esc(line)}</li>`).join("")}</ul></div>
      <div class="dialog-foot"><button class="btn btn-primary" type="button" data-action="dialog-close">${esc(t("common.done"))}</button></div>`;
  }
  function settingsHTML() {
    const opt = (action, value, checked, main, sub = "", extra = "") => `<button class="option ${extra}" type="button" role="radio" aria-checked="${checked}" data-action="${action}" data-value="${value}"><span class="radio"></span><span class="option-main"><span>${main}</span>${sub ? `<small>${sub}</small>` : ""}</span></button>`;
    const sw = (key, title, desc) => `<div class="row"><div class="row-main"><div class="row-title">${esc(title)}</div><div class="row-desc">${esc(desc)}</div></div><button class="switch" type="button" role="switch" aria-checked="${ui.settings[key]}" data-action="toggle-setting" data-setting="${key}" aria-label="${esc(title)}"></button></div>`;
    const scan = S.scan;
    return `<div class="stack">
      <div class="page-head"><div><h1 class="page-title">${esc(t("settings.title"))}</h1><p class="page-sub">${esc(t("settings.subtitle"))}</p></div></div>
      ${!fromNexus() && RT.beta ? `<section class="card"><div class="card-head">
        <h2 class="card-title">${esc(t("beta.title"))}</h2><button class="btn btn-secondary btn-sm" type="button" data-action="open-manual-beta">${esc(t("beta.checkTitle"))}</button></div>
        <div class="card-body"><p class="muted">${esc(t("beta.description"))}</p></div></section>` : ""}
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("settings.language"))}</h2></div>
        <div class="card-body"><div class="option-list" role="radiogroup" aria-label="${esc(t("settings.language"))}">
          ${opt("set-lang", "auto", ui.langMode === "auto", esc(t("settings.language.auto")), esc(t("settings.language.detected", { tz: detected.tz || "—", lang: langName(detected.lang) })), "option-wide")}
          ${I18N.ACTIVE_LANGS.map(l => opt("set-lang", l.id, ui.langMode === "manual" && ui.lang === l.id, `<span lang="${l.html}">${esc(langName(l.id))}</span>`)).join("")}
        </div><p class="muted" style="font-size:12.5px;margin-top:10px">${esc(t("settings.language.unitNote"))}</p>${languageSupportHTML()}</div></section>
      ${battleMusicHTML()}
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("settings.appearance"))}</h2></div>
        <div class="card-body"><div class="theme-tiles" role="radiogroup" aria-label="${esc(t("settings.appearance"))}">
          ${["light", "dark"].map(th => `<button class="theme-tile" type="button" role="radio" aria-checked="${ui.theme === th}" data-action="set-theme" data-value="${th}"><span class="theme-preview ${th}"><i></i><i></i></span><span class="theme-label"><span class="radio"></span>${esc(t("settings.theme." + th))}</span></button>`).join("")}
        </div>${desktopControls()}</div></section>
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("settings.game"))}</h2>${S.installed ? `<span class="chip chip-green">${icon("check")}${esc(t("settings.game.ok"))}</span>` : ""}</div>
        <div class="card-body">
          <div class="field-label" style="margin-top:4px">${esc(t("settings.game.path"))}</div>
          <div style="display:flex;gap:8px;align-items:center;flex-wrap:wrap"><div class="path-field" style="flex:1">${icon("folder", "icon-sm")}<span title="${esc(gamePath())}">${esc(gamePath() || t("path.none"))}</span></div>
            <button class="btn btn-secondary btn-sm" type="button" data-action="detect-game" ${ui.detecting ? "disabled" : ""}>${ui.detecting ? '<span class="spinner"></span>' : icon("search", "icon-sm")}${esc(t("settings.game.detect"))}</button>
            <button class="btn btn-ghost btn-sm" type="button" data-action="change-path">${esc(t("settings.game.change"))}</button></div>
          <div class="field-label" style="margin-top:16px">${esc(t("settings.game.components"))}</div>
          ${componentsHTML(true)}
        </div></section>
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("settings.repair"))}</h2>
          <button class="btn btn-secondary btn-sm" type="button" data-action="repair-save" ${ui.busy.has("repair_save") || !RT.online() ? "disabled" : ""}>${ui.busy.has("repair_save") ? '<span class="spinner"></span>' : icon("check", "icon-sm")}${esc(t("settings.repair.btn"))}</button></div>
        <div class="card-body"><p class="muted" style="font-size:12.5px">${esc(t("settings.repair.desc"))}</p>
          ${ui.repairReport ? `<ul class="repair-report" style="margin:10px 0 0;padding-left:18px;font-size:13px;line-height:1.6">${ui.repairReport.map(line => `<li>${esc(repairLine(line))}</li>`).join("")}</ul>` : ""}</div></section>
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("settings.updates"))}</h2><button class="btn btn-secondary btn-sm" type="button" data-action="open-update">${icon("refresh", "icon-sm")}${esc(t(fromNexus() ? "about.checkNexus" : "about.check"))}</button></div>
        ${fromNexus() ? `<div class="card-body"><p class="muted" style="font-size:12.5px">${esc(t("settings.updates.nexus"))}</p></div>`
          : `<div class="rows" style="margin-top:6px">${sw("autoUpdate", t("settings.updates.auto"), t("settings.updates.autoDesc"))}<div id="hotfix-controls">${hotfixControlsHTML()}</div></div>`}</section>
      <details class="advanced"><summary><span class="row-icon">${icon("sliders")}</span><div class="row-main"><div class="row-title">${esc(t("settings.advanced"))}</div><div class="row-desc">${esc(t("settings.advanced.desc"))}</div></div>${icon("chevron-down", "chev")}</summary>
        <div class="rows">
          <div class="row"><div class="row-main"><div class="row-title">${esc(t("settings.scan"))}</div><div class="row-desc">${esc(t("settings.scan.desc"))}</div>
            ${scan ? `<div style="margin-top:10px"><div class="progress"><i style="width:${(scan.done / scan.total * 100).toFixed(1)}%"></i></div><div class="progress-meta"><span>${esc(t("settings.scan.progress", { done: fmtNum(scan.done), total: fmtNum(scan.total) }))}</span><span>${Math.round(scan.done / scan.total * 100)}%</span></div></div>` : ""}</div>
            <button class="btn btn-secondary btn-sm" type="button" data-action="scan" ${scan || !RT.online() ? "disabled" : ""}>${icon("scan", "icon-sm")}${esc(t(scan ? "settings.scan.running" : "settings.scan.btn"))}</button></div>
          ${RT.demo ? sw("allUnits", t("settings.allUnits"), t("settings.allUnits.desc")) : ""}
          ${sw("tech", t("settings.tech"), t("settings.tech.desc"))}
          <div class="row"><div class="row-main"><div class="row-title">${esc(t("settings.folder"))}</div><div class="row-desc mono">…\\ue4ss\\Mods\\PhantomGladiator\\Runtime</div></div><button class="btn btn-secondary btn-sm" type="button" data-action="open-folder">${icon("folder", "icon-sm")}${esc(t("settings.folder.btn"))}</button></div>
          <div class="row"><div class="row-main"><div class="row-title">${esc(t("settings.report"))}</div><div class="row-desc">${esc(t("settings.report.desc"))}</div></div><button class="btn btn-secondary btn-sm" type="button" data-action="export-report">${icon("file", "icon-sm")}${esc(t("settings.report.btn"))}</button></div>
        </div></details>
      <div><button class="btn btn-ghost btn-sm" type="button" data-action="reset-settings">${icon("refresh", "icon-sm")}${esc(t("settings.reset"))}</button></div>
    </div>`;
  }

  // ---------- About page ----------
  const QQ_GROUP = "1038314448";
  function supportHTML() {
    return `<div class="support-page">
      <div class="page-head"><div><h1 class="page-title">${esc(t("nav.support"))}</h1>
        <p class="page-sub">${esc(t("support.description"))}</p></div></div>
      <div class="support-channels"><section class="card support-card">
        <h2>${esc(t("support.wechat"))}</h2>
        <button class="support-code" type="button" data-action="support-enlarge" aria-label="${esc(t("support.enlarge"))}">
          <img src="support-wechat.png" width="1152" height="1152" alt="${esc(t("support.imageAlt"))}">
        </button>
        <p class="support-hint">${esc(t("support.scan"))}</p>
        <button class="btn btn-secondary btn-sm" type="button" data-action="support-enlarge">${esc(t("support.enlarge"))}</button>
      </section>
      <section class="card support-card">
        <h2>${esc(t("support.international"))}</h2>
        <button class="support-code support-art" type="button" data-action="patreon-enlarge" aria-label="${esc(t("support.patreonImage"))}">
          <img src="support-patreon.png" alt="${esc(t("support.patreonImage"))}">
        </button>
        <a class="btn btn-primary" href="https://www.patreon.com/cw/lingyi01" target="_blank" rel="noopener noreferrer">${esc(t("support.openPatreon"))}</a>
      </section></div></div>`;
  }
  function supportImageHTML(patreon = false) {
    return `<div class="dialog-head"><h2 id="dlg-title">${esc(t("nav.support"))}</h2>
      <button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body support-large"><img src="${patreon ? "support-patreon.png" : "support-wechat.png"}" alt="${esc(t(patreon ? "support.patreonImage" : "support.imageAlt"))}"></div>`;
  }

  function authorNoticeHTML() {
    return `<div class="dialog-head"><h2 id="dlg-title">${esc(t("notice.title"))}</h2>
      <button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body author-letter" tabindex="0">
        <h3>${esc(t("notice.summaryLabel"))}</h3><p>${esc(t("notice.summary"))}</p>
        <h3>${esc(t("notice.reasonLabel"))}</h3><p>${esc(t("notice.reason"))}</p><p>${esc(t("notice.request"))}</p>
        <figure class="author-photos">
          <img src="author-note.webp" width="1086" height="1448" alt="">
          <img src="author-note-2.webp" width="1206" height="2122" alt="">
          <figcaption>${esc(t("notice.caption"))}</figcaption>
        </figure>
      </div>`;
  }

  function aboutHTML() {
    const u = ui.update, version = installedVersion();
    const notes = installedNotesHTML();
    const status = fromNexus() ? "" : u.phase === "checking" ? `<span class="spinner"></span>${esc(t("update.checking"))}`
      : u.info && !u.info.latest && u.phase !== "done" ? `<span class="chip chip-blue">${icon("sparkles")}${esc(t(u.info.switchToStable ? "update.stableTitle" : "about.newVersion", { v: u.info.version }))}</span>`
      : u.lastChecked ? esc(t("about.lastChecked", { time: fmtAgo(u.lastChecked) })) : "";
    return `<div class="stack">
      <section class="card about-hero">
        <span class="seal seal-lg" aria-hidden="true">斗</span>
        <div style="min-width:0"><h2>Phantom Gladiator</h2><p>${esc(t("app.tagline"))}</p>
          <div class="about-version"><span class="chip chip-outline">${esc(t("about.version", { v: version }))}</span>${S.expectedBuild ? `<span class="chip chip-amber">${esc(t(version.includes("-") ? "about.channel" : "about.stableChannel"))}</span>` : ""}${fromNexus() ? `<span class="chip chip-outline">${esc(t("about.nexusBuild"))}</span>` : ""}</div></div>
        <div class="about-hero-side"><button class="btn btn-primary" type="button" data-action="open-update">${icon("refresh", "icon-sm")}${esc(t(fromNexus() ? "about.checkNexus" : "about.check"))}</button><small class="muted" style="display:flex;align-items:center;gap:6px;font-size:12px">${status}</small></div>
      </section>
      ${notes ? `<section class="card"><div class="card-body">${notes}</div></section>` : ""}
      <section class="card">
        <div class="author"><span class="author-avatar" aria-hidden="true">泠</span>
          <div style="min-width:0"><div class="muted" style="font-size:12px">${esc(t("about.author"))}</div><div class="author-name">泠依_01</div>
            <div class="author-meta">${icon("tv", "icon-sm")}<span>${esc(t("about.bili"))}</span><b class="mono" style="font-size:13px">10010098</b>
              <button class="icon-btn icon-btn-sm" type="button" data-action="copy-uid" aria-label="${esc(t("about.copyUid"))}" title="${esc(t("about.copyUid"))}">${icon("copy", "icon-sm")}</button></div>
            <div class="author-meta">${icon("message", "icon-sm")}<span>${esc(t("about.qqGroup"))}</span><b class="mono" style="font-size:13px">${QQ_GROUP}</b>
              <button class="icon-btn icon-btn-sm" type="button" data-action="copy-qq-group" aria-label="${esc(t("about.copyQqGroup"))}" title="${esc(t("about.copyQqGroup"))}">${icon("copy", "icon-sm")}</button></div>
            <p class="author-note">${esc(t("about.qqGroupNote"))}</p></div></div>
        <div class="link-buttons">
          <a class="btn btn-secondary" href="${BILI}" target="_blank" rel="noopener noreferrer">${icon("tv", "icon-sm")}${esc(t("about.visitBili"))}${icon("external", "icon-sm")}</a>
          <a class="btn btn-secondary" href="${REPO}" target="_blank" rel="noopener noreferrer">${icon("code", "icon-sm")}GitHub${icon("external", "icon-sm")}</a>
          <a class="btn btn-ghost" href="${REPO}/issues" target="_blank" rel="noopener noreferrer">${icon("message", "icon-sm")}${esc(t("about.feedback"))}</a>
        </div>
      </section>
      <section class="card"><div class="card-head"><h2 class="card-title">${esc(t("about.legalTitle"))}</h2></div>
        <div class="card-body"><p class="legal">${esc(t("about.disclaimer"))}</p><p class="legal" style="margin-top:8px">${esc(t("about.license"))}</p></div></section>
    </div>`;
  }

  // ---------- Update flow ----------
  const LINE_IDS = ["auto", "parts", "cn1", "cn2", "github"];
  const versionParts = v => String(v || "").split(".").map(n => parseInt(n, 10) || 0);
  // The package manifest comes from the desktop host, independently of the mod in the running game.
  function installedVersion() {
    const base = S.appVersion || "";
    const build = (S.expectedBuild || "").replace(/^v/i, "");
    return !base || build.startsWith(base + "-") ? build || base : base;
  }
  const compareVersions = (a, b) => {
    const x = versionParts(a), y = versionParts(b);
    for (let i = 0; i < Math.max(x.length, y.length); i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) - (y[i] || 0);
    return 0;
  };
  // The oldest version a player can go back to: from here on the app installs an update in place and the new exe waits
  // for the old one (desktop/AppUpdate.cs), so the old copy starts properly and can update forward again later.
  const ROLLBACK_FROM = "0.37.6";
  const releaseNotes = r => r?.notes?.[I18N.lang] || r?.notes?.en || r?.notes?.zh || [];
  // Every released version this copy of the app has received (changelog.js), newest first, in the app's language.
  // ~~text~~ in a note: said fixed in that version but it was not, kept visible and struck out.
  const noteHTML = n => esc(n).replace(/~~(.+?)~~/g, "<s>$1</s>");
  const updateNoteList = notes => {
    const announcement = stableAnnouncement(notes);
    return announcement ? `<h3 class="preview-title">${esc(announcement.title)}</h3>${previewNotesBody(announcement)}` : `<ul class="notes">${notes.map(n => `<li>${noteHTML(n)}</li>`).join("")}</ul>`;
  };
  function stableAnnouncement(notes) {
    const labels = I18N.lang === "zh" ? ["新增内容", "对战调整", "问题修复"] : ["What's new", "Combat adjustments", "Fixes"];
    const starts = labels.map(label => notes.indexOf(label));
    if (starts[0] !== 1 || starts[1] <= starts[0]+1 || starts[2] <= starts[1]+1 || starts[2]+1 >= notes.length) return null;
    const groups = ["added","combat","fixes"].map((key,i) => ({key, notes:notes.slice(starts[i]+1, starts[i+1] ?? notes.length)}));
    return {title:notes[0], groups, details:[]};
  }
  function installedAnnouncement() {
    const match = /^(\d+\.\d+\.\d+)-beta-(\d+)$/.exec(installedVersion());
    if (!match) return stableAnnouncement(releaseNotes((window.PG_CHANGELOG || []).find(row => row.version === installedVersion())));
    if (match[1] !== S.appVersion) return null;
    const entry = window.PG_PREVIEW_NOTES?.[match[1]];
    if (!entry) return null;
    const available = note => note.since <= Number(match[2]);
    const localize = note => note[I18N.lang] || note.en || note.zh;
    const groups = ["added", "combat", "fixes"].map(key => ({
      key, notes: entry[key].map(parts => parts.filter(available).map(localize).join(" ")).filter(Boolean),
    })).filter(group => group.notes.length);
    if (!groups.length) return null;
    const details = (entry.details ?? []).filter(available).map(row => ({ issue: row.issue, text: localize(row) }));
    return { title: localize(entry.title), groups, details };
  }
  function previewNotesBody(announcement) {
    const body = announcement.groups.map(group => `<section class="preview-group"><h4>${esc(t("update.group." + group.key))}</h4>
      <ul>${group.notes.map(note => `<li>${noteHTML(note)}</li>`).join("")}</ul></section>`).join("");
    if (!announcement.details.length) return body;
    const detailList = announcement.details.map(row => {
      const link = Number.isSafeInteger(row.issue) && row.issue > 0
        ? `<a href="${REPO}/issues/${row.issue}" target="_blank" rel="noopener noreferrer">#${row.issue}</a> ` : "";
      return `<li>${link}${esc(row.text)}</li>`;
    }).join("");
    return body + `<details class="release-history preview-details"><summary>${esc(t("update.issueFollowUp"))}${icon("chevron-down", "icon-sm release-chevron")}</summary><ul class="notes">${detailList}</ul></details>`;
  }
  function installedNotesHTML() {
    const announcement = installedAnnouncement();
    const hotfixLink = S.hotfix?.revision > 0 && hotfixAvailable()
      ? `<button class="btn btn-secondary btn-sm" type="button" data-action="hotfix-notes">${esc(t("hotfix.revision", {n:S.hotfix.revision}))} · ${esc(t("hotfix.view"))}</button>` : "";
    if (!announcement) return hotfixLink;
    return `<article class="installed-notes"><h3 class="preview-title">${esc(announcement.title)}</h3>
      <p class="preview-version">${(installedVersion().includes("-") ? esc(t("update.installedNotes", { v: installedVersion(), base: S.appVersion })) : "v"+esc(installedVersion()))}</p>${previewNotesBody(announcement)}${hotfixLink}</article>`;
  }
  function releaseHistoryHTML(installedNotesShown = false) {
    const installed = installedVersion();
    const list = (window.PG_CHANGELOG || []).filter(r => compareVersions(r.version, S.appVersion) <= 0);
    if (installed.includes("-") && !list.some(r => r.version === installed)) list.unshift({ version: installed });
    if (!list.length) return "";
    const items = list.map(r => {
      const announcement = r.version === installed ? installedAnnouncement() : null;
      const notes = releaseNotes(r);
      const listHTML = announcement ? (installedNotesShown ? "" : previewNotesBody(announcement))
        : (notes.length ? updateNoteList(notes) : "");
      const current = r.version === installed ? `<span class="chip chip-green">${esc(t("update.history.current"))}</span>` : "";
      const back = !fromNexus() && compareVersions(r.version, S.appVersion) < 0 && compareVersions(r.version, ROLLBACK_FROM) >= 0
        ? `<button class="btn btn-secondary btn-sm release-rollback" type="button" data-action="update-rollback" data-value="${esc(r.version)}">${esc(t("update.rollback"))}</button>` : "";
      return `<div class="release-item"><div class="release-head"><strong>v${esc(r.version)}</strong><span class="muted">${esc(r.date ? fmtDate(r.date) : t("about.channel"))}</span>${current}${back}</div>${listHTML}</div>`;
    }).join("");
    return `<details class="release-history"><summary>${icon("history", "icon-sm")}<span>${esc(t("update.history"))}</span><span class="muted">${esc(t("update.history.count", { n: list.length }))}</span>${icon("chevron-down", "icon-sm release-chevron")}</summary><div class="release-list">${items}</div></details>`;
  }
  // The lines "auto" goes through, best first: a split download when it answers (it measures its sources for real and
  // changes source by itself), then by speed test. When no line answers the first one is still tried: the short test can
  // time out where a download works.
  function autoLines(info) {
    const answered = info.lines.filter(l => l.ms !== null).sort((a, b) => (b.id === "parts") - (a.id === "parts") || a.ms - b.ms);
    return [...answered, ...info.lines.filter(l => l.ms === null)];
  }
  function lineFor(info, id) { return id === "auto" ? autoLines(info)[0] : info.lines.find(l => l.id === id); }
  function updateHTML() {
    const u = ui.update, info = u.info, installed = installedVersion();
    const head = title => `<div class="dialog-head"><h2 id="dlg-title">${esc(title)}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>`;
    const state = (badge, title, body, extra = "") => `<div class="update-state">${badge}<h3>${esc(title)}</h3><p>${esc(body)}</p>${extra}</div>`;
    if (fromNexus())
      return head(t("update.title")) + `<div class="dialog-body">${state(`<span class="state-badge">${icon("package")}</span>`, t("update.nexus.title"), t("update.nexus.body"))}${releaseHistoryHTML()}</div>
          <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.close"))}</button><a class="btn btn-primary" href="${NEXUS}?tab=files" target="_blank" rel="noopener noreferrer">${icon("external", "icon-sm")}${esc(t("update.nexus.open"))}</a></div>`;
    switch (u.phase) {
      case "checking":
        return head(t("update.title")) + `<div class="dialog-body">${state('<span class="state-badge"><span class="spinner spinner-lg"></span></span>', t("update.checking"), t("update.checking.sub"))}${installedNotesHTML()}</div>`;
      case "latest":
        return head(t("update.title")) + `<div class="dialog-body">${state(`<span class="state-badge ok">${icon("check")}</span>`, t(installed.includes("-") ? "update.previewTitle" : "update.latest.title"), t(installed.includes("-") ? "update.previewInstalled" : "update.latest.body", { v: installed }))}${installedNotesHTML()}${releaseHistoryHTML(true)}</div><div class="dialog-foot"><button class="btn btn-primary" type="button" data-action="dialog-close">${esc(t("common.done"))}</button></div>`;
      case "error": {
        const unconfirmed = u.error?.code === "updateUnconfirmed";
        const tried = (u.error?.tried || []).map(source => t("update.source." + source)).join(" · ");
        const installedLine = installed ? `<p>${esc(t("update.installedVersion", { v: installed }))}</p>` : "";
        const details = installedLine + `<p class="muted" style="font-size:12px">${esc(t("update.error.tried", { list: tried }))}</p>`;
        return head(t("update.title")) + `<div class="dialog-body">${state(`<span class="state-badge err">${icon("cloud-off")}</span>`, t(unconfirmed ? "update.unconfirmedTitle" : "update.error.title"), t(unconfirmed ? "update.unconfirmedBody" : "update.error.body"), details)}${installedNotesHTML()}${releaseHistoryHTML(true)}</div>
          <div class="dialog-foot"><a class="btn btn-ghost" href="${REPO}/releases" target="_blank" rel="noopener noreferrer">${icon("external", "icon-sm")}${esc(t("update.manual"))}</a><button class="btn btn-primary" type="button" data-action="update-check">${icon("refresh", "icon-sm")}${esc(t("common.retry"))}</button></div>`;
      }
      case "available": {
        const best = lineFor(info, "auto");
        const lines = LINE_IDS.filter(id => id !== "parts" || info.lines.some(l => l.id === id)).map(id => {
          const l = id === "auto" ? best : info.lines.find(x => x.id === id);
          const lat = !l || l.ms === null ? `<span class="latency bad">${esc(t("update.line.timeout"))}</span>` : `<span class="latency${l.ms > 100 ? " slow" : ""}">${icon("signal", "icon-sm")}${l.ms} ms</span>`;
          const sub = id === "auto" ? t("update.line.autoDesc", { line: t("update.line." + best.id) }) : t("update.line." + id + ".desc");
          return `<button class="line" type="button" role="radio" aria-checked="${u.line === id}" data-action="update-line" data-value="${id}" ${l && l.ms === null ? "disabled" : ""}><span class="radio"></span><span class="line-main"><strong>${esc(t("update.line." + id))}</strong><small>${esc(sub)}</small></span>${lat}</button>`;
        }).join("");
        if (info.rollback) {
          const notes = releaseNotes((window.PG_CHANGELOG || []).find(r => r.version === info.version));
          return head(t("update.title")) + `<div class="dialog-body">
            <div class="update-head"><span class="state-badge">${icon("history")}</span><div><h3>${esc(t("update.rollback.title", { v: info.version }))}</h3><div class="muted" style="font-size:12.5px">${esc(t("update.available.meta", { date: fmtDate(info.date), size: fmtBytes(info.size), current: installed }))}</div></div></div>
            <div class="callout callout-amber">${icon("alert")}<div class="callout-body"><span>${esc(t(info.isolated ? "update.rollback.isolated" : "update.rollback.body"))}</span></div></div>
            ${notes.length ? `<div class="section-label">${esc(t("update.notes"))}</div>${updateNoteList(notes)}` : ""}
            <div class="section-label">${esc(t("update.line"))}</div>
            <div class="line-list" role="radiogroup" aria-label="${esc(t("update.line"))}">${lines}</div>
          </div>
          <div class="dialog-foot"><span class="muted grow" style="font-size:12px;display:flex;gap:6px;align-items:center">${icon("shield", "icon-sm")}${esc(t("update.safe"))}</span><button class="btn btn-ghost" type="button" data-action="update-check">${esc(t("common.cancel"))}</button><button class="btn btn-primary" type="button" data-action="update-download" data-autofocus>${icon("download", "icon-sm")}${esc(t("update.rollback.confirm"))}</button></div>`;
        }
        const installedNotes = info.switchToStable && info.version === S.appVersion ? installedNotesHTML() : "";
        const targetNotes = info.notes?.length ? updateNoteList(info.notes) : `<p class="muted">${esc(t("update.notesUnavailable"))} <a href="${REPO}/releases/tag/v${encodeURIComponent(info.version)}" target="_blank" rel="noopener noreferrer">${esc(t("update.manual"))}</a></p>`;
        return head(t("update.title")) + `<div class="dialog-body">
            <div class="update-head"><span class="state-badge new">${icon("sparkles")}</span><div><h3>${esc(t(info.switchToStable ? "update.stableTitle" : "update.available.title", { v: info.version }))}</h3><div class="muted" style="font-size:12.5px">${esc(t("update.available.meta", { date: fmtDate(info.date), size: fmtBytes(info.size), current: installed }))}</div></div></div>
            ${info.switchToStable ? `<p class="callout">${esc(t(installedNotes ? "update.returnToBaseBody" : "update.stableBody", { build: info.currentBuild, v: info.version }))}</p>` : ""}
            ${installedNotes}
            ${installedNotes
              ? `<details class="release-history target-notes"><summary>${esc(t("update.targetStableNotes", { v: info.version }))}${icon("chevron-down", "icon-sm release-chevron")}</summary>${targetNotes}</details>`
              : `<div class="section-label">${esc(t("update.notes"))}</div>${targetNotes}`}
            <div class="section-label">${esc(t("update.line"))}</div>
            <div class="line-list" role="radiogroup" aria-label="${esc(t("update.line"))}">${lines}</div>
            ${releaseHistoryHTML(Boolean(installedNotes))}
          </div>
          <div class="dialog-foot"><span class="muted grow" style="font-size:12px;display:flex;gap:6px;align-items:center">${icon("shield", "icon-sm")}${esc(t("update.safe"))}</span><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("update.later"))}</button><button class="btn btn-primary" type="button" data-action="update-download" data-autofocus>${icon("download", "icon-sm")}${esc(t(info.switchToStable ? "update.stableDownload" : "update.download"))}</button></div>`;
      }
      case "downloading":
      case "verifying": {
        const p = u.progress || { done: 0, total: info.size, speed: 0 }, ratio = p.done / p.total, verifying = u.phase === "verifying";
        const line = t("update.line." + (u.lineNow || lineFor(info, u.line).id));
        return head(t("update.title")) + `<div class="dialog-body"><div class="dl-panel">
            <div class="dl-title">${verifying ? '<span class="spinner"></span>' : icon("download")}${esc(verifying ? t("update.verifying") : t("update.downloading", { v: info.version, line }))}</div>
            <div class="progress${verifying ? " is-green" : ""}"><i style="width:${(ratio * 100).toFixed(1)}%"></i></div>
            <div class="progress-meta"><span>${esc(verifying ? t("update.verifying.sub") : `${fmtBytes(p.done)} / ${fmtBytes(p.total)} · ${fmtBytes(p.speed)}/s`)}</span><span>${verifying ? "" : esc(t("update.eta", { time: fmtSeconds((p.total - p.done) / Math.max(p.speed, 1)) }))}</span></div>
          </div></div>
          <div class="dialog-foot">${verifying ? "" : `<button class="btn btn-ghost" type="button" data-action="update-cancel">${esc(t("update.cancel"))}</button>`}</div>`;
      }
      case "ready":
        return head(t("update.title")) + `<div class="dialog-body">
            <div class="callout callout-green">${icon("shield")}<div class="callout-body"><strong>${esc(t("update.verified"))}</strong><span>${esc(t("update.verified.body", { v: info.version }))}</span></div></div>
            ${u.installError ? `<div class="callout callout-amber" role="status" style="margin-top:10px">${icon("alert")}<div class="callout-body"><strong>${esc(t("toast.installFailed"))}</strong><span>${esc(u.installError)}</span></div></div>` : ""}
            ${S.gameRunning ? `<div class="callout callout-amber" style="margin-top:10px">${icon("alert")}<div class="callout-body"><strong>${esc(t("update.gameRunning.title"))}</strong><span>${esc(t("update.gameRunning.body"))}</span><div class="callout-actions"><button class="btn btn-secondary btn-sm" type="button" data-action="update-game-closed">${esc(t("update.gameClosed"))}</button></div></div></div>` : ""}
            <p style="margin-top:12px">${esc(t("update.keep"))}</p>
          </div>
          <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("update.later"))}</button><button class="btn btn-primary" type="button" data-action="update-install" ${S.gameRunning ? "disabled" : ""}>${icon("package", "icon-sm")}${esc(t("update.install"))}</button></div>`;
      case "installing":
        return head(t("update.title")) + `<div class="dialog-body">${state('<span class="state-badge"><span class="spinner spinner-lg"></span></span>', t("update.installing"), t("update.installing.sub"))}</div>`;
      case "done":
        return head(t("update.title")) + `<div class="dialog-body">${state(`<span class="state-badge ok">${icon("check")}</span>`, t("update.done.title"), t("update.done.body", { v: info?.version || installed }))}</div><div class="dialog-foot"><button class="btn btn-primary" type="button" data-action="update-restart" data-autofocus>${icon("refresh", "icon-sm")}${esc(t("update.restart"))}</button></div>`;
      default:
        return "";
    }
  }
  async function checkUpdate({ silent = false } = {}) {
    const u = ui.update;
    if (fromNexus()) return;
    if (u.phase === "checking" || u.phase === "downloading" || u.phase === "verifying" || u.phase === "installing") return;
    if (silent && (u.info?.rollback || dlg?.kind === "update")) return;
    u.phase = "checking";
    if (dlg?.kind === "update") setDialog(updateHTML());
    if (ui.page === "about") renderPage();
    try {
      const info = await RT.update.check({ silent });
      u.info = info;
      u.phase = info.latest ? "latest" : "available";
      u.line = "auto";
      if (!info.latest && silent && dlg?.kind !== "update") toast({ kind: "info", title: t("toast.update.available", { v: info.version }), body: t("toast.update.body"), actions: [{ label: t("toast.update.view"), action: "open-update" }], timeout: 10000 });
    } catch (error) {
      u.phase = "error";
      u.info = null;
      u.error = { code: error.code || "offline", tried: error.tried || [] };
      // The Nexus Mods build refuses without connecting; the page learns its channel here if "info" never answered.
      if (error.code === "updatesOff") { S.channel = "nexus"; u.phase = "idle"; renderPage(); }
      if (silent) u.phase = "idle";
    }
    u.lastChecked = Date.now();
    store.set("lastChecked", u.lastChecked);
    if (dlg?.kind === "update") setDialog(updateHTML());
    if (ui.page === "about") renderPage();
    renderTopbar();
  }
  // Asks for the older version's download lines; the dialog then confirms it and goes on like an update.
  async function rollbackTo(version) {
    const u = ui.update;
    if (fromNexus()) return;
    if (u.phase === "checking" || u.phase === "downloading" || u.phase === "verifying" || u.phase === "installing") return;
    u.phase = "checking";
    setDialog(updateHTML());
    try {
      const info = await RT.update.selectVersion(version);
      u.info = { ...info, rollback: true };
      u.phase = "available";
      u.line = "auto";
    } catch (error) {
      u.info = null;
      u.phase = "error";
      u.error = { tried: error.tried || [] };
    }
    if (dlg?.kind === "update") setDialog(updateHTML());
    renderTopbar();
  }
  function openUpdate() {
    const u = ui.update;
    if (fromNexus()) { openDialog("update", updateHTML()); return; }
    if (["idle", "latest", "error", "done"].includes(u.phase) || !u.info || (u.phase === "available" && u.info.rollback)) {
      openDialog("update", "");
      checkUpdate();
    } else openDialog("update", updateHTML());
    setDialog(updateHTML());
  }
  async function downloadUpdate() {
    const u = ui.update;
    u.installError = "";
    u.phase = "downloading";
    try {
      // Automatic: a line that fails hands over to the next one. A cancel stops here.
      const order = u.line === "auto" ? autoLines(u.info) : [lineFor(u.info, u.line)];
      for (let i = 0; i < order.length; i++) {
        u.lineNow = order[i].id;
        u.progress = { done: 0, total: u.info.size, speed: 0 };
        setDialog(updateHTML());
        u.dl = RT.update.download(order[i].id, u.info.size, p => { u.progress = p; if (dlg?.kind === "update" && !patchDownload()) setDialog(updateHTML()); });
        try {
          await u.dl.promise;
          break;
        } catch (error) {
          if (error.code === "cancelled" || i === order.length - 1) throw error;
        }
      }
      u.dl = null;
      u.phase = "verifying";
      setDialog(updateHTML());
      await RT.update.verify();
      u.phase = "ready";
    } catch (error) {
      u.dl = null;
      u.phase = "available";
      if (error.code !== "cancelled") toast({ kind: "error", title: t("update.error.title") });
    }
    if (dlg?.kind === "update") setDialog(updateHTML());
  }
  async function installUpdate() {
    const u = ui.update;
    if (u.phase !== "ready" || fromNexus()) return;
    u.installError = "";
    u.phase = "installing";
    setDialog(updateHTML());
    try {
      await RT.update.install();
      u.phase = "done";
    } catch (error) {
      const code = error?.code;
      if (code === "verify") {
        u.phase = "available";
        toast({ kind:"error", title:t("toast.installFailed"), body:t("update.redownload") });
      } else {
        u.phase = "ready";
        u.installError = code === "gameRunning" ? t("reason.gameRunning")
          : ["gameFilesBusy", "updateBusy"].includes(code) ? t("reason.gameFilesBusy")
          : error?.detail || (!code && error?.message) || t("update.installRetry");
      }
    }
    if (dlg?.kind === "update") setDialog(updateHTML());
    renderTopbar();
  }

  // ---------- History drawer ----------
  function jobTitle(job) {
    const p = job.payload || {}, u = byId.get(p.unit_id);
    switch (job.action) {
      case "queue_spawn": return t("history.queuePrefix") + (u?.name || p.unit_id || "") + " ×" + p.count;
      case "set_summon_queue": return p.enabled ? t("history.queueEnable") : t("history.queueDisable");
      case "configure_summon_queue": return t("queueSettings.history", { seconds: p.interval_ms / 1000 });
      case "cancel_summon_queue": return t("history.cancelSummon");
      case "spawn": return p.team === "neutral" ? t("action.spawnNeutral", { name: u?.name, n: p.count })
        : p.team === "companion" ? t("action.spawnCompanion", { name: u?.name, n: p.count }) : t("action.spawn", { name: u?.name, n: p.count, team: teamName(p.team) });
      case "configure_unit_key": return t("action.configure_unit_key", { name: u?.name });
      case "set_spawn_difficulty": return t("action.set_spawn_difficulty", { name: diffName(p.difficulty) });
      case "set_spawn_level": {
        if (p.level_mode === "CYCLE") return t("history.cyclePrefix") + t(CYCLE_CHOICES[p.level]);
        // The app's own payload says mode/unit; a job read back from backend.py says level_mode/unit_id.
        const mode = p.mode || p.level_mode, unit = byId.get(p.unit || p.unit_id);
        return mode === "UNIT" ? t("action.set_spawn_level.unit", { name: unit?.name || p.unit || p.unit_id, label: p.level == null ? t("level.backToDefault") : t("level.levelN", { n: p.level }) })
          : t("action.set_spawn_level", { name: mode === "CUSTOM" ? t("level.customN", { n: p.level }) : t("level.mode." + mode) });
      }
      case "set_boss_combos": return t(p.enabled ? "ai.combo.on" : "ai.combo.off");
      case "set_fun_feature": return t("action.set_fun_feature", { name: t("fun." + p.feature + ".name"), state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_team_immortal": return t("action.set_team_immortal", { team: teamName(p.team), state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_clock_hud": return t("action.set_clock_hud", { state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_offcombat_regen": return t(p.enabled ? "offcombatRegen.history.on" : "offcombatRegen.history.off");
      case "set_weather": return t("weather.title") + " · " + t("weather." + p.mode);
      case "set_battle_music": return t("arenaMusic.history") + (p.mode === "NATIVE" ? t("arenaMusic.game") : p.mode === "AUTO" ? t("arenaMusic.automatic") : p.mode === "LOCAL" ? t("arenaMusic.localMode") : (I18N.lang === "en" ? t("musicTrack." + p.track) : (window.PG_MUSIC_TRACKS || []).find(row => row.id === p.track)?.label || p.track));
      case 'hun_body_probe': return `${t("arenaMusic.summonHistory")} ×`+(p.count || 1);
      case "set_execution_camera": return t("action.set_execution_camera", { state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_execution_appearance": return t("action.set_execution_appearance", { state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_companion_executions": return t("action.set_companion_executions", { state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_companion_grab_block": return cmText("禁用随从投技","Disable companion grabs")+" · "+t(p.enabled ? "fun.on" : "fun.off");
      case "set_companion_passage": return t("action.set_companion_passage", { state: t(p.enabled ? "fun.on" : "fun.off") });
      case "set_companion_minion_executions": return t("action.set_companion_minion_executions", { state: t(p.enabled ? "fun.on" : "fun.off") });
      case "toggle_photo": case "photo_panel": case "toggle_selfie": case "selfie_pose": case "selfie_next": case "selfie_shot":
      case "eyes_player": case "eyes_npc": case "toggle_cinema": case "cycle_battle_hud":
        return t("keys.action."+job.action);
      case "set_camera_track": return t("action.set_camera_track");
      case "set_unit_rule": return t("action.set_unit_rule", { name: byId.get(p.unit || p.unit_id)?.name || p.unit || p.unit_id, value: p.rule === "remote_reflect" ? t("shieldReflect." + p.value) : ["menghua_stage","execution_minions","entourage"].includes(p.rule) ? unitRuleLabel(p.unit || p.unit_id, p.rule, p.value) : t(`unitRule.${p.rule}.${p.value}`) });
      case "set_stat_mode": return t("action.set_stat_mode", { mode: t("stats.mode." + p.mode) });
      case "manage_companion": return cmText("随从设置与指令","Companion settings and commands");
      case "summon_mu_companion": return cmText("召唤双阶段沐小葵","Summon dual-form Mu Xiaokui");
      case "set_companion_stats": return t("action.set_companion_stats", { mode: t("stats.mode." + p.mode) });
      case "set_ai_params": return t("action.set_ai_params");
      default: return t("action." + job.action);
    }
  }
  function historyHTML() {
    const list = RT.jobs.filter(j => j.action !== "select_unit");
    const stateIcon = { pending: '<span class="spinner" style="width:14px;height:14px"></span>', succeeded: icon("check"), failed: icon("x"), uncertain: icon("alert") };
    const body = list.length ? list.map(job => `<div class="job job-${job.status}">
        <span class="job-icon">${stateIcon[job.status] || icon("clock")}</span>
        <div class="job-main"><div class="job-title">${esc(jobTitle(job))}</div>
          <div class="job-meta"><span>${esc(t("history.state." + job.status))}</span><span>·</span><span>${esc(fmtAgo(job.created))}</span><span class="mono">#${job.id}</span></div>
          ${job.status === "failed" ? `<div class="job-msg">${esc(reasonText(job.code, job.message))}</div>` : job.status === "uncertain" ? `<div class="job-msg">${esc(t("history.uncertainHelp"))}</div>` : job.warning === "matchFailed" ? `<div class="job-msg job-msg-warn">${esc(t("history.matchWarn"))}</div>` : ""}</div>
      </div>`).join("")
      : `<div class="empty"><span class="empty-icon">${icon("history")}</span><h3>${esc(t("history.empty"))}</h3><p>${esc(t("history.empty.body"))}</p></div>`;
    // Always here, so a player whose commands stopped reaching the game finds the way out.
    const waiting = S.queue?.count || 0, busy = ui.busy.has("clearQueue");
    const tools = `<div class="queue-tools${waiting ? " queue-tools-waiting" : ""}"><span>${esc(waiting ? t("queue.clear.pending", { n: waiting }) : t("queue.clear.hint"))}</span>
      <button class="btn btn-secondary btn-sm" type="button" data-action="clear-queue" ${busy ? "disabled" : ""}>${busy ? '<span class="spinner" style="width:12px;height:12px"></span>' : icon("trash", "icon-sm")}${esc(t("queue.clear"))}</button></div>`;
    return `<div class="drawer-head"><h2 id="dlg-title">${esc(t("history.title"))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div><div class="drawer-body">${tools}${body}</div>`;
  }
  async function clearQueue() {
    if (ui.busy.has("clearQueue")) return;
    ui.busy.add("clearQueue");
    const scope = [S.poolStatus?.scope, S.arenaRosterSession];
    const sameScope = () => scope[0] === S.poolStatus?.scope && scope[1] === S.arenaRosterSession;
    const refresh = () => { if (ui.page === "arena") renderBanner(); if (dlg?.kind === "history") setDialog(historyHTML()); };
    refresh();
    try {
      const r = await RT.clearQueue();
      if (!sameScope()) return;
      const n = (r.cleared || 0) + (r.interrupted || 0);
      if (r.files_left?.length) toast({ kind: "warning", title: n ? t("toast.queue.cleared", { n }) : t("toast.queue.empty"), body: t("toast.queue.filesLeft") });
      else if (r.summon_cancel_requested) toast({ kind: "info", title: t("history.clearRequested"), body: t("history.clearHelp") });
      else if (n) toast({ kind: "success", title: t("toast.queue.cleared", { n }), body: t("toast.queue.cleared.body") });
      else toast({ kind: "info", title: t("toast.queue.empty") });
    } catch (error) {
      if (!sameScope()) return;
      const unknown = error.code === "submissionUnknown";
      toast({ kind: unknown ? "warning" : "error", title: t(unknown ? "history.state.uncertain" : "toast.queue.failed"), body: reasonText(error.code, error.detail) });
    } finally {
      ui.busy.delete("clearQueue");
      refresh();
    }
  }
  function openHistory() {
    closePopover();
    closeDialog(false);
    const wrap = document.createElement("div");
    wrap.innerHTML = `<div class="backdrop" data-action="dialog-dismiss"></div><aside class="drawer" id="dialog" role="dialog" aria-modal="true" aria-labelledby="dlg-title" tabindex="-1">${historyHTML()}</aside>`;
    overlays.appendChild(wrap);
    dlg = { kind: "history", wrap, prev: document.activeElement };
    ui.historyOpen = true;
    ui.seenFailures = visibleFailureCount();
    renderTopbar();
    $("#dialog").focus();
  }

  // ---------- Menus & small dialogs ----------
  function connPopoverHTML() {
    const online = RT.online(), ready = RT.ready();
    const item = (ok, label) => `<div class="check-item${ok ? "" : " todo"}">${ok ? `<span class="state-icon state-ok">${icon("check")}</span>` : `<span class="state-icon" style="border:1.5px dashed var(--border-strong)"></span>`}<span>${esc(label)}</span></div>`;
    const hint = { offline: "conn.hint.offline", connecting: "conn.hint.connecting", notInMap: "conn.hint.notInMap", ready: "conn.hint.ready" }[S.game];
    return `<div class="popover-pad" style="width:320px">
      <div class="row-title">${esc(t("conn.title"))}</div>
      <div class="checklist">${item(true, t("conn.check.app"))}${item(online, t("conn.check.game"))}${item(ready, t("conn.check.map"))}</div>
      <p class="muted" style="font-size:12.5px">${esc(S.game === "mismatch" ? t("conn.hint.mismatch", { mod: S.modVersion, app: S.expectedBuild || S.appVersion }) : t(hint))}</p>
      <div class="callout-actions">
        ${S.game === "offline" ? `<button class="btn btn-primary btn-sm" type="button" data-action="launch-game">${icon("gamepad", "icon-sm")}${esc(t("conn.launch"))}</button>` : ""}
        ${S.game === "mismatch" ? `<button class="btn btn-primary btn-sm" type="button" data-action="nav" data-page="settings">${icon("download", "icon-sm")}${esc(t("conn.updateMod"))}</button>` : ""}
        <a class="btn btn-ghost btn-sm" href="${REPO}#readme" target="_blank" rel="noopener noreferrer">${esc(t("conn.help"))}${icon("external", "icon-sm")}</a>
      </div></div>`;
  }
  function langMenuHTML() {
    const check = on => (on ? icon("check", "check") : "");
    return `<div class="menu-label">${esc(t("settings.language"))}</div>
      <button class="menu-item" type="button" role="menuitemradio" aria-checked="${ui.langMode === "auto"}" data-action="set-lang" data-value="auto">${icon("globe")}<span>${esc(t("settings.language.auto"))}</span><small>${esc(langName(detected.lang))}</small>${check(ui.langMode === "auto")}</button>
      <div class="menu-sep"></div>
      ${I18N.ACTIVE_LANGS.map(l => `<button class="menu-item" type="button" role="menuitemradio" aria-checked="${ui.langMode === "manual" && ui.lang === l.id}" data-action="set-lang" data-value="${l.id}" lang="${l.html}"><span style="width:18px"></span><span>${esc(langName(l.id))}</span>${check(ui.langMode === "manual" && ui.lang === l.id)}</button>`).join("")}
      <div class="menu-sep"></div><button class="menu-item" type="button" role="menuitem" data-action="language-support-settings">${esc(t("languageSupport.menu"))}</button>`;
  }
  function helpMenuHTML() {
    return `<button class="menu-item" type="button" role="menuitem" data-action="onboarding">${icon("book")}<span>${esc(t("help.guide"))}</span></button>
      <button class="menu-item" type="button" role="menuitem" data-action="shortcuts">${icon("keyboard")}<span>${esc(t("help.shortcuts"))}</span></button>
      <div class="menu-sep"></div>
      <a class="menu-item" role="menuitem" href="${REPO}#readme" target="_blank" rel="noopener noreferrer">${icon("help")}<span>${esc(t("help.faq"))}</span>${icon("external", "check")}</a>
      <a class="menu-item" role="menuitem" href="${REPO}/issues" target="_blank" rel="noopener noreferrer">${icon("message")}<span>${esc(t("help.feedback"))}</span>${icon("external", "check")}</a>
      <div class="menu-sep"></div>
      <button class="menu-item" type="button" role="menuitem" data-action="nav" data-page="about">${icon("info")}<span>${esc(t("nav.about"))}</span><small>v${esc(installedVersion())}</small></button>`;
  }
  function shortcutsDialog() {
    const row = (keys, label) => `<div class="row" style="padding:10px 0"><div class="row-main">${esc(label)}</div><div class="row-side">${keys.map(k => kbd(k)).join(" ")}</div></div>`;
    openDialog("shortcuts", `<div class="dialog-head"><h2 id="dlg-title">${esc(t("help.shortcuts"))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body"><div class="section-label">${esc(t("shortcuts.app"))}</div><div class="rows">
        ${row(["/"], t("shortcuts.search"))}${row(["←", "→", "↑", "↓"], t("shortcuts.move"))}${row(["Enter"], t("shortcuts.select"))}${row(["B"], t("shortcuts.blue"))}${row(["R"], t("shortcuts.red"))}${row(["N"], t("shortcuts.neutral"))}${row(["Ctrl", "Enter"], t("shortcuts.summon"))}${row(["Esc"], t("shortcuts.close"))}
      </div><div class="section-label" style="margin-top:14px">${esc(t("shortcuts.game"))}</div><div class="rows">
        ${KEY_GROUPS.flatMap(([, actions]) => actions).map(a => `<div class="row" style="padding:10px 0"><div class="row-main">${esc(t("keys.action." + a))}</div><div class="row-side">${S.keys[a] ? keyCap(S.keys[a]) : `<span class="key-unbound">${esc(t("keys.unbound"))}</span>`}</div></div>`).join("")}
      </div><p class="muted" style="font-size:12.5px;margin-top:10px">${esc(t("shortcuts.gameNote"))} <button class="btn-link" type="button" data-action="nav" data-page="hotkeys">${esc(t("shortcuts.gameSet"))}</button></p></div>`);
  }
  function pathDialog(error = "", value = gamePath()) {
    const html = `<div class="dialog-head"><h2 id="dlg-title">${esc(t("path.title"))}</h2><button class="icon-btn icon-btn-sm" type="button" data-action="dialog-close" aria-label="${esc(t("common.close"))}">${icon("x")}</button></div>
      <div class="dialog-body"><p>${esc(t("path.body"))}</p>
        <div style="display:flex;gap:8px;margin-top:12px"><label class="search" style="flex:1;min-width:0">${icon("folder")}<input id="path-input" type="text" value="${esc(value)}" spellcheck="false" style="padding-right:12px;font-family:var(--font-mono);font-size:12.5px" data-autofocus></label>
          ${RT.hasHost ? `<button class="btn btn-secondary" type="button" data-action="path-browse">${esc(t("path.browse"))}</button>` : ""}</div>
        ${error ? `<div class="inline-error">${icon("alert")}<span>${esc(error)}</span></div>` : ""}
        <p class="muted" style="font-size:12px;margin-top:10px">${esc(t("path.example"))}</p></div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.cancel"))}</button><button class="btn btn-primary" type="button" data-action="path-save">${esc(t("common.save"))}</button></div>`;
    if (dlg?.kind === "path") setDialog(html); else openDialog("path", html, "dialog-sm");
  }
  function confirmScan() {
    openDialog("confirm", `<div class="dialog-head"><h2 id="dlg-title">${esc(t("scan.confirmTitle"))}</h2></div>
      <div class="dialog-body"><p>${esc(t("scan.confirmBody"))}</p></div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.cancel"))}</button><button class="btn btn-primary" type="button" data-action="scan-confirm" data-autofocus>${icon("scan", "icon-sm")}${esc(t("settings.scan.btn"))}</button></div>`, "dialog-sm");
  }
  async function copyText(text, preview = true) {
    try { await navigator.clipboard.writeText(text); }
    catch {
      const previous = document.activeElement;
      const area = Object.assign(document.createElement("textarea"), { value: text });
      (document.querySelector("#dialog") || document.body).appendChild(area);
      area.select();
      const copied = document.execCommand("copy");
      area.remove();
      previous?.focus({ preventScroll: true });
      if (!copied) {
        toast({ kind: "error", title: t("matchReport.copyFailed") });
        return;
      }
    }
    toast({ kind: "success", title: t("common.copied"), body: preview ? text : undefined, timeout: 2500 });
  }

  // ---------- Onboarding ----------
  function onbHTML(entering) {
    const step = ui.onb.step, labels = ["onb.step.welcome", "onb.step.game", "onb.step.ready"];
    const steps = labels.map((k, i) => `${i ? '<span class="onb-step-line"></span>' : ""}<span class="onb-step${i === step ? " is-current" : i < step ? " is-done" : ""}"><i>${i < step ? icon("check", "icon-sm") : i + 1}</i>${esc(t(k))}</span>`).join("");
    let body = "", foot = "";
    if (step === 0) {
      const options = [`<option value="auto" ${ui.langMode === "auto" ? "selected" : ""}>${esc(t("settings.language.auto"))} · ${esc(langName(detected.lang))}</option>`, ...I18N.ACTIVE_LANGS.map(l => `<option value="${l.id}" ${ui.langMode === "manual" && ui.lang === l.id ? "selected" : ""}>${esc(langName(l.id))}</option>`)].join("");
      body = `<div class="onb-hero"><span class="seal seal-xl" aria-hidden="true">斗</span><h1 id="onb-title">${esc(t("onb.welcome.title"))}</h1><p>${esc(t("onb.welcome.body"))}</p></div>
        <div class="onb-features">${[["grid", 1], ["user-plus", 2], ["swords", 3]].map(([ic, n]) => `<div class="feature"><span class="feature-icon">${icon(ic)}</span><div class="feature-num">${esc(t("onb.stepN", { n }))}</div><h3>${esc(t("onb.f" + n))}</h3><p>${esc(t("onb.f" + n + ".desc"))}</p></div>`).join("")}</div>
        <div class="onb-lang">${icon("globe", "icon-sm")}<span>${esc(t("onb.language"))}</span><select class="select" id="onb-lang" style="height:32px" aria-label="${esc(t("settings.language"))}">${options}</select></div>`;
      foot = `<span class="grow muted" style="font-size:12.5px">${esc(t("onb.credit"))}</span><button class="btn btn-primary" type="button" data-action="onb-next" data-autofocus>${esc(t("onb.start"))}${icon("arrow-right", "icon-sm")}</button>`;
    } else if (step === 1) {
      const o = ui.onb, comps = o.comps;
      const found = o.game ? `<div class="found-card"><span class="found-icon">${icon("check")}</span><div class="found-main"><strong>${esc(t("onb.game.found"))}</strong><span class="mono" title="${esc(gamePath())}">${esc(gamePath())}</span><span class="muted" style="font-size:12px">${esc(o.game.store)} · build ${esc(o.game.build)}</span></div><button class="btn btn-ghost btn-sm" type="button" data-action="change-path">${esc(t("settings.game.change"))}</button></div>`
        : o.detect === "failed" ? `<div class="callout callout-amber">${icon("search")}<div class="callout-body"><strong>${esc(t("onb.game.notFound"))}</strong><span>${esc(t("onb.game.notFound.body"))}</span><div class="callout-actions"><button class="btn btn-primary btn-sm" type="button" data-action="change-path">${icon("folder", "icon-sm")}${esc(t("onb.game.pick"))}</button></div></div></div>`
        : `<div class="searching"><span class="spinner"></span><span>${esc(t("onb.game.searching"))}</span></div>`;
      const compList = comps ? `<div class="field-label" style="margin-top:22px">${esc(t("settings.game.components"))}</div>${componentsHTML()}` : o.game ? `<div class="searching">${'<span class="spinner"></span>'}<span>${esc(t("onb.game.checking"))}</span></div>` : "";
      const allOk = comps && S.installed;
      body = `<h1 class="onb-section-title" id="onb-title">${esc(t("onb.game.title"))}</h1><p class="onb-section-sub">${esc(t("onb.game.sub"))}</p>${found}${compList}
        ${allOk ? `<div class="callout callout-green" style="margin-top:14px">${icon("check-circle")}<div class="callout-body"><strong>${esc(t("onb.game.allOk"))}</strong><span>${esc(t("onb.game.allOk.body"))}</span></div></div>` : ""}`;
      foot = `<button class="btn btn-ghost" type="button" data-action="onb-back">${icon("chevron-left", "icon-sm")}${esc(t("onb.back"))}</button><span class="grow"></span><button class="btn btn-primary" type="button" data-action="onb-next" ${allOk ? "" : "disabled"}>${esc(t("onb.next"))}${icon("arrow-right", "icon-sm")}</button>`;
    } else {
      body = `<h1 class="onb-section-title" id="onb-title">${esc(t("onb.ready.title"))}</h1><p class="onb-section-sub">${esc(t("onb.ready.sub"))}</p>
        <div class="ready-list">${[1, 2, 3].map(n => `<div class="ready-item"><span class="ready-num">${n}</span><div><strong>${esc(t("onb.ready.s" + n))}</strong><span>${esc(t("onb.ready.s" + n + ".desc"))}</span></div></div>`).join("")}</div>`;
      foot = `<button class="btn btn-ghost" type="button" data-action="onb-back">${icon("chevron-left", "icon-sm")}${esc(t("onb.back"))}</button><span class="grow"></span><button class="btn btn-secondary" type="button" data-action="onb-launch">${icon("gamepad", "icon-sm")}${esc(t("conn.launch"))}</button><button class="btn btn-primary" type="button" data-action="onb-finish" data-autofocus>${esc(t("onb.enter"))}${icon("arrow-right", "icon-sm")}</button>`;
    }
    return `<div class="onb-card" role="dialog" aria-modal="true" aria-labelledby="onb-title">
      <div class="onb-top"><span class="seal" aria-hidden="true">斗</span><div class="onb-steps">${steps}</div>${step < 2 ? `<button class="btn btn-ghost btn-sm" type="button" data-action="onb-finish">${esc(t("onb.skip"))}</button>` : ""}</div>
      <div class="onb-body${entering ? " is-entering" : ""}" ${step === 0 ? "" : 'style="min-height:380px"'}>${body}</div>
      <div class="onb-foot">${foot}</div></div>`;
  }
  function renderOnboarding() {
    let el = $("#onb");
    if (!ui.onboarding) { el?.remove(); return; }
    if (!el) { el = document.createElement("div"); el.id = "onb"; el.className = "onb"; overlays.appendChild(el); }
    // Progress updates re-render the same step; only a step change animates and moves focus.
    const entering = ui.onb.shownStep !== ui.onb.step;
    ui.onb.shownStep = ui.onb.step;
    el.innerHTML = onbHTML(entering);
    if (entering) (el.querySelector("[data-autofocus]") || el.querySelector(".onb-card"))?.focus?.();
  }
  async function onbDetect() {
    const o = ui.onb;
    if (o.detect !== "idle") return;
    o.detect = "running";
    renderOnboarding();
    try {
      o.game = await RT.setup.detectGame();
      ui.gamePath = o.game.path;
      if (!RT.demo) await RT.setup.setGamePath(o.game.path);
    } catch {
      o.detect = "failed";
      renderOnboarding();
      return;
    }
    renderOnboarding();
    o.comps = await RT.setup.components();
    o.detect = "done";
    renderOnboarding();
  }
  // A folder the player chose by hand: the native window checks it holds the game.
  async function useGamePath(value) {
    if (RT.demo) {
      if (!/PBZ|Phantom/i.test(value)) return t("path.invalid");
      ui.gamePath = value;
      store.set("gamePath", value);
      return "";
    }
    try {
      const info = await RT.setup.setGamePath(value);
      ui.gamePath = info.path;
      ui.onb.game = { path: info.path, store: info.store, build: info.build };
      ui.onb.comps = await RT.setup.components();
      ui.onb.detect = "done";
      return "";
    } catch (error) {
      return error.code === "notGame" ? t("path.invalid") : reasonText(error.code, error.detail);
    }
  }
  async function installComponents() {
    if (ui.installing || uninstallView?.pending) return;
    ui.installing = { step: "loader", ratio: 0 };
    const refresh = () => { if (ui.onboarding) renderOnboarding(); if (ui.page === "settings") renderPage(); };
    refresh();
    try {
      await RT.setup.install(p => { ui.installing = p; refresh(); });
      ui.installing = null;
      if (ui.onboarding) ui.onb.comps = await RT.setup.components();
      toast({ kind: "success", title: t("toast.installed") });
    } catch (error) {
      ui.installing = null;
      toast({ kind: "error", title: t("toast.installFailed"), body: reasonText(error.code, error.detail) });
    }
    refresh();
  }
  function finishOnboarding() {
    ui.onboarding = false;
    store.set("onboarded", true);
    renderOnboarding();
    go("arena");
    showLanguageNotice();
    if (ui.hotfixNoticePending) showHotfixNotice();
    scheduleAutoUpdate();
  }
  // A background check never interrupts the first-run guide; it runs once the guide is closed.
  function scheduleAutoUpdate() {
    if (fromNexus() || !ui.settings.autoUpdate || ui.onboarding || ui.languageNotice || ui.autoChecked) return;
    ui.autoChecked = true;
    setTimeout(() => checkUpdate({ silent: true }), 2600);
  }

  // ---------- Prototype demo panel ----------
  function renderDemo() {
    let panel = $("#demo-panel");
    $("#demo-fab").setAttribute("aria-expanded", String(ui.demoOpen));
    if (!ui.demoOpen) { panel?.remove(); return; }
    if (!panel) { panel = document.createElement("div"); panel.id = "demo-panel"; panel.className = "demo-panel"; document.body.appendChild(panel); }
    const group = (label, key, options) => `<div class="demo-group"><span>${label}</span><div class="demo-opts">${options.map(([value, text]) => `<button class="demo-opt" type="button" data-action="demo-set" data-key="${key}" data-value="${value}" aria-pressed="${String(S[key]) === value}">${text}</button>`).join("")}</div></div>`;
    panel.innerHTML = `<h4>${icon("sliders", "icon-sm")}原型演示控制</h4><p>只在原型里出现，用来切换各种情况。正式版没有这个面板，以下数据都是模拟的。</p>
      ${group("游戏状态", "game", [["offline", "未启动"], ["connecting", "连接中"], ["notInMap", "未进地图"], ["ready", "可以召唤"], ["mismatch", "版本不一致"]])}
      ${group("下一次清理", "stopOutcome", [["ok", "一次清完"], ["partial", "游戏留一条恢复记录"], ["stuck", "两遍都清不完"]])}
      ${group("下一次召唤的结果", "nextOutcome", [["ok", "成功"], ["error", "失败"], ["uncertain", "游戏无回执"], ["matchWarn", "数值没统一（已还原）"], ["matchAbort", "数值还原失败"]])}
      <p>后两项要先打开「数值统一」才会出现。</p>
      ${group("读不到状态的单位", "unreadable", [["0", "没有"], ["1", "1 个"]])}
      ${group("指令队列（之后的指令）", "queueScenario", [["ok", "正常"], ["stuck", "卡住（旧指令文件挡着）"]])}
      ${group("检查更新的结果", "updateScenario", [["available", "有新版本"], ["latest", "已是最新"], ["offline", "网络不通"]])}
      ${group("安装更新时游戏", "gameRunning", [["true", "仍在运行"], ["false", "已退出"]])}
      <div class="demo-group"><span>其他</span><div class="demo-opts">
        <button class="demo-opt" type="button" data-action="demo-f2">模拟游戏内按切队键</button>
        <button class="demo-opt" type="button" data-action="demo-f6" aria-pressed="${S.freeCam}">${esc(t("demo.freeKey"))}</button>
        <button class="demo-opt" type="button" data-action="demo-defeat" ${S.neutral ? "" : "disabled"}>你打倒 1 个暂不配队的</button>
        <button class="demo-opt" type="button" data-action="onboarding">重看新手引导</button>
        <button class="demo-opt" type="button" data-action="demo-reset">${esc(t("demo.reset"))}</button>
      </div></div>`;
  }

  // ---------- Language & theme ----------
  function setLanguage(value) {
    if (value === "auto") { ui.langMode = "auto"; ui.lang = detected.lang; }
    else { ui.langMode = "manual"; ui.lang = PGLanguageSupport.resolve(value); }
    store.set("langMode", ui.langMode);
    store.set("lang", ui.lang);
    I18N.set(ui.lang);
    applyNames(S.unitNames);
    closePopover();
    renderAll();
  }
  function setTheme(theme) {
    ui.theme = theme;
    store.set("theme", theme);
    document.documentElement.dataset.theme = theme;
    renderTopbar();
    if (ui.page === "settings") renderPage();
  }

  // ---------- Events ----------
  const actions = {
    "offcombat-regen": () => run("set_offcombat_regen", { payload: { enabled: !S.offCombatRegen?.on } }),
    "battle-music-save": () => saveBattleMusic(),
    "local-music-import": el => window.PGLocalAudio?.act("import",el),
    "local-music-remove": el => window.PGLocalAudio?.act("remove",el),
    "local-music-volume": el => window.PGLocalAudio?.act("volume",el),
    "local-music-retry": el => window.PGLocalAudio?.act("retry",el),
    "open-manual-beta": () => openManualBeta(),
    "check-manual-beta": () => checkManualBeta(),
    "install-manual-beta": () => installManualBeta(),
    "copy-beta-id": () => copyText(ui.manualBeta?.installation || ""),
    "pool-open": el => { if (ui.capture) cancelCapture(); ui.poolId = el.dataset.id; ui.poolKeyError = ""; renderPage(); },
    "pool-team": el => { if (TEAMS.includes(el.dataset.team)) { updatePool({ team: el.dataset.team }); renderPage(); } },
    "pool-count-step": el => setPoolCount((selectedPool()?.count || 1) + Number(el.dataset.step)),
    "pool-count-set": el => setPoolCount(el.dataset.n),
    "pool-duplicate": () => { const pool = selectedPool(); if (pool) createPool(pool); },
    "pool-clear": () => { updatePool({ unit_ids: [] }); renderPage(); },
    "pool-add-open": () => openPoolPick(),
    "pool-pick-toggle": el => togglePoolPick(el),
    "pool-pick-type": el => setPoolPickType(el.dataset.type),
    "pool-pick-all": () => checkAllPoolPick(true),
    "pool-pick-none": () => checkAllPoolPick(false),
    "pool-pick-add": () => addPoolPick(),
    "pool-remove": el => changePool(el.dataset.id, false),
    "pool-summon": () => summonFromPool(),
    "pool-member-summon": el => summonPoolMember(el.dataset.id, el.dataset.poolId, el.dataset.poolScope),
    "pool-new": () => createPool(),
    "pool-delete": () => deletePool(),
    "pool-save": () => savePoolList(),
    "pool-discard": () => { ui.poolDraft = null; ui.poolKeyError = ""; renderPage(); },
    "pool-key": () => { if (ui.capture?.kind === "pool") cancelCapture(); else startCapture({ kind: "pool", id: selectedPool()?.id }); },
    "pool-unbind": () => { ui.poolKeyError = ""; updatePool({ key_code: 0, modifiers: 0 }); renderPage(); },
    "dock-tab": el => showDockTab(el.dataset.tab),
    "toggle-summon-queue": () => changeSummonQueue("set_summon_queue", { enabled: !S.summonQueue?.on }),
    "queue-settings": () => openQueueSettings(),
    "queue-settings-save": () => saveQueueSettings(),
    "cancel-summon-queue": () => changeSummonQueue("cancel_summon_queue"),
    nav: el => { closePopover(); closeDialog(false); go(el.dataset.page); },
    "patreon-enlarge": () => openDialog("patreon-image", supportImageHTML(true), "dialog-wide"),
    "support-enlarge": () => openDialog("support-image", supportImageHTML(), "dialog-wide"),
    "conn-popover": el => (pop?.anchor === el ? closePopover() : openPopover(el, connPopoverHTML(), { align: "center", role: "dialog" })),
    "lang-menu": el => (pop?.anchor === el ? closePopover() : openPopover(el, langMenuHTML(), { align: "end" })),
    "help-menu": el => (pop?.anchor === el ? closePopover() : openPopover(el, helpMenuHTML(), { align: "end" })),
    "toggle-theme": () => setTheme(ui.theme === "dark" ? "light" : "dark"),
    "set-theme": el => setTheme(el.dataset.value),
    "set-lang": el => setLanguage(el.dataset.value),
    "language-support-settings": () => { closePopover(); go("settings"); $("#language-support")?.scrollIntoView({ block: "center" }); },
    "pick-skin": () => changeSkin("pick"),
    "clear-skin": () => changeSkin("clear"),
    "show-overlay": () => RT.appearance?.overlay().catch(e=>toast({kind:"error",title:t("desktop.overlay"),body:e.message})),
    "open-author-notice": () => openDialog("author-notice", authorNoticeHTML()),
    "open-update": () => { closePopover(); openUpdate(); },
    "hotfix-on": () => saveHotfixPreference(true),
    "hotfix-off": () => saveHotfixPreference(false),
    "hotfix-toggle": () => {
      if (!hotfixAvailable()) return;
      if (!S.hotfix.acknowledged) queueHotfixNotice();
      else saveHotfixPreference(!S.hotfix.enabled);
    },
    "hotfix-notes": () => {
      if (hotfixAvailable() && S.hotfix.revision > 0) openDialog("hotfix-notes", hotfixNotesHTML());
    },
    "open-history": el => { if (el.dataset.toastId) dismissToast(el.dataset.toastId); openHistory(); },
    "clear-queue": () => clearQueue(),
    eyes_player: () => run("eyes_player", {ok:() => t("eyes.started")}),
    eyes_npc: () => run("eyes_npc", {ok:() => t("eyes.started")}),
    "selfie-command": el => {
      const action = el.dataset.command;
      if (SELFIE_KEYS.includes(action)) run(action, { busyKey: "selfie", ok: job => action === "selfie_shot" ? reasonText("", job.message) : "" });
    },
    "track-toggle": () => run("toggle_track", { ok: j => t(/关闭/.test(j.message || "") ? "toast.track.off" : "toast.track.on") }),
    "time-stop": () => run("toggle_time_stop", { ok: j => t(/解除/.test(j.message || "") ? "toast.timeStop.off" : "toast.timeStop.on") }),
    "cam-reset": () => {
      Object.assign(S.camSettings, CAM_DEFAULTS);
      renderView();
      saveCamSettings({ ...CAM_DEFAULTS });
    },
    "dialog-close": () => closeDialog(),
    "dialog-dismiss": () => { if (ui.update.phase !== "installing") closeDialog(); },
    "toast-close": el => dismissToast(el.dataset.toastId),
    select: el => { selectUnit(el.dataset.id, { scroll: !!el.dataset.scroll }); },
    "unit-rule": el => toggleUnitRule(el.dataset.id, el.dataset.rule),
    "execution-options": el => openExecutionOptions(el.dataset.id),
    "execution-options-save": el => saveExecutionOptions(el.dataset.id),
    quick: el => { if (ui.selectedId !== el.dataset.id) selectUnit(el.dataset.id); if (!ui.busy.has("spawn")) summon(el.dataset.id, el.dataset.team, ui.count); },
    type: el => { ui.type = el.dataset.type; renderToolbar(); renderGrid({ animate: true }); },
    "clear-search": () => { ui.query = ""; const input = $("#search"); input.value = ""; input.focus(); renderToolbar(); renderGrid(); },
    "clear-filters": () => { Object.assign(ui, { query: "", type: "all", chapter: "all" }); $("#search").value = ""; renderToolbar(); renderGrid({ animate: true }); },
    team: el => { ui.team = el.dataset.team; renderSelection(); renderSolo(); renderCompanion(); scheduleSync(); followUnitKey(); },
    "count-dec": () => setCount(ui.count - 1),
    "count-inc": () => setCount(ui.count + 1),
    "count-preset": el => setCount(Number(el.dataset.n)),
    "level-apply": () => applyCustomLevel($("#level-custom")?.value),
    summon: () => summon(),
    "retry-selection": () => scheduleSync(true),
    start: () => run("start", { ok: () => t(S.summonQueue?.on && S.summonQueue?.mode !== "TIMED" ? "queueSettings.started" : "toast.fight.start") }),
    stop: () => confirmStop(),
    "stop-confirm": () => stopAll(),
    "stop-again": el => { if (el.dataset.toastId) dismissToast(el.dataset.toastId); stopAll(); },
    rematch: () => rematch(),
    lineups: openPlans,
    "lineup-save": () => planPreview(planFromReport(dlg?.report),true),
    "lineup-commit": () => {
      const name=$("#lineup-name")?.value.trim().slice(0,64);if(!name || !previewPlan)return;
      try{savePlans([...listPlans(),{...previewPlan,name}]);openPlans();}catch(e){toast({kind:"error",title:e.message});}
    },
    "lineup-preview": el => planPreview(listPlans()[Number(el.dataset.index)],false),
    "lineup-delete": el => {savePlans(listPlans().filter((_,i)=>i!==Number(el.dataset.index)));openPlans();},
    "lineup-place": () => startPlacement(previewPlan,!!previewPlan?.restartFight),
    "placement-resume": resumePlacement,
    "placement-restart": () => placement && planPreview({...placement.plan,restartFight:placement.fight},false),
    // The report comes back as one message, its parts split by "；" (save_repair.lua).
    "repair-save": async () => {
      const pending = run("repair_save", { ok: j => {
        ui.repairReport = String(j.message || "").split("；").filter(Boolean);
        return t("toast.repair.done");
      } });
      // Redrawn where the player is on the page: the button shows it is working, then the report under it.
      const redraw = () => {
        if (ui.page !== "settings") return;
        const y = $(".page-scroll")?.scrollTop || 0;
        renderPage();
        const page = $(".page-scroll");
        if (page) page.scrollTop = y;
      };
      redraw();
      const job = await pending;
      redraw();
      return job;
    },
    "cm-squad": cmToggleSquad,
    "recall-companions": () => run("recall_companions", { ok: j => {
      const m = /^已召回 (\d+)\/(\d+)/.exec(j.message || "");
      return m ? t("toast.companion.recalled", { n: Number(m[1]) }) : t("toast.companion.recallNone");
    } }),
    "dismiss-companions": async () => { const job = await run("dismiss_companions", { ok: j => t("toast.companion.dismissed", { n: j.cleared }) }); if (job?.status === "succeeded") { ui.roster.companion = {}; renderCompanion(); } },
    "clear-neutral": async () => { const job = await run("clear_neutral", { ok: j => t("toast.neutral.cleared", { n: j.cleared }) }); if (job?.status === "succeeded") { ui.roster.neutral = {}; renderSolo(); } },
    "solo-again": el => { if (el.dataset.toastId) dismissToast(el.dataset.toastId); soloAgain(); },
    spectator: () => run("toggle_spectator", { busyKey: "toggle_spectator", ok: () => t(S.spectator ? "toast.spectator.on" : "toast.spectator.restoring") }),
    "match-toggle": () => run("toggle_stat_match", { ok: () => (S.statMatch.enabled ? { title: t("toast.match.on"), body: t("toast.match.on.body") } : { title: t("toast.match.off"), body: t("toast.match.off.body") }) }),
    "match-rules": () => matchRulesDialog(),
    "weather-apply": () => setWeather($("#weather-mode").value),
    "weather-restore": () => setWeather("restore"),
    "weather-bind": () => {
      const action = "weather_" + $("#weather-mode").value;
      go("hotkeys"); startCapture({kind:"global",action});
      $(".capture-box")?.scrollIntoView({block:"center"});
    },
    "fun-toggle": el => toggleFun(el.dataset.feature),
    "immortal-toggle": el => toggleImmortal(el.dataset.team),
    "ai-open": () => openAi(),
    "ai-preset": el => {
      const groups = el.dataset.group ? [el.dataset.group] : AI_GROUPS;
      for (const g of groups) for (const [k, v] of Object.entries(AI_PRESET[g])) ui.aiDraft[k] = String(v);
      aiDialog();
    },
    "boss-combos": async () => {
      const enabled = !S.combo?.on;
      await run("set_boss_combos", { busyKey: "set_boss_combos", payload: { enabled }, ok: () => t(enabled ? "ai.combo.on" : "ai.combo.off") });
      renderAi();
    },
    "ai-clear": () => { ui.aiDraft = {}; for (const input of document.querySelectorAll(".dialog .ai-input")) input.value = ""; },
    "ai-save": () => saveAi(),
    "stats-mode": el => setStatMode(el.dataset.mode, el.dataset.set),
    "stats-retry": async el => { const set=el.dataset.set; await loadStatValues(set); statSet(set).render(); },
    "stats-apply": el => applyStats(undefined, el.dataset.set),
    "stats-all": async el => { const set = el.dataset.set || "arena"; if (!ui.statDrafts[set]) await loadStatValues(set); statsDialog(set); },
    "stats-save": () => { closeDialog(); applyStats(undefined, ui.statDialogSet); },
    "stats-clear": () => { ui.statDrafts[ui.statDialogSet] = {}; for (const input of document.querySelectorAll(".dialog .stat-input")) input.value = ""; },
    "clock-hud": () => toggleClockHud(),
    "arena-roster-open": el => openArenaRoster(el.dataset.team),
    "arena-roster-team": el => {
      if (!arenaRosterView || !["blue", "red"].includes(el.dataset.team)) return;
      arenaRosterView.team = el.dataset.team;
      drawArenaRoster(arenaRosterView);
      $("#dialog .dialog-body").scrollTop = 0;
    },
    "arena-roster-remove": el => removeArenaRosterUnit(el.dataset.id),
    "arena-roster-retry": () => loadArenaRoster(arenaRosterView),
    "director-cinema": () => run("toggle_cinema"),
    "director-hud": () => run("cycle_battle_hud"),
    "attack-flash": el => {
      const color = el.dataset.color;
      if ((color === "red" || color === "blue") && S.attackFlash?.supported) {
        return run("set_attack_flash", { busyKey: "attack-flash-" + color, payload: { color, enabled: !S.attackFlash[color] } });
      }
    },
    "match-report-open": () => openMatchReport(),
    "match-report-copy": () => copyMatchReport(),
    "match-report-save": () => saveMatchReport(),
    "execution-camera": () => toggleExecutionCamera(),
    "execution-appearance": () => {
      if (S.executionAppearance?.supported) return run("set_execution_appearance", { payload: { enabled: !S.executionAppearance.on } });
    },
    "companion-executions": () => toggleCompanionExec(),
    "companion-grabs": () => run("set_companion_grab_block", {payload:{enabled:!S.companionGrabBlock?.on}, ok:()=>cmText("随从投技设置已保存","Companion grab setting saved")}),
    "companion-passage": () => toggleCompanionPass(),
    "companion-minion-executions": () => toggleCompanionMinionExec(),
    "match-focus": () => { const el = $("#dock-match"); el?.scrollIntoView({ block: "nearest", behavior: "smooth" }); el?.querySelector(".switch")?.focus({ preventScroll: true }); },
    "companion-stats-focus": () => cmOpen("recovery"),
    "cm-open": () => cmOpen(),
    "cm-mu": () => cmOpen("form","mu"),
    "cm-command": el => cmCommand(el.dataset.verb),
    "cm-read": () => cmLoad(cm),
    "cm-reload": async () => { const view=cm;if (!view || view.sending) return;const who=view.scope;
      if (await cmLoad(view) && cm===view && view.scope===who) {
        view.drafts.delete(who);cmMessage(cmText("已重新载入","Saved values loaded"));cmDraw();
      } },
    "cm-tab": el => { cm.tab=el.dataset.tab;cmDraw('[data-tab="'+cm.tab+'"]'); },
    "cm-step": el => { const input=$("#cm-"+el.dataset.for);if (!input) return;const fn=el.dataset.by==="1"?"stepUp":"stepDown";input[fn]();input.dispatchEvent(new Event("input",{bubbles:true})); },
    "launch-game": () => { closePopover(); RT.launchGame(); toast({ kind: "info", title: t("toast.launching"), body: t("toast.launching.body") }); },
    "unitkey-capture": el => { if (ui.capture?.kind === "unit") cancelCapture(); else startCapture({ kind: "unit", id: el.dataset.id }); },
    "unitkey-remove": async el => {
      const id = el.dataset.id, u = byId.get(id);
      if (ui.selectedId === id) clearTimeout(ui.unitKeyTimer);
      try {
        const job = await RT.command("configure_unit_key", { unit_id: id, code: 0, mods: 0 });
        if (job.status === "succeeded") toast({ kind: "success", title: t("toast.unitKey.removed", { name: u?.name }) });
        else toast({ kind: job.status === "uncertain" ? "warning" : "error", title: t(job.status === "uncertain" ? "history.state.uncertain" : "toast.failed"), body: reasonText(job.code, job.message) });
      }
      catch (error) { toast({ kind: "error", title: t("toast.notSent"), body: reasonText(error.code, error.detail) }); }
      if (ui.page === "hotkeys") renderPage(); else { renderSelection(); renderGrid(); }
    },
    "key-capture": el => { startCapture({ kind: "global", action: el.dataset.keyAction, host: el.dataset.keyHost || "" }); },
    "key-cancel": () => { ui.keyNote = null; cancelCapture(); },
    "key-swap": () => {
      const n = ui.keyNote, mine = S.keys[n.action], names = { a: t("keys.action." + n.action), b: t("keys.action." + n.other) };
      saveGlobalKeys({ ...S.keys, [n.action]: n.key, [n.other]: mine }, t(mine ? "toast.key.swapped" : "toast.key.moved", names), n.action, n.host);
    },
    "key-clear": el => { const a = el.dataset.keyAction; saveGlobalKeys({ ...S.keys, [a]: null }, t("toast.key.removed", { action: t("keys.action." + a) }), a, el.dataset.keyHost || ""); },
    "keys-clear-all": () => openDialog("confirm", `<div class="dialog-head"><h2 id="dlg-title">${esc(t("keys.clearAll.title"))}</h2></div>
      <div class="dialog-body"><p>${esc(t("keys.clearAll.body"))}</p></div>
      <div class="dialog-foot"><button class="btn btn-ghost" type="button" data-action="dialog-close">${esc(t("common.cancel"))}</button><button class="btn btn-danger-solid" type="button" data-action="keys-clear-confirm" data-autofocus>${icon("trash", "icon-sm")}${esc(t("keys.clearAll"))}</button></div>`, "dialog-sm"),
    "keys-clear-confirm": () => { closeDialog(); saveGlobalKeys({ ...NO_KEYS }, t("toast.key.cleared"), null); },
    "camera-enter": () => run("toggle_camera", { ok: () => ({ title: t("toast.camera.on"), body: t("toast.camera.on.body") }) }),
    "camera-exit": () => run("exit_camera", { ok: () => t("toast.camera.off") }),
    "toggle-setting": el => {
      const key = el.dataset.setting;
      ui.settings[key] = !ui.settings[key];
      store.set(key, ui.settings[key]);
      el.setAttribute("aria-checked", ui.settings[key]);
    },
    "detect-game": async () => {
      ui.detecting = true; renderPage();
      try {
        const game = await RT.setup.detectGame();
        const error = await useGamePath(game.path);
        if (error) throw Object.assign(new Error(error), { detail: error });
        toast({ kind: "success", title: t("toast.gameFound"), body: game.path });
      } catch (error) {
        toast({ kind: "warning", title: t("onb.game.notFound"), body: t("onb.game.notFound.body") });
      }
      ui.detecting = false;
      renderPage();
    },
    "change-path": () => pathDialog(),
    "path-browse": async () => {
      try { const path = await RT.setup.pickFolder(); if (path) $("#path-input").value = path; } catch { /* dialog closed */ }
    },
    "path-save": async () => {
      const value = $("#path-input").value.trim();
      const error = await useGamePath(value);
      if (error) { pathDialog(error, value); return; }
      closeDialog();
      if (ui.onboarding) renderOnboarding(); else renderPage();
      toast({ kind: "success", title: t("toast.pathSaved") });
    },
    "install-components": () => installComponents(),
    "uninstall-components": () => openUninstall(),
    "uninstall-confirm": () => confirmUninstall(),
    scan: () => confirmScan(),
    "scan-confirm": async () => { closeDialog(); await run("refresh_catalog", { busyKey: "scan" }); if (ui.page === "settings") renderPage(); },
    "open-folder": async () => {
      if (RT.demo) { toast({ kind: "info", title: t("toast.folder"), body: t("demo.only") }); return; }
      try { await RT.openFolder(); } catch (error) { toast({ kind: "error", title: t("toast.failed"), body: reasonText(error.code, error.detail) }); }
    },
    "export-report": async () => {
      if (RT.demo) { toast({ kind: "success", title: t("toast.report"), body: t("demo.only") }); return; }
      try { toast({ kind: "success", title: t("toast.report"), body: await RT.exportReport() }); }
      catch (error) { toast({ kind: "error", title: t("toast.failed"), body: reasonText(error.code, error.detail) }); }
    },
    "reset-settings": () => {
      Object.assign(ui.settings, { autoUpdate: true, allUnits: false, tech: false });
      ["autoUpdate", "allUnits", "tech"].forEach(k => store.set(k, ui.settings[k]));
      setTheme("light");
      setLanguage("auto");
      toast({ kind: "success", title: t("toast.settingsReset") });
    },
    "copy-uid": () => copyText("10010098"),
    "copy-qq-group": () => copyText(QQ_GROUP),
    "update-check": () => checkUpdate(),
    "update-rollback": el => rollbackTo(el.dataset.value),
    "update-line": el => { ui.update.line = el.dataset.value; setDialog(updateHTML()); $(`.line[data-value="${el.dataset.value}"]`)?.focus(); },
    "update-download": () => downloadUpdate(),
    "update-cancel": () => { ui.update.dl?.cancel(); },
    "update-game-closed": () => { if (RT.demo) { S.gameRunning = false; RT.setGame("offline"); } setDialog(updateHTML()); },
    "update-install": () => installUpdate(),
    "update-restart": () => { if (!RT.demo) { RT.update.restart(); return; } closeDialog(); ui.update = { phase: "idle", info: null, line: "auto", progress: null, error: null, lastChecked: Date.now() }; renderAll(); toast({ kind: "success", title: t("toast.updated", { v: S.appVersion }), body: t("demo.only") }); },
    onboarding: () => { closePopover(); closeDialog(false); ui.onboarding = true; ui.onb = { step: 0, detect: "idle", game: null, comps: null }; renderOnboarding(); },
    shortcuts: () => shortcutsDialog(),
    "onb-next": () => { ui.onb.step = Math.min(2, ui.onb.step + 1); renderOnboarding(); if (ui.onb.step === 1) onbDetect(); },
    "onb-back": () => { ui.onb.step = Math.max(0, ui.onb.step - 1); renderOnboarding(); },
    "onb-launch": () => { RT.launchGame(); finishOnboarding(); toast({ kind: "info", title: t("toast.launching"), body: t("toast.launching.body") }); },
    "onb-finish": () => finishOnboarding(),
    "demo-toggle": () => { ui.demoOpen = !ui.demoOpen; renderDemo(); },
    "demo-set": el => {
      const { key, value } = el.dataset;
      if (key === "game") RT.setGame(value);
      else RT.set({ [key]: value === "true" ? true : value === "false" ? false : /^\d+$/.test(value) ? Number(value) : value });
      if (key === "updateScenario") { ui.update.phase = "idle"; ui.update.info = null; renderTopbar(); }
      renderDemo();
    },
    "demo-f2": () => RT.cycleTeam(),
    "demo-defeat": () => RT.defeatSolo(),
    "demo-f6": () => RT.toggleFreeCam(),
    "demo-reset": () => { store.clear(); location.reload(); },
  };
  // Units per summon; backend.py MAX_SPAWN_COUNT (a guard against a mistyped number, not a game limit).
  const MAX_COUNT = 100;
  function setCount(n) {
    ui.count = Math.max(1, Math.min(MAX_COUNT, Math.round(n) || 1));
    renderSelection();
    scheduleSync();
    followUnitKey();
  }
  // The selected unit's own key follows the team and count chosen above, so each unit can sit on its
  // own side and the player switches it back and forth here.
  function followUnitKey() {
    const id = ui.selectedId, key = S.unitKeys[id], session = S.arenaRosterSession;
    clearTimeout(ui.unitKeyTimer);
    if (!key || !RT.online() || (key.team === ui.team && key.count === ui.count)) return;
    ui.unitKeyTimer = setTimeout(async () => {
      const current = S.unitKeys[id];
      if (ui.selectedId !== id || session !== S.arenaRosterSession || !RT.online() || current?.code !== key.code || current.mods !== key.mods) return;
      try {
        const job = await RT.command("configure_unit_key", { unit_id: id, code: key.code, mods: key.mods, team: ui.team, count: ui.count });
        ui.unitKeyError = job.status === "succeeded" ? "" : reasonText(job.code, job.message);
      } catch (error) {
        ui.unitKeyError = reasonText(error.code, error.detail);
      }
      renderSelection();
      if ($("#grid")) renderGrid();
    }, 400);
  }

  const hudReceipt={until:0,text:"",serial:0};
  function hudResult(key,j) {
    if (!j) return cmText("未取得操作回执","No action receipt");
    if (key==="recall"){
      const m=/已召回\s*(\d+)\/(\d+)/.exec(j.message || "");
      if(m)return cmText("召回到位 ","Recalled ")+m[1]+"/"+m[2];
    }
    if (j.status==="uncertain") return cmText("结果待确认","Outcome unconfirmed");
    if (j.status==="failed") return (key==="summon" && j.spawned>0 ? cmText("已出场 ","Spawned ")+j.spawned+" · " : "")+
      reasonText(j.code,j.detail||j.message);
    if (j.action==="queue_spawn" || j.status==="queued" || j.status==="pending") return cmText("已加入队列","Queued");
    if(j.status!=="succeeded") return cmText("等待游戏确认","Waiting for game");
    if(key==="summon")return cmText("已出场 ","Spawned ")+String(j.spawned ?? "?");
    if(key==="start")return cmText("游戏已确认开战指令","Start confirmed by game");
    return j.message || cmText("游戏已确认","Confirmed by game");
  }
  window.PGHud = {
    state() {
      const ready=RT.ready(), live=RT.online();
      const name=selected()?.name || cmText("未选角色","No fighter selected");
      return {text:Date.now()<hudReceipt.until ? hudReceipt.text : name+" ×"+ui.count+" · "+teamName(ui.team)+"\n"+(live ?
        teamName("blue")+" "+S.blue+"   "+teamName("red")+" "+S.red+"   "+teamName("companion")+" "+S.companion :
        cmText("游戏未连接","Game offline")),
        summon:ready && !summonBlocker() && !ui.busy.has("spawn"), start:ready && !S.frozen && S.fight!=="fighting" &&
          (S.blue>0 && S.red>0 || S.summonQueue?.on && S.summonQueue.mode!=="TIMED" && !S.summonQueue.relayStarted &&
            S.blue+S.summonQueue.blueReserve>0 && S.red+S.summonQueue.redReserve>0) && !ui.busy.has("start"),
        recall:ready && S.companion>0 && !ui.busy.has("recall_companions"),stop:canClear(),stopLabel:clearLabel()};
    },
    async press(key) {
      if (!["summon","start","stop","recall"].includes(key) || !this.state()[key]) return;
      if(key==="stop"){actions.stop();return;}
      const serial=++hudReceipt.serial;
      const queued=key==="summon" && S.summonQueue?.on;
      let job;
      try {job=await actions[key==="recall"?"recall-companions":key]();}
      catch(e){job={status:"failed",message:e.message};}
      if(serial===hudReceipt.serial){
        hudReceipt.text=queued && job?.status==="succeeded" ? cmText("已加入队列","Queued") : hudResult(key,job);
        hudReceipt.until=Date.now()+4500;
      }
    }
  };
  document.addEventListener("click", e => {
    const el = e.target.closest("[data-action]");
    if (pop && !pop.el.contains(e.target) && !pop.anchor.contains(e.target)) closePopover();
    if (ui.capture && !(el && ["unitkey-capture", "key-capture", "key-cancel", "pool-key"].includes(el.dataset.action))) {
      if (!e.target.closest(".capture-box")) cancelCapture();
    }
    if (!el) return;
    const fn = actions[el.dataset.action];
    if (!fn || el.disabled) return;
    if (el.tagName === "A") return;
    e.preventDefault();
    fn(el, e);
  });
  document.addEventListener("input", e => {
    if (cm && e.target.matches("input[data-cm]")) {
      const draft=cmDraft();draft.values[e.target.dataset.cm]=e.target.value;draft.dirty=true;cmMessage(cmText("有未保存的修改","Unsaved changes"));return;
    }
    if (e.target.dataset.poolMemberCount) {
      const saved = savePoolMemberCount(selectedPool(), e.target.dataset.poolMemberCount, e.target.value);
      e.target.setAttribute("aria-invalid", String(!saved));
      e.target.title = saved ? t("poolCard.memberHint") : t("poolCard.invalidCount");
      renderPoolSummon();
      return;
    }
    if (e.target.id === "pool-search") {
      ui.poolPick.query = e.target.value;
      refreshPoolPick();
      return;
    }
    if (e.target.id === "pool-count" || e.target.id === "pool-name") {
      updatePool(e.target.id === "pool-count"
        ? { count: Math.max(1, Math.min(100, Math.trunc(Number(e.target.value)) || 1)) }
        : { name: e.target.value });
      // Typing keeps its focus: only the list entry and the save bar follow.
      const pool = selectedPool(), item = $(".pool-item.is-selected");
      if (pool && item) {
        item.querySelector(".pool-item-name").textContent = pool.name || t("pool.unnamed");
        item.querySelector(".pool-item-meta").textContent = poolItemMeta(pool);
      }
      renderPoolSummon();
      return;
    }
    if (e.target.id === "level-custom") { ui.levelCustom = e.target.value; return; }
    if (e.target.classList?.contains("stat-input")) {
      if (e.target.classList.contains("ai-input")) ui.aiDraft[e.target.dataset.field] = e.target.value;
      else statDraft(e.target.closest(".dialog") ? ui.statDialogSet : e.target.dataset.set)[e.target.dataset.field] = e.target.value;
      const group = e.target.closest(".stat-group");
      if (group) {
        const inputs = [...group.querySelectorAll(".stat-input")];
        group.querySelector(".stat-group-count").textContent = `${inputs.filter(i => i.value.trim()).length}/${inputs.length}`;
      }
      return;
    }
    if (e.target.classList?.contains("stat-filter")) {
      const q = e.target.value.trim().toLowerCase();
      let any = false;
      for (const group of document.querySelectorAll(".dialog .stat-group")) {
        let hits = 0;
        for (const row of group.querySelectorAll(".stat-row")) { const hit = !q || row.dataset.search.includes(q); row.hidden = !hit; hits += hit; }
        group.hidden = !hits;
        if (q && hits) group.open = true;
        any ||= hits > 0;
      }
      document.querySelector(".dialog .stat-filter-none").hidden = any;
      return;
    }
    if (e.target.id === "track-resume") document.getElementById("track-resume-value").textContent = trackResumeText(Number(e.target.value));
    if (e.target.classList?.contains("cam-range") && e.target.dataset.cam) {
      const out = document.getElementById("cam-" + e.target.dataset.cam + "-value");
      if (out) out.textContent = camValue(e.target.dataset.cam, Number(e.target.value));
      return;
    }
    if (e.target.id === "search") {
      ui.query = e.target.value;
      clearTimeout(ui.searchTimer);
      ui.searchTimer = setTimeout(() => { renderToolbar(); renderGrid(); }, 90);
    }
  });
  document.addEventListener("change", e => {
    if (cm && e.target.id==="cm-scope") {
      cm.scope=e.target.value;cm.feedback="";
      if (cm.tab==="form" && cm.scope!=="mu" && !cmScope()?.dual) cm.tab="follow";
      cmDraw("#cm-scope");return;
    }
    if (cm && e.target.matches("select[data-cm]")) {
      const key=e.target.dataset.cm,draft=cmDraft();draft.values[key]=e.target.value;draft.dirty=true;
      cmMessage(cmText("有未保存的修改","Unsaved changes"));cmDraw('[data-cm="'+key+'"]');return;
    }
    if (e.target.id === "battle-music-mode" || e.target.id === "battle-music-track") {
      ui.musicDraft = { mode: $("#battle-music-mode").value, track: $("#battle-music-track").value };
      renderBattleMusicState();
    }
    if (e.target.id === "weather-mode") { ui.weatherDraft = e.target.value; renderPage(); }
    if (e.target.id === "pool-pick-chapter") { ui.poolPick.chapter = e.target.value; refreshPoolPick(); }
    if (e.target.id === "pool-count") {
      e.target.value = selectedPool()?.count || 1;
      $$("[data-action='pool-count-set']").forEach(button => button.setAttribute("aria-pressed", String(Number(button.dataset.n) === selectedPool()?.count)));
      renderPoolSummon();
    }
    if (e.target.id === "chapter") { ui.chapter = e.target.value; renderToolbar(); renderGrid({ animate: true }); $("#catalog-col").scrollTop = 0; }
    if (e.target.id === "count-input") setCount(Number(e.target.value));
    if (e.target.id === "diff-select") setDifficulty(e.target.value);
    if (e.target.id === "level-mode") setLevelMode(e.target.value);
    if (e.target.id === "spawn-cycle") setSpawnCycle(Number(e.target.value));
    if (e.target.id === "home-level") setHomeLevel(e.target.dataset.id, e.target.value);
    if (e.target.id === "onb-lang") { setLanguage(e.target.value); }
    if (e.target.classList?.contains("cam-range") && e.target.dataset.cam) saveCamSettings(camSliderValues());
    if (e.target.id === "track-target") saveTrack({ target: e.target.value });
    if (e.target.id === "track-framing") saveTrack({ framing: e.target.value });
    if (e.target.id === "track-resume") saveTrack({ resume: Number(e.target.value) });
  });
  // A details element does not bubble its toggle; keep the free camera settings open across re-renders.
  document.addEventListener("toggle", e => {
    if (e.target.classList?.contains("track-settings")) ui.trackSettingsOpen = e.target.open;
    else if (e.target.classList?.contains("cam-settings")) ui.camSettingsOpen = e.target.open;
  }, true);
  const isTyping = el => el && (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || el.tagName === "SELECT" || el.isContentEditable);
  document.addEventListener("keydown", e => {
    if (e.target?.classList?.contains("xbox-picker") && e.key !== "Escape") return;
    if (ui.capture) {
      if (["Control", "Shift", "Alt", "Meta"].includes(e.key)) return;
      e.preventDefault();
      e.stopPropagation();
      if (e.key === "Escape") { ui.keyNote = null; cancelCapture(); return; }
      if (e.repeat) return;
      if (ui.capture.kind === "global") handleGlobalCapture(e);
      else if (ui.capture.kind === "pool") handlePoolCapture(e);
      else handleUnitCapture(e);
      return;
    }
    if (e.key === "Escape") {
      if (pop) { closePopover(true); return; }
      if (dlg) { if (ui.update.phase !== "installing") closeDialog(); return; }
      if (ui.demoOpen) { ui.demoOpen = false; renderDemo(); return; }
      if (e.target.id === "search" && ui.query) { actions["clear-search"](); return; }
    }
    if (dlg && e.key === "Tab") {
      const focusables = $$("button:not(:disabled), a[href], input, select, [tabindex='0']", $("#dialog"));
      if (focusables.length) {
        const first = focusables[0], last = focusables[focusables.length - 1];
        if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
        else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
      }
    }
    if (pop && ["ArrowDown", "ArrowUp"].includes(e.key)) {
      const items = $$(".menu-item", pop.el), i = items.indexOf(document.activeElement);
      if (items.length) { e.preventDefault(); items[(i + (e.key === "ArrowDown" ? 1 : -1) + items.length) % items.length].focus(); }
      return;
    }
    if (e.target.id === "path-input" && e.key === "Enter") { actions["path-save"](); return; }
    if (ui.page !== "arena" || dlg || ui.onboarding) return;
    if (e.key === "/" && !isTyping(e.target)) { e.preventDefault(); $("#search")?.focus(); return; }
    if ((e.ctrlKey || e.metaKey) && e.key === "Enter") { e.preventDefault(); if (selected() && !summonBlocker() && !ui.busy.has("spawn")) summon(); return; }
    const card = e.target.closest?.(".card-main");
    if (card) {
      if (["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown"].includes(e.key)) { e.preventDefault(); moveGridFocus(card, e.key); return; }
      const team = { b: "blue", r: "red", n: "neutral" }[e.key.toLowerCase()];
      if (team && !e.ctrlKey && !e.altKey && !e.metaKey) {
        e.preventDefault();
        const id = card.dataset.id;
        if (ui.selectedId !== id) selectUnit(id);
        if (!ui.busy.has("spawn")) summon(id, team, ui.count);
      }
    }
    if (e.target.id === "search" && e.key === "ArrowDown") { e.preventDefault(); $(".card-main[tabindex='0']")?.focus(); }
  });

  // ---------- Runtime events ----------
  let jobPaint = null;
  function queueJobPaint(action) {
    if (!jobPaint) {
      jobPaint = { dock: false, selection: false };
      Promise.resolve().then(() => {
        const pending = jobPaint;jobPaint = null;
        renderTopbar();
        if (dlg?.kind === "history") setDialog(historyHTML());
        if (pending.dock && ui.page === "arena") renderDock();
        if (pending.selection) renderSelection();
      });
    }
    if (action === "toggle_spectator") jobPaint.dock = true;
    if (action === "select_unit") jobPaint.selection = true;
  }
  RT.subscribe(event => {
    switch (event.type) {
      case "game":
        // Closing the game removes every summoned unit, so the lineup goes with it.
        if (S.game === "offline") ui.roster = { blue: {}, red: {}, neutral: {}, companion: {} };
        renderTopbar();
        if (ui.page === "arena") renderDock(); else if (ui.page === "hotkeys" || ui.page === "settings") renderPage();
        if (S.game === "ready" && event.type === "game" && ui.prevGame && ui.prevGame !== "ready" && ui.prevGame !== "mismatch") toast({ kind: "success", title: t("toast.connected"), body: t("toast.connected.body") });
        scheduleSync();
        ui.prevGame = S.game;
        break;
      case "casualty":
        renderBattle();
        break;
      case "soloDown":
        renderSolo();
        if (!S.neutral) toast({ kind: "info", title: t("toast.solo.allDown"), body: t("toast.solo.allDown.body"), actions: ui.lastSolo ? [{ label: soloAgainLabel(), action: "solo-again" }] : [] });
        break;
      case "freeCam":
        if (ui.page === "arena") renderDock();
        break;
      case "fightEnd":
        renderBattle();
        toast({ kind: "success", title: t("field.winner." + event.winner), body: (event.winner === "draw" ? t("field.result.draw") : t("field.result.left", { n: S[event.winner] }))
          + (S.clock.state === "ended" ? ` · ${t("field.time", { time: fmtClock(S.clock.seconds) })}` : "") });
        break;
      case "spectator":
        if (ui.page === "arena") renderDock();
        toast({ kind: "info", title: t("toast.spectator.off") });
        break;
      case "teamKey":
        ui.team = event.team;
        scheduleSync();
        renderSelection();
        renderSolo();
        renderCompanion();
        toast({ kind: "info", title: t("toast.teamKey", { team: teamName(event.team) }), body: t("toast.teamKey.body") });
        break;
      case "job":
        // A status response may settle many jobs. Keep their receipts separate, but paint once before the next frame.
        queueJobPaint(event.job.action);
        break;
      case "scan":
        if (ui.page === "settings") renderPage();
        break;
      case "scanDone":
        if (ui.page === "settings") renderPage();
        toast({ kind: "success", title: t("toast.scanDone"), body: t("toast.scanDone.body", { n: fmtNum(UNITS.length) }) });
        break;
      case "demo":
        renderTopbar();
        if (ui.page === "arena") renderDock();
        if (dlg?.kind === "update") setDialog(updateHTML());
        break;
      case "host":
        // Version, channel, game folder and components arrived from the native window.
        renderTopbar();
        if (ui.page === "arena") renderBanner();
        if (ui.onboarding) renderOnboarding();
        else if (ui.page === "settings" || ui.page === "about") renderPage();
        if (dlg?.kind === "update") setDialog(updateHTML());
        queueHotfixNotice();
        break;
      case "hotfix":
        refreshHotfixControls();
        if (dlg?.kind === "hotfix-notes") setDialog(hotfixNotesHTML());
        if (event.applied && !document.hidden && !ui.onboarding) toast({kind:"info",title:t("hotfix.receipt", {n:S.hotfix.revision}),
          actions:[{label:t("hotfix.view"),action:"hotfix-notes"}]});
        break;
      case "state": {
        // RealRuntime names the parts whose data changed, so polling never re-renders what the player is using.
        const p = event.parts;
        if (p.has("sel")) scheduleSync();
        if (p.has("catalog")) selectionCatalogReady();
        if (p.has("names")) applyNames(S.unitNames);
        if (p.has("topbar")) renderTopbar();
        if (p.has("queue")) {
          if (ui.page === "arena" && !p.has("sel")) renderBanner();
          if (dlg?.kind === "history") setDialog(historyHTML());
        }
        if (ui.page === "arena") {
          if (p.has("sel")) { renderBanner(); renderSelection(); }
          if (p.has("solo")) renderSolo();
          if (p.has("companion")) renderCompanion();
          else if (p.has("companionManager")) cmPoll();
          if (p.has("diff")) renderDifficulty();
          if (p.has("match")) renderMatch();
          else if (aiRead && aiRead.scope !== aiScope()) renderAi();
          if (p.has("battle")) renderBattle();
          else if (p.has("clock")) renderClock();
          if (p.has("arenaRoster") || (p.has("battle") && dlg?.kind === "arena-roster")) loadArenaRoster(arenaRosterView);
          if (p.has("view")) { renderView(); renderDockTabs(); }
          if (p.has("summonQueue")) renderSummonQueueSettings();
          if (p.has("grid") && !ui.capture) renderGrid();
        } else if (ui.page === "hotkeys" && p.has("keys") && !ui.capture && !ui.keysSaving) renderPage();
        else if (ui.page === "settings") { if (p.has("settings")) renderPage(); else if (p.has("battleMusic")) renderBattleMusicState(); }
        else if (ui.page === "pool") {
          if ((p.has("names") || p.has("poolConfig")) && !ui.poolDraft && !ui.capture) renderPage();
          else {
            if (p.has("grid") && !poolDraftStale()) refreshPoolPick({ list: false });
            if (p.has("poolConfig") || p.has("poolStatus") || p.has("grid") || p.has("settings") || p.has("sel")) renderPoolSummon();
          }
        }
        else if (ui.page === "fun" && p.has("fun")) renderPage();
        if (dlg?.kind === "update" && p.has("update")) setDialog(updateHTML());
        if (dlg?.kind === "beta" && p.has("update")) renderBetaDialog(ui.manualBeta);
        if (dlg?.kind === "uninstall" && uninstallView && p.has("update")) setDialog(uninstallHTML(uninstallView));
        break;
      }
    }
    if (ui.demoOpen) renderDemo();
  });

  // A codex bust that fails to load leaves the name's first character in its place.
  document.addEventListener("error", e => {
    const img = e.target;
    if (!img?.classList?.contains("avatar-art")) return;
    img.closest(".avatar")?.classList.remove("has-art");
    img.remove();
  }, true);

  // ---------- Boot ----------
  if (!RT.demo) $("#demo-fab")?.remove();
  ui.prevGame = S.game;
  if (RT.appearance) { document.getElementById("overlay-quick").hidden=false; changeSkin("load"); }
  renderAll();
  scheduleSync();
  showLanguageNotice();
  queueHotfixNotice();
  document.addEventListener("visibilitychange", () => { if (!document.hidden && ui.hotfixNoticePending) showHotfixNotice(); });
  scheduleAutoUpdate();
})();
