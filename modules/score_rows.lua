local WF = Warfront

-- Scoreboard rows from other players (decision 0146).
--
-- Every client announces its own row of the running campaign (the counters of
-- its war record) so a player without the companion appears in the Players
-- boards of everyone who hears it. Display only: a row never enters capture,
-- owners or any other shared state, and never feeds a gameplay rule.
--   * One producer per row: the chat or Battle.net sender (R1); a row never
--     names its player and is never passed on to anyone else.
--   * Total order (R5, R8): a row replaces the held one only when its counter
--     total is larger, or equal with a greater text. Duplicates, loss and
--     reordering end on the same row.
--   * Claimed values: a player can inflate only their own row (accepted by
--     the user, 2026-11-24, while players are few; hardening comes later).
--   * Bounded (R9): MAX_ROWS rows per scope, the one heard longest ago leaves.
--   * Saved: Ruleset:Module("scoreRows") = { schema, campaign, rows =
--     { [identity] = { b = body, t = epoch heard } } }, read back like remote
--     input. Display cache only; losing it loses no player data.
--
-- Guild rows (decision UW-0022, line SG): the counters a player earned in their
-- current guild, "<guild name in hex>;<row body>", held per sender and guild
-- under the same order, so the Guilds boards need no companion either. Saved in
-- the same module: guildCampaign, guilds = { [identity\nguild] = { b, t } }.

local SR = { revision = 0, sent = 0, received = 0, rejected = 0, linkSent = {} }
WF.ScoreRows = SR

local K = {
  REFRESH = 900, CHANGE_GAP = 60, FIRST_MIN = 30, FIRST_MAX = 90, MAX_ROWS = 300,
  MAX_VALUE = 999999999, TICK = 5, SCHEMA = 1,
  GUILD_NAME = 64, GUILDS_PER_SENDER = 3,
}
SR.K = K

-- Wire order of the counters: the scoreboard's STAT_KEYS without conf (only
-- the Worker can witness a capture).
local FIELDS = {
  "capO", "capS", "capC", "capW", "defO", "defS", "defC", "defW", "kills", "assists", "deaths",
  "gold", "wood", "atkF", "atkR", "atkM", "atkS", "garF", "garR", "garM",
}
SR.FIELDS = FIELDS
local FACTION = { A = "Alliance", H = "Horde" }
local FACTION_CODE = { Alliance = "A", Horde = "H" }

local nextTickAt, firstSendAt = 0, nil
local held, heldKey = nil, nil -- parsed rows of the stored campaign, and its saved table
local heldGuilds, guildsKey = nil, nil -- the same for the guild rows

local function Now()
  return WF.Now and WF.Now() or (GetTime and GetTime()) or 0
end

local function Wall()
  local value = WF.Epoch and WF.Epoch() or nil
  return type(value) == "number" and value > 0 and value or 0
end

local function Me()
  return WF.Capture and WF.Capture:Me() or nil
end

local function CampaignKey()
  local scoreboard = WF.Scoreboard
  return scoreboard and scoreboard.CampaignKey and scoreboard.CampaignKey() or nil
end

-- Wire ------------------------------------------------------------------------------

local function B36(value)
  if value <= 0 then return "0" end
  local digits, out = "0123456789abcdefghijklmnopqrstuvwxyz", ""
  while value > 0 do
    local d = value % 36
    out = string.sub(digits, d + 1, d + 1) .. out
    value = math.floor(value / 36)
  end
  return out
end

local function Count(value)
  if type(value) ~= "number" or value < 0 or value ~= math.floor(value) then return 0 end
  return value > K.MAX_VALUE and K.MAX_VALUE or value
end

