// test-web.js - the automatic "is Claude closed?" check of the transfer card (app/web/app.js).
// Run by tests\test-web.ps1 with Node.js. No browser, no server, no network: the real app.js runs in
// an empty page made of plain objects, and the calls to the server are answered by this file.
'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');

let pass = 0, fail = 0;
function check(cond, what) {
  if (cond) { pass++; console.log('  PASS  ' + what); }
  else { fail++; console.log('  FAIL  ' + what); }
}
const flush = () => new Promise((resolve) => setImmediate(resolve));

// ---------- a page made of plain objects ----------
function makePage() {
  const EL = {};            // selector -> element (what document.querySelector finds)
  const timers = [];        // setInterval callbacks that are still active
  const calls = [];         // { method, path, resolve }
  const page = { EL, timers, calls, renders: [] };
  const doc = {
    hidden: false, activeElement: null, title: '', documentElement: {},
    querySelector(sel) { return EL[sel] || null; },
    querySelectorAll(sel) { return sel === '#xferCard .xfer-out' && EL['#xferOut-0'] ? [EL['#xferOut-0']] : []; },
    addEventListener() { },
    createElement() { const e = { textContent: '' }; Object.defineProperty(e, 'innerHTML', { set(v) { this.textContent = v; } }); return e; }
  };
  const ctx = {
    document: doc, location: { hash: '#sessions' }, console, Promise, Date, Intl, JSON, Math,
    localStorage: { getItem() { return null; }, setItem() { }, removeItem() { } },
    setTimeout() { return 0; }, clearTimeout() { },
    setInterval(fn) { const id = { fn }; timers.push(id); return id; },
    clearInterval(id) { const i = timers.indexOf(id); if (i >= 0) timers.splice(i, 1); }
  };
  ctx.window = ctx;
  vm.createContext(ctx);
  const src = fs.readFileSync(path.join(__dirname, '..', 'app', 'web', 'app.js'), 'utf8');
  vm.runInContext(src, ctx, { filename: 'app.js' });

  // The server: every call waits until the test answers it (like a server that is busy).
  ctx.api = function (method, p) {
    return new Promise((resolve) => { calls.push({ method, path: p, resolve }); });
  };
  // Drawing the card: a new, empty place for the plan (as innerHTML does), then the real restoreKept and xferWatch.
  ctx.renderTransfer = function () {
    EL['#xferOut-0'] = { id: 'xferOut-0', innerHTML: '', querySelectorAll() { return []; } };
    ctx.restoreKept();
    page.renders.push(EL['#xferOut-0'].innerHTML);
    ctx.xferWatch();
  };
  // The pages are "already drawn": showTab only switches.
  ctx.loaded = { status: true, sessions: true, presence: true, move: true, guide: true };
  page.ctx = ctx;
  page.tick = () => timers.slice().forEach((t) => t.fn());
  page.pending = (p) => calls.filter((c) => c.path === p && !c.done);
  page.answer = (p, value) => { const c = page.pending(p)[0]; c.done = true; c.resolve(value); return flush(); };
  page.count = (p) => calls.filter((c) => c.path === p).length;
  // The state in which the card shows "Claude is open" with a plan under the first conversation.
  page.showRunningBox = () => {
    ctx.XFER = { claudeRunning: true, packages: [] };
    EL['#xferCard'] = {};
    EL['#xferCheck'] = {};
    EL['#xferOut-0'] = { id: 'xferOut-0', innerHTML: 'PLAN', querySelectorAll() { return []; } };
  };
  return page;
}

