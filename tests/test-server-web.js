// test-server-web.js - the page "Server" (app/web/server.js) draws every state of a move without an
// error, with real texts (no raw key names), and escapes names that come from the computer.
// Run by tests\test-web.ps1 with Node.js. No browser, no server, no network.
'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');

let pass = 0, fail = 0;
function check(cond, what) {
  if (cond) { pass++; console.log('  PASS  ' + what); }
  else { fail++; console.log('  FAIL  ' + what); }
}

const root = path.join(__dirname, '..');
const EL = {};
const doc = {
  hidden: false, activeElement: null, title: '', documentElement: {},
  querySelector(sel) { return EL[sel] || null; },
  querySelectorAll() { return []; },
  addEventListener() { },
  createElement() { const e = { textContent: '' }; Object.defineProperty(e, 'innerHTML', { set(v) { this.textContent = String(v).replace(/<[^>]*>/g, ''); } }); return e; }
};
const ctx = {
  document: doc, location: { hash: '#server' }, console, Promise, Date, Intl, JSON, Math, Object,
  localStorage: { getItem() { return null; }, setItem() { }, removeItem() { } },
  setTimeout() { return 0; }, clearTimeout() { }, setInterval() { return 0; }, clearInterval() { }
};
ctx.window = ctx;
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(root, 'app', 'web', 'app.js'), 'utf8'), ctx, { filename: 'app.js' });
vm.runInContext(fs.readFileSync(path.join(root, 'app', 'web', 'server.js'), 'utf8'), ctx, { filename: 'server.js' });

function box() { EL['#srvJob'] = { innerHTML: '' }; return EL['#srvJob']; }

const EVIL = '<img src=x onerror=alert(1)>';
// Lines of scripts/transfer/push-transfer-branches.sh (dry run): two projects, one branch blocked by a .env.
const PUSHPLAN = ['=== Bento', 'LIST\tBento\tfeature\tsrc/a.js', 'LIST\tBento\twip/main\t' + EVIL, 'LIST\tBento\twip/main\t+3', 'LIST\tBento\twip/main\tb.txt',
  '=== Rook', 'ENV\tRook\tleaky\tconf/.env', 'RESULT blocked transfer/x/leaky', 'LIST\tRook\tmain\tREADME.md', 'RESULT skipped stash Rook 2'].join('\n');
const scanView = {
  ok: true, job: { id: '20261205-120000-abcdef', phase: 'scan', state: 'done', step: 'scan', host: 'tango' },
  scan: {
    projects: [
      { name: 'Bento', path: 'C:\\_works\\Bento', git: true, origin: 'https://github.com/a/bento.git', dirty: 0, ahead: 0, sessions: 1, worktreeSessions: 0, bytes: 1000000, desktopRecords: 1, env: 0, targetName: 'bento', targetPath: '/Users/d/dev/bento', onServer: 'ready' },
      { name: EVIL, path: 'C:\\_works\\x', git: false, origin: '', dirty: 0, ahead: 0, sessions: 2, worktreeSessions: 1, bytes: 5, desktopRecords: 2, env: 1, targetName: 'x', targetPath: '/Users/d/dev/x', onServer: 'missing' },
      { name: 'Rook', path: 'C:\\_works\\Rook', git: true, origin: 'o', dirty: 3, ahead: 2, sessions: 14, worktreeSessions: 8, bytes: 5e8, desktopRecords: 14, env: 0, targetName: 'rook', targetPath: '/Users/d/dev/rook', onServer: 'otherOrigin' }
    ],
    warnings: ['one note'], totals: {}, target: {}
  },
  exportReport: '# report', dryRunReport: '', importReport: '', log: 'log', sessions: []
};
const sessions = [{ project: 'Bento', folder: 'C---works-Bento', id: '1111', title: EVIL, archived: true, last: '2026-11-15T12:00:00Z', bytes: 10, target: '~/.claude/projects/-Users-d-dev-bento/1111.jsonl', computer: 'WORKPLACE' }];
const filesPlan = { ok: true, side: '/Users/d/synedria-files/i', need: 3, needBytes: 3e9, projects: [
  { name: 'Rook', target: '/Users/d/dev/rook', folder: 'ok', files: 9, counts: { same: 5, new: 2, differs: 1, noFolder: 0, denied: 0, unsafe: 1 }, bytes: { new: 2.7e9, differs: 10 }, needBytes: 2.7e9,
    nested: ['tools/' + EVIL + '/'], envLeftOut: 1, unreadable: 2, links: 1, side: '/Users/d/synedria-files/i/Rook', sample: [{ rel: 'video-work/' + EVIL + '.mp4', bytes: 2.7e9, status: 'new' }, { rel: 'a.txt', bytes: 10, status: 'differs' }, { rel: 'l/x', bytes: 1, status: 'linked' }] },
  { name: 'data-analysis', target: '/Users/d/dev/data-analysis', folder: 'denied', files: 1, counts: { same: 0, new: 0, differs: 0, noFolder: 0, denied: 1, unsafe: 0 }, bytes: { denied: 5 }, needBytes: 5, nested: [], envLeftOut: 0, side: '/Users/d/synedria-files/i/data-analysis', sample: [{ rel: 'x.csv', bytes: 5, status: 'denied' }] }
] };
const filesResultOk = { ok: true, side: '/Users/d/synedria-files/i', projects: [{ name: 'Rook', target: '/Users/d/dev/rook', side: '/Users/d/synedria-files/i/Rook', ok: true, counts: { same: 5, placed: 2, side: 1, unsafe: 0, missing: 0, changed: 0, error: 0 }, bytes: { placed: 2.7e9, side: 10 }, problems: [], moreProblems: 0 }] };
const filesResultBad = { ok: false, side: '/s', projects: [{ name: 'Rook', target: '/Users/d/dev/rook', side: '/s/Rook', ok: false, counts: { same: 0, placed: 0, side: 0, unsafe: 1, missing: 1, changed: 1, error: 1 }, bytes: {},
  unreadable: 1, problems: [{ rel: EVIL, why: 'missing' }, { rel: 'b', why: 'changed' }, { rel: 'c', why: 'os', detail: 'x' }, { rel: 'd', why: 'unsafe' }, { rel: 'e', why: 'hash' }, { rel: 'f', why: 'sideExists' }, { rel: 'g', why: 'exists' }], moreProblems: 3 }] };
