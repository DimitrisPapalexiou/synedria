/* Synedria: save conversations to one file and open such a file on another computer (Sessions tab).
   No shared folder. Uses the helpers of app.js. The server part is app/lib/sessionfile.ps1, the design is
   docs/SAVE-OPEN-FILE.md. */
'use strict';

var FILE_MAX = 4294967296;    // the same limit as in transfer.ps1 (SynLimits.fileBytes)
// The conversations that the person chose in the list: "folder|id" -> { project, id, title }.
var PICK = {};
// The open file: { name, id, plan (the last answer of the server), sel (n -> true), dirs (project folder ->
// folder on this computer), other (project folder -> the field for a path is open) }, or null.
var OFILE = null;
var FMSG = '';                // what the last action answered; it stays when the card is drawn again
var fileBusy = false;         // one file action at a time: the server answers one request at a time
var fileDropReady = false;

/* ---------- choose conversations in the list ---------- */

function pickList() { return Object.keys(PICK).map(function (k) { return PICK[k]; }); }

function pickSet(project, id, title, on) {
  var k = project + '|' + id;
  if (on) PICK[k] = { project: project, id: id, title: title }; else delete PICK[k];
}

// The box of one conversation, and the box "all of this project" above the list of a project.
function pickBoxHtml(project, s) {
  return '<input type="checkbox" data-pick="' + esc(project + '|' + s.id) + '" data-title="' + esc(s.title || '') + '" aria-label="' +
    esc(t('file.pick', { title: s.title || t('sessions.noTitle') }, true)) + '"' + (PICK[project + '|' + s.id] ? ' checked' : '') + '>';
}
function pickAllHtml(project, items) {
  var all = items.length > 0 && items.every(function (s) { return PICK[project + '|' + s.id]; });
  return '<div class="list-hint"><label class="toggle pick-all"><input type="checkbox" data-pickall="' + esc(project) + '"' + (all ? ' checked' : '') + '>' +
    esc(t('file.pickAll', { n: items.length })) + '</label></div>';
}

// A box changed. Returns true when it was one of ours.
function pickChange(box) {
  var one = box.getAttribute('data-pick'), all = box.getAttribute('data-pickall');
  if (one != null) {
    var at = one.indexOf('|');
    pickSet(one.substring(0, at), one.substring(at + 1), box.getAttribute('data-title') || '', box.checked);
  } else if (all != null) {
    // The boxes of the conversations that are shown for this project.
    $all('#sessList input[data-pick]').forEach(function (b) {
      var v = b.getAttribute('data-pick'), i = v.indexOf('|');
      if (v.substring(0, i) !== all) return;
      b.checked = box.checked;
      pickSet(all, v.substring(i + 1), b.getAttribute('data-title') || '', box.checked);
    });
  } else return false;
  // "All" follows the single boxes.
  $all('#sessList input[data-pickall]').forEach(function (b) {
    var p = b.getAttribute('data-pickall');
    var mine = $all('#sessList input[data-pick]').filter(function (x) { return x.getAttribute('data-pick').indexOf(p + '|') === 0; });
    b.checked = mine.length > 0 && mine.every(function (x) { return x.checked; });
  });
  renderPickBar();
  return true;
}

// Conversations that are not on this computer any more leave the choice.
function pickClean(sess) {
  var known = {};
  arr(sess && sess.projects).forEach(function (p) { arr(p.items).forEach(function (s) { known[p.folder + '|' + s.id] = 1; }); });
  Object.keys(PICK).forEach(function (k) { if (!known[k]) delete PICK[k]; });
}

function renderPickBar() {
  var bar = $('#pickBar');
  if (!bar) return;
  var n = pickList().length;
  bar.hidden = n === 0;
  bar.innerHTML = n === 0 ? '' : '<b>' + esc(t('file.picked', { n: n })) + '</b>' +
    '<button type="button" class="btn btn-primary" data-fsave>' + ic('archive') + '<span>' + esc(t('file.btnSave')) + '</span></button>' +
    '<button type="button" class="btn" data-funpick>' + ic('x') + '<span>' + esc(t('file.unpick')) + '</span></button>';
}

