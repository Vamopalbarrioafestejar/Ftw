# FateWare — README (v1.2.2 FFlag reliability + test-fidelity release)

This is a cleaned-up release of the FateWare Roblox client script. v1.1 was
the reliability/presentation/trust pass; v1.2 the optimization and stability
pass (object pooling, scan throttling, real FFlag restoration, enforced
dependency integrity, full unload audit); v1.2.1 a focused bug-fix pass
(live ESP recoloring, no stale NPC drawings, a pool churn fix, two unload
leaks, stronger no-crypto fallback); v1.2.2 fixes the FFlag bugs that pass
left behind (Clear All return contract and journal wipe on failed restore,
the captureOriginal settings fallback) and rebuilds the offline harness so
it extracts the production code verbatim instead of testing hand-written
copies. No new gameplay features beyond the NPC ESP panel that unlocked an
already-present renderer.

## What this is

A Luau client-side script (menu + movement/visuals/misc features) for the
Roblox game **Evade** — nextbot survival horror by Hexagon Development
Community (place `987247233`). It is not affiliated with the game's
developers. Using it violates Roblox's Terms of Service and can get your
account banned; it is provided for study of its UI/UX engineering only.

## Supported game version

Built and tested against **Evade (place 987247233)** and its current public
map/round structure: `workspace.Game.Players`, `KillBricks`, player `Rigs`,
`Emote1..6` player attributes, `Downed` attribute, and the
`ReplicatedStorage.Events.Revive.CarryPlayer` / `ChangePlayerMode` /
`Collectibles.Invoke` remotes. If the game renames these (updates regularly
do), the affected features silently no-op — see Limitations.

