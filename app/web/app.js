/* Synedria web UI. Vanilla JS, no build step, no framework. */
'use strict';

// The real list comes from GET /api/languages (one file per language in locales/). This is the fallback.
var LANGS = ['en', 'el', 'es', 'fr'];
var LANG_NAMES = { en: 'English', el: 'Ελληνικά', es: 'Español', fr: 'Français' };
// Flags next to the language names (app/web/flags). Two flags = half and half: one language, two large groups of speakers.
// Windows does not show flag emoji, so the flags are small SVG files. A language without a flag shows its code.
var LANG_FLAGS = { en: ['us', 'gb'], el: ['gr'], es: ['es', 'mx'], 'pt-BR': ['br'], fr: ['fr'], de: ['de'], it: ['it'], nl: ['nl'],
  ru: ['ru'], ja: ['jp'], 'zh-Hans': ['cn'], ko: ['kr'], tr: ['tr'], pl: ['pl'], id: ['id'] };
var STR = {};      // current language strings
var EN = {};       // English fallback
var LANG = 'en';
var TABS = {};     // page renderers
var TAB_ORDER = ['status', 'sessions', 'server', 'presence', 'move', 'guide'];
var TAB_ICON = { status: 'status', sessions: 'sessions', server: 'server', presence: 'presence', move: 'move', guide: 'guide' };
var loaded = {};   // page -> true once rendered
var CFG = {};      // Synedria config (GET /api/config)
var CFG_BROKEN = null;   // the answer of GET /api/config when config.json cannot be read

// The banner "config.json cannot be read" (G): the file, the copy in the backups folder, what to do.
function showConfigBroken() {
  var b = $('#cfgBroken');
  if (!b) return;
  b.hidden = !CFG_BROKEN;
  // The copy is named only when it was made.
  if (CFG_BROKEN) b.querySelector('span').innerHTML = th(CFG_BROKEN.configBackup ? 'config.err.broken' : 'config.err.brokenNoCopy', { path: CFG_BROKEN.configPath || 'config.json', backup: CFG_BROKEN.configBackup || '' });
}

/* ---------- helpers ---------- */

function $(sel, root) { return (root || document).querySelector(sel); }
function $all(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }
function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
    return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
  });
}
function arr(x) { return x == null ? [] : (Array.isArray(x) ? x : [x]); }
function ic(name, cls) { return '<svg class="ic' + (cls ? ' ' + cls : '') + '" aria-hidden="true"><use href="#i-' + name + '"/></svg>'; }

// Plural category of n in the current language ('one', 'other', ...).
function pluralOf(n) {
  try { return new Intl.PluralRules(LANG).select(n); } catch (e) { return n === 1 ? 'one' : 'other'; }
}

// t('key', {n: 3}) -> string with {n} replaced. Values are escaped unless raw is true.
// When vars.n is singular ("one") and the current language has the key "<key>1", that form is used:
// "sessions.nSessions" = "{n} sessions", "sessions.nSessions1" = "{n} session".
function t(key, vars, raw) {
  if (vars && typeof vars.n === 'number' && pluralOf(vars.n) === 'one') {
    // Use the singular form of the same file the text comes from (current language, or English fallback).
    var src = STR[key] != null ? STR : EN;
    if (src[key + '1'] != null) key = key + '1';
  }
  var s = STR[key];
  if (s == null) s = EN[key];
  if (s == null) return key;
  if (Array.isArray(s)) s = s.join('\n');
  if (vars) {
    s = s.replace(/\{(\w+)\}/g, function (m, k) {
      if (!(k in vars)) return m;
      return raw ? String(vars[k]) : esc(vars[k]);
    });
  }
  return s;
}
// Strings in locale files may contain simple markup (<b>, <code>, <a>); they come from our own files.
function th(key, vars) { return t(key, vars, false); }
// Plain text of a locale string (for attributes and textContent): markup removed, entities decoded.
function tt(key, vars) {
  var d = document.createElement('div');
  d.innerHTML = t(key, vars, false);
  return d.textContent;
}
// List value of a locale key (arrays in the locale files).
function tl(key) {
  var v = STR[key];
  if (v == null) v = EN[key];
  return Array.isArray(v) ? v : (v == null ? [] : [String(v)]);
}

function fmtDate(s) {
  if (!s) return '';
  var d = new Date(s);
  if (isNaN(d)) return '';
  var loc = { el: 'el-GR', en: 'en-GB', fr: 'fr-FR', es: 'es-ES' }[LANG] || LANG || 'en-GB';
  return d.toLocaleDateString(loc) + ' ' + d.toLocaleTimeString(loc, { hour: '2-digit', minute: '2-digit' });
}

function ago(s) {
  if (!s) return '';
  var min = Math.floor((Date.now() - new Date(s).getTime()) / 60000);
  if (isNaN(min)) return '';
  if (min < 1) return t('time.justNow');
  if (min === 1) return t('time.minute1');
  if (min < 120) return t('time.minutes', { n: min });
  var h = Math.floor(min / 60);
  if (h < 48) return t('time.hours', { n: h });
  return t('time.days', { n: Math.floor(h / 24) });
}

// Small notification at the bottom. type: ok | warn | info
function toast(msg, type) {
  var box = $('#toasts');
  if (!box || !msg) return;
  type = type || 'info';
  var el = document.createElement('div');
  el.className = 'toast ' + type;
  el.innerHTML = ic(type === 'ok' ? 'check-circle' : (type === 'warn' ? 'alert' : 'info')) + '<div></div>';
  el.lastChild.textContent = msg;
  box.appendChild(el);
  while (box.children.length > 3) box.removeChild(box.firstChild);
  setTimeout(function () {
    el.classList.add('out');
    setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 260);
  }, 3800);
}

function api(method, path, body) {
  var opt = { method: method, headers: {} };
  if (method !== 'GET') {
    opt.headers['Content-Type'] = 'application/json';
    opt.headers['X-Synedria'] = '1';
    opt.body = JSON.stringify(body || {});
  }
  return fetch(path, opt).then(function (r) {
    return r.json().catch(function () { return { ok: false, error: 'HTTP ' + r.status }; });
  }, function () {
    // lost: no answer came. That does not say that nothing happened (Firefox stops waiting after 5 minutes).
    return { ok: false, lost: true, error: t('app.noServer') };
  });
}

function copyText(text, btn) {
  function done() {
    toast(t('app.copied'), 'ok');
    if (!btn) return;
    var lab = btn.querySelector('span');
    if (!lab) return;
    var old = lab.textContent;
    lab.textContent = t('app.copied');
    btn.classList.add('btn-copied');
    setTimeout(function () { lab.textContent = old; btn.classList.remove('btn-copied'); }, 1500);
  }
  try {
    navigator.clipboard.writeText(text).then(done, function () { window.prompt(t('app.copy'), text); });
  } catch (e) { window.prompt(t('app.copy'), text); }
}

// Button with a spinner while a request runs.
function busy(btn, on) {
  if (!btn) return;
  btn.disabled = !!on;
  btn.classList.toggle('busy', !!on);
}

function errorBox(msg) { return note('warn', esc(msg)); }
// Translated text for a failed request: the server message, "Synedria is not running", or a
// general sentence with the technical details at the end (never raw English alone).
function serverError(x) {
  x = x || {};
  if (x.message && typeof x.message === 'object') return tt(x.message.key, x.message.vars || {});
  var e = String(x.error || x.message || '');
  if (e && e === t('app.noServer')) return e;
  return tt('app.errGeneric', { error: e || '?' });
}

// In-page confirm dialog with verb-first buttons. Resolves true or false.
function confirmDialog(text, okLabel, danger) {
  return new Promise(function (resolve) {
    var last = document.activeElement;
    var back = document.createElement('div');
    back.className = 'dlg-backdrop';
    back.innerHTML = '<div class="dlg" role="alertdialog" aria-modal="true" aria-describedby="dlgText">' +
      '<div class="dlg-body"><span class="tile ' + (danger ? 't-wn' : 't-am') + '">' + ic('alert') + '</span><p id="dlgText"></p></div>' +
      '<div class="dlg-foot"><button type="button" class="btn" data-r="0"></button><button type="button" class="btn ' + (danger ? 'btn-danger' : 'btn-primary') + '" data-r="1"></button></div></div>';
    back.querySelector('#dlgText').textContent = text;
    back.querySelector('[data-r="0"]').textContent = tt('app.cancel');
    back.querySelector('[data-r="1"]').textContent = okLabel;
    document.body.appendChild(back);
    var btns = back.querySelectorAll('button');
    function done(v) {
      document.removeEventListener('keydown', onKey, true);
      back.parentNode.removeChild(back);
      if (last && last.focus && document.contains(last)) last.focus();
      resolve(v);
    }
    function onKey(e) {
      if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); done(false); }
      else if (e.key === 'Tab') { e.preventDefault(); (document.activeElement === btns[0] ? btns[1] : btns[0]).focus(); }
    }
    document.addEventListener('keydown', onKey, true);
    back.addEventListener('click', function (e) {
      var b = e.target.closest('button[data-r]');
      if (b) done(b.getAttribute('data-r') === '1');
      else if (e.target === back) done(false);
    });
    btns[0].focus();
  });
}
function note(kind, html) {
  var icon = { warn: 'alert', amber: 'alert', ok: 'check-circle' }[kind] || 'info';
  return '<div class="note ' + (kind || '') + '">' + ic(icon) + '<div>' + html + '</div></div>';
}
function pill(cls, text) { return '<span class="pill ' + cls + '">' + esc(text) + '</span>'; }
// Translate a server message: {key, vars} or plain text.
// A message from the server as HTML: a plain string is escaped; a {key, vars} message is a locale string
// whose vars t() already escapes (escaping it again showed &#39; and &amp; in titles).
function msgHtml(m) {
  if (!m) return '';
  if (typeof m === 'string') return esc(m);
  return t(m.key, m.vars || {});
}
function msgText(m) {
  if (!m) return '';
  if (typeof m === 'string') return m;
  return t(m.key, m.vars || {});
}
function hashHue(s) {
  var h = 0;
  s = String(s || '');
  for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 360;
  return h;
}
function avatarStyle(s) { var h = hashHue(s); return 'background:linear-gradient(135deg,hsl(' + h + ',48%,44%),hsl(' + ((h + 40) % 360) + ',52%,36%))'; }
function initials(name) {
  var p = String(name || '?').trim().split(/\s+/);
  var a = (p[0] || '?').charAt(0);
  var b = p.length > 1 ? p[p.length - 1].charAt(0) : '';
  return (a + b).toUpperCase();
}

function pageHead(icon, eyebrow, title, leadHtml, actionsHtml) {
  return '<header class="page-head"><div><p class="eyebrow">' + ic(icon) + esc(eyebrow) + '</p><h1>' + esc(title) + '</h1>' +
    (leadHtml ? '<p class="lead">' + leadHtml + '</p>' : '') + '</div>' +
    (actionsHtml ? '<div class="page-actions">' + actionsHtml + '</div>' : '') + '</header>';
}
function skLines(n, w) {
  var h = '';
  for (var i = 0; i < n; i++) h += '<span class="sk sk-line" style="width:' + (w ? w[i % w.length] : (90 - i * 12)) + '%"></span>';
  return h;
}
function skCard(lines) { return '<div class="card sk-card"><span class="sk sk-tile"></span><span class="sk sk-title"></span>' + skLines(lines || 3) + '</div>'; }
function emptyState(icon, title, text) {
  return '<div class="empty"><span class="art">' + ic(icon) + '</span><b>' + esc(title) + '</b><p>' + esc(text) + '</p></div>';
}
// A line with a coloured dot and a short sentence (the state of something).
function stateLine(dotCls, text, live) {
  return '<div class="state-line"><span class="dot ' + (dotCls || '') + (live ? ' live' : '') + '"></span><span class="txt">' + esc(text) + '</span></div>';
}
function kvRows(rows) {
  return '<dl class="kv">' + rows.map(function (r) { return '<dt>' + esc(r[0]) + '</dt><dd>' + r[1] + '</dd>'; }).join('') + '</dl>';
}

/* ---------- theme ---------- */

function themePref() {
  var v = null;
  try { v = localStorage.getItem('synedria.theme'); } catch (e) { }
  return v === 'light' || v === 'dark' ? v : 'system';
}
function setTheme(pref) {
  try {
    if (pref === 'system') localStorage.removeItem('synedria.theme');
    else localStorage.setItem('synedria.theme', pref);
  } catch (e) { }
  if (pref === 'system') document.documentElement.removeAttribute('data-theme');
  else document.documentElement.setAttribute('data-theme', pref);
  $all('#themeSeg [data-theme-set]').forEach(function (b) { b.setAttribute('aria-checked', b.getAttribute('data-theme-set') === pref ? 'true' : 'false'); });
}

/* ---------- i18n ---------- */

function pickLang(cfgLang) {
  var saved = null;
  try { saved = localStorage.getItem('synedria.lang'); } catch (e) { }
  if (saved && LANGS.indexOf(saved) >= 0) return saved;
  if (cfgLang && LANGS.indexOf(cfgLang) >= 0) return cfgLang;
  var list = navigator.languages || [navigator.language || 'en'];
  for (var i = 0; i < list.length; i++) {
    var m = matchLang(String(list[i]));
    if (m) return m;
  }
  return 'en';
}

// A browser language (en-US, pt-BR, zh-CN, de) to a file of locales/: the same code first,
// then the same language with any region or script (pt -> pt-BR, zh-CN -> zh-Hans). Traditional Chinese is not offered.
function matchLang(code) {
  var c = code.toLowerCase(), base = c.split('-')[0], i;
  for (i = 0; i < LANGS.length; i++) { if (LANGS[i].toLowerCase() === c) return LANGS[i]; }
  if (base === 'zh' && /-(tw|hk|mo|hant)/.test(c)) return null;
  for (i = 0; i < LANGS.length; i++) {
    var l = LANGS[i].toLowerCase();
    if (l === base || l.indexOf(base + '-') === 0) return LANGS[i];
  }
  return null;
}

function loadJson(url) {
  return fetch(url).then(function (r) { return r.ok ? r.json() : {}; }).catch(function () { return {}; });
}

function applyI18n(root) {
  $all('[data-i18n]', root).forEach(function (el) { el.innerHTML = th(el.getAttribute('data-i18n')); });
  $all('[data-i18n-aria]', root).forEach(function (el) { el.setAttribute('aria-label', tt(el.getAttribute('data-i18n-aria'))); });
  $all('[data-i18n-title]', root).forEach(function (el) { el.setAttribute('title', tt(el.getAttribute('data-i18n-title'))); });
  $all('[data-i18n-ph]', root).forEach(function (el) { el.setAttribute('placeholder', tt(el.getAttribute('data-i18n-ph'))); });
}