const cloudScan = JSON.parse(JSON.stringify(scanView));
cloudScan.job = { id: 'c', phase: 'scan', state: 'done', step: 'scan', host: 'tango', source: 2, cloud: true, files: false };
cloudScan.scan.cloud = true; cloudScan.scan.rootDenied = true;
cloudScan.scan.source = { root: 'P:\\_us\\app' }; cloudScan.scan.target = { root: '/Users/d/pCloud Drive/_us/app' };
cloudScan.scan.projects[0].onServer = 'cloud'; cloudScan.scan.projects[2].onServer = 'noGit';
const states = [
  ['no job', { ok: true, job: null }],
  ['scan running', { ok: true, job: { id: 'i', phase: 'scan', state: 'running', step: 'scan', host: 'tango' }, log: 'x' }],
  ['scan done', scanView],
  ['prepare running', { ok: true, job: { id: 'i', phase: 'prepare', state: 'running', step: 'copy', host: 'tango' }, log: '' }],
  ['prepare ready', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'check', host: 'tango', remoteDir: '/Users/d/synedria-transfer/i' }, dryRunReport: 'dry', exportReport: 'exp', sessions: sessions }],
  ['prepare failed', { ok: true, job: { id: 'i', phase: 'prepare', state: 'failed', step: 'copy', host: 'tango', error: 'server.err.copy', detail: EVIL, remoteDir: '/r/i' }, log: 'l' }],
  ['apply failed', { ok: true, job: { id: 'i', phase: 'apply', state: 'failed', step: 'import', host: 'tango', error: 'server.err.import', remoteDir: '/r/i' }, importReport: 'imp' }],
  ['apply done', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', remoteLeft: true, remoteDir: '/r/i' }, importReport: 'imp', sessions: sessions }],
  ['apply done, checked', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', remoteDir: '/r/i', verifiedAt: '2026-12-05T10:40:00Z' }, importReport: 'imp', sessions: sessions,
    verify: { ok: true, compared: true, list: [{ id: '1111', found: true, ok: true, lines: 792, bad: 0, cwdOutside: 24, cwdOutsideValues: [EVIL] }] } }],
  ['apply done, check found a problem', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', remoteDir: '/r/i' }, sessions: sessions,
    verify: { ok: false, list: [{ id: '1111', found: true, ok: false, lines: 5, bad: 2 }] } }],
  ['verify running', { ok: true, job: { id: 'i', phase: 'verify', state: 'running', step: 'verify', host: 'tango' } }],
  ['verify done', { ok: true, job: { id: 'i', phase: 'verify', state: 'done', step: 'verify', host: 'tango', remoteDir: '/r/i' }, sessions: sessions, verify: { ok: true, compared: true, list: [{ id: '1111', found: true, ok: true, lines: 1, bad: 0 }] } }],
  ['verify failed', { ok: true, job: { id: 'i', phase: 'verify', state: 'failed', step: 'verify', host: 'tango', error: 'server.err.verify', remoteDir: '/r/i' } }],
  ['cancelled', { ok: true, job: { id: 'i', phase: 'cancel', state: 'cancelled', step: 'cleanup', host: 'tango' } }],
  ['scan done, cloud source', cloudScan],
  ['prepare running with files', { ok: true, job: { id: 'i', phase: 'prepare', state: 'running', step: 'files', host: 'tango', files: true }, log: '' }],
  ['prepare ready with files', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, remoteDir: '/r/i' }, sessions: sessions, filesPlan: filesPlan }],
  ['prepare ready, files error', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, filesError: 'server.err.filesCopy', remoteDir: '/r/i' }, sessions: sessions }],
  ['prepare ready, cloud', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'check', host: 'tango', files: false, cloud: true, source: 2, remoteDir: '/r/i' }, sessions: sessions }],
  ['apply done with files', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', files: true, filesOk: true, remoteDir: '/r/i' }, sessions: sessions, filesPlan: filesPlan, filesResult: filesResultOk,
    verify: { ok: true, compared: true, list: [{ id: '1111', found: true, ok: true, lines: 792, bad: 0 }] } }],
  ['apply done, files not copied', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', files: true, filesOk: false, filesError: 'server.err.filesSpace', remoteDir: '/r/i' }, sessions: sessions, filesPlan: filesPlan }],
  ['files running', { ok: true, job: { id: 'i', phase: 'files', state: 'running', step: 'files', host: 'tango', files: true }, log: 'x' }],
  ['files done with problems', { ok: true, job: { id: 'i', phase: 'files', state: 'done', step: 'files', host: 'tango', files: true, filesOk: false, remoteDir: '/r/i' }, sessions: sessions, filesResult: filesResultBad }],
  ['apply done, one not archived', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', remoteDir: '/r/i' }, sessions: sessions.concat([Object.assign({}, sessions[0], { id: '2222', archived: false })]),
    verify: { ok: true, compared: true, list: [{ id: '1111', found: true, ok: true, lines: 9, bad: 0 }, { id: '2222', found: true, ok: true, lines: 9, bad: 0 }] } }],
  ['prepare ready, work pushed', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, push: true, remoteDir: '/r/i', pushTag: 'transfer/workplace-20261205-2015', pushed: 4, pushKept: 1, pushFailed: 0 }, sessions: sessions, pushReport: 'RESULT pushed ' + EVIL }],
  ['prepare ready, push failed', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, push: true, remoteDir: '/r/i', pushTag: 'transfer/x', pushed: 1, pushFailed: 2, pushError: 'server.push.failed' }, sessions: sessions }],
  ['prepare ready, no Git Bash', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, push: true, remoteDir: '/r/i', pushError: 'server.push.noBash' }, sessions: sessions }],
  ['prepare ready, nothing to push', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, push: true, remoteDir: '/r/i', pushTag: 'transfer/x', pushed: 0, pushKept: 0, pushFailed: 0 }, sessions: sessions }],
  ['prepare running, push step', { ok: true, job: { id: 'i', phase: 'prepare', state: 'running', step: 'push', host: 'tango', files: true, push: true }, log: '' }],
  ['prepare running, no push asked', { ok: true, job: { id: 'i', phase: 'prepare', state: 'running', step: 'export', host: 'tango', files: true, push: false }, log: '' }],
  ['scan done, push plan', Object.assign({}, scanView, { pushPlan: PUSHPLAN })],
  ['prepare ready, push blocked by .env', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, push: true, projects: ['Rook'], remoteDir: '/r/i', pushTag: 'transfer/x', pushed: 1, pushKept: 0, pushFailed: 0 }, sessions: sessions, pushReport: PUSHPLAN }],
  ['apply done, one not updated', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', remoteDir: '/r/i', notUpdated: ['2222'] },
    sessions: sessions.concat([Object.assign({}, sessions[0], { id: '2222', title: 'Stale talk', archived: false })]),
    verify: { ok: false, compared: true, notUpdated: ['2222'], list: [{ id: '1111', found: true, ok: true, lines: 9, bad: 0 }, { id: '2222', found: true, ok: true, lines: 2, bad: 0, notUpdated: true, missingMessages: 5, packageLines: 7 }] } }],
  ['verify done, not updated kept in the job', { ok: true, job: { id: 'i', phase: 'verify', state: 'done', step: 'verify', host: 'tango', remoteDir: '/r/i', notUpdated: ['1111'] }, sessions: sessions,
    verify: { ok: true, compared: false, list: [{ id: '1111', found: true, ok: true, lines: 2, bad: 0 }] } }],
  ['prepare ready, things not transferred', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'files', host: 'tango', files: true, push: false, projects: ['Bento', 'Rook'], remoteDir: '/r/i' },
    sessions: sessions, pushPlan: PUSHPLAN, notMoved: { root: 'C:\\dev', rootSessions: 191, rootFolders: 1, otherSessions: 3, otherFolders: 2 },
    dryRunSummary: { execute: false, differentConversations: ['1111'], envNotPlaced: [{ project: 'Rook', why: 'no project folder', n: 2, folder: '/Users/d/dev/rook' }, { project: EVIL, why: 'link', n: 1, folder: '/x' }] } }],
  ['apply done, things not transferred', { ok: true, job: { id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', files: true, push: true, projects: ['Rook'], remoteDir: '/r/i', pushTag: 'transfer/x', pushed: 1 },
    sessions: sessions, pushReport: PUSHPLAN, notMoved: { root: 'C:\\dev', rootSessions: 0, rootFolders: 0, otherSessions: 1, otherFolders: 1 },
    importSummary: { execute: true, differentConversations: [], envNotPlaced: [{ project: 'Rook', why: 'no project folder', n: 1, folder: '/Users/d/dev/rook' }] },
    verify: { ok: true, compared: true, notUpdated: [], list: [{ id: '1111', found: true, ok: true, lines: 9, bad: 0 }] } }],
  ['prepare ready, the check of the work only here could not run', { ok: true, job: { id: 'i', phase: 'prepare', state: 'ready', step: 'check', host: 'tango', files: true, push: false, projects: ['Rook'], remoteDir: '/r/i', pushPlanError: 'server.push.noBash' }, sessions: sessions }],
  ['scan done, conversations only outside the projects', Object.assign({}, scanView, { scan: Object.assign({}, scanView.scan, { projects: [] }), notMoved: { root: 'C:\\dev', rootSessions: 191, rootFolders: 1, otherSessions: 0, otherFolders: 0 } })],
  ['files failed', { ok: true, job: { id: 'i', phase: 'files', state: 'failed', step: 'files', host: 'tango', files: true, error: 'server.err.localLeft', remoteDir: '/r/i' }, needsCleanup: true }]
];