function pickClear() {
  PICK = {};
  $all('#sessList input[data-pick], #sessList input[data-pickall]').forEach(function (b) { b.checked = false; });
  renderPickBar();
}

/* ---------- save ---------- */

// list: [{ project, id, title }]. fromChoice: the boxes are cleared after a good save.
function fileSave(list, btn, fromChoice) {
  if (!list.length || fileBusy) return Promise.resolve();
  var ask = list.length === 1 ? tt('file.saveOne', { title: list[0].title || t('sessions.noTitle') }) : tt('file.saveMany', { n: list.length });
  fileBusy = true;
  busy(btn, true);
  // First the check for keys and passwords (readable.js): its warning is part of the question.
  return (window.SynReadable ? SynReadable.warning(list) : Promise.resolve('')).then(function (warn) {
    fileBusy = false;
    busy(btn, false);
    return confirmDialog(ask + ' ' + tt('file.privacy') + warn, tt('file.btnSave'), false);
  }).then(function (yes) {
    if (!yes || fileBusy) return;
    fileBusy = true;
    busy(btn, true);
    var done = workingToast(tt('file.saving'));
    return api('POST', '/api/file/save', { sessions: list.map(function (x) { return { project: x.project, id: x.id }; }) }).then(function (x) {
      fileBusy = false;
      busy(btn, false);
      done();
      if (x.lost) { fileMsg(note('amber', esc(t('file.lostSave')))); scrollToId('file'); return; }
      var h = note(x.ok ? 'ok' : 'warn', (x.message ? msgHtml(x.message) : esc(serverError(x))) +
        (x.ok ? '<br><button type="button" class="btn btn-sm file-in-note" data-fshow>' + ic('folder') + '<span>' + esc(t('file.btnShow')) + '</span></button>' : ''));
      var bad = arr(x.failed);
      if (bad.length) {
        h += note('warn', '<b>' + esc(t('file.failed')) + '</b><ul class="steps">' + bad.map(function (f) { return '<li>' + esc(f.title) + ' <span class="muted">' + esc(f.error) + '</span></li>'; }).join('') + '</ul>');
      }
      arr(x.warnings).forEach(function (w) { h += note('amber', msgHtml(w)); });
      fileMsg(h);
      toast(x.ok ? t('app.done') : serverError(x), x.ok && !bad.length ? 'ok' : 'warn');
      if (x.ok && fromChoice) pickClear();
      scrollToId('file');
    });
  });
}

/* ---------- open ---------- */

function fileMsg(h) {
  FMSG = h;
  var el = $('#fileMsg');
  if (el) el.innerHTML = h;
}

// The id of the open file, so that a page that was loaded again closes it: the copy on the disk holds
// whole conversations.
function fileRemember(id) {
  try { if (id) sessionStorage.setItem('synedria.file', id); else sessionStorage.removeItem('synedria.file'); } catch (e) { }
}
function fileForgotten() {
  var id = '';
  try { id = sessionStorage.getItem('synedria.file') || ''; } catch (e) { }
  if (!id || OFILE) return;
  fileRemember('');
  api('POST', '/api/file/close', { id: id });
}

// Sends the file to our own server as it is. The browser reads it from the disk in parts.
function fileUpload(f) {
  return fetch('/api/file/open', { method: 'POST', headers: { 'X-Synedria': '1', 'Content-Type': 'application/octet-stream' }, body: f }).then(function (r) {
    return r.json().catch(function () { return { ok: false, error: 'HTTP ' + r.status }; });
  }, function () { return { ok: false, message: { key: 'file.err.upload' } }; });
}

