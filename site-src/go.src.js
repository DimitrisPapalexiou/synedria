/* Runs only on the English page (/), before anything is drawn. Every language has its own address (/el/, /de/ ...).
   Order: ?lang= in the address (old links), then the saved choice, then the browser languages, then English. */
(function () {
  "use strict";
  var DIRS = @@DIRS@@;
  /*DETECT-START*/
  function pickLang(list, supported) {
    var map = {}, i, alias = { pt: "pt-BR", zh: "zh-Hans", "in": "id" };
    for (i = 0; i < supported.length; i++) map[supported[i].toLowerCase()] = supported[i];
    for (i = 0; i < (list ? list.length : 0); i++) {
      var raw = String(list[i] || "").replace(/_/g, "-").toLowerCase();
      if (!raw) continue;
      if (map[raw]) return map[raw];
      var base = raw.split("-")[0];
      if (alias[base]) return alias[base];
      if (map[base]) return map[base];
    }
    return "en";
  }
  function exactLang(code, supported) {
    var c = String(code || "").replace(/_/g, "-").toLowerCase();
    for (var i = 0; i < supported.length; i++) if (supported[i].toLowerCase() === c) return supported[i];
    return null;
  }
  /*DETECT-END*/
  var SUPPORTED = Object.keys(DIRS), q = null, saved = null;
  try { q = new URLSearchParams(location.search).get("lang"); } catch (e) {}
  try { saved = localStorage.getItem("synedria-lang"); } catch (e) {}
  var code = exactLang(q, SUPPORTED) || exactLang(saved, SUPPORTED) || pickLang(navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language], SUPPORTED);
  if (code !== "en") location.replace(DIRS[code] + location.hash);
})();
