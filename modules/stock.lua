Warfront = Warfront or {}

local WF = Warfront
local Stock = {
  states = {},
  here = nil,
  sent = 0,
  received = 0,
}

WF.Stock = Stock

-- Shared stocks of the resource POIs (docs/gathering.md, decision 0048).
-- Resource POIs are never captured: the authority is only the present client
-- that computes the stock and announces it, of either faction. Values from the
-- V1 balance sheet (decision 0047, tools/balance_sim.py BALANCE).
local GATHER_TICK = 6 -- the sheet says 10 s
local GATHER_AMOUNT = 5
-- What one gatherer takes off a shared stock per minute: what the player is paid
-- (decision UW-0026). A stock whose state comes from a build up to OLD_DRAIN_LAST
-- or SHARE_DRAIN_LAST is followed at that build's own pace, so every client shows
-- its authority's stock. Changing the pace again needs one more such step.
local DRAIN_PER_MINUTE = GATHER_AMOUNT * 60 / GATHER_TICK
local OLD_DRAIN_PER_MINUTE = 30
local OLD_DRAIN_LAST = "0.3.0"
local SHARE_DRAIN_LAST = "0.5.0"
-- The stock and the refill of an average zone. Lines carry a stock on this scale
-- whatever the zone (decision UW-0047): never change these two without a new level.
local TYPES = {
  GOLD_MINE = { capacity = 320, regen = 9, resource = "gold", name = "Gold" },
  FARM = { capacity = 320, regen = 9, resource = "food", name = "Food" },
  FOREST = { capacity = 480, regen = 14, resource = "wood", name = "Wood" },
}
-- What each zone is rich in, in percent: gold, wood, food. The potentials of Unreal
-- Homefront (its data/world.lua); unrealCore/tools/test_core.lua compares them.
local ZONES = {
  Alterac = { 25, 30, 0 }, Arathi = { 20, 0, 65 }, Ashenvale = { 20, 65, 15 },
  Aszhara = { 20, 50, 20 }, Badlands = { 35, 0, 10 }, Barrens = { 40, 20, 25 },
  BlastedLands = { 40, 0, 10 }, BurningSteppes = { 35, 0, 0 }, Darkshore = { 15, 55, 20 },
  DeadwindPass = { 40, 0, 0 }, Desolace = { 35, 0, 20 }, DunMorogh = { 20, 10, 15 },
  Durotar = { 20, 0, 15 }, Duskwood = { 40, 35, 15 }, Dustwallow = { 20, 35, 45 },
  EasternPlaguelands = { 35, 25, 0 }, Elwynn = { 20, 65, 15 }, Felwood = { 20, 65, 0 },
  Feralas = { 20, 60, 20 }, Hilsbrad = { 20, 65, 0 }, Hinterlands = { 20, 55, 15 },
  LochModan = { 20, 15, 15 }, Moonglade = { 0, 60, 40 }, Mulgore = { 20, 15, 65 },
  Redridge = { 20, 0, 15 }, SearingGorge = { 35, 0, 0 }, Silithus = { 40, 0, 10 },
  Silverpine = { 15, 55, 20 }, StonetalonMountains = { 20, 65, 0 }, Stranglethorn = { 35, 45, 10 },
  SwampOfSorrows = { 20, 30, 50 }, Tanaris = { 45, 0, 15 }, Teldrassil = { 0, 65, 35 },
  ThousandNeedles = { 40, 0, 10 }, Tirisfal = { 20, 15, 50 }, UngoroCrater = { 25, 45, 30 },
  WesternPlaguelands = { 15, 15, 50 }, Westfall = { 20, 0, 65 }, Wetlands = { 20, 15, 55 },
  Winterspring = { 35, 40, 0 },
}
local ORDER = { gold = 1, wood = 2, food = 3 }
-- One line per gatherer every 30 s (decision UW-0007): the authority's X says it
-- is present, the others send P with the R cadence (75 s lifetime).
local PRESENCE_INTERVAL = 30
-- The authority's P waits past its next X, so it only goes out without one.
local AUTHORITY_PRESENCE_INTERVAL = 35
local STATE_INTERVAL = 30
local MIN_BROADCAST_GAP = 1
local AUTHORITY_SILENCE = 90
local ENTRY_GRACE = 3.5
local ELIGIBILITY_INTERVAL = 1
local SAVE_INTERVAL = 1
local MAX_GATHERERS = 40
local PLAUSIBILITY_SLACK = 5
local REPLY_MATCHES = 2
local REPLY_ANY = 4
local SYNC_QUERY = "STOCK"
local SYNC_JOIN_GAP = 12
local SYNC_INTERVAL = 8
local SYNC_REPLY_GAP = 3

