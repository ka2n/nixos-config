#!/usr/bin/env node
// Turns an everystate state graph (-dump dot,actionlabels) into a Mermaid state chart in the reader's own words.
// Usage: node statechart.mjs --view VIEW.mjs [--trace NAME=FILE ...] [--json] GRAPH.dot
import { readFileSync, realpathSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

const ARROW_BUDGET = 20;
const STATE_BUDGET = 500;
const USAGE = 'usage: statechart.mjs --view VIEW.mjs [--trace NAME=FILE ...] [--json] GRAPH.dot';

const edgeKey = (...parts) => parts.join('\0');
const unbackslash = (s) => s.replace(/\\(.)/gs, (_, c) => ({ n: '\n', t: '\t', r: '\r', f: '\f' })[c] ?? c);

const canonical = (vars) => JSON.stringify(vars, (_, v) =>
  typeof v === 'bigint' ? { bigint: String(v) }
  : v && typeof v === 'object' && !Array.isArray(v) ? Object.fromEntries(Object.entries(v).sort(([a], [b]) => (a < b ? -1 : 1)))
  : v);

export function parseTla(text) {
  let i = 0;
  const fail = (why) => { throw new Error('cannot read TLA+ value (' + why + ' at ' + i + '): ' + text); };
  const ws = () => { while (/\s/.test(text[i] ?? '')) i++; };
  const eat = (tok) => (ws(), text.startsWith(tok, i) ? ((i += tok.length), true) : false);
  const expect = (tok) => eat(tok) || fail('expected ' + tok);
  const list = (close, item) => {
    const out = [];
    if (eat(close)) return out;
    do out.push(item()); while (eat(','));
    expect(close);
    return out;
  };
  const token = (re) => {
    ws();
    re.lastIndex = i;
    const m = re.exec(text);
    if (m) i = re.lastIndex;
    return m?.[0];
  };
  const ident = () => token(/[A-Za-z_][A-Za-z0-9_]*/y) ?? fail('expected a name');
  const key = (k) => (typeof k === 'string' || typeof k === 'number' ? String(k) : JSON.stringify(k));
  const value = () => {
    if (eat('<<')) return list('>>', value);
    if (eat('{')) return list('}', value);
    if (eat('[')) return Object.fromEntries(list(']', () => [ident(), (expect('|->'), value())]));
    if (eat('(')) {
      const entries = [];
      do entries.push([key(value()), (expect(':>'), value())]); while (eat('@@'));
      expect(')');
      return Object.fromEntries(entries);
    }
    if (text[i] === '"') return unbackslash((token(/"(?:[^"\\]|\\.)*"/ys) ?? fail('unterminated string')).slice(1, -1));
    const t = token(/-?\d+|[A-Za-z_][A-Za-z0-9_]*/y) ?? fail('unexpected text');
    if (/^-?\d/.test(t)) return Number.isSafeInteger(Number(t)) ? Number(t) : BigInt(t);
    return t === 'TRUE' ? true : t === 'FALSE' ? false : t;
  };
  const v = value();
  ws();
  if (i < text.length) fail('trailing text');
  return v;
}

// everystate prints some sets unexpanded (1..2, SUBSET S, [f: S]); keep those as their text.
const parseVar = (text) => {
  try {
    return parseTla(text);
  } catch {
    return text.replace(/\s+/g, ' ').trim();
  }
};

const unquote = (s) => (s.startsWith('"') ? unbackslash(s.slice(1, -1)) : s);

export function parseDot(text) {
  const states = new Map();
  const edges = new Map();
  const stmt = /^\s*(-?\d+)\s*(?:->\s*(-?\d+)\s*)?\[((?:"(?:[^"\\]|\\.)*"|[^\]"])*)\]/gm;
  for (const [, from, to, body] of text.matchAll(stmt)) {
    const attrs = Object.fromEntries(
      [...body.matchAll(/(\w+)\s*=\s*("(?:[^"\\]|\\.)*"|[^,\s]+)/g)].map(([, k, v]) => [k, unquote(v)]),
    );
    if (to !== undefined) {
      const action = attrs.label ?? null;
      edges.set(edgeKey(from, action, to), { from, to, action });
    } else {
      const vars = parseLabel(from, attrs.label ?? '');
      states.set(from, { vars, key: canonical(vars), initial: attrs.style === 'filled' });
    }
  }
  if (!states.size) throw new Error('no states found: expected the DOT file of everystate -dump dot,actionlabels');
  return { states, edges: [...edges.values()] };
}

