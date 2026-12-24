# Handover (12/24): GPT carries the whole job until the lead returns

The lead is paused to save quota. The six parallel workstreams the lead was running were stopped mid-way; their
trees are merged into this worktree (branch `wip/gpt`). From now on you own every file in this tree and every
open item below. Work through them by priority, verify in the cloud simulator, keep `gpt/STATUS.md` current.

## Goal (unchanged)

The next device build must work in normal daily use at the first try on iOS 16.6.1 (app built for iOS 18).
The owner is tired of crash-fix-retest rounds, so whole failure classes are closed and proven in CI before any
device build. Device evidence so far: the device already holds a logged-in session, so the app goes health check
(about 6 s black screen) -> main chat UI -> crash. Last crash: `-[UITraitCollection imageDynamicRange]`
unrecognized selector in the conversation view controller's `viewDidLoad` (now back-filled). The simulator has
only ever shown the logged-out welcome page: the logged-in UI has never run in CI. That gap is the main risk.

## Hard rules

1. This tree is pushed to a PUBLIC repository by the relay. Never place in it: the app binary, an IPA, patched
   binaries, Apple framework binaries, credentials, tokens, personal data, device identifiers, model names.
2. Never attempt a real login. Never send fabricated tokens, cookies or attestation to real servers. Reaching
   the logged-in UI in the simulator is allowed only through local means inside the simulator process (canned
   responses served by an in-process URL protocol, pre-seeded local state), simulator-only.
3. Simulator-only diagnostics, automation and stubs must be inert on a device: guard with
   `getenv("SIMULATOR_DEVICE_NAME")` or `#if targetEnvironment(simulator)`.
4. The 37 protocol-requirement / associated-type descriptors stay NULL (the Swift runtime skips them).
5. Do not build a device IPA and do not touch anything outside this worktree. No private git directory.
6. No network from your sandbox: CI goes through the relay below.

## CI relay (commit + push + run + download, done for you)

Write a request file `.ci/requests/<name>.json` (write it under another extension, then rename to `.json`).
`<name>` is yours to choose, unique, e.g. `012_sim_scroll`. Poll `.ci/results/<name>/status.json`
(`state`: committing | running | completed | error; `run_id`, `conclusion`, `error`). When completed, the run's
artifacts are in `.ci/results/<name>/<artifact>/...`, plus `jobs.txt`, and on failure `errors.txt`
(lines containing "error") and `failed_log_tail.txt`. `.ci/` is not committed.

```json
{"workflow": "build.yml", "note": "what this commit is"}
{"workflow": "sim.yml", "note": "...", "inputs": {"tag": "scroll", "wait": "60", "dump_at": "50",
  "taps": "Log in or sign up@20,Skip@40", "extra": "CC_SELFTEST=scroll,async CC_OBSTEST=01"}}
{"push_only": true, "note": "save progress"}
{"fetch_run": 51546295303}
```

Every request first commits the whole worktree (message `GPT: <note>`) and pushes it; the relay refuses the
commit when a staged file is binary (Mach-O, archive, zip) or larger than 8 MB. Any workflow file under
`.github/workflows` can be named; all inputs are strings; check each workflow's `inputs` before use.
`build.yml` takes about 2 minutes, `sim.yml` 12 to 17. At most 4 runs at a time (others wait). Give parallel
`sim.yml` requests different `tag` values (same tag = same concurrency group). Read `tools/sim_run.sh` and
`.github/workflows/sim.yml` for what the simulator run collects (stderr.txt, log.txt, screenshots,
crash_summary.txt, `tmp/cc_out/*`, `Documents/GPTCompat16*.log`). Keep single shell commands short (under a
minute) and poll rather than block. While a run is in flight, work on something else.

Already requested for you by the lead (results will appear without any action):
- `000_build`: build of this merged tree as handed over. Several parts were never compiled (see below).
- `000_fetch_gptci4`: simulator run of your round-1 final snapshot alone (run 51546295303).

## What is in this tree and what is unfinished

Full task texts of the six stopped workstreams (goals, file lists, acceptance): `.ci/handoff/workstreams_script.js`
(each `agent(...)` prompt; where they say "push" or "gh", use the relay; where they say "your worktree", it is
this tree). Their last notes: `.ci/handoff/claude_agents_notes.md`. Your own unfinished round-2 brief:
`.ci/handoff/round2_brief.md` (its "lead owns, do not edit" limits are lifted).

| line | state at handover |
|---|---|
| route (why only the welcome page; health check time; get to the logged-in UI in the simulator; iOS 18 reference run) | 1 commit: thrown-error / URL-task / state-timeline diagnostics, scripted UI automation, `ref.yml`. No conclusion yet. |
| objc (every ObjC selector and class the app can use that iOS 16 lacks) | 4 commits: SDK scanner, runtime inventory, iOS 18 vs 16.4 diff, candidate table generator, `apiscan.yml`, `docs/objc_gap.md` tooling. The back-fill itself (selectors in `shim/ObjC17.m`, the 10 strongly referenced classes AVCaptureEventInteraction, MXSignpostRecord, UIStandardTextCursorView, UITab, UITextItemMenuConfiguration, UITextSelectionDisplayInteraction, UIUpdateActionPhase, UIUpdateLink, UIViewControllerTransition, UIZoomTransitionOptions) is not done. |
| survey | `shim/Survey.m` (74 KB) saved as-is, never compiled, not wired into the build or a workflow. |
| safety (last-resort net: unknown selector / missing symbol / uncaught exception is logged to `Documents/GPTCompat16.log` and survived where that is safe) | `shim/SafetyNet.h`, `SafetyNet.m`, `SafetyNetAsm.s` saved as-is, never compiled, not wired. |
| glyph (SF Symbols that iOS 16 lacks must not render blank: fallback mapping) | not started (`shim/Glyph16.m`) |
| crawl (simulator crawler that walks every reachable screen and records traps, missing symbols, unknown selectors, blank screens) | not started (`shim/Crawler.m`, `tools/crawl_report.py`) |
| your round 2 (scroll / async / witness / tabs fixes + self-tests) | interrupted early; partial `shim/Scroll.swift` change is in the tree |
| Observation bridge (lead) | see next section |

