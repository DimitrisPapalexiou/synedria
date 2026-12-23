// load-app.js - app/web/app.js in an empty page made of plain objects, for the tests that need one function of it.
// As a program (tests\test-resume.ps1): prints the command of the button "Copy the terminal command" as ASCII JSON.
//   node tests/load-app.js <ps|cmd> <folder, as base64 of UTF-16> <path of claude, or - when it is on PATH> <id>
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');

exports.load = function (lang) {
  const EL = {};
  const store = {};
  const doc = {
    hidden: false, activeElement: null, title: '', documentElement: {},
    querySelector(sel) { return EL[sel] || null; }, querySelectorAll() { return []; }, addEventListener() { },
    createElement() { const e = { textContent: '' }; Object.defineProperty(e, 'innerHTML', { set(v) { this.textContent = String(v).replace(/<[^>]*>/g, ''); } }); return e; }
  };
  const ctx = {
    document: doc, location: { hash: '#status' }, console, Promise, Date, Intl, JSON, Math,
    localStorage: { getItem(k) { return k in store ? store[k] : null; }, setItem(k, v) { store[k] = String(v); }, removeItem(k) { delete store[k]; } },
    setTimeout() { return 0; }, clearTimeout() { }, setInterval() { return 0; }, clearInterval() { }, EL, store
  };
  ctx.window = ctx;
  vm.createContext(ctx);
  const root = path.join(__dirname, '..');
  vm.runInContext(fs.readFileSync(path.join(root, 'app', 'web', 'app.js'), 'utf8'), ctx, { filename: 'app.js' });
  ctx.EN = JSON.parse(fs.readFileSync(path.join(root, 'locales', 'en.json'), 'utf8'));
  ctx.STR = JSON.parse(fs.readFileSync(path.join(root, 'locales', lang + '.json'), 'utf8'));
  ctx.LANG = lang;
  return ctx;
};

if (require.main === module) {
  const a = process.argv.slice(2);
  const s = exports.load('en').resumeCommand(a[0], Buffer.from(a[1], 'base64').toString('utf16le'), a[2] === "-" ? "" : a[2], a[3]);
  console.log(JSON.stringify(s).replace(/[\u007f-\uffff]/g, (c) => '\\u' + ('000' + c.charCodeAt(0).toString(16)).slice(-4)));
}
