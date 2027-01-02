local WF = Warfront

-- Captures confirmed between players (decision UW-0021).
--
-- A client that accepted a capture first-hand (modules/witness.lua) says so for
-- every other player it counted in it. A capture of one player at one POI and
-- generation is confirmed once NEEDED distinct players said so. Display only:
-- it never enters capture, owners or any gameplay rule.
--   * Identity is the chat sender (R1); nobody confirms themself.
--   * A set union: duplicates, loss and reordering end on the same state (R8).
--   * Resent every REFRESH s while fewer than NEEDED others were heard saying it.
--   * Bounded (R9): MAX_OWN own, MAX_EVENTS held, MAX_PER_SENDER per sender;
--     a confirmed capture is never evicted.
--   * Saved: Ruleset:Module("confirms") = { schema, campaign,
--     mine = { [me] = { { s, k, t } } },
--     seen = { [name] = { [POI.generation] = { t, by = { name... } } } } },
--     read back like remote input. Display cache only.

local C = { revision = 0, sent = 0, received = 0, rejected = 0 }
WF.Confirms = C

local K = {
  NEEDED = 3, GAP = 60, FIRST_MIN = 5, FIRST_MAX = 30, LOGIN_MIN = 30, LOGIN_MAX = 90,
  REFRESH = 900, SPREAD = 120, HOUR = 3600, TICK = 5, MAX_OWN = 40, MAX_EVENTS = 1500,
  MAX_PER_SENDER = 200, MAX_BYTES = 170, SCHEMA = 1,
}
C.K = K
-- Weights by the POI id's type code (MMTTSS), the Worker's own.
local POINTS = { OP = 4, ST = 20, CP = 80, WC = 2 }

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

local function Valid(name)
  return type(name) == "string" and WF.Names ~= nil and WF.Names.Valid(name) and true or false
end

-- "POI.generation" -> its weight, or nil.
local function Weight(key)
  if type(key) ~= "string" or #key > 16 then return nil end
  local kind = string.match(key, "^%u%u(%u%u)%x%x%.[1-9]%d*$")
  return kind and POINTS[kind] or nil
end

-- Wire ------------------------------------------------------------------------------

local function Encode(name)
  return (string.gsub(name, "[^A-Za-z]", function(c) return string.format("~%02X", string.byte(c)) end))
end

