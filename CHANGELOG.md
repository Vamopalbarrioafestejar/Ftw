# Changelog

All notable changes to the FateWare script. The format follows a simplified
Keep-a-Changelog layout; versions match the `META.Version` constant in the
script header and the "version : x.y" footer of the menu window.

## [1.2.2] — 2026-12-03 — "FFlag reliability + test-fidelity release"

Fixes the FFlag bugs the v1.2.1 review caught, and rebuilds the offline
harness so it can no longer pass while production code is broken. No new
features.

### Fixed

- **`ClearFlags` return contract.** The UI's Clear All callback does
  `local restored, failed = FFlagHandler:ClearFlags()` and concatenates
  both. v1.2/v1.2.1 returned only `true`, so the button errored (boolean
  concatenation) and the toast never fired. `ClearFlags` now simply
  returns what `RestoreFlags` returns: `(restoredCount, failedList)`.
- **`ClearFlags` no longer wipes failed restorations.** The old version
  called `writeJournal({})` unconditionally, permanently dropping journal
  entries whose flags failed to restore (they could never be re-applied).
  RestoreFlags already rewrites the journal with only the failed entries
  kept; `ClearFlags` now delegates to it and inherits that behavior.
- **`captureOriginal` settings fallback.** The `settings().FFlags`
  lookup ran inside `pcall(function() ... return tostring(...) end)` —
  the `return` only left the callback, so the value was always discarded
  and the function returned `nil`. The fallback now captures the pcall
  result and returns it.
- **Custom FOV restores the real original.** Disable/unload previously
  reset the camera to a hardcoded `70`, overwriting whatever the user had
  before enabling. The feature now snapshots the camera FOV on first
  enable and restores that value on disable and unload.

### Changed — test fidelity (the important one)

- **The harness no longer keeps hand-maintained copies of the code under
  test.** The v1.2.1 harness transcribed the FFlag and pool logic by
  hand — which is exactly how it reproduced the production `ClearFlags`
  bug in the test and still reported 28/28. `build_test_v122.py` now
  extracts the production function text **verbatim from the shipped source
  at run time** and splices it into the test template, so the harness
  executes what ships or fails loudly. The fingerprint suite was ported
  over too, so `test_v121.lua` is retired and not needed to run v1.2.2
  tests.
- **New tests for the reviewer's scenarios**: the actual Clear All
  button body (return contract, notification text), failed-restoration
  journal preservation (all restore paths broken → entry kept verbatim,
  live value untouched), the `captureOriginal` settings-only fallback,
  and Custom FOV original-value restore (84 ≠ 70 case).
- **Negative control**: reintroducing the two old bugs into a copy of the
  source makes exactly the matching checks fail (B2/B2b/B3/B3b/B5 → 5
  failures, all others still pass). The harness detects the bugs it
  claims to detect.
- **Marker-collision guard**: each splice marker is asserted to appear
  exactly once before the production text is inserted (a marker string
  accidentally repeated in a comment would previously splice the block
  into both sites silently; caught during release staging, never
  shipped).
- The v1.2.1 "28 checks" claim was overstated for the FFlag suite (the
  mock was not the production code); see the note on 1.2.1 below. The
  v1.2.2 suite is 33 checks under the fidelity rule above (A: 6, B: 14,
  C: 9, D: 4).

### Verified

33/33 offline checks green on the shipped source; negative control red
on the buggy source. In-game execution of the full script remains
untested (see README Limitations).

## [1.2.1] — 2026-12-03 — "bug-fix release"

A focused bug-fix pass on the review findings against v1.2, plus an offline
mock harness that executes the patched logic (28 checks, all passing).
No new features.

> Note (added in 1.2.2): the 1.2.1 FFlag suite tested a hand-maintained
> copy of the journal logic, which silently mirrored the production
> `ClearFlags`/`captureOriginal` bugs; its FFlag results should not be
> counted as verification of the shipped code. The ESP/pool suites were
> unaffected by this caveat.

### Fixed

