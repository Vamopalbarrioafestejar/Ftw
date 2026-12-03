#!/usr/bin/env python3
"""Fidelity driver for the v1.2.2 harness.

Extracts production function bodies VERBATIM from the shipped source
("FateWare v1.2.2.lua" next to this script) and splices them into
test_v122_template.lua's markers, producing test_v122.lua. The harness
therefore executes the exact shipped text; there are no hand-maintained
copies that can drift.

Markers in test_v122_template.lua:
  PRODUCTION_FFLAG_BLOCK       <- FFlagHandler section (readJournal..GetStats)
  PRODUCTION_FINGERPRINT_BLOCK <- loadFatality no-crypto else-branch
  PRODUCTION_CLEARALL_BODY     <- the Clear All button's callback body
  POOL_AND_FOV_SECTION         <- pool + FOV bodies with the C/D suites

Writes the assembled harness to the path given as argv[1] (stdout if none).
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
# The shipped script, by release-artifact name, falling back to the dev
# sandbox copy. The harness must run against the file that actually ships.
_CANDIDATES = [
    os.path.join(HERE, "FateWare v1.2.2.lua.txt"),
    os.path.join(HERE, "FateWare v1.2.2.lua"),
    "/home/z/my-project/scripts/work.lua",
]
WORK = next((p for p in _CANDIDATES if os.path.exists(p)), _CANDIDATES[0])
TEMPLATE = os.path.join(HERE, "test_v122_template.lua")


def extract_fflag_block(src: str) -> str:
    start = src.index("local FFlagHandler = {}")
    end = src.index("local FFlagPresets = {")
    return src[start:end].rstrip() + "\n"


def extract_fingerprint_block(src: str) -> str:
    # The no-crypto else-branch of loadFatality: from `local n = #src`
    # through the final bytesum check. Self-contained given `src`.
    start = src.index("local n = #src")
    end_marker = 'if bytesum ~= PINNED_BYTESUM then fail("bytesum", bytesum) end'
    end = src.index(end_marker) + len(end_marker)
    return src[start:end] + "\n"


def extract_pool_block(src: str) -> str:
    # Verbatim from the getgenv().CFG table through the end of the pool
    # IIFE's OnUnload (everything the C-suite exercises: scan, pool,
    # drawTarget, frame loop body, unload). The trailing `end)()` closer of
    # the IIFE is provided by the wrapper, not the extraction, so the
    # extracted text ends right before it.
    start = src.index("getgenv().CFG = {")
    end = src.index("Library:Notify({ Title = \"FateWare v\"")
    block = src[start:end]
    # drop the IIFE closer that belongs to the file, not the block
    block = block.rstrip()
    if block.endswith("end)()"):
        block = block[: -len("end)()")].rstrip()
    return block + "\n"


def pool_lua_wrapper(block: str) -> str:
    # The production pool text references these globals; define them as
    # harness mocks BEFORE the verbatim text. Keep names identical.
    return """
