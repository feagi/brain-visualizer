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
  // Now and then Safari's engine breaks off the program with a memory error, mostly while it starts. The page would stay
  // frozen. The brain is in FEAGI, so opening the page again loses nothing. An embedding page decides for itself.
  function reopenAfterCrash(err) {
    if (embedded || !err || err.name !== 'RuntimeError') { return; }
    var now = Date.now(), times = [];
    try {
      times = JSON.parse(window.sessionStorage.getItem('bv-reopened') || '[]').filter(function (t) { return now - t < 600000; });
      if (times.length >= 3) { return; } // it does not help here
      window.sessionStorage.setItem('bv-reopened', JSON.stringify(times.concat(now)));
    } catch (e) { return; }
    console.warn('BV stopped with "' + err.message + '" and is opened again.');
    window.location.reload();
  }
  if (!embedded) {
    var plainError = console.error;
    console.error = function () { // Godot's page catches an error at the start and only writes it here
      Array.prototype.forEach.call(arguments, reopenAfterCrash);
      return plainError.apply(console, arguments);
    };
    window.addEventListener('error', function (ev) { reopenAfterCrash(ev && ev.error); });
    window.addEventListener('unhandledrejection', function (ev) { reopenAfterCrash(ev && ev.reason); });
    return;
  }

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