- **Entity/item ESP colors update live.** Existing `NextbotESP` /
  `ItemESP` Highlights now receive `FillColor` on every 0.5 s scan pass,
  so color-picker changes recolor objects already on screen instead of
  only affecting newly created ones.
- **NPC ESP stale drawings eliminated.** A target that went off-screen or
  died kept its box/text/health/tracer drawings visible at the last known
  position. `drawTarget` now returns `false` for dead/off-screen targets
  and the frame loop releases that model's slots immediately.
- **Drawing pool bin-key mismatch (churn bug).** `release()` binned
  objects under slot names (`box`, `hpBg`, `tracer`…) while `acquire()`
  only ever popped from class bins (`rect`, `text`, `line`). Released
  objects could never be re-acquired, silently reintroducing
  `Drawing.new` churn whenever a slot toggled off and on or a target
  left and re-entered the screen. A `SLOT_CLASS` map now translates slot
  keys to class bins on release.
- **Backtrack unload leak.** The backtrack poll loop (0.2 s), its
  `RenderStepped` connection, and the chams clone had no unload path; an
  enabled Backtrack kept running after unload. It now stops via
  `Library:OnUnload` (toggle reset, network lag reset, clone destroyed,
  connection disconnected).
- **Custom FOV unload leak.** The `fovConnection` render loop and the
  modified camera FOV are now reset on unload.

### Changed

- **No-crypto dependency fallback strengthened.** Without
  `crypto.sha256` the pinned Fatality source was checked only for length
  (218,276 bytes), which misses same-size tampering. The fallback now
  also verifies the first/last 64 bytes, a mid-body canary
  (`function Fatality.new(Window: Window)` at offset 139509), the line
  count (6771), and a byte sum (17,131,550). Still weaker than sha256 —
  a dedicated attacker can forge all of these; disclosed in README.
