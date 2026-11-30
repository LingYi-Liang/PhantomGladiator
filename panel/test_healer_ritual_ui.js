const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const i18n = require('./test_i18n_runtime')();
const source = fs.readFileSync(__dirname + '/prototype/app.js', 'utf8');
const start = source.indexOf('  const UNIT_RULE_OF =');
const end = source.indexOf('  function cardHTML(', start);
assert(start >= 0 && end > start);
const unit = { id: 'BP_Monster_Maddoctor_Elite' };
const commands = [];
let online = true;
const c = {
  S: { unitRulesSupported: true, entourageSupported: true, unitRules: {} },
  ui: { busy: new Set(), selectedId: unit.id },
  RT: { online: () => online },
  t: (key, params) => i18n.t(key, params), esc: String,
  run: (action, options) => commands.push({ action, ...options }), renderGrid() {}
};
vm.createContext(c);
vm.runInContext(source.slice(start, end), c);
(async () => {
  assert.equal(c.unitRuleHTML(unit), '', 'older game scripts have no story ritual');
  assert(c.unitRuleHTML({ id: 'BP_Monster_XiaoXue' }).includes('data-rule="entourage"'));
  c.S.doctorRitualSupported = true;
  for (const lang of ['zh', 'en']) {
    i18n.set(lang);
    c.S.unitRules = {};
    const single = c.unitRuleHTML(unit);
    assert(single.includes('aria-checked="false"') && single.includes(i18n.t('unitRule.doctor.off')));
    assert(single.includes(lang === 'zh' ? '六名祭品' : 'six offerings'));
    await c.toggleUnitRule(unit.id, 'entourage');
    const command = commands.at(-1);
    assert.equal(command.action, 'set_unit_rule');
    assert.deepEqual({ ...command.payload }, { unit: unit.id, rule: 'entourage', value: 'on' });
    assert.equal(command.ok(), i18n.t('unitRule.doctor.on'));
    assert.equal(c.unitRuleHTML(unit), single, 'the card waits for the saved value');
    c.S.unitRules[unit.id] = { entourage: 'on' };
    const active = c.unitRuleHTML(unit);
    assert(active.includes('aria-checked="true"') && active.includes(i18n.t('unitRule.doctor.on')));
    await c.toggleUnitRule(unit.id, 'entourage');
    assert.equal(commands.at(-1).payload.value, 'off');
  }
  online = true;
  c.S.unitRules = {};
  for (const [id, preset, changed] of [
    ['BP_Monster_GuiChai_Red', 'on', 'off'],
    ['BP_Monster_HuoTongRen_Fist', 'off', 'on']
  ]) {
    const card = { id };
    c.S.fireCopperSupported = false;
    assert(!c.unitRuleHTML(card).includes('data-rule="entourage"'));
    c.S.fireCopperSupported = true;
    for (const lang of ['zh', 'en']) {
      i18n.set(lang);
      assert(c.unitRuleHTML(card).includes('data-rule="entourage"'));
      assert(c.unitRuleHTML(card).includes('aria-checked="' + (preset === 'on') + '"'));
      const label = id === 'BP_Monster_GuiChai_Red' ? 'unitRule.fire.' : 'unitRule.copper.';
      assert(c.unitRuleHTML(card).includes(i18n.t(label + preset)));
      await c.toggleUnitRule(id, 'entourage');
      assert.equal(commands.at(-1).payload.value, changed);
    }
  }
  online = false;
  assert(c.unitRuleHTML(unit).includes('disabled'), 'offline preview cannot send a command');
  console.log('PASS healer story card, mixed-version capabilities, bilingual labels and saved command receipts');
})().catch(error => { console.error(error); process.exitCode = 1; });