Two error strings are in Russian ("аура не найдена", "живой риг не
найден"); the original authors' build had them translated. They are kept
as-is in this release to avoid touching working code paths.

## Dependencies (external)

| Dependency | License | How it is loaded | Pin |
| --- | --- | --- | --- |
| Fatality UI (`ImInsane-1337/Fatality-UI`, originally by 4lpaca) | MIT | `game:HttpGet` at runtime, cached to `fatality_lib_src.luau` via `writefile` | commit `a61bbedbdf741bdd1cf38e6018bce1c27e10bdc6`, sha256 `ccb70dbc40ec5b2bb86c3b3097a58ea0bc804405effcd6a4f39d8c2c957a715a` |

- The URL is pinned to the commit SHA (not `main`), so upstream edits cannot
  change what you run.
- **Integrity is enforced (v1.2):** if the executor exposes `crypto.sha256`,
  a fetched *or* cached source whose digest does not match the pin **aborts
  execution** with a clear error. There is no warn-and-continue path.
- **No-crypto fallback (v1.2.1):** without `crypto.sha256` the source must
  still be exactly 218,276 bytes AND match the first/last 64 bytes, a
  mid-body canary (`function Fatality.new(Window: Window)` at offset
  139509), the line count (6771), and a byte sum. This catches same-size
  tampering that the old length-only check missed — but all of these are
  forgeable by a dedicated attacker, so treat the sha256 path as the real
  guarantee and this as best-effort.
- If `HttpGet` fails, it falls back to the cached copy (still
  integrity-checked); if neither exists it asserts with a clear error.
- Everything else in the file (config UI wrapper, watermark, keybind HUD,
  ESP preview image) is embedded — the only other network call in the whole
  script is the optional server-hop lookup (games.roblox.com public API).

## Executor requirements

Required (script will error or assert without them):

- `getgenv` — global environment
- `loadstring` — to compile the Fatality UI source
- `game:HttpGet` — to fetch the dependency (or an existing cache file)
- `cloneref` — shimmed if missing, but present on major executors
- `Drawing` — NPC ESP overlay (panel on the Visuals tab); the script
  creates Rectangle/Text/Line drawings through a pool

Required for specific features (degrade gracefully when absent):

- `writefile` / `readfile` / `isfile` / `isfolder` / `makefolder` / `listfiles`
  — configs (`FateWareConfigs/...`), FFlag journal, Fatality cache. Without
  them, config save/load and FFlag persistence are unavailable.
- `sethiddenproperty` — Fake Ping / Backtrack (`settings().Network.IncomingReplicationLag`).
- `setfflag` / `getfflag` — FFlags Injector tab (falls back to
  `settings().FFlags` and to a JSON file).
- `getcustomasset` — ESP preview image (falls back to a built-in figure).
- `gethui` — GUI parenting (falls back to CoreGui, then PlayerGui).

Executors known to expose all of the above: Script-Ware style / Synapse
lineage executors. On mobile executors without `sethiddenproperty` or
`setfflag`, those features show a visible error since v1.1 instead of
silently swallowing failures.

## File layout the script writes

```
FateWareConfigs/            (created on demand)
├── Config/FateWare/        saved configs (JSON)
├── fflags.json            FFlag journal: {"flag": {"original": ..., "current": ...}}
├── FateWare_autoload.txt  autoload config name
fatality_lib_src.luau      cached Fatality UI source (integrity-checked on load)
```

## Known limitations

1. **Client-side only.** Everything is local visual/physics manipulation.
   Nothing here is server-validated; some features (stats spoofer, level
   spoofer) only change what *you* see on your own screen and reset on
   respawn/rejoin.
2. **Game-update fragility.** The Spoofer, Aura/Emote, Auto-Item, Revive and
   Teleport-to-Downed features hardcode Evade's remote and instance names
   (see Supported game version). They stop working after a rename and will
   not produce an error toast unless wrapped in pcall (many are).
3. **FFlag journal is session-scoped for originals.** Injected flags and
   their pre-modification values are journaled to `fflags.json`; Clear All
   and Restore Originals revert what the *current* journal records. A
   journal written by v1.1 (flat values) has no recorded originals — those
   entries are reported as "original unknown" and kept rather than wiped.
   Flags applied in a previous session are not re-applied on load;
   re-injection is manual (presets are one click).
4. **Watermark FPS is a 1 Hz average** measured on Heartbeat; the ping read
   (`Stats.Network.ServerStatsItem["Data Ping"]`) is best-effort and may read
   0 offline.
5. **Configs from the old build are not migrated.** The v1.0 build used
   `SpermaConfigs/SW/...`; v1.1+ writes to `FateWareConfigs/FateWare/...`.
   Old `[old]` (millionware) entries remain read-only if the folder exists.
6. **The ESP preview image** is a base64 PNG embedded in the script
   (verified by CRC at write time). It is only used by the ESP preview
   panel, not by the in-world ESP.
7. **Keybinds are per-session** unless saved into a config; the menu toggle
   defaults to Right Ctrl and is excluded from config saves by design.
8. **NPC ESP and entity ESP are throttled scans** (0.5 s cadence) — a
   nextbot that spawns and dies inside the throttle window may briefly not
   be highlighted, and drawings update only while on-screen.
9. **LagSwitch "ghost" clone is invisible by default**
   (`chamsTransparency = 1.0`). The clone still exists while Fake Ping is
   enabled (it anchors and mirrors your character); lower the transparency
   or toggle the feature off to remove it.
10. **Offline harness, not in-game verification.** The FFlag journal,
    NPC ESP pool, Custom FOV, and dependency-fingerprint logic are executed
    in a mocked offline harness — 33 checks for v1.2.2 (see TEST_REPORT.md;
    the harness files live next to this README: `test_v122.lua`,
    `build_test_v122.py`, `run_v122_tests.sh`).
    Since v1.2.2 the harness extracts the production function text verbatim
    from the shipped source at run time (no hand-maintained copies), and a
    negative control reintroducing the v1.2.1 bugs makes exactly the
    matching checks fail. The v1.2.1 report's "28 checks" was overstated
    for the FFlag suite (its mock mirrored the production bug); see
    CHANGELOG. The full script has still not been executed inside Roblox.
    Test each feature individually in the target game before trusting a
    session to it.
11. **Build dates are UTC.** Version metadata uses the build machine's UTC
    clock; a release shipped late on a local December 2 can carry a
    December 3 UTC date.

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## Credits

- UI: Fatality (MIT) by 4lpaca, mirrored by ImInsane-1337.
- Original FateWare script: internal authors (v1.0); this cleanup release
  is an unaffiliated maintenance pass.