function parseLabel(id, label) {
  const vars = {};
  for (const part of label.replace(/^\/\\ /, '').split(/\n\/\\ /)) {
    const m = /^(\w+) = ([\s\S]*)$/.exec(part);
    if (!m) throw new Error('state ' + id + ' in DOT: cannot read variable from "' + part + '"');
    vars[m[1]] = parseVar(m[2]);
  }
  return vars;
}

export function parseTrace(text) {
  let obj;
  try {
    obj = JSON.parse(text);
  } catch {
    try {
      obj = JSON.parse(text.trim().split('\n').at(-1));
    } catch {
      throw new Error('trace: expected the JSON object everystate -json prints on its last line');
    }
  }
  if (!Array.isArray(obj?.trace) || !obj.trace.length) throw new Error('trace: no counterexample trace (status ' + obj?.status + ')');
  return {
    invariant: obj.name ?? obj.status,
    loopTo: obj.loopTo ?? null,
    trace: obj.trace.map(({ action, state }) => ({
      action,
      state: Object.fromEntries(Object.entries(state).map(([k, v]) => [k, parseVar(v)])),
    })),
  };
}

function stepOf(view, action, from, to) {
  const label = view.step?.(action, from, to);
  if (label === undefined) return action ?? '';
  if (label !== null && typeof label !== 'string') throw new Error('view step() must return a string, null or undefined, got ' + JSON.stringify(label));
  return label;
}

function actionsByPair(graph) {
  const byPair = new Map();
  for (const e of graph.edges) {
    const k = edgeKey(graph.states.get(e.from).key, graph.states.get(e.to).key);
    if (!byPair.has(k)) byPair.set(k, []);
    byPair.get(k).push(e.action);
  }
  return byPair;
}

// everystate names a trace step "A" where the graph has "A(1)"; reuse the graph's name so both share one step() result.
function graphAction(byPair, action, fromKey, toKey, where, warnings) {
  const fits = (byPair.get(edgeKey(fromKey, toKey)) ?? []).filter((a) => a === action || a?.startsWith(action + '('));
  const chosen = fits.includes(action) ? action : fits[0] ?? action;
  if (fits.length > 1) warnings.push(where + ': ' + fits.length + ' graph edges fit "' + action + '" (' + fits.join(', ') + '); using "' + chosen + '"');
  return chosen;
}

function unreachable(states, arrows) {
  const next = new Map();
  for (const a of arrows) {
    if (!next.has(a.from)) next.set(a.from, []);
    next.get(a.from).push(a.to);
  }
  const queue = states.filter((s) => s.initial).map((s) => s.id);
  const seen = new Set(queue);
  for (const id of queue) {
    for (const n of next.get(id) ?? []) if (!seen.has(n)) seen.add(n), queue.push(n);
  }
  return states.filter((s) => !seen.has(s.id));
}

