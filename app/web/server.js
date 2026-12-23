/* Synedria: page "Server" - move the conversations of this computer to a central computer (a Mac
   that stays on), with the whole history. Uses the helpers of app.js. The long steps run on the
   server side in a separate process; this page reads their state every 2 seconds. */
'use strict';

var SRV = { info: null, test: null, view: null, timer: null, picked: {}, open: {}, source: 0, push: false };

var SRV_STEPS = {
  scan: ['connect', 'scan'],
  prepare: ['connect', 'push', 'export', 'copy', 'check', 'files'],
  apply: ['import', 'verify', 'files', 'cleanup'],
  verify: ['verify'],
  files: ['files'],
  cancel: ['cleanup']
};

// The steps of a job: the step "files" only when the job copies the files outside git, the step "push"
// only when the person checked the box "upload to GitHub".
function srvSteps(job) {
  return (SRV_STEPS[job.phase] || []).filter(function (s) {
    if (s === 'push') return job.files === true && job.push === true;
    return s !== 'files' || job.files === true;
  });
}

// The lines for programs of scripts/transfer/push-transfer-branches.sh, per project:
// files (LIST), more (LIST +N), env (ENV: the .env file that blocks a branch), blocked, skipped.
function srvParsePush(text) {
  var by = {}, cur = '';
  function P(n) { return by[n] || (by[n] = { files: [], more: 0, branches: [], env: [], blocked: [], skipped: [] }); }
  String(text || '').split('\n').forEach(function (ln) {
    ln = ln.replace(/\r$/, '');
    if (ln.indexOf('=== ') === 0) { cur = ln.substring(4); P(cur); return; }
    var f = ln.split('\t');
    if (f[0] === 'LIST' && f.length >= 4) {
      var x = P(f[1]);
      if (x.branches.indexOf(f[2]) < 0) x.branches.push(f[2]);
      if (/^\+\d+$/.test(f[3])) x.more += Number(f[3].substring(1)); else x.files.push({ branch: f[2], file: f.slice(3).join('\t') });
      return;
    }
    if (f[0] === 'ENV' && f.length >= 4) { P(f[1]).env.push({ branch: f[2], file: f.slice(3).join('\t') }); return; }
    var m = /^RESULT blocked (.+)$/.exec(ln);
    if (m && cur) { P(cur).blocked.push(m[1]); return; }
    m = /^RESULT skipped (nogit|stash|detached|big) (.+)$/.exec(ln);
    if (m && cur) P(cur).skipped.push({ why: m[1], what: m[2] });
  });
  return by;
}

// The same, only for the given project names (all when the list is empty).
function srvPushFor(text, names) {
  var by = srvParsePush(text), out = { files: [], more: 0, branches: 0, env: [], blocked: 0, skipped: [] };
  Object.keys(by).forEach(function (n) {
    if (names && names.length && names.indexOf(n) < 0) return;
    var x = by[n];
    x.files.forEach(function (f) { out.files.push({ project: n, branch: f.branch, file: f.file }); });
    out.more += x.more; out.branches += x.branches.length; out.blocked += x.blocked.length;
    x.env.forEach(function (e) { out.env.push({ project: n, branch: e.branch, file: e.file }); });
    x.skipped.forEach(function (k) { out.skipped.push({ project: n, why: k.why, what: k.what }); });
  });
  return out;
}

// A list of files that go (or would go) to GitHub, closed: project, branch, file.
function srvPushList(L, key, more) {
  if (!L.files.length && !L.env.length) return '';
  return '<details class="more" data-k="' + key + '"' + (SRV.open[key] ? ' open' : '') + '><summary>' + ic('chevron') + esc(t('server.push.listTitle', { n: L.files.length + L.more })) + '</summary><ul class="steps">' +
    L.env.map(function (e) { return '<li class="small-t mono">' + pill('p-wn', t('server.push.envPill')) + ' ' + esc(e.project + ' \u00b7 ' + e.branch + ' \u00b7 ' + e.file) + '</li>'; }).join('') +
    L.files.map(function (f) { return '<li class="small-t mono">' + esc(f.project + ' \u00b7 ' + f.branch + ' \u00b7 ' + f.file) + '</li>'; }).join('') +
    (L.more ? '<li class="small-t muted">+' + esc(String(L.more)) + '</li>' : '') + '</ul></details>' + (more || '');
}

function srvPollStop() { if (SRV.timer) { clearTimeout(SRV.timer); SRV.timer = null; } }

function srvPoll() {
  srvPollStop();
  SRV.timer = setTimeout(function () {
    if (currentTab() !== 'server') { srvPollStop(); loaded.server = false; return; }
    srvLoadJob();
  }, 2000);
}

function srvLoadJob() {
  var wasRunning = !!(SRV.view && SRV.view.job && SRV.view.job.state === 'running');
  return api('GET', '/api/server/job').then(function (r) {
    // A missed answer while a job runs (the worker was writing its state): keep the card, ask again.
    if ((!r.ok || !r.job) && wasRunning) { srvPoll(); return; }
    if (!r.ok) { $('#srvJob').innerHTML = errorBox(serverError(r)); return; }
    SRV.view = r;
    srvRenderJob();
    if (r.job && r.job.state === 'running') srvPoll();
  });
}

TABS.server = function (el) {
  srvPollStop();
  el.innerHTML = pageHead('server', t('tab.server'), t('ui.h.server'), th('server.lead'), '') +
    '<div id="srvConnCard">' + skCard(3) + '</div><div id="srvJob" class="section">' + skCard(4) + '</div>';
  el.onclick = srvClick;
  // Remember which "details" boxes are open: the card is drawn again every 2 seconds while a job runs.
  el.addEventListener('toggle', function (e) {
    var k = e.target && e.target.getAttribute && e.target.getAttribute('data-k');
    if (k) SRV.open[k] = e.target.open;
  }, true);
  el.onchange = function (e) {
    var cb = e.target.closest('input[data-pick]');
    if (cb) { SRV.picked[cb.getAttribute('data-pick')] = cb.checked; srvUpdatePickButton(); }
    var rb = e.target.closest('input[name="srvSrc"]');
    if (rb && rb.checked) SRV.source = Number(rb.value) || 1;
    if (e.target && e.target.id === 'srvPush') SRV.push = !!e.target.checked;
  };
  api('GET', '/api/server').then(function (r) {
    if (!r.ok) { $('#srvConnCard').innerHTML = errorBox(serverError(r)); return; }
    SRV.info = r;
    srvRenderConn();
    srvLoadJob();
  });
};

