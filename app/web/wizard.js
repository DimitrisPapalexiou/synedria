/* Synedria first-run setup wizard. Vanilla JS.
   Uses the helpers of app.js: t, th, tt, esc, ic, api, toast, busy, note, msgText, serverError, stateLine,
   minutesText, skLines, errorBox, setLang, showTab, currentTab, updateSetupCard, CFG, LANG, LANGS, LANG_NAMES, loaded.
   Rule: nothing changes on the computer unless the person clicks the action button of a step.
   On an action step the big button in the footer IS the action (its label says what it does); after it
   succeeds the wizard moves to the next step. "Skip this step" is a small secondary button. */
'use strict';

var SynWizard = (function () {
  var W = {
    isOpen: false, i: 0, dir: 1, info: null, loading: false, error: '',
    mode: '', wantRemote: null, name: '', folderPick: '', folderCustom: '', folderPath: '',
    done: {},      // step -> 'did' (done now) | 'had' (was already so)
    results: {},   // step -> html of the last result note shown in the step
    backups: {},   // step -> backup file made by the action
    lastFocus: null
  };

  var FOLDER_LABEL = {
    pcloud: 'wizard.folder.pcloud', onedrive: 'wizard.folder.onedrive', onedriveWork: 'wizard.folder.onedriveWork',
    dropbox: 'wizard.folder.dropbox', gdrive: 'wizard.folder.gdrive'
  };
  var MODE_LABEL = { one: 'wizard.mode.one', many: 'wizard.mode.many', team: 'wizard.mode.team' };

  /* ---------- which steps ---------- */

  // The list depends only on the work mode, so "Step n of N" does not change later.
  // Sleep and Remote Control stay in the list; when the person answers "No" to remote access they are passed over.
  function steps() {
    var mode = W.mode || 'many';
    var L = ['welcome', 'mode'];
    if (mode === 'many' || mode === 'team') L.push('name', 'folder', 'hooks');
    L.push('remote', 'sleep', 'rc', 'shortcut', 'done');
    return L;
  }
  function passedOver(name) { return (name === 'sleep' || name === 'rc') && W.wantRemote !== true; }
  function stepName() { var L = steps(); return L[Math.min(W.i, L.length - 1)]; }

  /* ---------- open / close ---------- */

  function open() {
    if (W.isOpen) return;
    W.isOpen = true;
    W.lastFocus = document.activeElement;
    W.i = 0; W.dir = 1; W.done = {}; W.results = {}; W.backups = {}; W.error = ''; W.heroSeen = false;
    W.mode = CFG.workMode || '';
    W.wantRemote = null;
    var root = $('#wizard');
    root.innerHTML = '<div class="wz" role="dialog" aria-modal="true" aria-labelledby="wzTitle">' +
      '<div class="wz-top"><span class="wz-count" id="wzCount"></span><div class="wz-bar" id="wzBar" aria-hidden="true"></div>' +
      '<button type="button" class="btn-icon wz-close" id="wzClose">' + ic('x') + '</button></div>' +
      '<div class="wz-body" id="wzBody"></div><div class="wz-foot" id="wzFoot"></div></div>';
    root.hidden = false;
    var shell = $('.shell');
    if (shell) { shell.inert = true; shell.setAttribute('aria-hidden', 'true'); }
    document.body.style.overflow = 'hidden';
    $('#wzClose').addEventListener('click', function () { close(false); });
    document.addEventListener('keydown', onKey);
    W.loading = true;
    render();
    api('GET', '/api/wizard').then(function (r) {
      W.loading = false;
      if (r.ok) {
        W.info = r;
        W.name = r.name || '';
        if (r.config && r.config.workMode) W.mode = r.config.workMode;
        pickDefaultFolder();
        if (r.sleep && r.sleep.neverOnAC && r.remoteControl && r.remoteControl.value === true) W.wantRemote = true;
      } else {
        W.info = null;
        W.error = serverError(r);
      }
      if (W.isOpen) render(true);
    });
  }

  // finished: true when the person clicked Finish or "skip the setup".
  function close(finished, doneMsg) {
    if (!W.isOpen) return;
    W.isOpen = false;
    var root = $('#wizard');
    root.hidden = true;
    root.innerHTML = '';
    document.removeEventListener('keydown', onKey);
    var shell = $('.shell');
    if (shell) { shell.inert = false; shell.removeAttribute('aria-hidden'); }
    document.body.style.overflow = '';
    var anyDone = Object.keys(W.done).length > 0;
    if (finished) {
      // The language seen in the setup is also the language of the hook messages.
      try { localStorage.removeItem('synedria.setupLater'); } catch (e) { }
      var body = { wizardDone: true, language: LANG };
      if (W.mode) body.workMode = W.mode;
      api('POST', '/api/config', body).then(function (x) {
        if (x.ok && x.config) CFG = x.config;
        updateSetupCard();
        // Never "saved" when nothing was saved (config.json cannot be read, the server stopped).
        if (!x.ok) toast(serverError(x), 'warn');
        else toast(doneMsg || t('wizard.saved'), doneMsg ? 'info' : 'ok');
        loaded = {};
        showTab(currentTab());
      });
    } else if (anyDone) {
      loaded = {};
      showTab(currentTab());
    }
    if (W.lastFocus && W.lastFocus.focus && document.contains(W.lastFocus)) W.lastFocus.focus();
    // The automatic check of the transfer card does not run while the setup is open: start it again.
    if (typeof xferWatch === 'function') xferWatch();
  }

  function onKey(e) {
    if (e.key === 'Escape') { e.preventDefault(); close(false); return; }
    if (e.key === 'Tab') {
      var f = $all('#wizard button:not([disabled]), #wizard input:not([disabled]), #wizard select, #wizard a[href], #wizard [tabindex="0"]')
        .filter(function (el) { return el.offsetParent !== null; });
      if (!f.length) return;
      var first = f[0], last = f[f.length - 1];
      if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
      else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
    }
  }

  /* ---------- helpers ---------- */

  function choice(name, value, on, iconName, title, sub, disabled, extraCls) {
    return '<label class="choice' + (on ? ' is-on' : '') + (disabled ? ' is-off' : '') + (extraCls ? ' ' + extraCls : '') + '">' +
      '<input type="radio" name="' + name + '" value="' + esc(value) + '"' + (on ? ' checked' : '') + (disabled ? ' disabled' : '') + '>' +
      (iconName ? '<span class="tile' + (disabled ? ' t-mu' : '') + '">' + ic(iconName) + '</span>' : '') +
      '<span class="choice-txt"><b>' + title + '</b>' + (sub ? '<small>' + sub + '</small>' : '') + '</span><span class="radio" aria-hidden="true"></span></label>';
  }

  // "What will change" (one line) and the place for the result or error of the action.
  function whatBox(whatHtml) {
    if (!whatHtml && !W.results[stepName()]) return '<div class="wz-result" id="wzResult"></div>';
    return '<div class="wz-action">' + (whatHtml ? '<div class="what">' + ic('shield') + '<span>' + whatHtml + '</span></div>' : '') +
      '<div class="wz-result" id="wzResult">' + (W.results[stepName()] || '') + '</div></div>';
  }

  function head(iconName, title, leadHtml) {
    return '<div class="wz-icon">' + ic(iconName) + '</div><h2 id="wzTitle" tabindex="-1">' + esc(title) + '</h2>' +
      (leadHtml ? '<p class="wz-lead">' + leadHtml + '</p>' : '');
  }

  function resultNote(x) {
    var h = (x.message && typeof x.message === 'object') ? msgText(x.message) : esc(x.ok ? t('app.done') : serverError(x));
    if (x.backup) h += '<br>' + esc(t('app.backupAt')) + ' <code>' + esc(x.backup) + '</code>';
    return note(x.ok ? 'ok' : 'warn', h) + warningNote(x);
  }

  function setResult(step, html) {
    W.results[step] = html;
    var el = $('#wzResult');
    if (el) { el.innerHTML = html; el.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); }
  }

  // Run the action of a step. On success: remember it, show the message as a toast, go to the next step.
  // On failure: show the error in the step and stay.
  function act(step, btn, request, onOk) {
    busy(btn, true);
    request().then(function (x) {
      busy(btn, false);
      if (!W.isOpen) return;
      if (x.ok) {
        W.done[step] = 'did';
        W.results[step] = resultNote(x);
        if (x.backup) W.backups[step] = x.backup;
        if (onOk) onOk(x);
        toast(x.message && typeof x.message === 'object' ? tt(x.message.key, x.message.vars || {}) : t('app.done'), 'ok');
        // A warning must be read: stay on the step (it now shows the result and the Next button).
        if (x.warning && typeof x.warning === 'object') { render(true); return; }
        next();
      } else setResult(step, resultNote(x));
    });
  }

  function folderList() { return (W.info && W.info.folders) ? W.info.folders : []; }

  function pickDefaultFolder() {
    var info = W.info;
    if (!info) return;
    var F = folderList();
    W.folderPick = '';
    if (info.folderSet) {
      for (var i = 0; i < F.length; i++) {
        if (F[i].exists && F[i].path && F[i].path.toLowerCase() === String(info.presenceDir.path).toLowerCase()) { W.folderPick = F[i].id; break; }
      }
      if (!W.folderPick) { W.folderPick = 'other'; W.folderCustom = info.presenceDir.path; }
      return;
    }
    // The server marks a folder that is already in use (records of another computer) before an empty cloud drive.
    if (info.suggestedFolderId) {
      for (var k = 0; k < F.length; k++) { if (F[k].exists && F[k].id === info.suggestedFolderId) { W.folderPick = F[k].id; break; } }
    }
    if (!W.folderPick) { for (var j = 0; j < F.length; j++) { if (F[j].exists) { W.folderPick = F[j].id; break; } } }
    // No cloud drive on this computer: "Another folder", with the folder in use now typed in (as before).
    if (!W.folderPick) { W.folderPick = 'other'; if (!W.folderCustom && info.presenceDir) W.folderCustom = info.presenceDir.path || ''; }
  }

  function chosenFolder() {
    if (W.folderPick === 'other') return (W.folderCustom || '').trim();
    var F = folderList();
    for (var i = 0; i < F.length; i++) if (F[i].id === W.folderPick) return F[i].path;
    return '';
  }

  // When the person changes the answer of a step that was done, the step must be done again.
  function undo(step) {
    if (!W.done[step]) return false;
    delete W.done[step]; delete W.results[step]; delete W.backups[step];
    render(true);
    return true;
  }

  /* ---------- steps ---------- */
  // Each step returns { body, after, skip, primary } or { body, after, next }.
  // primary = { label, icon, ok, run(btn) }: the action of the step. next = { label, ok, finish }.

  var S = {};

  S.welcome = function () {
    var hero = '<div class="wz-hero' + (W.heroSeen ? ' still' : '') + '"><svg viewBox="0 0 64 64" aria-hidden="true">' +
      '<circle class="r1" cx="25" cy="32" r="12.5" fill="none" stroke="var(--ac)" stroke-width="4.5" stroke-linecap="round"/>' +
      '<circle class="r2" cx="39" cy="32" r="12.5" fill="none" stroke="var(--gr)" stroke-width="4.5" stroke-linecap="round"/>' +
      '<path class="lk" d="M29.28 20.25A12.5 12.5 0 0 1 34.58 23.97" fill="none" stroke="var(--ac)" stroke-width="4.5"/></svg></div>';
    W.heroSeen = true;
    var langs = LANGS.map(function (l) {
      return choice('wzLang', l, l === LANG, '', esc(LANG_NAMES[l]), '', false, 'lang').replace('<span class="choice-txt">', '<span class="code">' + l.toUpperCase() + '</span><span class="choice-txt">');
    }).join('');
    return {
      body: hero + '<h2 id="wzTitle" tabindex="-1" style="text-align:center">' + esc(t('wizard.welcome.title')) + '</h2>' +
        '<p class="wz-lead" style="text-align:center">' + esc(t('app.tagline')) + '</p>' +
        '<ul class="wz-points">' +
        '<li><span class="tile">' + ic('sessions') + '</span><span>' + esc(t('wizard.welcome.p1')) + '</span></li>' +
        '<li><span class="tile t-ok">' + ic('presence') + '</span><span>' + esc(t('wizard.welcome.p2')) + '</span></li>' +
        '<li><span class="tile t-gr">' + ic('shield') + '</span><span>' + esc(t('wizard.welcome.p3')) + '</span></li></ul>' +
        '<p class="wz-sub" id="wzLangLbl">' + esc(t('wizard.welcome.lang')) + '</p><div class="choices c2" role="radiogroup" aria-labelledby="wzLangLbl">' + langs + '</div>',
      cancel: { label: t('wizard.welcome.skipAll'), tip: t('wizard.welcome.skipHint', { button: t('ui.setup') }) },
      next: { label: t('wizard.start'), ok: true },
      after: function () {
        $all('input[name=wzLang]').forEach(function (r) {
          r.addEventListener('change', function () { setLang(r.value, true); });
        });
        $('#wzSkipAll').addEventListener('click', function () {
          // 'Not now' is not 'finished': the Setup card stays amber, only the automatic opening stops.
          try { localStorage.setItem('synedria.setupLater', '1'); } catch (e) { }
          close(false);
          toast(tt('wizard.welcome.skipHint', { button: tt('ui.setup') }), 'info');
        });
      }
    };
  };

  S.mode = function () {
    return {
      body: head('computers', t('wizard.mode.title'), esc(t('wizard.mode.lead'))) +
        '<div class="choices" role="radiogroup" aria-labelledby="wzTitle">' +
        choice('wzMode', 'one', W.mode === 'one', 'monitor', esc(t('wizard.mode.one')), esc(t('wizard.mode.oneSub'))) +
        choice('wzMode', 'many', W.mode === 'many', 'computers', esc(t('wizard.mode.many')), esc(t('wizard.mode.manySub'))) +
        choice('wzMode', 'team', W.mode === 'team', 'presence', esc(t('wizard.mode.team')), esc(t('wizard.mode.teamSub'))) +
        '</div>',
      next: { label: t('wizard.next'), ok: !!W.mode },
      after: function () {
        $all('input[name=wzMode]').forEach(function (r) {
          r.addEventListener('change', function () { W.mode = r.value; render(true); });
        });
      }
    };
  };

  S.name = function () {
    var info = W.info || {};
    var src = { config: 'wizard.name.fromConfig', git: 'wizard.name.fromGit', windows: 'wizard.name.fromWindows' }[info.nameSource] || 'wizard.name.fromWindows';
    var st = {
      body: head('user', t('wizard.name.title'), esc(t('wizard.name.lead'))) +
        '<label class="field"><span>' + esc(t('wizard.name.label')) + '</span><input type="text" id="wzName" autocomplete="name" value="' + esc(W.name) + '">' +
        '<small class="hint">' + esc(t(src)) + '</small></label>' + whatBox(esc(t('wizard.name.what'))),
      after: function () {
        var inp = $('#wzName');
        inp.addEventListener('input', function () {
          W.name = inp.value;
          if (undo('name')) $('#wzName').focus();
        });
        inp.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); $('#wzNext').click(); } });
      }
    };
    if (W.done.name) st.next = { label: t('wizard.next'), ok: true };
    else {
      st.skip = true;
      st.primary = {
        label: t('wizard.name.btn'), icon: 'check', ok: true,
        run: function (btn) {
          var v = $('#wzName').value.trim();
          if (!v) { setResult('name', note('warn', esc(t('wizard.name.empty')))); $('#wzName').focus(); return; }
          act('name', btn, function () { return api('POST', '/api/config', { personName: v }); }, function (x) {
            if (x.config) CFG = x.config;
            W.name = v;
            if (W.info) { W.info.name = v; W.info.nameSource = 'config'; }
            W.results.name = note('ok', esc(t('wizard.name.saved', { name: v }, true)));
          });
        }
      };
    }
    return st;
  };

  S.folder = function () {
    var F = folderList();
    var team = W.mode === 'team';
    var list = F.map(function (f) {
      var sub;
      if (!f.exists) sub = esc(t('wizard.folder.notFound'));
      else sub = '<span class="mono">' + esc(f.path) + '</span><br>' + esc(f.pathExists ? t('wizard.folder.exists') : t('wizard.folder.willCreate'));
      return choice('wzFolder', f.id, W.folderPick === f.id && f.exists, 'cloud', esc(t(FOLDER_LABEL[f.id] || f.id)), sub, !f.exists);
    }).join('');
    list += choice('wzFolder', 'other', W.folderPick === 'other', 'folder', esc(t('wizard.folder.other')), esc(t('wizard.folder.otherSub')));
    var custom = '<label class="field" id="wzCustomWrap" style="margin-top:12px' + (W.folderPick === 'other' ? '' : ';display:none') + '"><span>' + esc(t('wizard.folder.otherLabel')) + '</span>' +
      '<input type="text" id="wzCustom" class="mono" spellcheck="false" value="' + esc(W.folderCustom) + '" placeholder="D:\\Shared\\_synedria-presence"></label>';
    var st = {
      body: head('folder', t('wizard.folder.title'), esc(t(team ? 'wizard.folder.leadTeam' : 'wizard.folder.leadMany'))) +
        '<div class="choices" role="radiogroup" aria-labelledby="wzTitle">' + list + '</div>' + custom + whatBox(esc(t('wizard.folder.what'))),
      after: function () {
        $all('input[name=wzFolder]').forEach(function (r) {
          r.addEventListener('change', function () {
            W.folderPick = r.value;
            if (!undo('folder')) {
              $all('#wzBody .choice').forEach(function (c) { c.classList.toggle('is-on', !!c.querySelector('input:checked')); });
              $('#wzCustomWrap').style.display = W.folderPick === 'other' ? '' : 'none';
            }
            if (W.folderPick === 'other') $('#wzCustom').focus();
          });
        });
        var cu = $('#wzCustom');
        cu.addEventListener('input', function () { W.folderCustom = cu.value; if (undo('folder')) $('#wzCustom').focus(); });
        cu.addEventListener('keydown', function (e) { if (e.key === 'Enter') { e.preventDefault(); $('#wzNext').click(); } });
      }
    };
    if (W.done.folder) st.next = { label: t('wizard.next'), ok: true };
    else {
      st.skip = true;
      st.primary = {
        label: t('wizard.folder.btn'), icon: 'folder', ok: true,
        run: function (btn) {
          var p = chosenFolder();
          if (!p) { setResult('folder', note('warn', esc(t('wizard.folder.err.invalid')))); return; }
          act('folder', btn, function () { return api('POST', '/api/wizard/folder', { path: p, save: true }); }, function (x) {
            W.folderPath = x.path;
            if (W.info) W.info.presenceDir = { path: x.path, exists: true };
          });
        }
      };
    }
    return st;
  };

  S.hooks = function () {
    var hk = (W.info && W.info.hooks) || {};
    if (hk.installed && hk.scriptCurrent && !W.done.hooks) { W.done.hooks = 'had'; W.results.hooks = note('ok', esc(t('wizard.hooks.already'))); }
    var invalid = hk.settingsValid === false;
    var warn = '';
    if (hk.installed && !hk.scriptCurrent) warn = note('amber', esc(t('presence.scriptOld')));
    if (invalid) warn = note('warn', esc(t('status.rc.invalid')));
    var backups = W.info ? W.info.backups : '';
    var st = {
      body: head('bolt', t('wizard.hooks.title'), esc(t('wizard.hooks.lead'))) + warn +
        whatBox(W.done.hooks === 'had' ? '' : th('wizard.hooks.what', { path: backups })) +
        '<p class="muted small-t" style="margin-top:14px">' + esc(t('presence.afterInstall')) + '</p>'
    };
    if (W.done.hooks) st.next = { label: t('wizard.next'), ok: true };
    else {
      st.skip = true;
      st.primary = {
        label: hk.installed ? t('presence.reinstall') : t('wizard.hooks.btn'), icon: 'bolt', ok: !invalid,
        run: function (btn) {
          act('hooks', btn, function () { return api('POST', '/api/presence/install', { language: LANG }); }, function (x) {
            if (W.info && x.state) W.info.hooks = x.state;
          });
        }
      };
    }
    return st;
  };

  S.remote = function () {
    return {
      body: head('phone', t('wizard.remote.title'), esc(t('wizard.remote.lead'))) +
        '<div class="choices" role="radiogroup" aria-labelledby="wzTitle">' +
        choice('wzRemote', 'yes', W.wantRemote === true, 'remote', esc(t('wizard.remote.yes')), esc(t('wizard.remote.yesSub'))) +
        choice('wzRemote', 'no', W.wantRemote === false, 'monitor', esc(t('wizard.remote.no')), esc(t('wizard.remote.noSub'))) +
        '</div>',
      next: { label: t('wizard.next'), ok: W.wantRemote !== null },
      after: function () {
        $all('input[name=wzRemote]').forEach(function (r) {
          r.addEventListener('change', function () { W.wantRemote = r.value === 'yes'; render(true); });
        });
      }
    };
  };

  S.sleep = function () {
    var sl = (W.info && W.info.sleep) || {};
    if (sl.neverOnAC && !W.done.sleep) { W.done.sleep = 'had'; W.results.sleep = note('ok', esc(t('wizard.sleep.already'))); }
    // The state line: "never sleeps", or "sleeps after N", or nothing when Windows did not give a value.
    var line = '';
    if (sl.neverOnAC) line = stateLine('d-ok', t('status.sleep.never'));
    else if (sl.standby && sl.standby.ac != null) line = stateLine('d-am', t('wizard.sleep.now', { after: minutesText(sl.standby.ac) }, true));
    var st = {
      body: head('plug', t('wizard.sleep.title'), esc(t('status.sleep.why'))) + line +
        whatBox(W.done.sleep === 'had' ? '' : esc(t('wizard.sleep.what'))) +
        ((sl.hasBattery || sl.lid) ? '<p class="muted small-t" style="margin-top:14px">' + esc(t('status.sleep.btnNote')) + '</p>' : '')
    };
    if (W.done.sleep) st.next = { label: t('wizard.next'), ok: true };
    else {
      st.skip = true;
      st.primary = {
        label: t('wizard.sleep.btn'), icon: 'plug', ok: true,
        run: function (btn) {
          act('sleep', btn, function () { return api('POST', '/api/sleep', { mode: 'never' }); }, function (x) {
            if (W.info && x.sleep) W.info.sleep = x.sleep;
          });
        }
      };
    }
    return st;
  };

  S.rc = function () {
    var rc = (W.info && W.info.remoteControl) || {};
    if (rc.value === true && !W.done.rc) { W.done.rc = 'had'; W.results.rc = note('ok', esc(t('wizard.rc.already'))); }
    var invalid = rc.valid === false;
    var backups = W.info ? W.info.backups : '';
    var st = {
      body: head('remote', t('wizard.rc.title'), esc(t('status.rc.why'))) +
        (invalid ? note('warn', esc(t('status.rc.invalid'))) : '') +
        whatBox(W.done.rc === 'had' || invalid ? '' : th('wizard.rc.what', { path: backups }))
    };
    if (W.done.rc) st.next = { label: t('wizard.next'), ok: true };
    else {
      st.skip = true;
      st.primary = {
        label: t('wizard.rc.btn'), icon: 'remote', ok: !invalid,
        run: function (btn) {
          act('rc', btn, function () { return api('POST', '/api/remote-control', { enabled: true }); }, function (x) {
            if (W.info && x.remoteControl) W.info.remoteControl = x.remoteControl;
          });
        }
      };
    }
    return st;
  };

  S.shortcut = function () {
    var had = W.info && W.info.shortcut;
    if (had && !W.done.shortcut) { W.done.shortcut = 'had'; W.results.shortcut = note('ok', esc(t('wizard.shortcut.already'))); }
    var st = {
      body: head('shortcut', t('wizard.shortcut.title'), esc(t('wizard.shortcut.lead'))) +
        whatBox(W.done.shortcut === 'had' ? '' : esc(t('wizard.shortcut.what')))
    };
    if (W.done.shortcut) st.next = { label: t('wizard.next'), ok: true };
    else {
      st.skip = true;
      st.primary = {
        label: t('wizard.shortcut.btn'), icon: 'shortcut', ok: true,
        run: function (btn) {
          act('shortcut', btn, function () { return api('POST', '/api/shortcut'); }, function () {
            if (W.info) W.info.shortcut = true;
          });
        }
      };
    }
    return st;
  };

  S.done = function () {
    var L = steps();
    var items = [];
    function item(ok, label, value, mono) {
      items.push('<li class="' + (ok ? 'yes' : 'no') + '">' + ic(ok ? 'check-circle' : 'circle') + '<span>' + esc(label) + '</span>' +
        (ok ? (value ? '<small class="' + (mono ? 'mono' : '') + '">' + esc(value) + '</small>' : '') : '<small>' + esc(t('wizard.done.skipped')) + '</small>') + '</li>');
    }
    function backupOf(step) { return W.backups[step] ? tt('app.backupAt') + ' ' + W.backups[step] : ''; }
    item(true, t('wizard.done.language'), LANG_NAMES[LANG]);
    item(!!W.mode, t('wizard.done.mode'), W.mode ? tt(MODE_LABEL[W.mode]) : '');
    if (L.indexOf('name') >= 0) item(!!W.done.name, t('wizard.done.name'), W.done.name ? W.name : '');
    if (L.indexOf('folder') >= 0) item(!!W.done.folder, t('wizard.done.folder'), W.done.folder ? (W.folderPath || chosenFolder()) : '', true);
    if (L.indexOf('hooks') >= 0) item(!!W.done.hooks, t('wizard.done.hooks'), backupOf('hooks'), true);
    if (W.wantRemote === true) {
      item(!!W.done.sleep, t('wizard.done.sleep'), backupOf('sleep'), true);
      item(!!W.done.rc, t('wizard.done.rc'), backupOf('rc'), true);
    }
    item(!!W.done.shortcut, t('wizard.done.shortcut'), '');

    // The one next thing. With the presence hooks: open a new session. Without them: a fitting page.
    var hk = (W.info && W.info.hooks) || {};
    var hooksOn = !!W.done.hooks || !!hk.installed;
    var nextHtml, goTab = '', goLabel = '';
    if (hooksOn) nextHtml = th('wizard.done.nextText');
    else if (W.mode === 'one') { nextHtml = esc(t('wizard.welcome.p1')); goTab = 'sessions'; goLabel = t('health.sessions.action'); }
    else { nextHtml = esc(t('health.presence.offText')); goTab = 'presence'; goLabel = t('status.goPresence'); }
    return {
      body: '<div class="wz-check">' + ic('check') + '</div><h2 id="wzTitle" tabindex="-1">' + esc(t('wizard.done.title')) + '</h2>' +
        '<div class="wz-next"><span class="tile t-gr">' + ic('flag') + '</span><div><b>' + esc(t('wizard.done.nextTitle')) + '</b><p>' + nextHtml + '</p>' +
        (goTab ? '<button type="button" class="btn btn-sm" id="wzGo" style="margin-top:10px">' + ic(goTab === 'sessions' ? 'sessions' : 'presence') + '<span>' + esc(goLabel) + '</span></button>' : '') +
        '</div></div>' +
        '<p class="done-sub">' + esc(t('wizard.done.lead')) + '</p><ul class="wz-done-list">' + items.join('') + '</ul>',
      next: { label: t('wizard.finish'), ok: true, finish: true },
      after: function () {
        var g = $('#wzGo');
        if (g) g.addEventListener('click', function () { location.hash = goTab; close(true); });
      }
    };
  };

  /* ---------- render ---------- */

  function render(keepFocus) {
    if (!W.isOpen) return;
    var L = steps();
    if (W.i > L.length - 1) W.i = L.length - 1;
    var name = L[W.i];
    var wz = $('#wizard .wz');
    if (wz) wz.setAttribute('aria-label', tt('wizard.title'));
    $('#wzClose').setAttribute('aria-label', tt('wizard.close'));
    $('#wzClose').setAttribute('title', tt('wizard.close'));
    // The number of steps is known after the "How do you work?" answer, so the count starts after it.
    var counted = W.i >= 2;
    $('#wzCount').textContent = counted ? tt('wizard.stepOf', { n: W.i + 1, total: L.length }) : '';
    $('#wzBar').innerHTML = counted ? L.map(function (s, i) { return '<i class="' + (i <= W.i ? 'on' : '') + '"></i>'; }).join('') : '';

    var body = $('#wzBody'), foot = $('#wzFoot');
    if (W.loading && name !== 'welcome') {
      body.innerHTML = '<div class="wz-step"><span class="sk" style="width:54px;height:54px;border-radius:16px;margin-bottom:18px"></span><span class="sk sk-title"></span>' + skLines(3) + '</div>';
      foot.innerHTML = '';
      return;
    }
    if (!W.info && !W.loading && W.error && name !== 'welcome') {
      body.innerHTML = '<div class="wz-step">' + errorBox(W.error) + '</div>';
      foot.innerHTML = '<button type="button" class="btn btn-lg" id="wzBack">' + ic('arrow-left') + '<span>' + esc(t('wizard.back')) + '</span></button>';
      $('#wzBack').addEventListener('click', back);
      return;
    }
    var ae = document.activeElement;
    var aeId = ae && ae.id && body.contains(ae) ? ae.id : '';
    var aeName = ae && ae.name && body.contains(ae) ? ae.name : '';
    var st = S[name]();
    var scrollTop = body.scrollTop;
    body.innerHTML = '<div class="wz-step' + (keepFocus ? '' : (W.dir < 0 ? ' back' : '')) + '"' + (keepFocus ? ' style="animation:none"' : '') + '>' + st.body + '</div>';
    if (keepFocus) body.scrollTop = scrollTop; else body.scrollTop = 0;

    // Footer: Back | (Skip this step) | main button. The main button is the action of the step, or Next / Finish.
    var main = st.primary || st.next;
    var f = '';
    if (W.i > 0) f += '<button type="button" class="btn btn-ghost btn-lg" id="wzBack">' + ic('arrow-left') + '<span>' + esc(t('wizard.back')) + '</span></button>';
    // A grey button in the same row: 'Not now' on the first screen. It turns red on hover (it cancels).
    // On hover a small bubble explains it (the same text appears as a message after the click).
    if (st.cancel) f += '<button type="button" class="btn btn-quiet btn-lg has-tip" id="wzSkipAll" aria-describedby="wzSkipTip"><span>' + esc(st.cancel.label) + '</span>' +
      '<span class="tip" role="tooltip" id="wzSkipTip">' + esc(st.cancel.tip) + '</span></button>';
    f += '<span class="grow"></span>';
    if (st.skip) f += '<button type="button" class="btn btn-quiet btn-lg" id="wzSkip"><span>' + esc(t('wizard.skip')) + '</span></button>';
    if (main) {
      var icon = st.primary ? st.primary.icon : (main.finish ? 'check' : 'arrow-right');
      f += '<button type="button" class="btn btn-primary btn-lg" id="wzNext"' + (main.ok ? '' : ' disabled') + '>' +
        (st.primary ? ic(icon) + '<span>' + esc(main.label) + '</span>' : '<span>' + esc(main.label) + '</span>' + ic(icon)) + '</button>';
    }
    foot.innerHTML = f;
    if ($('#wzBack')) $('#wzBack').addEventListener('click', back);
    if ($('#wzSkip')) $('#wzSkip').addEventListener('click', next);
    if ($('#wzNext')) $('#wzNext').addEventListener('click', function () {
      if (st.primary) st.primary.run(this);
      else if (main.finish) close(true);
      else next();
    });
    if (st.after) st.after();
    $all('#wzBody .choice input').forEach(function (r) {
      r.addEventListener('change', function () {
        $all('input[name="' + r.name + '"]', body).forEach(function (o) { o.closest('.choice').classList.toggle('is-on', o.checked); });
      });
    });
    if (!keepFocus) {
      var h = $('#wzTitle');
      if (h) h.focus({ preventScroll: true });
    } else if (aeId && document.getElementById(aeId)) document.getElementById(aeId).focus();
    else if (aeName) { var c = $('#wzBody input[name="' + aeName + '"]:checked'); if (c) c.focus(); }
  }

  function next() {
    var L = steps();
    if (W.i >= L.length - 1) return;
    do { W.i++; } while (W.i < L.length - 1 && passedOver(L[W.i]));
    W.dir = 1;
    render();
  }
  function back() {
    var L = steps();
    if (W.i <= 0) return;
    do { W.i--; } while (W.i > 0 && passedOver(L[W.i]));
    W.dir = -1;
    render();
  }

  return {
    open: open,
    close: close,
    render: function () { render(true); },
    isOpen: function () { return W.isOpen; }
  };
})();
