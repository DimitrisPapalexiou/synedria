// test-status-web.js - parts of app/web/app.js: the card "Automatic deletion of old conversations", the versions Synedria
// was tested with, the terminal command of a conversation, and the new parts of the Guide page.
// Run: node tests/test-status-web.js (also by tests\test-web.ps1). No browser, no server, no network.
'use strict';
const { load } = require('./load-app.js');

let pass = 0, fail = 0;
function check(cond, what) {
  if (cond) { pass++; console.log('  PASS  ' + what); }
  else { fail++; console.log('  FAIL  ' + what); }
}
const flush = () => new Promise((resolve) => setImmediate(resolve));
// Every element that is new here: no title= attribute, no key or {placeholder} left on the screen.
function clean(h) { return !/\stitle=/.test(h) && !/\{\w+\}/.test(h) && !/\b(retention|compat|guide|sessions)\.[a-z]/.test(h); }
const base = { ok: true, state: 'ok', days: 30, limit: 30, projectFile: '', isSet: false, target: 3650, soonDays: 14, settingsPath: 'C:\\Users\\a<b\\.claude\\settings.json', total: 120, over: 0, soon: 0, firstAt: '', kept: 0, canRaise: true, canUndo: false };
const ret = (x) => Object.assign({}, base, x);

(async function () {
  for (const lang of ['en', 'el']) {
    const c = load(lang), S = c.STR;

    // ---------- 1. the card of the automatic deletion ----------
    let h = c.retentionHtml(ret({ over: 3, soon: 5, kept: 7, firstAt: '2027-01-06T10:00:00Z' }));
    const first = S['retention.soon'].replace('{n}', '5').replace('{date}', lang === 'el' ? '6 Ιανουαρίου 2027' : '6 January 2027');
    check(h.includes(first), '1 ' + lang + ' how many pass the limit in 14 days, and the day of the first one');
    check(h.includes(S['retention.over'].replace('{n}', '3')) && h.includes(S['retention.kept'].replace('{n}', '7')) && h.includes(S['retention.stateRisk'].replace('{n}', '8')), '1 ' + lang + ' how many are older already, how many Claude Desktop keeps');
    check(h.includes('d-wn') && h.includes('id="keepRaise"') && h.includes('3650') && !h.includes('id="keepUndo"') && clean(h), '1 ' + lang + ' one button, no undo yet, no title=, no missing text');
    check(h.includes('a&lt;b') && !h.includes('a<b'), '1 ' + lang + ' the path of settings.json is escaped');
    h = c.retentionHtml(ret({ over: 1, soon: 1, firstAt: '2027-01-06T10:00:00Z' }));
    check(h.includes(S['retention.over1'].replace('{n}', '1')) && h.includes(S['retention.soon1'].split('{date}')[0].replace('{n}', '1')), '1 ' + lang + ' one conversation: the singular text');
    h = c.retentionHtml(ret({}));
    check(h.includes(S['retention.stateOk']) && h.includes('d-ok') && h.includes('id="keepRaise"') && clean(h), '1 ' + lang + ' nothing soon: said calmly, the button is there');
    h = c.retentionHtml(ret({ days: 3650, limit: 3650, isSet: true, canRaise: false, canUndo: true }));
    check(h.includes(S['retention.project']) && !h.includes('id="keepRaise"') && h.includes('id="keepUndo"') && h.includes(S['retention.days'].replace('{n}', '3650')) && clean(h), '1 ' + lang + ' after the click: only the undo');
    h = c.retentionHtml(ret({ state: 'managed', days: 20, limit: 20, over: 2, canRaise: false }));
    check(h.includes(S['retention.managed']) && !h.includes(S['retention.project']) && !h.includes('<button') && clean(h), '1 ' + lang + ' an organization sets the limit: said, no button');
    h = c.retentionHtml(ret({ state: 'invalid', isSet: true }));
    check(h.includes(S['retention.invalid']) && !h.includes(S['retention.stateOk']) && h.includes('id="keepRaise"') && clean(h), '1 ' + lang + ' a value that is not valid: no promise, the button is there');
    h = c.retentionHtml(ret({ state: 'unreadable', canRaise: false }));
    check(h.includes(S['retention.err.unreadable']) && !h.includes('<button') && clean(h), '1 ' + lang + ' settings.json cannot be read: no button');
    h = c.retentionHtml(ret({ state: 'locked', canRaise: false }));
    check(h.includes(S['retention.err.locked']) && !h.includes(S['retention.stateOk']) && !h.includes('<button') && clean(h), '1 ' + lang + ' settings.json is locked: not "wrong format"');
    h = c.retentionHtml(ret({ days: 3650, limit: 7, isSet: true, canRaise: false, projectFile: 'C:\\dev\\a&b\\.claude\\settings.json', soon: 1, firstAt: '2027-01-06T10:00:00Z' }));
    check(h.includes('a&amp;b') && h.includes('<code>cleanupPeriodDays</code> ' + (lang === 'el' ? 'ίσο με 7' : 'to 7')) && h.includes(S['retention.days'].replace('{n}', '7')) && clean(h), '1 ' + lang + ' a project with a smaller value: the file and the value, and its limit counts');
    check(c.retentionHtml({ ok: false, error: '<x>' }).includes('lt;x') && !c.retentionHtml({ ok: false, error: '<x>' }).includes('<x>'), '1 ' + lang + ' an error of the server is escaped');

    // ---------- 2. the tested versions ----------
    const st = (cc, dk, tcc, tdk) => ({ claudeCode: { found: !!cc, version: cc }, desktop: { installed: !!dk, version: dk }, compatibility: { synedria: '0.9.3', claudeCode: tcc, claudeDesktop: tdk } });
    const newer = S['compat.newer'].replace('{v}', '0.9.3'), unknown = S['compat.unknown'].replace('{v}', '0.9.3');
    check(c.compatNote(st('2.1.355', '19.56994.1.0', '2.1.355', '19.56994.1')) === '', '2 ' + lang + ' the same versions (Windows writes four parts): no text');
    check(c.compatNote(st('2.1.300', '19.5.0.0', '2.1.355', '19.56994.1')) === '', '2 ' + lang + ' older versions than the tested ones: no text');
    check(c.compatNote(st('2.1.355', '19.56995.0.0', '2.1.355', '19.56994.1')).includes(newer) && c.compatNote(st('2.2.0', '', '2.1.355', '')).includes(newer), '2 ' + lang + ' a newer Claude: the calm text');
    h = c.compatNote(st('2.1.355', '19.56994.1.0', '', ''));
    check(h.includes(unknown) && !h.includes('warn') && clean(h), '2 ' + lang + ' no test recorded: said, not as a warning');
    check(c.compatNote(st('', '', '', '')) === '' && c.compatLine('') === S['compat.notRecorded'] && c.compatLine('2.1') === S['compat.tested'].replace('{v}', '2.1'), '2 ' + lang + ' no Claude found: no text');

    // ---------- 3. the Guide page ----------
    const el = { innerHTML: '' };
    c.TABS.guide(el);
    check(el.innerHTML.includes(S['guide.missing.title']) && el.innerHTML.includes('Find missing sessions') && el.innerHTML.includes('Import Claude Code CLI sessions') && el.innerHTML.includes('/resume') &&
      el.innerHTML.includes('https://claude.com/docs/cowork/claude-desktop-changelog') && el.innerHTML.includes(S['guide.missing.note']), '3 ' + lang + ' a missing conversation: the three official ways, the link, "not tested yet"');
    check(S['guide.leaves.list'].concat(S['guide.leaves.never']).every((x) => el.innerHTML.includes(x)) && clean(el.innerHTML), '3 ' + lang + ' what leaves this computer, and what does not');
    // The texts name the real buttons.
    const list = S['guide.leaves.list'].join(' ');
    check(['transfer.btnSend', 'file.btnSave', 'presence.install', 'server.conn.test', 'server.scan.btn', 'server.prepare.btn', 'server.apply.btn', 'server.push.box', 'server.verify.btn'].every((k) => list.includes('<b>' + S[k] + '</b>')), '3 ' + lang + ' every button has its real name');
  }

  // ---------- 4. the terminal command ----------
  const c = load('en'), id = '11111111-1111-4111-8111-111111111111';
  check(c.resumeCommand('ps', 'C:\\dev\\my app', '', id) === "cd -LiteralPath 'C:\\dev\\my app' -ErrorAction Stop; claude --resume " + id, '4 PowerShell: a folder with a space');
  check(c.resumeCommand('ps', "C:\\it's $HOME [1] `n", '', id) === "cd -LiteralPath 'C:\\it''s $HOME [1] `n' -ErrorAction Stop; claude --resume " + id, '4 PowerShell: a quote is doubled, $ and ` stay as they are');
  check(c.resumeCommand('ps', 'C:\\a\u2019b', '', id).includes('\u2019\u2019'), '4 PowerShell: a curly quote is a quote for PowerShell too');
  check(c.resumeCommand('ps', 'C:\\x', "C:\\Users\\O'Neil\\claude.exe", id) === "cd -LiteralPath 'C:\\x' -ErrorAction Stop; & 'C:\\Users\\O''Neil\\claude.exe' --resume " + id, '4 PowerShell: Claude Code that is not on PATH');
  check(c.resumeCommand('cmd', "D:\\it's & co", '', id) === "cd /d \"D:\\it's & co\" && claude --resume " + id, '4 cmd: another drive, a quote and an &');
  check(c.resumeCommand('cmd', '\\\\nas\\dev\\a', 'C:\\Program Files\\claude.exe', id) === 'pushd "\\\\nas\\dev\\a" && "C:\\Program Files\\claude.exe" --resume ' + id, '4 cmd: a network folder, Claude Code that is not on PATH');
  check(c.resumeCommand('ps', '', '', id) === 'claude --resume ' + id && c.resumeCommand('cmd', '', '', id) === 'claude --resume ' + id, '4 no known folder: only the command');
  for (const bad of ['C:\\x" & calc & rem "', 'C:\\x\r\ncalc', 'C:\\x\ncalc', 'C:\\x\u0000', 'C:\\x\u2028calc', "C:\\x'; calc \t", 'C:\\x%CMDCMDLINE:~0,1% & calc & rem ', 'C:\\x|calc', 'C:\\x>calc']) {
    check(['ps', 'cmd'].every((sh) => c.resumeCommand(sh, bad, '', id) === 'claude --resume ' + id), '4 a folder that is no folder (' + JSON.stringify(bad) + '): only the command, in both terminals');
  }
  check(c.resumeCommand('cmd', '', '', 'x & calc') === 'claude --resume' && c.resumeCommand('ps', '', '', 'x; calc') === 'claude --resume', '4 a file name that is no id does not go into the command');
  check(c.terminalShell() === 'ps', '4 PowerShell when nothing is chosen');
  const d = load('en');
  d.store['synedria.shell'] = 'cmd';
  check(d.terminalShell() === 'cmd', '4 the choice of this browser');
  // The list has the command, and the help of the chosen terminal.
  for (const lang of ['en', 'el']) {
    const p = load(lang);
    p.store['synedria.shell'] = 'cmd';
    Object.assign(p.EL, { '#sessList': { innerHTML: '' }, '#sessStats': { innerHTML: '' }, '#sessQ': { value: '' }, '#sessArch': { checked: true } });
    p.SESS = { ok: true, rootExists: true, codeRoot: 'C:\\dev', claudePath: '', projects: [{ folder: 'C--dev-a', name: 'a', cwd: 'C:\\dev\\a b', cwdExists: true, underRoot: true, sessions: 1, inDesktop: 0, sizeMB: 1, conflicts: 0, dupOf: [], items: [{ id, title: 't', first: 'f', lastPrompt: '', cwd: 'C:\\dev\\a b', sizeKB: 1, last: '2026-12-01T00:00:00Z' }] }] };
    p.renderSessions();
    const h = p.EL['#sessList'].innerHTML;
    check(h.includes('data-cmd="cd /d &quot;C:\\dev\\a b&quot; &amp;&amp; claude --resume ' + id + '"') && h.includes(p.esc(p.STR['sessions.copyResume'])) && h.includes(p.esc(p.STR['sessions.resumeHelpCmd'])), '4 ' + lang + ' the button in the list has the command of the chosen terminal, and the help names it');
  }

  // ---------- 5. the click, the answer, the new card ----------
  const p = load('en'), calls = [];
  const btn = () => ({ classList: { toggle() { } }, addEventListener(e, f) { this.click = f; } });
  let state = ret({ over: 2 });
  Object.assign(p.EL, { '#keep': { innerHTML: '' }, '#keepRaise': btn(), '#keepMsg': { innerHTML: '' } });
  p.api = (m, u, b) => { calls.push(m + ' ' + u + ' ' + JSON.stringify(b || null)); return Promise.resolve(m === 'GET' ? state : { ok: true, message: { key: 'retention.ok', vars: { days: 3650 } }, backup: 'C:\\b.json' }); };
  p.loadRetention(); await flush();
  check(p.EL['#keep'].innerHTML.includes('id="keepRaise"') && calls.length === 1, '5 the card only reads');
  state = ret({ days: 3650, isSet: true, canRaise: false, canUndo: true });
  const up = p.EL['#keepRaise'];
  delete p.EL['#keepRaise'];
  up.click(); await flush(); await flush();
  check(calls[1] === 'POST /api/retention {"action":"raise"}' && calls[2] === 'GET /api/retention null', '5 one click: the change, then the new numbers');
  check(p.EL['#keepMsg'].innerHTML.includes('3650') && p.EL['#keepMsg'].innerHTML.includes('C:\\b.json') && p.EL['#keep'].innerHTML.includes('id="keepUndo"'), '5 the answer names the backup and stays under the new card');

  // ---------- 6. check for a new version ----------
  for (const lang of ['en', 'el']) {
    const c = load(lang), S = c.STR;
    const ans = (x) => Object.assign({ ok: true, state: 'latest', current: '0.9.3', latest: '0.9.3', tag: 'v0.9.3', url: '', git: false }, x);
    let v = c.newVersionResult(ans({}));
    check(v.includes(S['status.newVer.latest'].replace('{v}', '0.9.3')) && !v.includes('<a ') && clean(v), '6 ' + lang + ' the latest version');
    v = c.newVersionResult(ans({ state: 'newer', tag: 'v0.10.0', url: 'javascript:alert(1)' }));
    check(v.includes('href="https://github.com/DimitrisPapalexiou/synedria/releases/tag/v0.10.0"') && v.includes('rel="noopener noreferrer"') && !v.includes('javascript') && clean(v), '6 ' + lang + ' a newer version: our own link, never one of the answer');
    for (const tag of ['"><img src=x>', 'v1.2.3/../x', 'v1.2.3\n', '']) {
      v = c.newVersionResult(ans({ state: 'newer', tag }));
      check(!v.includes('<a ') && !v.includes('<img') && v.includes('GitHub'), '6 ' + lang + ' a hostile tag gives no link: ' + JSON.stringify(tag));
    }
    v = c.newVersionResult(ans({ state: 'failed', git: true }));
    check(v.includes('GitHub') && v.includes('Synedria.cmd') && clean(v), '6 ' + lang + ' could not ask; a git copy says how it updates');
    check(c.newVersionResult({ ok: false, error: '<x>' }).includes('note warn') && !c.newVersionResult({ ok: false, error: '<x>' }).includes('<x>'), '6 ' + lang + ' a server error');
    const calls = [];
    c.api = (m, u) => { calls.push(m + ' ' + u); return Promise.resolve(ans({})); };
    c.EL['#newVerOut'] = { innerHTML: '' };
    check(c.newVersionCard().includes('id="newVerBtn"') && calls.length === 0, '6 ' + lang + ' drawing the card asks nothing');
    await c.checkNewVersion({ classList: { toggle() { } } });
    check(calls.length === 1 && calls[0] === 'POST /api/version/check' && c.EL['#newVerOut'].innerHTML.includes('0.9.3') && c.newVersionCard().includes('note ok'), '6 ' + lang + ' one click, one request; the answer stays on the card');
  }

  console.log('');
  console.log('Passed: ' + pass + '  Failed: ' + fail);
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.log('  FAIL  the test itself stopped: ' + (e && e.stack || e)); process.exit(1); });
