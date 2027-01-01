// test-file-web.js - "Save to a file" and "Open a file" on the Sessions page (app/web/file.js).
// Run by tests\test-web.ps1 with Node.js. No browser, no server, no network: the real app.js and file.js run
// in a page made of plain objects, and this file answers the calls to the server.
'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');

let pass = 0, fail = 0;
function check(cond, what) {
  if (cond) { pass++; console.log('  PASS  ' + what); }
  else { fail++; console.log('  FAIL  ' + what); }
}
const flush = async () => { for (let i = 0; i < 8; i++) await new Promise((r) => setImmediate(r)); };
const root = path.join(__dirname, '..');
const read = (...p) => fs.readFileSync(path.join(root, ...p), 'utf8');
const APP = read('app', 'web', 'app.js'), FILE = read('app', 'web', 'file.js'), READABLE = read('app', 'web', 'readable.js');
const TEXT = { en: JSON.parse(read('locales', 'en.json')), el: JSON.parse(read('locales', 'el.json')) };
const EVIL = '<img src=x onerror=alert(1)>';

function makePage(lang, stored) {
  const EL = {}, timers = [], calls = [], on = {}, session = Object.assign({}, stored);
  const page = { EL, calls, on, session, asked: [], say: true, toasts: [], lists: {} };
  function el(extra) {
    const cls = {};
    return Object.assign({
      innerHTML: '', textContent: '', hidden: false, disabled: false, listeners: {},
      classList: { toggle(c, v) { cls[c] = !!v; }, contains(c) { return !!cls[c]; }, add(c) { cls[c] = true; }, remove(c) { cls[c] = false; } },
      addEventListener(n, f) { this.listeners[n] = f; }, querySelector() { return null; }, appendChild() { }, scrollIntoView() { }
    }, extra);
  }
  page.el = el;
  const doc = {
    hidden: false, activeElement: null, title: '', documentElement: el(),
    querySelector(s) { return EL[s] || null; },
    querySelectorAll(s) { return page.lists[s] || []; },
    getElementById() { return null; },
    addEventListener(n, f) { (on[n] = on[n] || []).push(f); },
    createElement() { const e = el(); Object.defineProperty(e, 'innerHTML', { set(v) { this.textContent = String(v).replace(/<[^>]*>/g, '').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&'); } }); return e; }
  };
  const ctx = {
    document: doc, location: { hash: '#sessions' }, console, Promise, Date, Intl, JSON, Math, Object, Array,
    localStorage: { getItem() { return null; }, setItem() { }, removeItem() { } },
    sessionStorage: { getItem(k) { return session[k] || null; }, setItem(k, v) { session[k] = v; }, removeItem(k) { delete session[k]; } },
    setTimeout() { return 0; }, clearTimeout() { },
    setInterval(fn) { const id = { fn }; timers.push(id); return id; },
    clearInterval(id) { const i = timers.indexOf(id); if (i >= 0) timers.splice(i, 1); }
  };
  ctx.window = ctx;
  vm.createContext(ctx);
  vm.runInContext(APP, ctx, { filename: 'app.js' });
  vm.runInContext(FILE, ctx, { filename: 'file.js' });
  vm.runInContext(READABLE, ctx, { filename: 'readable.js' });
  ctx.EN = TEXT.en; ctx.STR = TEXT[lang];
  vm.runInContext('LANG = "' + lang + '"; EN = this.EN; STR = this.STR;', ctx);
  ctx.api = (method, p, body) => new Promise((resolve) => { calls.push({ method, path: p, body: body && JSON.parse(JSON.stringify(body)), resolve }); });
  ctx.fetch = (p, opt) => new Promise((resolve, reject) => { calls.push({ method: opt.method, path: p, opt, resolve: (v) => resolve({ json: () => Promise.resolve(v) }), reject }); });
  ctx.confirmDialog = (text, ok) => { page.asked.push({ text, ok }); return Promise.resolve(page.say); };
  ctx.toast = (m) => { page.toasts.push(m); };
  ctx.scrollToId = () => { };
  ctx.workingToast = () => () => { };
  for (const s of ['#fileCard', '#fileMsg', '#filePlan', '#fileOpenBtn', '#fileInput', '#pickBar', '#fileCount', '#fileImport', '#sessList', '#xferCard']) EL[s] = el();
  page.ctx = ctx;
  page.timers = timers;
  page.of = (p) => calls.filter((c) => c.path === p);
  page.answer = async (p, v) => { const c = page.of(p).filter((x) => !x.done)[0]; if (!c) throw new Error('no call to ' + p); c.done = true; c.resolve(v); await flush(); };
  // The check for keys and passwords that comes before the question.
  page.checked = (v) => page.answer('/api/file/check', Object.assign({ ok: true, found: [], complete: true }, v));
  page.plan = () => EL['#filePlan'].innerHTML;
  page.msg = () => EL['#fileMsg'].innerHTML;
  // A click or a change inside the card. attrs: what the element has.
  page.node = (attrs, more) => Object.assign({ getAttribute: (k) => (k in attrs ? attrs[k] : null), hasAttribute: (k) => k in attrs, classList: { toggle() { } }, closest() { return this; } }, more);
  page.click = async (attrs, more) => { ctx.fileClick({ target: page.node(attrs, more) }); await flush(); };
  page.change = async (attrs, more) => { ctx.fileChange({ target: page.node(attrs, more) }); await flush(); };
  return page;
}

function conv(n, state, more) {
  return Object.assign({
    n, state, ok: true, title: 'talk ' + n, cwd: 'C:\\dev\\p' + n, targetCwd: 'C:\\dev\\p' + n, projectPath: 'C:\\h\\p' + n, pathMode: 'same', fromComputer: 'LAPTOP',
    createdAt: '2026-12-23T10:00:00Z', lastActivityAt: '2026-12-22T10:00:00Z', totalBytes: 2000000, files: 3, add: 1, same: 0, replace: 0, conflict: 0, both: 0,
    desktop: { mode: 'record', sameAccount: true }, candidates: [], message: null
  }, more);
}
const ALL = () => [
  conv(1, 'new', { title: EVIL }), conv(2, 'more', { add: 0, replace: 2 }), conv(3, 'same', { add: 0, same: 2 }), conv(4, 'here', { conflict: 1 }), conv(5, 'both', { conflict: 2, both: 1 }),
  conv(6, 'choose', { cwd: 'Q:\\gone\\x', pathMode: 'choose', candidates: ['C:\\dev\\x'] }), conv(7, 'choose', { cwd: 'Q:\\gone\\x', pathMode: 'choose' }),
  conv(8, 'blocked', { ok: false, message: { key: 'transfer.err.manyAccounts' } }),
  conv(9, 'new', { bypass: true, worktreeState: true, pathMode: 'changed', cwd: 'Q:\\old', targetCwd: 'D:\\new', archived: true, desktop: { mode: 'record', sameAccount: false, tombstone: true } }),
  conv(10, 'list', { add: 0, same: 3, replace: 1 })
];
const answer = (list, more) => Object.assign({ ok: true, id: 'a'.repeat(32), claudeRunning: false, root: 'C:\\dev', folders: ['C:\\dev\\x', 'C:\\dev\\y'], conversations: list }, more);
async function opened(lang, list, more) {
  const pg = makePage(lang);
  pg.ctx.fileOpen({ name: 'talks.zip', size: 10 });
  await pg.answer('/api/file/open', answer(list, more));
  return pg;
}

(async function () {
  // ---------- 0. the files of the page ----------
  const html = read('app', 'web', 'index.html');
  check(html.indexOf('/app.js') > 0 && html.indexOf('/file.js') > html.indexOf('/app.js'), '0 index.html loads file.js after app.js');
  const keys = Array.from(new Set(((FILE + READABLE).match(/'(?:file|transfer|sessions|move|app|presence)\.[A-Za-z0-9.]+'/g) || []).map((k) => k.slice(1, -1)))).filter((k) => !/\.$/.test(k));
  const ps = ['sessionfile.ps1', 'transfer.ps1', 'readable.ps1', 'secrets.ps1'].map((f) => read('app', 'lib', f)).join('\n');
  const keysPs = Array.from(new Set((ps.match(/'(?:file|transfer)\.[A-Za-z0-9.]*[A-Za-z0-9]'/g) || []).map((k) => k.slice(1, -1))));
  for (const lang of ['en', 'el']) {
    const none = keys.concat(keysPs).filter((k) => !(k in TEXT[lang]));
    check(keys.length > 40 && none.length === 0, '0 ' + lang + ': every text of file.js and of the server part exists (' + none.join(', ') + ')');
  }
  check(!/ title="/.test(FILE + READABLE), '0 file.js uses no title= of the browser');
  check(!/pill/.test(FILE), '0 file.js uses no pill');

  // ---------- 1. every state, both languages ----------
  for (const lang of ['en', 'el']) {
    const pg = await opened(lang, ALL());
    const h = pg.plan();
    check(h.length > 500, '1 ' + lang + ' the plan is drawn');
    const raw = (h + pg.ctx.fileCardHtml()).match(/\b(file|transfer|sessions|move|app)\.[a-zA-Z]+[a-zA-Z.]*/g) || [];
    check(raw.length === 0, '1 ' + lang + ' no raw text key (' + raw.join(', ') + ')');
    check(h.indexOf('<img') < 0 && h.indexOf('&lt;img') > 0, '1 ' + lang + ' a title from the file is escaped');
    check(!/\{\w+\}/.test(h), '1 ' + lang + ' every {place} is filled');
    for (const s of ['new', 'more', 'same', 'list', 'here', 'both', 'choose', 'blocked']) check(h.indexOf(pg.ctx.esc(TEXT[lang]['file.state.' + s])) > 0, '1 ' + lang + ' state ' + s + ' is named');
    const boxes = h.match(/<input type="checkbox" data-fsel[^>]*>/g);
    check(boxes.length === 10 && boxes.map((b) => (/ disabled/.test(b) ? 'x' : (/ checked/.test(b) ? '1' : '0'))).join('') === '11x00xxx10', '1 ' + lang + ' chosen at the start: only new and continued there; a question, or only another line in the list, is not chosen; the rest is locked');
    check(h.indexOf(pg.ctx.t('transfer.plan.otherAccount')) > 0 && h.indexOf(pg.ctx.t('transfer.plan.tombstone')) > 0 && h.indexOf(pg.ctx.t('transfer.plan.archived')) > 0, '1 ' + lang + ' the notes of the transfer card are there');
    check(h.indexOf(pg.ctx.t('transfer.plan.defaults')) > 0, '1 ' + lang + ' the plan says that settings do not come and that permissions are the default ones');
    check(h.split(TEXT[lang]['transfer.plan.bypass']).length === 2 && h.split(pg.ctx.t('transfer.plan.worktree')).length === 2, '1 ' + lang + ' a conversation without permission questions, or in a worktree, has its warning outside the closed details');
    check(pg.of('/api/file/import').length === 0, '1 ' + lang + ' looking at the plan imports nothing');
  }

  // ---------- 2. open ----------
  let pg = makePage('en'), c = pg.ctx;
  const theFile = { name: 'a.zip', size: 300 * 1048576 };
  c.fileOpen(theFile);
  let call = pg.of('/api/file/open')[0];
  check(call.method === 'POST' && call.opt.body === theFile && call.opt.headers['X-Synedria'] === '1' && call.opt.headers['Content-Type'] === 'application/octet-stream', '2 the file goes to the server as it is, not read into the page');
  c.fileOpen({ name: 'b.zip', size: 5 });
  check(pg.of('/api/file/open').length === 1, '2 a second file while the first is read: ignored');
  await pg.answer('/api/file/open', { ok: false, message: { key: 'file.err.newer' } });
  check(pg.msg().indexOf(TEXT.en['file.err.newer']) > 0 && c.OFILE === null && c.fileBusy === false, '2 a file of a newer Synedria: a clear text, nothing is open');
  c.fileOpen({ name: 'c.zip', size: 0 });
  c.fileOpen({ name: 'd.zip', size: 5 * 1024 * 1048576 });
  check(pg.of('/api/file/open').length === 1 && pg.msg().indexOf('4 GB') > 0, '2 an empty file and a file over 4 GB are refused before the upload');
  c.fileOpen({ name: 'e.zip', size: 5 });
  call = pg.of('/api/file/open')[1]; call.done = true; call.reject(new Error('gone')); await flush();
  check(pg.msg().indexOf(TEXT.en['file.err.upload']) > 0 && c.fileBusy === false, '2 the upload breaks: a clear text, the next try works');

  // ---------- 3. import: nothing before the button, and a question only where it is needed ----------
  pg = await opened('en', ALL()); c = pg.ctx;
  check(pg.session['synedria.file'] === 'a'.repeat(32), '3 the page remembers the open file');
  await pg.click({}, { id: 'fileImport' });
  call = pg.of('/api/file/import')[0];
  check(pg.asked.length === 0 && call.body.items.map((x) => x.n).join() === '1,2,9' && call.body.items.every((x) => x.force === false), '3 no conflict chosen: no question, force is never sent');
  await pg.answer('/api/file/import', { ok: true, applied: true, manifest: '20261223-101010-123-transfer-import.json', inDesktop: 1, archived: 1, deleted: 1, terminalOnly: 1, message: { key: 'file.imported', vars: { n: 3 } } });
  check(pg.plan() === '' && c.OFILE === null && !pg.session['synedria.file'] && pg.msg().indexOf('data-fundo="20261223-101010-123-transfer-import.json"') > 0 && ['file.terminalOnly', 'file.inArchive', 'file.inDeleted', 'file.inList'].every((k) => pg.msg().indexOf(c.esc(c.t(k, { n: 1 }))) > 0), '3 after the import: the result, where each one is, one undo button, the plan is gone');
  check(pg.of('/api/transfer').length === 1 && pg.of('/api/sessions?refresh=1').length === 1, '3 after the import: the lists are read again');
  await pg.click({ 'data-fundo': 'x-transfer-import.json' });
  check(pg.of('/api/transfer/undo')[0].body.check === true && pg.asked.length === 0, '3 undo: first the server counts what changed since');
  await pg.answer('/api/transfer/undo', { ok: true, changed: 2 });
  check(pg.asked[0].text.indexOf(c.tt('transfer.undoChanged', { n: 2 })) > 0, '3 undo: the question says that 2 conversations continued here');
  await pg.answer('/api/transfer/undo', { ok: true, message: { key: 'transfer.undone', vars: { n: 6 } } });
  check(pg.asked.length === 1 && pg.of('/api/transfer/undo')[1].body.manifest === 'x-transfer-import.json' && !pg.of('/api/transfer/undo')[1].body.check && pg.msg().indexOf('data-fundo') < 0, '3 undo: one question, then the undo, the button goes away');

  pg = await opened('el', ALL()); c = pg.ctx;
  await pg.click({}, { id: 'fileImport' });
  await pg.answer('/api/file/import', { ok: true, applied: true, manifest: 'm', inDesktop: 1, stopped: [{ title: EVIL, key: 'file.stop.claude' }, { title: 'x', key: 'file.stop.changed' }], message: { key: 'file.imported', vars: { n: 1 } } });
  check(pg.msg().indexOf(TEXT.el['file.stopped']) > 0 && pg.msg().indexOf(TEXT.el['file.stop.claude']) > 0 && pg.msg().indexOf(TEXT.el['file.stop.changed']) > 0 && pg.msg().indexOf('<img') < 0, '3 what stayed out during the import is named, with the reason');

  pg = await opened('el', ALL()); c = pg.ctx;
  await pg.change({ 'data-fsel': '5' }, { checked: true });
  check(pg.EL['#fileCount'].textContent === c.tt('file.chosen', { n: 4, all: 10 }), '3 the number of chosen conversations follows the boxes');
  pg.say = false;
  await pg.click({}, { id: 'fileImport' });
  check(pg.asked.length === 1 && pg.asked[0].text.indexOf('talk 5') > 0 && pg.asked[0].text.indexOf('talk 2') < 0 && pg.of('/api/file/import').length === 0, '3 continued on both: the question names it; the answer "cancel" sends nothing');
  pg.say = true;
  await pg.click({}, { id: 'fileImport' });
  check(pg.of('/api/file/import')[0].body.items.map((x) => x.n + ':' + x.force).join() === '1:false,2:false,5:true,9:false', '3 the answer "replace": force only for that conversation');
  await pg.answer('/api/file/import', { ok: false, applied: false, needsConfirm: true, message: { key: 'file.err.needsConfirm', vars: { n: 1 } } });
  check(pg.of('/api/file/plan').length === 1 && pg.msg().length > 0, '3 something changed on the disk since the plan: the page says so and asks for the plan again');
  const later = ALL(); later[1].state = 'both';
  await pg.answer('/api/file/plan', answer(later));
  check(!c.OFILE.sel[2] && c.OFILE.sel[5] && c.OFILE.sel[1], '3 a conversation that became a question is not chosen any more; the other choices stay');
  await pg.click({}, { id: 'fileImport' });
  await pg.answer('/api/file/import', { ok: false, applied: false, gone: true, message: { key: 'file.err.gone' } });
  check(c.OFILE === null && pg.plan() === '' && pg.msg().indexOf(TEXT.el['file.err.gone']) > 0, '3 the server closed the file: the page says "open it again"');

  // No answer of the server (Firefox stops after 5 minutes): never "nothing changed", the lists tell what happened.
  for (const lang of ['en', 'el']) {
    pg = await opened(lang, ALL()); c = pg.ctx;
    await pg.click({}, { id: 'fileImport' });
    await pg.answer('/api/file/import', { ok: false, lost: true, error: 'x' });
    check(pg.msg().indexOf(c.esc(TEXT[lang]['transfer.lost'])) > 0 && pg.plan() === '' && pg.of('/api/file/plan').length === 0 && pg.session['synedria.file'], '3 ' + lang + ' no answer: the page says that the work goes on, the old plan is gone');
    await pg.answer('/api/claude-running', { ok: true, claudeRunning: false });
    await pg.answer('/api/sessions?refresh=1', { ok: false, error: 'x' });
    await pg.answer('/api/transfer', { ok: true, dir: 'P:\\x', dirExists: true, dirProblem: '', packages: [], imports: [{ manifest: 'm', at: '2026-12-23T10:00:00Z', title: 'first', fromComputer: 'L', files: 9, conversations: 4 }] });
    check(/<details class="more" open><summary>[^]*?data-xundo="m"/.test(pg.EL['#xferCard'].innerHTML), '3 ' + lang + ' when Synedria answers again: the list of imports is open');
  }
  pg = await opened('en', ALL()); c = pg.ctx;
  c.xferAfterLost(1);
  await pg.answer('/api/claude-running', { ok: false, lost: true });
  check(pg.of('/api/sessions?refresh=1').length === 0, '3 still no answer: the page waits');
  c.pickSet('p', 'i', 'x', true);
  c.fileSave(c.pickList(), null, true); await flush();
  await pg.checked();
  await pg.answer('/api/file/save', { ok: false, lost: true, error: 'x' });
  check(pg.msg().indexOf(c.esc(TEXT.en['file.lostSave'])) > 0 && c.pickList().length === 1, '3 a save without an answer: look in Downloads');

  // ---------- 4. the project folder is missing ----------
  pg = await opened('en', ALL()); c = pg.ctx;
  check(/<select[^>]*data-fwhere="6"[\s\S]*?C:\\dev\\x[\s\S]*?C:\\dev\\y[\s\S]*?value="\*"/.test(pg.plan()) && (pg.plan().match(/<option value="C:\\dev\\x"/g) || []).length === 3, '4 the folders of the code folder are offered, each one once per list');
  await pg.change({ 'data-fwhere': '6' }, { value: 'C:\\dev\\x' });
  call = pg.of('/api/file/plan')[0];
  check(call.body.items.map((x) => x.n + '=' + x.targetCwd).join() === '6=C:\\dev\\x,7=C:\\dev\\x', '4 one choice is used for every conversation of that folder');
  let list = ALL();
  for (const i of [5, 6]) { list[i].state = 'new'; list[i].pathMode = 'changed'; list[i].targetCwd = 'C:\\dev\\x'; }
  await pg.answer('/api/file/plan', answer(list));
  check(c.OFILE.sel[6] && c.OFILE.sel[7] && /data-fwhere="6"/.test(pg.plan()), '4 after the choice they are chosen, and the folder can still be changed');
  await pg.click({}, { id: 'fileImport' });
  check(pg.of('/api/file/import')[0].body.items.filter((x) => x.n === 6)[0].targetCwd === 'C:\\dev\\x', '4 the import sends the chosen folder');
  pg = await opened('en', ALL()); c = pg.ctx;
  await pg.change({ 'data-fwhere': '6' }, { value: '*' });
  check(/data-fpath="6"/.test(pg.plan()) && pg.of('/api/file/plan').length === 0, '4 "another folder" opens a field for the path');
  pg.EL['#filePlan input[data-fpath="6"]'] = { value: '  D:\\other place ' };
  await pg.click({ 'data-fuse': '6' });
  check(pg.of('/api/file/plan')[0].body.items[0].targetCwd === 'D:\\other place', '4 the typed path goes to the server');
  list = ALL(); list[5].message = { key: 'file.err.badFolder' };
  await pg.answer('/api/file/plan', answer(list));
  check(pg.plan().indexOf(c.t('file.err.badFolder')) > 0 && /data-fpath="6"/.test(pg.plan()), '4 a folder that does not exist: a clear text, the field stays');

  // ---------- 5. Claude is open ----------
  pg = await opened('en', ALL(), { claudeRunning: true }); c = pg.ctx;
  check(/id="fileImport" disabled/.test(pg.plan()) && /id="fileRunning"/.test(pg.plan()), '5 Claude is open: the import button is locked and the page says why');
  pg.EL['#fileRunning'] = pg.el();
  c.xferWatch();
  check(pg.timers.length === 1, '5 the page asks every few seconds, also when no package waits in the transfer folder');
  pg.timers[0].fn();
  await pg.answer('/api/claude-running', { ok: true, claudeRunning: false });
  check(!/id="fileImport" disabled/.test(pg.plan()) && !/id="fileRunning"/.test(pg.plan()), '5 Claude is closed: the button works without a click on "Check again"');

  // ---------- 6. save ----------
  pg = makePage('en'); c = pg.ctx;
  const sess = { ok: true, rootExists: true, codeRoot: 'C:\\dev', claudePath: '', projects: [{ folder: 'C--dev-a', name: 'a', cwd: 'C:\\dev\\a', cwdExists: true, underRoot: true, sessions: 2, inDesktop: 1, sizeMB: 1, conflicts: 0, dupOf: [], items: [
    { id: 'id1', title: EVIL, first: '', lastPrompt: '', cwd: 'C:\\dev\\a', sizeKB: 5, last: '2026-12-01T00:00:00Z' }, { id: 'id2', title: 'two', first: '', lastPrompt: '', cwd: 'C:\\dev\\a', sizeKB: 5, last: '2026-12-01T00:00:00Z' }] }] };
  c.SESS = sess;
  pg.EL['#sessStats'] = pg.el(); pg.EL['#sessQ'] = { value: '' }; pg.EL['#sessArch'] = { checked: true };
  c.renderSessions();
  const rows = pg.EL['#sessList'].innerHTML;
  check((rows.match(/data-pick="/g) || []).length === 2 && (rows.match(/data-pickall="/g) || []).length === 1 && (rows.match(/data-save="C--dev-a\|id/g) || []).length === 2 && rows.indexOf('<img') < 0, '6 the list has a box and a "Save to a file" button per conversation, and one box for the project');
  const boxes = ['id1', 'id2'].map((id) => pg.node({ 'data-pick': 'C--dev-a|' + id, 'data-title': id }, { checked: false }));
  const allBox = pg.node({ 'data-pickall': 'C--dev-a' }, { checked: true });
  pg.lists['#sessList input[data-pick]'] = boxes; pg.lists['#sessList input[data-pickall]'] = [allBox];
  c.SynFile.onListChange({ target: allBox });
  check(boxes.every((b) => b.checked) && c.pickList().length === 2 && !pg.EL['#pickBar'].hidden, '6 "all of this project" chooses every conversation that is shown');
  boxes[0].checked = false;
  c.SynFile.onListChange({ target: boxes[0] });
  check(!allBox.checked && c.pickList().length === 1, '6 one box off: "all" is off too');
  boxes[0].checked = true;
  c.SynFile.onListChange({ target: boxes[0] });
  pg.say = false;
  c.SynFile.onBarClick({ target: pg.node({ 'data-fsave': '' }) }); await flush();
  await pg.checked();
  check(pg.of('/api/file/save').length === 0 && pg.asked[0].text.indexOf(TEXT.en['file.privacy']) > 0, '6 before the save: what the file holds and that it is not encrypted; "cancel" saves nothing');
  pg.say = true;
  c.SynFile.onBarClick({ target: pg.node({ 'data-fsave': '' }) }); await flush();
  await pg.checked();
  check(JSON.stringify(pg.of('/api/file/save')[0].body.sessions.map((x) => [x.project, x.id]).sort()) === '[["C--dev-a","id1"],["C--dev-a","id2"]]', '6 one call for all the chosen conversations');
  await pg.answer('/api/file/save', { ok: true, conversations: 1, failed: [{ title: EVIL, error: 'x' }], warnings: [{ key: 'file.warn.merged', vars: { n: 1 } }], message: { key: 'file.saved', vars: { n: 1, file: 'Synedria - a.zip', dir: 'C:\\Users\\d\\Downloads' } } });
  check(pg.msg().indexOf('Synedria - a.zip') > 0 && pg.msg().indexOf('data-fshow') > 0 && pg.msg().indexOf(TEXT.en['file.failed']) > 0 && pg.msg().indexOf('<img') < 0 && c.pickList().length === 0, '6 after the save: the name, the folder, what is not in the file; the choice is empty');
  await pg.click({ 'data-fshow': '' });
  check(pg.of('/api/open-folder')[0].body.which === 'saved', '6 "Show the file in its folder"');
  c.SynFile.onListClick(pg.node({ 'data-save': 'C--dev-a|id2', 'data-title': 'two' })); await flush();
  await pg.checked();
  check(pg.asked[pg.asked.length - 1].text.indexOf('"two"') > 0 && pg.of('/api/file/save')[1].body.sessions.length === 1, '6 the button of one conversation saves only that one');
  await pg.answer('/api/file/save', { ok: false, message: { key: 'file.err.save', vars: { error: 'disk' } } });
  check(pg.msg().indexOf('note warn') >= 0 && pg.msg().indexOf('data-fshow') < 0, '6 a save that failed: a warning, no "show the file"');
  c.pickSet('C--dev-a', 'gone', 'x', true); c.pickSet('C--dev-a', 'id1', 'x', true);
  c.SynFile.listDrawn(sess);
  check(c.pickList().length === 1, '6 a conversation that is not here any more leaves the choice');

  // ---------- 10. keys and passwords ----------
  for (const lang of ['en', 'el']) {
    pg = makePage(lang); c = pg.ctx; pg.say = false;
    c.fileSave([{ project: 'p', id: 'i', title: 'x' }], null, false); await flush();
    check(pg.asked.length === 0 && pg.of('/api/file/check')[0].body.sessions[0].id === 'i' && c.fileBusy === true, '10 ' + lang + ' save: first the check, no question yet');
    await pg.checked({ found: [{ kind: 'aws', n: 2 }, { kind: 'privatekey', n: 1 }, { kind: 'assignment', n: 3 }] });
    const q = pg.asked[0].text;
    check(q.indexOf('AWS (AKIA): 2') > 0 && q.indexOf(TEXT[lang]['file.secrets.kind.privatekey'] + ': 1') > 0 && q.indexOf(TEXT[lang]['file.secrets.kind.assignment'] + ': 3') > 0 && q.indexOf(TEXT[lang]['file.secrets.advice']) > 0, '10 ' + lang + ' the question has the number per kind and the advice');
    check(c.fileBusy === false && pg.of('/api/file/save').length === 0, '10 ' + lang + ' "cancel" saves nothing');
    const limits = TEXT[lang]['file.secrets.limits'];
    check(c.secretText({ ok: true, found: [], complete: true }) === '\n\n' + limits && c.secretText({ ok: true, found: [], complete: false }).indexOf(TEXT[lang]['file.secrets.partial']) > 0, '10 ' + lang + ' nothing found: only the line about known formats; not all checked: says so');
    check([q, c.secretText(null)].every((x) => x.indexOf(limits) > 0), '10 ' + lang + ' the line about known formats is always there');
    const more = c.secretText({ ok: true, complete: true, found: [{ kind: 'supabase', n: 1 }, { kind: 'bearer', n: 1 }, { kind: 'url', n: 1 }] });
    check(more.indexOf('Supabase (sb_secret_): 1') > 0 && more.indexOf('Authorization: Bearer: 1') > 0 && more.indexOf('URL (user:password@host): 1') > 0, '10 ' + lang + ' the names of the other formats');
    pg.say = true;
    c.sendSession(pg.node({ 'data-send': 'p|i', 'data-title': 'x' })); await flush();
    await pg.checked({ ok: false, lost: true });
    check(pg.asked[1].text.indexOf(TEXT[lang]['file.secrets.failed']) > 0 && pg.of('/api/transfer/export').length === 1, '10 ' + lang + ' send: a check that fails warns and does not block');
  }

  // ---------- 11. readable copy ----------
  for (const lang of ['en', 'el']) {
    pg = makePage(lang); c = pg.ctx;
    const b = c.SynReadable.button('p', { id: 'i', title: EVIL });
    check(b.indexOf('<img') < 0 && b.indexOf('data-readable="p|i"') > 0 && b.indexOf(c.esc(TEXT[lang]['file.readable.btn'])) > 0, '11 ' + lang + ' the button of a conversation');
    c.SynReadable.onClick(pg.node({ 'data-readable': 'p|i', 'data-title': 'talk' })); await flush();
    await pg.checked({ found: [{ kind: 'github', n: 1 }] });
    check(pg.asked[0].text.indexOf('talk') > 0 && pg.asked[0].text.indexOf('GitHub (ghp_, github_pat_): 1') > 0, '11 ' + lang + ' the question names the conversation and warns');
    const call = pg.of('/api/file/readable')[0];
    check(call.method === 'POST' && call.body.project === 'p' && call.body.id === 'i' && call.body.language === lang, '11 ' + lang + ' one conversation, in the language of the page');
    await pg.answer('/api/file/readable', { ok: true, message: { key: 'file.readable.saved', vars: { file: 'Synedria - talk.html', dir: 'C:\\D' } } });
    check(pg.msg().indexOf('Synedria - talk.html') > 0 && pg.msg().indexOf('data-fshow') > 0 && c.fileBusy === false, '11 ' + lang + ' after it: the name and "show the file"');
    pg.say = false;
    c.SynReadable.onClick(pg.node({ 'data-readable': 'p|i' })); await flush();
    await pg.checked();
    check(pg.of('/api/file/readable').length === 1, '11 ' + lang + ' "cancel" writes nothing');
  }

  // ---------- 7. drag a file into the page ----------
  pg = makePage('en'); c = pg.ctx;
  pg.on.DOMContentLoaded.forEach((f) => { if (f === c.fileDropInit) f(); });
  let stopped = 0;
  const drop = (types, files) => pg.on.drop.forEach((f) => f({ dataTransfer: { types, files }, preventDefault() { stopped++; } }));
  drop(['text/plain'], []);
  check(stopped === 0 && pg.of('/api/file/open').length === 0, '7 dragged text is left alone');
  drop(['Files'], [{ name: 'a.zip', size: 5 }, { name: 'b.zip', size: 5 }]);
  check(stopped === 1 && pg.toasts.length === 1 && pg.of('/api/file/open').length === 0, '7 two files: a text, nothing opens');
  drop(['Files'], [{ name: 'a.zip', size: 5 }]);
  check(stopped === 2 && pg.of('/api/file/open').length === 1, '7 one file: the browser does not leave the page, the file opens');
  await pg.answer('/api/file/open', { ok: false, error: 'x' });
  c.SynWizard = { isOpen: () => true };
  drop(['Files'], [{ name: 'a.zip', size: 5 }]);
  check(stopped === 3 && pg.of('/api/file/open').length === 1, '7 while the setup is open nothing opens');

  // ---------- 8. temporary files on the server ----------
  pg = makePage('en', { 'synedria.file': 'b'.repeat(32) });
  pg.ctx.fileMount();
  check(pg.of('/api/file/close').length === 1 && pg.of('/api/file/close')[0].body.id === 'b'.repeat(32) && !pg.session['synedria.file'], '8 the page was loaded again: the file that was open is closed on the server');
  pg = await opened('en', ALL());
  pg.ctx.fileMount();
  check(pg.of('/api/file/close').length === 0 && pg.plan().length > 500, '8 the Sessions page is drawn again: the open file stays');
  await pg.click({}, { id: 'fileCloseBtn' });
  check(pg.of('/api/file/close').length === 1 && pg.plan() === '' && pg.of('/api/file/import').length === 0, '8 "Close the file" removes it, nothing was imported');

  // ---------- 9. the transfer card ----------
  for (const lang of ['en', 'el']) {
    pg = makePage(lang); c = pg.ctx;
    const row = c.xferRow({ name: 'many.zip', valid: false, error: 'transfer.err.severalInFile', modified: '2026-12-23T10:00:00Z', sizeBytes: 5 }, 0, {});
    check(row.indexOf(TEXT[lang]['file.btnOpen']) > 0 && row.indexOf(c.t('transfer.notReady')) < 0, '9 ' + lang + ' a file with several conversations in the transfer folder: the card says how to open it');
    c.XFER = { ok: true, dir: 'P:\\x', dirExists: true, dirProblem: '', packages: [], imports: [{ interrupted: true, manifest: 'm', at: '2026-12-23T10:00:00Z', title: 'first', fromComputer: 'L', files: 9, conversations: 4 }] };
    c.renderTransfer();
    check(pg.EL['#xferCard'].innerHTML.indexOf(c.esc(TEXT[lang]['transfer.interrupted'])) > 0, '9 ' + lang + ' an import that stopped before its end says so');
    check(pg.EL['#xferCard'].innerHTML.indexOf(c.t('file.history', { n: 4 })) > 0, '9 ' + lang + ' the import of a file is one line in the history, with one undo');
  }

  console.log('');
  console.log('Passed: ' + pass + '  Failed: ' + fail);
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.log('  FAIL  the test itself stopped: ' + (e && e.stack || e)); process.exit(1); });
