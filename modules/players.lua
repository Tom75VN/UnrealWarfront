Warfront = Warfront or {}

local WF = Warfront

-- Who plays Warfront right now. Two sources, both about the shared Warfront
-- channel, which holds players of the two factions:
--   * the member list: ListChannelByName asks the server, which answers with
--     CHAT_MSG_CHANNEL_LIST lines (text "name, *name, @name"). Asked only
--     while the Players page is open; the client has no channel roster API;
--   * players heard on the channel stay listed for HEARD_TTL seconds.
-- A line on any chat channel also tells its author's faction, by its race.
-- Faction details are display only. The ones seen are saved, so the flag of a
-- player met before shows at once:
--   WarfrontDB.playerFactions = { schema = 1,
--     realms = { [realm] = { [name] = day last seen, negative for Horde } } }
-- A cache, not player data: each realm is bounded and old names leave.
local Players = {
  CHANNEL = "Warfront",
  -- A new request while the page is open; never more than one per MIN_GAP.
  REFRESH = 30,
  MIN_GAP = 5,
  -- The answer to one request may take several lines, this close together.
  BATCH_GAP = 3,
  HEARD_TTL = 900,
  -- The sources are merged at most every READ_GAP s, at least every MERGE_GAP s.
  READ_GAP = 1,
  MERGE_GAP = 5,
  MAX_NAMES = 500,
  -- Saved factions per realm, and the days an unseen one is kept.
  SAVED_MAX = 500,
  SAVED_DAYS = 30,
  SAVED_SCHEMA = 1,
  savedList = nil, -- this realm's saved table, once read
  savedCount = 0,
  names = {},
  -- name -> "group" | "guild" for players known beyond the channel.
  tags = {},
  localFactions = {},
  -- name -> { faction, class } of the players heard.
  info = {},
  heard = {}, -- name -> time of the last line
  heardCount = 0,
  -- name -> faction of anyone who spoke on any chat channel this session.
  races = {},
  raceCount = 0,
  listed = {}, -- name -> true, from the last member list
  listAt = nil,
  me = nil,
  count = 0,
  updatedAt = nil,
  requestedAt = nil,
  readAt = nil,
  dirty = true,
  requests = 0,
  answers = 0,
}

WF.Players = Players

local SIDES = { A = "Alliance", H = "Horde" }
local VISIBLE_UNITS = { "target", "mouseover", "focus" }

