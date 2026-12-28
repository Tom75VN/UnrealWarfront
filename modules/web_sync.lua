Warfront = Warfront or {}

local WF = Warfront

-- Android startup/logout handoffs (UW-0001, UW-0002, UW-0005). The Settings
-- option covers the login page only; logout always uploads (UW-0012). The native
-- companion and browser consume the same data payload. With the app set up, every
-- link goes to the app and the page never opens (UW-0016, UW-0020). Nothing
-- opens after a /reload, only at a login (UW-0020).
-- The Worker revalidates everything. HOST=nil disables both routes.
--
-- Windows desktop (UW-0002): the same link when no companion is installed,
-- within the verified Windows logout link limit (compat
-- api.launch_url_opens_browser). A companion stamps the shared cloud file
-- whenever it runs (desktop, UW-0016); it also counts as present when it wrote
-- this character's import recently (Import:Age below COMPANION_FRESH).
--
-- Device links (phase 5, companion repository docs/contract.md § Device links):
-- the secret exists on every platform with an address, so the desktop
-- companion reads it from WarfrontDB.webSync and the Worker knows that its key
-- and the page's belong to one player. Frame timings are gathered into it for
-- the first POOL_FRAMES frames before it is made.
--
-- Link data, parsed by the page as data only (never run):
--   WarfrontLink = { v = 1, secret = "<32 base64url chars>", n = <link number>,
--     char = "<Name>", bucket = "<region>:<SCOPE>" }
--   WarfrontDB = { addonVersion, channelLevel, scopeSchema,
--     scopes = { [bucket] = <this map's bucket> } }
-- secret: random, kept in WarfrontDB.webSync. The page pins it at first use and
--   sends nothing from a link carrying another one without the player's
--   confirmation: a page or app opening a forged link cannot use the player's key.
-- n: max(epoch, last + 1). It still increases when the logout write is lost
--   (compat savedvariables.reload_skips_player_logout_writes); the page skips a
--   link it already used.
-- Only the newest witness entries ride along (the page remembers what it sent);
-- a link that would still be too long is not opened and is logged.
local WebSync = {
  -- The page's address, "https://<host>/". Set together with the production
  -- deployment (decision UW-0001); nil keeps every path below inert.
  HOST = "https://play.warfront.dpdns.org/",
  PREFIX = "#wf1.",
  -- Longest link measured through LaunchURL on Android (40 KB, 2026-12 phone tests).
  MAX_URL = 40000,
  -- Tested intact from Exit Game on Windows (2026-12-18).
  DESKTOP = true,
  DESKTOP_MAX_URL = 16000,
  -- Seconds since this character first saw its current import (Import:Age)
  -- below which a desktop companion counts as running: the page stays closed.
  COMPANION_FRESH = 43200,
  -- Seconds a desktop companion's stamp counts (30 days): an uninstalled one
  -- gives the page back after that.
  COMPANION_KEPT = 2592000,
  POOL_FRAMES = 120,
  WITNESS_KEEP = { 100, 20 },
  MAX_DEPTH = 24,
  MAX_PASTE = 349620, -- Signed envelope around a 256 KiB canonical import.
  MAX_PARTNER = 200000, -- What the partner addon adds to a paste (Join).
  -- Pasted copies kept in the save (UW-0014): characters, and bytes in all
  -- (the companion reads a save of 8 MiB at most).
  PASTE_KEPT = 8,
  PASTE_TOTAL = 1048576,
  PASTE_RETRIES = 5,
  PASTE_RETRY = 3,
  SECRET_LENGTH = 32,
  MAX_N = 2147483647,
  NATIVE_PREFIX = "unrealwarfront://sync?payload=",
  -- One smooth second: the page leaves before the catch-up digest (UW-0013).
  LOGIN_SMOOTH = 1,
  LOGIN_GAP = 0.5,
  LOGIN_TIMEOUT = 60,
  -- Companion app (UW-0010, UW-0017): the app writes a second,
  -- load-on-demand copy of the cloud data while the game runs on. A frame
  -- this long means the game was paused behind it.
  LIVE_ADDON = "unrealWarfront_CloudNow",
  RETURN_GAP = 1.5,
  RETURN_SMOOTH = 0.5,
  -- The app syncs behind the running game and cannot say when it is done:
  -- its copy is read once, this long after the link.
  RETURN_WAIT = 20,
  RETURN_TIMEOUT = 600,
  -- Reload or login (UW-0020): the session stamp is refreshed this often, and
  -- a world entry this soon after it, with no logout or quit since, is a reload.
  LIVE_EVERY = 30,
  RELOAD_GAP = 300,
}
WF.WebSync = WebSync

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local DIGITS, VALUES = {}, {}
for i = 1, 64 do
  local digit = string.sub(ALPHABET, i, i)
  DIGITS[i - 1], VALUES[digit] = digit, i - 1
end

local function GetGlobal(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  return nil
end

local function Truth(value)
  if WF.Compat and WF.Compat.Truth then return WF.Compat.Truth(value) end
  return value ~= nil and value ~= false and value ~= 0
end

local function Record(kind, fields)
  if WF.Storage and WF.Storage.AddLog and not WF.Storage.readOnly then WF.Storage:AddLog(kind, fields or {}) end
end

local function Db()
  local storage = WF.Storage
  if not storage or not storage.GetDB or storage.readOnly then return nil end
  local db = storage:GetDB()
  if type(db) ~= "table" then return nil end
  return db
end

local function HostValid(host)
  return type(host) == "string" and string.find(host, "^https://[%w%.%-]+/$") ~= nil
end

local function OnAndroid()
  local android = GetGlobal("IsAndroidClient")
  if type(android) ~= "function" then return false end
  local ok, yes = pcall(android)
  return ok and Truth(yes) and true or false
end
WebSync.OnAndroid = OnAndroid

-- True once the page's address is known, on the Android client, or on the
-- desktop client once DESKTOP and its measured length are set: Settings then
-- offers the "Sync at login" option.
function WebSync:Supported()
  if not HostValid(self.HOST) or type(GetGlobal("LaunchURL")) ~= "function" then return false end
  if OnAndroid() then return true end
  return self.DESKTOP == true and type(self.DESKTOP_MAX_URL) == "number" and self.DESKTOP_MAX_URL > 0
end

-- The longest link this client opens.
function WebSync:MaxUrl()
  if OnAndroid() then return self.MAX_URL end
  return math.min(self.MAX_URL, tonumber(self.DESKTOP_MAX_URL) or 0)
end

-- A desktop companion is installed (never on Android): its stamp in the shared
-- cloud file, or this character's import written recently.
function WebSync:CompanionActive()
  if OnAndroid() then return false end
  local cloud = GetGlobal("WarfrontCloud")
  if type(cloud) == "table" and cloud.schema == 1 and type(cloud.desktop) == "number"
    and (WF.Epoch and WF.Epoch() or 0) - cloud.desktop < self.COMPANION_KEPT then
    return true
  end
  local import = WF.Import
  if type(import) ~= "table" or type(import.Age) ~= "function" then return false end
  local ok, age = pcall(import.Age, import, WF.Epoch and WF.Epoch() or nil)
  return ok and type(age) == "number" and age < self.COMPANION_FRESH
end

local function PageAtLogin()
  local preferences = WF.Preferences
  return not (preferences and preferences.Get) or preferences:Get("webSync") ~= false
end

-- The preference controls the login page only (UW-0012): logout always
-- uploads, and a ready Android companion syncs regardless of it. With the app
-- set up, every link goes to it, never to the page (UW-0020).
function WebSync:Enabled(reason)
  if not self:Supported() or self:CompanionActive() then return false end
  local db = Db()
  local state = db and db.webSync
  state = type(state) == "table" and state or {}
  if db and self:NativeReady(state) then return true, true end
  if reason == "logout" then return true end
  return PageAtLogin()
end

local function ValidSecret(secret)
  return type(secret) == "string" and #secret == WebSync.SECRET_LENGTH and not string.find(secret, "[^%w%-_]")
end
WebSync.ValidSecret = ValidSecret

-- The Android app set up on this device serves this game account (UW-0016): it
-- wrote the shared cloud file, and its acknowledgment names no other account
-- (the app takes one). A missed or late reply never changes the route.
function WebSync:NativeReady(state)
  if not OnAndroid() or type(state) ~= "table" then return false end
  local cloud = GetGlobal("WarfrontCloud")
  if type(cloud) ~= "table" or cloud.schema ~= 1 or cloud.native ~= true then return false end
  local ack = cloud.ack
  if type(ack) ~= "table" then return false end
  return ack.secret == nil or ack.secret == state.secret
end

-- Mixes bytes into a 31-bit state; every product stays below 2^53.
local function Mix(state, text)
  for i = 1, #text do
    state = (state * 69069 + string.byte(text, i) + 1) % 2147483648
  end
  return state
end

-- Entropy pool: eight 31-bit lanes (248 bits), fed in turn. The client has no
-- strong random source; frame timings (GetTime at each draw, to the
-- microsecond), table addresses, the clocks, Lua's memory count and
-- math.random are mixed so that a forger cannot guess the secret, which also
-- proves the player's devices to the Worker (device links).
local POOL = { 0, 0, 0, 0, 0, 0, 0, 0 }
local fed = 0

local function Feed(text)
  fed = fed + 1
  local lane = fed % #POOL + 1
  POOL[lane] = Mix(POOL[lane], text)
end
WebSync.Feed = Feed

local function Noise()
  local ok, memory = pcall(collectgarbage, "count")
  return tostring({}) .. string.format("%.6f", tonumber(WF.Now and WF.Now()) or 0)
    .. tostring(WF.Epoch and WF.Epoch() or 0) .. (ok and tostring(memory) or "")
end

-- A new secret: 32 characters of 6 bits, each from one lane mixed with the next.
function WebSync.NewSecret()
  Feed(Noise())
  local random = type(math.random) == "function" and math.random or nil
  local chars = {}
  for i = 1, WebSync.SECRET_LENGTH do
    local lane = (i - 1) % #POOL + 1
    POOL[lane] = Mix(POOL[lane], tostring({}) .. tostring(random and random(0, 2147483646) or i)
      .. tostring(POOL[lane % #POOL + 1]))
    chars[i] = DIGITS[math.floor(POOL[lane] / 32768) % 64]
  end
  return table.concat(chars)
end

-- Gathers POOL_FRAMES frame timings, then makes the secret if it is missing.
-- Without a timer the secret is made at once.
local collecting = false
function WebSync:Collect()
  local db = Db()
  if collecting or not db then return end
  if type(db.webSync) == "table" and ValidSecret(db.webSync.secret) then return end
  local timer = GetGlobal("C_Timer")
  if type(timer) ~= "table" or type(timer.NewTicker) ~= "function" then
    self:State()
    return
  end
  collecting = true
  local frames = 0
  local ok = pcall(timer.NewTicker, 0, function(ticker)
    frames = frames + 1
    Feed(Noise() .. frames)
    if frames >= WebSync.POOL_FRAMES then
      if type(ticker) == "table" and type(ticker.Cancel) == "function" then ticker:Cancel() end
      collecting = false
      WebSync:State()
    end
  end)
  if not ok then
    collecting = false
    self:State()
  end
end

-- WarfrontDB.webSync = { secret, n, digest }, created while enabled.
function WebSync:State()
  local db = Db()
  if not db then return nil end
  local state = db.webSync
  if type(state) ~= "table" then
    state = {}
    db.webSync = state
  end
  if not ValidSecret(state.secret) then
    state.secret = WebSync.NewSecret()
    state.digest = nil
    Record("WEB_SYNC_SECRET", {})
  end
  return state
end

-- ---- Lua data writer: only what the page's strict parser reads ----

local function Quote(text)
  return '"' .. string.gsub(text, '[%z\1-\31"\\\127]', function(c)
    if c == '"' or c == "\\" then return "\\" .. c end
    return string.format("\\%03d", string.byte(c))
  end) .. '"'
end

local function Number(value)
  if value ~= value or value == math.huge or value == -math.huge then return nil end
  if value == math.floor(value) and value > -9007199254740992 and value < 9007199254740992 then
    return string.format("%.0f", value)
  end
  return string.format("%.17g", value)
end

local function KeyBefore(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta == "number" end
  return a < b
end

-- Appends `value` to `out`; false when it cannot be written within `budget`
-- bytes or MAX_DEPTH. Keys are sorted, so the same data gives the same text.
local function Write(out, value, depth, budget)
  local kind = type(value)
  local text
  if kind == "string" then
    text = Quote(value)
  elseif kind == "number" then
    text = Number(value)
  elseif kind == "boolean" then
    text = value and "true" or "false"
  elseif kind == "table" then
    if depth > WebSync.MAX_DEPTH then return false end
    local keys = {}
    for key, item in pairs(value) do
      local kt, it = type(key), type(item)
      if (kt == "string" or (kt == "number" and Number(key)))
          and (it == "string" or it == "boolean" or it == "table" or (it == "number" and Number(item))) then
        keys[#keys + 1] = key
      end
    end
    table.sort(keys, KeyBefore)
    out[#out + 1] = "{"
    out.size = out.size + 1
    for i = 1, #keys do
      local key = keys[i]
      local head = "[" .. (type(key) == "string" and Quote(key) or Number(key)) .. "]="
      out[#out + 1] = head
      out.size = out.size + #head
      if out.size > budget or not Write(out, value[key], depth + 1, budget) then return false end
      out[#out + 1] = ","
      out.size = out.size + 1
    end
    out[#out + 1] = "}"
    out.size = out.size + 1
    return out.size <= budget
  else
    return false
  end
  if not text then return false end
  out[#out + 1] = text
  out.size = out.size + #text
  return out.size <= budget
end

-- `name = value` as Lua data, or nil when over budget.
function WebSync.Serialize(name, value, budget)
  local out = { size = 0 }
  out[1] = name .. "="
  out.size = #out[1]
  if not Write(out, value, 1, budget) then return nil end
  out.size = nil
  return table.concat(out)
end

function WebSync.Base64Url(text)
  local out, length = {}, #text
  local i = 1
  while i + 2 <= length do
    local a, b, c = string.byte(text, i, i + 2)
    local v = a * 65536 + b * 256 + c
    out[#out + 1] = DIGITS[math.floor(v / 262144)] .. DIGITS[math.floor(v / 4096) % 64]
      .. DIGITS[math.floor(v / 64) % 64] .. DIGITS[v % 64]
    i = i + 3
  end
  local rest = length - i + 1
  if rest == 2 then
    local a, b = string.byte(text, i, i + 1)
    local v = a * 1024 + b * 4
    out[#out + 1] = DIGITS[math.floor(v / 4096)] .. DIGITS[math.floor(v / 64) % 64] .. DIGITS[v % 64]
  elseif rest == 1 then
    local v = string.byte(text, i) * 16
    out[#out + 1] = DIGITS[math.floor(v / 64)] .. DIGITS[v % 64]
  end
  return table.concat(out)
end

local function DecodePaste(encoded)
  local rest = #encoded % 4
  if rest == 1 then return nil end
  local last = VALUES[string.sub(encoded, -1)]
  if (rest == 2 and last % 16 ~= 0) or (rest == 3 and last % 4 ~= 0) then return nil end
  local out = {}
  for i = 1, #encoded, 4 do
    local a, b = VALUES[string.sub(encoded, i, i)], VALUES[string.sub(encoded, i + 1, i + 1)]
    local c, d = VALUES[string.sub(encoded, i + 2, i + 2)], VALUES[string.sub(encoded, i + 3, i + 3)]
    local first = a * 4 + math.floor(b / 16)
    if not c then out[#out + 1] = string.char(first)
    else
      local second = (b % 16) * 16 + math.floor(c / 4)
      if d then out[#out + 1] = string.char(first, second, (c % 4) * 64 + d)
      else out[#out + 1] = string.char(first, second) end
    end
  end
  return table.concat(out)
end

-- The saved copies: db.cloudPaste[region:scope:character] = { text, at }.
local function PasteStore(create)
  local ruleset, storage = WF.Ruleset, WF.Storage
  local scope = ruleset and ruleset:Scope()
  local region = scope and ruleset:Region()
  local me = WF.Progress and WF.Progress.Me and WF.Progress:Me()
  if not region or not me or not storage or storage.readOnly then return nil end
  local db = storage.GetDB and storage:GetDB()
  if type(db) ~= "table" then return nil end
  if type(db.cloudPaste) ~= "table" then
    if not create then return nil end
    db.cloudPaste = {}
  end
  return db.cloudPaste, tostring(region) .. ":" .. scope .. ":" .. me
end

-- Saved at once, not at logout (compat savedvariables.reload_skips_player_logout_writes).
-- The oldest other characters leave first; the cloud still holds their data.
function WebSync:KeepPaste(text)
  local store, key = PasteStore(true)
  if not store then return false end
  store[key] = { text = text, at = WF.Epoch() }
  while true do
    local count, total, oldest, oldestAt = 0, 0, nil, nil
    for who, row in pairs(store) do
      local valid = type(row) == "table" and type(row.text) == "string"
      local at = valid and tonumber(row.at) or 0
      count, total = count + 1, total + (valid and string.len(row.text) or 0)
      if who ~= key and (not oldestAt or at < oldestAt) then oldest, oldestAt = who, at end
    end
    if not oldest or (count <= self.PASTE_KEPT and total <= self.PASTE_TOTAL) then return true end
    store[oldest] = nil
  end
end

-- At login: this character's copy, checked again like a fresh paste. A refused
-- copy (other level after an update) stays until the next accepted paste.
function WebSync:RestorePaste(tries)
  local store, key = PasteStore(false)
  local row = store and store[key]
  if type(row) ~= "table" or type(row.text) ~= "string" then return false end
  local queued, reason = self:ImportPaste(row.text, function(ok, why)
    Record("WEB_SYNC_RESTORE", { status = ok and "OK" or "REJECTED", reason = why })
  end, true)
  if not queued and reason == "busy" and (tries or 0) < self.PASTE_RETRIES then
    local timer = GetGlobal("C_Timer")
    if type(timer) == "table" and type(timer.NewTicker) == "function" then
      timer.NewTicker(self.PASTE_RETRY, function(ticker)
        ticker:Cancel()
        WebSync:RestorePaste((tries or 0) + 1)
      end)
    end
  end
  return queued
end

-- Another addon of the same page (Unreal Homefront), so that one page opens for both:
--   Link(room, reason, secret): its own Lua data for the link, at most room bytes, or nil.
--   Paste(text): takes its own part and returns the rest of the text.
-- A failing partner changes nothing for Warfront. True when it is taken.
function WebSync:Join(partner)
  if type(partner) ~= "table" or type(partner.Link) ~= "function" or type(partner.Paste) ~= "function" then return false end
  self.partner = partner
  return true
end

local function AskPartner(name, ...)
  local partner = WebSync.partner
  if not partner then return nil end
  local ok, answer = pcall(partner[name], ...)
  if ok then return type(answer) == "string" and answer or nil end
  WF.RecordError("WebSync:" .. name, answer)
end

function WebSync:ImportPaste(text, done, restored)
  if type(text) == "string" and #text <= self.MAX_PASTE + self.MAX_PARTNER then text = AskPartner("Paste", text) or text end
  if type(text) ~= "string" or #text > self.MAX_PASTE then return false, "size" end
  local keyId, encoded, signature = string.match(text, "^%s*WFP1%.([0-9a-z])%.([A-Za-z0-9_%-]+)%.([A-Za-z0-9_%-]+)%s*$")
  if not keyId then return false, "format" end
  local ed, ticket = WF.Ed25519, WF.Ticket
  local hex = WF.TicketKeys and WF.TicketKeys.keys and WF.TicketKeys.keys[keyId]
  local key = hex and ed and ed.FromHex(hex)
  local sig = ed and ed.FromBase64Url(signature)
  if not key or not sig or not ticket then return false, "signature" end
  if not ticket:Enqueue(key, "WFP1." .. keyId .. "." .. encoded, sig, function(valid)
    if not valid then done(false, "signature"); return end
    local raw, reason = WF.Import.ParseCanonical(DecodePaste(encoded))
    if not raw then done(false, reason); return end
    local applied, refused = WF.Import:ApplyPaste(raw, restored)
    if applied and not restored then
      self:KeepPaste("WFP1." .. keyId .. "." .. encoded .. "." .. signature)
    end
    done(applied, refused)
  end) then return false, "busy" end
  return true
end

-- Length and two sums of the text: tells whether the data changed since the
-- last link (not a security check).
function WebSync.Digest(text)
  local a, b = 0, 0
  for i = 1, #text do
    a = (a * 31 + string.byte(text, i)) % 2147483629
    b = (b + a) % 2147483587
  end
  return string.format("%d:%d:%d", #text, a, b)
end

-- Display caches filled by other players: the page never reads them, and they
-- would push the link past its length.
local UNSENT = { scoreRows = true, confirms = true }

-- The bucket as sent: without UNSENT, and the witness journal keeps only its
-- newest `keep` entries.
local function Trimmed(source, keep)
  local bucket = {}
  for key, value in pairs(source) do if not UNSENT[key] then bucket[key] = value end end
  local witness = bucket.witness
  if type(witness) ~= "table" or type(witness.entries) ~= "table" then return bucket end
  local entries = witness.entries
  local count = #entries
  if count <= keep then return bucket end
  local copy, journal, kept = {}, {}, {}
  for key, value in pairs(bucket) do copy[key] = value end
  for key, value in pairs(witness) do journal[key] = value end
  for i = count - keep + 1, count do kept[#kept + 1] = entries[i] end
  journal.entries = kept
  copy.witness = journal
  return copy
end

-- What decides whether a link opens: the parts of the bucket the page reads
-- (companion repository, worker/web/src/core/journal.ts), never the values the
-- addon restamps while playing (captures.campaign online and seen, scout and
-- capture times, garrison timers, war record limits). Used only at the end of
-- a quit that already opened the page. A field the page starts reading is added
-- here in the same change. The link itself still carries the whole bucket.
local WHOLE = { context = true, factions = true, progress = true, witness = true }
local CAPTURE_KEYS = { "schema", "level", "campaignId", "history" }
local CAMPAIGN_KEYS = { "n", "s", "past" }
local POI_KEYS = { "owner", "generation", "source" }
local GARRISON_KEYS = { "gen", "ver", "epoch", "f", "r", "m", "gold", "wood" }

local function Pick(source, keys)
  if type(source) ~= "table" then return nil end
  local out = {}
  for i = 1, #keys do out[keys[i]] = source[keys[i]] end
  return out
end

-- Copy of `source` with `fn(value)` applied to each table value.
local function Map(source, fn)
  if type(source) ~= "table" then return nil end
  local out = {}
  for key, value in pairs(source) do
    if type(value) == "table" then out[key] = fn(value) else out[key] = value end
  end
  return out
end

local function Without(source, drop)
  local out = {}
  for key, value in pairs(source) do if key ~= drop then out[key] = value end end
  return out
end

function WebSync.Significant(bucket)
  local out, names = {}, {}
  for module, value in pairs(bucket) do
    if type(module) == "string" and type(value) == "table" then
      if WHOLE[module] then out[module] = value end
      -- The page finds characters in every module's chars (knownCharacters).
      if type(value.chars) == "table" then
        local list = {}
        for name in pairs(value.chars) do
          if type(name) == "string" then list[name] = true end
        end
        names[module] = list
      end
    end
  end
  out["#chars"] = names
  local captures = bucket.captures
  if type(captures) == "table" then
    local copy = Pick(captures, CAPTURE_KEYS)
    copy.campaign = Pick(captures.campaign, CAMPAIGN_KEYS)
    copy.pois = Map(captures.pois, function(poi) return Pick(poi, POI_KEYS) end)
    out.captures = copy
  end
  local garrison = bucket.garrison
  if type(garrison) == "table" then
    out.garrison = {
      schema = garrison.schema,
      levels = Map(garrison.levels, function(level)
        return Map(level, function(poi) return Pick(poi, GARRISON_KEYS) end)
      end),
    }
  end
  local record = bucket.warRecord
  if type(record) == "table" then
    out.warRecord = Without(record, "chars")
    out.warRecord.chars = Map(record.chars, function(char)
      local copy = Without(char, "campaigns")
      copy.campaigns = Map(char.campaigns, function(campaign) return Without(campaign, "limits") end)
      return copy
    end)
  end
  -- Holdings (UW-0011): only this device's report is uploaded.
  local holdings = bucket.holdings
  if type(holdings) == "table" then
    out.holdings = Map(holdings.chars, function(char) return Pick(char, { "s", "n" }) end)
  end
  return out
end

-- The data text of a map's bucket, the link text around it and the bucket as
-- sent, or nil and why.
function WebSync:Payload(state, key, bucket, char, n, prefix, reason)
  local paste
  if prefix ~= self.NATIVE_PREFIX and WF.Import and WF.Import.ApplyPaste then
    local db = Db()
    paste = {
      schema = WF.Import.SCHEMA,
      boards = db and db.importBoards == 1 or nil,
      campaignHistory = WF.importCampaignHistory == 1 or nil,
      captures = WF.importCaptures == 1 or nil,
    }
  end
  local head = self.Serialize("WarfrontLink", {
    v = 1, secret = state.secret, n = n, char = char, bucket = key, reason = reason, paste = paste,
  }, 512)
  if not head then return nil, "link" end
  -- Base64 turns 3 bytes into 4 characters.
  local budget = math.floor((self:MaxUrl() - #(prefix or (self.HOST .. self.PREFIX))) * 3 / 4) - #head - 1
  for i = 1, #self.WITNESS_KEEP do
    local sent = Trimmed(bucket, self.WITNESS_KEEP[i])
    local data = self.Serialize("WarfrontDB", {
      addonVersion = WF.version,
      channelLevel = WF.channelLevel,
      scopeSchema = WF.Ruleset and WF.Ruleset.SCHEMA or nil,
      scopes = { [key] = sent },
    }, budget)
    if data then
      local room = budget - #data - 1
      local more = AskPartner("Link", room, reason, state.secret)
      if more and #more <= room then data = data .. "\n" .. more end
      return data, head, sent
    end
  end
  return nil, "size"
end

-- The link for this logout, or nil when it cannot be made. Without force, nil
-- also when nothing changed since the last link. `page` asks for the page even
-- with the app set up (it did not show up).
function WebSync:Build(force, reason, page)
  if reason ~= "login" and reason ~= "logout" then reason = "logout" end
  local enabled, native = self:Enabled(reason)
  if not enabled then return nil, "off" end
  if page then native = false end
  -- The link carries this device's share of the holdings as it is now.
  if WF.Holdings then
    local ok, err = pcall(WF.Holdings.Tick, WF.Holdings)
    if not ok then WF.RecordError("Holdings:Tick", err) end
  end
  local ruleset = WF.Ruleset
  local scope = ruleset and ruleset.Scope and ruleset:Scope(true)
  local bucket = scope and ruleset:Bucket()
  local key = bucket and ruleset.BucketKey(scope, ruleset.region)
  if type(key) ~= "string" then return nil, "map" end
  local char = WF.Names and WF.Names.Mine()
  if type(char) ~= "string" then return nil, "char" end
  local state = self:State()
  if not state then return nil, "storage" end
  local epoch = math.floor(tonumber(WF.Epoch and WF.Epoch()) or 0)
  local last = math.floor(tonumber(state.n) or 0)
  if last < 0 or last >= self.MAX_N then last = 0 end
  local n = math.min(math.max(epoch, last + 1), self.MAX_N)
  local prefix = native and self.NATIVE_PREFIX or (self.HOST .. self.PREFIX)
  local data, head, sent = self:Payload(state, key, bucket, char, n, prefix, reason)
  if not data then
    Record("WEB_SYNC_SKIPPED", { reason = head })
    return nil, head
  end
  -- Only what the page reads (Significant); no budget: the data fit above.
  local significant = self.Serialize("WarfrontDB", {
    addonVersion = WF.version,
    channelLevel = WF.channelLevel,
    scopeSchema = WF.Ruleset and WF.Ruleset.SCHEMA or nil,
    scopes = { [key] = self.Significant(sent) },
  }, math.huge)
  if not significant then return nil, "size" end
  local digest = self.Digest(key .. "\n" .. significant)
  if not force and digest == state.digest then return nil, "same" end
  -- A login and a quit always send again (force): a recorded digest never
  -- hides data after a failed app or browser open.
  state.n, state.digest = n, digest
  return prefix .. self.Base64Url(head .. "\n" .. data)
end

local loginTimer, returnTimer

-- Reads what the app just wrote. LoadAddOn reads the file when called (measured
-- on Android), and only once per UI session: never before the app is done.
function WebSync:LoadLive()
  local load = GetGlobal("LoadAddOn")
  local import = WF.Import
  if type(load) ~= "function" or type(import) ~= "table" or type(import.ApplyCloud) ~= "function" then return false end
  local ok, loaded = pcall(load, self.LIVE_ADDON)
  if not ok or not Truth(loaded) then
    Record("WEB_SYNC_LIVE", { status = "NOT_LOADED" })
    return false
  end
  local applied, done, reason = pcall(import.ApplyCloud, import)
  if not applied then
    WF.RecordError("WebSync:LoadLive", done)
    return false
  end
  Record("WEB_SYNC_LIVE", { status = done and "OK" or "IGNORED", reason = reason })
  if WF.Holdings then
    local ok, err = pcall(WF.Holdings.Tick, WF.Holdings)
    if not ok then WF.RecordError("Holdings:Tick", err) end
  end
  return done and true or false
end

local OpenLogin

-- The login link went to the app. It showed up if the game paused behind it or
-- its reply (written before the upload) carries that link. Logged only: with
-- the app set up the page never opens (UW-0020), and every login tries it again.
local function AppAnswer(paused)
  local db = Db()
  local state = db and db.webSync
  if type(state) ~= "table" then return end
  local cloud = GetGlobal("WarfrontCloud")
  local ack = type(cloud) == "table" and cloud.ack
  local replied = type(ack) == "table" and ack.secret == state.secret and ack.n == state.n
  Record("WEB_SYNC_APP", { result = paused and "pause" or replied and "reply" or "none" })
  local update = WF.CompanionUpdate
  if replied and update then
    local ok, err = pcall(update.Heard, update)
    if not ok then WF.RecordError("CompanionUpdate:Heard", err) end
  end
end

local function WatchReturn()
  local timer = GetGlobal("C_Timer")
  if type(timer) ~= "table" or type(timer.NewTicker) ~= "function" or not WF.Now then return end
  local began = WF.Now()
  local previous, paused, smooth = began, false, 0
  returnTimer = timer.NewTicker(0, function(ticker)
    local now = WF.Now()
    local gap = now - previous
    previous = now
    if gap >= WebSync.RETURN_GAP then
      paused, smooth = true, 0
    elseif gap >= 0 then
      smooth = smooth + gap
    end
    local elapsed = now - began
    local due = elapsed >= WebSync.RETURN_WAIT and smooth >= WebSync.RETURN_SMOOTH
    if due or elapsed >= WebSync.RETURN_TIMEOUT then
      ticker:Cancel()
      returnTimer = nil
      WebSync:LoadLive()
      AppAnswer(paused)
    end
  end)
end

-- Opens the link made at login: the app is watched, the page offers a paste box.
OpenLogin = function(url)
  local opened, err = pcall(GetGlobal("LaunchURL"), url)
  if not opened then
    WF.RecordError("LaunchURL", err)
  elseif string.sub(url, 1, string.len(WebSync.NATIVE_PREFIX)) == WebSync.NATIVE_PREFIX then
    WatchReturn()
  elseif WF.SettingsPanel and WF.SettingsPanel.OpenCloudPaste then
    -- The page offers the copy: its box waits in game (UW-0015).
    local shown, problem = pcall(WF.SettingsPanel.OpenCloudPaste, WF.SettingsPanel)
    if not shown then WF.RecordError("OpenCloudPaste", problem) end
  end
end

-- Every quit and logout opens the page (user request 2026-12-19): the page
-- decides whether anything is new. Once a quit has opened it, the end of that
-- quit (Exit Now or PLAYER_LOGOUT) opens it again only if data changed since.
local quitAsked = false
local function Handoff(force)
  if loginTimer then loginTimer:Cancel(); loginTimer = nil end
  if returnTimer then returnTimer:Cancel(); returnTimer = nil end
  local ok, url, why = pcall(WebSync.Build, WebSync, force, "logout")
  if not ok then
    WF.RecordError("WebSync:Build", url)
    return "error"
  end
  if not url then return why or "none" end
  local opened, err = pcall(GetGlobal("LaunchURL"), url)
  if not opened then
    WF.RecordError("LaunchURL", err)
    return "launch"
  end
  return "opened"
end

-- Reload or login (UW-0020). WarfrontDB.webSync.liveAt is the wall time last
-- seen in the world, kept live: a /reload saves it, a PLAYER_LOGOUT write is
-- not in the reload save (compat savedvariables.reload_skips_player_logout_writes).
-- A logout or quit asked clears it. A crash or a killed app restarted within
-- RELOAD_GAP also counts as a reload: the next login opens the page again.
local liveTicker, reloading, reloaded = nil, false, nil

local function Epoch()
  local now = WF.Epoch and tonumber(WF.Epoch())
  return now and now > 0 and math.floor(now) or nil
end

-- Written only into an existing state: a first session starts it with its
-- secret, and the next stamp follows.
local function StampLive()
  local db = Db()
  if db and type(db.webSync) == "table" then db.webSync.liveAt = Epoch() end
end

local function EndLive()
  local db = Db()
  if db and type(db.webSync) == "table" then db.webSync.liveAt = nil end
end

-- True when this world entry follows a /reload. Starts the stamp.
function WebSync:Reloaded()
  if not HostValid(self.HOST) then return false end
  local db = Db()
  local state = db and db.webSync
  local last = type(state) == "table" and tonumber(state.liveAt) or nil
  local now = Epoch()
  StampLive()
  if not liveTicker then
    local timer = GetGlobal("C_Timer")
    if type(timer) == "table" and type(timer.NewTicker) == "function" then
      local ok, ticker = pcall(timer.NewTicker, self.LIVE_EVERY, StampLive)
      if ok then liveTicker = ticker end
    end
  end
  local reload = last ~= nil and now ~= nil and now >= last and now - last <= self.RELOAD_GAP
  Record("WEB_SYNC_LOGIN", { result = reload and "reload" or "login" })
  return reload
end

local function OnLogout()
  if reloading then return end
  EndLive()
  Handoff(not quitAsked)
end

-- A reload asked from Lua (Settings button, ReloadUI): no logout handoff if the
-- client fires PLAYER_LOGOUT for it, and a fresh stamp.
local function OnReloadAsked()
  reloading = true
  StampLive()
end

-- "Exit Now" during the quit countdown left no handoff (MuMu 2026-12-19:
-- no browser request before the process ended, webSync.n unchanged; compat
-- api.forcequit_skips_logout_handoff). The handoff therefore starts when the
-- quit is asked. Quit is refused in combat: no page then.
local function OnQuitAsked()
  local ok, combat = pcall(GetGlobal("UnitAffectingCombat"), "player")
  -- Logged as it happens (not a logout write): tells which quit route a
  -- client takes (Windows Exit Now left no page, 2026-12-19, unexplained).
  if ok and Truth(combat) then
    Record("WEB_SYNC_QUIT", { result = "combat" })
    return
  end
  -- Kept live: the next start is a login. A cancelled quit is stamped again.
  EndLive()
  Record("WEB_SYNC_QUIT", { result = Handoff(true) })
  quitAsked = true
end

-- The secret exists before the logout, whose own writes may not be saved, and
-- on every platform (the desktop companion reads it), even with the option off.
local loginStarted = false
local function OnEnteringWorld()
  if HostValid(WebSync.HOST) then WebSync:Collect() end
  -- Only a login opens the page or the app, never a /reload (UW-0020).
  if reloaded == nil then reloaded = WebSync:Reloaded() end
  if reloaded or loginStarted or not WebSync:Enabled() then return end
  loginStarted = true
  local timer = GetGlobal("C_Timer")
  if type(timer) ~= "table" or type(timer.NewTicker) ~= "function" or not WF.Now then return end
  local began, previous, smooth = nil, nil, 0
  -- Shared frame driver: clock deltas see loading stalls, not timer cadence.
  loginTimer = timer.NewTicker(0, function(ticker)
    local now = WF.Now()
    -- GetTime reads 0 while the world loads (measured): the wait starts after.
    if now <= 0 then return end
    if not began then began, previous = now, now end
    local gap = now - previous
    previous = now
    smooth = gap >= 0 and gap < WebSync.LOGIN_GAP and (smooth + gap) or 0
    local late = now - began >= WebSync.LOGIN_TIMEOUT
    if late or smooth >= WebSync.LOGIN_SMOOTH then
      -- A first session still gathers the frames of its secret.
      if collecting and not late then return end
      local ok, url, why
      if smooth >= WebSync.LOGIN_SMOOTH then
        ok, url, why = pcall(WebSync.Build, WebSync, true, "login")
        -- Map or character not known yet: again after another smooth spell.
        if ok and not url and (why == "map" or why == "char") and not late then smooth = 0; return end
      end
      ticker:Cancel()
      loginTimer = nil
      if ok == nil then return end
      if not ok then WF.RecordError("WebSync:Build", url); return end
      if url then OpenLogin(url) end
    end
  end)
end

if WF.RegisterEvent then
  WF.RegisterEvent("PLAYER_ENTERING_WORLD", OnEnteringWorld)
  WF.RegisterEvent("PLAYER_LOGOUT", OnLogout)
end

-- Post-hooks (hooks.no_global_hooksecurefunc): Quit starts the countdown;
-- ForceQuit is the last chance when it was called without one.
do
  local hook = GetGlobal("hooksecurefunc")
  if type(hook) == "function" then
    pcall(hook, "Quit", OnQuitAsked)
    pcall(hook, "ForceQuit", OnLogout)
    -- Logout to the character screen: the next world entry is a login.
    pcall(hook, "Logout", EndLive)
    pcall(hook, "ReloadUI", OnReloadAsked)
  end
end