/* ---------- connection card ---------- */

function srvRenderConn() {
  var r = SRV.info, s = r.settings || {};
  var h = '<div class="card"><div class="card-head"><span class="tile">' + ic('server') + '</span><div><h3>' + esc(t('server.conn.title')) + '</h3><p>' + th('server.conn.lead') + '</p></div></div>';
  if (!r.sshFound) h += note('warn', th('server.err.noSsh'));
  h += '<label class="field"><span>' + esc(t('server.conn.host')) + '</span><input type="text" id="srvHost" class="mono" spellcheck="false" placeholder="myserver" value="' + esc(s.host || '') + '">' +
    '<small class="hint">' + th('server.conn.hostHelp') + '</small></label>' +
    '<div class="actions" style="margin-top:0"><button type="button" class="btn btn-primary" id="srvTest">' + ic('plug') + '<span>' + esc(t('server.conn.test')) + '</span></button></div>' +
    '<div id="srvTestOut">' + (SRV.test ? srvTestHtml(SRV.test) : '') + '</div>' +
    '<details class="more"><summary>' + ic('chevron') + esc(t('server.conn.advanced')) + '</summary><div style="margin-top:12px">' +
    '<label class="field"><span>' + esc(t('server.conn.codeRoot')) + '</span><input type="text" id="srvRoot" class="mono" spellcheck="false" placeholder="/Users/name/dev" value="' + esc(s.codeRoot || '') + '"><small class="hint">' + th('server.conn.codeRootHelp') + '</small></label>' +
    '<label class="field"><span>' + esc(t('server.conn.transferDir')) + '</span><input type="text" id="srvXfer" class="mono" spellcheck="false" placeholder="/Users/name/synedria-transfer" value="' + esc(s.transferDir || '') + '"><small class="hint">' + th('server.conn.transferDirHelp') + '</small></label>' +
    '<h4 class="srv-h4">' + esc(t('server.conn.secondTitle')) + '</h4><p class="muted small-t mt0">' + th('server.conn.secondLead') + '</p>' +
    '<label class="field"><span>' + esc(t('server.conn.source2')) + '</span><input type="text" id="srvSrc2" class="mono" spellcheck="false" placeholder="P:\\Projects" value="' + esc(s.source2 || '') + '"><small class="hint">' + th('server.conn.source2Help') + '</small></label>' +
    '<label class="field"><span>' + esc(t('server.conn.target2')) + '</span><input type="text" id="srvTgt2" class="mono" spellcheck="false" placeholder="~/pCloud Drive/Projects" value="' + esc(s.target2 || '') + '"><small class="hint">' + th('server.conn.target2Help') + '</small></label>' +
    '<label class="field"><span>' + esc(t('server.conn.startUrl')) + '</span><input type="text" id="srvUrl" class="mono" spellcheck="false" placeholder="https://claude.ai/code" value="' + esc(s.startUrl || '') + '"><small class="hint">' + th('server.conn.startUrlHelp') + '</small></label>' +
    '<p class="muted small-t mt0">' + t('server.conn.sourceRoot', { root: r.sourceRoot }) + '</p></div></details></div>';
  $('#srvConnCard').innerHTML = h;
}

function srvTestHtml(x) {
  if (!x.ok) {
    return note('warn', th(x.message ? x.message.key : 'server.err.connect', (x.message && x.message.vars) || {}) +
      (x.detail ? '<details class="more"><summary>' + ic('chevron') + esc(t('server.details')) + '</summary><pre class="srv-pre">' + esc(x.detail) + '</pre></details>' : ''));
  }
  var rows = [
    [t('server.conn.computer'), esc(x.user + '@' + x.name) + ' · ' + esc(x.os)],
    [t('server.conn.home'), '<code>' + esc(x.home) + '</code>'],
    [t('server.conn.python'), x.pythonOk ? esc(x.python) : '<span class="pill p-wn">' + esc(x.python || t('server.conn.missing')) + '</span>'],
    [t('server.conn.root'), '<code>' + esc(x.root) + '</code> · ' + (x.rootExists ? esc(t('server.conn.dirs', { n: arr(x.dirs || x.repos).length, git: arr(x.repos).length })) : '<span class="pill p-wn">' + esc(t('server.conn.missing')) + '</span>')]
  ];
  if (x.second) {
    var y = x.second, st;
    if (y.rootDenied) st = '<span class="pill p-am" title="' + esc(tt('server.conn.deniedHint')) + '">' + esc(t('server.conn.denied')) + '</span>';
    else if (y.rootExists) st = esc(t('server.conn.nDirs', { n: y.dirs }));
    else st = '<span class="pill p-wn">' + esc(t('server.conn.missing')) + '</span>';
    rows.push([t('server.conn.second'), '<code>' + esc(y.source) + '</code> → <code>' + esc(y.root) + '</code> · ' + st]);
  }
  var ok = x.pythonOk && x.rootExists && x.homeOk;
  return (ok ? note('ok', t('server.conn.ok', { host: x.host })) : note('amber', th(x.pythonOk ? 'server.err.root' : 'server.err.python'))) +
    '<div class="tbl-wrap" style="margin-top:10px"><table class="tbl"><tbody>' +
    rows.map(function (r) { return '<tr><th scope="row">' + esc(r[0]) + '</th><td>' + r[1] + '</td></tr>'; }).join('') + '</tbody></table></div>';
}