for (const lang of ['en', 'el']) {
  ctx.EN = JSON.parse(fs.readFileSync(path.join(root, 'locales', 'en.json'), 'utf8'));
  ctx.STR = JSON.parse(fs.readFileSync(path.join(root, 'locales', lang + '.json'), 'utf8'));
  vm.runInContext('LANG = "' + lang + '"; EN = this.EN; STR = this.STR;', ctx);
  ctx.SRV.info = { settings: { host: 'tango', startUrl: 'https://claude.ai/code' }, sshFound: true, sourceRoot: 'C:\\_works',
    sources: [{ id: 1, source: 'C:\\_works', target: '', cloud: false }, { id: 2, source: 'P:\\_us\\app', target: '~/pCloud Drive/_us/app', cloud: true }] };
  ctx.SRV.source = 0;
  for (const [name, view] of states) {
    const b = box();
    let err = null;
    try { ctx.SRV.view = view; ctx.srvRenderJob(); } catch (e) { err = e; }
    check(!err, lang + ' ' + name + ': drawn without an error' + (err ? ' (' + err.message + ')' : ''));
    check(b.innerHTML.length > 50, lang + ' ' + name + ': the card has content');
    const raw = (b.innerHTML.match(/\bserver\.[a-zA-Z]+\.[a-zA-Z.]+/g) || []);
    check(raw.length === 0, lang + ' ' + name + ': no raw text key (' + raw.join(', ') + ')');
    check(b.innerHTML.indexOf('<img') < 0, lang + ' ' + name + ': names and details are escaped');
    if (name === 'apply done, checked') check(b.innerHTML.indexOf('srv-hero good') > 0 && b.innerHTML.indexOf('792') > 0 && b.innerHTML.indexOf('srvVerify') > 0, lang + ' the proof card shows the check and the button');
    if (name === 'apply done') check(b.innerHTML.indexOf('srvVerify') > 0, lang + ' an older move offers the check on the server');
    if (name === 'apply done') check(b.innerHTML.indexOf(ctx.t('server.done.archiveTitle')) < 0 && b.innerHTML.indexOf('data-cont') < 0 && b.innerHTML.indexOf(ctx.t('server.done.never', { host: 'tango' }).substring(0, 30)) < 0, lang + ' a move without a check: nothing is "Safe to archive"');
    if (name === 'apply done, checked') check(b.innerHTML.indexOf('srvArchCheck') < 0 && b.innerHTML.indexOf('note ok') > 0, lang + ' every conversation archived on the PC: no check button, a green note');
    if (name === 'apply done, one not archived') check(b.innerHTML.indexOf('srvArchCheck') > 0 && b.innerHTML.indexOf('1') > 0 && b.innerHTML.indexOf('2') > 0, lang + ' one conversation not archived: the count and the check button');
    if (name === 'apply done, checked') check(b.innerHTML.indexOf('24') > 0 && b.innerHTML.indexOf('server.log') < 0, lang + ' a conversation with lines of a side note: checked, with a note');
    if (name === 'no job') check(b.innerHTML.indexOf('name="srvSrc"') > 0 && b.innerHTML.indexOf('pCloud Drive') > 0, lang + ' two sources: the page offers the choice');
    if (name === 'scan done, cloud source') check(b.innerHTML.indexOf('p-ok') > 0 && b.innerHTML.indexOf('pCloud Drive') > 0, lang + ' cloud scan: the source line and the cloud pill');
    if (name === 'prepare ready with files') check(b.innerHTML.indexOf('/Users/d/synedria-files/i/Rook') > 0 && b.innerHTML.indexOf(' MB') > 0, lang + ' ready card: files outside git with the side folder');
    if (name === 'apply done with files') {
      check(b.innerHTML.indexOf('data-cont="1111"') > 0 && b.innerHTML.indexOf('srvFiles') > 0, lang + ' done card: a Continue button per conversation and the files button');
      const txt = ctx.srvContinueText(view.sessions[0], view.job);
      check(txt.indexOf('~/.claude/projects/-Users-d-dev-bento/1111.jsonl') > 0 && txt.indexOf('WORKPLACE') > 0 && !/server\./.test(txt), lang + ' the first sentence names the history file on the server');
    }
    if (name === 'apply done, files not copied') check(b.innerHTML.indexOf('srvFiles') > 0, lang + ' files not copied: the page offers the copy again');
    if (name === 'prepare ready, work pushed') check(b.innerHTML.indexOf('transfer/workplace-20261205-2015') > 0 && b.innerHTML.indexOf('<b>5</b>') > 0, lang + ' pushed work: the tag and the count of branches');
    if (name === 'prepare ready, push failed') check(b.innerHTML.indexOf('note amber') > 0, lang + ' push failed: an amber note');
    if (name === 'prepare ready, cloud') check(b.innerHTML.indexOf('transfer/') < 0, lang + ' cloud source: no push section');
    if (name === 'prepare ready') {
      // cleanupPeriodDays of the server: a warning below 365 or unknown, none from 365 up or without the value
      for (const [value, warns] of [['30', true], ['364', true], ['missing', true], ['nofile', true], ['invalid', true], ['365', false], ['3650', false], ['', false]]) {
        ctx.SRV.view = { ...view, job: { ...view.job, cleanup: value } }; ctx.srvRenderJob();
        check((b.innerHTML.indexOf('cleanupPeriodDays') >= 0) === warns && b.innerHTML.indexOf('{days}') < 0, lang + ' cleanup warning for "' + value + '"');
      }
    }
    if (name === 'apply done, checked') {
      // the limit is said once more at the end, next to "Safe to archive"
      for (const [value, warns] of [['30', true], ['missing', true], ['invalid', true], ['3650', false], ['', false]]) {
        ctx.SRV.view = { ...view, job: { ...view.job, cleanup: value } }; ctx.srvRenderJob();
        check((b.innerHTML.indexOf('cleanupPeriodDays') >= 0) === warns, lang + ' after the move: cleanup warning for "' + value + '"');
      }
    }
    if (name === 'scan done, push plan') {
      const h = b.innerHTML;
      const box = h.indexOf('id="srvPush"'), btn = h.indexOf('id="srvPrepare"');
      check(box > 0 && btn > box && h.indexOf('GitHub') > 0 && h.indexOf('GitHub') < btn, lang + ' scan: the box and the word GitHub come before the Prepare button');
      check(!/id="srvPush"[^>]*checked/.test(h), lang + ' scan: the box "upload to GitHub" is not checked');
      // Pick a project: the list follows the pick (Bento: 2 files + 3 more; Rook: blocked by .env).
      ctx.SRV.picked = { Bento: true };
      const l = ctx.srvPushFor(view.pushPlan, ['Bento']);
      check(l.files.length === 4 && l.env.length === 0, lang + ' push plan of one project: its files only');
      const r = ctx.srvPushFor(view.pushPlan, ['Rook']);
      check(r.env.length === 1 && r.blocked === 1 && r.skipped.length === 1 && r.skipped[0].why === 'stash', lang + ' push plan: .env blocks the branch, the stash is named');
      const pb = ctx.srvPushBox(view);
      check(pb.indexOf('src/a.js') > 0 && pb.indexOf('<img') < 0 && pb.indexOf('conf/.env') < 0, lang + ' push box with a pick: the files of that project, escaped');
      ctx.SRV.picked = {};
    }
    if (name === 'prepare running, no push asked') check(b.innerHTML.indexOf(ctx.t('server.step.push')) < 0, lang + ' no box checked: no GitHub step');
    if (name === 'prepare running, push step') check(b.innerHTML.indexOf(ctx.t('server.step.push').substring(0, 20)) > 0, lang + ' box checked: the GitHub step is shown');
    if (name === 'prepare ready, push blocked by .env') check(b.innerHTML.indexOf('conf/.env') > 0 && b.innerHTML.indexOf('note amber') > 0, lang + ' push with a .env in a commit: an amber note names the file');
    if (name === 'apply done, one not updated') {
      const h = b.innerHTML;
      const arch = h.indexOf(ctx.t('server.done.archiveTitle'));
      const left = h.indexOf(ctx.t('server.left.title'));
      check(h.indexOf('srv-hero good') < 0 && h.indexOf('srv-hero warn') > 0, lang + ' not updated: no green proof');
      check(left > 0 && left < arch && h.indexOf('Stale talk') > left && h.indexOf('Stale talk') < arch, lang + ' not updated: named in "What was NOT transferred", before "Safe to archive"');
      check(h.indexOf('data-cont="2222"') < 0 && h.indexOf('data-cont="1111"') > arch, lang + ' not updated: not in the list "Safe to archive" (the other one is)');
      check(ctx.srvSafeSessions(view, view.job).length === 1, lang + ' not updated: the archive count leaves it out');
    }
    if (name === 'verify done, not updated kept in the job') check(b.innerHTML.indexOf('srv-hero good') < 0 && b.innerHTML.indexOf(ctx.t('server.left.title')) > 0 && b.innerHTML.indexOf('data-cont="1111"') < 0, lang + ' a later check without the package keeps "not updated"');
    if (name === 'prepare ready, things not transferred') {
      const h = b.innerHTML, left = h.indexOf(ctx.t('server.left.titleReady')), btn = h.indexOf('id="srvApply"');
      check(left > 0 && left < btn && h.indexOf(ctx.t('server.left.title') + '<') < 0, lang + ' ready: "What will NOT be transferred" is shown before "Transfer now"');
      const part = h.substring(left, btn);
      check(part.indexOf('194') > 0 && part.indexOf('191') > 0 && part.indexOf('C:\\dev') > 0, lang + ' ready: conversations of the folder itself and outside, counted as conversations');
      check(part.indexOf('/Users/d/dev/rook') > 0 && part.indexOf('.env') > 0, lang + ' ready: .env files that will not be placed, with the missing folder');
      check(part.indexOf('1111') > 0, lang + ' ready: a conversation the server has already with other content');
      check(part.indexOf('git stash') > 0 && part.indexOf(ctx.t('server.left.notPushed', { n: 5, b: 3 }).substring(3, 25)) > 0, lang + ' ready: box not checked, the work only here and the stash are named');
    }
    if (name === 'apply done, things not transferred') {
      const h = b.innerHTML, left = h.indexOf(ctx.t('server.left.title')), arch = h.indexOf(ctx.t('server.done.archiveTitle'));
      check(left > 0 && left < arch, lang + ' done: "What was NOT transferred" before "Safe to archive"');
      check(h.substring(left, arch).indexOf('/Users/d/dev/rook') > 0, lang + ' done: the .env that did not arrive is named');
      check(h.indexOf(ctx.t('server.push.blocked', { n: 1 }).substring(3, 20)) > left && h.indexOf(ctx.t('server.push.blocked', { n: 1 }).substring(3, 20)) < arch, lang + ' done: the branch blocked by a .env file is in the section');
    }
    if (name === 'prepare ready, the check of the work only here could not run') check(b.innerHTML.indexOf(ctx.t('server.left.titleReady')) > 0 && b.innerHTML.indexOf(ctx.t('server.left.notChecked').substring(3, 30)) > 0, lang + ' ready: the check of the work only here could not run, and the page says so');
    if (name === 'prepare ready, things not transferred') check(ctx.srvSkippedText({ why: 'big', what: 'Rook/main/a&b.bin', project: 'Rook' }).indexOf('&amp;') < 0, lang + ' a skipped file name is escaped once, not twice');
    if (name === 'scan done, conversations only outside the projects') check(b.innerHTML.indexOf(ctx.t('server.scan.noneInProjects')) > 0 && b.innerHTML.indexOf('191') > 0, lang + ' scan: not the bare "no conversations": the 191 outside the projects are named');
    if (name === 'files failed') check(b.innerHTML.indexOf('srvCancel') > 0, lang + ' files failed with a copy left: the page offers the cleanup');
  }
  // The connection card, with and without a good test.
  EL['#srvConnCard'] = { innerHTML: '' };
  ctx.SRV.test = { ok: true, host: 'tango', user: 'd', name: 'tango.local', os: 'Darwin', home: '/Users/d', python: '3.9.6', pythonOk: true, homeOk: true, root: '/Users/d/dev', rootExists: true, repos: [{ name: 'bento' }] };
  let err = null;
  try { ctx.srvRenderConn(); } catch (e) { err = e; }
  check(!err && EL['#srvConnCard'].innerHTML.indexOf('3.9.6') > 0, lang + ' connection card with a good test');
  ctx.SRV.test.second = { ok: true, root: '/Users/d/pCloud Drive/_us/app', rootExists: true, rootDenied: true, dirs: 0, source: 'P:\\_us\\app' };
  err = null;
  try { ctx.srvRenderConn(); } catch (e) { err = e; }
  const cc = EL['#srvConnCard'].innerHTML;
  check(!err && cc.indexOf('pCloud Drive') > 0 && cc.indexOf('id="srvSrc2"') > 0 && cc.indexOf('id="srvUrl"') > 0 && !/\bserver\.[a-zA-Z]+\.[a-zA-Z.]+/.test(cc), lang + ' connection card: the second source and its fields');
  ctx.SRV.test = { ok: false, message: { key: 'server.err.auth', vars: { host: EVIL } }, detail: 'Permission denied' };
  err = null;
  try { ctx.srvRenderConn(); } catch (e) { err = e; }
  check(!err && EL['#srvConnCard'].innerHTML.indexOf('<img') < 0, lang + ' connection card with a failed test, host escaped');
}