-- "R,<A|H>,<class>,<race>,<20 base-36 counters>", or nil when the row is empty.
function SR.Body(stats, faction, classFile, raceFile)
  local code = FACTION_CODE[faction]
  if not code or type(stats) ~= "table" then return nil end
  if type(classFile) ~= "string" or not string.find(classFile, "^%u+$") or #classFile > 12 then classFile = "" end
  if type(raceFile) ~= "string" or not string.find(raceFile, "^%a+$") or #raceFile > 12 then raceFile = "" end
  local parts, total = { "R", code, classFile, raceFile }, 0
  for index = 1, #FIELDS do
    local value = Count(stats[FIELDS[index]])
    total = total + value
    parts[#parts + 1] = B36(value)
  end
  if total == 0 then return nil end
  return table.concat(parts, ",")
end

-- Strict parse: exact field count, known codes, bounded counters.
function SR.Parse(body)
  if type(body) ~= "string" or #body > 200 then return nil end
  local code, classFile, raceFile, rest = string.match(body, "^R,([AH]),(%u*),(%a*),([0-9a-z,]+)$")
  if not code or #classFile > 12 or #raceFile > 12 then return nil end
  local row, index, total = { faction = FACTION[code] }, 0, 0
  for text in string.gmatch(rest .. ",", "([^,]*),") do
    index = index + 1
    if index > #FIELDS or text == "" or #text > 6 then return nil end
    local value = tonumber(text, 36)
    if not value or value > K.MAX_VALUE then return nil end
    row[FIELDS[index]] = value
    total = total + value
  end
  if index ~= #FIELDS or total == 0 then return nil end
  row.class = classFile ~= "" and classFile or nil
  row.race = raceFile ~= "" and raceFile or nil
  row.total, row.body = total, body
  return row
end

-- The guild's saved key, the war record's own number for its name, or nil.
local function GuildKey(name)
  local war = WF.WarRecord
  if not war or not war.GuildId then return nil end
  return string.format("%.0f", war.GuildId(name))
end

-- A guild name safe to show: bounded, no control character nor escape.
local function GuildName(name)
  return type(name) == "string" and name ~= "" and #name <= K.GUILD_NAME and not string.find(name, "[%c|]")
end

-- "<guild name in hex>;<row body>", or nil.
function SR.GuildBody(name, stats, faction)
  local body = GuildName(name) and SR.Body(stats, faction)
  if not body then return nil end
  local hex = string.gsub(name, ".", function(c) return string.format("%02X", string.byte(c)) end)
  return hex .. ";" .. body
end

function SR.ParseGuild(body)
  if type(body) ~= "string" or #body > 340 then return nil end
  local hex, rest = string.match(body, "^([0-9A-F]+);(.+)$")
  if not hex or math.fmod(#hex, 2) ~= 0 then return nil end
  local name = string.gsub(hex, "%x%x", function(h) return string.char(tonumber(h, 16)) end)
  local row = GuildName(name) and SR.Parse(rest)
  if not row then return nil end
  row.name, row.body, row.class, row.race = name, body, nil, nil
  return row
end

-- Store ------------------------------------------------------------------------------

local function Root()
  local ruleset = WF.Ruleset
  local root = ruleset and ruleset.Module and ruleset:Module("scoreRows")
  if not root then return nil end
  if type(root.schema) == "number" and root.schema > K.SCHEMA then return nil end
  local key = CampaignKey()
  if not key then return nil end
  root.schema = K.SCHEMA
  -- A new campaign starts empty: the rows of the last one are dropped.
  if root.campaign ~= key or type(root.rows) ~= "table" then
    root.campaign, root.rows = key, {}
  end
  if root.guildCampaign ~= key or type(root.guilds) ~= "table" then
    root.guildCampaign, root.guilds = key, {}
  end
  return root
end

-- True when row must replace old (nil = nothing held).
local function Newer(row, old)
  return not old or row.total > old.total or (row.total == old.total and row.body > old.body)
end

-- The saved keys, listed first: loading may rename some.
local function Keys(saved)
  local keys = {}
  for key in pairs(saved) do keys[#keys + 1] = key end
  return keys
end

local function Held()
  local root = Root()
  if not root then return nil end
  if held and heldKey == root.rows then return held, root end
  held, heldKey = {}, root.rows
  local me = Me()
  local keys = Keys(root.rows)
  for index = 1, #keys do
    local key = keys[index]
    local saved = root.rows[key]
    local identity = type(key) == "string" and WF.Names.Unescape(key) or nil
    local row = identity and identity ~= me and type(saved) == "table" and SR.Parse(saved.b)
    if not row or identity ~= key then root.rows[key] = nil end
    if row and Newer(row, held[identity]) then
      row.char, row.seen = identity, type(saved.t) == "number" and saved.t or 0
      held[identity] = row
      root.rows[identity] = { b = row.body, t = row.seen }
    end
  end
  SR.revision = SR.revision + 1
  return held, root
end

local function Evict(rows, root)
  local count, oldest = 0, nil
  for identity, row in pairs(rows) do
    count = count + 1
    if not oldest or row.seen < rows[oldest].seen or (row.seen == rows[oldest].seen and identity < oldest) then
      oldest = identity
    end
  end
  if count >= K.MAX_ROWS and oldest then
    rows[oldest] = nil
    root.rows[oldest] = nil
  end
end

local function HeldGuilds()
  local root = Root()
  if not root then return nil end
  if heldGuilds and guildsKey == root.guilds then return heldGuilds, root end
  heldGuilds, guildsKey = {}, root.guilds
  local me = Me()
  local keys = Keys(root.guilds)
  for index = 1, #keys do
    local old = keys[index]
    local saved = root.guilds[old]
    local identity, key = string.match(type(old) == "string" and old or "", "^([^\n]+)\n(%d+)$")
    identity = identity and WF.Names.Unescape(identity) or nil
    local id = identity and identity .. "\n" .. key
    local row = identity and identity ~= me and type(saved) == "table" and SR.ParseGuild(saved.b)
    if row and GuildKey(row.name) ~= key then row = nil end
    if not row or id ~= old then root.guilds[old] = nil end
    if row and Newer(row, heldGuilds[id]) then
      row.char, row.guild, row.seen = identity, key, type(saved.t) == "number" and saved.t or 0
      heldGuilds[id] = row
      root.guilds[id] = { b = row.body, t = row.seen }
    end
  end
  SR.revision = SR.revision + 1
  return heldGuilds, root
end

-- Room for one more guild row: past GUILDS_PER_SENDER the sender's own oldest
-- leaves, past MAX_ROWS the oldest of all.
local function EvictGuild(rows, root, identity)
  local count, mine, oldest, oldestMine = 0, 0, nil, nil
  local function Older(id, than)
    return not than or rows[id].seen < rows[than].seen or (rows[id].seen == rows[than].seen and id < than)
  end
  for id, row in pairs(rows) do
    count = count + 1
    if Older(id, oldest) then oldest = id end
    if row.char == identity then
      mine = mine + 1
      if Older(id, oldestMine) then oldestMine = id end
    end
  end
  local drop = (mine >= K.GUILDS_PER_SENDER and oldestMine) or (count >= K.MAX_ROWS and oldest)
  if drop then
    rows[drop] = nil
    root.guilds[drop] = nil
  end
end

-- Receive ------------------------------------------------------------------------------

-- One row from its own player (identity = the event sender). True when taken
-- or already held.
function SR:OnLine(body, identity)
  self.received = self.received + 1
  local row = type(identity) == "string" and identity ~= "" and identity ~= Me() and SR.Parse(body)
  local rows, root
  if row then rows, root = Held() end
  if not rows then
    self.rejected = self.rejected + 1
    return false
  end
  local old = rows[identity]
  if old and (row.total < old.total or (row.total == old.total and row.body <= old.body)) then
    if row.body == old.body then
      old.seen = Wall()
      root.rows[identity] = { b = old.body, t = old.seen }
    end
    return true
  end
  if not old then Evict(rows, root) end
  row.char, row.seen = identity, Wall()
  rows[identity] = row
  root.rows[identity] = { b = row.body, t = row.seen }
  self.revision = self.revision + 1
  return true
end

-- One guild row from a member (identity = the event sender). True when taken
-- or already held.
function SR:OnGuildLine(body, identity)
  self.received = self.received + 1
  local row = type(identity) == "string" and identity ~= "" and identity ~= Me() and SR.ParseGuild(body)
  local key = row and GuildKey(row.name)
  local rows, root
  if key then rows, root = HeldGuilds() end
  if not rows then
    self.rejected = self.rejected + 1
    return false
  end
  local id = identity .. "\n" .. key
  local old = rows[id]
  if old and (row.total < old.total or (row.total == old.total and row.body <= old.body)) then
    if row.body == old.body then
      old.seen = Wall()
      root.guilds[id] = { b = old.body, t = old.seen }
    end
    return true
  end
  if not old then EvictGuild(rows, root, identity) end
  row.char, row.guild, row.seen = identity, key, Wall()
  rows[id] = row
  root.guilds[id] = { b = row.body, t = row.seen }
  self.revision = self.revision + 1
  return true
end

-- Guild rows of the running campaign, one per member and guild, never our own.
function SR:GuildRows()
  local out = {}
  for _, row in pairs(HeldGuilds() or {}) do out[#out + 1] = row end
  return out
end

-- Rows for the Players boards of the running campaign: { row... } with char,
-- faction, class, race and the counters, never our own.
function SR:Rows()
  local rows = Held()
  local out = {}
  if not rows then return out end
  for _, row in pairs(rows) do out[#out + 1] = row end
  return out
end

function SR:Count()
  local count = 0
  for _ in pairs(Held() or {}) do count = count + 1 end
  return count
end

-- Send ------------------------------------------------------------------------------

local function OwnBody()
  if not WF.WarRecord then return nil end
  local record, char = WF.WarRecord:Current()
  local scoreboard = WF.Scoreboard
  if not record or type(char) ~= "table" or not scoreboard then return nil end
  return SR.Body(scoreboard.StatsFromRecord(record), char.faction, char.class, char.race)
end

-- Our counters in the guild we are in now, or nil.
local function OwnGuildBody()
  local war = WF.WarRecord
  local key = war and war.GuildKey and war:GuildKey()
  if not key then return nil end
  local record = war:Current()
  local bucket = record and type(record.guilds) == "table" and record.guilds[key]
  local scoreboard = WF.Scoreboard
  if type(bucket) ~= "table" or not scoreboard then return nil end
  return SR.GuildBody(bucket.name, scoreboard.StatsFromRecord(bucket), bucket.faction)
end

-- The guild row, at the player row's own pace.
local function SendGuild(transport, now)
  if type(transport.SendGuildRow) ~= "function" then return end
  local body = OwnGuildBody()
  if not body then return end
  local changed = body ~= SR.lastGuild
  if (changed and now - (SR.guildSent or -K.CHANGE_GAP) >= K.CHANGE_GAP) or now >= (SR.nextGuild or 0) then
    local ok = transport:SendGuildRow(body)
    if ok then SR.sent = SR.sent + 1 end
    -- Refused (no channel yet, or a pause): asked again soon, not a refresh later.
    SR.lastGuild, SR.guildSent, SR.nextGuild = body, now, now + (ok and K.REFRESH or K.CHANGE_GAP)
  end
end

local function SendLinks(transport, body, now)
  local relay = WF.Relay
  if not relay or type(relay.BoardLinks) ~= "function" then return end
  local ok, ids = pcall(relay.BoardLinks, relay, now)
  if not ok or type(ids) ~= "table" then return end
  for i = 1, #ids do
    local id = ids[i]
    local last = SR.linkSent[id]
    if not last or last.body ~= body or now - last.at >= K.REFRESH then
      -- One link a tick, only when the lane is idle.
      if transport:SendBoard("L:" .. tostring(id), "SR", body) then
        SR.linkSent[id] = { body = body, at = now }
        SR.sent = SR.sent + 1
      end
      return
    end
  end
end

function SR:Tick(now)
  if now < nextTickAt then return end
  nextTickAt = now + K.TICK
  if not firstSendAt then
    firstSendAt = now + K.FIRST_MIN + math.random(0, K.FIRST_MAX - K.FIRST_MIN)
  end
  if now < firstSendAt then return end
  local transport = WF.Transport
  if not transport or type(transport.SendScoreRow) ~= "function" then return end
  local body = OwnBody()
  if not body then return end
  local changed = body ~= self.lastBody
  if (changed and now - (self.lastSent or -K.CHANGE_GAP) >= K.CHANGE_GAP) or now >= (self.nextSend or 0) then
    local ok = transport:SendScoreRow(body)
    if ok then self.sent = self.sent + 1 end
    self.lastBody, self.lastSent, self.guildBody = body, now, body
    self.nextSend = now + (ok and K.REFRESH or K.CHANGE_GAP)
  end
  if self.guildBody and transport:SendScoreRowGuild(self.guildBody) then self.guildBody = nil end
  SendGuild(transport, now)
  if self.lastBody then SendLinks(transport, self.lastBody, now) end
end

function SR:Summary()
  return "score rows held=" .. self:Count() .. " sent=" .. self.sent .. " received=" .. self.received
    .. " rejected=" .. self.rejected
end

-- Wiring ------------------------------------------------------------------------------

if CreateFrame then
  local frame = CreateFrame("Frame", "WarfrontScoreRowsFrame", WorldFrame)
  frame:SetScript("OnUpdate", function()
    local ok, err = pcall(SR.Tick, SR, Now())
    if not ok and WF.RecordError then WF.RecordError("score rows", err) end
  end)
end