function srvTest(btn) {
  var host = ($('#srvHost').value || '').trim();
  var body = {
    host: host, codeRoot: ($('#srvRoot').value || '').trim(), transferDir: ($('#srvXfer').value || '').trim(),
    source2: ($('#srvSrc2').value || '').trim(), target2: ($('#srvTgt2').value || '').trim(), startUrl: ($('#srvUrl').value || '').trim()
  };
  busy(btn, true);
  // Save first (the test of the server uses the saved roots), then test.
  api('POST', '/api/server/settings', body).then(function (s) {
    if (!s.ok) { busy(btn, false); $('#srvTestOut').innerHTML = errorBox(serverError(s)); return; }
    SRV.info.settings = s.settings;
    return api('GET', '/api/server').then(function (g) {
      if (g && g.ok) SRV.info.sources = g.sources;
      return api('POST', '/api/server/test', { host: host });
    }).then(function (x) {
      busy(btn, false);
      SRV.test = x;
      $('#srvTestOut').innerHTML = srvTestHtml(x);
      if (x.ok) srvRenderJob();
    });
  });
}

/* ---------- the job card ---------- */

function srvStepsHtml(job) {
  var steps = srvSteps(job);
  var cur = steps.indexOf(job.step);
  return '<ol class="srv-steps">' + steps.map(function (s, i) {
    var st = 'todo';
    if (job.state === 'running') st = i < cur ? 'done' : (i === cur ? 'now' : 'todo');
    else if (job.state === 'failed') st = i < cur ? 'done' : (i === cur ? 'fail' : 'todo');
    else st = 'done';
    var icon = { done: 'check-circle', now: 'refresh', fail: 'alert', todo: 'circle' }[st];
    return '<li class="st-' + st + '">' + ic(icon) + '<span>' + esc(t('server.step.' + s)) + '</span></li>';
  }).join('') + '</ol>';
}

function srvReport(titleKey, text) {
  if (!text) return '';
  var k = titleKey.replace(/^server\./, '');
  return '<details class="more" data-k="' + esc(k) + '"' + (SRV.open[k] ? ' open' : '') + '><summary>' + ic('chevron') + esc(t(titleKey)) + '</summary><pre class="srv-pre">' + esc(text) + '</pre></details>';
}

function srvCard(icon, title, body) {
  return '<div class="card"><div class="card-head"><span class="tile">' + ic(icon) + '</span><div><h3>' + esc(title) + '</h3></div></div>' + body + '</div>';
}

function srvBtn(id, icon, label, primary, danger) {
  return '<button type="button" class="btn' + (primary ? ' btn-primary' : '') + (danger ? ' btn-danger' : '') + '" id="' + id + '">' + ic(icon) + '<span>' + esc(label) + '</span></button>';
}

// "From where": the code folder of this computer, or the cloud drive folder (only when it is set).
function srvSourceLabel(x) {
  return x.source + ' → ' + (x.target || '~/dev');
}
function srvSourcePick() {
  var L = arr(SRV.info && SRV.info.sources);
  if (L.length < 2) return '';
  if (!L.some(function (x) { return x.id === SRV.source; })) SRV.source = L[0].id;
  return '<fieldset class="srv-src"><legend>' + esc(t('server.src.title')) + '</legend>' + L.map(function (x) {
    return '<label class="srv-src-opt"><input type="radio" name="srvSrc" value="' + esc(String(x.id)) + '"' + (x.id === SRV.source ? ' checked' : '') + '> ' +
      ic(x.cloud ? 'cloud' : 'folder') + ' <span class="mono small-t">' + esc(srvSourceLabel(x)) + '</span>' +
      (x.cloud ? ' <span class="muted small-t">' + esc(t('server.src.cloudNote')) + '</span>' : '') + '</label>';
  }).join('') + '</fieldset>';
}

