Warfront = Warfront or {}

local WF = Warfront
local Scoreboard = {}
WF.Scoreboard = Scoreboard

-- Read-only scoreboard model (decisions 0088, 0104, 0105, 0109). It turns the
-- companion import (ranks, schema 8; the PvP boards of schema 7) and this
-- character's own war record into the rows both windows draw. Local values are
-- shown to this player only: never sent, never part of shared state (R16).
--
-- The weight table below is the one the Worker uses too (0104 § 3, 0109 § 4).
-- Weights of decision 0126 § 1: a War Camp is half an Outpost, a Settlement
-- five Outposts, a capital four Settlements; a defense is half its conquest.
-- War Camps keep their own raw counters capW and defW (decision 0123 § 9).
local CAPTURE_POINTS = { OUTPOST = 4, SETTLEMENT = 20, CAPITAL = 80, WAR_CAMP = 2 }
local DEFENSE_POINTS = { OUTPOST = 2, SETTLEMENT = 10, CAPITAL = 40, WAR_CAMP = 1 }
local TOP = 100
local PERMANENT = "permanent"
-- atkS: scouts sent, worth their full cost in the Attack column (0126 § 5).
local STAT_KEYS = {
  "capO", "capS", "capC", "defO", "defS", "defC", "conf", "kills", "assists", "deaths",
  "gold", "wood", "atkF", "atkR", "atkM", "garF", "garR", "garM", "capW", "defW", "atkS",
}
local TYPE_SUFFIX = { OUTPOST = "O", SETTLEMENT = "S", CAPITAL = "C", WAR_CAMP = "W" }
local UNIT_SUFFIX = { FOOTMAN = "F", RIFLEMAN = "R", MORTAR = "M" }
local UNIT_ORDER = { "FOOTMAN", "RIFLEMAN", "MORTAR" }

Scoreboard.CAPTURE_POINTS = CAPTURE_POINTS
Scoreboard.DEFENSE_POINTS = DEFENSE_POINTS
Scoreboard.STAT_KEYS = STAT_KEYS
Scoreboard.TOP = TOP

-- Board definitions: the import list each ranking reads, the ranked column
-- and the columns shown. Player-facing names and subtitles come from 0105.
local BOARDS = {
  territory = {
    title = "Territory",
    subtitle = "Conquests: 2 per War Camp, 4 per Outpost, 20 per Stronghold, 80 per capital - Defenses: half",
    columns = {
      { key = "points", label = "Points" },
      { key = "conquests", label = "Conquests" },
      { key = "defenses", label = "Defenses" },
      { key = "confirmed", label = "Confirmed", note = "Points from captures that other players saw too." },
    },
    sorts = { confirmed = "confirmed", points = "points" },
    default = "points",
  },
  pvp = {
    title = "PvP",
    subtitle = "Fights against the other faction in the open world - Kills = killing blows + assists",
    columns = {
      { key = "kills", label = "Kills" },
      { key = "blows", label = "Killing blows" },
      { key = "assists", label = "Assists" },
      { key = "deaths", label = "Deaths" },
      { key = "kd", label = "K/D" },
    },
    sorts = { kills = "pvp" },
    default = "kills",
  },
  effort = {
    title = "War effort",
    subtitle = "War Chests: gold and wood deposited to upgrade Strongholds - Troops: cost of units and scouts sent out or placed in a garrison",
    columns = {
      { key = "effort", label = "Points" },
      { key = "chests", label = "War Chests" },
      { key = "attack", label = "Attack" },
      { key = "garrison", label = "Garrison" },
      { key = "troops", label = "Troops" },
    },
    sorts = { effort = "effort" },
    default = "effort",
  },
}
Scoreboard.BOARDS = BOARDS
Scoreboard.BOARD_ORDER = { "territory", "pvp", "effort" }

-- Full cost of one unit (gold + wood + food), from the army's own table.
function Scoreboard.UnitCost(kind)
  local units = WF.Army and WF.Army.UNITS
  local unit = units and units[kind]
  if type(unit) ~= "table" then return 0 end
  return (unit.gold or 0) + (unit.wood or 0) + (unit.food or 0)
end