Stock.TYPES = TYPES
Stock.GATHER_TICK = GATHER_TICK
Stock.GATHER_AMOUNT = GATHER_AMOUNT
Stock.SYNC_QUERY = SYNC_QUERY

local FACTION_KEYS = { H = true, A = true }
local CODE_STATUSES = { I = "IN", N = "NC", O = "OUT" }

local function Now()
  local now = WF.Now and WF.Now() or 0
  if type(now) ~= "number" then return 0 end
  return now
end

-- Wall clock, only to age the stocks saved across a restart (never on the wire).
local function Epoch()
  local epoch = WF.Epoch and WF.Epoch() or 0
  if type(epoch) ~= "number" then return 0 end
  return epoch
end

local function Floor(value)
  return math.floor(value + 0.0000001)
end

local function Record(kind, fields)
  if WF.Record then WF.Record(kind, fields) end
end

local function Print(text)
  if WF.Print then WF.Print(text) end
end

local function Int(text, maximum)
  if type(text) ~= "string" or not string.find(text, "^%d+$") or #text > 9 then
    return nil
  end
  local value = tonumber(text)
  if not value or value > maximum then return nil end
  return value
end

local function Me()
  return WF.Capture and WF.Capture:Me()
end

-- Areas and states ------------------------------------------------------------

function Stock:Resource(id)
  local map = WF.Map
  local area = map and type(id) == "string" and map.areas[id] or nil
  if area and area.enabled and TYPES[area.type] then return area end
  return nil
end

-- What a place holds, in percent of an average zone: 65 where the zone has none of
-- the resource, 100 at 25, 250 from 65 upwards (decision UW-0047).
function Stock.Percent(potential)
  if potential < 25 then return 65 + 35 * potential / 25 end
  return 100 + 150 * (math.min(potential, 65) - 25) / 40
end

-- capacity and regen are those of the zone: every place refills in the same time.
local infos = {} -- [type][map]
function Stock:Info(id)
  local area = self:Resource(id)
  if not area then return nil end
  local kind, map = infos[area.type], area.map or ""
  if not kind then kind = {}; infos[area.type] = kind end
  if not kind[map] then
    local base, zone = TYPES[area.type], ZONES[map]
    local capacity = math.floor(base.capacity * Stock.Percent(zone and zone[ORDER[base.resource]] or 25) / 100 + 0.5)
    kind[map] = { capacity = capacity, regen = base.regen * capacity / base.capacity, base = base.capacity,
      resource = base.resource, name = base.name }
  end
  return kind[map]
end

-- A stock on the scale of the lines, and back. Rounded up on the way out: what is
-- not empty never reads 0, and a relayed stock stays the same.
function Stock.ToLine(stock, info)
  return math.ceil(stock * info.base / info.capacity)
end

function Stock.FromLine(units, info)
  return math.floor(units * info.capacity / info.base)
end

function Stock:GetState(id)
  local st = self.states[id]
  if st then return st end
  local info = self:Info(id)
  st = {
    id = id, stock = info and info.capacity or 0, n = 0, epoch = 0, seq = 0,
    at = Now(), lastStateAt = -1000, lastBroadcastAt = -1000, known = false,
  }
  self.states[id] = st
  return st
end

-- What a gatherer takes a minute, on the scale of the lines, for an older version;
-- nil for one that counts as this one.
local function OldDrain(version)
  local compare = version and WF.Version and WF.Version.Compare
  local order = compare and compare(version, OLD_DRAIN_LAST)
  if order and order <= 0 then return OLD_DRAIN_PER_MINUTE end
  order = compare and compare(version, SHARE_DRAIN_LAST)
  return order and order <= 0 and DRAIN_PER_MINUTE or nil
end

local function Drain(oldDrain, info)
  return oldDrain and oldDrain * info.capacity / info.base or DRAIN_PER_MINUTE
end