function srvRenderJob() {
  var box = $('#srvJob');
  if (!box || !SRV.view) return;
  var v = SRV.view, job = v.job;
  var hasHost = SRV.info && SRV.info.settings && SRV.info.settings.host;
  if (!SRV.source) SRV.source = (job && job.source) || 1;
  var startBtn = srvSourcePick() + '<div class="actions">' + srvBtn('srvScan', 'search', t('server.scan.btn'), true) + '</div>';
  if (!hasHost) { box.innerHTML = srvCard('computers', t('server.scan.title'), '<p class="muted">' + esc(t('server.scan.needHost')) + '</p>'); return; }
  if (!job) { box.innerHTML = srvCard('computers', t('server.scan.title'), '<p>' + th('server.scan.lead') + '</p>' + startBtn); return; }

  var h = '';
  if (job.state === 'running') {
    h = '<p>' + esc(t('server.running.' + job.phase)) + '</p>' + srvStepsHtml(job) +
      '<p class="muted small-t">' + esc(t('server.running.note')) + '</p>' + srvReport('server.log', v.log);
    box.innerHTML = srvCard('refresh', t('server.title.' + job.phase), h);
    return;
  }
  if (job.state === 'failed') {
    h = note('warn', th(job.error || 'server.err.unexpected', { host: job.host })) + srvStepsHtml(job) +
      (job.detail ? '<details class="more" open><summary>' + ic('chevron') + esc(t('server.details')) + '</summary><pre class="srv-pre">' + esc(job.detail) + '</pre></details>' : '') +
      srvReport('server.report.dryRun', v.dryRunReport) + srvReport('server.report.import', v.importReport) + srvReport('server.log', v.log) +
      (v.needsCleanup ? note('amber', th('server.err.cleanFirst')) : '') +
      '<div class="actions">' +
      (job.phase === 'apply' ? srvBtn('srvApply', 'refresh', t('server.apply.again'), true) : '') +
      (job.phase === 'verify' ? srvBtn('srvVerify', 'refresh', t('server.verify.btn'), true) : '') +
      (job.phase === 'files' ? srvBtn('srvFiles', 'refresh', t('server.files.again'), true) : '') +
      (v.needsCleanup ? srvBtn('srvCancel', 'x', t('server.cancel.btn'), job.phase !== 'apply' && job.phase !== 'files') : srvBtn('srvScan', 'search', t('server.scan.again'), true)) + '</div>';
    box.innerHTML = srvCard('alert', t('server.title.failed'), h);
    return;
  }
  if (job.phase === 'scan' && job.state === 'done') { box.innerHTML = srvScanHtml(v); srvUpdatePickButton(); return; }
  if (job.phase === 'prepare' && job.state === 'ready') {
    var n = arr(v.sessions).length;
    h = note('ok', th('server.ready.ok', { n: n, host: job.host })) + srvCleanupNote(job) + srvNotMovedHtml(v, job, false) +
      '<p>' + th('server.ready.lead') + '</p>' + srvSessionsHtml(v.sessions, false) +
      srvPushHtml(v, job) + srvFilesHtml(v, job, false) +
      srvReport('server.report.dryRun', v.dryRunReport) + srvReport('server.report.export', v.exportReport) +
      '<div class="actions">' + srvBtn('srvApply', 'arrow-right', t('server.apply.btn'), true) + srvBtn('srvCancel', 'x', t('server.cancel.btn')) + '</div>';
    box.innerHTML = srvCard('check-circle', t('server.title.ready'), h);
    return;
  }
  if ((job.phase === 'apply' || job.phase === 'verify' || job.phase === 'files') && job.state === 'done') {
    // "Safe to archive" holds only the conversations that are on the server with every message of this computer.
    var safe = srvSafeSessions(v, job);
    h = srvProofHtml(v, job) + srvNotMovedHtml(v, job, true) +
      note('amber', th('server.done.never', { host: job.host })) +
      (job.remoteLeft ? note('amber', th('server.done.remoteLeft', { dir: job.remoteDir })) : '') +
      srvPushHtml(v, job) + srvFilesHtml(v, job, true) +
      '<h4 class="srv-h4">' + esc(t('server.done.archiveTitle')) + '</h4><p class="muted small-t mt0">' + th('server.done.archiveLead') + '</p>' +
      srvArchiveCount(safe) +
      '<p class="muted small-t mt0">' + th('server.cont.lead', { host: job.host }) + '</p>' +
      srvSessionsHtml(safe, true, v.verify, job) + srvReport('server.report.import', v.importReport) + srvReport('server.log', v.log) +
      (v.needsCleanup ? '' : srvSourcePick()) +
      '<div class="actions">' + srvBtn('srvVerify', 'check-circle', t('server.verify.btn')) +
      (job.files === true && !v.needsCleanup ? srvBtn('srvFiles', 'refresh', t('server.files.again')) : '') +
      (v.needsCleanup ? srvBtn('srvCancel', 'x', t('server.cancel.btn'), true) : srvBtn('srvScan', 'search', t('server.scan.next'), true)) + '</div>';
    box.innerHTML = '<div class="card srv-done">' + h + '</div>';
    return;
  }
  // cancelled, or a finished cleanup
  box.innerHTML = srvCard('computers', t('server.scan.title'), note('', esc(t('server.cancelled'))) + startBtn);
}

// The moved conversations without those that the server has only in an older copy.
function srvSafeSessions(v, job) {
  var S = srvStaleIds(v, job);
  return arr(v.sessions).filter(function (s) { return !S[s.id]; });
}

// One visible section "What was NOT transferred" on the ready card and on the done card. Every item is a
// fact with a number; the section is not shown when there is nothing to say.
function srvNotMovedHtml(v, job, done) {
  var items = [];
  // E: conversations that are in no project of the source folder (opened in the folder itself, or outside it).
  var nm = srvNotMovedLine(v.notMoved);
  if (nm) items.push(nm);
  // Before the transfer: conversations that the server has already with other content (the test import
  // says so); they are not updated. After it, the check on the server names them (below).
  var S0 = v.dryRunSummary;
  if (!done && S0 && arr(S0.differentConversations).length) {
    var ids = arr(S0.differentConversations), byId = {};
    arr(v.sessions).forEach(function (s) { byId[s.id] = s; });
    items.push(th('server.left.differentReady', { n: ids.length, host: job.host }) + '<ul class="steps">' + ids.map(function (id) {
      var s = byId[id] || { id: id };
      return '<li class="small-t">' + esc(s.title || t('sessions.noTitle')) + (s.project ? ' <span class="muted">(' + esc(s.project) + ')</span>' : '') + ' <span class="mono muted">' + esc(id) + '</span></li>';
    }).join('') + '</ul>');
  }
  // New 2: .env files that are not placed (the project folder is missing on the server, ...).
  var SE = done ? (v.importSummary || v.dryRunSummary) : v.dryRunSummary;
  arr(SE && SE.envNotPlaced).forEach(function (e) {
    var k = { 'no project folder': 'server.left.envNoFolder', 'other git origin': 'server.left.envOrigin', 'link': 'server.left.envLink' }[e.why];
    if (k) items.push(th(k, { n: Number(e.n) || 0, project: e.project, folder: e.folder || '', host: job.host }));
  });
  // A and New 1: work that is only on this computer and did not go to GitHub.
  if (job.files === true) {
    var L = srvPushFor(job.push === true ? v.pushReport : v.pushPlan, arr(job.projects));
    if (job.push !== true && (L.files.length || L.env.length)) {
      items.push(th('server.left.notPushed', { n: L.files.length + L.more, b: L.branches }) + srvPushList(L, 'leftPushList'));
    }
    if (job.push === true && L.blocked) items.push(th('server.push.blocked', { n: L.blocked }));
    // The box was not checked and the check itself could not run (no Git Bash, an error): say so.
    if (job.push !== true && job.pushPlanError) items.push(th('server.left.notChecked'));
    if (L.skipped.length) {
      items.push(th('server.left.skipped', { n: L.skipped.length }) + '<ul class="steps">' + L.skipped.map(function (k) {
        return '<li class="small-t">' + esc(srvSkippedText(k)) + '</li>';
      }).join('') + '</ul>');
    }
  }
  if (done) {
    var S = srvStaleIds(v, job);
    var stale = arr(v.sessions).filter(function (s) { return S[s.id]; });
    var n = Object.keys(S).length;
    if (n) {
      items.push(th('server.left.stale', { n: n, host: job.host }) +
        '<ul class="steps">' + (stale.length ? stale : Object.keys(S).map(function (id) { return { id: id }; })).map(function (s) {
          return '<li class="small-t">' + esc(s.title || t('sessions.noTitle')) + (s.project ? ' <span class="muted">(' + esc(s.project) + ')</span>' : '') + ' <span class="mono muted">' + esc(s.id) + '</span></li>';
        }).join('') + '</ul>');
    }
  }
  if (!items.length) return '';
  return '<div class="srv-left"><h4 class="srv-h4">' + esc(t('server.left.title')) + '</h4>' +
    items.map(function (x) { return note('amber', x); }).join('') + '</div>';
}