var LANG_CACHE = {};
var langSeq = 0;
function setLang(lang, save) {
  var seq = ++langSeq;
  var p = lang === 'en' ? Promise.resolve(EN) : (LANG_CACHE[lang] ? Promise.resolve(LANG_CACHE[lang]) : loadJson('/locales/' + lang + '.json'));
  return p.then(function (s) {
    // Two quick clicks: the older answer can arrive last. Only the newest choice counts,
    // so the selected language and the texts on the screen always agree.
    if (seq !== langSeq) return;
    if (lang !== 'en' && !(s && Object.keys(s).length)) {
      toast(t('ui.langFailed'), 'warn');
      $('#lang').value = LANG;
      syncLangPicker();
      if (window.SynWizard && SynWizard.isOpen()) SynWizard.render();
      return;
    }
    if (lang !== 'en') LANG_CACHE[lang] = s;
    LANG = lang;
    STR = s || {};
    document.documentElement.lang = lang;
    $('#lang').value = lang;
    syncLangPicker();
    $('#mtNote').hidden = !STR['meta.machineTranslated'];
    showConfigBroken();
    applyI18n(document);
    updateSetupCard();
    if (save) {
      try { localStorage.setItem('synedria.lang', lang); } catch (e) { }
      api('POST', '/api/config', { language: lang }).then(function (x) { if (x.ok && x.config) CFG = x.config; });
    }
    loaded = {};
    showTab(currentTab());
    if (window.SynWizard && SynWizard.isOpen()) SynWizard.render();
  });
}

function updateSetupCard() {
  var card = $('#setupCard');
  if (!card) return;
  var todo = !CFG.wizardDone;
  card.classList.toggle('todo', todo);
  $('#setupSub').innerHTML = th(todo ? 'ui.setupSub' : 'ui.setupSubDone');
}

/* ---------- navigation ---------- */

function currentTab() {
  var h = (location.hash || '').replace('#', '');
  return TABS[h] ? h : 'status';
}

function showTab(name) {
  $all('#tabs a').forEach(function (a) {
    if (a.getAttribute('data-tab') === name) a.setAttribute('aria-current', 'page');
    else a.removeAttribute('aria-current');
  });
  $all('.panel').forEach(function (p) { p.classList.toggle('active', p.id === 'tab-' + name); });
  document.title = tt('tab.' + name) + ' \u00b7 Synedria';
  if (!loaded[name]) {
    loaded[name] = true;
    TABS[name]($('#tab-' + name));
  }
  // The automatic "is Claude closed?" check runs only on the Sessions page (see xferWatch).
  xferWatch();
}

function reload(name) { loaded[name] = false; if (currentTab() === name) showTab(name); }
function go(name) {
  if (location.hash === '#' + name) showTab(name);
  else location.hash = name;
  closeMenu();
}
function scrollToId(id) {
  var el = document.getElementById(id);
  if (!el) return;
  el.scrollIntoView({ block: 'start', behavior: 'smooth' });
  var cards = el.classList.contains('card') ? [el] : $all('.card', el);
  cards.forEach(function (c) { c.classList.remove('flash'); void c.offsetWidth; c.classList.add('flash'); });
}

/* ---------- page: status ---------- */

function minutesText(sec) {
  if (sec == null) return t('status.unknown');
  if (sec === 0) return t('status.never');
  var m = Math.round(sec / 60);
  if (m < 120) return t('status.afterMin', { n: m });
  // 2.5 in English, 2,5 in Greek, French, German, Spanish: the number in the format of the page language.
  var h = Math.round(m / 6) / 10, hs = String(h);
  try { hs = h.toLocaleString(LANG); } catch (e) { }
  return t('status.afterHours', { n: hs });
}

function healthCard(o) {
  var dot = { ok: 'd-ok', warn: 'd-wn', amber: 'd-am', off: '' }[o.state] || '';
  var tileCls = { ok: 't-ok', warn: 't-wn', amber: 't-am', off: 't-mu' }[o.state] || 't-mu';
  var body;
  if (o.state === 'load') {
    body = '<div class="hc-state"><span class="sk" style="height:20px;width:60%"></span></div><div class="hc-detail">' + skLines(2, [90, 60]) + '</div>';
  } else {
    body = '<div class="hc-state"><span class="dot ' + dot + (o.live ? ' live' : '') + '"></span><span>' + esc(o.title) + '</span></div>' +
      '<div class="hc-detail">' + (o.detail || '') + '</div>' +
      (o.action ? '<button type="button" class="btn btn-sm" data-act="' + esc(o.action.act) + '">' + esc(o.action.label) + ic('arrow-right', 'ic-sm') + '</button>' : '');
  }
  return '<article class="hc" id="hc-' + o.id + '" data-state="' + o.state + '" aria-busy="' + (o.state === 'load' ? 'true' : 'false') + '">' +
    '<div class="hc-top"><span class="hc-label">' + esc(o.label) + '</span><span class="tile ' + tileCls + '">' + ic(o.icon) + '</span></div>' + body + '</article>';
}

function setHealth(o) {
  var old = $('#hc-' + o.id);
  if (!old) return;
  var tmp = document.createElement('div');
  tmp.innerHTML = healthCard(o);
  var nu = tmp.firstChild;
  nu.style.animation = 'none';
  old.parentNode.replaceChild(nu, old);
}

function ccHealth(s) {
  var cc = s.claudeCode || {}, dk = s.desktop || {};
  if (cc.found) {
    var d = esc('v' + (cc.version || '?') + ' \u00b7 ' + t('status.cc.' + cc.source));
    if (dk.installed) d += '<br>' + esc('Claude Desktop v' + (dk.version || '?'));
    return { id: 'cc', icon: 'terminal', label: 'Claude Code', state: 'ok', title: t('health.cc.ok'), detail: d, action: { act: 'programs', label: t('health.cc.action') } };
  }
  return { id: 'cc', icon: 'terminal', label: 'Claude Code', state: 'warn', title: t('health.cc.missing'), detail: esc(t('health.cc.missingText')), action: { act: 'guide', label: t('health.guide') } };
}

function presenceHealth(ph, pres) {
  var o = { id: 'pres', icon: 'presence', label: t('tab.presence'), action: { act: 'presence', label: t('status.goPresence') } };
  ph = ph || {};
  if (ph.installed && pres && pres.presenceDir && !pres.presenceDir.exists) {
    o.state = 'amber'; o.title = t('health.presence.noFolder'); o.detail = '<code>' + esc(pres.presenceDir.path) + '</code>';
  } else if (ph.installed && !ph.scriptCurrent) {
    o.state = 'amber'; o.title = t('health.presence.old'); o.detail = esc(t('presence.scriptOld'));
  } else if (ph.installed) {
    o.state = 'ok'; o.title = t('health.presence.on'); o.live = true;
    var n = 0;
    if (pres) arr(pres.projects).forEach(function (p) { arr(p.records).forEach(function (r) { if (r.status === 'fresh') n++; }); });
    o.detail = esc(pres ? (n ? t('health.presence.activeN', { n: n }) : t('health.presence.activeNone')) : '');
  } else if (ph.partial) {
    o.state = 'amber'; o.title = t('health.presence.partial'); o.detail = esc(t('health.presence.offText'));
  } else {
    o.state = 'off'; o.title = t('health.presence.off'); o.detail = esc(t('health.presence.offText'));
  }
  return o;
}

function remoteHealth(s) {
  var sl = s.sleep || {}, rc = s.remoteControl || {};
  var sleepOk = !!sl.neverOnAC, rcOk = rc.value === true;
  var o = { id: 'remote', icon: 'remote', label: t('health.remote.label'), action: { act: 'remote', label: t('health.remote.action') } };
  if (sleepOk && rcOk) { o.state = 'ok'; o.title = t('health.remote.ready'); o.detail = esc(t('health.remote.textReady')); o.live = true; }
  else if (sleepOk || rcOk) {
    o.state = 'amber'; o.title = t('health.remote.partly');
    o.detail = esc(sleepOk ? t('health.remote.noRc') : t('health.remote.noSleep'));
  } else { o.state = 'off'; o.title = t('health.remote.off'); o.detail = esc(t('health.remote.offText')); }
  return o;
}

function sessionsHealth(r) {
  var o = { id: 'sess', icon: 'sessions', label: t('tab.sessions'), action: { act: 'sessions', label: t('health.sessions.action') } };
  if (!r || !r.ok) { o.state = 'off'; o.title = t('app.error'); o.detail = esc(serverError(r)); return o; }
  if (!r.rootExists) { o.state = 'off'; o.title = t('health.sessions.none'); o.detail = esc(t('sessions.noRoot', { path: r.root }, true)); return o; }
  var P = arr(r.projects), tot = 0, warn = 0;
  P.forEach(function (p) {
    tot += p.sessions;
    if (p.sessions && (!p.underRoot || !p.cwdExists || p.conflicts || arr(p.dupOf).length)) warn++;
  });
  o.detail = esc(tt('health.sessions.projects', { n: P.length }) + ', ' + tt('sessions.nSessions', { n: tot }));
  if (warn) { o.state = 'amber'; o.title = t('health.sessions.warn', { n: warn }); }
  else { o.state = 'ok'; o.title = t('health.sessions.ok'); }
  return o;
}

// Two version numbers, part by part (19.56994.1.0 is the same as 19.56994.1). > 0: a is newer.
function versionCompare(a, b) {
  var x = String(a || '').split('.'), y = String(b || '').split('.');
  for (var i = 0; i < Math.max(x.length, y.length); i++) {
    var d = (parseInt(x[i], 10) || 0) - (parseInt(y[i], 10) || 0);
    if (d) return d;
  }
  return 0;
}
// "Tested with version ..." under the version that was found, and one calm sentence below the list (app/compatibility.json).
function compatLine(tested) { return esc(tested ? t('compat.tested', { v: tested }, true) : t('compat.notRecorded')); }
function compatNote(s) {
  var c = s.compatibility || {}, cc = s.claudeCode || {}, dk = s.desktop || {};
  var pairs = [];
  if (cc.found && cc.version) pairs.push([cc.version, c.claudeCode]);
  if (dk.installed && dk.version) pairs.push([dk.version, c.claudeDesktop]);
  if (pairs.some(function (p) { return p[1] && versionCompare(p[0], p[1]) > 0; })) return note('', th('compat.newer', { v: c.synedria || '' }));
  if (pairs.some(function (p) { return !p[1]; })) return note('', th('compat.unknown', { v: c.synedria || '' }));
  return '';
}

function fmtDay(s) {
  var d = new Date(s);
  if (!s || isNaN(d)) return '';
  var loc = { el: 'el-GR', en: 'en-GB', fr: 'fr-FR', es: 'es-ES' }[LANG] || LANG || 'en-GB';
  return d.toLocaleDateString(loc, { day: 'numeric', month: 'long', year: 'numeric' });
}

// The card "Automatic deletion of old conversations" (GET /api/retention).
function retentionHtml(r) {
  var risk = r.ok ? r.over + r.soon : 0, broken = ['invalid', 'unreadable', 'locked'].indexOf(r.state) >= 0;
  var h = '<div class="card" id="keepCard"><div class="card-head"><span class="tile ' + (risk ? 't-wn' : (broken || !r.ok ? 't-am' : 't-ok')) + '">' + ic(risk ? 'alert' : 'shield') + '</span><div><h3>' +
    esc(t('retention.title')) + '</h3><p>' + esc(t('retention.why')) + '</p></div></div>';
  if (!r.ok) return h + errorBox(serverError(r)) + '</div>';
  if (broken) h += note('amber', th(r.state === 'invalid' ? 'retention.invalid' : 'retention.err.' + r.state));
  else {
    h += stateLine(risk ? 'd-wn' : 'd-ok', risk ? t('retention.stateRisk', { n: risk }) : t('retention.stateOk'));
    if (r.over) h += '<p>' + th('retention.over', { n: r.over }) + '</p>';
    if (r.soon) h += '<p>' + th('retention.soon', { n: r.soon, date: fmtDay(r.firstAt) }) + '</p>';
    if (r.kept) h += '<p class="muted small-t">' + th('retention.kept', { n: r.kept }) + '</p>';
    h += kvRows([
      [t('retention.limit'), esc(t(r.isSet || r.projectFile || r.state === 'managed' ? 'retention.days' : 'retention.daysDefault', { n: r.limit }))],
      [t('retention.total'), esc(r.total)]
    ]);
    if (r.state === 'managed') h += note('', th('retention.managed'));
    else h += r.projectFile ? note('amber', th('retention.projectLow', { n: r.limit, path: r.projectFile })) : '<p class="muted small-t">' + th('retention.project') + '</p>';
  }
  if (r.canRaise || r.canUndo) {
    h += '<div class="actions">' +
      (r.canRaise ? '<button type="button" class="btn btn-primary" id="keepRaise">' + ic('shield') + '<span>' + esc(t('retention.btn', { n: r.target })) + '</span></button>' : '') +
      (r.canUndo ? '<button type="button" class="btn" id="keepUndo">' + ic('history') + '<span>' + esc(t('retention.btnUndo')) + '</span></button>' : '') + '</div>';
  }
  h += '<div id="keepMsg"></div>';
  if (r.canRaise) h += '<p class="muted small-t">' + th('retention.note', { path: r.settingsPath }) + '</p>';
  return h + '<p class="muted small-t">' + th('retention.source') + '</p></div>';
}

function loadRetention() {
  return api('GET', '/api/retention').then(function (r) {
    var box = $('#keep');
    if (!box) return;
    box.innerHTML = retentionHtml(r);
    restoreKept();
    function run(btn, action) {
      busy(btn, true);
      api('POST', '/api/retention', { action: action }).then(function (x) {
        busy(btn, false);
        showActionResult('#keepMsg', x);
        if (x.ok) loadRetention();
      });
    }
    var up = $('#keepRaise'), back = $('#keepUndo');
    if (up) up.addEventListener('click', function () { run(up, 'raise'); });
    if (back) back.addEventListener('click', function () {
      confirmDialog(tt('retention.undoConfirm'), tt('retention.btnUndo'), true).then(function (yes) { if (yes) run(back, 'undo'); });
    });
  });
}

function statusSkeleton() {
  return '<header class="page-head"><div style="width:min(520px,100%)"><span class="sk sk-line" style="width:30%"></span><span class="sk" style="height:32px;width:70%;margin:10px 0 14px"></span>' +
    skLines(1, [85]) + '</div></header><div class="health">' + skCard(2) + skCard(2) + skCard(2) + skCard(2) + '</div>' +
    '<div class="section grid-2">' + skCard(5) + skCard(5) + '</div>';
}

// "Check for a new version": the last answer stays on the page when the tab is drawn again.
var NEWVER = null;
var RELEASE_PAGE = 'https://github.com/DimitrisPapalexiou/synedria/releases/tag/';
function newVersionResult(r) {
  if (!r) return '';
  var h;
  if (r.ok && r.state === 'latest') h = note('ok', th('status.newVer.latest', { v: r.current }));
  else if (r.ok && r.state === 'newer' && /^v\d+\.\d+\.\d+$/.test(r.tag)) {
    h = note('amber', th('status.newVer.newer', { latest: r.tag.slice(1), v: r.current }) +
      ' <a href="' + RELEASE_PAGE + r.tag + '" target="_blank" rel="noopener noreferrer">' + esc(t('status.newVer.link')) + '</a>');
  } else h = note('warn', th('status.newVer.failed'));
  return h + (r.git ? note('', th('status.newVer.git')) : '');
}
function newVersionCard() {
  return '<div class="card" id="newVerCard"><div class="card-head"><span class="tile">' + ic('refresh') + '</span><div><h3>' + esc(t('status.newVer.title')) + '</h3><p>' +
    esc(t('status.newVer.text')) + '</p></div></div><div class="actions" style="margin-top:0"><button type="button" class="btn" id="newVerBtn">' + ic('external') +
    '<span>' + esc(t('status.newVer.btn')) + '</span></button></div><div id="newVerOut" aria-live="polite">' + newVersionResult(NEWVER) + '</div></div>';
}
function checkNewVersion(b) {
  busy(b, true);
  $('#newVerOut').innerHTML = '';
  return api('POST', '/api/version/check').then(function (r) {
    busy(b, false);
    NEWVER = r;
    $('#newVerOut').innerHTML = newVersionResult(r);
  });
}

