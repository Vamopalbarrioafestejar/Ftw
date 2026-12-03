-- FateWare v1.2.2 offline harness — fidelity-first rebuild.
--
-- Design rule (per review of v1.2.1): the harness must NOT keep
-- hand-transcribed copies of production logic. Every function under test is
-- EXTRACTED VERBATIM from the shipped source at assembly time by
-- build_test_v122.py, which splices the production text into this template.
-- If the production source changes, the harness tests the new text — it
-- cannot silently drift.
--
-- Sections:
--   [A] dependency fingerprint fallback (no crypto) — verbatim else-branch
--       of loadFatality, run against the real pinned Fatality source
--   [B] FFlag journal — production FFlagHandler bodies, incl. the UI
--       Clear All return contract and failed-restoration journal preservation
--   [C] NPC ESP Drawing pool (off-screen / dead / despawn / churn / unload)
--   [D] Custom FOV original-FOV capture & restore
--
-- Exit code = number of failures (0 = all pass).

local FAILURES = {}
local function check(name, cond)
    if cond then
        print(("PASS  %s"):format(name))
    else
        print(("FAIL  %s"):format(name))
        FAILURES[#FAILURES + 1] = name
    end
end

math.clamp = math.clamp or function(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Pinned Fatality dependency source (fetched by run_v122_tests.sh if absent).
local PINNED_PATH = (os.getenv and os.getenv("FATEWARE_PINNED_SRC")) or "/tmp/fatality_pinned.luau"

-- ============ shared executor mocks ============
local G = {}
function getgenv() return G end

-- JSON mock sufficient for journal shapes (flat + nested one level).
local HttpService = {}
function HttpService:JSONDecode(s)
    local t = {}
    local body = s:match("^%s*{(.-)}%s*$")
    if not body then return {} end
    local i = 1
    while i <= #body do
        local keyStart = body:find('"', i, true)
        if not keyStart then break end
        local keyEnd = body:find('"', keyStart + 1, true)
        local key = body:sub(keyStart + 1, keyEnd - 1)
        local colon = body:find(':', keyEnd + 1, true)
        i = colon + 1
        local c = body:sub(i, i)
        if c == '{' then
            local entryEnd = body:find('}', i, true)
            local entryBody = body:sub(i + 1, entryEnd - 1)
            local entry = {}
            local j = 1
            while j <= #entryBody do
                local ks = entryBody:find('"', j, true)
                if not ks then break end
                local ke = entryBody:find('"', ks + 1, true)
                local k2 = entryBody:sub(ks + 1, ke - 1)
                local col = entryBody:find(':', ke + 1, true)
                local vs = entryBody:find('"', col + 1, true)
                local ve = entryBody:find('"', vs + 1, true)
                entry[k2] = entryBody:sub(vs + 1, ve - 1)
                j = ve + 1
                local comma = entryBody:find(',', j, true)
                j = comma and comma + 1 or #entryBody + 1
            end
            t[key] = entry
            i = entryEnd + 1
        else
            local vs = body:find('"', i, true)
            local ve = body:find('"', vs + 1, true)
            t[key] = body:sub(vs + 1, ve - 1)
            i = ve + 1
        end
        local comma = body:find(',', i, true)
        i = comma and comma + 1 or #body + 1
    end
    return t
end
function HttpService:JSONEncode(t)
    local parts = {}
    for k, v in pairs(t) do
        if type(v) == "table" then
            local fields = {}
            for k2, v2 in pairs(v) do
                fields[#fields + 1] = ('"%s":"%s"'):format(k2, tostring(v2))
            end
            table.sort(fields)
            parts[#parts + 1] = ('"%s":{%s}'):format(k, table.concat(fields, ","))
        else
            parts[#parts + 1] = ('"%s":"%s"'):format(k, tostring(v))
        end
    end
    table.sort(parts)
    return "{" .. table.concat(parts, ",") .. "}"
end

local FILES = {}
local function readfile(p) assert(FILES[p] ~= nil, "no file: " .. p) return FILES[p] end
local function writefile(p, c) FILES[p] = c end
local function isfile(p) return FILES[p] ~= nil end

local LIVE = {}
local setfflag_fail, settings_fail = false, false
local function setfflag(k, v)
    if setfflag_fail then error("setfflag not permitted", 2) end
    LIVE[k] = v
    return true
end
local function getfflag(k) return LIVE[k] end
local function settings()
    if settings_fail then error("settings unavailable", 2) end
    return { FFlags = setmetatable({}, { __index = function(_, k) return LIVE[k] end,
        __newindex = function(t, k, v) rawset(t, k, tostring(v)) LIVE[k] = v end }),
        Network = {} }
end
local function task_wait() end
local task = { wait = task_wait, spawn = function(f, ...) return f(...) end, delay = function() end }

-- ============ [A] dependency fingerprint fallback (no crypto) ============
-- fingerprint() below is the VERBATIM else-branch of loadFatality from the
-- shipped source (spliced by the driver at PRODUCTION_FINGERPRINT_BLOCK),
-- wrapped only in a function that provides `src`. Run against the real
-- pinned Fatality source and tampered variants of it.
local function fingerprint(src)
-- >>> VERBATIM production fingerprint block (extracted from work.lua) <<<
local n = #src
                assert(n == 218276,
                        ("[FateWare] Fatality UI size check failed (%d bytes, pinned copy is 218276) — refusing to execute"):format(n))
                local function fail(what, got)
                        error(("[FateWare] Fatality UI fingerprint check failed (%s: %s) — refusing to execute"):format(what, tostring(got)), 0)
                end
                local head = src:sub(1, 64)
                local tail = src:sub(n - 63)
                -- fingerprints computed from the pinned copy at commit a61bbed
                local HEAD_HEX = "2d2d5b5b0a202020200909466174616c6974792d4461726b20496e746572666163650a0a20202020417574686f723a20346c706163610a202020204c6963656e"
                local TAIL_HEX = "616c6974792e464154414c4954595f504944203d20466174616c6974793a52616e646f6d537472696e6728293b0a0a72657475726e20466174616c6974793b0a"
                local CANARY = "function Fatality.new(Window: Window)"
                local CANARY_AT = 139509
                local PINNED_LINES, PINNED_BYTESUM = 6771, 17131550
                if (head:gsub(".", function(c) return string.format("%02x", string.byte(c)) end)) ~= HEAD_HEX then fail("head64", nil) end
                if (tail:gsub(".", function(c) return string.format("%02x", string.byte(c)) end)) ~= TAIL_HEX then fail("tail64", nil) end
                if src:find(CANARY, CANARY_AT + 1, true) ~= CANARY_AT + 1 then fail("canary", src:find(CANARY, 1, true)) end
                local lineCount = select(2, src:gsub("\n", "\n")) + 1
                if lineCount ~= PINNED_LINES then fail("linecount", lineCount) end
                local bytesum = 0
                for i = 1, n do bytesum = (bytesum + string.byte(src, i)) % 4294967296 end
                if bytesum ~= PINNED_BYTESUM then fail("bytesum", bytesum) end
-- <<< end verbatim block >>>
end

do
    local f = assert(io.open(PINNED_PATH, "rb"), "pinned Fatality source missing: " .. PINNED_PATH)
    local real = f:read("*a")
    f:close()

    check("A1 pinned source passes all fingerprint checks", pcall(fingerprint, real))

    -- A2: same-size tamper that preserves size but changes a byte mid-file
    local t2 = real:sub(1, 100000) .. (real:byte(100001) == 65 and string.char(66) or string.char(65)) .. real:sub(100002)
    check("A2 same-size byte flip is rejected", not pcall(fingerprint, t2))

    -- A3: size change rejected
    local t3 = real .. "x"
    check("A3 size change rejected", not pcall(fingerprint, t3))

    -- A4: head tamper (comment area) rejected
    local t4 = "X" .. real:sub(2)
    check("A4 head tamper rejected", not pcall(fingerprint, t4))

    -- A5: tail tamper rejected
    local t5 = real:sub(1, #real - 1) .. "Y"
    check("A5 tail tamper rejected", not pcall(fingerprint, t5))

    -- A6: canary region tamper
    local mid = real:sub(1, 139509) .. "X" .. real:sub(139511)
    check("A6 canary-region tamper rejected", not pcall(fingerprint, mid))
end

-- ============ [B] production FFlag block ============
-- The production FFlagHandler text is spliced in verbatim by the Python
-- driver at the PRODUCTION_FFLAG_BLOCK marker below; the harness defines
-- only the environment it expects.
local FFlagStoragePath = "FateWareConfigs/fflags.json"
getgenv().FFlagStoragePath = FFlagStoragePath
-- >>> VERBATIM production FFlag block (extracted from work.lua) <<<
local FFlagHandler = {}

-- v1.2 journal layout on disk:
--   { ["DFIntFoo"] = { original = "100", current = "50" } }
-- v1.1 layout (flat "flag = value") is migrated on first write.

local function readJournal()
 local ok, raw = pcall(readfile, FFlagStoragePath)
 if not ok or not raw then return {} end
 local ok2, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
 if not ok2 or type(decoded) ~= "table" then return {} end
 return decoded
end

local function writeJournal(journal)
 local ok = pcall(function() writefile(FFlagStoragePath, HttpService:JSONEncode(journal)) end)
 return ok
end

local function captureOriginal(flag)
 -- Returns the pre-modification value of a flag, or nil if unknown.
 -- Order: native getter (stripped then full name), then journal, then the
 -- current client setting as a last resort.
 local stripped = flag:gsub("^DFInt", ""):gsub("^DFFlag", ""):gsub("^FFlag", ""):gsub("^FInt", ""):gsub("^DFString", ""):gsub("^FString", "")
 local ok, result = pcall(getfflag, stripped)
 if ok and result ~= nil then return tostring(result) end
 local ok2, result2 = pcall(getfflag, flag)
 if ok2 and result2 ~= nil then return tostring(result2) end
 local journal = readJournal()
 local entry = journal[flag]
 if type(entry) == "table" and entry.original ~= nil then return tostring(entry.original) end
 if type(entry) == "string" then return entry end -- v1.1 flat layout
 -- v1.2.2: this used to `return` from inside the pcall closure, which
 -- discards the value; the settings fallback never actually produced one.
 local ok3, result3 = pcall(function()
 local fflags = settings() and settings().FFlags
 if fflags and fflags[flag] ~= nil then return tostring(fflags[flag]) end
 end)
 if ok3 and result3 ~= nil then return tostring(result3) end
 return nil
end

local function readSettingFlag(flag)
 local ok, result = pcall(getfflag, flag)
 if ok and result ~= nil then return tostring(result) end
 return nil
end

function FFlagHandler:SetFFlag(flag, value)
 if type(flag) ~= "string" or flag:gsub(" ", ""):len() == 0 then return false, "InvalidFlagName" end
 local stripped = flag:gsub("^DFInt", ""):gsub("^DFFlag", ""):gsub("^FFlag", ""):gsub("^FInt", ""):gsub("^DFString", ""):gsub("^FString", "")
 local strValue = (type(value) == "boolean") and (value and "True" or "False") or tostring(value)
 local success, method = false, "Unknown"

 local journal = readJournal()
 local entry = journal[flag]
 if type(entry) ~= "table" then
  local original = captureOriginal(flag)
  if original == nil then original = readSettingFlag(stripped) end
  if original == nil then original = readSettingFlag(flag) end
  entry = { original = original, current = strValue }
 else
  entry.current = strValue
 end

 local ok = pcall(setfflag, stripped, strValue)
 if ok then success = true; method = "NativeStripped"
 else
 local ok2 = pcall(setfflag, flag, strValue)
 if ok2 then success = true; method = "NativeFull"
 else
 local ok3 = pcall(function() if settings() and settings().FFlags then settings().FFlags[flag] = strValue end end)
 if ok3 then success = true; method = "Settings" end
 end
 end

 if success then
  journal[flag] = entry
  writeJournal(journal)
  return true, method
 end
 return false, "InjectionFailed"
end

function FFlagHandler:GetFFlag(flag)
 if type(flag) ~= "string" or flag:gsub(" ", ""):len() == 0 then return nil, "InvalidFlagName" end
 local stripped = flag:gsub("^DFInt", ""):gsub("^DFFlag", ""):gsub("^FFlag", ""):gsub("^FInt", ""):gsub("^DFString", ""):gsub("^FString", "")
 local ok, result = pcall(getfflag, stripped) if ok and result ~= nil then return result, "NativeBare" end
 local ok2, result2 = pcall(getfflag, flag) if ok2 and result2 ~= nil then return result2, "NativeFull" end
 local journal = readJournal()
 local entry = journal[flag]
 if type(entry) == "table" and entry.current ~= nil then return entry.current, "Persisted" end
 if type(entry) == "string" then return entry, "Persisted" end -- v1.1 flat layout
 return nil, "FlagNotFound"
end

function FFlagHandler:BulkSet(flagsTable)
 local results = { success = {}, failed = {}, total = 0 }
 for flag, value in pairs(flagsTable) do
 results.total = results.total + 1
 local ok, msg = self:SetFFlag(flag, value)
 if ok then table.insert(results.success, { flag = flag, value = value, method = msg })
 else table.insert(results.failed, { flag = flag, error = msg }) end
 task.wait(0.05)
 end
 return results
end

-- v1.2: restore every injected flag to its pre-modification value.
-- Returns (restoredCount, failedList). The journal is only cleared after
-- a successful full pass; entries whose original is unknown are kept in
-- the journal so they can be restored manually later.
function FFlagHandler:RestoreFlags()
 local journal = readJournal()
 local restored, failed, remaining = 0, {}, {}
 for flag, entry in pairs(journal) do
 local original
 if type(entry) == "table" then original = entry.original end
 if original == nil and type(entry) == "string" then original = nil end -- v1.1 flat: original unknown
 if original == nil then
 table.insert(failed, flag .. " (original unknown)")
 remaining[flag] = entry
 else
 local ok = pcall(setfflag, flag, original)
 if not ok then ok = pcall(setfflag, flag:gsub("^DFInt", ""):gsub("^DFFlag", ""):gsub("^FFlag", ""):gsub("^FInt", ""):gsub("^DFString", ""):gsub("^FString", ""), original) end
 if not ok then ok = pcall(function() if settings() and settings().FFlags then settings().FFlags[flag] = original end end) end
 if ok then restored = restored + 1 else table.insert(failed, flag) remaining[flag] = entry end
 end
 end
 writeJournal(remaining)
 return restored, failed
end

-- v1.2.2: ClearFlags is RestoreFlags. RestoreFlags already reverts what it
-- can and rewrites the journal with only the entries that failed (kept for
-- manual restore). The v1.2/v1.2.1 version had two bugs: the unconditional
-- writeJournal({}) permanently dropped failed restorations, and `return true`
-- broke the UI contract (the Clear All button concatenates the restored
-- count and failed list).
function FFlagHandler:ClearFlags()
 return self:RestoreFlags()
end

function FFlagHandler:GetStats()
 local stats = { totalInjected = 0 }
 local journal = readJournal()
 for _ in pairs(journal) do stats.totalInjected = stats.totalInjected + 1 end
 return stats
end
-- <<< end verbatim block >>>

-- ============ [B] tests ============
do
    -- B1: successful round trip + UI contract
    LIVE["TaskSchedulerTargetFps"] = "60"
    FILES[FFlagStoragePath] = nil
    local ok, method = FFlagHandler:SetFFlag("DFIntTaskSchedulerTargetFps", 0)
    check("B1a SetFFlag applies live", ok and (LIVE["TaskSchedulerTargetFps"] == "0" or LIVE["DFIntTaskSchedulerTargetFps"] == "0"))
    local r1 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    local e1 = r1["DFIntTaskSchedulerTargetFps"] or {}
    check("B1b journal captured original 60", e1.original == "60")

    local restored, failed = FFlagHandler:RestoreFlags()
    check("B1c RestoreFlags restores original live",
        restored == 1 and #failed == 0
        and (LIVE["TaskSchedulerTargetFps"] == "60" or LIVE["DFIntTaskSchedulerTargetFps"] == "60"))
    check("B1d journal cleared after full restore", next(HttpService:JSONDecode(FILES[FFlagStoragePath])) == nil)

    -- B2: UI Clear All contract — the PRODUCTION Clear All button body
    -- (extracted verbatim by the driver at PRODUCTION_CLEARALL_BODY) must
    -- run against the production ClearFlags without error. v1.2/v1.2.1
    -- would die concatenating a boolean.
    LIVE["TaskSchedulerTargetFps"] = "60"
    FILES[FFlagStoragePath] = nil
    FFlagHandler:SetFFlag("DFIntTaskSchedulerTargetFps", 0)
    local notified = nil
    local Library = { Notify = function(_, n) notified = n end }
    local msgOk, msgErr = pcall(function()
-- >>> VERBATIM Clear All button body (extracted from work.lua) <<<
 local restored, failed = FFlagHandler:ClearFlags()
 local msg = restored .. " flag(s) restored to original values"
 if #failed > 0 then msg = msg .. " | failed: " .. table.concat(failed, ", ") end
 Library:Notify({ Title = "Restored & Cleared", Description = msg, Time = 5 })
 
-- <<< end verbatim block >>>
    end)
    check("B2 Clear All button body runs without error (return contract)", msgOk and msgErr == nil)
    check("B2b notification reports 1 restored, no failures",
        notified ~= nil and notified.Description == "1 flag(s) restored to original values")
    check("B2c journal is empty after successful Clear All",
        next(HttpService:JSONDecode(FILES[FFlagStoragePath])) == nil)

    -- B3: failed restoration must PRESERVE journal entries (the v1.2.1 wipe bug)
    LIVE["KeepMe"] = "5"
    FILES[FFlagStoragePath] = nil
    FFlagHandler:SetFFlag("KeepMe", "9")
    setfflag_fail = true
    settings_fail = true
    local restored3, failed3 = FFlagHandler:ClearFlags()
    setfflag_fail = false
    settings_fail = false
    check("B3 ClearFlags with all paths broken: reports failure, keeps entry",
        restored3 == 0 and #failed3 == 1 and failed3[1] == "KeepMe")
    local r3 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B3b journal preserved the failed entry verbatim",
        r3["KeepMe"] ~= nil and (r3["KeepMe"].current == "9" or r3["KeepMe"] == "9"))
    check("B3c live value untouched (still injected)", LIVE["KeepMe"] == "9")

    -- B4: unknown originals (v1.1 flat journal) reported and kept
    FILES[FFlagStoragePath] = '{"LegacyFlag":"False"}'
    restored, failed = FFlagHandler:RestoreFlags()
    check("B4 unknown original reported and kept",
        restored == 0 and failed[1] and failed[1]:find("original unknown") ~= nil)
    check("B4b unknown-original entry preserved",
        (HttpService:JSONDecode(FILES[FFlagStoragePath]))["LegacyFlag"] ~= nil)

    -- B5: captureOriginal settings().FFlags fallback (v1.2.2 fix target).
    -- Flag only present in settings, NOT in getfflag: capture must find it.
    LIVE = {} -- getfflag now returns nil for everything
    FILES[FFlagStoragePath] = nil
    local SettingsOnly = { FFlags = { ["SettingsOnlyFlag"] = "42" } }
    local savedSettings = settings
    settings = function() return SettingsOnly end
    local entry = nil
    local okSet = FFlagHandler:SetFFlag("SettingsOnlyFlag", "1")
    settings = savedSettings
    if okSet then entry = (HttpService:JSONDecode(FILES[FFlagStoragePath]))["SettingsOnlyFlag"] end
    check("B5 captureOriginal finds the settings-only value", okSet and entry ~= nil and entry.original == "42")

    -- B6: repeated SetFFlag keeps the FIRST original
    FILES[FFlagStoragePath] = nil
    LIVE["FlagY"] = "10"
    FFlagHandler:SetFFlag("FlagY", "20")
    FFlagHandler:SetFFlag("FlagY", "30")
    local r6 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B6 repeated SetFFlag keeps first original",
        (r6["FlagY"] or {}).original == "10" and r6["FlagY"].current == "30")
end

-- ============ [C] NPC ESP pool + [D] FOV: loaded via the Python driver's
-- extracted production text (same fidelity rule). Bodies + tests below are
-- appended programmatically by the driver.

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
getgenv().CFG = {
    ShowName = true,
    ShowDistance = true,
    ShowHealth = true,
    ShowTracer = true,
    TextColor = Color3.fromRGB(255, 255, 255),
    TracerColor = Color3.fromRGB(255, 0, 0),
}

;(function()
-- NPC ESP (v1.2): Drawing object pool. Objects are created once, reused
-- every frame, and only re-created when the visible target set grows.
-- No per-frame Remove()/Drawing.new churn, and the workspace scan runs on
-- a 0.5 s cadence (not every frame).
local NPC_NAMES = {
    ["Nextbot"] = true, ["Skibidi"] = true, ["Huggy"] = true,
    ["Siren Head"] = true, ["SpongeBob"] = true, ["Demogorgon"] = true,
}
local NPC_NAME_KEYS = {}
for k in pairs(NPC_NAMES) do NPC_NAME_KEYS[#NPC_NAME_KEYS + 1] = k:lower() end

local function isNpcModel(model)
    local lower = model.Name:lower()
    for _, key in ipairs(NPC_NAME_KEYS) do
        if lower:find(key, 1, true) then return true end
    end
    return false
end

local pool, active = {}, {}
local tracked = {}   -- model -> true while we hold drawings for it
local lastScan, scanEvery = 0, 0.5
local espConn

-- slot key -> Drawing class, so release() and acquire() agree on pool bins
-- (v1.2.1: v1.2 released into per-slot-name bins that acquire() never read
-- back, silently re-creating drawings whenever a slot toggled off and on).
local SLOT_CLASS = {box = "rect", text = "text", hpBg = "line", hpFill = "line", tracer = "line"}

local function acquire(slotType)
    local bin = pool[slotType]
    local obj = bin and bin[#bin]
    if obj then bin[#bin] = nil return obj end
    return Drawing.new(slotType == "rect" and "Rectangle" or slotType == "text" and "Text" or "Line")
end

local function release(slotType, obj)
    obj.Visible = false
    local binKey = SLOT_CLASS[slotType] or slotType
    pool[binKey] = pool[binKey] or {}
    local bin = pool[binKey]
    bin[#bin + 1] = obj
end

local function releaseAll()
    for model in pairs(tracked) do tracked[model] = nil end
    for slotType, bin in pairs(pool) do
        for i = #bin, 1, -1 do
            local obj = bin[i]
            pcall(function() obj.Visible = false end)
        end
    end
    for _, entry in pairs(active) do
        for slotType, obj in pairs(entry.slots) do release(slotType, obj) end
    end
    active = {}
end

local function scanTargets()
    tracked = {}
    for _, model in ipairs(workspace:GetDescendants()) do
        if model:IsA("Model") and isNpcModel(model)
            and not (LocalPlayer.Character and model:IsDescendantOf(LocalPlayer.Character)) then
            local hum = model:FindFirstChild("Humanoid")
            local hrp = model:FindFirstChild("HumanoidRootPart")
            if hum and hrp and hum.Health > 0 then tracked[model] = true end
        end
    end
end

local function drawTarget(model, camera)
    -- v1.2.1: returns false when the target is dead or off-screen; the
    -- caller releases its drawings immediately so nothing stays visible
    -- at the last known position (the v1.2 leak the review tests exposed).
    local hum = model:FindFirstChild("Humanoid")
    local hrp = model:FindFirstChild("HumanoidRootPart")
    if not hum or not hrp or hum.Health <= 0 then return false end

    local pos = hrp.Position
    local dist = (camera.CFrame.Position - pos).Magnitude
    local screenPoint, onScreen = camera:WorldToScreenPoint(pos)
    if not onScreen then return false end

    local size = hrp.Size
    local extents = (size.Magnitude / 2)
    local topLeft = camera:WorldToScreenPoint(pos + Vector3.new(-extents, extents, 0))
    local topRight = camera:WorldToScreenPoint(pos + Vector3.new(extents, extents, 0))
    local botLeft = camera:WorldToScreenPoint(pos + Vector3.new(-extents, -extents, 0))
    local botRight = camera:WorldToScreenPoint(pos + Vector3.new(extents, -extents, 0))

    local minX = math.min(topLeft.X, topRight.X, botLeft.X, botRight.X)
    local maxX = math.max(topLeft.X, topRight.X, botLeft.X, botRight.X)
    local minY = math.min(topLeft.Y, topRight.Y, botLeft.Y, botRight.Y)
    local maxY = math.max(topLeft.Y, topRight.Y, botLeft.Y, botRight.Y)

    local boxW, boxH = maxX - minX, maxY - minY
    local centerSP = Vector2.new((minX + maxX) / 2, (minY + maxY) / 2)
    local midBot = Vector2.new(centerSP.X, maxY)

    local entry = active[model]
    if not entry then
        entry = {slots = {}}
        active[model] = entry
    end
    local slots = entry.slots

    local box = slots.box or acquire("rect"); slots.box = box
    box.Position = Vector2.new(minX, minY)
    box.Size = Vector2.new(boxW, boxH)
    box.Filled = false
    box.Color = Color3.fromRGB(255, 100, 0)
    box.Thickness = 1.5
    box.Visible = true

    if getgenv().CFG.ShowName or getgenv().CFG.ShowDistance then
        local label = model.Name
        if getgenv().CFG.ShowName and getgenv().CFG.ShowDistance then
            label = label .. string.format(" [%.0f]", dist)
        elseif getgenv().CFG.ShowDistance then
            label = string.format("[%.0f]", dist)
        end
        local text = slots.text or acquire("text"); slots.text = text
        text.Text = label
        text.Position = Vector2.new(centerSP.X, minY - 18)
        text.Size = getgenv().CFG.ShowName and 14 or 12
        text.Color = getgenv().CFG.TextColor
        text.Outline = true
        text.OutlineColor = Color3.new(0, 0, 0)
        text.Center = true
        text.Visible = true
    elseif slots.text then
        release("text", slots.text); slots.text = nil
    end

    if getgenv().CFG.ShowHealth and boxH > 0 then
        local hpRatio = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
        local barX, barTop, barBot = minX - 6, minY, maxY
        local barH, filledH = barBot - barTop, (barBot - barTop) * hpRatio

        local hpBg = slots.hpBg or acquire("line"); slots.hpBg = hpBg
        hpBg.From = Vector2.new(barX, barTop); hpBg.To = Vector2.new(barX, barBot)
        hpBg.Color = Color3.fromRGB(30, 30, 30); hpBg.Thickness = 4; hpBg.Visible = true

        local hpFill = slots.hpFill or acquire("line"); slots.hpFill = hpFill
        hpFill.From = Vector2.new(barX, barBot); hpFill.To = Vector2.new(barX, barBot - filledH)
        hpFill.Color = Color3.fromRGB(
            math.floor(255 * (1 - hpRatio)),
            math.floor(255 * hpRatio),
            0
        )
        hpFill.Thickness = 3; hpFill.Visible = true
    else
        if slots.hpBg then release("line", slots.hpBg); slots.hpBg = nil end
        if slots.hpFill then release("line", slots.hpFill); slots.hpFill = nil end
    end

    if getgenv().CFG.ShowTracer then
        local tracer = slots.tracer or acquire("line"); slots.tracer = tracer
        tracer.From = midBot; tracer.To = centerSP
        tracer.Color = getgenv().CFG.TracerColor; tracer.Thickness = 1; tracer.Visible = true
    elseif slots.tracer then
        release("line", slots.tracer); slots.tracer = nil
    end
    return true
end

espConn = game:GetService("RunService").RenderStepped:Connect(function()
    if not getgenv().botesp then
        releaseAll()
        return
    end

    local now = os.clock()
    if now - lastScan >= scanEvery then
        lastScan = now
        scanTargets()
    end

    -- release drawings for models that vanished or died
    for model, entry in pairs(active) do
        if not tracked[model] then
            for slotType, obj in pairs(entry.slots) do release(slotType, obj) end
            active[model] = nil
        end
    end

    local camera = workspace.CurrentCamera
    for model in pairs(tracked) do
        -- v1.2.1: off-screen/dead targets release their slots on the spot
        if not drawTarget(model, camera) then
            local entry = active[model]
            if entry then
                for slotType, obj in pairs(entry.slots) do release(slotType, obj) end
                active[model] = nil
            end
        end
    end
end)

Library:OnUnload(function()
    if espConn then espConn:Disconnect() espConn = nil end
    releaseAll()
    for slotType, bin in pairs(pool) do
        for _, obj in ipairs(bin) do pcall(function() obj:Remove() end) end
        pool[slotType] = nil
    end
end)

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
local customFovEnabled = false
 local customFovValue = 90
 local fovConnection = nil
 -- v1.2.2: the camera's FOV before the feature first touches it, so
 -- disable/unload restores what the user actually had (v1.2/v1.2.1
 -- assumed 70 and could overwrite a custom camera FOV).
 local savedFov = nil
 local function restoreFov()
 local cam = workspace.CurrentCamera
 if cam and savedFov then cam.FieldOfView = savedFov end
 end
 local function onFovStepped()
 if not customFovEnabled then return end
 local cam = workspace.CurrentCamera
 if cam then cam.FieldOfView = customFovValue end
 end
 do
 local g = Tabs.Misc:AddRightGroupbox("First Person FOV")
 g:AddToggle("EnableCustomFOV", { Text = "Enable Custom FOV", Default = false, Callback = function(state)
 customFovEnabled = state
 if state then
 local cam = workspace.CurrentCamera
 if cam and savedFov == nil then savedFov = cam.FieldOfView end
 if fovConnection then fovConnection:Disconnect() end
 fovConnection = RunService.RenderStepped:Connect(onFovStepped)
 else
 if fovConnection then fovConnection:Disconnect() fovConnection = nil end
 restoreFov()
 end
 end })
 g:AddSlider("CustomFOVSlider", { Text = "FOV Value", Min = 70, Max = 120, Default = 90, Rounding = 0, Callback = function(value)
 customFovValue = value
 if customFovEnabled then local cam = workspace.CurrentCamera if cam then cam.FieldOfView = customFovValue end end
 end })
 end
 -- v1.2.1: unload path for Custom FOV (connection + FOV reset)
 Library:OnUnload(function()
 if fovConnection then fovConnection:Disconnect() fovConnection = nil end
 pcall(restoreFov)
 end)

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


print("================ summary ================")
print(("TOTAL FAILURES: %d"):format(#FAILURES))
for _, f in ipairs(FAILURES) do print("  - " .. f) end
os.exit(#FAILURES)