-- Units per minute. A gathered stock refills only once nobody gathers, so each +5
-- paid is 5 less in the stock; the oldest authority still refills it meanwhile.
local function Rate(st, info)
  if st.n <= 0 then return info.regen end
  return (st.oldDrain == OLD_DRAIN_PER_MINUTE and info.regen or 0) - Drain(st.oldDrain, info) * st.n
end

-- stock(t) = clamp(stock + Rate x elapsed / 60): every client extrapolates the
-- last accepted state at its authority's pace.
function Stock.Level(st, info, now)
  local rate = Rate(st, info)
  -- Whole units only, rounded toward zero: re-anchoring every 30 s then never
  -- drains more than the gatherers took.
  local delta = rate * math.max(0, now - st.at) / 60
  if delta < 0 then delta = -Floor(-delta) else delta = Floor(delta) end
  local value = st.stock + delta
  if value < 0 then return 0 end
  if value > info.capacity then return info.capacity end
  return value
end

-- Moves the anchor to now, whole units only; the fraction of the unit under way
-- stays in st.at, so re-anchoring every 30 s neither adds nor loses resources.
local function Anchor(st, info, now)
  local rate = Rate(st, info)
  local delta = rate * math.max(0, now - st.at) / 60
  local whole
  if delta < 0 then whole = -Floor(-delta) else whole = Floor(delta) end
  local value = st.stock + whole
  if rate == 0 or value <= 0 or value >= info.capacity then
    if value < 0 then value = 0 end
    if value > info.capacity then value = info.capacity end
    st.stock, st.at = value, now
  else
    st.stock = value
    st.at = st.at + whole * 60 / rate
  end
end

-- Authority -------------------------------------------------------------------

function Stock:Send(kind, body, key)
  if not WF.Capture then return false end
  local ok = WF.Capture:Send(kind, body, key)
  if ok then self.sent = self.sent + 1 end
  return ok
end

-- A direct state (age 0) only from the authority; a relayed answer has age >= 1.
-- A direct one also proves its sender's presence, so faction and status ride
-- with it ("O" once the sender left).
function Stock:SendState(st, age)
  local here = self.here
  local status = here and here.id == st.id and here.status
  local code = status == "IN" and "I" or status == "NC" and "N" or "O"
  local faction = WF.Capture and WF.Capture:MyFaction() or "H"
  local units = Stock.ToLine(st.stock, self:Info(st.id))
  return self:Send("X", st.id .. "," .. st.epoch .. "," .. st.seq .. "," .. units .. "," .. st.n
    .. "," .. Floor(age or 0) .. "," .. faction .. "," .. code, "X," .. st.id)
end

function Stock:AuthorityStep(id, now, force)
  local st, info = self.states[id], self:Info(id)
  if not st or not info then return end
  local nH, nA = WF.Capture:Count(id, now)
  local n = nH + nA
  if n ~= st.n then
    -- The drain changes from now on: anchor before the new rate applies.
    Anchor(st, info, now)
    st.n = n
    st.recounted = true
  end
  local level = Stock.Level(st, info, now)
  local empty = level <= 0
  local resting = n == 0 and level >= info.capacity
  local transition = (empty and not st.empty) or (resting and not st.resting)
  st.empty, st.resting = empty, resting
  st.lastStateAt = now
  local elapsed = now - st.lastBroadcastAt
  local due = not resting and elapsed >= STATE_INTERVAL
  if force or transition or (st.recounted and elapsed >= MIN_BROADCAST_GAP) or due then
    Anchor(st, info, now)
    st.seq = st.seq + 1
    st.lastBroadcastAt = now
    st.recounted = nil
    return self:SendState(st, 0)
  end
end

function Stock:AuthorityLost(st, now)
  local me = Me()
  if st.authority and st.authority == me then return false end
  if st.authority then
    if not WF.Capture:HasPresence(st.id, st.authority, now) then return true end
    if not st.resting and now - st.lastStateAt > AUTHORITY_SILENCE then return true end
    return false
  end
  return true
end

function Stock:TakeOver(id, now)
  local st, info = self.states[id], self:Info(id)
  Anchor(st, info, now)
  st.oldDrain = nil -- From now on this client counts it.
  st.epoch = WF.Serial.Next(st.epoch)
  st.seq = 0
  st.authority = Me()
  st.epochHolder = st.authority
  st.known, st.provisional, st.restored = true, nil, nil
  st.hintSender = nil
  st.takeoverAt, st.explicitOut, st.replyAt = nil, nil, nil
  st.replyAny, st.replyMatch, st.syncReply = nil, nil, nil
  Record("STOCK_AUTHORITY", { id = id, epoch = st.epoch })
  self:AuthorityStep(id, now, true)