// ---- what the independent review of 0.9.2 found: cards that said more than the program knew ----
const text = (h) => h.replace(/<\/(li|p|h3|h4|td|div|tr|button)>/g, '\n').replace(/<[^>]*>/g, '').replace(/&#39;/g, "'").replace(/&quot;/g, '"').replace(/&amp;/g, '&');
for (const lang of ['en', 'el']) {
  ctx.STR = JSON.parse(fs.readFileSync(path.join(root, 'locales', lang + '.json'), 'utf8'));
  vm.runInContext('LANG = "' + lang + '"; EN = this.EN; STR = this.STR;', ctx);
  const T = (k, v) => text(ctx.t(k, v));
  const start = (k, v) => T(k, v).substring(0, 40);
  const two = [Object.assign({}, sessions[0], { id: '1111', title: 'GOOD', archived: false }), Object.assign({}, sessions[0], { id: '2222', title: 'OTHER', archived: false })];
  const J = (x) => Object.assign({ id: 'i', phase: 'apply', state: 'done', step: 'cleanup', host: 'tango', files: true, push: false, projects: ['Rook'], remoteDir: '/r/i' }, x || {});
  const row = (id, x) => Object.assign({ id: id, found: true, ok: true, lines: 9, bad: 0 }, x || {});
  const imp = { execute: true, differentConversations: ['2222'], differentFiles: [], envDifferent: [], envNotPlaced: [] };
  const clean = Object.assign({}, imp, { differentConversations: [] });
  const ok2 = { ok: true, compared: true, notUpdated: [], list: [row('1111'), row('2222')] };
  function card(view) {
    const b = box(); ctx.SRV.view = view; ctx.srvRenderJob();
    const x = text(b.innerHTML), a = x.indexOf(T('server.done.archiveTitle'));
    return { html: b.innerHTML, text: x, hero: (b.innerHTML.match(/srv-hero (\w+)/) || [])[1], safe: a < 0 ? '' : x.substring(a), left: a < 0 ? x : x.substring(0, a),
      raw: (b.innerHTML.match(/\bserver\.[a-zA-Z]+\.[a-zA-Z.]+/g) || []).length };
  }
  let c;
  c = card({ ok: true, job: J({ compared: true }), sessions: two, importSummary: clean, verify: ok2 });
  check(c.hero === 'good' && c.safe.indexOf('GOOD') > 0 && c.safe.indexOf('OTHER') > 0 && c.safe.indexOf(start('server.done.never', { host: 'tango' })) > 0, lang + ' P4 all checked and compared: green, both safe, with the warning');
  c = card({ ok: true, job: J({ verifyOk: false }), sessions: two, importSummary: imp, verify: null });
  check(c.hero === 'warn' && !c.safe && c.text.indexOf(start('server.proof.lost')) > 0 && c.text.indexOf(start('server.proof.none')) < 0, lang + ' P4 the check could not run: not green, nothing safe, the true reason');
  check(c.text.indexOf(start('server.done.never', { host: 'tango' })) < 0 && c.text.indexOf('GOOD') > 0, lang + ' P4 nothing safe: no "do not open here", the conversations are named as not checked');
  c = card({ ok: true, job: J({ verifyOk: true, phase: 'verify' }), sessions: two, importSummary: imp, verify: { ok: true, compared: false, list: [row('1111'), row('2222')] } });
  check(c.hero === 'warn' && c.safe.indexOf('GOOD') > 0 && c.safe.indexOf('OTHER') < 0 && c.left.indexOf('OTHER') > 0, lang + ' P4 "Check again" without the package: what the importer found different stays out of "safe"');
  c = card({ ok: true, job: J({ verifyOk: true, phase: 'verify' }), sessions: two, verify: { ok: true, compared: false, list: [row('1111'), row('2222')] } });
  check(c.hero === 'warn' && !c.safe, lang + ' P4 never compared and no summary of the importer: nothing is safe');
  c = card({ ok: true, job: J(), sessions: two, importSummary: clean, verify: { ok: false, compared: true, notUpdated: [], list: [row('1111'), { id: '2222', found: false, ok: false }] } });
  check(c.hero === 'warn' && c.safe.indexOf('OTHER') < 0 && c.left.indexOf(T('server.proof.rowMissing')) > 0, lang + ' P4 not found on the server: not safe, and named');
  c = card({ ok: true, job: J(), sessions: two, importSummary: clean, verify: { ok: false, compared: false, notUpdated: [], list: [row('1111', { ok: false, notCompared: true }), row('2222', { ok: false, notCompared: true })] } });
  check(c.hero === 'warn' && !c.safe, lang + ' P4 could not be compared with the package: not safe');
  c = card({ ok: true, job: J({ notUpdated: ['1111', '2222'], compared: true }), sessions: two, verify: { ok: false, compared: true, notUpdated: ['1111', '2222'], list: [row('1111', { notUpdated: true }), row('2222', { notUpdated: true })] } });
  check(!c.safe && c.text.indexOf(start('server.done.never', { host: 'tango' })) < 0, lang + ' P4 all not updated: no "Safe to archive" and no "do not open here"');
  c = card({ ok: true, job: J({ grown: ['2222'], compared: true }), sessions: two, importSummary: clean, verify: ok2 });
  check(c.hero === 'warn' && c.safe.indexOf('GOOD') > 0 && c.safe.indexOf('OTHER') < 0 && c.left.indexOf(start('server.left.grown', { n: 1 })) > 0, lang + ' P3 written to here after the package was made: orange, named, not safe');
  // The ready card.
  const R = (x) => J(Object.assign({ phase: 'prepare', state: 'ready' }, x || {}));
  c = card({ ok: true, job: R(), sessions: two, dryRunSummary: imp });
  check(c.text.indexOf(T('server.left.titleReady')) > 0 && c.text.indexOf('OTHER') > 0 && c.text.indexOf(start('server.left.differentReady', { n: 1, host: 'tango' })) > 0, lang + ' P10 ready: the title is in the future');
  c = card({ ok: true, job: R({ projects: ['Bento'] }), sessions: two, pushPlan: PUSHPLAN });
  check(c.text.indexOf(T('server.left.hereList', { n: 4 })) > 0 && c.text.indexOf(T('server.push.listTitle', { n: 4 })) < 0, lang + ' P7 box not checked: the list says that the files stay here');
  c = card({ ok: true, job: R({ projects: ['P'] }), sessions: two, pushPlan: '=== P\nENV\tP\tmain\tconf/.env\nRESULT blocked t/main' });
  check(c.text.indexOf(start('server.left.notPushed', { n: 0, b: 0 })) < 0 && c.text.indexOf(T('server.push.blocked', { n: 1, file: 'conf/.env' })) > 0 && c.html.indexOf('{file}') < 0, lang + ' P7, P9 only a blocked branch: the reason is the .env file, by name');
  c = card({ ok: true, job: R({ push: true, projects: ['P'], pushTag: 't', pushed: 0 }), sessions: two, pushReport: '=== P\nNEW\tP\twip/main\tcustomers.xlsx\nRESULT changed t/wip/main' });
  check(c.text.indexOf(start('server.push.changed', { n: 1 })) > 0 && c.text.indexOf('customers.xlsx') > 0 && c.text.indexOf(start('server.push.none')) < 0, lang + ' M2 new files after the list: not uploaded, the files are named');
  const ms = Object.assign({}, clean, { differentFiles: [{ project: 'Rook', path: 'memory/MEMORY.md' }], envDifferent: [{ project: 'Rook', path: EVIL }] });
  for (const v of [{ job: R(), dryRunSummary: ms }, { job: J(), importSummary: ms, verify: ok2 }]) {
    c = card(Object.assign({ ok: true, sessions: two }, v));
    check(c.text.indexOf('memory/MEMORY.md') > 0 && c.text.indexOf(start('server.left.envDifferent', { n: 1, host: 'tango' })) > 0 && c.html.indexOf('<img') < 0 && !c.raw, lang + ' M1 memory and .env with other content on the server are named (' + v.job.phase + ')');
  }
  // The box of the scan card.
  ctx.SRV.picked = { Rook: true }; ctx.SRV.push = true;
  let h = ctx.srvPushBox({ job: { files: true, pushPlanError: 'server.push.noBash' }, pushPlan: '' });
  check(text(h).indexOf(T('server.left.notChecked').substring(0, 30)) >= 0 && text(h).indexOf(start('server.push.noBash')) < 0 && /id="srvPush"[^>]*disabled/.test(h) && !/id="srvPush"[^>]*checked/.test(h), lang + ' P10 scan without Git Bash: "could not check", and the box cannot be checked');
  // Third review: GitHub was asked now; its answer decides the list and the column "Code (git)".
  ctx.SRV.push = false; ctx.SRV.picked = { Bento: true };
  const scanWith = (plan) => { ctx.SRV.picked = { Bento: true }; return card(Object.assign({}, scanView, { pushPlan: plan })); };
  c = scanWith('=== Bento\nCOUNT\tBento\t3\nLIST\tBento\tmain\ta.txt');
  check(c.text.indexOf(T('server.git.local', { ahead: 3, dirty: 0 })) > 0, lang + ' N1 the column shows the commits that GitHub does not have now (the exporter said 0)');
  c = scanWith('=== Bento\nRESULT unreachable Bento');
  check(c.text.indexOf(start('server.push.unreachable', { list: 'Bento' })) > 0 && c.text.indexOf(start('server.push.none')) < 0 && c.text.indexOf(T('server.git.unknown')) > 0, lang + ' N1 GitHub did not answer: said clearly, not "nothing to upload", not "all on GitHub"');
  c = scanWith('=== Bento\nRESULT behind Bento');
  check(c.text.indexOf(start('server.push.behind', { list: 'Bento' })) > 0 && c.text.indexOf(start('server.push.none')) < 0 && c.text.indexOf(T('server.git.unknown')) > 0, lang + ' newer commits could not be downloaded: said clearly, not "nothing to upload", not "all on GitHub"');
  // W5: a long list. The program sends 200 names per branch and the number of the others.
  const many = ['=== Bento', '=== Rook'];
  for (let i = 0; i < 200; i++) { many.push('LIST\tBento\twip/main\tf' + i); many.push('LIST\tRook\twip/main\tg' + i); }
  many.push('MORE\tLIST\tBento\twip/main\t29800', 'MORE\tLIST\tRook\twip/main\t5');
  ctx.SRV.picked = { Bento: true, Rook: true };
  h = ctx.srvPushBox({ job: { files: true }, pushPlan: many.join('\n') });
  check((h.match(/<li /g) || []).length === 201 && text(h).indexOf(T('server.push.listTitle', { n: 30205 })) > 0 && text(h).indexOf('+' + (30005).toLocaleString()) > 0, lang + ' W5 a list of 30205 files: 200 rows, the total and the number of the others');
  c = card({ ok: true, job: R({ projects: ['P'] }), sessions: two, pushPlan: '=== P\nRESULT skipped noorigin P\nRESULT skipped pushoff P\nRESULT skipped nocommit P/main' });
  check(c.text.indexOf(T('server.left.sk.noorigin', { what: 'P' })) > 0 && c.text.indexOf(T('server.left.sk.pushoff', { what: 'P' })) > 0 && c.text.indexOf(T('server.left.sk.nocommit', { what: 'P/main' })) > 0 && !c.raw, lang + ' N3 no origin, no commit: a line for each');
  ctx.SRV.push = false; ctx.SRV.picked = {};
}

// The connection check: Claude Code on the server, and the next step.
for (const lang of ['en', 'el']) {
  ctx.EN = JSON.parse(fs.readFileSync(path.join(root, 'locales', 'en.json'), 'utf8'));
  ctx.STR = JSON.parse(fs.readFileSync(path.join(root, 'locales', lang + '.json'), 'utf8'));
  vm.runInContext('LANG = "' + lang + '"; EN = this.EN; STR = this.STR;', ctx);
  const S = ctx.STR, base = { ok: true, host: 'tango', user: 'd', name: 'tango', os: 'Darwin', home: '/Users/d', python: '3.12.1', pythonOk: true, homeOk: true, root: '/Users/d/dev', rootExists: true, dirs: [], repos: [] };
  const show = (claude, extra) => ctx.srvTestHtml(Object.assign({}, base, extra, { claude: Object.assign({ found: true, path: '/Users/d/.local/bin/claude', version: '2.1.358', signedIn: 'yes' }, claude) }));
  const raw = (h) => /\{\w+\}/.test(h) || /\bserver\.[a-z]+\./.test(h);
  let h = show({});
  check(h.includes('v2.1.358') && h.includes(S['server.claude.yes']) && !h.includes('auth login') && !h.includes('note amber') && !raw(h), lang + ' C1 signed in: version and path, no next step');
  h = show({ signedIn: 'unknown' });
  check(h.includes(S['server.claude.unknown']) && h.includes('security unlock-keychain') && h.includes('/Users/d/.local/bin/claude auth status --text') && !h.includes('auth login') && h.includes(S['server.conn.ok'].replace('{host}', 'tango')) && !raw(h), lang + ' C2 a Mac that cannot be checked: said so, a warning, the connection is still OK');
  h = show({ signedIn: 'no' }, { os: 'Linux' });
  check(h.includes(S['server.claude.no']) && h.includes('/Users/d/.local/bin/claude auth login') && h.includes('ssh tango') && !raw(h), lang + ' C3 not signed in: the command');
  h = show({ signedIn: 'unknown' }, { os: 'Linux' });
  check(!h.includes('unlock-keychain') && h.includes('auth status --text') && !raw(h), lang + ' C4 unknown on Linux: no keychain command');
  h = show({ found: false, path: '', version: '', signedIn: 'unknown' });
  check(h.includes('curl -fsSL https://claude.ai/install.sh | bash') && !h.includes(S['server.claude.signin']) && h.includes(S['server.conn.ok'].replace('{host}', 'tango')) && !raw(h), lang + ' C5 not found: how to install, no stop');
  h = show({ path: '/tmp/<img src=x>/claude', signedIn: 'no' }, { os: 'Linux' });
  check(!h.includes('<img src=x') && h.includes('&lt;img') && h.includes('<code>claude auth login</code>'), lang + ' C6 a hostile path is escaped and does not go into the command');
  check(!ctx.srvTestHtml(base).includes('Claude Code</th>'), lang + ' C7 without the answer about Claude Code: no rows');
}

console.log('');
console.log('Passed: ' + pass + '  Failed: ' + fail);
process.exit(fail ? 1 : 0);
