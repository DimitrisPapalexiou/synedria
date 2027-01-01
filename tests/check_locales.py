# check_locales.py - checks every locales/<code>.json against locales/en.json, or the files given.
# Runs on any computer with Python 3 (also on a Mac without PowerShell). tests/test-locales.ps1 stays the check on Windows.
# Run: python3 -I tests/check_locales.py            (all files in locales/)
#      python3 -I tests/check_locales.py fr.json    (one or more files, any path)
import html, json, os, re, sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOC = os.path.join(ROOT, 'locales')
PH = re.compile(r'\{(\w+)\}')
TAG = re.compile(r'<[^>]+>')
# Forbidden words per language (STYLE-GUIDE 2). Other languages: only the em dash is checked here.
BAD = {
    'en': re.compile(r'\b(maybe|might|probably|simply)\b|\bjust (?!now)', re.I),
    'el': re.compile(r'μάλλον|ίσως|μπορεί |χρειάζεται|με το χέρι', re.I),   # the same list as tests/test-locales.ps1
}
EXTRA_KEYS = {'meta.machineTranslated'}


def parts(v):
    return v if isinstance(v, list) else [v]


def plain(s):
    return html.unescape(TAG.sub('', s))


QUOTES = [
    ('status.sleep.btnNote', 'status.sleep.btnRestore'), ('status.sleep.btnNote', 'status.lid.0'),
    ('status.lid.step4', 'status.lid.0'), ('status.gitNoName', 'tab.presence'),
    ('sessions.noRoot', 'app.refresh'), ('sessions.resumeHelp', 'sessions.copyResume'),
    ('sessions.hint.codeMissing', 'tab.move'), ('sessions.hint.outside', 'tab.move'), ('sessions.hint.dup', 'tab.move'),
    ('move.when1', 'tab.sessions'), ('move.desktopWarn', 'move.btnUndo'), ('move.desktopWarn', 'move.history'),
    ('move.desktopWarn', 'sessions.inDesktop'), ('move.quitClaude', 'move.btnCheckAgain'),
    ('move.applyLocked', 'move.btnApply'), ('move.applyLocked', 'move.btnCheckAgain'),
    ('move.confirm', 'move.btnUndo'), ('move.confirm', 'move.history'), ('move.confirm1', 'move.btnUndo'), ('move.confirm1', 'move.history'),
    ('presence.lead', 'presence.install'), ('presence.scriptOld', 'presence.reinstall'), ('presence.scriptOld', 'tab.presence'),
    ('presence.sameAs', 'ui.advanced'), ('presence.warn.localFolder', 'presence.folder'), ('presence.warn.localFolder', 'ui.setup'),
    ('presence.reposHelp', 'presence.noId'), ('ui.presence.notInstalledText', 'presence.install'),
    ('guide.remote.steps', 'status.rc.btnOn'), ('guide.remote.steps', 'status.sleep.btnNever'), ('guide.remote.steps', 'tab.status'),
    ('guide.transfer.steps', 'transfer.btnSend'), ('guide.transfer.steps', 'transfer.btnTake'), ('guide.transfer.steps', 'transfer.title'),
    ('guide.transfer.steps', 'tab.sessions'), ('guide.rules.list', 'tab.presence'),
    ('wizard.remote.noSub', 'tab.status'), ('wizard.sleep.what', 'tab.status'),
    ('transfer.empty', 'transfer.btnSend'), ('transfer.notReadyHint', 'app.refresh'), ('transfer.err.noSession', 'app.refresh'),
    ('transfer.err.noPackage', 'app.refresh'), ('transfer.exported', 'transfer.btnTake'), ('transfer.err.claudeRunning', 'transfer.btnTake'),
    ('transfer.takeLocked', 'transfer.btnTake'), ('transfer.quitClaude', 'move.btnCheckAgain'),
    ('transfer.confirmNewer', 'transfer.history'), ('transfer.confirmNewer', 'move.btnUndo'),
    ('transfer.importedErrors', 'transfer.history'), ('transfer.importedErrors', 'move.btnUndo'),
    ('transfer.importedTerminal', 'sessions.copyResume'),
    ('server.scan.needHost', 'server.conn.test'), ('server.err.noHost', 'server.conn.test'), ('server.err.hostKey', 'server.conn.test'),
    ('server.prepare.note', 'server.apply.btn'), ('server.ready.lead', 'server.apply.btn'),
    ('server.err.workerGone', 'server.cancel.btn'), ('server.err.cleanFirst', 'server.cancel.btn'), ('server.err.localLeft', 'server.cancel.btn'),
    ('server.files.notCopied', 'server.files.again'), ('server.proof.none', 'server.verify.btn'),
    ('server.done.archCount', 'server.done.archCheck'), ('server.push.failed', 'server.report.push'),
    ('server.err.noSource', 'server.conn.advanced'), ('server.files.resultWarn', 'server.files.colProblems'),
    ('server.proof.leadWarn', 'server.left.title'), ('server.proof.leadStale', 'server.left.title'), ('server.proof.leadStale1', 'server.left.title'),
    ('server.proof.lost', 'server.verify.btn'), ('server.push.noList', 'server.scan.again'),
    ('server.scan.cloudDenied', 'server.col.server'),
    ('server.done.never', 'server.cont.btn'), ('server.cont.lead', 'server.cont.btn'),
    ('transfer.err.teamFolder', 'transfer.changeFolder'), ('transfer.err.localFolder', 'transfer.changeFolder'),
    ('transfer.err.severalInFile', 'file.btnOpen'), ('file.lead', 'file.btnSave'), ('file.saved', 'file.btnOpen'), ('file.saved', 'tab.sessions'),
    ('transfer.interrupted', 'move.btnUndo'), ('transfer.lost', 'transfer.history'), ('file.inDeleted', 'sessions.copyResume'), ('transfer.importedDeleted', 'sessions.copyResume'), ('file.importNote', 'transfer.history'), ('file.importNote', 'move.btnUndo'), ('file.confirmReplace', 'move.btnUndo'), ('file.importedErrors', 'move.btnUndo'),
    ('file.readable.tooLarge', 'file.btnSave'),
    ('file.terminalOnly', 'sessions.copyResume'), ('file.err.claudeRunning', 'file.btnImport'),
    ('sessions.resumeHelpCmd', 'sessions.copyResume'), ('guide.missing.lead', 'tab.sessions'),
    ('guide.leaves.list', 'transfer.btnSend'), ('guide.leaves.list', 'file.btnSave'), ('guide.leaves.list', 'presence.install'),
    ('guide.leaves.list', 'server.conn.test'), ('guide.leaves.list', 'server.scan.btn'), ('guide.leaves.list', 'server.prepare.btn'),
    ('guide.leaves.list', 'server.apply.btn'), ('guide.leaves.list', 'server.push.box'), ('guide.leaves.list', 'server.verify.btn'),
    ('guide.leaves.list', 'wizard.folder.btn'), ('guide.leaves.list', 'ui.setup'),
]



