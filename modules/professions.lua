local WF = Warfront

-- Profession rewards (decision 0099): small personal resources for gathering
-- outside POIs. Local to the character, nothing travels on the wire.
--   * Mining and herbs: an ore, stone or herb in an opened loot window that is
--     not a corpse's. The client names no loot source, so the place stands in
--     for the node: one reward per place and 5 minutes.
--   * Fishing: IsFishingLoot with a fish in the loot, one reward per catch.
--   * Cooking: the client's own "you create" loot line while the Cooking window
--     is open.
-- Items are known by their 1.12 ids: the client's item classes tell neither
-- ores nor herbs apart. Every reward goes through Economy:Add, which applies
-- the caps. Not measured in game yet.
local Professions = { seen = {}, seenCount = 0, windowOpen = false, rewarded = 0 }
WF.Professions = Professions

local REWARDS = {
  ore = { resource = "gold", amount = 5, name = "gold" },
  herb = { resource = "wood", amount = 5, name = "wood" },
  fish = { resource = "food", amount = 3, name = "food" },
  dish = { resource = "food", amount = 5, name = "food" },
}
Professions.REWARDS = REWARDS

local KINDS = {
  ore = { 2770, 2771, 2772, 2775, 2776, 3858, 7911, 10620, 11370, 2835, 2836, 2838, 7912, 12365 },
  herb = { 765, 785, 2447, 2449, 2450, 2452, 2453, 3355, 3356, 3357, 3358, 3369, 3818, 3819, 3820, 3821, 4625, 8831,
    8836, 8838, 8839, 8845, 8846, 13463, 13464, 13465, 13466, 13467, 13468 },
  fish = { 4603, 6289, 6291, 6303, 6308, 6317, 6358, 6359, 6361, 6362, 8365, 13422, 13754, 13755, 13756, 13758, 13759,
    13760, 13888, 13889, 13893, 21071, 21153 },
}
local KIND_OF = {}
for kind, ids in pairs(KINDS) do for _, id in ipairs(ids) do KIND_OF[id] = kind end end
-- The name of the Cooking skill in every client language.
local COOKING = { ["Cooking"] = true, ["Cuisine"] = true, ["Kochkunst"] = true, ["Cocina"] = true,
  ["Кулинария"] = true, ["烹饪"] = true, ["烹飪"] = true, ["요리"] = true }
-- A loot window can open more than once per loot. A node is rewarded once however
-- many times it is mined; a catch once within a moment.
local NODE_WINDOW, FISH_WINDOW = 300, 2
local MAX_SEEN = 64

local function Global(name)
  if getglobal then return getglobal(name) end
  return _G and _G[name] or nil
end

local function Now()
  local now = WF.Now and WF.Now() or 0
  return type(now) == "number" and now or 0
end

local function Call(name, ...)
  local fn = Global(name)
  if type(fn) ~= "function" then return false end
  return pcall(fn, ...)
end

-- A value the client hides from addons: never compare or index it.
local function Secret(value)
  local fn = Global("issecretvalue")
  return type(fn) == "function" and fn(value) and true or false
end

-- "ore", "herb" or "fish" of an item link, or nil.
local function ItemKind(link)
  if type(link) ~= "string" then return nil end
  local _, _, id = string.find(link, "item:(%d+)")
  return id and KIND_OF[tonumber(id)] or nil
end

-- The place the player stands at, to about a step, or nil.
local function Place()
  local read, x, y = Call("GetPlayerMapPosition", "player")
  if not read or type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return nil end
  local zoned, zone = Call("GetRealZoneText")
  return (zoned and tostring(zone) or "") .. ":" .. math.floor(x * 200 + 0.5) .. ":" .. math.floor(y * 200 + 0.5)
end

-- Remembers key for window seconds; false when it is still remembered.
function Professions:Mark(key, window, now)
  for other, expires in pairs(self.seen) do
    if expires <= now then
      self.seen[other] = nil
      self.seenCount = self.seenCount - 1
    end
  end
  if self.seen[key] then return false end
  if self.seenCount >= MAX_SEEN then return false end
  self.seen[key] = now + window
  self.seenCount = self.seenCount + 1
  return true
