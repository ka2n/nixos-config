import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseTla, parseDot, parseTrace, buildChart, toMermaid, traceSteps } from './statechart.mjs';

const SCRIPT = fileURLToPath(new URL('./statechart.mjs', import.meta.url));
const EXAMPLE_VIEW = fileURLToPath(new URL('./example/charge.view.mjs', import.meta.url));

const node = (id, vars, initial = false) =>
  id + ' [label="' + Object.entries(vars).map(([k, v]) => '/\\\\ ' + k + ' = ' + v.replace(/[\\"]/g, (c) => '\\' + c)).join('\\n') + '"' + (initial ? ',style = filled' : '') + ']';
const edge = (a, b, action) => a + ' -> ' + b + ' [label="' + action + '",color="black",fontcolor="black"];';
const dot = (...lines) => ['strict digraph DiskGraph {', 'nodesep=0.35;', 'subgraph cluster_graph {', 'color="white";', ...lines, '{rank = same; 1;}', '}', '}'].join('\n');

// x counts up 0..3 via Inc; Reset goes back to 0.
const counterDot = dot(
  node('1', { x: '0' }, true),
  edge('1', '-2', 'Inc'),
  node('-2', { x: '1' }),
  edge('-2', '3', 'Inc'),
  edge('-2', '3', 'Inc'),
  node('3', { x: '2' }),
  edge('3', '4', 'Inc'),
  node('4', { x: '3' }),
  edge('4', '1', 'Reset'),
);
const counterView = {
  state: ({ x }) => (x === 0 ? 'Empty' : x < 3 ? 'Some' : 'Full'),
  step: (action) => (action === 'Inc' ? 'add one' : undefined),
};
const traceOf = (name, ...xs) => ({
  name, invariant: 'Small',
  trace: xs.map(([action, x]) => ({ action, state: { x } })),
});


test('parseTla turns TLA+ values into plain JS values', () => {
  assert.equal(parseTla('42'), 42);
  assert.equal(parseTla('-3'), -3);
  assert.equal(parseTla('TRUE'), true);
  assert.equal(parseTla('FALSE'), false);
  assert.equal(parseTla('"x\\"y, z"'), 'x"y, z');
  assert.equal(parseTla('M1'), 'M1');
  assert.deepEqual(parseTla('<<1, "two", <<>>>>'), [1, 'two', []]);
  assert.deepEqual(parseTla('{}'), []);
  assert.deepEqual(parseTla('{1, {M1}}'), [1, ['M1']]);
  assert.deepEqual(parseTla('[b |-> "x", a |-> <<1>>]'), { b: 'x', a: [1] });
  assert.deepEqual(parseTla('(1 :> 2 @@ 3 :> 6)'), { 1: 2, 3: 6 });
  assert.deepEqual(parseTla('(M1 :> {M1} @@ M2 :> {})'), { M1: ['M1'], M2: [] });
  assert.deepEqual(parseTla('(<<1, 2>> :> "z")'), { '[1,2]': 'z' });
  assert.deepEqual(parseTla('<<\n  1,\n  2 >>'), [1, 2]);
});

test('parseTla rejects text it cannot read', () => {
  assert.throws(() => parseTla('<<1, 2'), /TLA\+ value/);
  assert.throws(() => parseTla('1 2'), /TLA\+ value/);
});

test('parseTla keeps integers beyond Number.MAX_SAFE_INTEGER exact', () => {
  assert.equal(parseTla('9007199254740993'), 9007199254740993n);
  assert.equal(parseTla('-9007199254740993'), -9007199254740993n);
});

test('parseDot reads states, the initial marking and deduplicated action edges', () => {
  const g = parseDot(counterDot);
  assert.deepEqual([g.states.get('1').vars, g.states.get('1').initial], [{ x: 0 }, true]);
  assert.deepEqual([g.states.get('-2').vars, g.states.get('-2').initial], [{ x: 1 }, false]);
  assert.equal(g.states.size, 4);
  assert.deepEqual(g.edges, [
    { from: '1', to: '-2', action: 'Inc' },
    { from: '-2', to: '3', action: 'Inc' },
    { from: '3', to: '4', action: 'Inc' },
    { from: '4', to: '1', action: 'Reset' },
  ]);
});

test('parseDot keeps quotes and backslashes inside values', () => {
  const g = parseDot(dot(node('7', { r: '[b |-> "x\\"y", a |-> 1]', s: '"a\\\\b"' }, true)));
  assert.deepEqual(g.states.get('7').vars, { r: { b: 'x"y', a: 1 }, s: 'a\\b' });
});

test('parseDot keeps sets everystate prints unexpanded as opaque text', () => {
  const g = parseDot(dot(node('1', { a: '1..2', b: 'SUBSET {1, 2}', c: '[s: {1, 2}, t: {FALSE, TRUE}]' }, true)));
  assert.deepEqual(g.states.get('1').vars, { a: '1..2', b: 'SUBSET {1, 2}', c: '[s: {1, 2}, t: {FALSE, TRUE}]' });
});

test('parseDot rejects text that is not an everystate graph', () => {
  assert.throws(() => parseDot('hello'), /DOT/);
});

test('parseTrace accepts the whole stdout or only the JSON object', () => {
  const obj = { status: 'invariant', name: 'Small', trace: [{ action: null, state: { x: '0' } }, { action: 'Inc', state: { x: '1' } }] };
  const expected = { invariant: 'Small', loopTo: null, trace: [{ action: null, state: { x: 0 } }, { action: 'Inc', state: { x: 1 } }] };
  assert.deepEqual(parseTrace(JSON.stringify(obj)), expected);
  assert.deepEqual(parseTrace('TLC2 Version 2.19\nError: Invariant Small is violated.\n' + JSON.stringify(obj) + '\n\n'), expected);
});

test('parseTrace keeps loopTo of a liveness trace', () => {
  const t = parseTrace(JSON.stringify({ status: 'liveness', name: 'Live', loopTo: 1, trace: [{ action: null, state: { x: '0' } }] }));
  assert.equal(t.loopTo, 1);
});

test('parseTrace rejects a run without a counterexample', () => {
  assert.throws(() => parseTrace('{"status":"ok","distinct":29}'), /no counterexample trace/);
  assert.throws(() => parseTrace('not json'), /JSON/);
});

test('buildChart collapses states by label, drops inner steps and merges arrows', () => {
  const { chart } = buildChart({ graph: parseDot(counterDot), view: counterView });
  assert.deepEqual(chart.states.map((s) => [s.id, s.label, s.initial]), [
    ['s0', 'Empty', true], ['s1', 'Some', false], ['s2', 'Full', false],
  ]);
  assert.deepEqual(chart.arrows.map((a) => [a.from, a.to, a.label]), [
    ['s0', 's1', 'add one'], ['s1', 's2', 'add one'], ['s2', 's0', 'Reset'],
  ]);
  assert.equal(chart.modelStates, 4);
  assert.equal(chart.hiddenSteps, 0);
});

test('buildChart calls state() once per model state and step() once per edge', () => {
  const calls = { state: 0, step: 0 };
  const view = {
    state: (v) => (calls.state++, counterView.state(v)),
    step: (...a) => (calls.step++, counterView.step(...a)),
  };
  buildChart({ graph: parseDot(counterDot), view, traces: [traceOf('t', [null, 0], ['Inc', 1], ['Inc', 2])] });
  assert.deepEqual(calls, { state: 4, step: 4 });
});

test('buildChart passes before/after vars to step() and hides steps that return null', () => {
  const seen = [];
  const view = {
    state: counterView.state,
    step: (action, from, to) => (seen.push([action, from.x, to.x]), action === 'Reset' ? null : 'add one'),
  };
  const { chart } = buildChart({ graph: parseDot(counterDot), view });
  assert.deepEqual(seen.at(-1), ['Reset', 3, 0]);
  assert.equal(chart.hiddenSteps, 1);
  assert.equal(chart.arrows.length, 2);
});

test('buildChart refuses to hide the only way into a chart state', () => {
  const view = { state: counterView.state, step: (a, f) => (f.x === 0 ? null : a) };
  assert.throws(() => buildChart({ graph: parseDot(counterDot), view }), /unreachable.*"Some".*"Full"/);
});

test('buildChart maps a trace to numbered steps and marks where it ends', () => {
  const t = traceOf('over', [null, 0], ['Inc', 1], ['Inc', 2], ['Inc', 3]);
  const { chart } = buildChart({ graph: parseDot(counterDot), view: counterView, traces: [t] });
  assert.deepEqual(chart.traces, [{
    name: 'over', invariant: 'Small',
    steps: [
      { action: 'Inc', label: 'add one', from: 's0', to: 's1' },
      { action: 'Inc', label: 'add one', from: 's1', to: 's1' },
      { action: 'Inc', label: 'add one', from: 's1', to: 's2' },
    ],
    hiddenSteps: 0, loop: null,
  }]);
  assert.deepEqual(chart.arrows.map((a) => a.traces), [[{ name: 'over', step: 1 }], [{ name: 'over', step: 3 }], []]);
  assert.deepEqual(chart.states.map((s) => s.endsTraces), [[], [], ['over']]);
});

test('buildChart matches a trace action to the parameterised action of the graph', () => {
  const g = parseDot(dot(node('1', { x: '0' }, true), edge('1', '2', 'Inc(1)'), node('2', { x: '1' })));
  const steps = [];
  const view = { state: counterView.state, step: (a) => (steps.push(a), a) };
  const { chart } = buildChart({ graph: g, view, traces: [traceOf('t', [null, 0], ['Inc', 1])] });
  assert.deepEqual(steps, ['Inc(1)']);
  assert.equal(chart.arrows.length, 1);
});

test('buildChart prefers the exact action name and warns when several graph edges fit a trace step', () => {
  const g = parseDot(dot(node('1', { x: '0' }, true), edge('1', '2', 'Inc(1)'), edge('1', '2', 'Inc'), edge('1', '2', 'Inc(2)'), node('2', { x: '1' })));
  const { chart, warnings } = buildChart({ graph: g, view: { state: counterView.state, step: (a) => a }, traces: [traceOf('t', [null, 0], ['Inc', 1])] });
  assert.equal(chart.traces[0].steps[0].action, 'Inc');
  assert.match(warnings.join('\n'), /trace t step 1: 3 graph edges fit "Inc".*using "Inc"/);
});

test('buildChart adds trace states and steps the graph does not have', () => {
  const g = parseDot(dot(node('1', { x: '0' }, true)));
  const { chart } = buildChart({ graph: g, view: counterView, traces: [traceOf('t', [null, 0], ['Inc', 3])] });
  assert.deepEqual(chart.states.map((s) => s.label), ['Empty', 'Full']);
  assert.deepEqual(chart.arrows.map((a) => [a.from, a.to, a.label]), [['s0', 's1', 'add one']]);
});

test('buildChart treats records with fields in another order as the same state', () => {
  const g = parseDot(dot(node('1', { r: '[a |-> 1, b |-> <<[c |-> 1, d |-> 2]>>]' }, true)));
  let calls = 0;
  const view = { state: () => (calls++, 'S'), step: (a) => a };
  buildChart({ graph: g, view, traces: [{ name: 't', invariant: 'I', trace: [{ action: null, state: { r: { b: [{ d: 2, c: 1 }], a: 1 } } }] }] });
  assert.equal(calls, 1);
});

test('buildChart keeps states that differ only beyond Number.MAX_SAFE_INTEGER apart', () => {
  const g = parseDot(dot(node('1', { d: '9007199254740992' }, true), edge('1', '2', 'Inc'), node('2', { d: '9007199254740993' })));
  const { chart } = buildChart({ graph: g, view: { state: ({ d }) => String(d), step: (a) => a } });
  assert.equal(chart.states.length, 2);
});

test('buildChart warns when the chart has more than 20 arrows', () => {
  const view = { state: ({ x }) => 'S' + x, step: (a, f, t) => f.x + '->' + t.x };
  const lines = [node('0', { x: '0' }, true)];
  for (let i = 1; i <= 21; i++) lines.push(node(String(i), { x: String(i) }), edge(String(i - 1), String(i), 'Inc'));
  const { warnings } = buildChart({ graph: parseDot(dot(...lines)), view });
  assert.match(warnings.join('\n'), /21 arrows.*coarser state\(\).*null/s);
});

test('buildChart draws only the traces when the graph has more than 500 states', () => {
  const lines = [node('0', { x: '0' }, true)];
  for (let i = 1; i <= 501; i++) lines.push(node(String(i), { x: String(i) }), edge(String(i - 1), String(i), 'Inc'));
  let stateCalls = 0;
  const view = { state: (v) => (stateCalls++, 'S' + Math.min(v.x, 3)), step: (a) => a };
  const { chart, warnings } = buildChart({ graph: parseDot(dot(...lines)), view, traces: [traceOf('t', [null, 0], ['Inc', 1])] });
  assert.equal(chart.modelStates, 502);
  assert.deepEqual(chart.states.map((s) => s.label), ['S0', 'S1']);
  assert.equal(stateCalls, 2);
  assert.match(warnings.join('\n'), /502 model states.*only the traces/s);
});

test('buildChart refuses hidden trace steps that leave a chart state unreachable when drawing only traces', () => {
  const lines = [node('0', { x: '0' }, true)];
  for (let i = 1; i <= 501; i++) lines.push(node(String(i), { x: String(i) }));
  const view = { state: ({ x }) => (x === 0 ? 'Idle' : 'Unsafe'), step: () => null };
  assert.throws(() => buildChart({ graph: parseDot(dot(...lines)), view, traces: [traceOf('t', [null, 0], ['Go', 1], ['Back', 0])] }), /unreachable.*"Unsafe"/);
});

test('toMermaid writes safe ids, escaped labels, the title and initial arrows', () => {
  const view = { title: 'Counter', state: ({ x }) => (x === 0 ? 'Say "hi"; wait' : 'Done'), step: () => 'go' };
  const { chart } = buildChart({ graph: parseDot(dot(node('1', { x: '0' }, true), edge('1', '2', 'Inc'), node('2', { x: '1' }))), view });
  assert.equal(toMermaid(chart), [
    '---', 'title: Counter', '---', 'stateDiagram-v2',
    '  state "Say #quot;hi#quot;#59; wait" as s0',
    '  state "Done" as s1',
    '  [*] --> s0',
    '  s0 --> s1 : go',
  ].join('\n'));
});

test('toMermaid marks trace arrows and the end state, then lists the steps', () => {
  const t = traceOf('over', [null, 0], ['Inc', 1], ['Inc', 2], ['Inc', 3]);
  const { chart } = buildChart({ graph: parseDot(counterDot), view: counterView, traces: [t] });
  const out = toMermaid(chart);
  assert.match(out, /^stateDiagram-v2$/m);
  assert.match(out, /^  s0 --> s1 : add one \(over#1\)$/m);
  assert.match(out, /^  s1 --> s2 : add one \(over#3\)$/m);
  assert.match(out, /^  s2 --> s0 : Reset$/m);
  assert.match(out, /^  classDef violation /m);
  assert.match(out, /^  class s2 violation$/m);
  assert.match(out, /^  note right of s2 : over ends here \(violates Small\)$/m);
});

test('toMermaid encodes colons in labels', () => {
  const g = parseDot(dot(node('1', { x: '0' }, true), edge('1', '2', 'Inc'), node('2', { x: '1' })));
  const out = toMermaid(buildChart({ graph: g, view: { state: ({ x }) => (x ? 'Done:' : 'Wait: now'), step: () => 'go:' } }).chart);
  assert.match(out, /state "Wait#58; now" as s0/);
  assert.match(out, /s0 --> s1 : go#58;$/m);
});

test('traceSteps says "initial state" only for a one-state trace', () => {
  const steps = (t, view = counterView) => traceSteps(buildChart({ graph: parseDot(counterDot), view, traces: [t] }).chart)[0];
  assert.match(steps(traceOf('t', [null, 0])), /already violated in the initial state/);
  const g = parseDot(dot(node('1', { x: '0' }, true), edge('1', '2', 'Inc'), edge('1', '2', 'Jump'), node('2', { x: '1' })));
  const view = { state: counterView.state, step: (a) => (a === 'Inc' ? null : a) };
  const hidden = traceSteps(buildChart({ graph: g, view, traces: [traceOf('t', [null, 0], ['Inc', 1])] }).chart)[0];
  assert.doesNotMatch(hidden, /initial state/);
  assert.match(hidden, /every step is hidden by the view; it ends in Some/);
});

test('traceSteps says where a liveness trace loops back', () => {
  const t = traceOf('l', [null, 0], ['Inc', 1], ['Inc', 3]);
  const { chart } = buildChart({ graph: parseDot(counterDot), view: counterView, traces: [{ ...t, loopTo: 1 }] });
  assert.deepEqual(chart.traces[0].loop, { to: 's1', step: 1 });
  assert.match(traceSteps(chart)[0], /2\. add one -> Full\nthen it goes back to Some \(after step 1\) and repeats forever/);
  const stutter = buildChart({ graph: parseDot(counterDot), view: counterView, traces: [{ ...t, loopTo: -1 }] }).chart;
  assert.match(traceSteps(stutter)[0], /then it stays in Full forever/);
});

const run = (...args) => spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
const fixture = (t) => {
  const d = mkdtempSync(join(tmpdir(), 'statechart-'));
  t.after(() => rmSync(d, { recursive: true, force: true }));
  const a = { inFlight: '0', seen: 'FALSE', replies: '0', sent: '0', confirmed: 'FALSE', charges: '0' };
  const b = { ...a, inFlight: '1', sent: '1' };
  writeFileSync(join(d, 'g.dot'), dot(node('1', a, true), edge('1', '2', 'Send'), node('2', b)));
  writeFileSync(join(d, 'trace.out'), 'Error: Invariant X is violated.\n' + JSON.stringify({ status: 'invariant', name: 'X', trace: [{ action: null, state: a }, { action: 'Send', state: b }] }) + '\n');
  return d;
};

test('CLI prints a Mermaid block and the trace steps in the view\'s words', (t) => {
  const d = fixture(t);
  const r = run('--view', EXAMPLE_VIEW, '--trace', 'early=' + join(d, 'trace.out'), join(d, 'g.dot'));
  assert.equal(r.status, 0, r.stderr);
  assert.match(r.stdout, /^\x60\x60\x60mermaid\n---\ntitle: .+\n---\nstateDiagram-v2\n/);
  assert.match(r.stdout, /\(early#1\)/);
  assert.match(r.stdout, /\nTrace early \(violates X\):\n1\. .+ -> .+\n/);
});

test('CLI --json prints the chart as one JSON object', (t) => {
  const d = fixture(t);
  const r = run('--json', '--view', EXAMPLE_VIEW, '--trace', 'early=' + join(d, 'trace.out'), join(d, 'g.dot'));
  assert.equal(r.status, 0, r.stderr);
  const j = JSON.parse(r.stdout);
  assert.equal(j.modelStates, 2);
  assert.deepEqual(j.states.map((s) => [s.id, s.initial, s.endsTraces]), [['s0', true, []], ['s1', false, ['early']]]);
  assert.deepEqual(j.arrows[0].traces, [{ name: 'early', step: 1 }]);
  assert.equal(j.traces[0].invariant, 'X');
});

test('CLI exits 2 on usage, view and parse errors', (t) => {
  const d = fixture(t);
  assert.equal(run(join(d, 'g.dot')).status, 2);
  assert.equal(run('--view', join(d, 'missing.mjs'), join(d, 'g.dot')).status, 2);
  writeFileSync(join(d, 'bad.view.mjs'), 'export const state = 1;');
  assert.equal(run('--view', join(d, 'bad.view.mjs'), join(d, 'g.dot')).status, 2);
  writeFileSync(join(d, 'bad.dot'), 'hello');
  const r = run('--view', EXAMPLE_VIEW, join(d, 'bad.dot'));
  assert.equal(r.status, 2);
  assert.match(r.stderr, /DOT/);
});