local function Num(value)
  if type(value) == "number" and value >= 0 and value == math.floor(value) then return value end
  return 0
end

-- Flat stats from a war record (or one of its guild buckets).
function Scoreboard.StatsFromRecord(record)
  local stats = {}
  if type(record) ~= "table" then return stats end
  local function Read(category, key)
    local counters = record[category]
    return type(counters) == "table" and Num(counters[key]) or 0
  end
  for kind, suffix in pairs(TYPE_SUFFIX) do
    stats["cap" .. suffix] = Read("capture", kind)
    stats["def" .. suffix] = Read("defense", kind)
  end
  for kind, suffix in pairs(UNIT_SUFFIX) do
    stats["atk" .. suffix] = Read("attack", kind)
    stats["gar" .. suffix] = Read("garrison", kind)
  end
  stats.atkS = Read("attack", "SCOUT")
  stats.gold, stats.wood = Read("chest", "gold"), Read("chest", "wood")
  stats.kills, stats.assists, stats.deaths = Read("pvp", "kills"), Read("pvp", "assists"), Read("pvp", "deaths")
  return stats
end

-- Every displayed column from flat stats. confirmed stays nil when unknown.
function Scoreboard.Columns(stats)
  stats = stats or {}
  local c = {}
  c.conquests = Num(stats.capO) * CAPTURE_POINTS.OUTPOST + Num(stats.capS) * CAPTURE_POINTS.SETTLEMENT
    + Num(stats.capC) * CAPTURE_POINTS.CAPITAL + Num(stats.capW) * CAPTURE_POINTS.WAR_CAMP
  c.defenses = Num(stats.defO) * DEFENSE_POINTS.OUTPOST + Num(stats.defS) * DEFENSE_POINTS.SETTLEMENT
    + Num(stats.defC) * DEFENSE_POINTS.CAPITAL + Num(stats.defW) * DEFENSE_POINTS.WAR_CAMP
  if stats.conf ~= nil then c.confirmed = Num(stats.conf) end
  -- A confirmed capture is a conquest: counters heard before it, or never
  -- heard, show at least that many (decision UW-0028).
  if c.confirmed and c.confirmed > c.conquests then c.conquests = c.confirmed end
  c.points = c.conquests + c.defenses
  c.blows, c.assists, c.deaths = Num(stats.kills), Num(stats.assists), Num(stats.deaths)
  c.kills = c.blows + c.assists
  -- K/D = Kills / max(1, Deaths) (decision 0109 § 2): displayed, never ranked.
  c.kd = c.kills / math.max(1, c.deaths)
  c.chests = Num(stats.gold) + Num(stats.wood)
  c.attack, c.garrison = 0, 0
  for index = 1, #UNIT_ORDER do
    local kind = UNIT_ORDER[index]
    local cost = Scoreboard.UnitCost(kind)
    c.attack = c.attack + Num(stats["atk" .. UNIT_SUFFIX[kind]]) * cost
    c.garrison = c.garrison + Num(stats["gar" .. UNIT_SUFFIX[kind]]) * cost
  end
  -- Scouts are sent out like armies, never garrisoned (decision 0126 § 5).
  c.attack = c.attack + Num(stats.atkS) * Scoreboard.UnitCost("SCOUT")
  c.troops = c.attack + c.garrison
  c.effort = c.chests + c.troops
  return c
end

-- Import ------------------------------------------------------------------------

-- Developer-only (WarfrontDev /wfd boards): ranks in the import's shape shown
-- in place of the import and relayed copies; nil clears them. Display only:
-- held by this table in memory, never saved, never handed to WF.Boards (which
-- relays Worker-signed copies only) nor sent; /reload clears them.
function Scoreboard:SetSimulatedRanks(ranks)
  self.simulated = type(ranks) == "table" and ranks or nil
end