function fileOpen(f) {
  if (!f || fileBusy) return Promise.resolve();
  var why = f.size === 0 ? { key: 'file.err.empty' } : (f.size > FILE_MAX ? { key: 'file.err.tooLarge', vars: { gb: 4 } } : null);
  if (why) { fileMsg(note('warn', msgHtml(why))); scrollToId('file'); return Promise.resolve(); }
  fileBusy = true;
  OFILE = null;
  fileMsg('');
  renderFilePlan();
  busy($('#fileOpenBtn'), true);
  var done = workingToast(tt('file.reading'));
  return fileUpload(f).then(function (x) {
    fileBusy = false;
    busy($('#fileOpenBtn'), false);
    done();
    if (!x.ok) { fileMsg(note('warn', x.message ? msgHtml(x.message) : esc(serverError(x)))); scrollToId('file'); return; }
    OFILE = { name: f.name || '', id: x.id, plan: null, sel: {}, dirs: {}, other: {} };
    fileRemember(x.id);
    fileTakePlan(x);
    scrollToId('file');
  });
}

// A new answer of the server: what can be imported is chosen at the first look. A question (longer here,
// continued on both) is never chosen by itself.
function fileTakePlan(x) {
  if (!OFILE) return;
  var before = {};
  if (OFILE.plan) arr(OFILE.plan.conversations).forEach(function (c) { before[c.n] = c.state; });
  arr(x.conversations).forEach(function (c) {
    var easy = c.state === 'new' || c.state === 'more';
    if (before[c.n] !== c.state) { if (easy) OFILE.sel[c.n] = true; else delete OFILE.sel[c.n]; }
  });
  OFILE.plan = x;
  renderFilePlan();
}

function fileCan(c) { return c.state === 'new' || c.state === 'more' || c.state === 'list' || c.state === 'here' || c.state === 'both'; }
function fileChosen() {
  if (!OFILE || !OFILE.plan) return [];
  return arr(OFILE.plan.conversations).filter(function (c) { return fileCan(c) && OFILE.sel[c.n]; });
}
function fileAnswers() {
  return arr(OFILE.plan.conversations).filter(function (c) { return OFILE.dirs[c.cwd]; }).map(function (c) { return { n: c.n, targetCwd: OFILE.dirs[c.cwd] }; });
}

// The file is not open on the server any more (Synedria started again, another page opened a file).
function fileGone(x) {
  OFILE = null;
  fileRemember('');
  fileMsg(note('warn', msgHtml(x.message || { key: 'file.err.gone' })));
  renderFilePlan();
}

function filePlanAgain(btn) {
  if (!OFILE || fileBusy) return Promise.resolve();
  fileBusy = true;
  busy(btn, true);
  return api('POST', '/api/file/plan', { id: OFILE.id, items: fileAnswers() }).then(function (x) {
    fileBusy = false;
    busy(btn, false);
    if (x.gone) { fileGone(x); return; }
    if (!x.ok) { toast(serverError(x), 'warn'); return; }
    fileTakePlan(x);
  });
}

function fileClose() {
  if (!OFILE || fileBusy) return;
  api('POST', '/api/file/close', { id: OFILE.id });
  OFILE = null;
  fileRemember('');
  fileMsg('');
  renderFilePlan();
}

/* ---------- the card ---------- */

var FILE_ACT = { 'new': 'ok', more: 'ok', same: 'mu', list: 'mu', here: 'am', both: 'wn', choose: 'am', blocked: 'wn' };

function fileCardHtml() {
  return '<div class="card xfer" id="file"><div class="card-head"><span class="tile">' + ic('archive') + '</span><div><h3>' + esc(t('file.title')) + '</h3><p>' + esc(t('file.lead')) + '</p></div></div>' +
    '<div class="file-drop"><button type="button" class="btn btn-primary" id="fileOpenBtn">' + ic('folder') + '<span>' + esc(t('file.btnOpen')) + '</span></button>' +
    '<input type="file" id="fileInput" accept=".zip" hidden><span>' + esc(t('file.drop')) + '</span></div>' +
    '<p class="muted small-t xfer-privacy file-trust">' + ic('shield', 'ic-sm') + '<span>' + esc(t('file.trust')) + '</span></p>' +
    '<div id="fileMsg">' + FMSG + '</div><div id="filePlan"></div></div>';
}