end

function Professions:Credit(kind, count)
  local reward = REWARDS[kind]
  if not reward or not WF.Economy then return 0 end
  local added = WF.Economy:Add(reward.resource, reward.amount * (count or 1))
  if added > 0 then
    self.rewarded = self.rewarded + added
    if WF.Print then WF.Print("+" .. added .. " " .. reward.name) end
    if WF.ScoreFloat then pcall(WF.ScoreFloat.Gathered, WF.ScoreFloat, reward.resource, added) end
  end
  return added
end

local function Supported()
  return not WF.Ruleset or WF.Ruleset:Supported()
end

function Professions:OnLootReady(now)
  if not Supported() then return end
  local counted, slots = Call("GetNumLootItems")
  if not counted or type(slots) ~= "number" or slots < 1 then return end
  local isFishing, fishing = Call("IsFishingLoot")
  fishing = isFishing and fishing and true or false
  local known, corpse = Call("UnitIsDead", "target")
  corpse = known and corpse and true or false
  local found = {}
  for slot = 1, slots do
    local linked, link = Call("GetLootSlotLink", slot)
    local kind = linked and ItemKind(link)
    if kind then found[kind] = true end
  end
  if fishing then
    if found.fish and self:Mark("fish", FISH_WINDOW, now) then self:Credit("fish", 1) end
    return
  end
  if corpse then return end
  local kind = found.ore and "ore" or (found.herb and "herb")
  if not kind then return end
  local place = Place()
  if self:Mark(kind .. (place or ""), place and NODE_WINDOW or FISH_WINDOW, now) then self:Credit(kind, 1) end
end

-- A client format string ("You create: %s.") as a Lua pattern, in any language.
local function FormatPattern(format)
  if type(format) ~= "string" then return nil end
  local pattern = string.gsub(format, "([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  pattern = string.gsub(pattern, "%%s", "(.+)")
  pattern = string.gsub(pattern, "%%d", "(%%d+)")
  return "^" .. pattern .. "$"
end
Professions.FormatPattern = FormatPattern

-- The item link and count of a "you create" line, or nil.
function Professions.ParseCreated(text)
  local pattern = FormatPattern(Global("LOOT_ITEM_CREATED_SELF_MULTIPLE"))
  if pattern then
    local ok, link, count = pcall(string.match, text, pattern)
    if ok and link and tonumber(count) then return link, tonumber(count) end
  end
  pattern = FormatPattern(Global("LOOT_ITEM_CREATED_SELF"))
  if pattern then
    local ok, link = pcall(string.match, text, pattern)
    if ok and link then return link, 1 end
  end
  return nil
end

function Professions:OnLootLine(text)
  if not self.windowOpen or type(text) ~= "string" or Secret(text) or not Supported() then return end
  local link, count = Professions.ParseCreated(text)
  if not link then return end
  local read, skill = Call("GetTradeSkillLine")
  if read and COOKING[skill or ""] then self:Credit("dish", count) end
end

function Professions:OnEvent(event, text)
  if event == "LOOT_OPENED" then
    self:OnLootReady(Now())
  elseif event == "CHAT_MSG_LOOT" then
    self:OnLootLine(text)
  elseif event == "TRADE_SKILL_SHOW" then
    self.windowOpen = true
  elseif event == "TRADE_SKILL_CLOSE" then
    self.windowOpen = false
  end
end

local create = Global("CreateFrame")
if type(create) == "function" then
  local ok, frame = pcall(create, "Frame")
  if ok and frame then
    frame:SetScript("OnEvent", function(_, event, text)
      local handled, err = pcall(Professions.OnEvent, Professions, event, text)
      if not handled and WF.RecordError then WF.RecordError("professions", err) end
    end)
    frame:RegisterEvent("LOOT_OPENED")
    frame:RegisterEvent("CHAT_MSG_LOOT")
    frame:RegisterEvent("TRADE_SKILL_SHOW")
    frame:RegisterEvent("TRADE_SKILL_CLOSE")
    Professions.frame = frame
  end
end