-- Guild Confirmed comes with the import only: a relayed copy names none, so its
-- guild rows keep the import's (UW-0030). New rows, never the copy's own; the
-- same list for the same two sources, as the ranking caches compare lists.
local keptGuilds = setmetatable({}, { __mode = "k" })
local function KeepGuildConfirmed(theirs, mine)
  local list, from = theirs and theirs.points, mine and mine.points
  if type(list) ~= "table" or type(from) ~= "table" then return theirs end
  local kept = keptGuilds[list]
  if not kept or kept.from ~= from then
    local conf, any, points = {}, false, {}
    for index = 1, #from do
      local row = from[index]
      if row.guild and row.conf then conf[tostring(row.region) .. ":" .. row.guild], any = row.conf, true end
    end
    for index = 1, #list do
      local row = list[index]
      local value = row.conf == nil and conf[tostring(row.region) .. ":" .. tostring(row.guild)] or nil
      if value then
        local copy = {}
        for key, field in pairs(row) do copy[key] = field end
        copy.conf = value
        row = copy
      end
      points[index] = row
    end
    local guilds = {}
    for key, value in pairs(theirs) do guilds[key] = value end
    guilds.points = points
    kept = { from = from, guilds = any and guilds or nil }
    keptGuilds[list] = kept
  end
  return kept.guilds or theirs
end

-- The ranks of the import, schema 8 or 9 as is (9 adds capW and defW), schema 7's PvP boards of the
-- permanent campaign mapped to the same shape; nil without an import.
function Scoreboard:Ranks()
  if self.simulated then return self.simulated end
  local import = WF.Import
  -- Pasted data counts too: status only tells the companion's import.
  local data = import and import.data
  -- Decision 0110: the newest verified Worker-signed copy, from the import or
  -- from a guild or group member; display only.
  local boards = WF.Boards
  local relayed = boards and boards.Ranks and boards:Ranks() or nil
  if type(data) ~= "table" then return relayed end
  if type(data.ranks) == "table" then
    local stamp = type(data.generatedAt) == "number" and data.generatedAt or 0
    -- A newer relayed copy takes the boards of its period; own and guild rows stay the import's.
    local function Pick(mine, theirs, version, sameCampaign)
      if not theirs or not version or (mine and (version <= stamp or not sameCampaign)) then return mine end
      local merged = {}
      for key, value in pairs(theirs) do merged[key] = value end
      if mine then
        merged.own, merged.mine = mine.own, mine.mine
        merged.guilds = KeepGuildConfirmed(theirs.guilds, mine.guilds)
      end
      return merged
    end
    local current = type(data.ranks.current) == "table" and data.ranks.current or nil
    local history = type(data.ranks.history) == "table" and data.ranks.history or nil
    if not relayed then return data.ranks end
    return {
      current = Pick(current, relayed.current, relayed.version,
        not current or not relayed.current or current.campaign == relayed.current.campaign),
      history = Pick(history, relayed.history, relayed.historyVersion, true),
    }
  end
  if relayed then return relayed end
  local pvp = data.pvp
  if type(pvp) ~= "table" then return nil end
  if self.mappedFrom == pvp then return self.mapped end
  local board = type(pvp.boards) == "table" and pvp.boards[PERMANENT] or {}
  local own = type(pvp.own) == "table" and pvp.own[PERMANENT] or nil
  local mine = type(pvp.guilds) == "table" and pvp.guilds[PERMANENT] or nil
  self.mappedFrom = pvp
  self.mapped = {
    current = {
      campaign = PERMANENT,
      players = { pvp = board.players or {} },
      guilds = { pvp = board.guilds or {} },
      own = own,
      mine = mine,
    },
  }
  return self.mapped
end

-- The running campaign's key, as the war record names it.
function Scoreboard.CampaignKey()
  local n = WF.Campaign and WF.Campaign:Current()
  if type(n) == "number" and n >= 1 then return string.format("%.0f", n) end
  return PERMANENT
end

-- The imported boards of a period, or nil. The current boards count only for
-- the running campaign, or the Worker's single campaign before numbered ones.
function Scoreboard:Period(period)
  local ranks = self:Ranks()
  if not ranks then return nil end
  if period == "history" then return type(ranks.history) == "table" and ranks.history or nil end
  local current = ranks.current
  if type(current) ~= "table" then return nil end
  if current.campaign ~= PERMANENT and current.campaign ~= Scoreboard.CampaignKey() then return nil end
  -- A relayed copy names its campaign start: another fork of N is not shown.
  local campaign = WF.Campaign
  if current.start and campaign and type(campaign.s) == "number" and current.start ~= campaign.s then return nil end
  return current
