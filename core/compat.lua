local WF = Warfront

WF.Compat = WF.Compat or {}
local Compat = WF.Compat

-- The Unreal Azeroth client answers with the 1.12 API: yes/no results are 1 or
-- nil, there are no C_* namespaces, and a trailing nil argument changes what
-- some client functions do. Everything Warfront needs in another shape is
-- rebuilt here. It lives in Compat.api only, never in _G, so other addons never
-- see it. Modules resolve client functions by name with Compat.Global(name).
local native = _G or getfenv(0)
local api = setmetatable({}, { __index = native })
Compat.api = api

-- No Battle.net friends and no layers on this client (docs of the features
-- that check these flags say what stays hidden without them).
Compat.BATTLE_NET = false
Compat.LAYERS = false

function Compat.Global(name)
  return api[name]
end

-- 1 and true are yes; nil, false and 0 are no.
local function Truth(value)
  return value ~= nil and value ~= false and value ~= 0
end
Compat.Truth = Truth

local function Native(name)
  local fn = native[name]
  if type(fn) == "function" then return fn end
  return nil
end

-- True on the Android client (api.isandroidclient_mobile_check).
function Compat.IsMobile()
  local fn = Native("IsAndroidClient")
  if not fn then return false end
  local ok, value = pcall(fn)
  return ok and Truth(value) or false
end

-- Yes/no functions as real booleans, with a fixed argument count.
for _, name in ipairs({ "UnitExists", "UnitIsPlayer", "UnitIsPVP", "UnitIsDeadOrGhost", "UnitIsVisible",
  "UnitIsConnected", "UnitAffectingCombat", "UnitInRaid", "UnitInParty" }) do
  local fn = Native(name)
  if fn then api[name] = function(unit) return Truth(fn(unit)) end end
end
for _, name in ipairs({ "IsMounted", "IsStealthed", "IsInGuild", "IsFishingLoot", "InCombatLockdown" }) do
  local fn = Native(name)
  if fn then api[name] = function() return Truth(fn()) end end
end
for _, name in ipairs({ "UnitName", "UnitClass", "UnitRace", "UnitLevel", "UnitFactionGroup", "UnitGUID" }) do
  local fn = Native(name)
  if fn then api[name] = function(unit) return fn(unit) end end
end

api.UnitNameUnmodified = api.UnitName

if Native("UnitIsUnit") then
  api.UnitIsUnit = function(a, b) return Truth(native.UnitIsUnit(a, b)) end
end

if Native("IsInInstance") then
  api.IsInInstance = function()
    local inside, kind = native.IsInInstance()
    return Truth(inside), kind
  end
end

-- Groups ------------------------------------------------------------------------

api.IsInRaid = function()
  local count = Native("GetNumRaidMembers") and native.GetNumRaidMembers() or 0
  return (tonumber(count) or 0) > 0
end

api.IsInGroup = function()
  local count = Native("GetNumPartyMembers") and native.GetNumPartyMembers() or 0
  return (tonumber(count) or 0) > 0 or api.IsInRaid()
end

api.UnitIsGroupLeader = function(unit)
  if unit == "player" then return Native("IsPartyLeader") and Truth(native.IsPartyLeader()) or false end
  return Native("UnitIsPartyLeader") and Truth(native.UnitIsPartyLeader(unit)) or false
end

api.C_PartyInfo = {
  InviteUnit = function(name)
    if type(name) == "string" and name ~= "" and Native("InviteByName") then native.InviteByName(name) end
  end,
  LeaveParty = function() if Native("LeaveParty") then native.LeaveParty() end end,
}

api.C_FriendList = {
  IsIgnored = function(name)
    if type(name) ~= "string" or not Native("GetNumIgnores") or not Native("GetIgnoreName") then return false end
    name = string.lower(name)
    for index = 1, tonumber(native.GetNumIgnores()) or 0 do
      local ignored = native.GetIgnoreName(index)
      if type(ignored) == "string" and string.lower(ignored) == name then return true end
    end
    return false
  end,
}

-- Clock and timers ------------------------------------------------------------------

api.GetServerTime = function()
  return Native("time") and native.time() or 0
end

-- One driver for every delayed call. Its parent is WorldFrame: the fullscreen
-- map hides UIParent, which would stop it.
local timers = { list = {} }