end

function Stock:IsIdleDepleted(st, info, now)
  return st.known and not st.provisional and st.n == 0 and self:AuthorityLost(st, now)
    and Stock.Level(st, info, now) < info.capacity
end

function Stock:Maintain(id, st, now)
  local me = Me()
  local info = self:Info(id)
  if not info then return end
  if st.authority and st.authority == me then
    self:AuthorityStep(id, now, false)
    return
  end
  if st.replyAt and now >= st.replyAt then
    if not st.syncReply or now >= (self.nextSyncReplyAt or 0) then
      if not st.syncReply or self:IsIdleDepleted(st, info, now) then
        if st.syncReply then self.nextSyncReplyAt = now + SYNC_REPLY_GAP end
        local sent = self:SendState(st, math.max(1, Floor(now - st.at)))
        if st.syncReply then Record("STOCK_SYNC_REPLY", { id = id, sent = sent }) end
      end
      st.replyAt, st.replyAny, st.replyMatch, st.syncReply = nil, nil, nil, nil
    end
  end
  local present = self.here and self.here.id == id and self.here.status and me
  if not self:AuthorityLost(st, now) then
    st.takeoverAt = nil
    return
  end
  if present then
    if not st.takeoverAt then
      local _, _, candidates = WF.Capture:Count(id, now)
      local rank = 0
      for index = 1, #candidates do
        if candidates[index] == me then rank = index - 1 end
      end
      local delay = 2 + 3 * rank
      if st.explicitOut and rank == 0 then delay = 0 end
      local earliest = now + delay
      if self.here.queryAt then
        -- Allow the entry retry and its reply to land before taking over.
        earliest = math.max(earliest, self.here.queryAt + 2 * ENTRY_GRACE + ELIGIBILITY_INTERVAL)
      end
      st.takeoverAt = earliest
    elseif now >= st.takeoverAt then
      self:TakeOver(id, now)
    end
  elseif st.n > 0 and (st.authority or st.explicitOut or now - st.lastStateAt > AUTHORITY_SILENCE) then
    -- Nobody we know of computes this stock any more: it only regenerates. A
    -- relayed count without authority is kept until the usual silence.
    Anchor(st, info, now)
    st.n = 0
    st.authority = nil
  end
end

-- Reception -------------------------------------------------------------------

function Stock:Reject(reason, sender)
  return WF.Capture:Reject(reason, sender)
end

-- An OUT, or a presence elsewhere, releases the authority it held (decision 0028).
function Stock:OnDrop(id, sender)
  local st = self.states[id]
  if st and st.authority == sender then
    st.authority = nil
    st.explicitOut = true
    st.takeoverAt = nil
  end
end

function Stock:SeeReply(st, sender, matches)
  if not st.replyAt then return end
  st.replyAny = st.replyAny or {}
  st.replyMatch = st.replyMatch or {}
  st.replyAny[sender] = true
  if matches then st.replyMatch[sender] = true end
  local any, match = 0, 0
  for name in pairs(st.replyAny) do any = any + 1 end
  for name in pairs(st.replyMatch) do match = match + 1 end
  if match >= REPLY_MATCHES or any >= REPLY_ANY then
    st.replyAt, st.replyAny, st.replyMatch, st.syncReply = nil, nil, nil, nil
  end
end

function Stock:OnQuery(sender, id, now)
  local st = self.states[id]
  -- Provisional and restored stocks came from elsewhere: never relayed.
  if not st or not st.known or st.provisional then return true end
  if st.authority and st.authority == Me() then
    self:AuthorityStep(id, now, true)
  else
    if not st.replyAt then st.replyAt = now + 0.5 + math.random() * 2.5 end
    st.syncReply = nil
  end
  return true
end

function Stock:OnJoined(now)
  now = now or Now()
  if self.lastSyncAt and now - self.lastSyncAt < SYNC_JOIN_GAP then return end
  self.lastSyncAt, self.syncAt, self.syncAttempts, self.syncSent = now, now + 1, 0, 0
end