export function buildChart({ graph, view, traces = [] }) {
  const warnings = [];
  const labels = new Map();
  const steps = new Map();
  const states = new Map();
  const arrows = new Map();
  let hiddenSteps = 0;
  const chartState = (vars, key) => {
    if (!labels.has(key)) {
      const label = view.state(vars);
      if (typeof label !== 'string' || !label) throw new Error('view state() must return a non-empty string, got ' + JSON.stringify(label));
      labels.set(key, label);
    }
    const label = labels.get(key);
    if (!states.has(label)) states.set(label, { id: 's' + states.size, label, initial: false, endsTraces: [] });
    return states.get(label);
  };
  const addStep = (action, from, to, label) => {
    if (label === null) return null;
    const k = edgeKey(from.id, label, to.id);
    if (from !== to && !arrows.has(k)) arrows.set(k, { from: from.id, to: to.id, label, traces: [] });
    return { action, label, from: from.id, to: to.id, arrow: arrows.get(k) };
  };

  const traceOnly = graph.states.size > STATE_BUDGET && traces.length > 0;
  if (graph.states.size > STATE_BUDGET) {
    warnings.push(traceOnly
      ? graph.states.size + ' model states (more than ' + STATE_BUDGET + '): drawing only the traces'
      : graph.states.size + ' model states (more than ' + STATE_BUDGET + ') and no --trace: drawing all of them');
  }
  if (!traceOnly) {
    for (const { vars, key, initial } of graph.states.values()) chartState(vars, key).initial ||= initial;
    for (const e of graph.edges) {
      const from = graph.states.get(e.from);
      const to = graph.states.get(e.to);
      const label = stepOf(view, e.action, from.vars, to.vars);
      if (label === null) hiddenSteps++;
      if (traces.length) steps.set(edgeKey(from.key, e.action, to.key), label);
      addStep(e.action, chartState(from.vars, from.key), chartState(to.vars, to.key), label);
    }
  }

  const byPair = traces.length ? actionsByPair(graph) : new Map();
  const chartTraces = traces.map(({ name, invariant, trace, loopTo = null }) => {
    const keys = trace.map((t) => canonical(t.state));
    const at = (k) => chartState(trace[k].state, keys[k]);
    const listed = [];
    const stepsBefore = [0];
    let hidden = 0;
    at(0).initial = true;
    for (let k = 1; k < trace.length; k++) {
      const action = graphAction(byPair, trace[k].action, keys[k - 1], keys[k], 'trace ' + name + ' step ' + k, warnings);
      const sk = edgeKey(keys[k - 1], action, keys[k]);
      if (!steps.has(sk)) {
        const label = stepOf(view, action, trace[k - 1].state, trace[k].state);
        if (label === null) hiddenSteps++;
        steps.set(sk, label);
      }
      const s = addStep(action, at(k - 1), at(k), steps.get(sk));
      if (s) {
        listed.push({ action: s.action, label: s.label, from: s.from, to: s.to });
        s.arrow?.traces.push({ name, step: listed.length });
      } else hidden++;
      stepsBefore.push(listed.length);
    }
    const end = at(trace.length - 1);
    end.endsTraces.push(name);
    // loopTo -1: the trace stutters in its last state forever.
    const loop = loopTo === null ? null
      : loopTo < 0 ? { to: end.id, step: null }
      : { to: at(loopTo).id, step: stepsBefore[loopTo] };
    return { name, invariant, steps: listed, hiddenSteps: hidden, loop };
  });

  const lost = unreachable([...states.values()], [...arrows.values()]);
  if (lost.length) {
    throw new Error('hiding steps with null leaves chart states unreachable from an initial state: ' +
      lost.map((s) => JSON.stringify(s.label)).join(', '));
  }
  if (arrows.size > ARROW_BUDGET) {
    warnings.push(arrows.size + ' arrows (budget ' + ARROW_BUDGET + '): use coarser state() labels or hide steps with null');
  }
  const chart = {
    title: view.title ?? null,
    states: [...states.values()],
    arrows: [...arrows.values()],
    traces: chartTraces,
    hiddenSteps,
    modelStates: graph.states.size,
  };
  return { chart, warnings };
}

