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
-- PRODUCTION_FINGERPRINT_BLOCK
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
local FFlagHandler = {}

-- PRODUCTION_FFLAG_BLOCK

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
-- PRODUCTION_CLEARALL_BODY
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
-- POOL_AND_FOV_SECTION

print("================ summary ================")
print(("TOTAL FAILURES: %d"):format(#FAILURES))
for _, f in ipairs(FAILURES) do print("  - " .. f) end
os.exit(#FAILURES)