function Stock:OnSyncQuery(now)
  if now < (self.nextSyncQueryAt or 0) then return true end
  self.nextSyncQueryAt = now + SYNC_REPLY_GAP
  local here = self.here
  local active = here and here.status and self.states[here.id]
  if active and active.authority and active.authority == Me() and now >= (self.nextSyncReplyAt or 0) then
    local info = self:Info(active.id)
    if info and Stock.Level(active, info, now) < info.capacity then
      self.nextSyncReplyAt = now + SYNC_REPLY_GAP
      local sent = self:AuthorityStep(active.id, now, true)
      Record("STOCK_SYNC_REPLY", { id = active.id, sent = sent })
    end
  end
  for id, st in pairs(self.states) do
    local info = self:Info(id)
    if not st.replyAt and info and self:IsIdleDepleted(st, info, now) then
      st.replyAt, st.syncReply = now + 0.5 + math.random() * 2.5, true
    end
  end
  return true
end

-- parts: the X fields after the event id, starting with the POI.
function Stock:ParseState(parts)
  if #parts ~= 8 then return nil, "bad X field count" end
  local info = self:Info(parts[1])
  if not info then return nil, "unknown resource POI" end
  local f = {
    id = parts[1],
    epoch = Int(parts[2], WF.Serial.MAX),
    seq = Int(parts[3], 100000000),
    stock = Int(parts[4], info.base),
    n = Int(parts[5], MAX_GATHERERS),
    age = Int(parts[6], 3600),
    faction = parts[7],
    status = CODE_STATUSES[parts[8]],
  }
  if not f.epoch or not f.seq or not f.stock or not f.n or not f.age then return nil, "bad X number" end
  if not FACTION_KEYS[f.faction] or not f.status then return nil, "bad X sender" end
  f.stock = Stock.FromLine(f.stock, info)
  return f
end

-- Plausibility between two states of the same producer only (rule R6).
function Stock:CheckPlausible(st, f, now)
  local info = self:Info(st.id)
  local elapsed = math.max(0, now - st.lastStateAt)
  if f.stock > st.stock + info.regen * elapsed / 60 + PLAUSIBILITY_SLACK then
    return false, "implausible stock rise"
  end
  local drain = Drain(f.oldDrain, info)
  if f.stock < st.stock - drain * MAX_GATHERERS * elapsed / 60 - PLAUSIBILITY_SLACK then
    return false, "implausible stock drop"
  end
  return true
end

function Stock:OnStateMessage(sender, f, now)
  local id = f.id
  local st = self:GetState(id)
  local me = Me()
  if f.age == 0 then
    local stays = f.status ~= "OUT"
    if not stays and not WF.Capture:HasPresence(id, sender, now) then
      return self:Reject("stock without presence", sender)
    end
    WF.Capture:RefreshPresence(id, sender, now)
    -- A provisional or restored stock never refuses a live one.
    if st.known and not st.provisional then
      if WF.Serial.Newer(st.epoch, f.epoch) then return self:Reject("old stock epoch", sender) end
      if f.epoch == st.epoch then
        local holder = st.authority or st.epochHolder
        if holder and holder ~= sender then
          if not (sender < holder) then return self:Reject("stock authority conflict lost", sender) end
        else
          if f.seq <= st.seq then return self:Reject("stock sequence already seen", sender) end
          local ok, reason = self:CheckPlausible(st, f, now)
          if not ok then return self:Reject(reason, sender) end
        end
      end
    end
    -- Only an accepted state counts as the sender's P: a late or repeated one
    -- never brings back a player who left.
    if stays then WF.Capture:OnPresenceMessage(sender, id, f.faction, f.status, now, "R") end
  else
    -- A relayed answer: a starting point for display, never relayed again and
    -- never stronger than a direct state.
    self:SeeReply(st, sender, f.epoch == st.epoch and f.seq == st.seq)
    if st.known then
      if not st.provisional then return true end
      if f.epoch == st.epoch then
        if f.seq < st.seq or (f.seq == st.seq and sender >= st.hintSender) then return true end
      elseif not WF.Serial.Newer(f.epoch, st.epoch) then
        return true
      end
    end
    st.stock, st.n, st.epoch, st.seq = f.stock, f.n, f.epoch, f.seq
    st.oldDrain = f.oldDrain
    st.at = now - f.age
    st.lastStateAt = st.at
    st.known, st.provisional, st.restored = true, true, nil
    st.hintSender = sender
    st.authority, st.epochHolder = nil, nil
    if self.lastSyncAt and now - self.lastSyncAt <= SYNC_JOIN_GAP + SYNC_INTERVAL then
      Record("STOCK_SYNC_RECEIVE", { id = id, epoch = f.epoch, seq = f.seq })
    end
    return true
  end
  local wasMine = st.authority ~= nil and st.authority == me
  if not st.known and self.lastSyncAt and now - self.lastSyncAt <= SYNC_JOIN_GAP + SYNC_INTERVAL then
    Record("STOCK_SYNC_RECEIVE", { id = id, epoch = f.epoch, seq = f.seq })
  end
  st.stock, st.n, st.epoch, st.seq = f.stock, f.n, f.epoch, f.seq
  st.oldDrain = f.oldDrain
  st.at = now
  st.lastStateAt = now
  st.known, st.provisional, st.restored = true, nil, nil
  st.hintSender = nil
  st.authority = sender
  st.epochHolder = sender
  st.takeoverAt, st.explicitOut, st.replyAt = nil, nil, nil
  st.replyAny, st.replyMatch, st.syncReply = nil, nil, nil
  st.recounted = nil
  if wasMine then Record("STOCK_STEP_DOWN", { id = id, winner = sender }) end
  return true