(async function () {
  // ---------- 1. the check runs only on the Sessions page ----------
  let pg = makePage(), c = pg.ctx;
  pg.showRunningBox();
  c.xferWatch();
  check(pg.timers.length === 1, '1 Sessions page with the "Claude is open" box: the timer runs');
  pg.tick();
  check(pg.count('/api/claude-running') === 1, '1 a tick asks the server once');
  await pg.answer('/api/claude-running', { ok: true, claudeRunning: true });
  check(pg.timers.length === 1 && pg.count('/api/transfer') === 0, '1 Claude still open: the timer goes on, the card is not drawn again');

  c.location.hash = '#status';
  c.showTab('status');
  check(pg.timers.length === 0, '1 the person goes to the Status page: the timer stops (the box is still in the document)');
  c.xferWatchTick();
  check(pg.count('/api/claude-running') === 1, '1 on another page no question goes to the server');
  for (const tab of ['presence', 'move', 'guide']) {
    c.location.hash = '#' + tab;
    c.showTab(tab);
    c.xferWatch();
    check(pg.timers.length === 0, '1 no timer on the page ' + tab);
  }
  c.location.hash = '#sessions';
  c.showTab('sessions');
  check(pg.timers.length === 1, '1 back on the Sessions page: the timer starts again');

  c.SynWizard = { isOpen: () => true };
  pg.tick();
  check(pg.timers.length === 0 && pg.count('/api/claude-running') === 1, '1 the setup is open: the timer stops, no question');
  c.SynWizard = { isOpen: () => false };
  c.xferWatch();
  check(pg.timers.length === 1, '1 the setup is closed: the timer starts again');

  c.document.hidden = true;
  pg.tick();
  check(pg.timers.length === 0 && pg.count('/api/claude-running') === 1, '1 the browser tab is hidden: the timer stops');
  c.document.hidden = false;
  c.xferWatch();
  check(pg.timers.length === 1, '1 the browser tab is visible again: the timer starts');

  // One hour on another page: before, 900 questions went to the server.
  c.location.hash = '#presence';
  c.showTab('presence');
  for (let i = 0; i < 900; i++) { pg.tick(); c.xferWatchTick(); }
  check(pg.count('/api/claude-running') === 1, '1 one hour (900 ticks) on another page: no question at all');

  // ---------- 2. one question at a time ----------
  pg = makePage(); c = pg.ctx;
  pg.showRunningBox();
  c.xferWatch();
  pg.tick(); pg.tick(); pg.tick();
  check(pg.count('/api/claude-running') === 1, '2 the server is busy for 3 ticks: one question waits, not three');
  await pg.answer('/api/claude-running', { ok: true, claudeRunning: false });
  check(pg.count('/api/transfer') === 1 && pg.timers.length === 0, '2 "Claude is closed": the card is asked for once, the timer stops');
  await pg.answer('/api/transfer', { ok: true, claudeRunning: false, packages: [] });
  check(pg.renders.length === 1 && pg.renders[0] === 'PLAN', '2 the card is drawn once and the plan under the conversation is kept');
  check(c.xferPolling === false, '2 after the answer the next question is allowed again');
  // A failed answer (server stopped) must not block the next question for ever.
  pg = makePage(); c = pg.ctx;
  pg.showRunningBox();
  c.xferWatch();
  pg.tick();
  await pg.answer('/api/claude-running', { ok: false, error: 'no server' });
  pg.tick();
  check(pg.count('/api/claude-running') === 2, '2 after a failed answer the next tick asks again');

  // ---------- 3. two requests for the card on their way: only the newest answer draws it ----------
  pg = makePage(); c = pg.ctx;
  pg.showRunningBox();
  c.xferWatch();
  pg.tick();                         // the automatic question is on its way
  c.loadTransfer();                  // the person clicks "Check again" at the same moment
  await pg.answer('/api/claude-running', { ok: true, claudeRunning: false });   // keeps the plan, asks for the card again
  check(pg.count('/api/transfer') === 2, '3 two requests for the card are on their way');
  await pg.answer('/api/transfer', { ok: true, claudeRunning: false, packages: [] });
  check(pg.renders.length === 0, '3 the older answer does not draw the card');
  await pg.answer('/api/transfer', { ok: true, claudeRunning: false, packages: [] });
  check(pg.renders.length === 1 && pg.renders[0] === 'PLAN', '3 the newest answer draws it once: the plan is still there');

  // ---------- 4. the card asks for a folder first (team, or no shared folder); "continued on both" ----------
  for (const lang of ['en', 'el']) {
    const EL4 = {};
    const doc4 = {
      hidden: false, activeElement: null, title: '', documentElement: {},
      querySelector(sel) { return EL4[sel] || null; }, querySelectorAll() { return []; }, addEventListener() { },
      createElement() { const e = { textContent: '' }; Object.defineProperty(e, 'innerHTML', { set(v) { this.textContent = String(v).replace(/<[^>]*>/g, ''); } }); return e; }
    };
    const c4 = {
      document: doc4, location: { hash: '#sessions' }, console, Promise, Date, Intl, JSON, Math,
      localStorage: { getItem() { return null; }, setItem() { }, removeItem() { } },
      setTimeout() { return 0; }, clearTimeout() { }, setInterval() { return 0; }, clearInterval() { }
    };
    c4.window = c4;
    vm.createContext(c4);
    vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'app', 'web', 'app.js'), 'utf8'), c4, { filename: 'app.js' });
    c4.EN = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'locales', 'en.json'), 'utf8'));
    c4.STR = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'locales', lang + '.json'), 'utf8'));
    vm.runInContext('LANG = "' + lang + '"; EN = this.EN; STR = this.STR;', c4);
    for (const why of ['transfer.err.teamFolder', 'transfer.err.localFolder']) {
      EL4['#xferCard'] = { innerHTML: '' };
      c4.XFER = { ok: true, dir: 'X:\\Team\\_synedria-transfer', dirExists: true, dirProblem: why, packages: [], imports: [] };
      c4.renderTransfer();
      const h = EL4['#xferCard'].innerHTML;
      const first = c4.STR[why].split('{dir}')[0].substring(0, 30);
      check(h.indexOf(first) > 0 && h.indexOf('_synedria-transfer') > 0 && /<details class="more" open>/.test(h) && h.indexOf(why) < 0,
        '4 ' + lang + ' ' + why + ': the card says why and opens the folder field');
      check(/id="xferDir"[^>]*value=""/.test(h), '4 ' + lang + ' ' + why + ': the field is empty, one click cannot save the folder with the problem');
    }
    EL4['#xferCard'] = { innerHTML: '' };
    c4.XFER = { ok: true, dir: 'P:\\x', dirExists: true, dirProblem: '', packages: [], imports: [] };
    c4.renderTransfer();
    check(EL4['#xferCard'].innerHTML.indexOf('note amber') < 0 && !/<details class="more" open>/.test(EL4['#xferCard'].innerHTML), '4 ' + lang + ' a chosen shared folder: no note, the folder field stays closed');
    // G: config.json cannot be read: the banner names the file and the copy.
    const span = { innerHTML: '' };
    EL4['#cfgBroken'] = { hidden: true, querySelector() { return span; } };
    c4.CFG_BROKEN = { configBroken: true, configPath: 'C:\\Users\\a\\AppData\\Local\\Synedria\\config.json', configBackup: 'C:\\x\\backups\\config-broken-0123.json' };
    c4.showConfigBroken();
    check(EL4['#cfgBroken'].hidden === false && span.innerHTML.indexOf('config-broken-0123.json') > 0 && span.innerHTML.indexOf('config.json') > 0 && span.innerHTML.indexOf('{path}') < 0,
      '4 ' + lang + ' broken config.json: the banner names the file and its copy');
    c4.CFG_BROKEN = { configBroken: true, configPath: 'C:\\x\\config.json', configBackup: '' };
    c4.showConfigBroken();
    check(span.innerHTML === c4.t('config.err.brokenNoCopy', { path: 'C:\\x\\config.json' }) && span.innerHTML.indexOf('config.json') > 0, '4 ' + lang + ' broken config.json and no copy made: the banner does not claim a copy');
    c4.CFG_BROKEN = null;
    c4.showConfigBroken();
    check(EL4['#cfgBroken'].hidden === true, '4 ' + lang + ' good config.json: no banner');
    check(/id="xferDir"[^>]*value="P:\\x"/.test(EL4['#xferCard'].innerHTML), '4 ' + lang + ' a chosen folder stays in the field');
    check(c4.xferPlanHtml({ ok: true, bypass: true, desktop: {} }).indexOf(c4.STR['transfer.plan.bypass']) > 0 && c4.xferPlanHtml({ ok: true, desktop: {} }).indexOf(c4.STR['transfer.plan.bypass']) < 0, '4 ' + lang + ' plan: a conversation in which Claude did not ask for permission has a warning');
    // A lost answer of an import from the transfer folder.
    EL4['#xferOut-0'] = { innerHTML: '' };
    const asked = [];
    c4.api = (m, p) => { asked.push(p); return new Promise(() => { }); };
    c4.xferShow(0, { ok: false, lost: true, error: 'x' }, false);
    check(EL4['#xferOut-0'].innerHTML.indexOf(c4.esc(c4.STR['transfer.lost'])) < 0 && asked.length === 0 && EL4['#xferOut-0'].innerHTML.length > 0, '4 ' + lang + ' no answer to a look at the plan: not "the work goes on"');
    c4.xferShow(0, { ok: false, lost: true, error: 'x' }, true);
    check(EL4['#xferOut-0'].innerHTML.indexOf(c4.esc(c4.STR['transfer.lost'])) > 0 && asked.indexOf('/api/claude-running') === 0, '4 ' + lang + ' no answer: the work goes on, the page waits for the lists');
    const plan = c4.xferPlanHtml({ ok: true, pathMode: 'same', targetCwd: 'C:\\x', projectPath: 'C:\\p', desktop: { mode: 'record', sameAccount: true }, title: 't', add: 0, same: 4, replace: 0, conflict: 2, both: 1 });
    check(plan.indexOf(c4.STR['transfer.plan.both'].substring(3, 30)) > 0 && plan.indexOf('note warn') >= 0, '4 ' + lang + ' plan: "continued on both computers" is said before the import');
  }

  console.log('');
  console.log('Passed: ' + pass + '  Failed: ' + fail);
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.log('  FAIL  the test itself stopped: ' + (e && e.stack || e)); process.exit(1); });