// The Sessions page was drawn: put the card in its place.
function fileMount() {
  var el = $('#fileCard');
  if (!el) return;
  el.innerHTML = fileCardHtml();
  fileForgotten();
  $('#fileOpenBtn').addEventListener('click', function () { $('#fileInput').click(); });
  $('#fileInput').addEventListener('change', function () {
    var f = this.files && this.files[0];
    this.value = '';     // the same file can be chosen again
    fileOpen(f);
  });
  el.addEventListener('click', fileClick);
  el.addEventListener('change', fileChange);
  renderFilePlan();
  renderPickBar();
}

function fileChooseHtml(c) {
  var P = OFILE.plan, seen = {}, now = OFILE.dirs[c.cwd] || '';
  var other = OFILE.other[c.cwd];
  function opt(d) {
    if (!d || seen[d.toLowerCase()]) return '';
    seen[d.toLowerCase()] = 1;
    return '<option value="' + esc(d) + '"' + (d === now && !other ? ' selected' : '') + '>' + esc(d) + '</option>';
  }
  var h = '<div class="file-where"><select class="input" data-fwhere="' + c.n + '" aria-label="' + esc(t('transfer.chooseOpt')) + '"><option value="">' + esc(t('transfer.chooseOpt')) + '</option>' +
    arr(c.candidates).map(opt).join('') + (other ? '' : opt(now)) + arr(P.folders).map(opt).join('') +
    '<option value="*"' + (other ? ' selected' : '') + '>' + esc(t('file.chooseOther')) + '</option></select>' +
    '<button type="button" class="btn btn-sm" data-fcheck>' + ic('refresh') + '<span>' + esc(t('file.btnFolders')) + '</span></button>';
  if (other) {
    h += '<label class="field"><span>' + esc(t('file.choosePath')) + '</span><input type="text" class="mono" spellcheck="false" data-fpath="' + c.n + '" value="' + esc(now) + '"></label>' +
      '<button type="button" class="btn btn-sm" data-fuse="' + c.n + '">' + ic('check') + '<span>' + esc(t('file.btnUseFolder')) + '</span></button>';
  }
  return h + '</div>';
}

// What the import does with this conversation, in the words of the transfer card.
function fileDetailsHtml(c) {
  var d = c.desktop || {};
  var desk = d.mode === 'record' ? t('transfer.plan.desktopYes', { title: c.title }) : (d.mode === 'none' ? t('transfer.plan.desktopNone') : t('transfer.plan.desktopNoRecord'));
  var notes = [];
  if (c.pathMode === 'changed') notes.push(th('transfer.experimental', { target: c.targetCwd, source: c.cwd }));
  if (d.mode === 'record' && !d.sameAccount) notes.push(esc(t('transfer.plan.otherAccount')));
  if (d.tombstone) notes.push(esc(t('transfer.plan.tombstone')));
  if (c.archived) notes.push(esc(t('transfer.plan.archived')));
  return '<details class="more file-more"><summary>' + ic('chevron') + esc(t('file.details')) + '</summary>' + kvRows([
    [t('transfer.plan.code'), '<code>' + esc(c.targetCwd) + '</code>'],
    [t('transfer.plan.history'), '<code>' + esc(c.projectPath) + '</code>'],
    [t('transfer.plan.desktop'), desk]
  ]) + '<p class="small-t">' + esc(t('transfer.plan.counts', { add: c.add, same: c.same, replace: c.replace })) + (c.conflict ? ' ' + esc(t('transfer.plan.conflict', { n: c.conflict })) : '') + '</p>' +
    notes.map(function (x) { return '<p class="small-t">' + x + '</p>'; }).join('') + '</details>';
}

