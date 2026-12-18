import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const SRC = new URL('../../godot_source/web/host_report.js', import.meta.url);
const code = fs.readFileSync(SRC, 'utf8');

function load(withParent) {
  const posts = [];
  const listeners = {};
  const intervals = [];
  const win = { addEventListener: (n, f) => { listeners[n] = f; }, requestAnimationFrame: () => 1 };
  win.parent = withParent ? { postMessage: (m, o) => posts.push({ m, o }) } : win;
  const con = { error: () => {} };
  const ctx = {
    window: win, console: con, Object, String, Array,
    document: { visibilityState: 'visible', addEventListener: () => {}, getElementById: () => null },
    setInterval: (f, ms) => { intervals.push({ f, ms }); return 1; },
    MutationObserver: undefined,
  };
  vm.runInNewContext(code, ctx);
  return { win, con, posts, listeners, intervals };
}

test('marker on first line', () => {
  assert.match(code.split('\n')[0], /BV-HOST-REPORT v1/);
});

test('alive post with counters reset', () => {
  const t = load(true);
  t.win.__bvHostReport.engineTick();
  t.win.__bvHostReport.engineTick();
  assert.equal(t.intervals[0].ms, 5000);
  t.intervals[0].f();
  const first = t.posts[0].m;
  assert.equal(t.posts[0].o, '*');
  assert.equal(first.source, 'brain-visualizer-web');
  assert.equal(first.v, 1);
  assert.equal(first.kind, 'alive');
  assert.equal(first.engine_ticks, 2);
  assert.equal(first.visibility, 'visible');
  assert.equal(first.frames, 0);
  assert.equal(JSON.stringify(first.stderr_tail), "[]");
  t.intervals[0].f();
  assert.equal(t.posts[1].m.engine_ticks, 0);
});

test('window error posts one clipped error with stderr tail', () => {
  const t = load(true);
  for (let i = 0; i < 7; i++) t.con.error('line ' + i + 'x'.repeat(300));
  t.listeners.error({ message: 'm'.repeat(900), filename: 'http://h/a/b/index.js?q=secret', lineno: 7 });
  assert.equal(t.posts.length, 1);
  const m = t.posts[0].m;
  assert.equal(m.kind, 'error');
  assert.equal(m.where, 'window_error');
  assert.equal(m.message.length, 500);
  assert.equal(m.stderr_tail.length, 5);
  assert.ok(m.stderr_tail.every((l) => l.length <= 200));
  assert.ok(!JSON.stringify(m).includes('secret'));
});

test('no parent: no posts, API still defined', () => {
  const t = load(false);
  assert.equal(t.intervals.length, 0);
  t.win.__bvHostReport.engineTick();
  assert.equal(t.posts.length, 0);
});
