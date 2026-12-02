---
name: formal-verification
disable-model-invocation: true
description: "Model-check a design with TLA+ and everystate, turn real counterexamples into regression tests, and keep a committed model in step with the code. Use for races, retries, timeouts, locks, leases, queues, state machines, distributed protocols; for \"model-check this\", \"prove this invariant\", \"can these steps happen in a bad order?\"; or to bring a repository's existing models back in line with changed code."
---

# Formal verification

A test checks the cases someone thought to write. A model checker checks every order of steps in a
small model of the design. Use it when the question is whether events can happen in an order that
breaks a promise, and the answer depends on interleavings that tests rarely reach.

It verifies the model, not the code. For "does this function behave for every input" (overflow,
parsers, data-structure invariants), use property-based tests on the real code instead, and say so.
A model-only failure is not yet an implementation bug.

## Start here

Look for models already in the repository (`*.tla` with `.cfg` files, usually under `spec/`, with a
README naming the covered code and the sync commit). If any exist, first bring each one that covers
the requested area, or every one when no area was named, back in line with the code ("Keep an
existing model in sync" below). Then model only what the request needs and no model covers yet.

## The tool

everystate (https://github.com/mattzcarey/everystate) is a TLA+ model checker shipped as one
binary. Use the repository's pinned version; if there is none, pick one and
record it. Read that version's `-h` and `conform -help` before choosing flags.

```sh
npx -y everystate@<version> -json -workers auto Spec.tla           # reads Spec.cfg next to it
npx -y everystate@<version> -json -config Broken.cfg Spec.tla      # another configuration
npx -y everystate@<version> -simulate num=50000 -depth 150 -seed 7 Spec.tla
```

Exit codes: 0 every reachable state checked, nothing found; 10 an `ASSUME` fails; 11 deadlock;
12 invariant violated; 13 temporal or action property violated; 150/151 the spec/the `.cfg` is
invalid. Deadlock checking is on by default: for a spec that may legitimately stop, set
`CHECK_DEADLOCK FALSE` in the `.cfg`. `-json` prints one object on the last line with `status`;
a violation adds `name` and `trace` (a list of `{action, state}` steps, the shortest one unless
simulating), and a setup error gives `kind` and `message` instead. `-dump dot,actionlabels FILE`
writes the reachable state graph. Use `-simulate` only when the state space is
too large to enumerate: a pass then covers only the behaviours generated. Run expensive checks
according to the environment's heavy-compute rules.

## Model it

1. **Pick the promise.** One sentence the code must keep, where a break harms users: "a card is
   charged at most once". Take it from the domain contract, the code and its tests, not from what
   the implementation happens to do. Ask the user only what the code cannot tell you. If the user
   named an area or a bug, start there; otherwise pick the strongest such promise, not the easiest.
2. **Model the steps, not the code.** One variable per piece of state that matters, one action per
   step that can interleave with others. What the model treats as one step must be one indivisible
   step in the code: a read then a write is two actions unless a lock or transaction makes it one.
   Include the failures: lost messages, timeouts, crashes, retries, lease expiry, stale state. Use
   the code's names and comment each action with the function it stands for.
3. **Bound it.** Constants in the `.cfg` keep the model finite (2–3 workers, 3 retries). Use
   CONSTANTS to switch between current and proposed behaviour, one `.cfg` per instance, with the
   same properties in each.
4. **State the properties.** A `TypeOK` invariant first; it catches modelling mistakes. Then the
   promise as an `INVARIANT` ("never bad") or a `PROPERTY` ("eventually good", which needs
   fairness in `Spec`).
5. **See it fail.** A check that has never failed proves nothing. Break the model the way the code
   could break (remove the guard, reorder two steps), confirm the checker reports it, and keep that
   as a second `.cfg`. Then make the same break as a scratch change in the real code and confirm the
   check or its regression test catches it; drop the scratch change and confirm the baseline is back.

Follow the repository's conventions for placement; otherwise use `spec/tla/` in the affected
component, with a README that records the one command that runs each check, the version, bounds and
assumptions, which files and functions each action covers, and the **sync commit**: the commit at
which the model was last confirmed to describe the code.

## Read the result

On a violation, retell the trace as a short story in the code's words, then check each step
against the code: can the code actually take it? If not, the model is wrong; refine it rather than
report an abstraction artefact. Do not weaken a property or the model to get a pass.

Record the command, version, bounds, worker count, seed when used, state counts and result.
Distinguish counterexample found, no violation within the checked scope, timeout, and incomplete
run. A pass covers the model at those bounds, never arbitrary production executions.

## Show the result as a figure

When explaining a model or a counterexample to a person, draw its state chart in the reader's
words. Load `/figure-docs` first and follow it for where and how to show the figure; this section
only produces the chart.

1. Write a view module next to the model (example: `scripts/example/charge.view.mjs`).
   `state(vars)` returns what the reader sees ("Paying", "Lease held, write pending"), never
   variable names; model states that behave alike share a label. `step(action, from, to)` returns
   what the reader sees happen ("the connect fails"), with a needed condition in brackets;
   `null` hides the step, `undefined` keeps the action name. `title` is optional. `vars` are plain
   values: sequences and sets are arrays, records and functions objects, model values strings,
   integers beyond 2^53 BigInt, and values everystate prints unexpanded (`1..2`, `SUBSET S`) text.
2. Dump the graph and each violation's trace, then build the chart:

   ```sh
   npx -y everystate@<version> -dump dot,actionlabels graph.dot Spec.tla
   npx -y everystate@<version> -json -config Broken.cfg Spec.tla > broken.out
   node <skill dir>/scripts/statechart.mjs --view spec.view.mjs --trace double=broken.out graph.dot
   ```

   The output is a Mermaid `stateDiagram-v2` with each trace's steps numbered on its arrows
   (`double#3`) and its last state marked, then a numbered step list per trace; `--json` gives the
   same as data for drawing an SVG. A run that hits a violation stops there, so its dump is
   partial; dump the configuration that passes for the whole chart.
3. Aim for 20 arrows or fewer (the script warns): coarsen `state()` first, then hide steps with
   `null`. Keep every trace state, and never merge states that break different properties. List
   hidden steps in the report. The script refuses a view that leaves a chart state unreachable,
   and above 500 model states it draws only the traces.
4. Several traces are several points on one figure: show them on the same chart with
   figure-docs' switching between points, not one chart per trace.

## Turn counterexamples into tests

For each counterexample that is feasible in the code:

1. Map its initial values and ordered steps to production operations and name the violated
   promise.
2. Write the smallest regression test at the existing unit-test boundary that keeps the failure
   mechanism. Use controlled clocks, deferred promises or explicit mocks for interleavings and
   failures, never sleeps or probabilistic races. If a unit test cannot keep the mechanism, use the
   narrowest integration boundary that can, and say why. Write **one test per failure mechanism**,
   not one per trace, and extend an existing test before adding a new one or new helpers.
3. Run it against the target code and confirm it fails on the expected assertion; compile errors and
   broken fixtures do not count. Record the revision and the failure.
4. Optionally keep the trace as a conformance check: log one JSON line per model step where the
   step takes effect in the code (`{action, params?, state}`, model names, only the variables the
   promise is about), then `everystate conform -trace run.jsonl Spec.tla`: 0 the run is a behaviour
   of the spec, 20 it is not (the report names the first unmatched line), 12/13 the spec allows the
   run but it breaks an invariant/action property, 21/22 malformed trace/no verdict (not a pass).
   A pass does not check temporal properties and covers only the recorded runs. On a mismatch decide against the code which side is wrong; fix the
   logging before loosening the check with `-hidden` or `-stutter`.

If no counterexample is found, report the checked scope and limits; do not invent a defect.

A request to model and demonstrate a failure authorizes the model and the reproducing tests, not a
production fix. When a fix is requested, keep the failing test, fix the code (red to green), model
the fix, and confirm that removing it from the model breaks the property again.

## Keep an existing model in sync

A model that no longer describes the code can keep passing; that pass is the dangerous case.
Edit only the model, `.cfg` and README here, never product code unless asked; a reproducing test
for a suspected bug is evidence for the report, committed only with a requested fix.

1. Run each check as it is and record the result.
2. Diff the covered files from the sync commit (if none is recorded, use the last commit that changed
   the verification files and say so), including code that moved or was renamed and new
   code that writes the guarded state. Classify each change: no effect on what the model describes;
   the model no longer describes the code (an atomic step split, a branch or path added); the
   promise changed on purpose (cite the evidence: doc comment, test, commit message); or the
   promise may be broken.
3. Update the model from the code before rerunning, not from what makes it pass. Change a property
   only for a promise that changed on purpose, and keep bounds unless the change makes them wrong.
4. Rerun. On a pass, break the new code's guard in the model and confirm it is caught. On a failure,
   replay the counterexample against the code: drift in the model, or a bug (name the commit that
   introduced it).
5. Move the sync commit only for checks confirmed against the new commit. Commit verification
   updates separately from any product fix.

## Report

The promise and the harm in one plain sentence each; what was checked, at which bounds and
assumptions, and what the model leaves out; each counterexample as steps in the code's words with
its regression test and observed failure; for a resync, each check's outcome (in sync, updated,
bug, blocked) and which failures were model drift versus code bugs. Link the model, tests and
commands so another engineer can rerun them.