def check(path, en):
    fails = []
    def ok(cond, msg):
        if not cond:
            fails.append(msg)
    code = os.path.basename(path)[:-5]
    text = open(path, encoding='utf-8').read()
    try:
        b = json.loads(text)
    except ValueError as e:
        return ['invalid JSON: %s' % e]
    ok(json.dumps(b, indent=2, ensure_ascii=False) + '\n' == text, 'format: not 2-space indent, UTF-8 and a final newline like en.json')
    keys = [k for k in b if k not in EXTRA_KEYS]
    ok(keys == list(en), 'keys: not the same keys in the same order as en.json (missing %s, extra %s)' % (sorted(set(en) - set(keys))[:5], sorted(set(keys) - set(en))[:5]))
    ok(bool(b.get('meta.language')), 'meta.language is empty')
    bad = BAD.get(code)
    for k, va in en.items():
        if k not in b:
            continue
        vb = b[k]
        ok(type(va) is type(vb), '%s: type differs from en.json' % k)
        if isinstance(va, list) and isinstance(vb, list):
            ok(len(va) == len(vb), '%s: array length differs' % k)
            if k == 'guide.choose.rows':
                for i, y in enumerate(vb):
                    ok(y.count('|') == 1, '%s[%d]: text|label format broken' % (k, i))
        for i, (x, y) in enumerate(zip(parts(va), parts(vb))):
            ok(Counter(PH.findall(x)) == Counter(PH.findall(y)), '%s[%d]: placeholders %s, en.json has %s' % (k, i, sorted(PH.findall(y)), sorted(PH.findall(x))))
            ok(Counter(TAG.findall(x)) == Counter(TAG.findall(y)), '%s[%d]: HTML tags %s, en.json has %s' % (k, i, sorted(TAG.findall(y)), sorted(TAG.findall(x))))
        for y in parts(vb):
            ok('\u2014' not in y, '%s: em dash U+2014' % k)
            m = bad.search(y) if bad else None
            ok(not m, '%s: forbidden word "%s"' % (k, m.group(0) if m else ''))
        if k.startswith(('hook.', 'time.')):
            ok(isinstance(vb, str) and not TAG.search(vb), '%s: must be a plain string without HTML' % k)
    for q, lab in QUOTES:
        if q in b and lab in b:
            label = plain(b[lab])
            ok(label in plain(' '.join(parts(b[q]))), 'label quote: %s does not contain the label of %s ("%s")' % (q, lab, label))
    return fails


def main(argv):
    en = json.load(open(os.path.join(LOC, 'en.json'), encoding='utf-8'))
    files = argv or sorted(os.path.join(LOC, f) for f in os.listdir(LOC) if f.endswith('.json'))
    total = 0
    for f in files:
        if not os.path.isabs(f) and not os.path.exists(f):
            f = os.path.join(LOC, f)
        fails = check(f, en)
        total += len(fails)
        print('%-12s %s' % (os.path.basename(f), 'PASS' if not fails else 'FAIL (%d)' % len(fails)))
        for m in fails[:40]:
            print('    ' + m)
    return 1 if total else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