// "Not transferred: N conversations: M in the folder itself, K in other folders" ('' when there are none).
function srvNotMovedLine(nm) {
  if (!nm) return '';
  var m = Number(nm.rootSessions) || 0, k = Number(nm.otherSessions) || 0;
  if (!m && !k) return '';
  return th('server.left.outside', { n: m + k, m: m, k: k, root: nm.root || '' });
}

// One line of the work that the upload script does not check or upload (RESULT skipped ...).
function srvSkippedText(k) {
  var w = String(k.what || ''), num = '';
  var m = /^(.*) (\d+)$/.exec(w);
  if (m && (k.why === 'stash' || k.why === 'detached')) { w = m[1]; num = m[2]; }
  return t('server.left.sk.' + k.why, { what: w, n: Number(num) || 0, project: k.project }, true);
}

// cleanupPeriodDays of the server below 365 (or not set): Claude Code there can delete the moved
// conversations. Only a warning; Synedria does not change the setting.
function srvCleanupNote(job) {
  var c = job.cleanup;
  if (!c) return '';
  if (/^-?\d+$/.test(c)) return Number(c) >= 365 ? '' : note('warn', th('server.cleanup.low', { days: c }));
  return note('warn', th(c === 'missing' || c === 'nofile' ? 'server.cleanup.unset' : 'server.cleanup.unknown'));
}

// The ids of the conversations that the server had already from an earlier move and that did NOT get the
// newer messages of this computer (verify-transfer.py --package, kept in the job for a later check).
function srvStaleIds(v, job) {
  var S = {};
  arr(job && job.notUpdated).forEach(function (id) { if (id) S[id] = true; });
  arr(v && v.verify && v.verify.list).forEach(function (x) { if (x && x.notUpdated) S[x.id] = true; });
  return S;
}

// The proof that the move worked: what the server itself said after the import (verify-transfer.py).
function srvProofHtml(v, job) {
  var V = v.verify, L = V ? arr(V.list) : [];
  var lines = 0, bad = 0, okN = 0;
  var S = srvStaleIds(v, job), staleN = Object.keys(S).length;
  L.forEach(function (x) { lines += Number(x.lines) || 0; bad += Number(x.bad) || 0; if (x.ok) okN++; });
  var good = !!(V && okN === L.length && L.length && !staleN);
  // Orange, not green: some conversations are on the server only in an older copy.
  var stale = !!(V && okN === L.length && staleN);
  var cls = good ? 'good' : (V ? 'warn' : 'plain');
  var title = good ? 'server.proof.title' : (stale ? 'server.proof.titleStale' : (V ? 'server.proof.titleWarn' : 'server.title.done'));
  var lead = good ? th('server.proof.lead', { host: job.host }) : (stale ? th('server.proof.leadStale', { n: staleN, host: job.host }) :
    (V ? th('server.proof.leadWarn', { n: L.length - okN }) : th('server.proof.none')));
  var head = '<div class="srv-hero ' + cls + '"><span class="srv-hero-ic">' + ic(good ? 'check-circle' : (V ? 'alert' : 'check')) + '</span><div>' +
    '<h3>' + esc(t(title, { host: job.host })) + '</h3>' + '<p>' + lead + '</p></div></div>';
  if (!V) return head;
  function stat(n, label, cls) { return '<div class="stat"><span class="tile ' + (cls || 't-ok') + '">' + ic(cls === 't-am' ? 'alert' : 'check') + '</span><div><b>' + esc(String(n)) + '</b><span>' + esc(label) + '</span></div></div>'; }
  return head + '<div class="stats srv-stats">' +
    stat(okN + ' / ' + L.length, t('server.proof.sessions')) +
    stat(lines.toLocaleString(), t('server.proof.lines')) +
    stat(bad, t('server.proof.bad'), bad ? 't-am' : 't-ok') +
    (staleN ? stat(staleN, t('server.proof.stale', { n: staleN }), 't-am') : '') + '</div>' +
    '<p class="muted small-t">' + esc(t('server.proof.when', { when: fmtDate(job.verifiedAt || job.endedAt) })) + '</p>';
}

