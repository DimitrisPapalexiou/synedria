/* Synedria: "Save a readable copy" of one conversation, and the warning about keys and passwords before a
   conversation goes into a file (Sessions tab). The server parts are app/lib/readable.ps1 and
   app/lib/secrets.ps1. Uses the helpers of app.js and file.js. */
'use strict';

// Names of services and formats are the same in every language.
var SECRET_NAMES = { aws: 'AWS (AKIA)', github: 'GitHub (ghp_, github_pat_)', anthropic: 'Anthropic (sk-ant-)', openai: 'OpenAI (sk-)', google: 'Google (AIza)', slack: 'Slack (xox)', stripe: 'Stripe (sk_live_)', jwt: 'JWT', supabase: 'Supabase (sb_secret_)', bearer: 'Authorization: Bearer', url: 'URL (user:password@host)' };

// The answer of /api/file/check as lines for the confirmation. It has numbers only, never a value.
function secretText(x) {
  // Always said, also when the check found no key: it knows only some formats.
  var limits = '\n\n' + tt('file.secrets.limits');
  if (!x || !x.ok) return '\n\n' + tt('file.secrets.failed') + limits;
  var lines = arr(x.found).map(function (f) { return (SECRET_NAMES[f.kind] || tt('file.secrets.kind.' + f.kind)) + ': ' + (+f.n); });
  var h = lines.length ? '\n\n' + tt('file.secrets.found') + '\n' + lines.join('\n') + '\n' + tt('file.secrets.advice') : '';
  if (!x.complete) h += '\n\n' + tt('file.secrets.partial');
  return h + limits;
}

// list: [{ project, id }]. It warns and never stops the person: a check that fails gives one more line.
function secretWarning(list) {
  var done = workingToast(tt('file.secrets.checking'));
  return api('POST', '/api/file/check', { sessions: list.map(function (x) { return { project: x.project, id: x.id }; }) }).then(function (x) {
    done();
    return secretText(x);
  });
}

function readableSave(project, id, title, btn) {
  if (fileBusy) return Promise.resolve();
  fileBusy = true;
  busy(btn, true);
  return secretWarning([{ project: project, id: id }]).then(function (warn) {
    fileBusy = false;
    busy(btn, false);
    return confirmDialog(tt('file.readable.confirm', { title: title || t('sessions.noTitle') }) + warn, tt('file.readable.btn'), false).then(function (yes) {
      if (!yes || fileBusy) return;
      fileBusy = true;
      busy(btn, true);
      var done = workingToast(tt('file.readable.saving'));
      return api('POST', '/api/file/readable', { project: project, id: id, language: LANG }).then(function (x) {
        fileBusy = false;
        busy(btn, false);
        done();
        var h = x.lost ? note('amber', esc(t('file.lostSave'))) : note(x.ok ? 'ok' : 'warn', (x.message ? msgHtml(x.message) : esc(serverError(x))) +
          (x.ok ? '<br><button type="button" class="btn btn-sm file-in-note" data-fshow>' + ic('folder') + '<span>' + esc(t('file.btnShow')) + '</span></button>' : ''));
        fileMsg(h);
        if (!x.lost) toast(x.ok ? t('app.done') : serverError(x), x.ok ? 'ok' : 'warn');
        scrollToId('file');
      });
    });
  });
}

window.SynReadable = {
  warning: secretWarning,
  button: function (project, s) {
    return '<button type="button" class="btn btn-sm" data-readable="' + esc(project + '|' + s.id) + '" data-title="' + esc(s.title || '') + '">' + ic('copy') + '<span>' + esc(t('file.readable.btn')) + '</span></button>';
  },
  onClick: function (btn) {
    var v = btn.getAttribute('data-readable') || '', at = v.indexOf('|');
    return readableSave(v.substring(0, at), v.substring(at + 1), btn.getAttribute('data-title') || '', btn);
  }
};
