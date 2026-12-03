# FateWare v1.2.1 — Offline Test Report

Date: 2026-12-03
Harness: `scripts/test_v121.lua` (Lua 5.5 via lupa), run against the exact
logic extracted from `FateWare v1.2.1.lua`. Result: **28/28 PASS, 0 failures.**

## What the harness is (and is not)

The harness mocks the Roblox executor API (`Drawing`, `getgenv`,
`workspace`/camera/Instance-shaped models, `Highlight`-style objects,
`setfflag`/`getfflag`, `settings().FFlags`, a file system) and then runs
the *actual* patched code bodies from the script — the dependency
fingerprint checks, the FFlag journal (`SetFFlag` / `RestoreFlags` /
`ClearFlags`), and the NPC ESP pool (`acquire` / `release` / `scanTargets`
/ `drawTarget` / the frame loop / unload). It is not an in-game run: it
proves the logic of these paths, not that the game's instances behave as
assumed.

## Bugs the harness found in v1.2 (fixed in v1.2.1)

1. **Pool bin-key mismatch (real churn bug).** `release()` was called with
   slot keys (`box`, `hpBg`, `tracer`…) but `acquire()` pops from class
   bins (`rect`, `text`, `line`). Objects released into `pool.box` could
   never be re-acquired — silently reintroducing `Drawing.new` churn
   whenever a slot toggled off/on or a target left and re-entered the
   screen. Symptom in the harness: pool held 25 objects but the
   per-class bins counted 0 rects; a "back on screen" frame created 20
   new drawings instead of 0. Fixed with the `SLOT_CLASS` map.
2. **Line-count constant off by one.** The pinned line count was computed
   as 6770 in Python but the Lua formula (`gsub("\n")+1`) yields 6771
   (the source ends with a newline). The pristine source failed its own
   fingerprint check. Corrected to 6771.

## Results by suite

### [A] Dependency fingerprint fallback (no crypto) — 6/6

| # | Test | Result |
| --- | --- | --- |
| A1 | Pinned source passes all fingerprint checks | PASS |
| A2 | Same-size single-byte flip is rejected | PASS |
| A3 | Size change is rejected | PASS |
| A4 | Head (comment area) tamper is rejected | PASS |
| A5 | Tail tamper is rejected | PASS |
| A6 | Canary-region tamper is rejected | PASS |

### [B] FFlag journal: Clear / Restore — 14/14

| # | Test | Result |
| --- | --- | --- |
| B1a | `SetFFlag` succeeds and applies live | PASS |
| B1b | Journal captures the original value | PASS |
| B1c | `RestoreFlags` re-applies the original live | PASS |
| B1d | Journal cleared after a full restore | PASS |
| B2 | `setfflag` broken: restore still works via `settings().FFlags` fallback | PASS |
| B2b | Journal cleared after fallback restore | PASS |
| B2c | All restore paths broken: entry kept for manual restore | PASS |
| B2c-b | Kept entry preserved verbatim | PASS |
| B3 | v1.1 flat journal (no originals): reported "original unknown", kept | PASS |
| B3b | Unknown-original entry preserved | PASS |
| B4 | `ClearFlags` restores originals, then wipes the journal | PASS |
| B5 | Repeated `SetFFlag` on the same flag keeps the FIRST original | PASS |

### [C] NPC ESP Drawing pool — 9/9

| # | Test | Result |
| --- | --- | --- |
| C1 | 100 frames, 5 NPCs: each drawing created exactly once (no churn) | PASS |
| C1b | All 25 drawings visible while 5 NPCs on screen | PASS |
| C2 | Off-screen: slots released immediately, nothing stale visible, no active entries | PASS |
| C3 | Back on screen: pooled objects reused, zero new `Drawing.new` | PASS |
| C4 | Dead NPC (health 0): excluded and released | PASS |
| C5 | Despawned NPC (removed from workspace): released | PASS |
| C6 | Toggle off: everything hidden | PASS |
| C8 | 10× toggle churn: no object leak | PASS |
| C7 | Unload: nothing visible, every object `Remove()`d, pool and active empty | PASS |

## Unload audit (v1.2.1)

36 connection sites (`RenderStepped` / `Heartbeat` / `Stepped` /
`InputBegan` / `InputEnded` / `JumpRequest`) — every one is either stored
in a tracked variable disconnected on unload, registered through
`Library:OnUnload`, held in `ui.Connections` (destroyed with the UI), or
self-disconnecting. Poll loops: 3 gated by `ScriptDead` (set on unload),
LagSwitch/backtrack loops exit when their feature is disabled on unload,
and the loader loop is bounded (10 s). Two v1.2 gaps found and fixed in
this pass: Backtrack (loop + connection + chams clone) and Custom FOV
(connection + FOV reset).

## Remaining caveats (unchanged from v1.2, see README)

- The no-crypto fingerprint fallback is best-effort; the sha256 path is
  the real guarantee.
- Game-update fragility for hardcoded Evade remotes/instances.
- No in-game execution of the full script — feature-by-feature testing in
  the target game is still required.