function srvScanHtml(v) {
  var sc = v.scan;
  if (!sc) return srvCard('alert', t('server.title.failed'), note('warn', th('server.err.export')) + srvReport('server.log', v.log));
  var P = arr(sc.projects);
  var h = '<p>' + th('server.scan.choose') + '</p>';
  if (sc.source && sc.target) h += '<p class="muted small-t mt0">' + th('server.scan.from', { from: sc.source.root || '', to: sc.target.root || '' }) + '</p>';
  if (sc.cloud) h += note('', th(sc.rootDenied ? 'server.scan.cloudDenied' : 'server.scan.cloud'));
  var nmLine = srvNotMovedLine(v.notMoved);
  if (nmLine) h += note('amber', nmLine);
  if (!P.length) h += emptyState('computers', t('ui.empty.title'), t(nmLine ? 'server.scan.noneInProjects' : 'server.scan.none'));
  else {
    h += '<div class="tbl-wrap"><table class="tbl srv-tbl"><thead><tr><th></th><th>' + esc(t('server.col.project')) + '</th><th>' + esc(t('server.col.sessions')) + '</th><th>' +
      esc(t('server.col.git')) + '</th><th>' + esc(t('server.col.server')) + '</th></tr></thead><tbody>';
    P.forEach(function (p) {
      var gitPill;
      if (!p.git) gitPill = pill('p-am', t('server.git.none'));
      else if (p.ahead < 0 || p.dirty < 0) gitPill = pill('p-am', t('server.git.unknown'));
      else if (p.ahead > 0 || p.dirty > 0) gitPill = '<span class="pill p-wn" title="' + esc(tt('server.git.localHint')) + '">' + esc(t('server.git.local', { ahead: p.ahead, dirty: p.dirty })) + '</span>';
      else gitPill = pill('p-ok', t('server.git.ok'));
      var srvPill = {
        ready: pill('p-ok', t('server.on.ready')),
        missing: '<span class="pill p-am" title="' + esc(tt('server.on.missingHint')) + '">' + esc(t('server.on.missing')) + '</span>',
        otherOrigin: pill('p-wn', t('server.on.otherOrigin')),
        noGit: '<span class="pill p-am" title="' + esc(tt('server.on.noGitHint')) + '">' + esc(t('server.on.noGit')) + '</span>',
        cloud: '<span class="pill p-ok" title="' + esc(tt('server.on.cloudHint')) + '">' + esc(t('server.on.cloud')) + '</span>'
      }[p.onServer] || '';
      var dis = p.sessions === 0 && !p.env;
      var checked = SRV.picked[p.name] === true;
      h += '<tr><td><input type="checkbox" data-pick="' + esc(p.name) + '"' + (checked ? ' checked' : '') + (dis ? ' disabled' : '') + ' aria-label="' + esc(p.name) + '"></td>' +
        '<td><b>' + esc(p.name) + '</b><div class="muted small-t mono">' + esc(p.path) + ' → ' + esc(p.targetPath) + '</div></td>' +
        '<td>' + esc(t('sessions.nSessions', { n: p.sessions })) + '<div class="muted small-t">' + esc(fmtSize(p.bytes)) +
        (p.worktreeSessions ? ' · ' + esc(t('server.worktrees', { n: p.worktreeSessions })) : '') + (p.env ? ' · .env ' + p.env : '') + '</div></td>' +
        '<td>' + gitPill + '</td><td>' + srvPill + '</td></tr>';
    });
    h += '</tbody></table></div>';
  }
  var W = arr(sc.warnings);
  if (W.length) h += '<details class="more"><summary>' + ic('chevron') + esc(t('server.warnings', { n: W.length })) + '</summary><ul class="steps">' + W.map(function (w) { return '<li class="small-t">' + esc(w) + '</li>'; }).join('') + '</ul></details>';
  h += srvReport('server.report.export', v.exportReport);
  h += srvPushBox(v);
  h += srvSourcePick() + '<div class="actions">' + srvBtn('srvPrepare', 'arrow-right', t('server.prepare.btn'), true) + srvBtn('srvScan', 'refresh', t('server.scan.again')) + '</div>' +
    '<p class="muted small-t">' + th('server.prepare.note') + '</p>';
  return srvCard('computers', t('server.title.scan'), h);
}

// The box "upload to GitHub" (closed by default) with the list of files that would go, from a dry run of
// the same script. Only for the code folder of this computer (a cloud source copies no code).
function srvPushBox(v) {
  var job = v.job || {};
  if (job.cloud === true || job.files === false) return '';
  var names = Object.keys(SRV.picked).filter(function (k) { return SRV.picked[k]; });
  var L = srvPushFor(v.pushPlan, names);
  var h = '<h4 class="srv-h4">' + esc(t('server.push.boxTitle')) + '</h4>' +
    '<label class="check"><input type="checkbox" id="srvPush"' + (SRV.push === true ? ' checked' : '') + '><span>' + esc(t('server.push.box')) + '</span></label>' +
    '<p class="muted small-t mt0">' + th('server.push.boxHint') + '</p>';
  if (job.pushPlanError) h += note('amber', th(job.pushPlanError, { tag: '' }));
  else if (!names.length) h += '<p class="muted small-t mt0">' + esc(t('server.push.pickFirst')) + '</p>';
  else if (!L.files.length && !L.env.length) h += '<p class="muted small-t mt0">' + th('server.push.none') + '</p>';
  if (L.env.length) h += note('amber', th('server.push.blocked', { n: L.blocked }));
  return '<div id="srvPushBox">' + h + srvPushList(L, 'pushPlanList') + '</div>';
}

function srvUpdatePickButton() {
  var b = $('#srvPrepare');
  if (!b) return;
  var n = Object.keys(SRV.picked).filter(function (k) { return SRV.picked[k]; }).length;
  b.disabled = !n;
  b.querySelector('span').textContent = n ? t('server.prepare.btnN', { n: n }) : t('server.prepare.btn');
  // The list next to the box follows the projects that are picked.
  var pb = $('#srvPushBox');
  if (pb && SRV.view) pb.outerHTML = srvPushBox(SRV.view);
}

// Work that was only on this computer and went to GitHub (branches transfer/..., never main) in the prepare step.
// Only when the person checked the box; without it the section "What was NOT transferred" says what stayed here.
function srvPushHtml(v, job) {
  if (job.files !== true || job.push !== true || (!job.pushTag && !job.pushError)) return '';
  var n = (Number(job.pushed) || 0) + (Number(job.pushKept) || 0);
  var L = srvPushFor(v.pushReport, arr(job.projects));
  var h = '<h4 class="srv-h4">' + esc(t('server.push.title')) + '</h4>';
  if (job.pushError) h += note('amber', th(job.pushError, { tag: job.pushTag || '' }));
  if (n) h += note('ok', th('server.push.ok', { n: n, tag: job.pushTag || '' }));
  else if (!job.pushError && !L.blocked) h += '<p class="muted small-t mt0">' + th('server.push.none') + '</p>';
  // Branches blocked by a .env file: named in "What was NOT transferred"; the list below shows the file.
  return h + srvPushList(L, 'pushList') + srvReport('server.report.push', v.pushReport);
}