const esc = (s) => s.replace(/;/g, '#59;').replace(/"/g, '#quot;').replace(/:/g, '#58;').replace(/\s*\n\s*/g, ' ');

export function toMermaid(chart) {
  const out = [];
  if (chart.title) out.push('---', 'title: ' + (/^[\w ,.()-]*$/.test(chart.title) ? chart.title : JSON.stringify(chart.title)), '---');
  out.push('stateDiagram-v2');
  for (const s of chart.states) out.push('  state "' + esc(s.label) + '" as ' + s.id);
  for (const s of chart.states) if (s.initial) out.push('  [*] --> ' + s.id);
  for (const a of chart.arrows) {
    const label = [a.label, ...(a.traces.length ? ['(' + a.traces.map((t) => t.name + '#' + t.step).join(', ') + ')'] : [])].join(' ').trim();
    out.push('  ' + a.from + ' --> ' + a.to + (label ? ' : ' + esc(label) : ''));
  }
  const invariants = new Map(chart.traces.map((t) => [t.name, t.invariant]));
  const ends = chart.states.filter((s) => s.endsTraces.length);
  if (ends.length) out.push('  classDef violation fill:#fde2e2,stroke:#c0392b,stroke-width:2px');
  for (const s of ends) {
    const why = s.endsTraces.map((n) => n + ' ends here (violates ' + invariants.get(n) + ')');
    out.push('  class ' + s.id + ' violation', '  note right of ' + s.id + ' : ' + esc(why.join('<br/>')));
  }
  return out.join('\n');
}

export function traceSteps(chart) {
  const label = new Map(chart.states.map((s) => [s.id, s.label]));
  const end = new Map(chart.states.flatMap((s) => s.endsTraces.map((n) => [n, s.label])));
  const loop = ({ loop: l }) => !l ? []
    : l.step === null ? ['then it stays in ' + label.get(l.to) + ' forever']
    : ['then it goes back to ' + label.get(l.to) + ' (' + (l.step ? 'after step ' + l.step : 'the start') + ') and repeats forever'];
  return chart.traces.map((t) => [
    'Trace ' + t.name + ' (violates ' + t.invariant + '):',
    ...t.steps.map((s, k) => (k + 1) + '. ' + s.label + ' -> ' + label.get(s.to)),
    ...(t.steps.length ? [] : [t.hiddenSteps ? '(every step is hidden by the view; it ends in ' + end.get(t.name) + ')' : '(already violated in the initial state)']),
    ...loop(t),
  ].join('\n'));
}

export async function loadView(path) {
  const mod = await import(pathToFileURL(resolve(path)).href);
  const view = typeof mod.default === 'object' && mod.default ? mod.default : mod;
  if (typeof view.state !== 'function') throw new Error('view ' + path + ': must export a state(vars) function');
  if (view.step !== undefined && typeof view.step !== 'function') throw new Error('view ' + path + ': step must be a function');
  if (view.title !== undefined && typeof view.title !== 'string') throw new Error('view ' + path + ': title must be a string');
  return view;
}

export async function main(argv, { stdout, stderr }) {
  try {
    const { values, positionals } = parseArgs({
      args: argv,
      allowPositionals: true,
      options: { view: { type: 'string' }, trace: { type: 'string', multiple: true, default: [] }, json: { type: 'boolean' }, help: { type: 'boolean', short: 'h' } },
    });
    if (values.help) return stdout.write(USAGE + '\n'), 0;
    if (!values.view || positionals.length !== 1) throw new Error(USAGE);
    const traces = values.trace.map((arg) => {
      const m = /^([\w.-]+)=(.+)$/.exec(arg);
      if (!m) throw new Error('--trace expects NAME=FILE (NAME: letters, digits, _ . -), got ' + arg);
      return { name: m[1], ...parseTrace(readFileSync(m[2], 'utf8')) };
    });
    if (new Set(traces.map((t) => t.name)).size !== traces.length) throw new Error('--trace names must be unique');
    const view = await loadView(values.view);
    const { chart, warnings } = buildChart({ graph: parseDot(readFileSync(positionals[0], 'utf8')), view, traces });
    for (const w of warnings) stderr.write('statechart: warning: ' + w + '\n');
    if (values.json) stdout.write(JSON.stringify(chart, null, 2) + '\n');
    else stdout.write(['\x60\x60\x60mermaid\n' + toMermaid(chart) + '\n\x60\x60\x60', ...traceSteps(chart)].join('\n\n') + '\n');
    return 0;
  } catch (e) {
    stderr.write('statechart: ' + e.message + '\n');
    return 2;
  }
}

const invokedPath = process.argv[1] && (() => { try { return realpathSync(process.argv[1]); } catch { return null; } })();
if (invokedPath === fileURLToPath(import.meta.url)) process.exitCode = await main(process.argv.slice(2), process);