TABS.status = function (el) {
  el.innerHTML = statusSkeleton();
  api('GET', '/api/status').then(function (s) {
    if (!s.ok) { el.innerHTML = pageHead('status', t('tab.status'), t('tab.status'), '', '') + errorBox(serverError(s)); return; }
    var h = pageHead('status', t('status.computer'), s.computer, esc(t('status.lead')),
      '<button type="button" class="btn" id="statusRefresh">' + ic('refresh') + '<span>' + esc(t('app.refresh')) + '</span></button>');
    h = h.replace('</p></div>', '</p><div class="hero-meta"><span class="chip">' + ic('monitor') + esc(s.os) + '</span><span class="chip">' + ic('user') + esc(s.user) +
      '</span><span class="chip">' + ic('terminal') + 'PowerShell ' + esc(s.powershell) + '</span></div></div>');

    if (!CFG.wizardDone) {
      h += '<div class="cta"><span class="tile">' + ic('setup') + '</span><div><b>' + esc(t('ui.cta.title')) + '</b><span>' + esc(t('ui.cta.text')) + '</span></div>' +
        '<button type="button" class="btn btn-primary js-setup">' + ic('setup') + '<span>' + esc(t('ui.cta.btn')) + '</span></button></div>';
    }

    h += '<div class="section-head mt0"><h2>' + esc(t('health.title')) + '</h2></div><div class="health">' +
      healthCard(ccHealth(s)) +
      healthCard(presenceHealth(s.presenceHooks, null)) +
      healthCard(remoteHealth(s)) +
      healthCard(SESS ? sessionsHealth(SESS) : { id: 'sess', icon: 'sessions', label: t('tab.sessions'), state: 'load' }) +
      '</div>';

    // Automatic deletion of old conversations: read after the page is drawn.
    h += '<section class="section" id="keep">' + skCard(3) + '</section>';

    // Remote access: sleep + Remote Control
    var sl = s.sleep || {}, rc = s.remoteControl || {};
    var lidTxt = sl.lid ? esc(t('status.lid.' + sl.lid.ac)) : esc(t('status.lid.none'));
    h += '<section class="section" id="remote"><div class="section-head"><div><h2>' + esc(t('ui.remote.title')) + '</h2><p>' + esc(t('ui.remote.text')) + '</p></div></div><div class="grid-2">';
    h += '<div class="card" id="sleepCard"><div class="card-head"><span class="tile ' + (sl.neverOnAC ? 't-ok' : 't-am') + '">' + ic('plug') + '</span><div><h3>' + esc(t('status.sleep.title')) + '</h3><p>' + esc(t('status.sleep.why')) + '</p></div></div>' +
      stateLine(sl.neverOnAC ? 'd-ok' : 'd-am', sl.neverOnAC ? t('status.sleep.never') : t('status.sleep.sleeps')) +
      kvRows([
        [t('status.sleep.plan'), esc(sl.scheme ? sl.scheme.name : '')],
        [t('status.sleep.standby'), esc(minutesText(sl.standby ? sl.standby.ac : null))],
        [t('status.sleep.hibernate'), esc(minutesText(sl.hibernate ? sl.hibernate.ac : null))],
        [t('status.sleep.lid'), lidTxt]
      ]) + '<div id="sleepActions"></div>' +
      '<details class="more"><summary>' + ic('chevron') + esc(t('status.lid.howTitle')) + '</summary><ol class="nsteps" style="margin-top:12px">' +
      [1, 2, 3, 4, 5].map(function (i) { return '<li>' + th('status.lid.step' + i) + '</li>'; }).join('') + '</ol></details></div>';

    h += '<div class="card" id="rcCard"><div class="card-head"><span class="tile ' + (rc.value === true ? 't-ok' : 't-mu') + '">' + ic('remote') + '</span><div><h3>Remote Control</h3><p>' + esc(t('status.rc.why')) + '</p></div></div>' +
      stateLine(rc.value === true ? 'd-ok' : '', rc.value === true ? t('status.rc.stateOn') : t('status.rc.stateOff')) +
      (rc.valid ? '' : errorBox(tt('status.rc.invalidDetails', { error: rc.error }))) +
      '<div id="rcActions"></div>' + note('', th('status.rc.desktopPath')) +
      '<details class="more"><summary>' + ic('chevron') + esc(t('ui.advanced')) + '</summary><div style="margin-top:12px">' + kvRows([
        [t('status.rc.file'), '<code>' + esc(rc.settingsPath) + '</code>'],
        [t('status.rc.key'), '<code>remoteControlAtStartup</code> = <code>' + esc(rc.value == null ? t('status.rc.notSet') : String(rc.value)) + '</code>']
      ]) + '</div></details></div></div></section>';

    // Programs + this computer
    var cc = s.claudeCode || {}, dk = s.desktop || {}, g = s.git || {}, st = s.syncthing || {}, pc = s.pcloud || {};
    function prog(icon, name, sub, pills, ok) {
      return '<div class="rowi"><span class="tile ' + (ok ? 't-ok' : 't-mu') + '">' + ic(icon) + '</span><div class="rowi-main"><b>' + esc(name) + '</b>' +
        (sub ? '<div>' + sub + '</div>' : '') + '</div><div class="rowi-end">' + pills + '</div></div>';
    }
    var ccSub = cc.found ? esc(t('status.cc.' + cc.source)) + (cc.onPath ? '' : '<br>' + esc(t('status.cc.notOnPath'))) : '';
    var dkSub = dk.sessionRecords ? esc(t('status.desktopRecords', { n: dk.sessionRecords })) : '';
    var cp = s.compatibility || {};
    if (cc.found) ccSub += '<br>' + compatLine(cp.claudeCode);
    if (dk.installed) dkSub += (dkSub ? '<br>' : '') + compatLine(cp.claudeDesktop);
    var gSub = g.installed ? (g.userName ? esc(t('status.gitName', { name: g.userName }, true)) : esc(t('status.gitNoName'))) : '';
    var rows =
      prog('terminal', 'Claude Code', ccSub, cc.found ? pill('p-ok', 'v' + (cc.version || '?')) : pill('p-wn', t('status.notFound')), cc.found) +
      prog('desktop-app', 'Claude Desktop', dkSub, dk.installed ? pill('p-ok', 'v' + (dk.version || '?')) + (dk.running ? pill('p-bl', t('status.running')) : '') : pill('p-wn', t('status.notFound')), dk.installed) +
      prog('branch', 'Git', gSub, g.installed ? pill('p-ok', 'v' + g.version) : pill('p-wn', t('status.notFound')), g.installed) +
      prog('sync', 'Syncthing', '', st.installed ? pill('p-ok', t('status.installed')) + (st.running ? pill('p-bl', t('status.running')) : pill('p-mu', t('status.notRunning'))) : pill('p-mu', t('status.notInstalled')), st.installed) +
      prog('cloud', 'pCloud', '', (pc.driveP ? pill('p-ok', 'P:\\') : pill('p-mu', t('status.noDriveP'))) + (pc.running ? pill('p-bl', t('status.running')) : ''), pc.driveP) +
      prog('folder', t('status.codeRoot'), '<span class="mono">' + esc(s.codeRoot.path) + '</span>', s.codeRoot.exists ? pill('p-ok', t('status.exists')) : pill('p-wn', t('status.missing')), s.codeRoot.exists);

    // The folder of the projects can be changed here (before, only by a manual edit of config.json).
    var crForm = '<details class="more" data-k="codeRoot"><summary>' + ic('chevron') + esc(t('status.codeRootChange')) + '</summary><div style="margin-top:12px">' +
      '<label class="field"><span>' + esc(t('status.codeRoot')) + '</span><input type="text" id="codeRootIn" class="mono" spellcheck="false" placeholder="D:\\Projects" value="' + esc(s.codeRoot.path) + '">' +
      '<small class="hint">' + th('status.codeRootHelp') + '</small></label>' +
      '<div class="actions" style="margin-top:0"><button type="button" class="btn btn-sm" id="codeRootSave">' + ic('check') + '<span>' + esc(t('transfer.saveFolder')) + '</span></button></div><div id="codeRootMsg"></div></div></details>';
    h += '<section class="section"><div class="grid-2">' +
      '<div class="card" id="programs"><div class="card-head"><span class="tile">' + ic('code') + '</span><div><h3>' + esc(t('status.tools')) + '</h3></div></div><div class="rows">' + rows + '</div>' + compatNote(s) + crForm + '</div>' +
      '<div class="card"><div class="card-head"><span class="tile">' + ic('monitor') + '</span><div><h3>' + esc(t('status.computer')) + '</h3></div></div>' + kvRows([
        [t('status.computerName'), '<b>' + esc(s.computer) + '</b>'],
        [t('status.user'), esc(s.user)],
        [t('status.os'), esc(s.os)],
        [t('status.powershell'), esc(s.powershell)],
        [t('status.synHome'), '<code>' + esc(s.synHome) + '</code>']
      ]) + '<div class="actions"><button type="button" class="btn" id="shortcutBtn">' + ic('shortcut') + '<span>' +
      esc(s.shortcut ? t('status.shortcutAgain') : t('status.shortcut')) + '</span></button>' +
      '<button type="button" class="btn btn-ghost" id="backupsBtn">' + ic('folder') + '<span>' + esc(t('status.openBackups')) + '</span></button>' +
      '<button type="button" class="btn btn-ghost js-stop">' + ic('power') + '<span>' + esc(t('app.stop')) + '</span></button></div><div id="shortcutMsg"></div></div>' +
      '</div></section>';
    h += '<section class="section">' + newVersionCard() + '</section>';

    el.innerHTML = h;
    $('#statusRefresh').addEventListener('click', function () { reload('status'); });
    $('#shortcutBtn').addEventListener('click', function () {
      var b = this; busy(b, true);
      api('POST', '/api/shortcut').then(function (x) { busy(b, false); showActionResult('#shortcutMsg', x); });
    });
    $('#newVerBtn').addEventListener('click', function () { checkNewVersion(this); });
    $('#backupsBtn').addEventListener('click', function () { api('POST', '/api/open-folder', { which: 'backups' }); });
    $('#codeRootSave').addEventListener('click', function () {
      var b = this; busy(b, true);
      api('POST', '/api/config', { codeRoot: $('#codeRootIn').value }).then(function (x) {
        busy(b, false);
        if (x.ok && arr(x.rejected).indexOf('codeRoot') < 0) {
          CFG = x.config || CFG;
          toast(t('presence.saved'), 'ok');
          // Sessions, Server and the transfer card read the projects from this folder.
          loaded.sessions = false; loaded.server = false;
          reload('status');
        } else $('#codeRootMsg').innerHTML = note('warn', x.ok ? th('status.codeRootBad') : msgHtml(x.message || serverError(x)));
      });
    });
    statusActions(s);
    restoreKept();

    // The slower parts of the summary.
    var others = [api('GET', '/api/presence').then(function (p) { if (p.ok) setHealth(presenceHealth(p.hooks, p)); })];
    if (!SESS) others.push(api('GET', '/api/sessions').then(function (r) { if (r.ok) SESS = r; setHealth(sessionsHealth(r)); }));
    // Last: the server answers one request at a time, and this one reads many files the first time.
    Promise.all(others).then(loadRetention);
  });
};

// Buttons of the Status page (sleep, Remote Control).
function statusActions(s) {
  var sl = s.sleep || {}, rc = s.remoteControl || {};
  var sa = $('#sleepActions');
  var h = '<div class="actions">';
  h += '<button type="button" class="btn ' + (sl.neverOnAC ? '' : 'btn-primary') + '" id="sleepNever">' + ic('plug') + '<span>' + esc(t('status.sleep.btnNever')) + '</span></button>';
  if (sl.canRestore) h += '<button type="button" class="btn" id="sleepRestore">' + ic('history') + '<span>' + esc(t('status.sleep.btnRestore')) + '</span></button>';
  h += '</div>';
  if (sl.canRestore && sl.saved) {
    h += '<p class="muted small-t">' + esc(t('status.sleep.savedInfo', { standby: minutesText(sl.saved.standbyAC), hibernate: minutesText(sl.saved.hibernateAC), date: fmtDate(sl.saved.savedAt) })) + '</p>';
  }
  if (sl.hasBattery || sl.lid) h += '<p class="muted small-t">' + esc(t('status.sleep.btnNote')) + '</p>';
  h += '<div id="sleepMsg"></div>';
  sa.innerHTML = h;
  function run(mode, btn) {
    busy(btn, true);
    api('POST', '/api/sleep', { mode: mode }).then(function (x) {
      busy(btn, false);
      showActionResult('#sleepMsg', x);
      if (x.ok) setTimeout(function () { reload('status'); }, 1500);
    });
  }
  $('#sleepNever').addEventListener('click', function () { run('never', this); });
  var rb = $('#sleepRestore');
  if (rb) rb.addEventListener('click', function () { run('restore', this); });

  var ra = $('#rcActions');
  if (!rc.valid) { ra.innerHTML = ''; return; }
  var on = rc.value === true;
  ra.innerHTML = '<div class="actions"><button type="button" class="btn ' + (on ? '' : 'btn-primary') + '" id="rcToggle">' + ic('remote') + '<span>' +
    esc(on ? t('status.rc.btnOff') : t('status.rc.btnOn')) + '</span></button></div><div id="rcMsg"></div>' +
    '<p class="muted small-t">' + esc(t('status.rc.note')) + '</p>';
  $('#rcToggle').addEventListener('click', function () {
    var btn = this;
    busy(btn, true);
    api('POST', '/api/remote-control', { enabled: !on }).then(function (x) {
      busy(btn, false);
      showActionResult('#rcMsg', x);
      if (x.ok) setTimeout(function () { reload('status'); }, 1500);
    });
  });
}

/* ---------- page: sessions ---------- */

var SESS = null;