// The files outside git: what the server lacks (ready card) or what was copied (done card).
function srvFilesHtml(v, job, done) {
  if (job.files !== true) {
    return job.cloud ? '<h4 class="srv-h4">' + esc(t('server.files.title')) + '</h4>' + note('', th('server.files.cloud')) : '';
  }
  var R = done ? v.filesResult : null, P = v.filesPlan;
  var h = '<h4 class="srv-h4">' + esc(t('server.files.title')) + '</h4><p class="muted small-t mt0">' + th('server.files.lead') + '</p>';
  if (job.filesError) h += note('amber', th(job.filesError));
  if (done && R) {
    h += R.ok ? note('ok', th('server.files.resultOk')) : note('amber', th('server.files.resultWarn'));
    h += '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>' + esc(t('server.col.project')) + '</th><th>' + esc(t('server.files.colPlaced')) + '</th><th>' +
      esc(t('server.files.colSide')) + '</th><th>' + esc(t('server.files.colSame')) + '</th><th>' + esc(t('server.files.colProblems')) + '</th></tr></thead><tbody>' +
      arr(R.projects).map(function (p) {
        var c = p.counts || {}, b = p.bytes || {};
        var bad = (c.missing || 0) + (c.error || 0) + (c.changed || 0) + (c.unsafe || 0) + (p.unreadable || 0);
        return '<tr><td><b>' + esc(p.name) + '</b><div class="muted small-t mono">' + esc(p.target) + '</div></td>' +
          '<td>' + esc(String(c.placed || 0)) + (b.placed ? ' <span class="muted small-t">' + esc(fmtSize(b.placed)) + '</span>' : '') + '</td>' +
          '<td>' + esc(String(c.side || 0)) + (c.side ? '<div class="muted small-t mono">' + esc(p.side) + '</div>' : '') + '</td>' +
          '<td>' + esc(String(c.same || 0)) + '</td>' +
          '<td>' + (bad ? '<span class="pill p-wn">' + esc(String(bad)) + '</span>' + (p.unreadable ? '<div class="small-t">' + esc(t('server.files.unreadable', { n: p.unreadable })) + '</div>' : '') + srvFileProblems(p) : pill('p-ok', '0')) + '</td></tr>';
      }).join('') + '</tbody></table></div>';
    return h;
  }
  if (!P) return h + (done ? '' : '<p class="muted small-t">' + esc(t('server.files.noPlan')) + '</p>');
  if (done) h += note('amber', th('server.files.notCopied'));
  h += '<div class="tbl-wrap"><table class="tbl"><thead><tr><th>' + esc(t('server.col.project')) + '</th><th>' + esc(t('server.files.colNew')) + '</th><th>' +
    esc(t('server.files.colSide')) + '</th><th>' + esc(t('server.files.colSame')) + '</th></tr></thead><tbody>' +
    arr(P.projects).map(function (p) {
      var c = p.counts || {}, b = p.bytes || {};
      var side = (c.differs || 0) + (c.noFolder || 0) + (c.denied || 0) + (c.linked || 0);
      var notes = [];
      if (p.folder === 'noFolder') notes.push(t('server.files.noFolder'));
      if (p.folder === 'denied') notes.push(t('server.files.denied'));
      if (arr(p.nested).length) notes.push(t('server.files.nested', { list: arr(p.nested).join(', ') }));
      if (p.envLeftOut) notes.push(t('server.files.env', { n: p.envLeftOut }));
      if (c.unsafe) notes.push(t('server.files.unsafe', { n: c.unsafe }));
      if (p.unreadable) notes.push(t('server.files.unreadable', { n: p.unreadable }));
      if (p.links) notes.push(t('server.files.links', { n: p.links }));
      var sample = arr(p.sample);
      return '<tr><td><b>' + esc(p.name) + '</b><div class="muted small-t mono">' + esc(p.target) + '</div>' +
        notes.map(function (n) { return '<div class="small-t">' + esc(n) + '</div>'; }).join('') +
        (sample.length ? '<details class="more"><summary>' + ic('chevron') + esc(t('server.files.sample', { n: sample.length })) + '</summary><ul class="steps">' +
          sample.map(function (f) { return '<li class="small-t mono">' + esc(f.rel) + ' <span class="muted">' + esc(fmtSize(f.bytes)) + ' · ' + esc(t('server.files.st.' + f.status)) + '</span></li>'; }).join('') + '</ul></details>' : '') + '</td>' +
        '<td>' + esc(String(c.new || 0)) + (b.new ? ' <span class="muted small-t">' + esc(fmtSize(b.new)) + '</span>' : '') + '</td>' +
        '<td>' + esc(String(side)) + (side ? '<div class="muted small-t mono">' + esc(p.side) + '</div>' : '') + '</td>' +
        '<td>' + esc(String(c.same || 0)) + '</td></tr>';
    }).join('') + '</tbody></table></div>';
  return h;
}

function srvFileProblems(p) {
  var L = arr(p.problems);
  if (!L.length) return '';
  return '<details class="more"><summary>' + ic('chevron') + esc(t('server.details')) + '</summary><ul class="steps">' +
    L.map(function (x) { return '<li class="small-t mono">' + esc(x.rel) + ' <span class="muted">' + esc(t('server.files.why.' + x.why)) + '</span></li>'; }).join('') +
    (p.moreProblems ? '<li class="small-t muted">+' + esc(String(p.moreProblems)) + '</li>' : '') + '</ul></details>';
}

// The first sentence of a new conversation on the server that continues a moved one.
function srvContinueText(s, job) {
  return tt('server.cont.text', {
    title: s.title || t('sessions.noTitle'), project: s.project, computer: s.computer || '',
    host: job.host, path: s.target || ('~/.claude/projects/*/' + s.id + '.jsonl')
  });
}

