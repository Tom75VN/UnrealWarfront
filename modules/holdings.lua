Warfront = Warfront or {}

local WF = Warfront
local Holdings = {}

WF.Holdings = Holdings

-- Gold, wood, food and army follow the character from one device to another
-- (decision UW-0011). Each device reports only its own share of what the
-- character holds (what it holds minus what the other devices reported), under
-- its own stream id with a counter, and adds the other devices' latest shares
-- to its own. The rows read from the companion's data are this player's own
-- devices, never another player's; they are validated as any outside data.
--
-- WarfrontDB.scopes[bucket].holdings = { schema, chars = { [name] = {
--   s, n, v = {11}, o = {4}   -- this device's report, read by the companion
--   peers = { [stream] = { n, v } }, carry = {11}, kept = {11} } } }
-- v: gold, wood, food, the four units, then the four units already counted as
-- War effort. o: the order numbers op, gop, sop, aop. carry: what the shown
-- amounts cannot hold, above the cap (waiting) or below zero (still owed).
-- kept: this device's share it does not report (SHARED).
local SCHEMA = 1
local TICK = 5
local SLOTS = 11
local RESOURCE_COUNT = 3
local MAX_CHARACTERS = 50
local MAX_PEERS = 15
local MAX_ROWS = 16
local MAX_VALUE = 1000000
local MAX_ORDER = 1000000000
local MAX_WAITING = 3600
local ORDERS = { "op", "gop", "sop", "aop" }
-- Wood and food the devices report together at most: the limits of Warfront up to
-- 0.5.0, which loses what it receives above twice these (UW-0046). The rest stays
-- on the device that has it, and is reported as the others spend.
local SHARED = { [2] = 1000, [3] = 1500 }