end

-- View --------------------------------------------------------------------------

local function Me()
  return WF.Capture and WF.Capture:Me() or nil
end

local function Region()
  return WF.Ruleset and WF.Ruleset.Region and WF.Ruleset:Region() or nil
end

local function RowFrom(source, who)
  local row = { stats = source, region = source.region }
  if who == "guilds" then
    row.key, row.name, row.faction = source.guild, source.name or source.guild, source.faction
  else
    row.key, row.name = source.char, source.char
    row.class, row.race, row.faction = source.class, source.race, source.faction
  end
  row.columns = Scoreboard.Columns(source)
  return row
end

local function Value(row, rankKey)
  return row.columns[rankKey] or 0
end

local SOURCE_FIELDS = { "char", "guild", "name", "region", "class", "race", "faction" }
local function SameSource(a, b)
  if not a or not b then return a == b end
  for index = 1, #STAT_KEYS do
    local key = STAT_KEYS[index]
    if a[key] ~= b[key] then return false end
  end
  for index = 1, #SOURCE_FIELDS do
    local key = SOURCE_FIELDS[index]
    if a[key] ~= b[key] then return false end
  end
  return true
end

local function SameOwn(a, b)
  if not a or not b then return a == b end
  return a.key == b.key and a.name == b.name and a.class == b.class and a.race == b.race
    and a.faction == b.faction and a.region == b.region and a.blank == b.blank
    and a.plus == b.plus and a.share == b.share and SameSource(a.stats, b.stats)
end

-- Rows heard from other players (decision 0146), merged into a current
-- Players board: a heard row replaces the imported one of the same player
-- when its counters add up to more. Captures confirmed between players
-- (decision UW-0021) raise Confirmed.
-- Cached per board list, heard and confirm revisions and region. Guilds boards
-- take the live guild rows below the same way (decision UW-0022).
-- extra: the other Territory list (Points or Confirmed). Its rows missing here
-- join, so both rankings show the same players and values (UW-0028). History
-- takes only that: nothing heard counts there.
local heardCache = {}
local guildCache = {}
local function Total(source)
  local total = 0
  for index = 1, #STAT_KEYS do
    local key = STAT_KEYS[index]
    if key ~= "conf" then total = total + Num(source[key]) end
  end
  return total
end

-- Confirmed between players, when above the known value; nil otherwise.
local function Proven(name, known)
  local confirms = WF.Confirms
  local points = confirms and confirms.Points and confirms:Points(name) or nil
  if points and points > Num(known) then return points end
  return nil
end

local function AnyProven()
  local confirms = WF.Confirms
  return confirms ~= nil and type(confirms.Any) == "function" and confirms:Any()
end

-- The imported players of one list by name, and whether a player missing there
-- may still be known to the import (no list, or a full one).
local function ImportedPlayers(data, listKey, region)
  local side = data and data.players
  local list = type(side) == "table" and side[listKey] or nil
  local rows, count = {}, type(list) == "table" and #list or TOP
  for index = 1, type(list) == "table" and #list or 0 do
    local row = list[index]
    if row.char and row.region == region then rows[row.char] = row end
  end
  local me = Me()
  if me and not rows[me] and data and type(data.own) == "table" then rows[me] = data.own end
  return rows, count >= TOP
end

-- The counters that rank each imported list.
local LIST_KEYS = {
  points = { "capO", "capS", "capC", "capW", "defO", "defS", "defC", "defW" },
  pvp = { "kills", "assists", "deaths" },
  effort = { "gold", "wood", "atkF", "atkR", "atkM", "atkS", "garF", "garR", "garM" },
}