end

-- Routed by Capture:OnMessage after echo, identity and quota checks.
function Stock:OnMessage(kind, parts, sender, now)
  self.received = self.received + 1
  local id = parts[1]
  if kind == "X" then
    local f, err = self:ParseState(parts)
    if not f then return self:Reject(err, sender) end
    f.oldDrain = OldDrain(WF.Capture.lineVersion)
    return self:OnStateMessage(sender, f, now)
  end
  if kind == "Q" and id == SYNC_QUERY then
    if #parts ~= 1 then return self:Reject("bad stock sync query", sender) end
    return self:OnSyncQuery(now)
  end
  if not self:Resource(id) then return self:Reject("unknown resource POI", sender) end
  if kind == "P" then
    -- Gatherers only use the R cadence: a vanished one drains at most 75 s.
    local status = CODE_STATUSES[parts[3]]
    if #parts ~= 4 or not FACTION_KEYS[parts[2]] or not status or parts[4] ~= "R" then
      return self:Reject("bad P", sender)
    end
    return WF.Capture:OnPresenceMessage(sender, id, parts[2], status, now, "R")
  elseif kind == "Q" then
    if #parts ~= 1 then return self:Reject("bad Q", sender) end
    return self:OnQuery(sender, id, now)
  end
  return self:Reject("unknown kind", sender)
end

-- Local player ----------------------------------------------------------------

function Stock:Full(id)
  local info = self:Info(id)
  return info ~= nil and WF.Economy ~= nil and WF.Economy:Full(info.resource)
end

-- Same eligibility as capture, plus room in the inventory for this resource.
function Stock:UpdateHere(now, force)
  local here = self.here
  local capture = WF.Capture
  if not here or not capture then return end
  local me = capture:Me()
  local faction = capture:MyFaction()
  if not me or not faction then
    here.status, here.reason, here.nextGatherAt = nil, "faction unknown", nil
    return
  end
  local talk, lockReason = capture:CanTalk()
  if not talk then
    here.status, here.reason, here.nextGatherAt = nil, lockReason, nil
    return
  end
  local status, reason = capture:Eligibility()
  if status == "IN" and self:Full(here.id) then status, reason = "NC", "inventory full" end
  local changed = status ~= here.status
  here.status, here.reason = status, reason
  capture:SetPresence(here.id, me, faction, status, now)
  local st = self.states[here.id]
  local last, interval = here.lastPresenceAt, PRESENCE_INTERVAL
  if st and st.authority == me then
    last, interval = math.max(last, st.lastBroadcastAt), AUTHORITY_PRESENCE_INTERVAL
  end
  if force or changed or now - last >= interval then
    here.lastPresenceAt = now
    capture:SendPresence(here.id, status, "R")
  end
  if status == "IN" then
    if not here.nextGatherAt then here.nextGatherAt = now + GATHER_TICK end
  else
    here.nextGatherAt = nil
  end
  if not st.known then
    if not here.queryAt then
      here.queryAt = now
      self:Send("Q", here.id)
    elseif not here.retriedQuery and now >= here.queryAt + ENTRY_GRACE then
      here.retriedQuery = true
      self:Send("Q", here.id)
    end
  end