// The command that continues a conversation in a terminal. The two terminals of Windows read quotes in another way:
// PowerShell takes everything between single quotes as it is (a single quote is written twice; it also accepts the
// curly ones as quotes). Command Prompt knows only double quotes, and no Windows path can have one inside. There, a name
// between two % signs is replaced only when a variable with exactly that name exists.
// The folder is a text inside the conversation, and a conversation can come from another person. With a double quote or a
// line break it is no Windows folder: then the command has no folder at all, so nothing in it can run as a command.
function resumeCommand(shell, cwd, claudePath, id) {
  // Only what a Windows folder can hold. A colon later in the text: cmd reads %NAME:~0,1% as one character of a
  // variable, also inside quotes, and that character can be a quote.
  if (/["<>|?*\u0000-\u001f\u007f-\u009f\u2028\u2029]/.test(cwd || '') || String(cwd || '').indexOf(':', 2) >= 0) cwd = '';
  var what = ' --resume' + (/^[A-Za-z0-9_-]+$/.test(id) ? ' ' + id : '');
  if (shell === 'cmd') {
    var enter = cwd ? (/^\\\\/.test(cwd) ? 'pushd "' : 'cd /d "') + cwd + '" && ' : '';
    return enter + (claudePath ? '"' + claudePath + '"' : 'claude') + what;
  }
  function q(s) { return "'" + String(s).replace(/['\u2018-\u201b]/g, '$&$&') + "'"; }
  // Stop: without the folder, claude does not start in another one.
  return (cwd ? 'cd -LiteralPath ' + q(cwd) + ' -ErrorAction Stop; ' : '') + (claudePath ? '& ' + q(claudePath) : 'claude') + what;
}
// 'ps' or 'cmd', as chosen on the Sessions page (kept in this browser).
var SHELL = '';
function terminalShell() {
  if (!SHELL) { try { SHELL = localStorage.getItem('synedria.shell') || ''; } catch (e) { } }
  return SHELL === 'cmd' ? 'cmd' : 'ps';
}

TABS.sessions = function (el, refresh) {
  el.innerHTML = pageHead('sessions', t('tab.sessions'), t('ui.h.sessions'), esc(t('sessions.lead')),
    '<button type="button" class="btn" id="sessRefresh">' + ic('refresh') + '<span>' + esc(t('app.refresh')) + '</span></button>') +
    '<div id="fileCard"></div><div id="xferCard">' + skCard(3) + '</div>' +
    '<div class="stats" id="sessStats">' + [1, 2, 3, 4, 5].map(function () { return '<div class="stat"><span class="sk sk-tile" style="width:34px;height:34px"></span><div style="flex:1">' + skLines(2, [50, 80]) + '</div></div>'; }).join('') + '</div>' +
    '<div class="toolbar"><label class="search"><span class="sr">' + esc(t('sessions.search')) + '</span>' + ic('search') +
    '<input type="search" id="sessQ" placeholder="' + esc(t('sessions.search')) + '"></label>' +
    '<label class="toggle"><input type="checkbox" id="sessArch" checked>' + esc(t('sessions.showArchived')) + '</label>' +
    '<label class="toggle">' + esc(t('sessions.shell')) + ' <select class="input" id="sessShell"><option value="ps">PowerShell</option><option value="cmd"' + (terminalShell() === 'cmd' ? ' selected' : '') + '>' +
    esc(t('sessions.shellCmd')) + '</option></select></label></div>' +
    '<div id="sessList">' + [1, 2, 3, 4].map(function () { return '<div class="proj"><div class="ph"><span class="sk" style="width:38px;height:38px;border-radius:11px"></span><div class="ph-main">' + skLines(2, [40, 70]) + '</div></div></div>'; }).join('') + '</div><div id="pickBar" class="pick-bar" role="status" hidden></div>';
  var list = $('#sessList');
  $('#sessRefresh').addEventListener('click', function () { var b = this; busy(b, true); SESS = null; TABS.sessions(el, true); });
  $('#sessQ').addEventListener('input', renderSessions);
  $('#sessArch').addEventListener('change', renderSessions);
  $('#sessShell').addEventListener('change', function () {
    SHELL = this.value;
    try { localStorage.setItem('synedria.shell', SHELL); } catch (e) { }
    // Only the commands change: the open projects and the chosen conversations stay as they are.
    $all('#sessList button[data-id]').forEach(function (b) { b.setAttribute('data-cmd', resumeCommand(terminalShell(), b.getAttribute('data-cwd'), (SESS || {}).claudePath, b.getAttribute('data-id'))); });
    $all('#sessList .resume-help').forEach(function (x) { x.textContent = tt(terminalShell() === 'cmd' ? 'sessions.resumeHelpCmd' : 'sessions.resumeHelp'); });
  });
  function toggle(head) {
    var p = head.parentNode;
    var open = !p.classList.contains('open');
    p.classList.toggle('open', open);
    head.setAttribute('aria-expanded', open ? 'true' : 'false');
  }
  list.addEventListener('click', function (e) {
    var b = e.target.closest('button[data-cmd]');
    if (b) { e.stopPropagation(); copyText(b.getAttribute('data-cmd'), b); return; }
    var sb = e.target.closest('button[data-send]');
    if (sb) { e.stopPropagation(); sendSession(sb); return; }
    var fb = e.target.closest('button[data-save]');
    if (fb) { e.stopPropagation(); if (window.SynFile) SynFile.onListClick(fb); return; }
    var rb = e.target.closest('button[data-readable]');
    if (rb) { e.stopPropagation(); if (window.SynReadable) SynReadable.onClick(rb); return; }
    var head = e.target.closest('.ph');
    if (head) toggle(head);
  });
  $('#xferCard').addEventListener('click', xferClick);
  // Save to a file, open a file (file.js).
  if (window.SynFile) {
    list.addEventListener('change', SynFile.onListChange);
    $('#pickBar').addEventListener('click', SynFile.onBarClick);
    SynFile.mount();
  }
  loadTransfer();
  list.addEventListener('keydown', function (e) {
    var head = e.target.closest('.ph');
    if (head && e.target === head && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); toggle(head); }
  });
  if (SESS && !refresh) { renderSessions(); return; }
  api('GET', '/api/sessions' + (refresh ? '?refresh=1' : '')).then(function (r) {
    if (!r.ok) { list.innerHTML = errorBox(serverError(r)); $('#sessStats').innerHTML = ''; return; }
    SESS = r;
    if (refresh) toast(t('ui.refreshed'), 'ok');
    renderSessions();
  });
};

function renderSessions() {
  var r = SESS;
  if (!r) return;
  var list = $('#sessList');
  if (!list) return;
  var P = arr(r.projects);
  if (!r.rootExists) {
    $('#sessStats').innerHTML = '';
    list.innerHTML = '<div class="card">' + emptyState('sessions', t('health.sessions.none'), t('sessions.noRoot', { path: r.root }, true)) + '</div>';
    return;
  }
  var tot = 0, mb = 0, warn = 0, dk = 0;
  P.forEach(function (p) {
    tot += p.sessions; mb += p.sizeMB; dk += p.inDesktop;
    if (p.sessions && (!p.underRoot || !p.cwdExists || p.conflicts || arr(p.dupOf).length)) warn++;
  });
  function stat(icon, cls, n, label) {
    return '<div class="stat"><span class="tile ' + cls + '">' + ic(icon) + '</span><div><b>' + n + '</b><span>' + esc(label) + '</span></div></div>';
  }
  $('#sessStats').innerHTML =
    stat('folder', '', P.length, t('sessions.statProjects')) +
    stat('sessions', '', tot, t('sessions.statSessions')) +
    stat('desktop-app', '', dk, t('sessions.statDesktop')) +
    stat('disk', '', mb.toFixed(0) + ' MB', t('sessions.statSize')) +
    stat('alert', warn ? 't-am' : 't-ok', warn, t('sessions.statWarn'));
  var q = ($('#sessQ').value || '').toLowerCase();
  var showArch = $('#sessArch').checked;
  var h = '';
  P.forEach(function (p) {
    var items = arr(p.items).filter(function (s) { return showArch || !s.archived; });
    var hit = !q || (p.folder + ' ' + p.cwd + ' ' + p.name).toLowerCase().indexOf(q) >= 0;
    var its = items.filter(function (s) { return hit || (s.title + ' ' + s.first + ' ' + s.lastPrompt + ' ' + s.id).toLowerCase().indexOf(q) >= 0; });
    if (!hit && !its.length) return;
    var b = '', hints = [];
    // A warning pill with a tooltip, and the same hint as one visible line under the project.
    function wpill(cls, text, hint) {
      if (hints.indexOf(hint) < 0) hints.push(hint);
      return '<span class="pill ' + cls + '" title="' + esc(hint) + '">' + esc(text) + '</span>';
    }
    if (!p.sessions) b += pill('p-mu', t('sessions.empty'));
    else if (!p.cwd) b += pill('p-wn', t('sessions.noPath'));
    else if (!p.cwdExists) b += wpill('p-wn', t('sessions.codeMissing'), tt('sessions.hint.codeMissing'));
    if (p.cwd && !p.underRoot) b += wpill('p-am', t('sessions.outsideRoot', { root: r.codeRoot }, true), tt('sessions.hint.outside', { root: r.codeRoot }));
    if (p.conflicts) b += wpill('p-wn', t('sessions.conflicts', { n: p.conflicts }), tt('sessions.hint.conflicts'));
    arr(p.dupOf).forEach(function (d) { b += wpill('p-am', t('sessions.dup', { folder: d }, true), tt('sessions.hint.dup')); });
    if (p.worktree) b += pill('p-bl', t('sessions.worktree'));
    if (p.memory) b += pill('p-bl', t('sessions.memory'));
    if (!b) b = pill('p-ok', t('sessions.ok'));
    var open = !!q;
    var letter = (String(p.name || '?').replace(/[^0-9A-Za-z\u0370-\u03ff]/g, '').charAt(0) || '?');
    h += '<div class="proj' + (open ? ' open' : '') + '"><div class="ph" role="button" tabindex="0" aria-expanded="' + (open ? 'true' : 'false') + '">' +
      '<span class="avatar" style="' + avatarStyle(p.name) + '" aria-hidden="true">' + esc(letter) + '</span>' +
      '<div class="ph-main"><div class="pn">' + esc(p.name) + '</div><div class="pc">' + esc(p.cwd || p.folder) + '</div>' +
      (p.cwd ? '<div class="pc">' + esc(t('sessions.folder')) + ' ' + esc(p.folder) + '</div>' : '') + '</div>' +
      '<div class="ph-side"><div class="ph-badges">' + b + '</div><div class="meta"><span>' + ic('sessions') + esc(t('sessions.nSessions', { n: p.sessions })) + '</span><span>' + ic('disk') + p.sizeMB + ' MB</span>' +
      (p.last ? '<span>' + ic('history') + esc(fmtDate(p.last)) + '</span>' : '') + '</div></div>' + ic('chevron', 'chev') +
      hints.map(function (x) { return '<div class="ph-hint">' + ic('info', 'ic-sm') + '<span>' + esc(x) + '</span></div>'; }).join('') +
      '</div><div class="list">' + (its.length ? '<div class="list-hint">' + ic('terminal', 'ic-sm') + '<span class="resume-help">' + esc(t(terminalShell() === 'cmd' ? 'sessions.resumeHelpCmd' : 'sessions.resumeHelp')) + '</span></div>' + (window.SynFile ? SynFile.pickAll(p.folder, its) : '') : '');
    its.forEach(function (s) {
      var cwd = s.cwd || p.cwd;
      var cmd = resumeCommand(terminalShell(), cwd, r.claudePath, s.id);
      var tags = s.inDesktop ? pill('p-bl', t('sessions.inDesktop')) : pill('p-mu', t('sessions.terminalOnly'));
      if (s.archived) tags += pill('p-mu', t('sessions.archived'));
      var size = s.sizeKB >= 1024 ? (s.sizeKB / 1024).toFixed(1) + ' MB' : s.sizeKB + ' KB';
      var sub = [esc(size), s.branch ? ic('branch', 'ic-sm') + ' ' + esc(s.branch) : '', s.entry ? esc(s.entry) : ''].filter(Boolean).join(' \u00b7 ');
      var extra = s.lastPrompt && s.lastPrompt !== s.first ? '<div class="x lp">' + esc(t('sessions.lastPrompt')) + ' ' + esc(s.lastPrompt) + '</div>' : '';
      h += '<div class="s"><div class="d">' + (window.SynFile ? SynFile.pickBox(p.folder, s) : '') + esc(fmtDate(s.last)) + '</div><div class="t"><div>' + tags + '</div><div class="tt">' + esc(s.title || t('sessions.noTitle')) + '</div>' +
        '<div class="x">' + sub + '</div>' + extra + '</div>' +
        '<div class="s-btns"><button type="button" class="btn btn-sm" data-cmd="' + esc(cmd) + '" data-cwd="' + esc(cwd) + '" data-id="' + esc(s.id) + '">' + ic('copy') + '<span>' + esc(t('sessions.copyResume')) + '</span></button>' +
        '<button type="button" class="btn btn-sm" data-save="' + esc(p.folder) + '|' + esc(s.id) + '" data-title="' + esc(s.title || '') + '">' + ic('archive') + '<span>' + esc(t('file.btnSave')) + '</span></button>' +
        (window.SynReadable ? SynReadable.button(p.folder, s) : '') +
        '<button type="button" class="btn btn-sm" data-send="' + esc(p.folder) + '|' + esc(s.id) + '" data-title="' + esc(s.title || '') + '">' + ic('computers') + '<span>' + esc(t('transfer.btnSend')) + '</span></button></div></div>';
    });
    if (!its.length) h += '<div class="s"><div></div><div class="t muted">' + esc(t('sessions.none')) + '</div><div></div></div>';
    h += '</div></div>';
  });
  list.innerHTML = h || '<div class="card">' + emptyState('search', t('ui.empty.title'), t('sessions.nothing')) + '</div>';
  if (window.SynFile) SynFile.listDrawn(r);
}

/* ---------- sessions: send a conversation to another computer, take one from there ---------- */

var XFER = null;   // GET /api/transfer

function fmtSize(bytes) {
  var loc = { el: 'el-GR', en: 'en-GB', fr: 'fr-FR', es: 'es-ES' }[LANG] || LANG || 'en-GB';
  var n = Number(bytes) || 0;
  if (n < 1048576) return Math.max(1, Math.round(n / 1024)).toLocaleString(loc) + ' KB';
  return (n / 1048576).toLocaleString(loc, { maximumFractionDigits: 1 }) + ' MB';
}

// A toast that stays until done() is called: the server answers one request at a time.
function workingToast(text) {
  var box = $('#toasts');
  var el = document.createElement('div');
  el.className = 'toast info';
  el.innerHTML = '<span class="spin"></span><div></div>';
  el.lastChild.textContent = text;
  if (box) box.appendChild(el);
  return function () { if (el.parentNode) el.parentNode.removeChild(el); };
}

// Two requests can be on their way at the same time (the automatic check, "Check again", the reload
// after an action). Only the newest answer draws the card: the notes kept for one redraw (KEPT, the
// plan under a conversation) are put back once, so a second redraw right after the first lost them.
var xferLoadSeq = 0;
function loadTransfer() {
  var card = $('#xferCard');
  if (!card) return Promise.resolve();
  var seq = ++xferLoadSeq;
  return api('GET', '/api/transfer').then(function (r) {
    if (seq !== xferLoadSeq) return;
    if (!$('#xferCard')) return;
    if (!r.ok) { $('#xferCard').innerHTML = '<div class="card">' + errorBox(serverError(r)) + '</div>'; return; }
    XFER = r;
    renderTransfer();
  });
}

function xferRow(p, i, r) {
  var tags = '', several = p.error === 'transfer.err.severalInFile';
  if (several) {
    // A file with several conversations in the transfer folder: it is good, it opens in the other card.
    tags = '<div>' + esc(t('transfer.err.severalInFile')) + '</div>';
  } else if (!p.valid) {
    var newer = p.error === 'transfer.err.newerFormat';
    tags += '<span class="pill p-wn" title="' + esc(tt(newer ? 'transfer.err.newerFormat' : 'transfer.notReadyHint')) + '">' + esc(t(newer ? 'transfer.newerFormatPill' : 'transfer.notReady')) + '</span>';
  } else {
    if (p.sameComputer) tags += pill('p-mu', t('transfer.sentHere'));
    if (p.older) tags += pill('p-mu', t('transfer.older'));
    if (p.present) tags += pill('p-bl', t('transfer.present'));
    if (!p.hasDesktop) tags += pill('p-mu', t('transfer.noDesktopPill'));
  }
  var title = p.valid ? (p.title || t('sessions.noTitle')) : p.name;
  var sub = p.valid ?
    [th('transfer.from', { computer: p.fromComputer }), esc(p.cwd || p.project), esc(fmtDate(p.lastActivityAt || p.createdAt)), esc(fmtSize(p.sizeBytes)), esc(t('transfer.files', { n: p.files }))] :
    [esc(fmtDate(p.modified)), esc(fmtSize(p.sizeBytes))];
  var btns = '';
  if (p.valid && !p.sameComputer) {
    btns = '<div class="actions" style="margin-top:10px"><button type="button" class="btn btn-sm" data-xplan="' + i + '">' + ic('search') + '<span>' + esc(t('transfer.btnPlan')) + '</span></button>' +
      '<button type="button" class="btn btn-sm btn-primary" data-xtake="' + i + '"' + (r.claudeRunning ? ' disabled aria-disabled="true"' : '') + '>' + ic('computers') + '<span>' + esc(t('transfer.btnTake')) + '</span></button></div>' +
      (r.claudeRunning ? '<p class="muted small-t" style="margin:6px 0 0">' + esc(t('transfer.takeLocked')) + '</p>' : '');
  }
  return '<div class="rowi xfer-i" id="xfer-' + i + '"><span class="tile ' + (p.valid ? '' : 't-wn') + '">' + ic(p.valid ? 'sessions' : 'alert') + '</span><div class="rowi-main"><b>' + esc(title) + '</b>' +
    '<div>' + sub.join(' \u00b7 ') + '</div>' + (tags ? '<div class="xfer-tags">' + tags + '</div>' : '') + btns + '<div class="xfer-out" id="xferOut-' + i + '"></div></div></div>';
}

function renderTransfer() {
  var card = $('#xferCard'), r = XFER;
  if (!card || !r) return;
  var P = arr(r.packages);
  var others = P.filter(function (p) { return p.valid && !p.sameComputer; });
  var h = '<div class="card xfer" id="xfer"><div class="card-head"><span class="tile">' + ic('computers') + '</span><div><h3>' + esc(t('transfer.title')) + '</h3><p>' + esc(t('transfer.lead')) + '</p></div>' +
    '<button type="button" class="btn btn-sm" id="xferRefresh">' + ic('refresh') + '<span>' + esc(t('app.refresh')) + '</span></button></div>' +
    '<p class="muted small-t xfer-privacy">' + ic('lock', 'ic-sm') + '<span>' + esc(t('transfer.privacy')) + '</span></p>';
  if (r.claudeRunning && others.length) {
    h += xferRunningNote() + '<div class="actions" style="margin-top:8px"><button type="button" class="btn btn-sm" id="xferCheck">' + ic('refresh') + '<span>' + esc(t('move.btnCheckAgain')) + '</span></button></div>';
  }
  h += '<div id="xferMsg"></div>';
  if (!P.length) h += emptyState('computers', t('ui.empty.title'), t('transfer.empty'));
  else {
    h += '<div class="rows xfer-list">';
    P.forEach(function (p, i) { h += xferRow(p, i, r); });
    h += '</div>';
  }
  // A team without an own transfer folder, or no shared folder at all: the folder must be chosen first.
  if (r.dirProblem) h += note('amber', th(r.dirProblem, { dir: r.dir }));
  h += '<details class="more"' + (r.dirProblem ? ' open' : '') + '><summary>' + ic('chevron') + esc(t('transfer.folder')) + ' <span class="mono">' + esc(r.dir) + '</span></summary><div style="margin-top:12px">' +
    (r.dirExists ? '' : '<p class="muted small-t" style="margin-top:0">' + esc(t('transfer.folderMissing')) + '</p>') +
    '<label class="field"><span>' + esc(t('transfer.changeFolder')) + '</span><input type="text" id="xferDir" class="mono" spellcheck="false" value="' + esc(r.dirProblem ? '' : r.dir) + '"><small class="hint">' + esc(t('transfer.folderHelp')) + '</small></label>' +
    '<div class="actions" style="margin-top:0"><button type="button" class="btn btn-sm" id="xferDirSave">' + ic('check') + '<span>' + esc(t('transfer.saveFolder')) + '</span></button>' +
    (r.dirExists ? '<button type="button" class="btn btn-sm btn-ghost" id="xferOpen">' + ic('folder') + '<span>' + esc(t('transfer.openFolder')) + '</span></button>' : '') + '</div></div></details>';
  var H = arr(r.imports);
  if (H.length) {
    h += '<details class="more"' + (xferHistOpen ? ' open' : '') + '><summary>' + ic('chevron') + esc(t('transfer.history')) + '</summary><div class="tbl-wrap" style="margin-top:12px"><table class="tbl"><tbody>';
    H.forEach(function (m) {
      h += '<tr><td>' + esc(fmtDate(m.at)) + '</td><td>' + esc(m.conversations > 1 ? t('file.history', { n: m.conversations }) + ' ' : '') + esc(m.title || '') + (m.conversations > 1 ? ', ...' : '') + '<div class="muted small-t">' + th('transfer.from', { computer: m.fromComputer }) + ' \u00b7 ' + esc(t('transfer.files', { n: m.files })) + '</div>' + (m.interrupted && !m.undoneAt ? '<div class="small-t">' + esc(t('transfer.interrupted')) + '</div>' : '') + '</td><td>' +
        (m.undoneAt ? pill('p-mu', t('move.undoneAt', { date: fmtDate(m.undoneAt) })) : '<button type="button" class="btn btn-sm" data-xundo="' + esc(m.manifest) + '">' + ic('history') + '<span>' + esc(t('move.btnUndo')) + '</span></button>') + '</td></tr>';
    });
    h += '</tbody></table></div><div id="xferUndoMsg"></div></details>';
  }
  h += '</div>';
  card.innerHTML = h;
  restoreKept();
  xferWatch();
}

// "Claude is open": what to do, and one line on why the X of the window is not enough.
function xferRunningNote() {
  return note('warn', th('transfer.quitClaude') + '<br>' + esc(t('transfer.quitHow')));
}

// While the "Claude is open" box is shown, the page asks the server every few seconds, so the "Take"
// buttons work again without a click on "Check again". The timer runs only while the person can see
// the box: it stops when the box goes away (Claude closed), on every other page (the Sessions panel
// stays in the document when it is hidden, so the box alone does not tell), while the setup is open
// and while the browser tab is hidden. showTab, the setup and visibilitychange start it again.
var xferTimer = null;
var xferPolling = false;   // one question at a time: the next tick waits for the answer of the previous one
function xferWatchStop() { if (xferTimer) { clearInterval(xferTimer); xferTimer = null; } }
// The plan of an open file waits for the same thing (file.js).
function xferFileWaits() { return !!(window.SynFile && SynFile.waiting()); }
function xferWatchWanted() {
  return ((XFER && XFER.claudeRunning && !!$('#xferCheck')) || xferFileWaits()) && !document.hidden && currentTab() === 'sessions' &&
    !(window.SynWizard && SynWizard.isOpen());
}
function xferWatch() {
  if (!xferWatchWanted()) { xferWatchStop(); return; }
  if (xferTimer) return;
  xferTimer = setInterval(xferWatchTick, 4000);
}
function xferWatchTick() {
  if (!xferWatchWanted()) { xferWatchStop(); return; }
  if (xferPolling) return;
  var a = document.activeElement;
  // Not in the middle of an action, and not while the person types or chooses inside the card.
  if ($('#xferCard .busy') || (a && a.closest && a.closest('#xferCard') && /^(INPUT|SELECT|TEXTAREA)$/.test(a.tagName))) return;
  xferPolling = true;
  api('GET', '/api/claude-running').then(function (x) {
    xferPolling = false;
    if (!x.ok || x.claudeRunning || !($('#xferCheck') || xferFileWaits())) return;
    xferWatchStop();
    if (window.SynFile) SynFile.claudeClosed();
    // Keep what is shown under each conversation (the plan), without the note that is no longer true.
    $all('#xferCard .xfer-out').forEach(function (out) {
      $all('.xfer-running', out).forEach(function (n) { n.parentNode.removeChild(n); });
      if (out.id && out.innerHTML) KEPT['#' + out.id] = { html: out.innerHTML, at: Date.now() };
    });
    loadTransfer();
  });
}
document.addEventListener('visibilitychange', function () { if (document.hidden) xferWatchStop(); else xferWatch(); });

// One click handler for the whole card (its content is drawn again after every action).
function xferClick(e) {
  var b = e.target.closest('button');
  if (!b) return;
  if (b.id === 'xferRefresh' || b.id === 'xferCheck') { busy(b, true); loadTransfer(); return; }
  if (b.id === 'xferOpen') { api('POST', '/api/open-folder', { which: 'transfer' }); return; }
  if (b.id === 'xferDirSave') {
    busy(b, true);
    api('POST', '/api/config', { transferDir: $('#xferDir').value }).then(function (x) {
      busy(b, false);
      if (!x.ok) { toast(serverError(x), 'warn'); return; }
      CFG = x.config || CFG;
      // An empty field, or the folder with the problem typed again: not "saved", the reason stays on the card.
      Promise.resolve(loadTransfer()).then(function () {
        if (XFER && XFER.dirProblem) toast(tt(XFER.dirProblem, { dir: XFER.dir }), 'warn'); else toast(t('presence.saved'), 'ok');
      });
    });
    return;
  }
  if (b.hasAttribute('data-xplan')) { xferRun(+b.getAttribute('data-xplan'), false, b, {}); return; }
  if (b.hasAttribute('data-xtake')) { xferRun(+b.getAttribute('data-xtake'), true, b, {}); return; }
  if (b.hasAttribute('data-xundo')) { xferUndo(b); }
}

function xferRun(i, apply, btn, opts) {
  var p = XFER.packages[i];
  var out = $('#xferOut-' + i);
  var sel = out ? out.querySelector('select[data-xtarget]') : null;
  var target = opts.targetCwd != null ? opts.targetCwd : (sel ? sel.value : '');
  busy(btn, true);
  var done = workingToast(tt('transfer.working'));
  api('POST', '/api/transfer/import', { package: p.name, apply: apply, targetCwd: target, force: !!opts.force }).then(function (r) {
    busy(btn, false); done();
    if (apply && !r.applied && r.needsConfirm && r.message && r.message.key === 'transfer.err.localNewer') {
      confirmDialog(tt('transfer.confirmNewer', { computer: r.fromComputer || p.fromComputer, n: r.conflict }), tt('transfer.btnReplace'), true).then(function (yes) {
        if (yes) xferRun(i, true, btn, { targetCwd: target, force: true });
        else xferShow(i, r);
      });
      return;
    }
    xferShow(i, r, apply);
  });
}

// No answer came for an import or an undo. Synedria goes on with it. The page waits until Synedria answers
// again, then it reads the lists: "Imported conversations" is open and shows what happened.
var xferHistOpen = false;
function xferAfterLost(tries) {
  xferHistOpen = true;
  return api('GET', '/api/claude-running').then(function (x) {
    if (x.lost) { if (tries > 0) setTimeout(function () { xferAfterLost(tries - 1); }, 5000); return; }
    return api('GET', '/api/sessions?refresh=1').then(function (s) {
      if (s.ok) { SESS = s; renderSessions(); }
      return loadTransfer();
    });
  });
}

// apply: this was an import, not only a look at the plan.
function xferShow(i, r, apply) {
  var out = $('#xferOut-' + i);
  if (!out) return;
  var h = xferPlanHtml(r);
  if (r.lost && apply) { h = note('amber', esc(t('transfer.lost'))); xferAfterLost(120); }
  else if (!r.ok && !r.message) h = errorBox(serverError(r));
  out.innerHTML = h;
  KEPT['#xferOut-' + i] = { html: h, at: Date.now() };
  if (r.applied) {
    // The Claude folders changed: draw the list of sessions and the card again.
    api('GET', '/api/sessions?refresh=1').then(function (x) { if (x.ok) { SESS = x; renderSessions(); } });
    loadTransfer();
  }
}

// Lines inside the transcript that the person must know about before the import. Also used by file.js.
function xferWarnHtml(r) {
  return (r.bypass ? note('warn', th('transfer.plan.bypass')) : '') + (r.worktreeState ? note('amber', esc(t('transfer.plan.worktree'))) : '');
}

function xferPlanHtml(r) {
  var h = '';
  if (r.applied) {
    h += note(r.ok ? 'ok' : 'warn', msgHtml(r.message) + (r.ok && r.message && r.message.key === 'transfer.imported' ? '<br>' + esc(t('transfer.alsoRemote')) : '') + (r.manifest ? '<br>' + esc(t('move.manifest')) + ' <code>' + esc(r.manifest) + '</code>' : ''));
    arr(r.errors).forEach(function (e) { h += errorBox(e); });
    return h;
  }
  if (r.message) h += note(r.ok ? 'amber' : 'warn', msgHtml(r.message));
  if (r.pathMode === 'choose') {
    h += '<div class="note amber">' + ic('alert') + '<div>' + th('transfer.choose', { cwd: r.cwd }) +
      '<select class="input" data-xtarget style="margin-top:8px;display:block;max-width:100%"><option value="">' + esc(t('transfer.chooseOpt')) + '</option>' +
      arr(r.candidates).map(function (c) { return '<option value="' + esc(c) + '">' + esc(c) + '</option>'; }).join('') + '</select></div></div>';
    return h;
  }
  if (!r.ok) return h;
  var d = r.desktop || {};
  var deskTxt = d.mode === 'record' ? t('transfer.plan.desktopYes', { title: r.title }) : (d.mode === 'none' ? t('transfer.plan.desktopNone') : t('transfer.plan.desktopNoRecord'));
  h += '<div class="card-head" style="margin:12px 0 8px"><span class="tile">' + ic('search') + '</span><div><h3>' + esc(t('transfer.planTitle')) + '</h3></div></div>';
  h += kvRows([
    [t('transfer.plan.code'), '<code>' + esc(r.targetCwd) + '</code>'],
    [t('transfer.plan.history'), '<code>' + esc(r.projectPath) + '</code>'],
    [t('transfer.plan.desktop'), deskTxt + (d.dir ? '<br><code>' + esc(d.dir) + '</code>' : '')]
  ]);
  h += '<p class="small-t" style="margin:10px 0 0">' + esc(t('transfer.plan.counts', { add: r.add, same: r.same, replace: r.replace })) + '</p>';
  // Continued on both computers: each one has messages that the other does not have.
  if (r.both) h += note('warn', th('transfer.plan.both', { n: r.both }));
  if (r.conflict) h += note('amber', esc(t('transfer.plan.conflict', { n: r.conflict })));
  if (r.add + r.replace + r.conflict === 0) h += note('', esc(t('transfer.plan.nothing')));
  if (r.pathMode === 'changed') h += note('amber', th('transfer.experimental', { target: r.targetCwd, source: r.cwd }));
  if (d.mode === 'record' && !d.sameAccount) h += note('amber', esc(t('transfer.plan.otherAccount')));
  if (d.tombstone) h += note('amber', esc(t('transfer.plan.tombstone')));
  if (r.archived) h += note('', esc(t('transfer.plan.archived')));
  h += xferWarnHtml(r);
  if (d.mode === 'record') h += note('', esc(t('transfer.plan.defaults')));
  var items = arr(r.items);
  if (items.length) {
    h += '<div class="tbl-wrap" style="margin-top:12px"><table class="tbl"><thead><tr><th>' + esc(t('move.colItem')) + '</th><th>' + esc(t('move.colAction')) + '</th></tr></thead><tbody>';
    items.forEach(function (it) {
      var act = { add: pill('p-ok', t('transfer.act.add')), same: pill('p-mu', t('transfer.act.same')), replace: pill('p-bl', t('transfer.act.replace')), conflict: pill('p-am', t('transfer.act.conflict')) }[it.action] || esc(it.action);
      h += '<tr><td class="mono small-t">' + esc(it.name) + ' <span class="muted">' + esc(fmtSize(it.size)) + '</span></td><td>' + act + '</td></tr>';
    });
    h += '</tbody></table></div>';
  }
  // Own wrapper: the automatic check removes this note when Claude is closed (see xferWatch).
  if (r.claudeRunning) h += '<div class="xfer-running">' + xferRunningNote() + '</div>';
  return h;
}

// The question before an Undo. First the server counts the conversations that continued here after the import.
function xferUndoAsk(manifest) {
  return api('POST', '/api/transfer/undo', { manifest: manifest, check: true }).then(function (x) {
    var more = x.ok && x.changed ? ' ' + tt('transfer.undoChanged', { n: x.changed }) : '';
    return confirmDialog(tt('transfer.undoConfirm') + more, tt('move.btnUndo'), !!more);
  });
}

function xferUndo(b) {
  xferUndoAsk(b.getAttribute('data-xundo')).then(function (yes) {
    if (!yes) return;
    busy(b, true);
    api('POST', '/api/transfer/undo', { manifest: b.getAttribute('data-xundo') }).then(function (x) {
      busy(b, false);
      if (x.lost) { var um = $('#xferUndoMsg'); if (um) um.innerHTML = note('amber', esc(t('transfer.lost'))); xferAfterLost(120); return; }
      showActionResult('#xferUndoMsg', x);
      arr(x.errors).forEach(function (e) { var el = $('#xferUndoMsg'); if (el) el.innerHTML += errorBox(e); });
      api('GET', '/api/sessions?refresh=1').then(function (s) { if (s.ok) { SESS = s; renderSessions(); } });
      setTimeout(loadTransfer, 1500);
    });
  });
}

// "Send to another computer" on a session row: one zip file in the transfer folder.
function sendSession(btn) {
  var parts = (btn.getAttribute('data-send') || '').split('|');
  var title = btn.getAttribute('data-title') || t('sessions.noTitle');
  var dir = XFER ? XFER.dir : '';
  // First the check for keys and passwords (readable.js): its warning is part of the question.
  busy(btn, true);
  (window.SynReadable ? SynReadable.warning([{ project: parts[0], id: parts[1] }]) : Promise.resolve('')).then(function (warn) {
    busy(btn, false);
    return confirmDialog(tt('transfer.sendConfirm', { title: title, dir: dir }) + warn, tt('transfer.btnSend'), false);
  }).then(function (yes) {
    if (!yes) return;
    busy(btn, true);
    var done = workingToast(tt('transfer.working'));
    api('POST', '/api/transfer/export', { project: parts[0], id: parts[1] }).then(function (x) {
      busy(btn, false); done();
      if (x.message && x.message.vars && x.sizeBytes != null) x.message.vars.size = fmtSize(x.sizeBytes);
      var h = note(x.ok ? 'ok' : 'warn', (x.message ? msgHtml(x.message) : esc(serverError(x))));
      arr(x.warnings).forEach(function (k) { h += note('amber', esc(t(k))); });
      var el = $('#xferMsg');
      if (el) { el.innerHTML = h; KEPT['#xferMsg'] = { html: h, at: Date.now() }; }
      toast(x.ok ? t('app.done') : serverError(x), x.ok ? 'ok' : 'warn');
      if (x.ok) { loadTransfer().then(function () { scrollToId('xfer'); }); }
    });
  });
}

/* ---------- page: presence ---------- */

var presTimer = null;
var PRES_DIRTY = false;   // the settings fields have changes that are not saved

TABS.presence = function (el) {
  el.innerHTML = pageHead('presence', t('tab.presence'), t('ui.h.presence'), esc(t('presence.lead')),
    '<button type="button" class="btn" id="presRefresh">' + ic('refresh') + '<span>' + esc(t('app.refresh')) + '</span></button>') +
    '<div id="presBody"><div class="grid-2">' + skCard(5) + skCard(5) + '</div><div class="section">' + skCard(3) + '</div></div>';
  $('#presRefresh').addEventListener('click', function () { var b = this; busy(b, true); loadPresence().then(function () { busy(b, false); }); });
  loadPresence();
  clearInterval(presTimer);
  presTimer = setInterval(function () {
    var a = document.activeElement;
    if (currentTab() === 'presence' && !document.hidden && !PRES_DIRTY && !(a && a.closest && a.closest('#presSettings'))) loadPresence(true);
  }, 30000);
};

function loadPresence(quiet) {
  var body = $('#presBody');
  if (!body) return Promise.resolve();
  return api('GET', '/api/presence').then(function (r) {
    if (!r.ok) { body.innerHTML = errorBox(serverError(r)); return; }
    renderPresence(r);
  });
}

function renderPresence(r) {
  var body = $('#presBody');
  var hk = r.hooks || {}, cfg = r.config || {};
  var advOpen = !!($('#presAdv') && $('#presAdv').open);
  // Which person id is in use, and the other names that count as "you" because of it.
  var person = r.person || {}, sameAs = arr(person.sameAs);
  var idSrcKey = person.idSource === 'config' ? 'presence.personIdSrcConfig' : (person.idSource === 'git' ? 'presence.personIdSrcGit' : 'presence.personIdSrcNone');
  PRES_DIRTY = false;
  var h = '<div class="grid-2">';

  // Hooks on this computer
  var stCls = hk.installed ? (hk.scriptCurrent ? 'd-ok' : 'd-am') : (hk.partial ? 'd-am' : '');
  var stTxt = hk.installed ? t('presence.installed') : (hk.partial ? t('presence.partial') : t('presence.notInstalled'));
  h += '<div class="card"><div class="card-head"><span class="tile ' + (hk.installed ? 't-ok' : 't-mu') + '">' + ic('bolt') + '</span><div><h3>' + esc(t('presence.thisPc')) + '</h3><p>' + esc(t('presence.hooksWhat')) + '</p></div></div>' +
    stateLine(stCls, stTxt, hk.installed && hk.scriptCurrent) +
    (hk.installed && !hk.scriptCurrent ? note('amber', esc(t('presence.scriptOld'))) : '') +
    (hk.settingsValid ? '' : errorBox(t('status.rc.invalid'))) +
    '<div class="actions">' +
    '<button type="button" class="btn btn-primary" id="presInstall">' + ic('bolt') + '<span>' + esc(hk.installed ? t('presence.reinstall') : t('presence.install')) + '</span></button>' +
    (hk.installed || hk.partial ? '<button type="button" class="btn" id="presUninstall">' + ic('x') + '<span>' + esc(t('presence.uninstall')) + '</span></button>' : '') +
    '</div><div id="presMsg"></div>' +
    '<p class="muted small-t">' + esc(t('presence.afterInstall')) + '</p>' +
    '<details class="more"><summary>' + ic('chevron') + esc(t('ui.advanced')) + '</summary><div style="margin-top:12px">' + kvRows([
      [t('presence.events'), Object.keys(hk.events || {}).map(function (k) { return hk.events[k] ? pill('p-ok', k) : pill('p-mu', k); }).join('')],
      [t('status.rc.file'), '<code>' + esc(hk.settingsPath) + '</code>'],
      [t('presence.otherHooks'), esc(String(hk.otherHooks || 0))]
    ]) + '</div></details></div>';

  // Settings
  h += '<div class="card" id="presSettings"><div class="card-head"><span class="tile">' + ic('user') + '</span><div><h3>' + esc(t('presence.settings')) + '</h3></div></div>' +
    '<label class="field"><span>' + esc(t('presence.yourName')) + '</span><input type="text" id="cfgName" value="' + esc(cfg.personName || r.me.name) + '"><small class="hint">' + esc(t('presence.yourNameHelp')) + '</small></label>' +
    (person.idInvalid || sameAs.length ? '<div style="margin-bottom:14px">' +
      (person.idInvalid ? note('amber', esc(t('presence.personIdInvalid'))) : '') +
      (sameAs.length ? note('', esc(t('presence.sameAs', { names: sameAs.join(', ') }, true))) : '') + '</div>' : '') +
    '<label class="field"><span>' + esc(t('presence.folder')) + '</span><input type="text" id="cfgDir" class="mono" value="' + esc(cfg.presenceDir) + '"><small class="hint">' + esc(t('presence.folderHelp')) + ' ' +
    (r.presenceDir.exists ? pill('p-ok', t('status.exists')) : pill('p-am', t('presence.folderMissing'))) + '</small></label>' +
    '<details class="more" id="presAdv"><summary>' + ic('chevron') + esc(t('ui.advanced')) + '</summary><div style="margin-top:12px">' +
    '<div class="row"><label class="inline-field">' + esc(t('presence.fresh')) + ' <input type="number" min="1" id="cfgFresh" value="' + esc(cfg.freshMinutes) + '"></label>' +
    '<label class="inline-field">' + esc(t('presence.recent')) + ' <input type="number" min="1" id="cfgRecent" value="' + esc(cfg.recentHours) + '"></label></div>' +
    '<label class="check" style="margin-top:14px"><input type="checkbox" id="cfgDebug"' + (cfg.debug ? ' checked' : '') + '> <span>' + esc(t('presence.debug')) + '</span></label>' +
    '<label class="field" style="margin-top:14px"><span>' + esc(t('presence.personId')) + '</span><input type="text" id="cfgPersonId" class="mono" spellcheck="false" value="' + esc(cfg.personId || '') + '">' +
    '<small class="hint">' + esc(t('presence.personIdHelp')) + ' ' + esc(t(idSrcKey)) + '</small></label></div></details>' +
    '<div class="actions"><button type="button" class="btn btn-primary" id="cfgSave">' + ic('check') + '<span>' + esc(t('presence.save')) + '</span></button>' +
    '<button type="button" class="btn btn-ghost" data-open="presence">' + ic('folder') + '<span>' + esc(t('presence.openFolder')) + '</span></button>' +
    '<button type="button" class="btn btn-ghost" data-open="logs">' + ic('terminal') + '<span>' + esc(t('presence.openLogs')) + '</span></button></div></div>';
  h += '</div>';

  // Who is active
  var P = arr(r.projects);
  h += '<section class="section card"><div class="card-head"><span class="tile t-ok">' + ic('presence') + '</span><div><h3>' + esc(t('presence.whoTitle')) + '</h3>' +
    '<p>' + esc(t('presence.whoHelp', { fresh: cfg.freshMinutes, recent: cfg.recentHours })) + '</p></div></div>';
  if (!P.length && !hk.installed) h += emptyState('bolt', t('ui.presence.notInstalledTitle'), t('ui.presence.notInstalledText'));
  else if (!P.length) h += emptyState('presence', t('ui.presence.nobodyTitle'), t('presence.nobody'));
  else {
    h += '<div class="people">';
    P.forEach(function (p) {
      h += '<div class="pgroup"><div class="pgroup-h">' + ic('folder') + esc(p.project || p.projectId) + '</div>';
      arr(p.records).forEach(function (x) {
        var stp = x.status === 'fresh' ? pill('p-ok', t('presence.st.fresh')) : (x.status === 'recent' ? pill('p-am', t('presence.st.recent')) : pill('p-mu', t('presence.st.old')));
        var dot = x.status === 'fresh' ? 'd-ok live' : (x.status === 'recent' ? 'd-am' : '');
        h += '<div class="prow"><span class="initials" style="' + avatarStyle(x.name) + '" aria-hidden="true">' + esc(initials(x.name)) + '<span class="dot ' + dot + '"></span></span>' +
          '<div class="who"><b>' + esc(x.name) + '</b>' + (x.me ? pill('p-bl', t('presence.you')) : '') + '</div>' +
          '<div class="c hst">' + ic('monitor') + '<span>' + esc(x.host) + '</span>' + (x.thisPc ? pill('p-bl', t('presence.thisPcShort')) : '') + '</div>' +
          '<div class="c br">' + ic('branch') + '<span class="mono">' + esc(x.branch || '-') + '</span></div>' +
          '<div class="c">' + esc(ago(x.lastSeen)) + ' ' + stp + '</div></div>';
      });
      h += '</div>';
    });
    h += '</div>';
  }
  h += '</section>';

  // How it works + repos
  var R = arr(r.repos);
  h += '<div class="section grid-2"><div class="card"><div class="card-head"><span class="tile">' + ic('info') + '</span><div><h3>' + esc(t('presence.howTitle')) + '</h3></div></div><ol class="nsteps">' +
    [1, 2, 3, 4].map(function (i) { return '<li>' + th('presence.how' + i) + '</li>'; }).join('') + '</ol></div>';
  h += '<div class="card"><div class="card-head"><span class="tile">' + ic('branch') + '</span><div><h3>' + esc(t('presence.reposTitle', { root: r.config.codeRoot }, true)) + '</h3><p>' + esc(t('presence.reposHelp')) + '</p></div></div>';
  if (!R.length) h += emptyState('branch', t('ui.empty.title'), t('presence.noRepos'));
  else {
    h += '<div class="rows">';
    R.forEach(function (x) {
      var src = x.source === 'remote' ? pill('p-ok', t('presence.srcRemote')) : (x.source === 'project.json' ? pill('p-ok', t('presence.srcProjectJson')) : pill('p-am', t('presence.noId')));
      h += '<div class="repo"><span class="avatar" style="' + avatarStyle(x.name) + ';width:32px;height:32px;font-size:13px;border-radius:9px" aria-hidden="true">' + esc(String(x.name).charAt(0)) + '</span>' +
        '<div><b>' + esc(x.name) + '</b><div class="mono">' + esc(x.remote || '') + '</div></div>' + src + '</div>';
    });
    h += '</div>';
  }
  h += '</div></div>';

  body.innerHTML = h;
  restoreKept();
  if (advOpen) $('#presAdv').open = true;
  $('#presSettings').addEventListener('input', function () { PRES_DIRTY = true; });

  // Install: first save the name and the folder if they were changed and not saved, then install.
  $('#presInstall').addEventListener('click', function () {
    var b = this; busy(b, true);
    var name = $('#cfgName').value.trim(), dir = $('#cfgDir').value.trim();
    var changed = name !== String(cfg.personName || r.me.name || '') || dir !== String(cfg.presenceDir || '') || !cfg.personName;
    var first = changed ? api('POST', '/api/config', { personName: name, presenceDir: dir }) : Promise.resolve({ ok: true });
    first.then(function (c) {
      if (!c.ok) { busy(b, false); showActionResult('#presMsg', c); return; }
      if (c.config) CFG = c.config;
      api('POST', '/api/presence/install', { language: LANG }).then(function (x) { busy(b, false); showActionResult('#presMsg', x); if (x.ok) setTimeout(loadPresence, 1400); });
    });
  });
  var un = $('#presUninstall');
  if (un) un.addEventListener('click', function () {
    var b = this;
    confirmDialog(tt('presence.uninstallConfirm'), tt('presence.uninstall'), true).then(function (yes) {
      if (!yes) return;
      busy(b, true);
      api('POST', '/api/presence/uninstall').then(function (x) { busy(b, false); showActionResult('#presMsg', x); if (x.ok) setTimeout(loadPresence, 1400); });
    });
  });
  $('#cfgSave').addEventListener('click', function () {
    var b = this; busy(b, true);
    api('POST', '/api/config', {
      personName: $('#cfgName').value, presenceDir: $('#cfgDir').value, personId: $('#cfgPersonId').value,
      freshMinutes: $('#cfgFresh').value, recentHours: $('#cfgRecent').value, debug: $('#cfgDebug').checked
    }).then(function (x) {
      busy(b, false);
      if (x.ok) {
        CFG = x.config || CFG;
        // A person id that is not valid is not saved: say so and keep what the person typed on the screen.
        if (arr(x.rejected).indexOf('personId') >= 0) { toast(tt('presence.personIdInvalid'), 'warn'); return; }
        toast(t('presence.saved'), 'ok'); loadPresence();
      }
      else toast(serverError(x), 'warn');
    });
  });
  $all('[data-open]', body).forEach(function (b) {
    b.addEventListener('click', function () {
      api('POST', '/api/open-folder', { which: b.getAttribute('data-open') }).then(function (x) { if (!x.ok) toast(t('presence.folderMissing') + ': ' + (x.path || ''), 'warn'); });
    });
  });
}

// The last result notes, put back once when the page is drawn again a moment later (reload after an action).
var KEPT = {};
function restoreKept() {
  Object.keys(KEPT).forEach(function (sel) {
    var k = KEPT[sel], el = $(sel);
    if (el && Date.now() - k.at < 15000) el.innerHTML = k.html;
    delete KEPT[sel];
  });
}

// The action worked, but the person must know something: {warning: {key, vars}} as an amber note.
function warningNote(x) {
  return (x && x.warning && typeof x.warning === 'object') ? note('amber', msgText(x.warning)) : '';
}

// Shows {ok, message:{key,vars}, backup, warning:{key,vars}} under an action button.
function showActionResult(sel, x) {
  var el = $(sel);
  if (!el) return;
  // A {key, vars} message is a trusted locale string with escaped vars; anything else is plain text.
  var h = (x.message && typeof x.message === 'object') ? msgText(x.message) : esc(x.ok ? t('app.done') : serverError(x));
  if (x.backup) h += '<br>' + esc(t('app.backupAt')) + ' <code>' + esc(x.backup) + '</code>';
  el.innerHTML = note(x.ok ? 'ok' : 'warn', h) + warningNote(x);
  KEPT[sel] = { html: el.innerHTML, at: Date.now() };
  if (x.ok) toast(x.message ? tt(x.message.key, x.message.vars || {}) : t('app.done'), 'ok');
}

/* ---------- page: move ---------- */

var MOVE_PLAN = null;

function moveFlow(step) {
  var labels = [t('ui.flow.choose'), t('ui.flow.check'), t('ui.flow.move')];
  return labels.map(function (l, i) {
    var cls = i + 1 < step ? 'done' : (i + 1 === step ? 'on' : '');
    return '<div class="flow-i ' + cls + '"><i>' + (i + 1 < step ? ic('check', 'ic-sm') : (i + 1)) + '</i><span>' + esc(l) + '</span></div>';
  }).join('');
}

TABS.move = function (el) {
  el.innerHTML = pageHead('move', t('tab.move'), t('ui.h.move'), esc(t('move.lead')), '') +
    '<div class="flow" id="mvFlow">' + moveFlow(1) + '</div>' +
    note('amber', th('move.desktopWarn')) +
    '<div class="grid-2 section" style="margin-top:18px"><div class="card"><div class="card-head"><span class="tile">' + ic('folder') + '</span><div><h3>' + esc(t('move.step1')) + '</h3></div></div>' +
    '<label class="field"><span>' + esc(t('move.from')) + '</span><select id="mvFrom" class="input"><option value="">' + esc(t('app.loading')) + '</option></select></label>' +
    '<label class="field"><span>' + esc(t('move.to')) + '</span><select id="mvPick" class="input"><option value="">' + esc(t('app.loading')) + '</option></select></label>' +
    '<label class="field"><span>' + esc(t('move.orType')) + '</span><input type="text" id="mvTo" class="mono" spellcheck="false" placeholder="C:\\dev\\myapp"><small class="hint" id="mvToName"></small></label>' +
    '<div class="actions"><button type="button" class="btn btn-primary" id="mvPlan">' + ic('search') + '<span>' + esc(t('move.btnPlan')) + '</span></button></div></div>' +
    '<div class="card"><div class="card-head"><span class="tile t-gr">' + ic('info') + '</span><div><h3>' + esc(t('move.whenTitle')) + '</h3></div></div><ol class="nsteps">' +
    [1, 2, 3].map(function (i) { return '<li>' + th('move.when' + i) + '</li>'; }).join('') + '</ol></div></div>' +
    '<div id="mvResult" class="section" style="margin-top:18px"></div>' +
    '<section class="section card"><div class="card-head"><span class="tile">' + ic('history') + '</span><div><h3>' + esc(t('move.history')) + '</h3></div></div><div id="mvHistory">' + skLines(2) + '</div></section>';

  var sel = $('#mvFrom');
  function loadFrom(r) {
    var P = arr(r.projects).filter(function (p) { return p.sessions > 0 || p.memory; });
    sel.innerHTML = '<option value="">' + esc(t('move.choose')) + '</option>' + P.map(function (p) {
      return '<option value="' + esc(p.folder) + '" data-cwd="' + esc(p.cwd) + '" data-root="' + (p.underRoot ? '1' : '0') + '">' +
        esc((p.cwd || p.folder) + '  (' + t('sessions.nSessions', { n: p.sessions }) + ')') + '</option>';
    }).join('');
    sel._codeRoot = r.codeRoot;
  }
  if (SESS) loadFrom(SESS);
  else api('GET', '/api/sessions').then(function (r) { if (r.ok) { SESS = r; loadFrom(r); } });

  // Folders under the code folder: choose one, or write the path below.
  var pick = $('#mvPick');
  api('GET', '/api/folders').then(function (f) {
    var F = arr(f.folders);
    pick.innerHTML = '<option value="">' + esc(t('move.pickFolder', { root: f.root || '' }, true)) + '</option>' +
      F.map(function (p) { return '<option value="' + esc(p) + '">' + esc(p) + '</option>'; }).join('');
    syncPick();
  });
  function syncPick() {
    var v = $('#mvTo').value.trim().toLowerCase();
    pick.value = '';
    for (var i = 0; i < pick.options.length; i++) if (pick.options[i].value && pick.options[i].value.toLowerCase() === v) { pick.selectedIndex = i; break; }
  }
  pick.addEventListener('change', function () {
    if (!pick.value) return;
    $('#mvTo').value = pick.value;
    updateToName();
    $('#mvResult').innerHTML = '';
    $('#mvFlow').innerHTML = moveFlow(1);
  });

  sel.addEventListener('change', function () {
    var o = sel.options[sel.selectedIndex];
    var cwd = o ? o.getAttribute('data-cwd') : '';
    if (cwd && o.getAttribute('data-root') === '0' && sel._codeRoot) {
      $('#mvTo').value = sel._codeRoot.replace(/\\+$/, '') + '\\' + cwd.split(/[\\\/]/).pop();
    }
    syncPick();
    updateToName();
    $('#mvResult').innerHTML = '';
    $('#mvFlow').innerHTML = moveFlow(1);
  });
  function updateToName() {
    var v = $('#mvTo').value.trim();
    $('#mvToName').textContent = v ? tt('move.toFolder', { name: v.replace(/[\\\/]+$/, '').replace(/[^A-Za-z0-9]/g, '-') }) : '';
  }
  $('#mvTo').addEventListener('input', function () { syncPick(); updateToName(); $('#mvResult').innerHTML = ''; $('#mvFlow').innerHTML = moveFlow(1); });
  $('#mvPlan').addEventListener('click', function () { runMove(false, this); });
  loadMoveHistory();
};

function runMove(apply, btn) {
  var from = $('#mvFrom').value, to = $('#mvTo').value.trim();
  var out = $('#mvResult');
  if (!from || !to) { out.innerHTML = errorBox(t('move.err.missing')); return; }
  busy(btn, true);
  out.innerHTML = skCard(4);
  api('POST', '/api/move', { from: from, to: to, apply: apply }).then(function (r) {
    busy(btn, false);
    MOVE_PLAN = r;
    if (!r.items && !r.ok) { out.innerHTML = errorBox(serverError(r)); return; }
    var h = '<div class="card">';
    if (r.applied || (apply && r.message)) {
      h += note(r.ok ? 'ok' : 'warn', msgHtml(r.message) + (r.manifest ? '<br>' + esc(t('move.manifest')) + ' <code>' + esc(r.manifest) + '</code>' : ''));
      arr(r.errors).forEach(function (e) { h += errorBox(serverError({ error: e })); });
    } else if (r.message) {
      h += note('warn', msgHtml(r.message));
    }
    if (!r.applied) {
      h += '<div class="card-head" style="margin-top:6px"><span class="tile">' + ic('search') + '</span><div><h3>' + esc(t('move.planTitle')) + '</h3><p>' + esc(t('move.counts', { move: r.move, skip: r.skip })) + '</p></div></div>' + kvRows([
        [t('move.fromFolder'), '<code>' + esc(r.fromPath) + '</code>'],
        [t('move.toFolderLabel'), '<code>' + esc(r.toPath) + '</code>'],
        [t('move.codeHere'), r.toCodeExists ? pill('p-ok', t('status.exists')) : pill('p-am', t('move.codeMissing'))]
      ]);
      h += '<div class="tbl-wrap" style="margin-top:14px"><table class="tbl"><thead><tr><th>' + esc(t('move.colItem')) + '</th><th>' + esc(t('move.colAction')) + '</th><th>' + esc(t('move.colTarget')) + '</th></tr></thead><tbody>';
      arr(r.items).forEach(function (it) {
        var act = it.action === 'move' ? pill('p-ok', t('move.act.move')) : (it.action === 'merge' ? pill('p-bl', t('move.act.merge')) : pill('p-am', t('move.act.skip')));
        h += '<tr><td class="mono small-t">' + esc(it.name) + (it.inDesktop ? ' ' + pill('p-bl', t('sessions.inDesktop')) : '') + '</td><td>' + act + '</td><td class="mono small-t">' + esc(it.dst) + '</td></tr>';
      });
      h += '</tbody></table></div>';
      if (r.ok && r.move > 0) {
        if (r.claudeRunning) h += note('warn', th('move.quitClaude'));
        // Sessions of Claude Desktop will not open from its list after the move: red, with a tick to confirm.
        if (r.desktopSessions > 0) h += '<div class="note warn">' + ic('alert') + '<div><b>' + esc(t('move.desktopCount', { n: r.desktopSessions })) + '</b>' +
          '<label class="check" style="margin-top:8px"><input type="checkbox" id="mvAck"> <span>' + esc(t('move.ackDesktop', { n: r.desktopSessions })) + '</span></label></div></div>';
        h += '<div class="actions"><button type="button" class="btn btn-danger" id="mvApply"' + (r.claudeRunning ? ' disabled aria-disabled="true"' : '') + '>' + ic('move') + '<span>' + esc(t('move.btnApply')) + '</span></button>' +
          (r.desktopSessions > 0 ? pill('p-wn', t('move.desktopCount', { n: r.desktopSessions })) : '') +
          '<button type="button" class="btn" id="mvAgain">' + ic('refresh') + '<span>' + esc(t('move.btnCheckAgain')) + '</span></button></div>';
        if (r.claudeRunning) h += '<p class="muted small-t">' + esc(t('move.applyLocked')) + '</p>';
      }
    }
    h += '</div>';
    out.innerHTML = h;
    $('#mvFlow').innerHTML = moveFlow(r.applied ? 4 : 2);
    var ab = $('#mvApply');
    if (ab) ab.addEventListener('click', function () {
      var b = this;
      var ack = $('#mvAck');
      if (ack && !ack.checked) { toast(t('move.ackNeeded'), 'warn'); ack.focus(); return; }
      confirmDialog(tt('move.confirm', { n: r.move }), tt('move.btnApply'), true).then(function (yes) { if (yes) runMove(true, b); });
    });
    var ag = $('#mvAgain');
    if (ag) ag.addEventListener('click', function () { runMove(false, this); });
    if (r.applied) { SESS = null; loadMoveHistory(); }
  });
}

function loadMoveHistory() {
  var el = $('#mvHistory');
  if (!el) return;
  api('GET', '/api/move/history').then(function (r) {
    var M = arr(r.moves);
    if (!M.length) { el.innerHTML = emptyState('history', t('ui.empty.title'), t('move.noHistory')); return; }
    var h = '<div class="tbl-wrap"><table class="tbl"><tbody>';
    M.forEach(function (m) {
      h += '<tr><td>' + esc(fmtDate(m.at)) + '</td><td class="mono small-t">' + esc(m.from) + ' &rarr; ' + esc(m.to) + '</td><td>' + esc(String(m.count)) + '</td><td>' +
        (m.undoneAt ? pill('p-mu', t('move.undoneAt', { date: fmtDate(m.undoneAt) })) : '<button type="button" class="btn btn-sm" data-undo="' + esc(m.manifest) + '">' + ic('history') + '<span>' + esc(t('move.btnUndo')) + '</span></button>') + '</td></tr>';
    });
    h += '</tbody></table></div><div id="mvUndoMsg"></div>';
    el.innerHTML = h;
    $all('[data-undo]', el).forEach(function (b) {
      b.addEventListener('click', function () {
        confirmDialog(tt('move.undoConfirm'), tt('move.btnUndo'), false).then(function (yes) {
          if (!yes) return;
          busy(b, true);
          api('POST', '/api/move/undo', { manifest: b.getAttribute('data-undo') }).then(function (x) {
            busy(b, false);
            showActionResult('#mvUndoMsg', x);
            SESS = null;
            setTimeout(loadMoveHistory, 1500);
          });
        });
      });
    });
  });
}

/* ---------- page: guide ---------- */

TABS.guide = function (el) {
  var icons = { cloud: 'cloud', openin: 'external', remote: 'remote', sync: 'sync', transfer: 'computers' };
  function way(id) {
    var steps = tl('guide.' + id + '.steps');
    return '<div class="card way"><div class="card-head"><span class="tile">' + ic(icons[id]) + '</span><div><h3>' + esc(tt('guide.' + id + '.title')) + '</h3></div></div>' +
      '<p class="mt0">' + th('guide.' + id + '.what') + '</p>' +
      (steps.length ? '<ol class="nsteps" style="margin:16px 0">' + steps.map(function (s) { return '<li>' + s + '</li>'; }).join('') + '</ol>' : '') +
      '<p><span class="label good">' + esc(t('guide.good')) + '</span> ' + th('guide.' + id + '.good') + '</p>' +
      '<p><span class="label lim">' + esc(t('guide.limits')) + '</span> ' + th('guide.' + id + '.limits') + '</p></div>';
  }
  var rules = tl('guide.rules.list');
  var rows = tl('guide.choose.rows');
  var rowIcons = ['cloud', 'external', 'remote', 'sync', 'computers'];
  el.innerHTML = pageHead('guide', t('tab.guide'), t('ui.h.guide'), th('guide.lead'), '') +
    '<div class="section-head mt0"><h2>' + esc(t('guide.choose.title')) + '</h2></div><div class="choose">' +
    rows.map(function (r, i) {
      var p = String(r).split('|');
      return '<div class="choose-i"><span class="num">' + ic(rowIcons[i] || 'info') + '</span><div><p>' + p[0] + '</p><b>' + (p[1] || '') + '</b></div></div>';
    }).join('') + '</div>' +
    '<div class="grid-2 section">' + way('cloud') + way('openin') + way('remote') + way('sync') + way('transfer') + '</div>' +
    '<section class="section card"><div class="card-head"><span class="tile t-ok">' + ic('shield') + '</span><div><h3>' + esc(t('guide.rules.title')) + '</h3></div></div><ul class="rules">' +
    rules.map(function (s) { return '<li>' + ic('check-circle') + '<span>' + s + '</span></li>'; }).join('') + '</ul></section>' +
    '<section class="section card" id="missing"><div class="card-head"><span class="tile">' + ic('search') + '</span><div><h3>' + esc(t('guide.missing.title')) + '</h3></div></div><p class="mt0">' + th('guide.missing.lead') + '</p>' +
    '<ol class="nsteps" style="margin:16px 0">' + tl('guide.missing.steps').map(function (s) { return '<li>' + s + '</li>'; }).join('') + '</ol>' + note('', th('guide.missing.note')) +
    '<p class="muted small-t">' + th('guide.missing.source') + '</p></section>' +
    '<section class="section card" id="leaves"><div class="card-head"><span class="tile">' + ic('external') + '</span><div><h3>' + esc(t('guide.leaves.title')) + '</h3></div></div><p class="mt0">' + th('guide.leaves.lead') + '</p>' +
    '<ul class="rules">' + tl('guide.leaves.list').map(function (s) { return '<li>' + ic('arrow-right') + '<span>' + s + '</span></li>'; }).join('') + '</ul>' +
    '<h4>' + esc(t('guide.leaves.neverTitle')) + '</h4><ul class="rules">' + tl('guide.leaves.never').map(function (s) { return '<li>' + ic('lock') + '<span>' + s + '</span></li>'; }).join('') + '</ul></section>' +
    '<p class="muted small-t section">' + th('guide.sources') + '</p>';
};

/* ---------- command palette (Ctrl+K) ---------- */

var PAL = { items: [], sel: 0, last: null };

function paletteItems() {
  var L = [];
  TAB_ORDER.forEach(function (k, i) {
    L.push({ icon: TAB_ICON[k], label: t('palette.goTo', { page: tt('tab.' + k) }, true), hint: String(i + 1), run: function () { go(k); } });
  });
  L.push({ icon: 'setup', label: tt('ui.setupOpen'), run: function () { if (window.SynWizard) SynWizard.open(); } });
  L.push({ icon: 'refresh', label: tt('palette.refresh'), run: function () { if (currentTab() === 'sessions') SESS = null; reload(currentTab()); } });
  L.push({ icon: 'sun', label: tt('palette.themeLight'), run: function () { setTheme('light'); } });
  L.push({ icon: 'moon', label: tt('palette.themeDark'), run: function () { setTheme('dark'); } });
  L.push({ icon: 'monitor', label: tt('palette.themeSystem'), run: function () { setTheme('system'); } });
  LANGS.forEach(function (l) {
    if (l !== LANG) L.push({ icon: 'globe', label: t('palette.language', { name: LANG_NAMES[l] }, true), run: function () { setLang(l, true); } });
  });
  L.push({ icon: 'folder', label: tt('status.openBackups'), run: function () { api('POST', '/api/open-folder', { which: 'backups' }); } });
  L.push({ icon: 'terminal', label: tt('presence.openLogs'), run: function () { api('POST', '/api/open-folder', { which: 'logs' }); } });
  return L;
}

function openPalette() {
  if (window.SynWizard && SynWizard.isOpen()) return;
  PAL.last = document.activeElement;
  PAL.all = paletteItems();
  $('#palette').hidden = false;
  var inp = $('#palInput');
  inp.value = '';
  renderPalette();
  inp.focus();
}
function closePalette() {
  if ($('#palette').hidden) return;
  $('#palette').hidden = true;
  if (PAL.last && PAL.last.focus) PAL.last.focus();
}
function renderPalette() {
  var q = $('#palInput').value.trim().toLowerCase();
  PAL.items = PAL.all.filter(function (it) { return !q || it.label.toLowerCase().indexOf(q) >= 0; });
  PAL.sel = Math.min(PAL.sel, Math.max(0, PAL.items.length - 1));
  if (q !== PAL.q) { PAL.sel = 0; PAL.q = q; }
  var ul = $('#palList');
  if (!PAL.items.length) { ul.innerHTML = '<li class="pal-empty">' + esc(t('palette.empty')) + '</li>'; $('#palInput').removeAttribute('aria-activedescendant'); return; }
  ul.innerHTML = PAL.items.map(function (it, i) {
    return '<li role="option" id="pal-' + i + '" data-i="' + i + '" aria-selected="' + (i === PAL.sel ? 'true' : 'false') + '">' + ic(it.icon) + '<span>' + esc(it.label) + '</span>' +
      (it.hint ? '<small><kbd>' + esc(it.hint) + '</kbd></small>' : '') + '</li>';
  }).join('');
  $('#palInput').setAttribute('aria-activedescendant', 'pal-' + PAL.sel);
  var cur = $('#pal-' + PAL.sel);
  if (cur) cur.scrollIntoView({ block: 'nearest' });
}
function runPalette(i) {
  var it = PAL.items[i];
  if (!it) return;
  $('#palette').hidden = true;
  it.run();
}

/* ---------- menu (small screens) ---------- */

/* ---------- language picker: a menu of the app, not the list of the browser ---------- */

function buildLangPicker() {
  var sel = $('#lang');
  sel.innerHTML = LANGS.map(function (l) { return '<option value="' + esc(l) + '">' + esc(LANG_NAMES[l] || l) + '</option>'; }).join('');
  sel.value = LANG;
  $('#langList').innerHTML = LANGS.map(function (l) {
    return '<li role="option" tabindex="-1" data-lang="' + esc(l) + '">' + flagHtml(l) +
      '<span class="nm">' + esc(LANG_NAMES[l] || l) + '</span>' + ic('check') + '</li>';
  }).join('');
  syncLangPicker();
}

// The flag of a language (two halves for two flags), or its code when it has no flag.
function flagHtml(l) {
  var f = LANG_FLAGS[l];
  if (!f) return '<span class="code">' + esc(l.toUpperCase()) + '</span>';
  return '<span class="flag' + (f.length > 1 ? ' two' : '') + '" aria-hidden="true">' +
    f.map(function (c) { return '<img src="/flags/' + esc(c) + '.svg" alt="">'; }).join('') + '</span>';
}

function syncLangPicker() {
  var cur = $('#lang').value || LANG;
  $('#langName').textContent = LANG_NAMES[cur] || cur;
  var fl = $('#langFlag');
  if (fl) { fl.innerHTML = LANG_FLAGS[cur] ? flagHtml(cur) : ic('globe'); }
  $all('#langList [role=option]').forEach(function (li) {
    li.setAttribute('aria-selected', li.getAttribute('data-lang') === cur ? 'true' : 'false');
  });
}

function closeLangList(focusBtn) {
  var list = $('#langList');
  if (list.hidden) return;
  list.hidden = true;
  $('#langBtn').setAttribute('aria-expanded', 'false');
  if (focusBtn) $('#langBtn').focus();
}

function initLangPicker() {
  var btn = $('#langBtn'), list = $('#langList');
  function items() { return $all('#langList [role=option]'); }
  function openList() {
    list.hidden = false;
    btn.setAttribute('aria-expanded', 'true');
    var cur = list.querySelector('[aria-selected="true"]') || items()[0];
    if (cur) cur.focus();
  }
  function pick(l) {
    closeLangList(true);
    if (l && l !== LANG) { $('#lang').value = l; syncLangPicker(); setLang(l, true); }
  }
  btn.addEventListener('click', function (e) { e.stopPropagation(); if (list.hidden) openList(); else closeLangList(false); });
  btn.addEventListener('keydown', function (e) { if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); openList(); } });
  list.addEventListener('click', function (e) { var li = e.target.closest('[role=option]'); if (li) pick(li.getAttribute('data-lang')); });
  list.addEventListener('keydown', function (e) {
    var all = items(), i = all.indexOf(document.activeElement);
    if (e.key === 'ArrowDown') { e.preventDefault(); all[Math.min(all.length - 1, i + 1)].focus(); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); all[Math.max(0, i - 1)].focus(); }
    else if (e.key === 'Home') { e.preventDefault(); all[0].focus(); }
    else if (e.key === 'End') { e.preventDefault(); all[all.length - 1].focus(); }
    else if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); if (i >= 0) pick(all[i].getAttribute('data-lang')); }
    else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); closeLangList(true); }
    else if (e.key === 'Tab') { closeLangList(false); }
  });
  document.addEventListener('click', function (e) { if (!e.target.closest('#langPick')) closeLangList(false); });
}