function fileRowHtml(c) {
  var can = fileCan(c);
  var title = c.title || t('sessions.noTitle');
  var text = c.state === 'blocked' ? msgHtml(c.message) : th('file.state.' + c.state + 'Text', { cwd: c.cwd });
  if (c.state === 'choose' && c.message) text = msgHtml(c.message) + '<br>' + text;
  return '<div class="rowi file-i"><input type="checkbox" data-fsel="' + c.n + '" aria-label="' + esc(t('file.pick', { title: title }, true)) + '"' + (can && OFILE.sel[c.n] ? ' checked' : '') + (can ? '' : ' disabled') + '>' +
    '<div class="rowi-main"><b>' + esc(title) + '</b><div>' + [esc(c.cwd), esc(fmtDate(c.lastActivityAt)), esc(fmtSize(c.totalBytes)), esc(t('transfer.files', { n: c.files }))].filter(Boolean).join(' · ') + '</div>' +
    '<div class="file-state"><span class="file-tag ' + FILE_ACT[c.state] + '">' + esc(t('file.state.' + c.state)) + '</span> ' + text + '</div>' +
    (c.state === 'same' || c.state === 'blocked' ? '' : xferWarnHtml(c)) +
    // A chosen folder can be changed.
    (c.state === 'choose' || c.pathMode === 'changed' ? fileChooseHtml(c) : '') + (c.state === 'choose' || c.state === 'blocked' ? '' : fileDetailsHtml(c)) + '</div></div>';
}

function renderFilePlan() {
  var el = $('#filePlan');
  if (!el) return;
  if (!OFILE || !OFILE.plan) { el.innerHTML = ''; return; }
  var P = OFILE.plan, L = arr(P.conversations), first = L[0] || {};
  var open = {};
  // Opened details stay open when the plan is drawn again.
  $all('#filePlan .file-i details').forEach(function (d, i) { if (d.open) open[i] = 1; });
  var n = fileChosen().length;
  el.innerHTML = '<h3 class="file-h">' + esc(t('file.planTitle')) + '</h3>' +
    '<p class="muted small-t">' + th('file.planFrom', { file: OFILE.name, computer: first.fromComputer, date: fmtDate(first.createdAt).replace(/\.$/, '') }) + '</p>' +
    '<div class="rows file-list">' + L.map(fileRowHtml).join('') + '</div>' +
    (P.claudeRunning ? '<div id="fileRunning">' + xferRunningNote() + '<div class="actions"><button type="button" class="btn btn-sm" data-fcheck>' + ic('refresh') + '<span>' + esc(t('move.btnCheckAgain')) + '</span></button></div></div>' : '') +
    '<p class="small-t">' + esc(t('transfer.plan.defaults')) + '</p>' +
    '<p class="small-t">' + esc(t('file.importNote')) + '</p>' +
    '<div class="actions"><b id="fileCount">' + esc(t('file.chosen', { n: n, all: L.length })) + '</b>' +
    '<button type="button" class="btn btn-primary" id="fileImport"' + (n && !P.claudeRunning ? '' : ' disabled') + '>' + ic('check') + '<span>' + esc(t('file.btnImport')) + '</span></button>' +
    '<button type="button" class="btn" id="fileCloseBtn">' + ic('x') + '<span>' + esc(t('file.btnClose')) + '</span></button></div>';
  $all('#filePlan .file-i details').forEach(function (d, i) { if (open[i]) d.open = true; });
  xferWatch();
}

function fileRow(n) { return arr(OFILE && OFILE.plan && OFILE.plan.conversations).filter(function (c) { return c.n === n; })[0]; }

// One folder for every conversation of the same project folder.
function fileUseFolder(c, dir) {
  if (!c) return;
  if (dir) OFILE.dirs[c.cwd] = dir; else delete OFILE.dirs[c.cwd];
  filePlanAgain();
}

function fileChange(e) {
  var x = e.target;
  if (!OFILE || !x.hasAttribute) return;
  if (x.hasAttribute('data-fsel')) {
    var n = +x.getAttribute('data-fsel');
    if (x.checked) OFILE.sel[n] = true; else delete OFILE.sel[n];
    var k = fileChosen().length;
    $('#fileCount').textContent = tt('file.chosen', { n: k, all: arr(OFILE.plan.conversations).length });
    $('#fileImport').disabled = !k || !!OFILE.plan.claudeRunning;
  } else if (x.hasAttribute('data-fwhere')) {
    var c = fileRow(+x.getAttribute('data-fwhere'));
    if (!c) return;
    if (x.value === '*') { OFILE.other[c.cwd] = true; renderFilePlan(); return; }
    delete OFILE.other[c.cwd];
    fileUseFolder(c, x.value);
  }
}