end

-- The local gathering tick credits this character only, from its own extrapolation;
-- no message handler ever credits anything (rule R4).
function Stock:Gather(now)
  local here = self.here
  if not here or here.status ~= "IN" or not here.nextGatherAt or now < here.nextGatherAt then return end
  here.nextGatherAt = here.nextGatherAt + GATHER_TICK
  local info = self:Info(here.id)
  if not info or not WF.Economy then return end
  local level = Stock.Level(self:GetState(here.id), info, now)
  local amount = math.min(GATHER_AMOUNT, level)
  if amount <= 0 then return end
  local added = WF.Economy:Add(info.resource, amount)
  here.gathered = (here.gathered or 0) + added
  if added > 0 and WF.ScoreFloat then pcall(WF.ScoreFloat.Gathered, WF.ScoreFloat, info.resource, added) end
end

function Stock:Enter(id, now)
  self.here = { id = id, lastPresenceAt = -1000 }
  self:GetState(id)
  self:UpdateHere(now, true)
end

function Stock:Leave(id, now)
  local here = self.here
  self.here = nil
  local me = Me()
  if me then WF.Capture:SetPresence(id, me, nil, "OUT", now) end
  local st = self.states[id]
  if st and me and st.authority == me then
    -- The last state, without this player, goes out before OUT.
    self:AuthorityStep(id, now, true)
    st.authority = nil
  end
  if st then st.takeoverAt = nil end
  if here and here.status then WF.Capture:SendPresence(id, "OUT", "R") end
end

function Stock:OnPresenceChange(area, previous)
  local now = Now()
  if previous and self.here and self.here.id == previous.id then self:Leave(previous.id, now) end
  if area and self:Resource(area.id) then self:Enter(area.id, now) end
end

-- Persistence -----------------------------------------------------------------

-- Stocks below capacity survive /reload and logout, so a reload never refills
-- a mine; they are restored with n = 0 and never relayed nor broadcast as such.
-- Saved on the scale of the lines, which every version reads the same way.
function Stock:Save(now)
  if not self.loaded then self:Load() end
  if not self.loaded then return end
  local bucket = WF.Economy and WF.Economy:RealmBucket()
  if not bucket then return end
  local stocks = bucket.stocks
  if type(stocks) ~= "table" then stocks = {}; bucket.stocks = stocks end
  local wall = Epoch()
  for id in pairs(stocks) do
    local st, info = self.states[id], self:Info(id)
    if not st or not info or not (st.known or st.restored)
        or (Stock.Level(st, info, now) >= info.capacity and st.n == 0) then stocks[id] = nil end
  end
  for id, st in pairs(self.states) do
    local info = self:Info(id)
    if info and (st.known or st.restored) then
      local level = Stock.Level(st, info, now)
      if level < info.capacity or st.n > 0 then
        local entry = stocks[id]
        if type(entry) ~= "table" then entry = {}; stocks[id] = entry end
        entry.stock, entry.t, entry.epoch = Stock.ToLine(level, info), wall, st.epoch
      end
    end
  end
end

function Stock:Load()
  local bucket = WF.Economy and WF.Economy:RealmBucket()
  if not bucket then return end
  local now, wall = Now(), Epoch()
  for id, entry in pairs(bucket.stocks) do
    local info = self:Info(id)
    local stock, t = type(entry) == "table" and tonumber(entry.stock), type(entry) == "table" and tonumber(entry.t)
    if info and stock and t and stock >= 0 then
      local level = math.min(info.capacity, Stock.FromLine(Floor(stock), info) + Floor(info.regen * math.max(0, wall - t) / 60))
      local st = self:GetState(id)
      if level < info.capacity and not st.known then
        st.stock, st.at, st.n = level, now, 0
        -- Not known yet: its 0 means "no epoch"; a saved epoch outside the
        -- serial space is ignored (decision 0083).
        local saved = tonumber(entry.epoch)
        if saved and saved >= 0 and saved <= WF.Serial.MAX then st.epoch = math.floor(saved) end
        st.restored = true
      end
    end
  end
  self.loaded = true
end

-- Driver ----------------------------------------------------------------------

