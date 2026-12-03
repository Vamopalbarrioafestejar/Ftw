# FateWare v1.2.2 — Offline Test Report

Date: 2026-12-03 (UTC)
Harness: `test_v122.lua` (assembled by `build_test_v122.py`, run under Lua 5.5
via lupa; `run_v122_tests.sh` reproduces the whole run). Result: **33/33 PASS,
0 failures.**

## How this report differs from the v1.2.1 one

The v1.2.1 harness hand-transcribed the logic under test. For the FFlag suite
that transcription silently mirrored the production `ClearFlags` bug —
the test asserted the broken `return true` behavior — and the report claimed
the harness ran "the exact patched code extracted from the production
script", which was false for that suite. The 28/28 result verified the mock,
not the shipped code.

v1.2.2 enforces a different rule: **no hand-maintained copies.**
`build_test_v122.py` reads the shipped source file, cuts out the production
function text between fixed anchors, and splices it into the test template
at run time:

| Suite | Text executed | Extraction anchors |
| --- | --- | --- |
| [A] fingerprint fallback | the `else`-branch of `loadFatality` (no-crypto path) | `local n = #src` … final `fail("bytesum")` check |
| [B] FFlag journal | `local FFlagHandler = {}` … `local FFlagPresets` (readJournal, writeJournal, captureOriginal, readSettingFlag, SetFFlag, GetFFlag, BulkSet, RestoreFlags, ClearFlags, GetStats) plus the Clear All button's exact callback body | fixed string anchors |
| [C] NPC ESP pool | the pool IIFE: `getgenv().CFG = {` … the pool's `Library:OnUnload` (NPC names, `isNpcModel`, `acquire`/`release`/`releaseAll`, `scanTargets`, `drawTarget`, `SLOT_CLASS`, unload) | fixed string anchors |
| [D] Custom FOV | the whole FOV feature body inside its `task.spawn` (savedFov, `restoreFov`, `onFovStepped`, toggle + slider callbacks, unload wiring); the harness drives the captured callbacks | fixed string anchors |

The harness defines only the environment the production text expects
(executor API mocks: `Drawing`, `getgenv`, Instance-shaped models,
`setfflag`/`getfflag`/`settings().FFlags`, a file system, `Vector3` with
metamethods). If the shipped source changes, the harness tests the new text
— it cannot drift. If an anchor disappears, or a splice marker appears more
than once, assembly fails loudly.

## Negative control (why 33/33 means something this time)

The two v1.2.1 FFlag bugs were reintroduced into a copy of the source and the
harness was rebuilt against it:

| Reintroduced bug | Checks that failed |
| --- | --- |
| `ClearFlags` returns `true` and wipes the journal | B2 (button body errors on boolean concat), B2b (no toast), B3 (failure not reported), B3b (journal entry lost) |
| `captureOriginal` pcall swallows the settings fallback value | B5 (settings-only original not captured) |

Everything else stayed green, and the same control on the fixed source is
green across the board — so the checks genuinely discriminate.

## Bugs found by this pass (fixed in v1.2.2, shipped)

1. **Clear All button was broken in production.** `ClearFlags` returned a
   bare `true` while the UI callback does `restored .. " flag(s)…"` —
   boolean concatenation, so the toast errored and never appeared, and
   `#failed` on nil would have been next. Now returns
   `(restoredCount, failedList)` via `RestoreFlags`.
2. **Clear All could permanently drop failed restorations.** The old
   `writeJournal({})` wiped journal entries whose flags failed to restore,
   making them unrestorable. Failed and unknown-original entries are now
   preserved (B3/B3b/B4).
3. **`captureOriginal` settings fallback never returned a value.** The
   `return` inside `pcall(function() … end)` only left the callback. The
   fallback now captures and returns the pcall result (B5).
4. **Custom FOV reset to a hardcoded 70**, overwriting the camera's real
   pre-enable value. Now snapshots the FOV on first enable and restores it
   on disable/unload (D1–D3).

## Results by suite

### [A] Dependency fingerprint fallback (no crypto) — 6/6

| # | Test | Result |
| --- | --- | --- |
| A1 | Pinned source passes all fingerprint checks (real pinned Fatality source: 218,276 bytes, sha256 `ccb70d…`, 6771 lines, bytesum 17,131,550) | PASS |
| A2 | Same-size mid-file byte flip rejected | PASS |
| A3 | Size change rejected | PASS |
| A4 | Head (first 64 bytes) tamper rejected | PASS |
| A5 | Tail (last 64 bytes) tamper rejected | PASS |
| A6 | Canary-region tamper rejected | PASS |

### [B] FFlag journal — 14/14

| # | Test | Result |
| --- | --- | --- |
| B1a | SetFFlag applies the value live | PASS |
| B1b | Journal captured the original (60) | PASS |
| B1c | RestoreFlags restores the original live value | PASS |
| B1d | Journal cleared after full restore | PASS |
| B2 | The production Clear All button body runs without error (return contract) | PASS |
| B2b | Notification text reports "1 flag(s) restored", no failures | PASS |
| B2c | Journal empty after successful Clear All | PASS |
| B3 | All restore paths broken → ClearFlags reports the failure, keeps the entry | PASS |
| B3b | Failed entry preserved verbatim in the journal (original + current) | PASS |
| B3c | Live value untouched by the failed restore (still injected) | PASS |
| B4 | Unknown original (v1.1 flat journal) reported as "original unknown", entry kept | PASS |
| B4b | Unknown-original entry preserved | PASS |
| B5 | captureOriginal finds a settings()-only value (the v1.2.1 fallback bug) | PASS |
| B6 | Repeated SetFFlag keeps the FIRST original | PASS |

### [C] NPC ESP Drawing pool — 9/9

| # | Test | Result |
| --- | --- | --- |
| C1 | 100 frames create objects exactly once (no churn; 25 drawings for 5 NPCs) | PASS |
| C1b | 25 drawings visible with 5 NPCs on screen | PASS |
| C2 | Off-screen targets release immediately (no stale drawings) | PASS |
| C3 | Back on screen reuses the pool (zero new `Drawing.new`) | PASS |
| C4 | Dead NPC excluded and released | PASS |
| C5 | Despawned NPC released | PASS |
| C6 | Toggle off hides everything | PASS |
| C8 | Toggle churn: no object leak | PASS |
| C7 | Unload: nothing visible, every object `Remove()`d, pool empty | PASS |

### [D] Custom FOV — 4/4

| # | Test | Result |
| --- | --- | --- |
| D1 | Enable applies the custom FOV (90) | PASS |
| D2 | Disable restores the user's actual FOV (84, not 70) | PASS |
| D2b | Slider applies live while enabled | PASS |
| D3 | Unload restores the original FOV (84, not 70) | PASS |

## What this still does not cover

The full script has never been executed inside Roblox. The harness proves
the FFlag, pool, FOV and fingerprint logic against mocks; it does not prove
the game's instances match the assumptions (`workspace.Game.Players`,
remotes, Rig attributes), the Fatality UI loads in a real executor, or that
every other feature's in-game behavior is correct. Test each feature
individually in the target game before trusting a session to it.

## Reproducing

```bash
./run_v122_tests.sh
```

Downloads the pinned Fatality source if missing (integrity-verified by the
A-suite itself), rebuilds `test_v122.lua` from the shipped source via
`build_test_v122.py`, and runs all 33 checks. Requires `python3` with
`lupa` (`pip install lupa`).