function fileClick(e) {
  var b = e.target.closest('button');
  if (!b) return;
  if (b.id === 'fileCloseBtn') { fileClose(); return; }
  if (b.id === 'fileImport') { fileImport(b); return; }
  if (b.hasAttribute('data-fcheck')) { filePlanAgain(b); return; }
  if (b.hasAttribute('data-fshow')) {
    api('POST', '/api/open-folder', { which: 'saved' }).then(function (x) { if (!x.ok) toast(t('presence.folderMissing') + ': ' + (x.path || ''), 'warn'); });
    return;
  }
  if (b.hasAttribute('data-fundo')) { fileUndo(b); return; }
  if (b.hasAttribute('data-fuse')) {
    var n = b.getAttribute('data-fuse'), box = $('#filePlan input[data-fpath="' + n + '"]');
    if (box && box.value.trim()) fileUseFolder(fileRow(+n), box.value.trim());
  }
}

/* ---------- import ---------- */

function fileImport(btn) {
  var list = fileChosen();
  if (!list.length || fileBusy) return Promise.resolve();
  var ask = list.filter(function (c) { return c.state === 'here' || c.state === 'both'; });
  var first = !ask.length ? Promise.resolve(true) :
    confirmDialog(tt('file.confirmReplace', { titles: ask.map(function (c) { return '"' + (c.title || t('sessions.noTitle')) + '"'; }).join(', ') }), tt('file.btnReplace'), true);
  return first.then(function (yes) {
    if (!yes || !OFILE || fileBusy) return;
    fileBusy = true;
    busy(btn, true);
    var done = workingToast(tt('file.importing'));
    // force only where the person said yes just now.
    var items = list.map(function (c) { return { n: c.n, targetCwd: OFILE.dirs[c.cwd] || '', force: ask.indexOf(c) >= 0 }; });
    return api('POST', '/api/file/import', { id: OFILE.id, items: items }).then(function (x) {
      fileBusy = false;
      busy(btn, false);
      done();
      if (x.lost) { fileLost(); return; }
      if (x.applied) { fileImported(x); return; }
      if (x.gone) { fileGone(x); return; }
      fileMsg(note('warn', x.message ? msgHtml(x.message) : esc(serverError(x))));
      // Something changed since the plan was shown (Claude opened, a conversation went on): show it again.
      return filePlanAgain();
    });
  });
}

// No answer came. The import goes on: the plan is not true any more, and the page must not say "nothing changed".
// The id stays remembered, so that the next page closes the file when it is still open.
function fileLost() {
  OFILE = null;
  fileMsg(note('amber', esc(t('transfer.lost'))));
  renderFilePlan();
  scrollToId('file');
  xferAfterLost(120);
}

// Conversations that the server left out because something changed during the import.
function fileStoppedHtml(x) {
  var L = arr(x.stopped);
  if (!L.length) return '';
  return note('warn', '<b>' + esc(t('file.stopped')) + '</b><ul class="steps">' + L.map(function (s) { return '<li>' + esc(s.title || t('sessions.noTitle')) + ': ' + esc(t(s.key)) + '</li>'; }).join('') + '</ul>');
}

function fileImported(x) {
  OFILE = null;
  fileRemember('');
  // Where each one is now: in the list, with the archived ones, or only for a terminal.
  var where = (x.inDesktop ? '<br>' + esc(t('file.inList', { n: x.inDesktop })) + '<br>' + esc(t('transfer.alsoRemote')) : '') + (x.archived ? '<br>' + esc(t('file.inArchive', { n: x.archived })) : '') +
    (x.deleted ? '<br>' + esc(t('file.inDeleted', { n: x.deleted })) : '') + (x.terminalOnly ? '<br>' + esc(t('file.terminalOnly', { n: x.terminalOnly })) : '');
  var h = note(x.ok ? 'ok' : 'warn', msgHtml(x.message) + where +
    (x.manifest ? '<br><button type="button" class="btn btn-sm file-in-note" data-fundo="' + esc(x.manifest) + '">' + ic('history') + '<span>' + esc(t('move.btnUndo')) + '</span></button>' : ''));
  h += fileStoppedHtml(x);
  arr(x.errors).forEach(function (e) { h += errorBox(e); });
  fileMsg(h);
  renderFilePlan();
  fileListsAgain();
  scrollToId('file');
}