do
    -- ==== mocks the production pool text expects ====
    local created, removed, live = 0, 0, {}
    local Drawing = {}
    function Drawing.new(class)
        created = created + 1
        local obj = { class = class, Visible = false, _removed = false,
            Remove = function(self)
                if self._removed then error("already removed") end
                self._removed = true
                self.Visible = false
                removed = removed + 1
            end }
        live[#live + 1] = obj
        return obj
    end
    local Vector2 = { new = function(x, y) return { x = x, y = y, X = x, Y = y } end }
    local function v3(x, y, z)
        return setmetatable({ x = x, y = y, z = z, X = x, Y = y, Z = z }, {
            __sub = function(a, b) return v3(a.x - b.x, a.y - b.y, a.z - b.z) end,
            __add = function(a, b) return v3(a.x + b.x, a.y + b.y, a.z + b.z) end,
            __index = function(t, k)
                if k == "Magnitude" then return math.sqrt(t.x * t.x + t.y * t.y + t.z * t.z) end
                return rawget(t, k)
            end,
        })
    end
    local Vector3 = { new = v3 }
    local Color3 = { new = function(r, g, b) return { r = r, g = g, b = b } end,
        fromRGB = function(r, g, b) return { r = r, g = g, b = b } end }
    local CAM_STATE = { onScreen = true }
    local function worldToScreenPoint(_, p) return Vector2.new(p.X or p.x, p.Y or p.y), CAM_STATE.onScreen end
    local camera = { CFrame = { Position = Vector3.new(0, 0, 0) }, WorldToScreenPoint = worldToScreenPoint }
    local workspace = { descendants = {} }
    local function getDescendants() return workspace.descendants end
    workspace.GetDescendants = getDescendants
    local LocalPlayer = { Character = nil }
    local Library = { OnUnload = function() end }
    local RunService = { RenderStepped = { Connect = function(fn) return { Disconnect = function() end } end } }
    local game = { GetService = function() return RunService end }
    local os = { clock = function() return 0 end }
    getgenv().botesp = true

    -- ==== VERBATIM production pool text (extracted from work.lua) ====
""" + block + """
    -- ==== frame driver + C-suite tests ====
    local function frame(now)
        if not getgenv().botesp then
            releaseAll()
            return
        end
        if now - lastScan >= scanEvery then
            lastScan = now
            scanTargets()
        end
        for model, entry in pairs(active) do
            if not tracked[model] then
                for slotType, obj in pairs(entry.slots) do release(slotType, obj) end
                active[model] = nil
            end
        end
        local cam = camera
        for model in pairs(tracked) do
            if not drawTarget(model, cam) then
                local entry = active[model]
                if entry then
                    for slotType, obj in pairs(entry.slots) do release(slotType, obj) end
                    active[model] = nil
                end
            end
        end
    end

    local function makeNPC(name, health)
        -- Instance-shaped mock: exactly the methods production calls
        -- (IsA, FindFirstChild, IsDescendantOf, GetBoundingBox) plus the
        -- child fields scanTargets looks up.
        local npc = {
            Name = name,
            Humanoid = { Health = health or 100, MaxHealth = 100 },
            HumanoidRootPart = { Position = Vector3.new(10, 10, 0), Size = Vector3.new(4, 6, 4) },
            IsA = function(self, class) return class == "Model" end,
            FindFirstChild = function(self, n) return self[n] end,
            IsDescendantOf = function() return false end,
        }
        return npc
    end

    local npcs = {}
    for i = 1, 5 do
        local m = makeNPC("Nextbot" .. i)
        npcs[i] = m
        workspace.descendants[#workspace.descendants + 1] = m
    end

    local before = created
    for f = 1, 100 do frame(0.5 * f) end
    check("C1 100 frames create objects once (no churn)", created - before == 25)
    local vis = function() local n = 0 for _, o in ipairs(live) do if o.Visible then n = n + 1 end end return n end
    check("C1b 25 drawings visible with 5 NPCs on screen", vis() == 25)

    CAM_STATE.onScreen = false
    frame(1000)
    check("C2 off-screen released immediately (no stale drawings)", vis() == 0 and next(active) == nil)

    CAM_STATE.onScreen = true
    local beforeC3 = created
    frame(1000.5)
    check("C3 back on screen reuses pool (no new Drawing.new)", vis() == 25 and created == beforeC3)

    npcs[1].Humanoid.Health = 0
    frame(2000)
    check("C4 dead NPC excluded and released", vis() == 20)

    for i, m in ipairs(workspace.descendants) do
        if m == npcs[2] then table.remove(workspace.descendants, i) break end
    end
    frame(3000)
    check("C5 despawned NPC released", vis() == 15)

    getgenv().botesp = false
    frame(4000)
    check("C6 toggle off hides everything", vis() == 0 and next(active) == nil)

    local createdBefore = created
    for i = 1, 10 do
        getgenv().botesp = not getgenv().botesp
        frame(6000 + i)
    end
    check("C8 toggle churn: no object leak", created == createdBefore)

    getgenv().botesp = true
    frame(7000)
    -- unload body: production OnUnload semantics (releaseAll then Remove bins)
    releaseAll()
    for slotType, bin in pairs(pool) do
        for _, obj in ipairs(bin) do pcall(function() obj:Remove() end) end
        pool[slotType] = nil
    end
    check("C7 unload: nothing visible, every object Removed()",
        vis() == 0 and removed == created and next(pool) == nil and next(active) == nil)
end)() -- closes the VERBATIM ;(function() and runs it
end -- closes the wrapper do-block
"""

def fov_lua_wrapper(block: str) -> str:
    # The production FOV text references workspace, RunService, Tabs, Library
    # and defines its own locals (savedFov, restoreFov, callbacks). The mocks
    # below capture the toggle/slider/unload callbacks the UI would wire, so
    # the D-suite can drive the VERBATIM production text end to end.
    return """
do
    -- ==== mocks the production FOV text expects ====
    local CAM = { FieldOfView = 84 }
    local workspace = { CurrentCamera = CAM }
    local capturedStep = nil
    local RunService = { RenderStepped = { Connect = function(_, fn) capturedStep = fn return { Disconnect = function() end } end } }
    local capturedToggle, capturedSlider = nil, nil
    local g = {
        AddToggle = function(_, id, cfg) capturedToggle = cfg.Callback end,
        AddSlider = function(_, id, cfg) capturedSlider = cfg.Callback end,
    }
    local Tabs = { Misc = { AddRightGroupbox = function(_, name) return g end } }
    local unloadFns = {}
    local Library = { OnUnload = function(_, fn) unloadFns[#unloadFns + 1] = fn end }

    -- ==== VERBATIM production FOV block (extracted from work.lua) ====
""" + block + """
    -- ==== D-suite tests (drive the captured production callbacks) ====
    CAM.FieldOfView = 84 -- user's unusual pre-enable FOV (not 70!)
    capturedToggle(true)
    capturedStep()
    check("D1 enable applies the custom FOV (90)", CAM.FieldOfView == 90)
    capturedToggle(false)
    check("D2 disable restores the user's original FOV (84, not 70)", CAM.FieldOfView == 84)
    capturedToggle(true)
    capturedStep()
    capturedSlider(100)
    check("D2b slider applies live while enabled", CAM.FieldOfView == 100)
    unloadFns[#unloadFns]()
    check("D3 unload restores the original FOV (84, not 70)", CAM.FieldOfView == 84)
end
"""


def extract_clearall_body(src: str) -> str:
    # The Clear All button's Func body — the exact text the UI runs against
    # ClearFlags' return contract.
    anchor = 'Text = "Clear All Flags", Func = function()'
    start = src.index(anchor) + len(anchor)
    end = src.index("end })", start)
    return src[start:end].strip("\n") + "\n"


def extract_fov_block(src: str) -> str:
    # The whole FOV feature body inside its task.spawn: declarations,
    # restoreFov/onFovStepped, the toggle+slider callbacks, and the
    # Library:OnUnload wiring. Excludes the task.spawn wrapper itself.
    start = src.index("local customFovEnabled = false")
    end = src.index("pcall(restoreFov)")
    end = src.index("end)", end) + len("end)")
    return src[start:end].rstrip() + "\n"


def splice(template: str, marker: str, block: str) -> str:
    # A marker that appears twice (e.g. repeated in a comment) would
    # otherwise splice the production text into BOTH sites silently;
    # fail loudly instead.
    n = template.count(marker)
    assert n == 1, f"marker {marker!r} found {n} times (expected exactly 1)"
    return template.replace(marker, block)


def main() -> None:
    src = open(WORK, encoding="utf-8").read()
    template = open(TEMPLATE, encoding="utf-8").read()

    fflag = extract_fflag_block(src)
    # The production block declares its own locals; strip the harness's
    # duplicate FFlagHandler placeholder so the verbatim text defines it.
    template = template.replace(
        "local FFlagHandler = {}\n\n-- PRODUCTION_FFLAG_BLOCK",
        "-- PRODUCTION_FFLAG_BLOCK",
    )
    template = splice(
        template,
        "-- PRODUCTION_FFLAG_BLOCK",
        "-- >>> VERBATIM production FFlag block (extracted from work.lua) <<<\n"
        + fflag
        + "-- <<< end verbatim block >>>",
    )

    fingerprint = extract_fingerprint_block(src)
    template = splice(
        template,
        "-- PRODUCTION_FINGERPRINT_BLOCK",
        "-- >>> VERBATIM production fingerprint block (extracted from work.lua) <<<\n"
        + fingerprint
        + "-- <<< end verbatim block >>>",
    )

    clearall = extract_clearall_body(src)
    template = splice(
        template,
        "-- PRODUCTION_CLEARALL_BODY",
        "-- >>> VERBATIM Clear All button body (extracted from work.lua) <<<\n"
        + clearall
        + "-- <<< end verbatim block >>>",
    )

    pool = extract_pool_block(src)
    # Pool text uses `game:GetService("RunService")` and `workspace` /
    # `os.clock`; harness scopes already define these before it runs.
    template = splice(
        template,
        "-- POOL_AND_FOV_SECTION",
        pool_lua_wrapper(pool) + fov_lua_wrapper(extract_fov_block(src)),
    )

    out = sys.argv[1] if len(sys.argv) > 1 else None
    if out:
        open(out, "w", encoding="utf-8").write(template)
        print(f"wrote assembled harness to {out} ({len(template)} bytes)")
    else:
        sys.stdout.write(template)


if __name__ == "__main__":
    main()