function closeMenu() {
  var side = $('#side');
  if (!side.classList.contains('menu-open')) return;
  side.classList.remove('menu-open');
  $('#menuBtn').setAttribute('aria-expanded', 'false');
}

/* ---------- start ---------- */

function stopServer() {
  closeMenu();
  confirmDialog(tt('app.stopConfirm'), tt('app.stop'), false).then(function (yes) {
    if (yes) api('POST', '/api/shutdown').then(function () { $('#stopped').hidden = false; });
  });
}

function isTyping(el) {
  if (!el) return false;
  var tag = el.tagName;
  return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || el.isContentEditable;
}

function start() {
  setTheme(themePref());
  $all('#themeSeg [data-theme-set]').forEach(function (b) {
    b.addEventListener('click', function () { setTheme(b.getAttribute('data-theme-set')); });
  });
  $('#tabs').addEventListener('click', function () { closeMenu(); });
  window.addEventListener('hashchange', function () { showTab(currentTab()); });
  initLangPicker();
  $('#stopBtn').addEventListener('click', stopServer);
  $('#jumpBtn').addEventListener('click', openPalette);
  $('#menuBtn').addEventListener('click', function (e) {
    e.stopPropagation();
    var open = !$('#side').classList.contains('menu-open');
    $('#side').classList.toggle('menu-open', open);
    this.setAttribute('aria-expanded', open ? 'true' : 'false');
  });
  document.addEventListener('click', function (e) {
    if (!e.target.closest('#sideFoot') && !e.target.closest('#menuBtn')) closeMenu();
    var s = e.target.closest('.js-setup');
    if (s) { closeMenu(); if (window.SynWizard) SynWizard.open(); return; }
    if (e.target.closest('.js-stop')) { stopServer(); return; }
    var a = e.target.closest('[data-act]');
    if (a) {
      var act = a.getAttribute('data-act');
      if (act === 'programs' || act === 'remote') scrollToId(act);
      else go(act);
    }
  });

  // Palette
  $('#palInput').addEventListener('input', renderPalette);
  $('#palInput').addEventListener('keydown', function (e) {
    if (e.key === 'ArrowDown') { e.preventDefault(); PAL.sel = Math.min(PAL.items.length - 1, PAL.sel + 1); renderPalette(); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); PAL.sel = Math.max(0, PAL.sel - 1); renderPalette(); }
    else if (e.key === 'Enter') { e.preventDefault(); runPalette(PAL.sel); }
    else if (e.key === 'Tab') { e.preventDefault(); }
  });
  $('#palList').addEventListener('click', function (e) {
    var li = e.target.closest('li[data-i]');
    if (li) runPalette(+li.getAttribute('data-i'));
  });
  $('#palette').addEventListener('mousedown', function (e) { if (e.target === this) closePalette(); });

  document.addEventListener('keydown', function (e) {
    if ((e.ctrlKey || e.metaKey) && (e.key === 'k' || e.key === 'K')) {
      e.preventDefault();
      if ($('#palette').hidden) openPalette(); else closePalette();
      return;
    }
    if (e.key === 'Escape') { closePalette(); closeMenu(); return; }
    if (e.ctrlKey || e.metaKey || e.altKey || isTyping(e.target)) return;
    if (!$('#palette').hidden || (window.SynWizard && SynWizard.isOpen())) return;
    var n = parseInt(e.key, 10);
    if (n >= 1 && n <= TAB_ORDER.length) { go(TAB_ORDER[n - 1]); }
  });

  Promise.all([loadJson('/locales/en.json'), api('GET', '/api/config'), api('GET', '/api/ping'), api('GET', '/api/languages')]).then(function (res) {
    EN = res[0] || {};
    // Every file in locales/ is a language: the list and the names come from the server.
    if (res[3] && res[3].ok && res[3].languages && res[3].languages.length) {
      LANGS = res[3].languages.map(function (x) { return x.code; });
      LANG_NAMES = {};
      res[3].languages.forEach(function (x) { LANG_NAMES[x.code] = x.name; });
    }
    buildLangPicker();
    if (res[1] && res[1].ok) CFG = res[1].config || {};
    CFG_BROKEN = !!(res[1] && res[1].configBroken) ? res[1] : null;
    if (res[2] && res[2].version) $('#ver').textContent = 'v' + res[2].version + (res[2].commit ? ' \u00b7 ' + res[2].commit : '');
    return setLang(pickLang(CFG.language), false);
  }).then(function () {
    // config.json cannot be read: say so, and save nothing (no language, no setup) until it is fixed.
    showConfigBroken();
    if (CFG_BROKEN) return;
    // The hook writes its messages in config.language. Keep it equal to the page language until someone chooses one.
    if (CFG && CFG.port && !CFG.language) api('POST', '/api/config', { language: LANG }).then(function (x) { if (x.ok && x.config) CFG = x.config; });
    // 'Not now' closes the setup without marking it finished; this browser then does not open it by itself again.
    var later = false;
    try { later = localStorage.getItem('synedria.setupLater') === '1'; } catch (e) { }
    if (CFG && CFG.wizardDone === false && !later && window.SynWizard) SynWizard.open();
  });
}

document.addEventListener('DOMContentLoaded', start);
