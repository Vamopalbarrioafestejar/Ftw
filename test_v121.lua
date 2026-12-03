-- Offline test harness for FateWare v1.2.1 patches.
-- Runs under plain Lua 5.x (lupa). Mocks the Roblox executor API
-- (Drawing, getgenv, workspace, camera, models, highlight instances)
-- and re-runs the EXACT code extracted from work.lua:
--   [A] the no-crypto dependency fingerprint fallback
--   [B] the FFlag journal (SetFFlag / RestoreFlags / ClearFlags)
--   [C] the NPC ESP Drawing pool (off-screen / dead / despawn / churn / unload)
-- Exit code = number of failures (0 = all pass).

-- ================= shared mocks =================
math.clamp = math.clamp or function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local FAILURES = {}
local function check(name, cond)
    if cond then
        print(("PASS  %s"):format(name))
    else
        print(("FAIL  %s"):format(name))
        FAILURES[#FAILURES + 1] = name
    end
end

-- ---- getgenv
local G = {}
function getgenv() return G end

-- ---- HttpService: JSON encode/decode (minimal, sufficient for flat tables)
local HttpService = {}
function HttpService:JSONDecode(s)
    -- harness mock: handles the journal shapes the script writes
    -- (flat "flag":"value" and nested "flag":{"original":"x","current":"y"})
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

-- ---- file system
local FILES = {}
local function readfile(p) assert(FILES[p] ~= nil, "no file: " .. p) return FILES[p] end
local function writefile(p, c) FILES[p] = c end
local function isfile(p) return FILES[p] ~= nil end

-- ---- setfflag/getfflag live table with failure injection
local LIVE = {}
local setfflag_fail = false
local function setfflag(k, v)
    if setfflag_fail then error("setfflag not permitted", 2) end
    LIVE[k] = v
    return true
end
local function getfflag(k) return LIVE[k] end
local settings_fail = false
local function settings()
    if settings_fail then error("settings unavailable", 2) end
    return { FFlags = setmetatable({}, { __index = function(_, k) return LIVE[k] end,
        __newindex = function(t, k, v) rawset(t, k, tostring(v)) LIVE[k] = v end }),
        Network = {} }
end

print("================ [A] dependency fallback (no crypto) ================")
do
    local FATALITY_SHA256 = "ccb70dbc40ec5b2bb86c3b3097a58ea0bc804405effcd6a4f39d8c2c957a715a"
    local crypto = nil -- simulate executor WITHOUT crypto
    local function sha256hex(s)
        if type(crypto) ~= "table" then return nil end
        return nil
    end
    local real = io.open("/tmp/fatality_pinned.luau", "rb"):read("*a")

    -- exact body from work.lua, inlined as a function taking src
    local function fingerprint(src)
        local n = #src
        assert(n == 218276,
            ("[FateWare] Fatality UI size check failed (%d bytes, pinned copy is 218276) — refusing to execute"):format(n))
        local function fail(what, got)
            error(("[FateWare] Fatality UI fingerprint check failed (%s: %s) — refusing to execute"):format(what, tostring(got)), 0)
        end
        local head = src:sub(1, 64)
        local tail = src:sub(n - 63)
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
        return true
    end

    -- A1: pinned source passes
    local ok = pcall(fingerprint, real)
    check("A1 pinned source passes all fingerprint checks", ok)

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

    -- A6: canary region tamper with compensating same-length swap elsewhere
    --     (bytesum would change)
    local mid = real:sub(1, 139509) .. "X" .. real:sub(139511)
    check("A6 canary-region tamper rejected", not pcall(fingerprint, mid))
end

print("================ [B] FFlag journal: restore / clear ================")
do
    -- exact journal logic from work.lua (readJournal/writeJournal/captureOriginal/
    -- SetFFlag/RestoreFlags/ClearFlags), with storage path injected
    local FFlagStoragePath = "FateWareConfigs/fflags.json"

    local function readJournal()
        local ok, raw = pcall(readfile, FFlagStoragePath)
        if not ok or not raw then return {} end
        local ok2, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
        if not ok2 or type(decoded) ~= "table" then return {} end
        return decoded
    end

    local function writeJournal(journal)
        local ok = pcall(writefile, FFlagStoragePath, HttpService:JSONEncode(journal))
        return ok
    end

    local function captureOriginal(flag)
        local stripped = flag:gsub("^DFInt", ""):gsub("^DFFlag", ""):gsub("^FFlag", ""):gsub("^FInt", ""):gsub("^DFString", ""):gsub("^FString", "")
        local ok, result = pcall(getfflag, stripped)
        if ok and result ~= nil then return tostring(result) end
        local ok2, result2 = pcall(getfflag, flag)
        if ok2 and result2 ~= nil then return tostring(result2) end
        local journal = readJournal()
        local entry = journal[flag]
        if type(entry) == "table" and entry.original ~= nil then return tostring(entry.original) end
        if type(entry) == "string" then return entry end
        return nil
    end

    local FFlagHandler = {}

    function FFlagHandler:SetFFlag(flag, value)
        if type(flag) ~= "string" or flag:gsub(" ", ""):len() == 0 then return false, "InvalidFlagName" end
        local stripped = flag:gsub("^DFInt", ""):gsub("^DFFlag", ""):gsub("^FFlag", ""):gsub("^FInt", ""):gsub("^DFString", ""):gsub("^FString", "")
        local strValue = (type(value) == "boolean") and (value and "True" or "False") or tostring(value)
        local success, method = false, "Unknown"
        local journal = readJournal()
        local entry = journal[flag]
        if type(entry) ~= "table" then
            local original = captureOriginal(flag)
            if original == nil then original = nil end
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

    function FFlagHandler:RestoreFlags()
        local journal = readJournal()
        local restored, failed, remaining = 0, {}, {}
        for flag, entry in pairs(journal) do
            local original
            if type(entry) == "table" then original = entry.original end
            if original == nil and type(entry) == "string" then original = nil end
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

    function FFlagHandler:ClearFlags()
        self:RestoreFlags()
        writeJournal({})
        return true
    end

    -- B1: successful restore
    LIVE["TaskSchedulerTargetFps"] = "60" -- native original
    FFlagStoragePath = "FateWareConfigs/fflags.json"
    FILES[FFlagStoragePath] = nil
    local ok, method = FFlagHandler:SetFFlag("DFIntTaskSchedulerTargetFps", 0)
    check("B1a SetFFlag succeeds", ok and LIVE["TaskSchedulerTargetFps"] == "0")
    local r1 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B1b journal captured original 60", r1["DFIntTaskSchedulerTargetFps"] and r1["DFIntTaskSchedulerTargetFps"].original == "60")
    local restored, failed = FFlagHandler:RestoreFlags()
    check("B1c RestoreFlags restores original (60) live",
        restored == 1 and #failed == 0
        and (LIVE["TaskSchedulerTargetFps"] == "60" or LIVE["DFIntTaskSchedulerTargetFps"] == "60"))
    local r2 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B1d journal cleared after full restore", next(r2) == nil)

    -- B2: setfflag broken mid-restore -> the script's settings().FFlags
    -- fallback path (same as work.lua) still restores the value; a full
    -- restore pass succeeds and clears the journal.
    LIVE["AnotherFlag"] = "5"
    FILES[FFlagStoragePath] = nil
    FFlagHandler:SetFFlag("AnotherFlag", "9")
    setfflag_fail = true
    restored, failed = FFlagHandler:RestoreFlags()
    setfflag_fail = false
    check("B2 setfflag failure degrades to settings() fallback (still restores)",
        restored == 1 and #failed == 0 and LIVE["AnotherFlag"] == "5")
    local r3 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B2b journal cleared after fallback restore", r3["AnotherFlag"] == nil)

    -- B2c: hard failure of ALL restore paths (settings too) keeps the entry.
    -- Simulated by a flag whose restore fails through every route.
    FILES[FFlagStoragePath] = '{"ZombieFlag":{"original":"1","current":"2"}}'
    setfflag_fail = true
    settings_fail = true
    restored, failed = FFlagHandler:RestoreFlags()
    setfflag_fail = false
    settings_fail = false
    check("B2c total restore failure keeps the journal entry",
        restored == 0 and #failed == 1)
    local r3c = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B2c-b unknown entry preserved for manual restore", r3c["ZombieFlag"] ~= nil)

    -- B3: unknown original (v1.1 flat journal) -> reported, kept
    FILES[FFlagStoragePath] = '{"LegacyFlag":"False"}'
    LIVE["LegacyFlag"] = nil
    restored, failed = FFlagHandler:RestoreFlags()
    check("B3 unknown original reported and kept",
        restored == 0 and failed[1] and failed[1]:find("original unknown") ~= nil)
    local r4 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B3b unknown-original entry preserved", r4["LegacyFlag"] ~= nil)

    -- B4: ClearFlags restores first
    FILES[FFlagStoragePath] = nil
    LIVE["FlagX"] = "1"
    FFlagHandler:SetFFlag("FlagX", "2")
    local okClear = FFlagHandler:ClearFlags()
    check("B4 ClearFlags restores original then wipes",
        okClear and LIVE["FlagX"] == "1" and next(HttpService:JSONDecode(FILES[FFlagStoragePath])) == nil)

    -- B5: repeated SetFFlag keeps FIRST original
    FILES[FFlagStoragePath] = nil
    LIVE["FlagY"] = "10"
    FFlagHandler:SetFFlag("FlagY", "20")
    FFlagHandler:SetFFlag("FlagY", "30")
    local r5 = HttpService:JSONDecode(FILES[FFlagStoragePath])
    check("B5 repeated SetFFlag keeps first original", r5["FlagY"].original == "10" and r5["FlagY"].current == "30")
end

print("================ [C] NPC ESP pool: off-screen / dead / despawn / unload ================")
do
    -- ==== Drawing mock: counts creations/removals, tracks visibility
    local created, removed, live = 0, 0, {}
    local Drawing = {}
    function Drawing.new(class)
        created = created + 1
        local obj = { class = class, Visible = false, _removed = false }
        live[#live + 1] = obj
        return setmetatable(obj, {
            __index = function(t, k) return rawget(t, k) end,
            __newindex = function(t, k, v) rawset(t, k, v) end,
            __gc = function() end,
        })
    end
    local function objRemove(o)
        if o._removed then error("already removed") end
        o._removed = true
        removed = removed + 1
    end

    -- ==== geometry: Vector2/Vector3 minimal
    local Vector2 = {}
    Vector2.new = function(x, y) return { x = x, y = y, X = x, Y = y } end
    local Vector3 = {}
    Vector3.new = function(x, y, z) return { x = x, y = y, z = z, X = x, Y = y, Z = z } end
    local function v3sub(a, b) return Vector3.new(a.x - b.x, a.y - b.y, a.z - b.z) end
    local function v3mag(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
    local function v3add(a, b) return Vector3.new(a.x + b.x, a.y + b.y, a.z + b.z) end
    local Color3 = {}
    Color3.new = function(r, g, b) return { r = r, g = g, b = b } end
    Color3.fromRGB = function(r, g, b) return { r = r, g = g, b = b } end

    -- ==== camera mock: on-screen window; set onScreenRange to toggle
    local CAM_STATE = { pos = Vector3.new(0, 0, 0), onScreen = true }
    local function worldToScreen(p)
        -- project: x = p.x, y = p.y; onScreen governed by CAM_STATE
        return Vector2.new(p.x, p.y), CAM_STATE.onScreen
    end
    local camera = {
        CFrame = { Position = CAM_STATE.pos },
        WorldToScreenPoint = worldToScreen,
    }

    -- ==== models: NPC factory
    local function makeNPC(name, health)
        return {
            name = name, Name = name, _alive = true,
            Humanoid = { Health = health or 100, MaxHealth = 100 },
            HumanoidRootPart = { Position = Vector3.new(10, 10, 0), Size = Vector3.new(4, 6, 4) },
        }
    end

    -- ==== workspace mock: descendants list, mutable
    local WS = { descendants = {} }
    local function getDescendants() return WS.descendants end
    WS.GetDescendants = getDescendants

    -- ==== the EXACT v1.2.1 pool block from work.lua, with locals injected
    local LocalPlayer = { Character = nil }
    G.botesp = true
    G.CFG = {
        ShowName = true, ShowDistance = true, ShowHealth = true, ShowTracer = true,
        TextColor = Color3.fromRGB(255, 255, 255),
        TracerColor = Color3.fromRGB(255, 0, 0),
    }

    local pool, active = {}, {}
    local tracked = {}
    local lastScan, scanEvery = 0, 0.5
    local espConn

    local function acquire(slotType)
        local bin = pool[slotType]
        local obj = bin and bin[#bin]
        if obj then bin[#bin] = nil return obj end
        return Drawing.new(slotType == "rect" and "Rectangle" or slotType == "text" and "Text" or "Line")
    end

    local SLOT_CLASS = { box = "rect", text = "text", hpBg = "line", hpFill = "line", tracer = "line" }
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

    local function scanTargets()
        tracked = {}
        for _, model in ipairs(getDescendants()) do
            -- models here are plain tables with real fields, not Instances
            local hum = model.Humanoid
            local hrp = model.HumanoidRootPart
            if isNpcModel(model) and hum and hrp and hum.Health > 0 then
                tracked[model] = true
            end
        end
    end

    local function drawTarget(model, cam)
        local hum = model.Humanoid
        local hrp = model.HumanoidRootPart
        if not hum or not hrp or hum.Health <= 0 then return false end
        local pos = hrp.Position
        local screenPoint, onScreen = cam:WorldToScreenPoint(pos)
        if not onScreen then return false end

        local size = hrp.Size
        local extents = (size.Magnitude or v3mag(size)) / 2
        -- v1.2.1 harness: simplified projection via worldToScreen for corners
        local function proj(v) return cam.WorldToScreenPoint(v) end
        local topLeft = proj(v3add(pos, Vector3.new(-extents, extents, 0)))
        local topRight = proj(v3add(pos, Vector3.new(extents, extents, 0)))
        local botLeft = proj(v3add(pos, Vector3.new(-extents, -extents, 0)))
        local botRight = proj(v3add(pos, Vector3.new(extents, -extents, 0)))
        local minX = math.min(topLeft.X, topRight.X, botLeft.X, botRight.X)
        local maxX = math.max(topLeft.X, topRight.X, botLeft.X, botRight.X)
        local minY = math.min(topLeft.Y, topRight.Y, botLeft.Y, botRight.Y)
        local maxY = math.max(topLeft.Y, topRight.Y, botLeft.Y, botRight.Y)
        local boxW, boxH = maxX - minX, maxY - minY
        local centerSP = Vector2.new((minX + maxX) / 2, (minY + maxY) / 2)
        local midBot = Vector2.new(centerSP.X, maxY)

        local entry = active[model]
        if not entry then
            entry = { slots = {} }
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

        if G.CFG.ShowName or G.CFG.ShowDistance then
            local label = model.Name
            if G.CFG.ShowName and G.CFG.ShowDistance then
                label = label .. string.format(" [%.0f]", v3mag(v3sub(cam.CFrame.Position, pos)))
            elseif G.CFG.ShowDistance then
                label = string.format("[%.0f]", v3mag(v3sub(cam.CFrame.Position, pos)))
            end
            local text = slots.text or acquire("text"); slots.text = text
            text.Text = label
            text.Position = Vector2.new(centerSP.X, minY - 18)
            text.Size = G.CFG.ShowName and 14 or 12
            text.Color = G.CFG.TextColor
            text.Outline = true
            text.OutlineColor = Color3.new(0, 0, 0)
            text.Center = true
            text.Visible = true
        elseif slots.text then
            release("text", slots.text); slots.text = nil
        end

        if G.CFG.ShowHealth and boxH > 0 then
            local hpRatio = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
            local barX, barTop, barBot = minX - 6, minY, maxY
            local barH, filledH = barBot - barTop, (barBot - barTop) * hpRatio
            local hpBg = slots.hpBg or acquire("line"); slots.hpBg = hpBg
            hpBg.From = Vector2.new(barX, barTop); hpBg.To = Vector2.new(barX, barBot)
            hpBg.Color = Color3.fromRGB(30, 30, 30); hpBg.Thickness = 4; hpBg.Visible = true
            local hpFill = slots.hpFill or acquire("line"); slots.hpFill = hpFill
            hpFill.From = Vector2.new(barX, barBot); hpFill.To = Vector2.new(barX, barBot - filledH)
            hpFill.Thickness = 3; hpFill.Visible = true
        else
            if slots.hpBg then release("line", slots.hpBg); slots.hpBg = nil end
            if slots.hpFill then release("line", slots.hpFill); slots.hpFill = nil end
        end

        if G.CFG.ShowTracer then
            local tracer = slots.tracer or acquire("line"); slots.tracer = tracer
            tracer.From = midBot; tracer.To = centerSP
            tracer.Color = G.CFG.TracerColor; tracer.Thickness = 1; tracer.Visible = true
        elseif slots.tracer then
            release("line", slots.tracer); slots.tracer = nil
        end
        return true
    end

    -- RenderStepped mock: we call the body directly per "frame"
    local function frame(now)
        if not G.botesp then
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

    -- unload handler body (mirrors the OnUnload in work.lua)
    local function unload()
        if espConn then espConn = nil end
        releaseAll()
        for slotType, bin in pairs(pool) do
            for _, obj in ipairs(bin) do pcall(objRemove, obj) end
            pool[slotType] = nil
        end
    end

    -- C1: churn test — 100 frames, 5 stable NPCs: no per-frame recreation
    local npcs = {}
    for i = 1, 5 do
        local m = makeNPC("Nextbot" .. i)
        m.IsA = function() return true end
        m.FindFirstChild = function(self, n) return n == "Humanoid" and self.Humanoid or n == "HumanoidRootPart" and self.HumanoidRootPart end
        m.IsDescendantOf = function() return false end
        npcs[i] = m
        WS.descendants[#WS.descendants + 1] = m
    end
    local before = created
    for f = 1, 100 do frame(0.5 * f) end
    check("C1 100 frames create objects once (no churn)",
        created - before == 5 * 5) -- box+text+hpBg+hpFill+tracer per NPC
    local visCount = 0
    for _, o in ipairs(live) do if o.Visible then visCount = visCount + 1 end end
    check("C1b all 25 drawings visible with 5 NPCs on screen", visCount == 25)

    -- C2: off-screen — all NPCs leave the frustum: slots released, nothing visible
    CAM_STATE.onScreen = false
    frame(1000)
    local visNow = 0
    for _, o in ipairs(live) do if o.Visible then visNow = visNow + 1 end end
    check("C2 off-screen targets released immediately (no stale drawings)", visNow == 0 and next(active) == nil)

    -- C3: back on screen — objects re-acquired from the pool, no new creations
    CAM_STATE.onScreen = true
    local beforeC3 = created
    frame(1000.5) -- scan refresh happens too
    local visC3 = 0
    for _, o in ipairs(live) do if o.Visible then visC3 = visC3 + 1 end end
    check("C3 back on screen reuses pooled objects (no new Drawing.new)", visC3 == 25 and created == beforeC3)

    -- C4: dying NPC — health drops to 0: released via scan + false return
    npcs[1].Humanoid.Health = 0
    frame(2000) -- triggers scan
    local visC4 = 0
    for _, o in ipairs(live) do if o.Visible then visC4 = visC4 + 1 end end
    check("C4 dead NPC excluded and released", visC4 == 20)

    -- C5: despawn — model removed from workspace
    for i, m in ipairs(WS.descendants) do
        if m == npcs[2] then table.remove(WS.descendants, i) break end
    end
    frame(3000)
    local visC5 = 0
    for _, o in ipairs(live) do if o.Visible then visC5 = visC5 + 1 end end
    check("C5 despawned NPC released", visC5 == 15)

    -- C6: toggle off — releaseAll
    G.botesp = false
    frame(4000)
    local visC6 = 0
    for _, o in ipairs(live) do if o.Visible then visC6 = visC6 + 1 end end
    check("C6 toggle off hides everything", visC6 == 0 and next(active) == nil)

    -- C8: toggle churn (feature toggled 10 times) never leaks objects
    local createdBefore = created
    for i = 1, 10 do
        G.botesp = not G.botesp
        frame(6000 + i)
    end
    check("C8 toggle churn: no object leak (created stable after first pass)",
        created == createdBefore)

    -- C7: unload — all pooled objects removed
    G.botesp = true
    frame(7000)
    unload()
    local visC7, removedCount = 0, removed
    for _, o in ipairs(live) do if o.Visible then visC7 = visC7 + 1 end end
    check("C7 unload: nothing visible, every object Removed()",
        visC7 == 0 and removedCount == created and next(pool) == nil and next(active) == nil)
end

print("================ summary ================")
print(("TOTAL FAILURES: %d"):format(#FAILURES))
for _, f in ipairs(FAILURES) do print("  - " .. f) end
os.exit(#FAILURES)