-- An imported guild row with what its live members add to it (UW-0030): the
-- larger of the live sum and of the imported value plus what each live member
-- earned beyond their own imported counters. Never above the real total: a
-- member's imported guild share is at most their imported counters.
local function WithMembers(source, live, members, data, listKey, region)
  local copy = {}
  for key, value in pairs(source) do copy[key] = value end
  for f = 1, #STAT_KEYS do
    local key = STAT_KEYS[f]
    if key ~= "conf" and live[key] then copy[key] = math.max(Num(source[key]), Num(live[key])) end
  end
  if listKey == "confirmed" then listKey = "points" end
  local keys = LIST_KEYS[listKey]
  local known, partial = ImportedPlayers(data, listKey, region)
  for f = 1, #keys do
    local key, sum = keys[f], Num(source[keys[f]])
    for index = 1, #members do
      local before = known[members[index].char]
      if before or not partial then
        sum = sum + math.max(0, Num(members[index].stats[key]) - Num(before and before[key]))
      end
    end
    if sum > Num(copy[key]) then copy[key] = sum end
  end
  return copy
end

-- One live row per guild: the counters its members sent plus our own.
-- Confirmed sums each member's known Confirmed value (between players, or
-- imported), at most their conquests in that guild; nil when none. Returns the
-- rows (by name order of their key), the same by key and their members.
local function LiveGuilds(region, data)
  local heard = WF.ScoreRows
  local rows = heard and type(heard.GuildRows) == "function" and heard:GuildRows() or {}
  local me = WF.Capture and WF.Capture:Me() or nil
  local record = me and WF.WarRecord and WF.WarRecord:Current()
  local mine, ownTotal = {}, 0
  if record and type(record.guilds) == "table" then
    for key, bucket in pairs(record.guilds) do
      if type(bucket) == "table" and type(bucket.name) == "string" then
        local stats = Scoreboard.StatsFromRecord(bucket)
        ownTotal = ownTotal + Total(stats)
        mine[#mine + 1] = { char = me, guild = key, name = bucket.name, faction = bucket.faction, stats = stats }
      end
    end
  end
  local proven = AnyProven()
  local revision, confirms = heard and heard.revision or 0, proven and WF.Confirms.revision or 0
  local players, ownRow = data and data.players, data and data.own
  if guildCache.list and guildCache.revision == revision and guildCache.confirms == confirms
    and guildCache.own == ownTotal and guildCache.region == region
    and guildCache.players == players and guildCache.ownRow == ownRow then
    return guildCache.list, guildCache.byKey, guildCache.members
  end
  local list, byKey, members = {}, {}, {}
  local listed, confirmed = ImportedPlayers(data, "points", region), ImportedPlayers(data, "confirmed", region)
  local function Add(member, stats)
    local guild = byKey[member.guild]
    if not guild then
      guild = { guild = member.guild, name = member.name, faction = member.faction, region = region }
      byKey[member.guild], members[member.guild] = guild, {}
      list[#list + 1] = guild
    end
    table.insert(members[member.guild], { char = member.char, stats = stats })
    -- Two factions may share a guild name: the same pick on every client.
    if member.faction and (not guild.faction or member.faction < guild.faction) then guild.faction = member.faction end
    for f = 1, #STAT_KEYS do
      local key = STAT_KEYS[f]
      if key ~= "conf" then guild[key] = Num(guild[key]) + Num(stats[key]) end
    end
    local char = member.char
    local points = math.max(Num(listed[char] and listed[char].conf), Num(confirmed[char] and confirmed[char].conf))
    points = math.min(proven and Proven(char, points) or points, Scoreboard.Columns(stats).conquests)
    if points > 0 then guild.conf = Num(guild.conf) + points end
  end
  for index = 1, #mine do Add(mine[index], mine[index].stats) end
  for index = 1, #rows do Add(rows[index], rows[index]) end
  table.sort(list, function(a, b) return a.guild < b.guild end)
  guildCache = { list = list, byKey = byKey, members = members, revision = revision, confirms = confirms,
    own = ownTotal, region = region, players = players, ownRow = ownRow }
  return list, byKey, members
end

local function WithHeard(list, listKey, rankKey, region, who, extra, history, data)
  local heard = not history and WF.ScoreRows or nil
  if heard and type(heard.Rows) ~= "function" then heard = nil end
  local guilds = who == "guilds"
  local field = guilds and "guild" or "char"
  local rows, byGuild, members = nil, nil, nil
  if heard and guilds then rows, byGuild, members = LiveGuilds(region, data) elseif heard then rows = heard:Rows() end
  rows = rows or {}
  local proven = heard ~= nil and AnyProven()
  if type(extra) ~= "table" or #extra == 0 or extra == list then extra = nil end
  if #rows == 0 and not extra and (guilds or not proven) then return list end
  local confirms, revision = proven and WF.Confirms.revision or 0, heard and heard.revision or 0
  local cacheKey = who .. listKey .. (history and "*" or "")
  local cached = heardCache[cacheKey]
  if cached and cached.list == list and cached.revision == revision and cached.region == region
    and cached.confirms == confirms and cached.live == byGuild and cached.extra == extra then
    return cached.merged
  end
  -- Confirmed between players for one row, when above its known value.
  local function Raised(source)
    if not guilds then return proven and Proven(source.char, source.conf) or nil end
    local live = byGuild and byGuild[source.guild]
    if live and live.conf and live.conf > Num(source.conf) then return live.conf end
    return nil
  end
  local byKey, merged = {}, {}
  if type(list) == "table" then
    for index = 1, #list do
      local source = list[index]
      merged[#merged + 1] = source
      if source[field] and source.region == region then byKey[source[field]] = #merged end
    end
  end
  for index = 1, extra and #extra or 0 do
    local source = extra[index]
    local key = source[field]
    if key and source.region == region and not byKey[key] then
      merged[#merged + 1] = source
      byKey[key] = #merged
    end
  end
  for index = 1, #rows do
    local row = rows[index]
    local copy = { [field] = row[field], name = guilds and row.name or nil, region = region,
      faction = row.faction, class = row.class, race = row.race }
    for f = 1, #STAT_KEYS do
      local key = STAT_KEYS[f]
      if key ~= "conf" then copy[key] = row[key] end
    end
    local at = byKey[row[field]]
    local columns = Scoreboard.Columns(copy)
    local shown
    if listKey == "pvp" then shown = columns.kills + columns.deaths > 0
    elseif listKey == "confirmed" then shown = columns.points > 0
    else shown = (columns[rankKey] or 0) > 0 end
    if at and guilds then
      merged[at] = WithMembers(merged[at], copy, members[row.guild], data, listKey, region)
    elseif at then
      if Total(copy) > Total(merged[at]) then
        copy.conf = merged[at].conf
        merged[at] = copy
      end
    elseif shown or (listKey == "confirmed" and Raised(copy)) then
      merged[#merged + 1] = copy
    end
  end
  for index = 1, #merged do
    local source = merged[index]
    local points = source.region == region and Raised(source)
    if points then
      local copy = {}
      for key, value in pairs(source) do copy[key] = value end
      copy.conf = points
      merged[index] = copy
    end
  end
  -- Equal values, such as no confirmed capture: more points first.
  local value, points = {}, {}
  for index = 1, #merged do
    local columns = Scoreboard.Columns(merged[index])
    value[merged[index]], points[merged[index]] = columns[rankKey] or 0, columns.points
  end
  table.sort(merged, function(a, b)
    if value[a] ~= value[b] then return value[a] > value[b] end
    if points[a] ~= points[b] then return points[a] > points[b] end
    return tostring(a[field]) < tostring(b[field])
  end)
  while #merged > TOP do table.remove(merged) end
  heardCache[cacheKey] = { list = list, revision = revision, region = region, confirms = confirms,
    live = byGuild, extra = extra, merged = merged }
  return merged
end

-- The rows of one board with the own row placed (0104 § 3, 0109 § 6):
-- view = { board, rankKey, rows = { row... }, own = row|nil, outside, gap,
--          plus, empty, updated }. row = { rank, name, region, class, race,
--          faction, columns, own }.
function Scoreboard:View(period, who, boardKey, sortKey)
  local board = BOARDS[boardKey] or BOARDS.territory
  local data = self:Period(period)
  if not board.sorts[sortKey] then sortKey = board.default end
  local listKey = board.sorts[sortKey]
  local rankKey = sortKey
  local view = { board = board, boardKey = boardKey, sortKey = sortKey, rankKey = rankKey, rows = {} }
  view.empty = data == nil
  view.updated = WF.Import and WF.Import.Age and WF.Import:Age() or nil

  local side = data and data[who]
  local list = type(side) == "table" and side[listKey] or nil
  local region = Region()
  local other = (listKey == "points" and "confirmed") or (listKey == "confirmed" and "points") or nil
  list = WithHeard(list, listKey, rankKey, region, who,
    other and type(side) == "table" and side[other] or nil, period == "history", data)
  if period ~= "history" and type(list) == "table" and #list > 0 then view.empty = false end
  local ownKey
  if who == "guilds" then
    ownKey = WF.WarRecord and WF.WarRecord:GuildKey() or nil
  else
    ownKey = Me()
  end

  -- The local record of the running campaign: own value now, "+X this campaign".
  local record = WF.WarRecord and WF.WarRecord:Current()
  local localStats
  if record then
    if who == "guilds" then
      local bucket = ownKey and type(record.guilds) == "table" and record.guilds[ownKey]
      if bucket then localStats = Scoreboard.StatsFromRecord(bucket) end
    else
      localStats = Scoreboard.StatsFromRecord(record)
    end
  end

  -- The own row's source: imported own/guild row, or the local record.
  local imported
  if data then
    if who == "guilds" then
      imported = ownKey and type(data.mine) == "table" and data.mine[ownKey] or nil
    else
      imported = type(data.own) == "table" and data.own or nil
    end
  end
  -- Our guild's imported row with what its live members add; the larger
  -- Confirmed value.
  local live
  if period ~= "history" and who == "guilds" and ownKey then
    local _, byKey, members = LiveGuilds(region, data)
    live = byKey[ownKey]
    if live then
      local conf = math.max(Num(imported and imported.conf), Num(live.conf))
      local source = imported and WithMembers(imported, live, members[ownKey], data, listKey, region) or live
      imported = {}
      for key, value in pairs(source) do imported[key] = value end
      if conf > 0 then imported.conf = conf end
    end
  end
  local own
  if period ~= "history" and who == "players" and localStats then
    -- Current campaign: local values, the larger Confirmed value.
    localStats.conf = imported and imported.conf or nil
    localStats.conf = Proven(ownKey, localStats.conf) or localStats.conf
    own = RowFrom(localStats, who)
    own.name, own.key, own.region = ownKey, ownKey, region
    local _, char = WF.WarRecord:Current()
    if type(char) == "table" then own.class, own.race, own.faction = char.class, char.race, char.faction end
  elseif imported then
    local copy = {}
    for key, value in pairs(imported) do copy[key] = value end
    copy.region = region
    if who == "guilds" then copy.guild = ownKey else copy.char = ownKey end
    own = RowFrom(copy, who)
  elseif ownKey and (who == "players" or localStats) then
    -- No imported value: the neutral empty row (and, for a guild, our share).
    own = RowFrom({}, who)
    own.key, own.name, own.region, own.blank = ownKey, ownKey, region, true
    if who == "players" and WF.WarRecord then
      local _, char = WF.WarRecord:Current()
      if type(char) == "table" then own.class, own.race, own.faction = char.class, char.race, char.faction end
    end
  end
  if own and who == "guilds" then
    local bucket = record and ownKey and type(record.guilds) == "table" and record.guilds[ownKey]
    if type(bucket) == "table" then
      if own.name == ownKey and bucket.name then own.name = bucket.name end
      own.faction = own.faction or bucket.faction
    end
    if localStats and own.blank and period ~= "history" then
      own.share = Value(RowFrom(localStats, who), rankKey)
    end
  end
  if own and period == "history" and localStats then
    own.plus = Value(RowFrom(localStats, who), rankKey)
  end
  if own then own.own = true end

  -- One bounded view. Scalar snapshots also detect in-place changes to local,
  -- imported or simulated rows; no pointer-only freshness assumption.
  local cached = self.viewCache
  local count = type(list) == "table" and #list or 0
  local same = cached and cached.period == period and cached.who == who
    and cached.boardKey == boardKey and cached.sortKey == sortKey and cached.empty == view.empty
    and cached.region == region and cached.ownKey == ownKey and #cached.sources == count
    and SameOwn(cached.own, own)
  if same then
    for index = 1, count do
      if not SameSource(cached.sources[index], list[index]) then same = false break end
    end
  end
  if same then
    cached.view.updated = view.updated -- Age keeps ticking without rebuilding rows.
    return cached.view
  end
  cached = { period = period, who = who, boardKey = boardKey, sortKey = sortKey,
    empty = view.empty, region = region, ownKey = ownKey, own = own, sources = {}, view = view }
  for index = 1, count do
    local copy = {}
    for key, value in pairs(list[index]) do copy[key] = value end
    cached.sources[index] = copy
  end

  -- Imported rows, without the own row (it is placed below).
  local rows = view.rows
  if type(list) == "table" then
    for index = 1, #list do
      local source = list[index]
      local key = who == "guilds" and source.guild or source.char
      if not (own and key == own.key and source.region == region) then
        rows[#rows + 1] = RowFrom(source, who)
      end
    end
  end
  if own then
    local mine = own.blank and 0 or Value(own, rankKey)
    local last = rows[TOP]
    if not own.blank and (#rows < TOP or mine >= Value(last, rankKey)) then
      local at = #rows + 1
      for index = 1, #rows do
        if mine > Value(rows[index], rankKey) then
          at = index
          break
        end
      end
      table.insert(rows, at, own)
      -- Past the bound, the last other row leaves; the own row always stays.
      while #rows > TOP do
        if rows[#rows].own then table.remove(rows, #rows - 1) else table.remove(rows) end
      end
    else
      view.outside = #rows >= TOP and not own.blank
      if view.outside then view.gap = Value(last, rankKey) - mine + 1 end
      view.own = own
    end
  end
  for index = 1, #rows do rows[index].rank = index end
  self.viewCache = cached
  return view
end

-- Display helpers -----------------------------------------------------------------

-- "1,234" for whole numbers, one decimal for K/D, "-" for an unknown value.
function Scoreboard.Format(columns, key)
  local value = columns and columns[key]
  if value == nil then return "-" end
  if key == "kd" then return string.format("%.1f", value) end
  local text = string.format("%.0f", value)
  local formatted = text
  while true do
    local before
    formatted, before = string.gsub(formatted, "^(%d+)(%d%d%d)", "%1,%2")
    if before == 0 then break end
  end
  return formatted
end

-- The hex color (RRGGBB) of a class, a faction, or nil.
function Scoreboard.ClassColor(class)
  local colors = type(class) == "string" and RAID_CLASS_COLORS
  local color = type(colors) == "table" and colors[class]
  if type(color) == "table" and type(color.r) == "number" and type(color.g) == "number"
      and type(color.b) == "number" then
    return string.format("%02x%02x%02x", math.floor(color.r * 255 + 0.5), math.floor(color.g * 255 + 0.5),
      math.floor(color.b * 255 + 0.5))
  end
  return nil
end

local FACTION_COLORS = { Alliance = "408cff", Horde = "e64033" }
function Scoreboard.FactionColor(faction)
  return FACTION_COLORS[faction]
end

-- The name as drawn: class color for a player, faction color for a guild.
function Scoreboard.NameText(row, who)
  local color
  if who == "guilds" then color = Scoreboard.FactionColor(row.faction) else color = Scoreboard.ClassColor(row.class) end
  local name = tostring(row.name or "?")
  if color then return "|cff" .. color .. name .. "|r" end
  return name
end

-- "Updated 5m ago" or nil.
-- Decision 0110 § 6: while the companion does not help this player (no live
-- companion, no import younger than its stale age), the tab recommends it.
-- Independent of the map hint's on/off setting; never says how rankings travel.
Scoreboard.COMPANION_HINT = "Install the Warfront Companion for complete, up-to-date rankings."
function Scoreboard.CompanionHint()
  local download = WF.CompanionDownload
  if not download or not download.Available() then return nil end
  local companion = WF.Companion
  if companion and companion.Helping and companion:Helping() then return nil end
  return Scoreboard.COMPANION_HINT
end

function Scoreboard.UpdatedText(age)
  if type(age) ~= "number" then return nil end
  local span = WF.Campaign and WF.Campaign.Span
  if age < 60 then return "Updated just now" end
  if span then return "Updated " .. span(age) .. " ago" end
  return "Updated " .. math.floor(age / 60) .. " minutes ago"
end
