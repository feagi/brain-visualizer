// BV-HOST-REPORT v1: posts errors and liveness of the web export to the embedding page.
(function () {
  'use strict';
  var counters = { frames: 0, ticks: 0 };
  var stderrTail = [];
  var embedded = window.parent !== window;

  function clip(s, n) {
    s = String(s === undefined || s === null ? '' : s);
    return s.length > n ? s.slice(0, n) : s;
  }
  function basename(f) {
    var p = String(f || '').split('?')[0].split('#')[0].split('/');
    return p[p.length - 1];
  }
  function post(obj) {
    try {
      window.parent.postMessage(Object.assign({ source: 'brain-visualizer-web', v: 1 }, obj), '*');
    } catch (e) { /* host unreachable */ }
  }
  function reportError(where, message) {
    post({ kind: 'error', where: where, message: clip(message, 500), stderr_tail: stderrTail.slice() });
  }

  window.__bvHostReport = {
    engineTick: function () { counters.ticks += 1; }
  };
  if (!embedded) { return; }

  var origError = console.error;
  console.error = function () {
    try {
      var line = Array.prototype.map.call(arguments, function (a) { return String(a); }).join(' ');
      stderrTail.push(clip(line, 200));
      if (stderrTail.length > 5) { stderrTail.shift(); }
    } catch (e) { /* ignore */ }
    return origError.apply(console, arguments);
  };

  window.addEventListener('error', function (ev) {
    var msg = String(ev && ev.message !== undefined ? ev.message : '');
    var file = basename(ev && ev.filename);
    if (file) { msg += ' (' + file + ':' + (ev.lineno || 0) + ')'; }
    reportError('window_error', msg);
  });
  window.addEventListener('unhandledrejection', function (ev) {
    var r = ev && ev.reason;
    reportError('unhandled_rejection', r && r.message ? r.message : r);
  });

  function frame() {
    counters.frames += 1;
    window.requestAnimationFrame(frame);
  }
  window.requestAnimationFrame(frame);

  setInterval(function () {
    var msg = {
      kind: 'alive',
      frames: counters.frames,
      engine_ticks: counters.ticks,
      visibility: document.visibilityState,
      stderr_tail: stderrTail.slice()
    };
    counters.frames = 0;
    counters.ticks = 0;
    post(msg);
  }, 5000);

  document.addEventListener('DOMContentLoaded', function () {
    var canvas = document.getElementById('canvas');
    if (canvas) {
      canvas.addEventListener('webglcontextlost', function () {
        reportError('webgl_context_lost', 'WebGL context lost');
      });
    }
    var notice = document.getElementById('status-notice');
    if (notice && typeof MutationObserver !== 'undefined') {
      new MutationObserver(function () {
        var t = (notice.textContent || '').trim();
        if (t) { reportError('startup_notice', t); }
      }).observe(notice, { childList: true, characterData: true, subtree: true });
    }
  });
})();