// How many of the moved conversations are archived in Claude on this PC (read again at every load).
function srvArchiveCount(list) {
  var L = arr(list);
  if (!L.length) return '';
  var n = L.filter(function (s) { return s.archived; }).length;
  if (n === L.length) return note('ok', th('server.done.archAll', { n: n }));
  return note('', th('server.done.archCount', { n: n, total: L.length })) +
    '<div class="actions">' + srvBtn('srvArchCheck', 'refresh', t('server.done.archCheck')) + '</div>';
}

function srvSessionsHtml(list, forArchive, verify, job) {
  var L = arr(list);
  if (!L.length) return '';
  var cont = !!(forArchive && job);
  var byId = {};
  if (verify) arr(verify.list).forEach(function (x) { byId[x.id] = x; });
  var S = cont ? srvStaleIds(SRV.view, job) : {};
  function vcell(id) {
    var x = byId[id];
    if (S[id]) return '<span class="pill p-am" title="' + esc(tt('server.proof.rowStaleHint', { n: (x && x.missingMessages) || 0 })) + '">' + esc(t('server.proof.rowStale')) + '</span>';
    if (!x) return '';
    if (x.ok) {
      var other = Number(x.cwdOutside) || 0;
      return '<span class="pill p-ok" title="' + esc(tt('server.proof.rowHint', { lines: x.lines })) + '">' + esc(t('server.proof.rowOk', { lines: x.lines })) + '</span>' +
        (other ? '<div class="muted small-t" title="' + esc(arr(x.cwdOutsideValues).join('\n')) + '">' + esc(t('server.proof.rowOutside', { n: other })) + '</div>' : '');
    }
    return '<span class="pill p-wn">' + esc(t(x.found ? 'server.proof.rowBad' : 'server.proof.rowMissing', { bad: x.bad || 0 })) + '</span>';
  }
  return '<div class="tbl-wrap" style="margin-top:10px"><table class="tbl"><thead><tr><th>' + esc(t('server.col.project')) + '</th><th>' + esc(t('server.col.title')) + '</th><th>' + esc(t('server.col.last')) + '</th>' +
    (verify ? '<th>' + esc(t('server.col.check')) + '</th>' : '') + '<th>' + esc(t('server.col.id')) + '</th>' +
    (cont ? '<th>' + esc(t('server.col.continue')) + '</th>' : '') + '</tr></thead><tbody>' +
    L.map(function (s) {
      return '<tr><td>' + esc(s.project) + '</td><td>' + esc(s.title || t('sessions.noTitle')) + (s.archived ? ' ' + pill('p-mu', t('sessions.archived')) : '') + '</td><td>' + esc(s.last ? fmtDate(s.last) : '') + '</td>' +
        (verify ? '<td>' + vcell(s.id) + '</td>' : '') + '<td class="mono small-t">' + esc(s.id) + '</td>' +
        (cont ? '<td><button type="button" class="btn btn-sm" data-cont="' + esc(s.id) + '" title="' + esc(tt('server.cont.hint')) + '">' + ic('copy') + '<span>' + esc(t('server.cont.btn', { host: job.host })) + '</span></button></td>' : '') + '</tr>';
    }).join('') + '</tbody></table></div>' +
    (forArchive ? '<div class="actions">' + '<button type="button" class="btn btn-sm" id="srvCopyList">' + ic('copy') + '<span>' + esc(t('server.done.copyList')) + '</span></button></div>' : '');
}

function srvStart(path, body, btn) {
  if (btn) busy(btn, true);
  return api('POST', path, body || {}).then(function (r) {
    if (btn) busy(btn, false);
    if (!r.ok) { toast(serverError(r), 'warn'); return; }
    srvLoadJob();
  });
}

function srvClick(e) {
  var b = e.target.closest('button');
  if (!b || b.disabled) return;
  var job = SRV.view && SRV.view.job;
  if (b.id === 'srvTest') { srvTest(b); return; }
  if (b.id === 'srvScan') { SRV.picked = {}; SRV.push = false; srvStart('/api/server/scan', { source: SRV.source || 1 }, b); return; }
  if (b.id === 'srvPrepare') {
    var names = Object.keys(SRV.picked).filter(function (k) { return SRV.picked[k]; });
    // push: only true when the box is checked (closed by default).
    if (names.length) srvStart('/api/server/prepare', { projects: names, source: (job && job.source) || 1, push: SRV.push === true }, b);
    return;
  }
  if (b.id === 'srvFiles' && job) { srvStart('/api/server/files', { id: job.id }, b); return; }
  var cid = b.getAttribute('data-cont');
  if (cid && job && SRV.view) {
    var s = arr(SRV.view.sessions).filter(function (x) { return x.id === cid; })[0];
    if (!s) return;
    copyText(srvContinueText(s, job), b);
    var url = SRV.info && SRV.info.settings && SRV.info.settings.startUrl;
    if (url && /^https:\/\//.test(url)) window.open(url, '_blank', 'noopener');
    return;
  }
  if (b.id === 'srvApply' && job) {
    confirmDialog(tt('server.apply.confirm', { n: arr(SRV.view.sessions).length, host: job.host }), tt('server.apply.btn'), false).then(function (yes) {
      if (yes) srvStart('/api/server/apply', { id: job.id }, b);
    });
    return;
  }
  if (b.id === 'srvCancel' && job) { srvStart('/api/server/cancel', { id: job.id }, b); return; }
  if (b.id === 'srvVerify' && job) { srvStart('/api/server/verify', { id: job.id }, b); return; }
  if (b.id === 'srvArchCheck') { busy(b, true); srvLoadJob(); return; }
  if (b.id === 'srvCopyList' && SRV.view) {
    var text = srvSafeSessions(SRV.view, job || {}).map(function (s) { return s.project + '\t' + (s.title || '') + '\t' + s.id; }).join('\n');
    copyText(text, b);
  }
}