function Stock:Tick(now)
  if not self.loaded then self:Load() end
  if not self.loaded then return end
  -- Held, never dropped, while this client may not talk (below level 5): it
  -- leaves as soon as it can (decision UW-0008, as decision 0066 for owners).
  if self.syncAt and now >= self.syncAt and (not WF.Capture or WF.Capture:CanTalk()) then
    self.syncAttempts = self.syncAttempts + 1
    local sent = self:Send("Q", SYNC_QUERY, "Q," .. SYNC_QUERY)
    if sent then self.syncSent = self.syncSent + 1 end
    Record("STOCK_SYNC_REQUEST", { attempt = self.syncAttempts, sent = sent })
    if self.syncSent >= 2 or self.syncAttempts >= 4 then
      self.syncAt = nil
    else
      self.syncAt = now + (sent and SYNC_INTERVAL or ELIGIBILITY_INTERVAL)
    end
  end
  if self.here and (not self.lastEligibilityAt or now - self.lastEligibilityAt >= ELIGIBILITY_INTERVAL) then
    self.lastEligibilityAt = now
    self:UpdateHere(now, false)
  end
  for id, st in pairs(self.states) do self:Maintain(id, st, now) end
  self:Gather(now)
  if not self.lastSaveAt or now - self.lastSaveAt >= SAVE_INTERVAL then
    self.lastSaveAt = now
    self:Save(now)
  end
end

-- Display ---------------------------------------------------------------------

local function Duration(seconds)
  local minutes = math.floor(seconds / 60 + 0.5)
  if minutes < 1 then return "less than 1 min" end
  return minutes .. " min"
end

function Stock:View(id, now)
  local info = self:Info(id)
  if not info then return nil end
  now = now or Now()
  local st = self.states[id]
  local level = st and Stock.Level(st, info, now) or info.capacity
  local n = st and st.n or 0
  local known = st ~= nil and (st.known or st.restored)
  local status, fullIn
  if not known then
    status = "Not observed yet: full unless gathered"
  elseif n > 0 then
    status = level <= 0 and ("Empty, " .. n .. " gatherer(s)") or ("Being gathered by " .. n .. " player(s)")
  elseif level >= info.capacity then
    status = "Full"
  else
    fullIn = (info.capacity - level) * 60 / info.regen
    status = "Regenerating, full in " .. Duration(fullIn)
  end
  return {
    id = id, resource = info.resource, name = info.name, level = level, capacity = info.capacity,
    n = n, known = known, status = status, fullIn = fullIn,
    here = self.here ~= nil and self.here.id == id,
  }
end

function Stock:TooltipInfo(id, now)
  return self:View(id, now)
end

-- Data for the HUD while the player stands in a resource POI.
function Stock:GetHud(now)
  local here = self.here
  if not here then return nil end
  local area = self:Resource(here.id)
  local view = area and self:View(here.id, now)
  if not view then return nil end
  local cap = WF.Economy and WF.Economy.CAPS[view.resource] or 0
  return {
    id = here.id, area = area, resource = view, status = here.status, reason = here.reason,
    owned = WF.Economy and WF.Economy:Get(view.resource) or 0, cap = cap,
  }
end

function Stock:PrintStatus()
  if WF.Economy then
    local wallet = WF.Economy:Wallet()
    if wallet then
      Print("resources gold " .. wallet.gold .. "/" .. WF.Economy.CAPS.gold
        .. "  wood " .. wallet.wood .. "/" .. WF.Economy.CAPS.wood
        .. "  food " .. wallet.food .. "/" .. WF.Economy.CAPS.food)
    else
      Print("resources unavailable (no saved data or identity yet)")
    end
  end
  local hud = self:GetHud()
  if hud then
    Print(hud.resource.name .. " stock " .. hud.resource.level .. "/" .. hud.resource.capacity
      .. " - " .. hud.resource.status .. " - you: " .. tostring(hud.status or "not counted")
      .. (hud.reason and (" (" .. hud.reason .. ")") or ""))
  else
    Print("not in a gold mine, forest or farm")
  end
end

if WF.Presence and WF.Presence.OnChange then
  WF.Presence:OnChange(function(area, previous)
    Stock:OnPresenceChange(area, previous)
  end)
end

if WF.RegisterEvent then
  -- Fires on logout, quit and /reload, before SavedVariables are written.
  WF.RegisterEvent("PLAYER_LOGOUT", function()
    Stock:Save(Now())
  end)
end