## Observation bridge: results and what remains (`vendor/Observation/obs_support.c`, `shim/ObsDyn.swift`, `shim/SwiftUIScene.swift`, `shim/SwiftUIObs.swift`)

Done and verified in the simulator (iOS 16.4):
- `body` runs inside `Graph.withoutUpdate`; untagging the thread's update pointer (`AGGraphClearUpdate` /
  `AGGraphSetUpdate`) gives the body's own attribute. Welcome page: whole-tree rebuilds 7 -> 0, same screens.
- Self-test `CC_OBSTEST=01` (result: `.ci/handoff/obstest_result_run51546258204.txt`; each line is
  `mode <step>: view+<body runs since last step>[values the body saw]`):
  - mode 0, bare `AGGraphInvalidateValue`: a StaticBody re-runs; a DynamicBody (view with `@State`,
    `@Environment`, ...) does NOT re-run. So invalidation alone leaves most real views stale.
  - mode 1, "indirect container": `_container` (first field, offset 0) of the DynamicBody rule is pointed at a
    mutable indirect attribute that is re-targeted between the original and a twin on every change. Result:
    body re-runs every time, `@State` is kept, values passed by the parent still arrive, no crash, and it also
    worked on real app views (RootView, LoginView, modifiers).

Remaining, in order:
1. Make mode 1 the default (`dyn_mode`), keep `CC_OBS_DYN=0` as a switch. Free a `dynrec` when its attribute
   dies (the table is never swept today) and confirm the indirect attributes die with the view's subgraph.
2. The last commit (refresh queue + "pump": invalidations are delivered from a SwiftUI `onChange` action so they
   run under SwiftUI's update lock and outside graph updates; generic `CC_SELFTEST` hook in
   `shim/CompatObjC.m`) has never been compiled. Get it building, then prove with the self-test that refreshes
   still arrive (pump on screen and not on screen), also when the change happens on a background thread and
   during a body evaluation.
3. Extend the self-test to the places a chat app reads observable state outside a plain `body`: `ForEach` and
   `LazyVStack` row closures, `GeometryReader`, `ViewModifier.body`, button label closures, sheet / navigation
   destination content, `List` rows, `TimelineView`, `Canvas`, `.task`/`.onChange` closures, `UIViewRepresentable.updateUIView`.
   For each: which rule type owns the read (the log prints `rule <type> ... (not forced)` for types that are
   neither StaticBody nor DynamicBody), and does the view refresh. Fix every case that stays stale.
4. Reads with no attribute at all still fall back to rebuilding the whole window content
   (`cc_root_rebuild`), which resets all `@State`; a key path is banned for good after 3 rebuilds in 3 s. With
   1-3 in place this path should be rare: measure how often it still fires, and make the ban temporary.
5. `CCLazyState` (`shim/SwiftUIObs.swift`): storage is keyed by the stack address of a view copy, so state can
   reset, leak or be reused by another view. Give it per-view-identity storage and a self-test (two instances,
   re-render, removal and re-insertion).
6. Streaming simulation: a model whose text grows 30 times per second for 20 s inside a `LazyVStack` in a
   `ScrollView`: no whole-tree rebuild, no dropped final update, stays pinned to the bottom, no crash with
   animations running (the render thread).

## Priorities

P0  `000_build` green (fix whatever the merge broke; wire SafetyNet in), welcome page unchanged in `sim.yml`.
P1  Close the ObjC class: finish the objc line (all selectors / classes the binary references and iOS 16.4
    lacks, each back-filled or consciously listed as harmless), then the safety net, proven by self-tests that
    call a few missing selectors and classes and survive with a log line.
P2  Observation bridge items 1-6.
P3  Route: logged-in UI in the simulator by local means; then the crawler over it; fix what it finds; repeat.
    If the logged-in UI cannot be reached within the rules, say exactly why and what the device build still
    risks, and compensate with wider self-tests of the screens' building blocks.
P4  Your round 2 (scroll, async, witness, tabs) and glyph.
P5  Review everything you and the workstreams wrote as an adversary would (ABI, threading, device vs simulator
    differences, anything that can trap), fix, and re-run the full self-test set.

## Reporting

Keep `gpt/STATUS.md` current. First line exactly one of `STATE: WORKING`, `STATE: BLOCKED`, `STATE: DONE`.
Then: per item what was done, which request name proves it (or "not verified"), what is still open; a short
list of decisions and risks for the lead; and whether you judge the tree ready for a device build. Claim only
what a CI result shows. End each turn with a short summary in Chinese.