local function GetGlobal(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  if _G then return _G[name] end
  return nil
end

local function Count(t)
  local n = 0
  for key in pairs(t) do n = n + 1 end
  return n
end

local function Clamp(value, least, most)
  if value < least then return least end
  if value > most then return most end
  return value
end

local function Whole(value, least, most)
  if type(value) ~= "number" or value ~= math.floor(value) or value < least or value > most then return nil end
  return value
end

local function List(source, length, least, most)
  if type(source) ~= "table" then return nil end
  local out = {}
  for i = 1, length do
    local value = Whole(source[i], least, most)
    if not value then return nil end
    out[i] = value
  end
  return out
end

local function Zeros(length)
  local out = {}
  for i = 1, length do out[i] = 0 end
  return out
end

local function Same(a, b)
  for i = 1, table.getn(a) do
    if a[i] ~= b[i] then return false end
  end
  return true
end

local function Stream(value)
  return type(value) == "string" and string.len(value) == 16 and not string.find(value, "[^A-Za-z0-9_%-]") and value or nil
end

-- The most one slot shows.
local function Cap(i)
  if i <= RESOURCE_COUNT then return WF.Economy.CAPS[WF.Economy.RESOURCES[i]] end
  local index = i - RESOURCE_COUNT
  if index > table.getn(WF.Army.ORDER) then index = index - table.getn(WF.Army.ORDER) end
  local unit = WF.Army.UNITS[WF.Army.ORDER[index]]
  return math.floor(WF.Army.RESERVE_CAPACITY / unit.size)
end

-- The part of this device's share to report, `reported` being its last one: what
-- is reported is never taken back, or two devices would do so in turn. The Worker
-- refuses more than four times a limit.
local function Reported(i, own, others, reported)
  if SHARED[i] then own = math.min(own, math.max(reported, SHARED[i] - others)) end
  local most = 4 * (SHARED[i] or Cap(i))
  return Clamp(own, -most, most)
end

-- What an older save still keeps, its last report being `before` and the newest one
-- `after`: a rise came out of it, and a fall only comes once all of it is spent.
local function StillKept(kept, before, after)
  return after < before and 0 or math.max(0, kept - (after - before))
end

-- What the character holds here, waiting units included.
local function Read(wallet, reserve)
  local out = {}
  for i = 1, RESOURCE_COUNT do out[i] = wallet[WF.Economy.RESOURCES[i]] end
  local units = table.getn(WF.Army.ORDER)
  for index = 1, units do
    local key = WF.Army.ORDER[index]
    out[RESOURCE_COUNT + index] = reserve[key] + (reserve.overflow and reserve.overflow[key] or 0)
    out[RESOURCE_COUNT + units + index] = reserve.uncredited and reserve.uncredited[key] or 0
  end
  return out
end

local function Put(reserve, field, key, value)
  local t = reserve[field]
  if value > 0 then
    if type(t) ~= "table" then
      t = {}
      reserve[field] = t
    end
    t[key] = math.min(value, MAX_WAITING)
  elseif t then
    t[key] = nil
    if not next(t) then reserve[field] = nil end
  end
end

-- Shows `total`: within the bounds in the wallet and the reserve, units above
-- them waiting in the reserve's overflow, the rest in carry.
local function Show(wallet, reserve, total, carry)
  for i = 1, RESOURCE_COUNT do
    local cap = Cap(i)
    local shown = Clamp(total[i], 0, cap)
    wallet[WF.Economy.RESOURCES[i]] = shown
    carry[i] = Clamp(total[i] - shown, -MAX_VALUE, cap)
  end
  local units = table.getn(WF.Army.ORDER)
  for index = 1, units do
    local key = WF.Army.ORDER[index]
    local i, j = RESOURCE_COUNT + index, RESOURCE_COUNT + units + index
    local shown = Clamp(total[i], 0, Cap(i))
    reserve[key] = shown
    Put(reserve, "overflow", key, total[i] - shown)
    carry[i] = Clamp(total[i], -MAX_VALUE, 0)
    Put(reserve, "uncredited", key, total[j])
    carry[j] = Clamp(total[j], -MAX_VALUE, 0)
  end
end

local function Orders(reserve)
  local out = {}
  for i = 1, table.getn(ORDERS) do out[i] = Clamp(reserve[ORDERS[i]] or 0, 0, MAX_ORDER) end
  return out
end

-- A number another device already used is never used again here.
local function MergeOrders(reserve, o)
  for i = 1, table.getn(ORDERS) do
    if o[i] > (reserve[ORDERS[i]] or 0) and o[i] < MAX_ORDER then reserve[ORDERS[i]] = o[i] end
  end
end

local function Others(peers)
  local out = Zeros(SLOTS)
  for stream, peer in pairs(peers) do
    for i = 1, SLOTS do out[i] = out[i] + peer.v[i] end
  end
  return out
end

local function CloudRows(me)
  local out = {}
  local cloud = GetGlobal("WarfrontCloud")
  if type(cloud) ~= "table" or cloud.schema ~= 1 or type(cloud.holdings) ~= "table" then return out end
  local scope = WF.Ruleset and WF.Ruleset:Scope()
  local region = WF.Ruleset and WF.Ruleset:Region()
  if not scope or not region then return out end
  local rows = cloud.holdings[tostring(region) .. ":" .. scope .. ":" .. me]
  if type(rows) ~= "table" then return out end
  for index = 1, MAX_ROWS do
    local row = rows[index]
    if type(row) ~= "table" then break end
    local s, n = Stream(row.s), Whole(row.n, 1, MAX_ORDER)
    local v, o = List(row.v, SLOTS, -MAX_VALUE, MAX_VALUE), List(row.o, 4, 0, MAX_ORDER)
    if s and n and v and o then out[table.getn(out) + 1] = { s = s, n = n, v = v, o = o } end
  end
  return out
end

local function Bucket()
  local storage = WF.Storage
  if not storage or storage.readOnly or not WF.Ruleset then return nil end
  local bucket = WF.Ruleset:Module("holdings")
  if not bucket then return nil end
  if type(bucket.schema) == "number" and bucket.schema > SCHEMA then return nil end
  bucket.schema = SCHEMA
  if type(bucket.chars) ~= "table" then bucket.chars = {} end
  return bucket
end

local function NewStream()
  local web = WF.WebSync
  return web and web.NewSecret and string.sub(web.NewSecret(), 1, 16) or nil
end

local function Clean(entry)
  if not Stream(entry.s) then
    entry.s, entry.n, entry.v, entry.o = NewStream(), 0, nil, nil
  end
  entry.n = Whole(entry.n, 0, MAX_ORDER) or 0
  entry.v = List(entry.v, SLOTS, -MAX_VALUE, MAX_VALUE) or Zeros(SLOTS)
  entry.o = List(entry.o, 4, 0, MAX_ORDER) or Zeros(4)
  entry.carry = List(entry.carry, SLOTS, -MAX_VALUE, MAX_VALUE) or Zeros(SLOTS)
  entry.kept = List(entry.kept, SLOTS, 0, MAX_VALUE) or Zeros(SLOTS)
  local peers = {}
  if type(entry.peers) == "table" then
    local count = 0
    for stream, peer in pairs(entry.peers) do
      local n = type(peer) == "table" and Whole(peer.n, 1, MAX_ORDER)
      local v = n and List(peer.v, SLOTS, -MAX_VALUE, MAX_VALUE)
      if v and Stream(stream) and stream ~= entry.s and count < MAX_PEERS then
        peers[stream] = { n = n, v = v }
        count = count + 1
      end
    end
  end
  entry.peers = peers
  return entry.s ~= nil
end

-- Records this device's share and applies the other devices'. Called every few
-- seconds, before the link to the companion is built and at logout; nothing
-- happens between two calls that the next one does not see.
function Holdings:Tick()
  local me = WF.Capture and WF.Capture:Me()
  if not me or not WF.Economy or not WF.Army then return false end
  local wallet, reserve = WF.Economy:Wallet(), WF.Army:Reserve()
  local bucket = wallet and reserve and Bucket()
  if not bucket then return false end
  if WF.Names then WF.Names.Adopt(bucket.chars, me) end
  -- The attacks launched on this device: only it gets their units back.
  if type(reserve.alocal) ~= "number" then reserve.alocal = reserve.aop end
  local rows = CloudRows(me)
  local current = Read(wallet, reserve)
  local entry = bucket.chars[me]
  if type(entry) ~= "table" then
    -- Nothing held, nothing received: nothing to keep.
    if table.getn(rows) == 0 and Same(current, Zeros(SLOTS)) and Same(Orders(reserve), Zeros(4)) then return false end
    if Count(bucket.chars) >= MAX_CHARACTERS then return false end
    entry = {}
    bucket.chars[me] = entry
  end
  if not Clean(entry) then return false end

  local carry, total = entry.carry, {}
  for i = 1, SLOTS do total[i] = current[i] + carry[i] end
  local others = Others(entry.peers)

  -- This save is older than what this device already sent (restored copy,
  -- lost session): take its own last share back, beside what it never sent.
  for index = 1, table.getn(rows) do
    local row = rows[index]
    if row.s == entry.s and row.n > entry.n then
      for i = 1, SLOTS do
        entry.kept[i] = StillKept(entry.kept[i], entry.v[i], row.v[i])
        total[i] = row.v[i] + others[i] + entry.kept[i]
      end
      entry.n, entry.v, entry.o = row.n, row.v, row.o
      MergeOrders(reserve, row.o)
    end
  end

  local own = {}
  for i = 1, SLOTS do
    local share = total[i] - others[i]
    own[i] = Reported(i, share, others[i], entry.v[i])
    entry.kept[i] = SHARED[i] and Clamp(share - own[i], 0, MAX_VALUE) or 0
  end
  local changed = not Same(own, entry.v) or not Same(Orders(reserve), entry.o)

  local known = Count(entry.peers)
  for index = 1, table.getn(rows) do
    local row = rows[index]
    if row.s ~= entry.s then
      local peer = entry.peers[row.s]
      if not peer and known < MAX_PEERS then
        known = known + 1
        peer = { n = 0 }
        entry.peers[row.s] = peer
      end
      if peer and row.n > peer.n then peer.n, peer.v = row.n, row.v end
      MergeOrders(reserve, row.o)
    end
  end
  local after = Others(entry.peers)
  for i = 1, SLOTS do total[i] = total[i] + after[i] - others[i] end

  if changed and entry.n < MAX_ORDER then entry.n, entry.v = entry.n + 1, own end
  entry.o = Orders(reserve)
  Show(wallet, reserve, total, carry)
  return true
end

-- Resources given back above their cap wait in carry and come back to the
-- wallet as room appears (Show). False when nothing can be kept here.
function Holdings:Keep(resource, amount)
  if not Whole(amount, 1, MAX_VALUE) or not self:Tick() then return false end
  local entry = Bucket().chars[WF.Capture:Me()]
  for i = 1, RESOURCE_COUNT do
    if WF.Economy.RESOURCES[i] == resource then
      entry.carry[i] = Clamp(entry.carry[i] + amount, -MAX_VALUE, MAX_VALUE)
      return true
    end
  end
  return false
end

local function SafeTick()
  local ok, err = pcall(Holdings.Tick, Holdings)
  if not ok and WF.RecordError then WF.RecordError("Holdings:Tick", err) end
end

local ticker

local function OnEnteringWorld()
  SafeTick()
  local timer = GetGlobal("C_Timer")
  if ticker or type(timer) ~= "table" or type(timer.NewTicker) ~= "function" then return end
  ticker = timer.NewTicker(TICK, SafeTick)
end

if WF.RegisterEvent then
  WF.RegisterEvent("PLAYER_ENTERING_WORLD", OnEnteringWorld)
  WF.RegisterEvent("PLAYER_LOGOUT", SafeTick)
end