function fileUndo(btn) {
  xferUndoAsk(btn.getAttribute('data-fundo')).then(function (yes) {
    if (!yes) return;
    busy(btn, true);
    api('POST', '/api/transfer/undo', { manifest: btn.getAttribute('data-fundo') }).then(function (x) {
      busy(btn, false);
      if (x.lost) { fileLost(); return; }
      var h = note(x.ok ? 'ok' : 'warn', x.message ? msgHtml(x.message) : esc(serverError(x)));
      arr(x.errors).forEach(function (e) { h += errorBox(e); });
      // Claude is open: the button stays, the person quits Claude and clicks again.
      fileMsg(x.message && x.message.key === 'transfer.err.claudeRunning' ? FMSG + h : h);
      fileListsAgain();
    });
  });
}

// The Claude folders changed: draw the list of conversations and the transfer card again.
function fileListsAgain() {
  api('GET', '/api/sessions?refresh=1').then(function (s) { if (s.ok) { SESS = s; renderSessions(); } });
  loadTransfer();
}

/* ---------- drag a file into the page ---------- */

function dragHasFiles(e) {
  var ty = e.dataTransfer && e.dataTransfer.types;
  return !!ty && Array.prototype.indexOf.call(ty, 'Files') >= 0;
}
// On the whole page: a file that is dropped next to the box must not replace the page in the browser.
function fileDropInit() {
  if (fileDropReady) return;
  fileDropReady = true;
  function mark(on) { document.documentElement.classList.toggle('file-over', on); }
  document.addEventListener('dragover', function (e) { if (dragHasFiles(e)) { e.preventDefault(); mark(true); } });
  document.addEventListener('dragleave', function (e) { if (!e.relatedTarget) mark(false); });
  document.addEventListener('drop', function (e) {
    if (!dragHasFiles(e)) return;
    e.preventDefault();
    mark(false);
    fileDropped(e.dataTransfer.files);
  });
}
function fileDropped(files) {
  if ((window.SynWizard && SynWizard.isOpen()) || document.querySelector('.dlg-backdrop')) return;
  if (!files || files.length !== 1) { toast(tt('file.err.oneFile'), 'warn'); return; }
  if (currentTab() !== 'sessions') go('sessions');
  return fileOpen(files[0]);
}

/* ---------- for app.js ---------- */

window.SynFile = {
  mount: fileMount,
  pickBox: pickBoxHtml,
  pickAll: pickAllHtml,
  onListChange: function (e) { return !!(e.target && e.target.getAttribute) && pickChange(e.target); },
  onListClick: function (btn) {
    var v = btn.getAttribute('data-save') || '', at = v.indexOf('|');
    fileSave([{ project: v.substring(0, at), id: v.substring(at + 1), title: btn.getAttribute('data-title') || '' }], btn, false);
  },
  onBarClick: function (e) {
    var b = e.target.closest('button');
    if (!b) return;
    if (b.hasAttribute('data-fsave')) fileSave(pickList(), b, true);
    else if (b.hasAttribute('data-funpick')) pickClear();
  },
  listDrawn: function (sess) { pickClean(sess); renderPickBar(); },
  // The plan says "Claude is open": app.js asks the server every few seconds (xferWatch).
  waiting: function () { return !!(OFILE && OFILE.plan && OFILE.plan.claudeRunning && $('#fileRunning')); },
  claudeClosed: function () { if (OFILE && OFILE.plan && OFILE.plan.claudeRunning) { OFILE.plan.claudeRunning = false; renderFilePlan(); } }
};
document.addEventListener('DOMContentLoaded', fileDropInit);