local function GetGlobal(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  return _G and _G[name] or nil
end

local function Now()
  return WF.Now and WF.Now() or GetTime()
end

-- True for our channel's name, bare or numbered ("7. Warfront").
function Players.IsChannel(value)
  if type(value) ~= "string" then return false end
  value = string.match(value, "^%d+%.%s*(.+)$") or value
  return string.lower(value) == string.lower(Players.CHANNEL)
end

-- A character name without the channel marks, links and colours around it.
function Players.CleanName(name)
  if type(name) ~= "string" then return nil end
  name = string.gsub(name, "|H.-|h", "")
  name = string.gsub(name, "|h", "")
  name = string.gsub(name, "|c%x%x%x%x%x%x%x%x", "")
  name = string.gsub(name, "|r", "")
  -- Older versions wrote the non-ASCII bytes of a chat author as \xNN.
  if string.find(name, "\\x", 1, true) then
    if string.sub(name, -3) == "..." then return nil end -- cut: not a name
    name = string.gsub(name, "\\x(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
  end
  name = string.gsub(name, "^[%s%*@#%[%(]+", "")
  name = string.gsub(name, "[%s%]%),%.]+$", "")
  if string.len(name) < 2 or string.len(name) > 48 or string.find(name, "[%d%c|:]") then return nil end
  return name
end

local function MyName()
  local unitName = GetGlobal("UnitName")
  return type(unitName) == "function" and Players.CleanName((unitName("player"))) or nil
end

local function Today()
  return math.floor((WF.Epoch and WF.Epoch() or 0) / 86400)
end

-- Names are few and this runs only past the cap, so a plain scan is enough.
local function DropOldest(list)
  local oldest, oldestDay
  for name, value in pairs(list) do
    local day = math.abs(value)
    if not oldestDay or day < oldestDay then oldest, oldestDay = name, day end
  end
  if oldest then list[oldest] = nil end
end

-- This realm's saved factions, pruned when first read. Nil until storage, the
-- realm and the date are known, and for a table written by a newer version.
function Players:SavedList()
  if self.savedList then return self.savedList end
  local storage = WF.Storage
  if not storage or storage.readOnly or type(storage.GetDB) ~= "function" then return nil end
  local db = storage:GetDB()
  local realmName = GetGlobal("GetRealmName")
  local realm = type(realmName) == "function" and realmName() or nil
  local today = Today()
  if type(db) ~= "table" or type(realm) ~= "string" or realm == "" or today <= 0 then return nil end
  local saved = db.playerFactions
  if type(saved) ~= "table" then
    saved = { schema = self.SAVED_SCHEMA, realms = {} }
    db.playerFactions = saved
  end
  if saved.schema ~= self.SAVED_SCHEMA or type(saved.realms) ~= "table" then return nil end
  realm = string.lower(realm)
  local list = saved.realms[realm]
  if type(list) ~= "table" then
    list = {}
    saved.realms[realm] = list
  end
  local count = 0
  for name, value in pairs(list) do
    if type(name) ~= "string" or type(value) ~= "number" or value == 0
        or today - math.abs(value) > self.SAVED_DAYS then
      list[name] = nil
    else
      count = count + 1
    end
  end
  while count > self.SAVED_MAX do
    DropOldest(list)
    count = count - 1
  end
  self.savedList, self.savedCount = list, count
  return list
end

-- Writes at most once a day per name: no table or string is built here.
function Players:Remember(name, faction)
  if faction ~= SIDES.A and faction ~= SIDES.H then return end
  local list = self:SavedList()
  if not list then return end
  local value = faction == SIDES.H and -Today() or Today()
  local old = list[name]
  if old == value then return end
  if old == nil then
    if self.savedCount >= self.SAVED_MAX then
      DropOldest(list)
    else
      self.savedCount = self.savedCount + 1
    end
  end
  list[name] = value
end

function Players:SavedFaction(name)
  local list = self:SavedList()
  local value = list and list[name]
  if not value then return nil end
  return value < 0 and SIDES.H or SIDES.A
end

function Players:Joined()
  local p2p = WF.P2PTest
  if not p2p or type(p2p.ChannelJoined) ~= "function" then return false end
  local ok, joined = pcall(p2p.ChannelJoined)
  return ok and joined and true or false
end

-- One Warfront line of the channel, from `sender` (modules/transport.lua).
function Players:Heard(sender, side, class, now)
  local name = Players.CleanName(sender)
  if not name then return end
  if not self.heard[name] then
    if self.heardCount >= self.MAX_NAMES then return end
    self.heardCount = self.heardCount + 1
    self.dirty = true
  end
  self.heard[name] = now or Now()
  local info = self.info[name]
  if not info then
    info = {}
    self.info[name] = info
  end
  info.faction = SIDES[side] or info.faction
  if SIDES[side] then self:Remember(name, SIDES[side]) end
  if type(class) == "string" and class ~= "" then info.class = string.upper((string.gsub(class, "%s", ""))) end
  return info
end

-- True when heard; then true for a session not heard before.
function Players:HearFaction(sender, side, session, sequence, now)
  if side ~= "A" and side ~= "H" then return false end
  local name = Players.CleanName(sender)
  if not name then return false end
  local info = self.info[name]
  local claim = info and info[side]
  if claim and claim.session == session and claim.sequence >= sequence then return false end
  info = self:Heard(name, nil, nil, now)
  if not info then return false end
  local newcomer = not claim or claim.session ~= session
  info[side] = { session = session, sequence = sequence, at = now }
  self.dirty = true
  self:Remember(name, (self:SeenFaction(name, now)))
  return true, newcomer
end

-- The side the server wrote beside the author of a line, on any channel. It does
-- not list anyone; only a player already listed, heard or saved is written now.
function Players:HearRace(author, side)
  local name, faction = Players.CleanName(author), SIDES[side]
  if not name or not faction then return end
  if not self.races[name] then
    if self.raceCount >= self.MAX_NAMES then self.races, self.raceCount = {}, 0 end
    self.raceCount = self.raceCount + 1
  end
  self.races[name] = faction
  local list = self:SavedList()
  if self.heard[name] or self.listed[name] or (list and list[name]) then self:Remember(name, faction) end
end

-- What this session shows; false when the claims for a name disagree.
function Players:SeenFaction(name, now)
  local localFaction = self.localFactions[name]
  if localFaction then return localFaction end
  local info = self.info[name]
  local race = info and info.faction or self.races[name]
  if race then return race end
  if not info then return nil end
  local alliance = info.A ~= nil and now - info.A.at <= self.HEARD_TTL
  local horde = info.H ~= nil and now - info.H.at <= self.HEARD_TTL
  if alliance ~= horde then return alliance and SIDES.A or SIDES.H end
  if alliance then return false end
end

function Players:Faction(name, now)
  local faction = self:SeenFaction(name, now)
  if faction then return faction end
  if faction == false then return nil end
  return self:SavedFaction(name)
end

-- One line of the member list.
function Players:OnList(text, now)
  if type(text) ~= "string" then return end
  now = now or Now()
  if not self.listAt or now - self.listAt > self.BATCH_GAP then
    self.listed = {}
    self.answers = self.answers + 1
  end
  self.listAt = now
  for part in string.gmatch(text, "[^,]+") do
    local name = Players.CleanName(part)
    if name then self.listed[name] = true end
  end
  self.dirty = true
end

-- Localized class and class token, nil for a player never heard.
function Players:Details(name)
  local info = type(name) == "string" and self.info[name] or nil
  local class = info and info.class
  if not class then return nil end
  local names = GetGlobal("LOCALIZED_CLASS_NAMES_MALE")
  local label = type(names) == "table" and names[class]
    or string.sub(class, 1, 1) .. string.lower(string.sub(class, 2))
  return label, class
end

-- Our own faction and class, whether or not our lines come back.
function Players:KnowMyself()
  local me = MyName()
  self.me = me
  if not me then return end
  local info = self.info[me] or {}
  local faction, unitClass = GetGlobal("UnitFactionGroup"), GetGlobal("UnitClass")
  local value = type(faction) == "function" and faction("player")
  if value == SIDES.A or value == SIDES.H then info.faction = value end
  if not info.class and type(unitClass) == "function" then info.class = select(2, unitClass("player")) end
  self.info[me] = info
  return info.faction
end

function Players:ReadLocalFactions(seen, tags, myFaction)
  local factions = {}
  self.localFactions = factions
  if myFaction then
    if seen[self.me] then factions[self.me] = myFaction end
    for name, tag in pairs(tags) do
      if tag == "guild" then factions[name] = myFaction end
    end
  end
  local api = WF.Compat and WF.Compat.api
  if not api or not api.UnitIsPlayer or not api.UnitName or not api.UnitFactionGroup then return end
  local function ReadUnit(unit)
    if not api.UnitIsPlayer(unit) then return end
    local name = Players.CleanName((api.UnitName(unit)))
    if not name or not seen[name] then return end
    local faction = api.UnitFactionGroup(unit)
    if faction == SIDES.A or faction == SIDES.H then factions[name] = faction end
  end
  for index = 1, #VISIBLE_UNITS do ReadUnit(VISIBLE_UNITS[index]) end
  local raid, party = GetGlobal("GetNumRaidMembers"), GetGlobal("GetNumPartyMembers")
  local raidCount = raid and raid() or 0
  if raidCount > 0 then
    for index = 1, raidCount do ReadUnit("raid" .. index) end
  elseif party then
    for index = 1, party() or 0 do ReadUnit("party" .. index) end
  end
end

function Players:Read(now)
  now = now or Now()
  self.readAt, self.dirty = now, false
  local seen, names, tags = {}, {}, {}
  local function Add(name)
    if not name or seen[name] or #names >= self.MAX_NAMES then return end
    seen[name] = true
    names[#names + 1] = name
  end
  for name, at in pairs(self.heard) do
    if now - at <= self.HEARD_TTL then
      Add(name)
    else
      self.heard[name] = nil
      self.heardCount = self.heardCount - 1
    end
  end
  for name in pairs(self.info) do
    if name ~= self.me and not self.heard[name] and not self.listed[name] then self.info[name] = nil end
  end
  for name in pairs(self.listed) do Add(name) end
  local transport = WF.Transport
  if transport and type(transport.KnownPlayers) == "function" then
    local ok, list = pcall(transport.KnownPlayers, transport, now)
    if ok and type(list) == "table" then
      for index = 1, #list do
        local name = Players.CleanName(list[index].name)
        if name then
          Add(name)
          if seen[name] then tags[name] = list[index].tag end
        end
      end
    end
  end
  local myFaction = self:KnowMyself()
  if self:Joined() then Add(self.me) end
  self:ReadLocalFactions(seen, tags, myFaction)
  for index = 1, #names do
    local faction = self.races[names[index]]
    if faction then self:Remember(names[index], faction) end
  end
  for name, faction in pairs(self.localFactions) do self:Remember(name, faction) end
  table.sort(names)
  self.names, self.tags, self.count = names, tags, #names
  if #names > 0 then self.updatedAt = now end
  return #names
end

-- Asks the server for the member list. False when too early or not connected.
function Players:Request(now)
  now = now or Now()
  if self.requestedAt and now - self.requestedAt < self.MIN_GAP then return false end
  if not self:Joined() then return false end
  local list = GetGlobal("ListChannelByName")
  if type(list) == "function" then
    local ok, err = pcall(list, self.CHANNEL)
    if not ok and WF.RecordError then WF.RecordError("players list", err) end
  end
  self.requestedAt = now
  self.requests = self.requests + 1
  self.dirty = true
  return true
end

-- Called while the page is open.
function Players:Tick(now)
  now = now or Now()
  if not self.requestedAt or now - self.requestedAt >= self.REFRESH then self:Request(now) end
  local age = self.readAt and now - self.readAt
  if not age or age >= self.MERGE_GAP or (self.dirty and age >= self.READ_GAP) then self:Read(now) end
end

function Players:Summary()
  return "players=" .. self.count .. " heard=" .. self.heardCount .. " requests=" .. self.requests
    .. " answers=" .. self.answers
end

if WF.RegisterEvent then
  WF.RegisterEvent("CHAT_MSG_CHANNEL_LIST", function(_, text, _, _, numbered, _, _, _, _, base)
    if Players.IsChannel(base) or Players.IsChannel(numbered) then Players:OnList(text) end
  end)
  -- 2 the author, 11 its race. Frequent: a known author returns at once.
  WF.RegisterEvent("CHAT_MSG_CHANNEL", function(_, _, author, _, _, _, _, _, _, _, _, race)
    if type(author) ~= "string" or type(race) ~= "string" or race == "" or Players.races[author] then return end
    local transport = WF.Transport
    local side = transport and transport.RaceSide and transport.RaceSide(race)
    if side then Players:HearRace(author, side) end
  end)
end