- The pinned-constant line count was corrected (6771, not 6770 — the
  source's trailing newline was previously miscounted).

### Verified (offline harness, 28 checks)

- **FFlags Clear/Restore**: successful restore (original re-applied live,
  journal cleared), restore failure with `setfflag` broken (falls back to
  `settings().FFlags`), total failure across all paths (entry kept for
  manual restore), unknown originals from a v1.1 flat journal (reported,
  kept, never silently wiped), `ClearFlags` restores-then-wipes, and
  repeated `SetFFlag` keeps the FIRST original.
- **NPC ESP pool**: 100-frame churn with 5 NPCs creates each drawing
  exactly once; off-screen releases immediately (nothing visible, no
  active entries); back on screen reuses pooled objects with zero new
  `Drawing.new`; dead NPCs excluded and released; despawned NPCs
  released; toggle-off hides everything; 10× toggle churn leaks nothing;
  unload removes every object and empties the pool.
- **Fingerprints**: pristine source passes; same-size single-byte flip,
  size change, head tamper, tail tamper, and canary-region tamper are all
  rejected.

## [1.2] — 2026-12-02 — "optimization & stability release"

A dedicated optimization/stability pass per the review of the v1.1 source.
No new gameplay features were added except the NPC ESP control panel that
unlocked an already-present (but unreachable) renderer.

### Performance

- **NPC ESP rewritten with a Drawing object pool.** The old implementation
  called `drawing:Remove()` on every drawing and recreated them all every
  frame inside `RenderStepped`. The pool creates each Rectangle / Text /
  Line once, reuses them every frame, and only grows on demand; the
  workspace scan runs on a 0.5 s cadence instead of every frame. The
  block is also registered for unload cleanup (pool drained and objects
  removed).
- **Entity/item ESP scan throttled.** The Nextbots/Tickets Highlight scan
  iterated all workspace descendants every frame; it now runs at most
  every 0.5 s and its connection is tracked for unload (with a full
  Highlight sweep on unload).

### Correctness

- **FFlag original-value journal.** `SetFFlag` now captures the
  pre-modification value of each flag. `Clear All Flags` first restores
  every original (and reports the restored count), and a new `Restore
  Originals (keep journal)` button restores without wiping. The journal
  format changed from flat `"flag": "value"` to
  `{"flag": {"original": ..., "current": ...}}`; old v1.1 journals are
  read but their originals are unknown (reported as such).
- **Dependency integrity enforced.** A Fatality UI source (fetched *or*
  cached) whose sha256 does not match the pinned digest now aborts
  execution with a clear error instead of warning and running anyway;
  without `crypto.sha256` a size check (218276 bytes) applies.
- **EnhancedBhop key-up delay restored via `task.delay`.** v1.1 removed
  the `task.wait(0.05)` between key-down/key-up entirely (a yield inside
  a Heartbeat handler). The up/down separation is back as a cancellable
  delayed call, with no yield in the handler.
- **Keybind dispatcher: keyboard branch now respects `gameProcessed`.**
  Keybinds no longer fire while the game or UI consumed the key (chat,
  textboxes). The mouse branch already had this guard.
- **Tab-key spoofer regression reverted.** The v1.1 `gameProcessed` guard
  on the Tab handler actually broke the spoofer (Roblox core always marks
  Tab as gameProcessed for the leaderboard); the guard was removed and
  the intent documented in a comment.

### Stability / cleanup

- **Dead legacy code removed.** `f`, `bb`, `annoydown`,
  `makeNotification`, `Simple_Create`, `ClearESP`, `nowaterdmg` were
  never called from any UI or script path — deleted. The dead
  `getgenv()` toggles they served (`respawning`, `flly`, `cframespeed`,
  `cfspeed`, `autobuy`, `breakbots`, `annoydowned`, `tspam`, `downesp`,
  `tf`) were removed with them; `botesp` is kept and now driven by the
  new NPC ESP panel.
- **NPC ESP gained its missing UI panel** (Visuals tab): toggle, per-row
  name/distance/health/tracer switches, text and tracer colors. The
  feature was previously unreachable (the flag was initialized false
  and never settable).
- **Unload audit.** Every `RenderStepped` / `Heartbeat` / `InputBegan` /
  `InputEnded` / poll loop now has an explicit unload path: the Tab
  spoofer, W/C/Space combo tracker (+ its JumpRequest), the Infinite
  Slide heartbeat, and the AutoItem / AfkFarm / InstantRevive polling
  loops (gated by a `ScriptDead` flag set on unload) were the stragglers.
- **Keybind mode enums unified.** The wrapper API modes
  (Hold/Toggle/Always/Press) and core UI modes (On Hotkey/Toggle/Always
  On) now share two `Library.KEYMODE_TO_CORE` / `KEYMODE_FROM_CORE`
  maps instead of three hand-written copies.
- **`Tabs` is now a `local`** (namespace pollution).
- **LagSwitch ghost visualizer is opt-in** (`chamsTransparency = 1.0` —
  fully invisible by default; lower it to see the "lag ghost" clone),
  and the clone path is documented in README limitations.
- **Dead "Addons" tab metadata removed** from the title/icon tables
  (the tab itself was never created).

## [1.1] — 2026-12-01 — "cleanup release"

The reliability / presentation / trust pass applied to the leaked v1.0
build. Every change below is a code-level patch; no feature was added or
removed.

### Reliability

- **Spoofer.setStats truncation fixed.** The GUI walk that fetches the
  `Menu/Views/Default/Bottom/Left` panel no longer early-returns the whole
  function when an intermediate node is missing; each stat (Tokens /
  Points / Survivals) is now applied independently, the walk is wrapped in
  pcall with a visible warning, and the Tab leaderboard is always updated
  afterwards.
- **LagSwitch (Fake Ping) now sets the right property.** Previously it called
  the non-existent `settings():GetService("NetworkSettings")`; it now sets
  `settings().Network.IncomingReplicationLag` (via `sethiddenproperty` when
  available) and the swallowing `pcall` was replaced with a check that
  `warn()`s the real error.
- **BetterRotation.start() sets `enabled = true`.** Before this, the
  rotation loop connected but its handler immediately returned because the
  flag was still false.
- **EnhancedBhop connection leak fixed.** `setupDefault` now stores its
  `InputEnded` connection and disconnects it on re-setup and on
  `disable()`; the previous code leaked one InputEnded connection per
  setup and left `isHoldingSpace` stale. The Heartbeat variant of the
  input-imitation loop no longer yields (`task.wait(0.05)` removed) — a
  wait inside a Heartbeat handler silently coalesced frames.
- **Keybind guards.** All raw `InputBegan` keyboard binds that lacked a
  `gameProcessed` guard now return early when the input was consumed by
  the game or UI (Tab leaderboard spoofer, keys combo tracker).
- **AutoStrafe Z double-toggle removed.** The tail `InputBegan` handler
  toggled `AutoStrafeToggle` a second time after the `AutoStrafeKeyPicker`
  (SyncToggleState) had already toggled it — net effect: pressing Z did
  nothing. The duplicate handler was deleted.
- **Unload now stops the movement modules.** `Library:OnUnload` was
  registered for `AutoStrafe.stop()`, `LagSwitch.setLag(false)`,
  `EnhancedBhop.disable()`, `SlideBounce.disable()`, `BetterRotation.stop()`,
  resets the bhop hold flags, and disconnects every `SafeConnect`-tracked
  connection (the `RunningConnections` list was previously only cleaned by
  the Terminate button, not by Unload).
- **Leaked globals localized.** `autoJumpEnabled`, `bhopHoldFeature`,
  `bhopHoldActive` (and the rest of the movement-tuning block) are now
  `local`; they previously leaked into `_G` where any other script could
  corrupt them.
- **Watermark heartbeat.** A single Heartbeat connection now refreshes FPS /
  ping text at 1 Hz (previously a RenderStepped loop that also depended on a
  `fps > 0` seed value and could show a blank watermark); its `WatermarkEnabled`
  init now matches the "Show Watermark" toggle default (`true`), and it is
  disconnected on Unload.
- **FFlag storage path fixed.** The placeholder `getgenv().FFlagStoragePath
  = "path/to/storage"` — which made every read/write of the flag journal
  fail — is now `FateWareConfigs/fflags.json`, with the folder created on
  demand.

### Presentation

- Removed the startup junk output (`print("FateWare Loading")`,
  `print("WSP")`, `print("MY")`, and a racial slur) — replaced by a
  documented file header.
- Removed leftover internal codenames: `SW` / `SpermaConfigs` /
  `Millionware` config folders and labels, `__SW_UI` /
  `__MILLIONWARE_SLATE` env keys, `Sperma*` workspace/Lighting instance
  names, and the `LoosLine` notify title. All now use the FateWare name
  consistently. Old configs are not migrated (see README limitations).
- Version metadata: a `META` table (Version / Branch / BuildDate) now
  drives the window footer, the about popup (previously "creators:
  DureXXX"), and the load notification (previously "GET GOOD GET
  FATEWARE").

### Trust

- **Fatality UI dependency pinned** to commit
  `a61bbedbdf741bdd1cf38e6018bce1c27e10bdc6` (URL previously pointed at
  `main`, which can change at any time). When the executor provides
  `crypto.sha256`, the fetched source is verified against
  `ccb70dbc40ec5b2bb86c3b3097a58ea0bc804405effcd6a4f39d8c2c957a715a`
  and a mismatch produces a loud warning.
- Dependency, license, executor requirements and limitations documented in
  README.md; a CHANGELOG.md (this file) ships alongside the script.

## [1.0] — 2025 — initial leaked build

Original internal build as found in the wild: menu (Fatality UI wrapper),
Movement Physics, Anti-Aim, Legacy Tools, Hitbox Creator, Visuals, Effects,
Lighting, Post Effects, FFlags Injector, Misc, Emotes, Nametags, System
Settings tabs; keybind HUD; watermark; config save/load.

Notable pre-existing defects fixed in 1.1 are listed above.