function timers.Tick()
  local now = native.GetTime()
  local list = timers.list
  timers.list = {}
  for index = 1, #list do
    local timer = list[index]
    if not timer.cancelled then
      if now >= timer.at then
        if timer.every then
          timer.at = now + timer.every
          timers.list[#timers.list + 1] = timer
        end
        local ok, err = pcall(timer.run, timer)
        if not ok and WF.RecordError then WF.RecordError("timer", err) end
      else
        timers.list[#timers.list + 1] = timer
      end
    end
  end
  if #timers.list == 0 then timers.frame:Hide() end
end

function timers.Add(seconds, run, every)
  if type(run) ~= "function" or not Native("CreateFrame") or not Native("GetTime") then return nil end
  if not timers.frame then
    timers.frame = native.CreateFrame("Frame", "WarfrontTimers", native.WorldFrame or native.UIParent)
    timers.frame:SetScript("OnUpdate", timers.Tick)
  end
  seconds = math.max(0, tonumber(seconds) or 0)
  local timer = { at = native.GetTime() + seconds, run = run, every = every and seconds or nil }
  function timer:Cancel() self.cancelled = true end
  timers.list[#timers.list + 1] = timer
  timers.frame:Show()
  return timer
end

api.C_Timer = {
  After = function(seconds, run) timers.Add(seconds, function() run() end) end,
  NewTicker = function(seconds, run) return timers.Add(seconds, run, true) end,
}

-- Realm and client -------------------------------------------------------------------

-- Which shared map a realm plays (core/ruleset.lua): a region number and a
-- ruleset record, the two halves of the saved bucket key "<region>:<SCOPE>". The
-- client names neither, so known realms are listed. Any other realm gets a
-- region of its own from its name: two realms never mix their data.
local REALMS = {
  emberveil = { region = 1, record = 15 },
}
Compat.REALMS = REALMS

local function RealmName()
  local name = Native("GetRealmName") and native.GetRealmName() or nil
  if type(name) ~= "string" or name == "" then return nil end
  return name
end

function Compat.Realm()
  local name = RealmName()
  if not name then return nil end
  local key = string.lower(name)
  local known = REALMS[key]
  if not known then
    local hash = 0
    for index = 1, #key do hash = (hash * 31 + string.byte(key, index)) % 900 end
    known = { region = 100 + hash, record = 15 }
    REALMS[key] = known
  end
  return known
end

api.C_GameRules = {
  GetCurrentGameModeRecordID = function()
    local realm = Compat.Realm()
    return realm and realm.record or nil
  end,
}
api.GetCurrentRegion = function()
  local realm = Compat.Realm()
  return realm and realm.region or nil
end
api.GetCurrentRegionName = RealmName
api.GetNormalizedRealmName = function()
  local name = RealmName()
  return name and (string.gsub(name, "[%s%-']", "")) or nil
end

-- version, build, date and interface, as the rest of the addon reads them. The
-- client answers seven values: product, build kind, "1.12.1", 5875, date,
-- client version, platform.
api.GetBuildInfo = function()
  if not Native("GetBuildInfo") then return nil end
  local _, _, version, number, date, client = native.GetBuildInfo()
  return version, client or number, date, 11200
end

-- Sounds ---------------------------------------------------------------------------------

local SOUNDS = { RAID_WARNING = "RaidWarning", INVITE = "igPlayerInvite", CLICK = "igMainMenuOptionCheckBoxOn" }

-- PlaySound takes a SoundEntries name here; unknown names are silent.
function Compat.PlaySound(kind)
  local name = SOUNDS[kind]
  if name and Native("PlaySound") then pcall(native.PlaySound, name) end
end

-- Map --------------------------------------------------------------------------------------

-- Every map by a stable number (the uiMapIDs of later clients, so that zone
-- keys keep one spelling everywhere): the zone key, its continent, and the 1.12
-- WorldMapArea rectangle in yards: west edge, north edge, width, height.
-- Continent 1 is Kalimdor, 2 the Eastern Kingdoms, as GetCurrentMapContinent.
local WORLD, KALIMDOR, KINGDOMS = 947, 1414, 1415
local ZONES = {
  [KALIMDOR] = { "Kalimdor", 1, 17066.6, 12799.9, 36799.81, 24533.2 },
  [KINGDOMS] = { "Azeroth", 2, 16000, 7466.6, 35199.9, 23466.6 },
  [1411] = { "Durotar", 1, -1962.5, 1808.33, 5287.5, 3525 },
  [1412] = { "Mulgore", 1, 2047.92, -272.92, 5137.5, 3425 },
  [1413] = { "Barrens", 1, 2622.92, 1612.5, 10133.33, 6756.25 },
  [1416] = { "Alterac", 2, 783.33, 1500, 2800, 1866.67 },
  [1417] = { "Arathi", 2, -866.67, -133.33, 3600, 2400 },
  [1418] = { "Badlands", 2, -2079.17, -5889.58, 2487.5, 1658.33 },
  [1419] = { "BlastedLands", 2, -1241.67, -10566.67, 3350, 2233.33 },
  [1420] = { "Tirisfal", 2, 3033.33, 3837.5, 4518.75, 3012.5 },
  [1421] = { "Silverpine", 2, 3450, 1666.67, 4200, 2800 },
  [1422] = { "WesternPlaguelands", 2, 416.67, 3366.67, 4300, 2866.67 },
  [1423] = { "EasternPlaguelands", 2, -2185.42, 3800, 3870.83, 2581.25 },
  [1424] = { "Hilsbrad", 2, 1066.67, 400, 3200, 2133.33 },
  [1425] = { "Hinterlands", 2, -1575, 1466.67, 3850, 2566.67 },
  [1426] = { "DunMorogh", 2, 1802.08, -3877.08, 4925, 3283.33 },
  [1427] = { "SearingGorge", 2, -322.92, -6100, 2231.25, 1487.5 },
  [1428] = { "BurningSteppes", 2, -266.67, -7031.25, 2929.17, 1952.08 },
  [1429] = { "Elwynn", 2, 1535.42, -7939.58, 3470.83, 2314.58 },
  [1430] = { "DeadwindPass", 2, -833.33, -9866.67, 2500, 1666.67 },
  [1431] = { "Duskwood", 2, 833.33, -9716.67, 2700, 1800 },
  [1432] = { "LochModan", 2, -1993.75, -4487.5, 2758.33, 1839.58 },
  [1433] = { "Redridge", 2, -1570.83, -8575, 2170.83, 1447.92 },
  [1434] = { "Stranglethorn", 2, 2220.83, -11168.75, 6381.25, 4254.17 },
  [1435] = { "SwampOfSorrows", 2, -2222.92, -9620.83, 2293.75, 1529.17 },
  [1436] = { "Westfall", 2, 3016.67, -9400, 3500, 2333.33 },
  [1437] = { "Wetlands", 2, -389.58, -2147.92, 4135.42, 2756.25 },
  [1438] = { "Teldrassil", 1, 3814.58, 11831.25, 5091.67, 3393.75 },
  [1439] = { "Darkshore", 1, 2941.67, 8333.33, 6550, 4366.67 },
  [1440] = { "Ashenvale", 1, 1700, 4672.92, 5766.67, 3843.75 },
  [1441] = { "ThousandNeedles", 1, -433.33, -3966.67, 4400, 2933.33 },
  [1442] = { "StonetalonMountains", 1, 3245.83, 2916.67, 4883.33, 3256.25 },
  [1443] = { "Desolace", 1, 4233.33, 452.08, 4495.83, 2997.92 },
  [1444] = { "Feralas", 1, 5441.67, -2366.67, 6950, 4633.33 },
  [1445] = { "Dustwallow", 1, -975, -2033.33, 5250, 3500 },
  [1446] = { "Tanaris", 1, -218.75, -5875, 6900, 4600 },
  [1447] = { "Aszhara", 1, -3277.08, 5341.67, 5070.83, 3381.25 },
  [1448] = { "Felwood", 1, 1641.67, 7133.33, 5750, 3833.33 },
  [1449] = { "UngoroCrater", 1, 533.33, -5966.67, 3700, 2466.67 },
  [1450] = { "Moonglade", 1, -1381.25, 8491.67, 2308.33, 1539.58 },
  [1451] = { "Silithus", 1, 2537.5, -5958.33, 3483.33, 2322.92 },
  [1452] = { "Winterspring", 1, -316.67, 8533.33, 7100, 4733.33 },
  [1453] = { "StormwindCity", 2, 1380.97, -8278.85, 1344.27, 896.36 },
  [1454] = { "Orgrimmar", 1, -3680.60, 2273.88, 1402.61, 935.42 },
  [1455] = { "Ironforge", 2, -713.59, -4569.24, 790.63, 527.61 },
  [1456] = { "ThunderBluff", 1, 516.67, -850, 1043.75, 695.83 },
  [1457] = { "Darnassus", 1, 2938.36, 10238.32, 1058.33, 705.71 },
  [1458] = { "Undercity", 2, 873.19, 1877.95, 959.38, 640.11 },
}

-- The client's own file name -> our zone key, where they differ.
local MAP_ALIASES = { Stormwind = "StormwindCity", Ogrimmar = "Orgrimmar", Darnassis = "Darnassus" }

local MAP_KEYS = { [WORLD] = "World" }
local MAP_IDS = { World = WORLD }
for mapID, zone in pairs(ZONES) do
  MAP_KEYS[mapID] = zone[1]
  MAP_IDS[zone[1]] = mapID
end
Compat.MAP_KEYS = MAP_KEYS

-- A slow map transition can interrupt updates without closing the map
-- (map.worldmap_tick_timeout_misreads_slow_transition).
local mapWatcher
local mapShown = false

function Compat.WorldMapShown()
  if not mapWatcher then
    local map = native.WorldMapFrame
    if not map then return false end
    mapWatcher = native.CreateFrame("Frame", nil, map)
    mapWatcher:SetScript("OnShow", function() mapShown = true end)
    mapWatcher:SetScript("OnHide", function() mapShown = false end)
    -- Initialize if the map was already open when the watcher was created.
    mapWatcher:SetScript("OnUpdate", function()
      mapShown = true
      mapWatcher:SetScript("OnUpdate", nil)
    end)
  end
  return mapShown
end

local function ViewedKey()
  local name = native.GetMapInfo()
  if type(name) == "string" and name ~= "" then return MAP_ALIASES[name] or name end
  return nil
end

-- The viewed map's key. The client names no file on the world map; it also
-- names none before the map was ever set, so "World" needs an open map.
api.GetMapInfo = function()
  local key = ViewedKey()
  if key then return key end
  if Compat.WorldMapShown() and native.GetCurrentMapContinent() == 0 then return "World" end
  return nil
end

-- The number of the map the open world map shows, or nil while it is closed.
function Compat.DisplayedMapID()
  if not Compat.WorldMapShown() then return nil end
  if native.GetCurrentMapZone() == 0 then
    local continent = native.GetCurrentMapContinent()
    return continent == 1 and KALIMDOR or continent == 2 and KINGDOMS or continent == 0 and WORLD or nil
  end
  local key = ViewedKey()
  return key and MAP_IDS[key] or nil
end

-- The player's own zone and position, 0..1. The client has one current map and
-- gives the position on it: a closed map is set back to the player's zone after
-- a zone change and after the player browsed, and while the open map shows
-- another zone the last reading stands until the player moves, then for as long
-- as the player can still be there (a few seconds).
local own = { stale = true, nextSet = 0 }
local BROWSE_SECONDS = 5

-- IsPlayerMoving only knows the keys and the stick. Without it, nobody stands still.
local function StandsStill()
  local moving, running, taxi = Native("IsPlayerMoving"), Native("IsAutoRunning"), Native("UnitOnTaxi")
  return moving ~= nil and not Truth(moving()) and not (running and Truth(running()))
    and not (taxi and Truth(taxi("player")))
end

function Compat.GetPlayerZonePosition()
  if not Native("GetPlayerMapPosition") or not Native("GetMapInfo") then return nil end
  local now = WF.Now()
  local open = Compat.WorldMapShown()
  if own.open and not open then own.stale = true end
  own.open = open
  if not open and own.stale and now >= own.nextSet then
    own.stale = false
    own.nextSet = now + 2
    native.SetMapToCurrentZone()
  end
  local key = native.GetCurrentMapZone() ~= 0 and ViewedKey() or nil
  local x, y = 0, 0
  if key then x, y = native.GetPlayerMapPosition("player") end
  if type(x) == "number" and type(y) == "number" and (x ~= 0 or y ~= 0) then
    own.key, own.x, own.y, own.at, own.moved = key, x, y, now, false
    return key, x, y
  end
  if open then
    if not own.key then return nil end
    if not own.moved and StandsStill() then own.at = now else own.moved = true end
    if now - own.at <= BROWSE_SECONDS then return own.key, own.x, own.y end
    return nil
  end
  -- Not on the current map: a zone change the events missed, or an instance.
  own.stale = true
  if api.IsInInstance and api.IsInInstance() then own.nextSet = math.max(own.nextSet, now + 30) end
  return nil
end

if WF.RegisterEvent then
  local function Stale() own.stale, own.nextSet, own.moved = true, 0, true end
  WF.RegisterEvent("ZONE_CHANGED_NEW_AREA", Stale)
  WF.RegisterEvent("PLAYER_ENTERING_WORLD", Stale)
end

-- World yards -> the world map of both continents. GetWorldLocMapPosition gives
-- the place of a point there; its argument order is undocumented, so it is
-- accepted only when Teldrassil lies above Tanaris and Tirisfal above
-- Stranglethorn (the check UnrealQuest confirmed in game, 2026-12-07). The
-- projection is linear: two points give each continent's rectangle.
local worldRects

local function Centre(mapID)
  local zone = ZONES[mapID]
  return zone[4] - zone[6] / 2, zone[3] - zone[5] / 2
end

local function WorldRect(continentID, northID, southID, clientMap, swapped)
  local function Project(mapID)
    local north, west = Centre(mapID)
    if swapped then return native.GetWorldLocMapPosition(clientMap, west, north) end
    return native.GetWorldLocMapPosition(clientMap, north, west)
  end
  local nu, nv = Project(northID)
  local su, sv = Project(southID)
  for _, value in pairs({ nu or 0, nv or 0, su or 0, sv or 0 }) do
    if type(value) ~= "number" or value <= 0 or value >= 1 then return nil end
  end
  if sv - nv <= math.abs(su - nu) then return nil end
  local northYards, westYards = Centre(northID)
  local southYards = Centre(southID)
  -- The map keeps its 3:2 shape, so one scale serves both axes.
  local perYard = (sv - nv) / (northYards - southYards)
  local perYardU = perYard * 2 / 3
  local continent = ZONES[continentID]
  local left = nu - (continent[3] - westYards) * perYardU
  local top = nv - (continent[4] - northYards) * perYard
  return { left, left + continent[5] * perYardU, top, top + continent[6] * perYard }, nu
end

local function WorldRects()
  if worldRects then return worldRects end
  if not Native("GetWorldLocMapPosition") then return nil end
  for _, swapped in ipairs({ false, true }) do
    local kalimdor, west = WorldRect(KALIMDOR, 1438, 1446, 1, swapped)
    local kingdoms, east = WorldRect(KINGDOMS, 1420, 1434, 0, swapped)
    if kalimdor and kingdoms and west < east then
      worldRects = { [KALIMDOR] = kalimdor, [KINGDOMS] = kingdoms }
      return worldRects
    end
  end
  return nil
end

local C_Map = {}
api.C_Map = C_Map

function C_Map.GetBestMapForUnit(unit)
  if unit ~= "player" then return nil end
  local key = Compat.GetPlayerZonePosition()
  return key and MAP_IDS[key] or nil
end

function C_Map.GetPlayerMapPosition(mapID, unit)
  if unit ~= "player" then return nil end
  local key, x, y = Compat.GetPlayerZonePosition()
  if not key or MAP_IDS[key] ~= mapID then return nil end
  return { x = x, y = y }
end

-- mapType: 1 world, 2 continent, 3 zone.
function C_Map.GetMapInfo(mapID)
  if mapID == WORLD then return { mapID = WORLD, name = "World", mapType = 1, parentMapID = 0 } end
  local zone = ZONES[mapID]
  if not zone then return nil end
  if mapID == KALIMDOR or mapID == KINGDOMS then
    return { mapID = mapID, name = zone[1], mapType = 2, parentMapID = WORLD }
  end
  return { mapID = mapID, name = zone[1], mapType = 3, parentMapID = zone[2] == 1 and KALIMDOR or KINGDOMS }
end

function C_Map.GetMapWorldSize(mapID)
  local zone = ZONES[mapID]
  if zone then return zone[5], zone[6] end
  return nil
end

-- left, right, top, bottom of a map on a map that contains it, 0..1.
function C_Map.GetMapRectOnMap(mapID, topMapID)
  local zone, top = ZONES[mapID], ZONES[topMapID]
  if mapID == topMapID then return 0, 1, 0, 1 end
  if not zone then return nil end
  if top then
    if zone[2] ~= top[2] or (topMapID ~= KALIMDOR and topMapID ~= KINGDOMS) then return nil end
    local left, above = (top[3] - zone[3]) / top[5], (top[4] - zone[4]) / top[6]
    return left, left + zone[5] / top[5], above, above + zone[6] / top[6]
  end
  if topMapID ~= WORLD then return nil end
  local continentID = zone[2] == 1 and KALIMDOR or KINGDOMS
  local rect = WorldRects()
  rect = rect and rect[continentID]
  if not rect then return nil end
  local left, right, above, below = C_Map.GetMapRectOnMap(mapID, continentID)
  local width, height = rect[2] - rect[1], rect[4] - rect[3]
  return rect[1] + left * width, rect[1] + right * width, rect[3] + above * height, rect[3] + below * height
end

-- Every map beneath this one.
function C_Map.GetMapChildrenInfo(mapID)
  local children = {}
  local top = ZONES[mapID]
  for id, zone in pairs(ZONES) do
    local inside = mapID == WORLD
    if top and (mapID == KALIMDOR or mapID == KINGDOMS) then inside = id ~= mapID and zone[2] == top[2] end
    if inside then children[#children + 1] = { mapID = id, name = zone[1] } end
  end
  return children
end

-- The frame map art and pins hang on. The client's own pins are its children.
function Compat.GetWorldMapCanvas()
  return native.WorldMapButton or native.WorldMapDetailFrame
end

-- unrealMap's marker layer (its MapMarkers.lua): a frame with the canvas's size,
-- place and scale that is hidden, and not moved, while the map is dragged or
-- zoomed; the hooks tell when to prepare the drawings again. Drawings on the
-- canvas itself are laid out again on every frame of a move, hidden or not.
-- nil without such an unrealMap, or before the map exists.
function Compat.MarkerLayer(hooks)
  local map = native.unrealMap
  local window = type(map) == "table" and map.MapWindow
  if type(window) ~= "table" or type(window.MarkerLayer) ~= "function" then return nil end
  local ok, layer = pcall(window.MarkerLayer, "unrealWarfront", hooks)
  return ok and layer or nil
end

-- The part of the world map on screen. unrealUI and unrealMap zoom the map by
-- scaling its canvas, and nothing clips what lies outside their window, so
-- every drawing crops itself. Returns the zoom, the window's left, top, right
-- and bottom as shares of the canvas, and a number that changes on every move.
-- 1, 0, 0, 1, 1, 0 without such an addon.
function Compat.MapView()
  local ui, map = native.UnrealUI, native.unrealMap
  local window = type(map) == "table" and map.MapWindow
  local state, part
  if type(ui) == "table" and type(ui.WorldMapZoomState) == "function"
      and type(ui.WorldMapZoomWindow) == "function" then
    state, part = ui.WorldMapZoomState, ui.WorldMapZoomWindow
  elseif type(window) == "table" and type(window.ZoomState) == "function"
      and type(window.ZoomWindow) == "function" then
    state, part = window.ZoomState, window.ZoomWindow
  end
  if not state then return 1, 0, 0, 1, 1, 0 end
  local ok, zoom, _, move = pcall(state)
  if not ok then return 1, 0, 0, 1, 1, 0 end
  move = type(move) == "number" and move or 0
  if type(zoom) ~= "number" or zoom <= 1 then return 1, 0, 0, 1, 1, move end
  local partOk, left, top, right, bottom = pcall(part)
  if not partOk or type(left) ~= "number" or type(top) ~= "number"
      or type(right) ~= "number" or type(bottom) ~= "number" then
    return 1, 0, 0, 1, 1, move
  end
  return zoom, left, top, right, bottom, move
end

-- unrealMap's seamless map with the markers of every zone on screen: its window (left,
-- top, right, bottom, as shares of the shown zone's canvas and so reaching outside
-- 0..1) and the real zoom, below 1 too. nil when only the shown zone has its markers.
function Compat.ZonesWindow()
  local map = native.unrealMap
  local window = type(map) == "table" and map.MapWindow
  if type(window) ~= "table" or type(window.SeamlessMarkers) ~= "function"
      or type(window.SeamlessBox) ~= "function" then return nil end
  local ok, left, top, right, bottom, zoom = pcall(window.SeamlessMarkers)
  if not ok or type(left) ~= "number" or type(top) ~= "number" or type(right) ~= "number"
      or type(bottom) ~= "number" or type(zoom) ~= "number" or zoom <= 0 then return nil end
  return left, top, right, bottom, zoom
end

-- The rectangle of a zone (uiMapID) on that canvas: left, top, width, height, or nil.
function Compat.ZoneBox(mapID)
  local zone = ZONES[mapID]
  if not zone then return nil end
  local ok, left, top, width, height = pcall(native.unrealMap.MapWindow.SeamlessBox,
    zone[2] == 1 and 1 or 0, zone[3], zone[4], zone[5], zone[6])
  if not ok or type(left) ~= "number" or type(top) ~= "number" then return nil end
  return left, top, width, height
end

-- unrealMap's seamless map: the client still shows one zone, drawn at `scale` (below 1
-- once zoomed out past it) with both continents around it. Returns
-- scale, the window (left, top, right, bottom) and the two continent maps'
-- rectangles (left, top, width, height), all as shares of the zone's canvas and
-- so reaching outside 0..1. nil on any other map.
local ATLAS_CONTINENTS = { azeroth = { 0, KINGDOMS }, kalimdor = { 1, KALIMDOR } }

local function ReadWideMap(map, window, scale)
  local state = window.zoomState
  local left, top = window.ZoomToCanvas(0, 0)
  local right, bottom = window.ZoomToCanvas(1, 1)
  -- The zone's corner in atlas pixels, and its canvas units per atlas pixel.
  local originX, originY, unitsX, unitsY = window.AtlasFrame(map.GetActiveMap())
  local places = {}
  for key, continent in pairs(ATLAS_CONTINENTS) do
    local zone = ZONES[continent[2]]
    local x0, y0 = window.AtlasFromYards(continent[1], -zone[3], -zone[4])
    local x1, y1 = window.AtlasFromYards(continent[1], zone[5] - zone[3], zone[6] - zone[4])
    places[key] = {
      (x0 - originX) * unitsX / state.width, (y0 - originY) * unitsY / state.height,
      (x1 - x0) * unitsX / state.width, (y1 - y0) * unitsY / state.height,
    }
  end
  return { scale = scale, left = left, top = top, right = right, bottom = bottom, places = places }
end

function Compat.WideMap()
  local map = native.unrealMap
  local window = type(map) == "table" and map.MapWindow
  if type(window) ~= "table" or type(window.ZoomScale) ~= "function" then return nil end
  local ok, scale = pcall(window.ZoomScale)
  if not ok or type(scale) ~= "number" or scale <= 0 then return nil end
  -- From 1 on, any map is drawn so: only the seamless one has the continents around it.
  if scale >= 1 and not Compat.SeamlessScale() then return nil end
  local readOk, wide = pcall(ReadWideMap, map, window, scale)
  return readOk and wide or nil
end

-- How large unrealMap's seamless map draws the shown zone, below 1 too (MapView never
-- answers less than 1). nil on any other map.
function Compat.SeamlessScale()
  local map = native.unrealMap
  local window = type(map) == "table" and map.MapWindow
  if type(window) ~= "table" or type(window.ZoomScale) ~= "function"
      or type(map.GetSeamlessEnabled) ~= "function" then return nil end
  local ok, on = pcall(map.GetSeamlessEnabled)
  if not ok or not on then return nil end
  local scaleOk, scale = pcall(window.ZoomScale)
  return scaleOk and type(scale) == "number" and scale > 0 and scale or nil
end

-- The size unrealMap's seamless map gives other addons' icons, 1 being their own: less
-- the more ground it shows. 1 on any other map, or without that call.
function Compat.SeamlessIconScale()
  local map = native.unrealMap
  local window = type(map) == "table" and map.MapWindow
  if type(window) ~= "table" or type(window.SeamlessIconScale) ~= "function" then return 1 end
  local ok, scale = pcall(window.SeamlessIconScale)
  return ok and type(scale) == "number" and scale > 0 and scale or 1
end

-- The call that adds a switch to the layers menu of unrealMap's mobile world
-- map (or of unrealUI's port of it). nil on desktop and before the map's
-- first show builds that map.
function Compat.MobileMapAddLayer()
  local map, port = native.unrealMap, native.UnrealUIMobile
  local window
  if type(map) == "table" then window = map.MapWindow
  elseif type(port) == "table" then window = port.mapWindow end
  if type(window) ~= "table" or type(window.MobileHost) ~= "function" then return nil end
  local ok, host = pcall(window.MobileHost)
  if not ok or type(host) ~= "table" or type(window.MobileAddLayer) ~= "function" then return nil end
  return window.MobileAddLayer
end

-- The call that adds a switch to unrealQuest's Filters menu in the world map's
-- header (desktop), with the same spec as the mobile layers menu. nil without
-- unrealQuest, or until its button stands.
function Compat.QuestFilterAddLayer()
  local quest = native.UnrealQuest
  if type(quest) ~= "table" or type(quest.GetModule) ~= "function" then return nil end
  local ok, menu = pcall(quest.GetModule, quest, "MapFilterMenu")
  if not ok or type(menu) ~= "table" or type(menu.AddLayer) ~= "function"
      or type(menu.IsActive) ~= "function" then return nil end
  local active, on = pcall(menu.IsActive, menu)
  if not active or not on then return nil end
  return function(spec) return menu:AddLayer(spec) end
end

-- The settings window Warfront adds its pages to: unrealUI's, or else the one
-- the Unreal addons share (UnrealSettings), when it offers the calls Warfront
-- needs to add pages and to open one. Looked up on every call: the load order
-- of the addons is never assumed. The second value is true for the shared one.
-- nil without either.
function Compat.SettingsHost()
  for _, name in ipairs({ "UnrealUI", "UnrealSettings" }) do
    local ui = native[name]
    if type(ui) == "table" and type(ui.RegisterSettingsGroup) == "function"
        and type(ui.RegisterSettingsTab) == "function"
        and type(ui.OpenSettingsPage) == "function" then
      return ui, name == "UnrealSettings"
    end
  end
  return nil
end

-- The settings windows of the other Unreal addons that are installed, each
-- with the call its own button makes. Looked up on every call.
function Compat.SiblingSettings()
  local list = {}
  local quest = native.UnrealQuest
  if type(quest) == "table" and type(quest.GetModule) == "function" then
    local ok, settings = pcall(quest.GetModule, quest, "Settings")
    if ok and type(settings) == "table" and type(settings.Open) == "function" then
      list[#list + 1] = { name = "Unreal Quest", open = function() settings:Open() end }
    end
  end
  local map = native.unrealMapSettings
  if type(map) == "table" and type(map.Open) == "function" then
    list[#list + 1] = { name = "Unreal Map", open = function() map.Open() end }
  end
  local home = native.UnrealHomefront
  if type(home) == "table" and type(home.OpenSettings) == "function" then
    list[#list + 1] = { name = "Unreal Homefront", open = function() home.OpenSettings() end }
  end
  return list
end

-- unrealUI's touch settings window on the mobile client: the table of what it
-- lists (UnrealUIMobile.settingsData) and the window itself. Looked up on every
-- call. nil without it or when the data lacks the calls Warfront adds a
-- category with.
function Compat.MobileSettings()
  local port = native.UnrealUIMobile
  local data = type(port) == "table" and port.settingsData
  if type(data) ~= "table" or type(data.Categories) ~= "function"
      or type(data.UL) ~= "function" or type(data.PAGE_CATEGORY) ~= "table" then
    return nil
  end
  return data, port.settingsWindow
end

local guardedHudMover

-- The mover has a full-screen touch catcher above the mobile Warfront window.
function Compat.BlockMobileHudMove(window)
  local port = native.UnrealUIMobile
  local quickActions = type(port) == "table" and port.quickActions
  local mover = type(quickActions) == "table" and quickActions.mover
  if type(mover) ~= "table" or type(mover.Begin) ~= "function" or type(mover.Finish) ~= "function" then
    return
  end
  if guardedHudMover ~= mover then
    local begin = mover.Begin
    mover.Begin = function(...)
      if not window:IsVisible() then return begin(...) end
    end
    guardedHudMover = mover
  end
  mover.press = nil
  pcall(mover.Finish)
end

-- GameTooltip never shows over the open map; its own tooltip does.
function Compat.MapTooltip()
  if Compat.WorldMapShown() and native.WorldMapTooltip then return native.WorldMapTooltip end
  return native.GameTooltip
end