local function Decode(text)
  local name = string.gsub(text, "~(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
  if Encode(name) ~= text or not Valid(name) then return nil end
  return name
end

-- Strict parse: { { s = name, k = key }... } or nil.
function C.Parse(body)
  if type(body) ~= "string" or body == "" or #body > K.MAX_BYTES then return nil end
  local list = {}
  for group in string.gmatch(body .. ";", "([^;]*);") do
    local encoded, events = string.match(group, "^([^=]+)=([^=]+)$")
    local name = encoded and Decode(encoded)
    if not name then return nil end
    for key in string.gmatch(events .. ",", "([^,]*),") do
      if not Weight(key) then return nil end
      list[#list + 1] = { s = name, k = key }
    end
  end
  return list
end

-- The first queued events that fit one line, grouped by player: body, count.
local function Build(queue)
  local order, events, size, count = {}, {}, 0, 0
  for index = 1, #queue do
    local item = queue[index]
    local list = events[item.s]
    local add = #item.k + 1 + (list and 0 or #Encode(item.s) + 1)
    if size + add > K.MAX_BYTES then break end
    if not list then
      list = {}
      events[item.s] = list
      order[#order + 1] = item.s
    end
    list[#list + 1] = item.k
    size, count = size + add, index
  end
  local groups = {}
  for index = 1, #order do
    groups[index] = Encode(order[index]) .. "=" .. table.concat(events[order[index]], ",")
  end
  return count > 0 and table.concat(groups, ";") or nil, count
end

-- Store ------------------------------------------------------------------------------

local heldSeen, heldMe = nil, nil
local totals, perSender, held = {}, {}, 0
local own, pending, covered = {}, {}, {}
local nextTickAt, refreshAt, sendAt, lastSent = 0, nil, 0, nil

local function Root()
  local ruleset = WF.Ruleset
  local root = ruleset and ruleset.Module and ruleset:Module("confirms")
  if not root then return nil end
  if type(root.schema) == "number" and root.schema > K.SCHEMA then return nil end
  local scoreboard = WF.Scoreboard
  local campaign = scoreboard and scoreboard.CampaignKey and scoreboard.CampaignKey() or nil
  if not campaign then return nil end
  root.schema = K.SCHEMA
  -- A new campaign starts empty.
  if root.campaign ~= campaign or type(root.seen) ~= "table" or type(root.mine) ~= "table" then
    root.campaign, root.seen, root.mine = campaign, {}, {}
  end
  return root
end

-- Drops the unconfirmed capture held longest; false when all are confirmed.
local function Evict(root)
  local oldName, oldKey, oldAt
  for name, events in pairs(root.seen) do
    for key, event in pairs(events) do
      if #event.by < K.NEEDED and (not oldAt or event.t < oldAt
          or (event.t == oldAt and name .. key < oldName .. oldKey)) then
        oldName, oldKey, oldAt = name, key, event.t
      end
    end
  end
  if not oldName then return false end
  for _, by in ipairs(root.seen[oldName][oldKey].by) do perSender[by] = (perSender[by] or 1) - 1 end
  root.seen[oldName][oldKey] = nil
  if not next(root.seen[oldName]) then root.seen[oldName] = nil end
  held = held - 1
  return true
end

-- One player says one capture of another. True when it was new.
local function Add(root, name, key, by)
  if by == name then return false end
  local event = root.seen[name] and root.seen[name][key]
  if event then
    if #event.by >= K.NEEDED then return false end
    for index = 1, #event.by do
      if event.by[index] == by then return false end
    end
  end
  if (perSender[by] or 0) >= K.MAX_PER_SENDER then return false end
  if not event then
    if held >= K.MAX_EVENTS and not Evict(root) then return false end
    root.seen[name] = root.seen[name] or {}
    event = { t = Wall(), by = {} }
    root.seen[name][key] = event
    held = held + 1
  end
  event.by[#event.by + 1] = by
  perSender[by] = (perSender[by] or 0) + 1
  if #event.by == K.NEEDED then
    totals[name] = (totals[name] or 0) + Weight(key)
    C.revision = C.revision + 1
  end
  return true
end

-- Reads the saved tables back once, like remote input.
local function Load()
  local root = Root()
  if not root then return nil end
  local me = Me()
  if heldSeen == root.seen and heldMe == me then return root end
  local saved = root.seen
  root.seen = {}
  totals, perSender, held = {}, {}, 0
  for name, events in pairs(saved) do
    if Valid(name) and type(events) == "table" then
      for key, event in pairs(events) do
        if Weight(key) and type(event) == "table" and type(event.by) == "table" then
          local at = type(event.t) == "number" and event.t or 0
          for index = 1, K.NEEDED do
            if Valid(event.by[index]) and Add(root, name, key, event.by[index]) then root.seen[name][key].t = at end
          end
        end
      end
    end
  end
  own, pending, covered = {}, {}, {}
  local mine = me and root.mine[me]
  if me then
    local kept = {}
    for index = 1, type(mine) == "table" and #mine or 0 do
      local item = mine[index]
      if type(item) == "table" and Valid(item.s) and item.s ~= me and Weight(item.k) and type(item.t) == "number" then
        kept[#kept + 1] = { s = item.s, k = item.k, t = item.t }
        own[item.s .. "=" .. item.k] = true
      end
    end
    while #kept > K.MAX_OWN do table.remove(kept, 1) end
    root.mine[me] = kept
  end
  heldSeen, heldMe = root.seen, me
  C.revision = C.revision + 1
  return root
end

-- Witness ------------------------------------------------------------------------------

-- A capture this client accepted first-hand: said for the capturer and every
-- participant counted, never for ourselves.
function C:OnWitness(capturer, poi, generation, participants)
  local me = Me()
  local root = me and Load()
  if not root or type(poi) ~= "string" or type(generation) ~= "number" then return end
  local key = poi .. "." .. string.format("%.0f", generation)
  if not Weight(key) then return end
  local names = { capturer }
  for index = 1, type(participants) == "table" and #participants or 0 do names[#names + 1] = participants[index] end
  local mine, done, now = root.mine[me], {}, Wall()
  local head = poi .. "."
  for index = 1, #names do
    local name = names[index]
    if Valid(name) and name ~= me and not done[name] then
      done[name] = true
      local recent = false
      for i = 1, #mine do
        local item = mine[i]
        if item.s == name and string.sub(item.k, 1, #head) == head and (item.k == key or now - item.t < K.HOUR) then
          recent = true
          break
        end
      end
      if not recent then
        mine[#mine + 1] = { s = name, k = key, t = now }
        while #mine > K.MAX_OWN do
          local old = table.remove(mine, 1)
          own[old.s .. "=" .. old.k] = nil
        end
        own[name .. "=" .. key] = true
        Add(root, name, key, me)
        if #pending == 0 then sendAt = Now() + math.random(K.FIRST_MIN, K.FIRST_MAX) end
        table.insert(pending, 1, { s = name, k = key })
        while #pending > K.MAX_OWN do table.remove(pending) end
      end
    end
  end
end

-- Receive ------------------------------------------------------------------------------

-- One line from a witness (identity = the event sender).
function C:OnLine(body, identity)
  self.received = self.received + 1
  local list = Valid(identity) and identity ~= Me() and C.Parse(body)
  local root = list and Load()
  if not root then
    self.rejected = self.rejected + 1
    return false
  end
  for index = 1, #list do
    local item = list[index]
    if item.s ~= identity then
      Add(root, item.s, item.k, identity)
      local id = item.s .. "=" .. item.k
      if own[id] then
        covered[id] = covered[id] or {}
        covered[id][identity] = true
      end
    end
  end
  return true
end

-- Read -----------------------------------------------------------------------------------

-- Confirmed points of a player in the running campaign, or nil.
function C:Points(name)
  if not Load() then return nil end
  return totals[name]
end

function C:Any()
  return Load() ~= nil and next(totals) ~= nil
end

-- Send ------------------------------------------------------------------------------

local function Refresh(mine)
  local queued = {}
  for index = 1, #pending do queued[pending[index].s .. "=" .. pending[index].k] = true end
  for index = #mine, 1, -1 do
    local item = mine[index]
    local id, others = item.s .. "=" .. item.k, 0
    for _ in pairs(covered[id] or {}) do others = others + 1 end
    if others < K.NEEDED and not queued[id] then pending[#pending + 1] = { s = item.s, k = item.k } end
  end
  covered = {}
end

function C:Tick(now)
  if now < nextTickAt then return end
  nextTickAt = now + K.TICK
  local me = Me()
  local root = me and Load()
  if not root then return end
  if not refreshAt then refreshAt = now + math.random(K.LOGIN_MIN, K.LOGIN_MAX) end
  if now >= refreshAt then
    refreshAt = now + K.REFRESH + math.random(0, K.SPREAD)
    Refresh(root.mine[me])
  end
  if #pending == 0 or now < sendAt or now - (lastSent or -K.GAP) < K.GAP then return end
  local body, count = Build(pending)
  local transport = WF.Transport
  if body and transport and type(transport.SendConfirm) == "function" and transport:SendConfirm(body) then
    for _ = 1, count do table.remove(pending, 1) end
    lastSent = now
    self.sent = self.sent + 1
  end
end

-- Wiring ------------------------------------------------------------------------------

if CreateFrame then
  local frame = CreateFrame("Frame", "WarfrontConfirmsFrame", WorldFrame)
  frame:SetScript("OnUpdate", function()
    local ok, err = pcall(C.Tick, C, Now())
    if not ok and WF.RecordError then WF.RecordError("confirms", err) end
  end)
end
