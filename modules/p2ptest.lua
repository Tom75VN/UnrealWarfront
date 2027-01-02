local WF = Warfront
local Storage = WF.Storage

-- Looked up once: the client's own chat functions.
local SendAddonMessage = WF.Compat.Global("SendAddonMessage")
local SendChatMessage = WF.Compat.Global("SendChatMessage")
local JoinChannelByName = WF.Compat.Global("JoinChannelByName")

WF.P2PTest = WF.P2PTest or {}
local P2P = WF.P2PTest

local PREFIX = "WF"
-- Keep the conservative 255-byte wire ceiling used by the shared protocol.
local ADDON_MESSAGE_MAX_BYTES = 255
local MAX_MESSAGE_BYTES = ADDON_MESSAGE_MAX_BYTES - #PREFIX - 1
local MAX_DATA_BYTES = MAX_MESSAGE_BYTES
local MAX_BURST_COUNT = 50
local MAX_BURST_SECONDS = 10
local MAX_CAPTURED_ARGS = 9
local ALLOWED_TYPES = { HELLO = true, PING = true, PONG = true, DATA = true, BURST = true }
local TRANSPORTS = { PARTY = true, RAID = true, GUILD = true, INSTANCE_CHAT = true }
local EVENT_TRANSPORTS = {
  PARTY = true,
  RAID = true,
  GUILD = true,
  OFFICER = true,
  INSTANCE_CHAT = true,
  CHANNEL = true,
  WHISPER = true,
  SAY = true,
  YELL = true,
  EMOTE = true,
}
local SAFE_AUTO_REPLY = { PARTY = true, RAID = true, GUILD = true }
local DEFAULT_CUSTOM_CHANNEL = "Warfront"
-- Visible channel line (decisions 0027, 0029):
-- WF<level>:<addon version>:<id>:<session>:<seq base 36>:<body>. The addon
-- version always follows "WF<n>:", so a build reads it even on another level.
local CHANNEL_LEVEL = WF.channelLevel
local CHANNEL_WIRE_PREFIX = "WF" .. tostring(CHANNEL_LEVEL) .. ":" .. tostring(WF.version) .. ":"
-- One short id per event. HI and D are diagnostics, V the version announce
-- (core/version.lua), B and R the cross-faction relay beacon and relayed packet
-- (modules/relay.lua, decision 0068), NP the guild network presence
-- (modules/transport.lua, decision 0077), F a fact passed hand to hand by
-- whisper (modules/chain.lua, decision 0077 step 4b), BD/BQ/BP the board copies
-- (modules/boards.lua, decision 0110, group and guild only); the capture ids are routed to
-- WF.Capture:OnMessage (docs/p2p-protocol.md).
local CHANNEL_ID_BY_TYPE = { HELLO = "HI", DATA = "D" }
-- LJ/LN: a request to join a layer and its refusal (modules/layer_jump.lua,
-- decision 0119 step 4), whisper only. GF: the group finder (modules/group_finder.lua,
-- decision 0145), listings on the channel and the guild, answers by whisper. SR: a
-- player's own scoreboard row (modules/score_rows.lua, decision 0146). RQ/RA:
-- the ruleset question for unknown realms and its answer (modules/realm_ask.lua,
-- decision 0147), channel only. PW: the other side's online players
-- (modules/far_players.lua, decision 0148), channel only.
local CHANNEL_TYPE_BY_ID = { HI = "HELLO", D = "DATA", V = "VERSION", B = "BEACON", R = "RELAY", NP = "NETWORK",
  F = "FORWARD", BD = "BOARD", BQ = "BOARD", BP = "BOARD", AM = "ALLIES", LJ = "LAYER", LN = "LAYER",
  GF = "GROUPS", SR = "SCORES", RQ = "REALMS", RA = "REALMS", PW = "PLAYERS", PF = "PLAYER_FACTION",
  CF = "CONFIRMS", SG = "SCORES" }
local CAPTURE_IDS = {
  P = true, S = true, Q = true, K = true, H = true, HQ = true, OD = true, OL = true, X = true,
  G = true, GD = true, GQ = true, SC = true, SQ = true, SL = true, AC = true, AQ = true, AL = true, AR = true,
  T = true, TQ = true, FW = true, FQ = true, CE = true, CQ = true, CL = true,
}
-- modules/transport.lua routes the same capture ids (decision 0077).
function P2P.IsCaptureId(id)
  return CAPTURE_IDS[id] == true
end
local CUSTOM_CHANNEL_MAX_BYTES = 255
local CUSTOM_CHANNEL_TRANSPORT = "CHANNEL_CHAT"
-- Every gameplay line goes through modules/transport.lua, which owns the shared
-- channel lane, its budget and its fallbacks. This guard keeps the older direct
-- path below for diagnostics only, so one line can never leave twice.
local CHANNEL_SEND_OFF = true
local CHANNEL_SEND_OFF_ERROR = "no transport reaches another player"
-- Octo's own UI whispers addon data through the server: a GUILD addon message
-- whose prefix is TW_CHAT_MSG_WHISPER<Name> reaches only Name, which receives
-- the first payload is TW_CHAT_MSG_WHISPER and the fourth is the sender.
local TW_WHISPER_PREFIX = "TW_CHAT_MSG_WHISPER"
local TW_WHISPER_TRANSPORT = "TW_WHISPER"
local CHANNEL_MONITOR_SECONDS = 2
local PREPARED_CHAT_DELAY_SECONDS = 0.05
local SIZE_SWEEP_BASELINE_BYTES = { 32, 64, 96, 128, 160, 192, 224, 240, MAX_MESSAGE_BYTES, 32 }
local SIZE_SWEEP_BOUNDARY_BYTES = {
  MAX_MESSAGE_BYTES - 8, MAX_MESSAGE_BYTES - 4, MAX_MESSAGE_BYTES - 2, MAX_MESSAGE_BYTES - 1, MAX_MESSAGE_BYTES, 32,
}

local pendingPings = {}
local pendingPingOrder = {}
local seen = {}
local seenOrder = {}
-- Last sequence per session seen, for the diagnostic counters only; at most
-- 256 sessions, the oldest seen dropped first (risk B15).
local lastSequence = { bySession = {}, order = {} }
local burstState
local sizeSweepState
local preparedChatState
local channelMonitorState
local burstFrame = CreateFrame("Frame", "WarfrontP2PBurstFrame", WorldFrame)
local sizeSweepFrame = CreateFrame("Frame", "WarfrontP2PSizeSweepFrame", WorldFrame)
local channelMonitorFrame = CreateFrame("Frame", "WarfrontP2PChannelMonitorFrame", WorldFrame)
local preparedChatFrame = CreateFrame("Frame", "WarfrontP2PPreparedChatFrame", UIParent)

local function Upper(value)
  return string.upper(tostring(value or ""))
end

local function IsPrintableASCII(value)
  if type(value) ~= "string" then return false end
  for i = 1, #value do
    local byte = string.byte(value, i)
    if byte < 32 or byte > 126 then return false end
  end
  return true
end

local function TakeWord(text)
  local source = tostring(text or "")
  local _, _, word, rest = string.find(source, "^%s*(%S+)%s*(.*)$")
  return word, rest or ""
end

-- A player named in a command: every word, since a Forever name is "First
-- Surname" (decision 0070), minus a trailing keyword from options. "First-Surname"
-- is read as Warfront reads a sender (WF.Names.Split). Returns target, keyword.
local function TakeTarget(text, options)
  local words = {}
  for word in string.gmatch(tostring(text or ""), "%S+") do words[#words + 1] = word end
  local option
  if options and #words > 1 and options[string.lower(words[#words])] then
    option = string.lower(table.remove(words))
  end
  local target = table.concat(words, " ")
  if target == "" then return nil, option end
  local names = WF.Names
  if names and type(names.Split) == "function" then
    local ok, name, realm = pcall(names.Split, target)
    if ok and type(name) == "string" and name ~= "" then
      target = realm and (name .. "-" .. realm) or name
    end
  end
  return target, option
end

local function AddSeen(key)
  if seen[key] then return false end
  seen[key] = true
  seenOrder[#seenOrder + 1] = key
  while #seenOrder > 200 do
    local old = table.remove(seenOrder, 1)
    seen[old] = nil
  end
  return true
end

local function MakeFill(length)
  local output = ""
  local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
  for i = 1, length do
    local index = ((i - 1) % (#alphabet)) + 1
    output = output .. string.sub(alphabet, index, index)
  end
  return output
end

local function ValidateTransport(transport)
  local normalized = Upper(transport)
  if not TRANSPORTS[normalized] then
    return nil, "transport must be PARTY, RAID, GUILD, or INSTANCE_CHAT"
  end
  return normalized
end

local function IsExactSizeProbe(messageType, data, payloadBytes)
  if messageType ~= "DATA" or type(data) ~= "string" then return false end
  local _, _, requested = string.find(data, "^SIZE=(%d+);BODY=")
  if requested then return tonumber(requested) == payloadBytes end
  return false
end

-- OctoWoW rejects | in any chat-system message ("Invalid escape code in chat
-- message", comms.chat_message_rejects_pipe_escape): fields are separated by :.
local function Wire(messageType, session, sequence, data)
  return "V1:" .. messageType .. ":" .. session .. ":" .. tostring(sequence) .. ":" .. (data or "")
end

local function IsWire(value)
  local head = string.sub(value, 1, 3)
  return head == "V1:" or head == "V1|"
end

function P2P.Parse(message)
  if type(message) ~= "string" then return nil, "payload is not a string" end
  if #message > MAX_MESSAGE_BYTES then return nil, "payload exceeds diagnostic safety limit" end

  local _, _, messageType, session, sequenceText, data = string.find(message, "^V1[:|]([A-Z]+)[:|]([0-9A-F]+)[:|](%d+)[:|](.*)$")
  if not messageType then return nil, "envelope does not match V1" end
  if not ALLOWED_TYPES[messageType] then return nil, "unknown message type" end
  if #session < 4 or #session > 12 then return nil, "invalid session id" end
  if #data > MAX_DATA_BYTES and not IsExactSizeProbe(messageType, data, #message) then
    return nil, "data exceeds diagnostic safety limit"
  end
  if not IsPrintableASCII(data) then return nil, "data is not printable ASCII" end

  local sequence = tonumber(sequenceText)
  if not sequence or sequence < 0 or sequence > 2147483647 then return nil, "invalid sequence" end

  return {
    version = "V1",
    messageType = messageType,
    session = session,
    sequence = sequence,
    data = data,
  }
end

local BASE36 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"

-- Channel sequences travel in base 36: 2147483647 still fits in 6 characters.
local function Base36(value)
  value = math.floor(tonumber(value) or 0)
  if value <= 0 then return "0" end
  local output = ""
  while value > 0 do
    local digit = value - math.floor(value / 36) * 36
    output = string.sub(BASE36, digit + 1, digit + 1) .. output
    value = math.floor(value / 36)
  end
  return output
end

-- The campaign header field <N>.<S>.<set> (decision 0103 § 4b, 0102 § 5):
-- every line carries the sender's campaign; modules/campaign.lua decides.
local NO_CAMPAIGN = "0.0.-"

local function CampaignTag()
  local campaign = WF.Campaign
  if not campaign or type(campaign.Tag) ~= "function" then return NO_CAMPAIGN end
  local ok, tag = pcall(campaign.Tag, campaign)
  if ok and type(tag) == "string" then return tag end
  return NO_CAMPAIGN
end

local function ChannelWire(id, session, sequence, body)
  return CHANNEL_WIRE_PREFIX .. id .. ":" .. session .. ":" .. Base36(sequence) .. ":" .. CampaignTag() .. ":"
    .. (body or "")
end
P2P.ChannelWire = ChannelWire

-- The campaign header field <N>.<S>.<set>, with decision 0139's optional
-- ruleset marker .<record>: one to three base-36 characters (modules/campaign.lua
-- decides whether the ruleset is ours).
function P2P.CampaignFieldOk(text)
  if string.find(text, "^[0-9A-Z]+%.[0-9A-Z]+%.[A-Z0-9%-]+$") then return true end
  local marker = string.match(text, "^[0-9A-Z]+%.[0-9A-Z]+%.[A-Z0-9%-]+%.([0-9A-Z]+)$")
  return marker ~= nil and #marker <= 3
end

-- Whether a received line of the given id and campaign header may be applied
-- (modules/campaign.lua): a line of another campaign is counted, not applied.
function P2P.AdmitCampaign(id, campaign)
  local module = WF.Campaign
  if not module or type(module.Admit) ~= "function" then return campaign == CampaignTag() end
  local ok, admitted = pcall(module.Admit, module, id, campaign, WF.Now())
  if not ok then
    WF.RecordError("campaign admit", admitted)
    return false
  end
  return admitted
end

local function ChannelMessageType(id)
  return CHANNEL_TYPE_BY_ID[id] or id
end

-- Returns parsed, error, meta; nil without error: not Warfront traffic.
-- meta = { level, version } whenever the sender's addon version is readable,
-- even on a line of another level that is not applied.
function P2P.ParseChannel(text)
  if type(text) ~= "string" then return nil end
  local _, _, levelText, rest = string.find(text, "^WF(%d+):(.*)$")
  if not levelText then return nil end
  local level = #levelText <= 3 and tonumber(levelText) or nil
  local _, _, build, tail = string.find(rest, "^([^:]*):(.*)$")
  local meta
  if level and build and WF.Version and WF.Version.Valid(build) then
    meta = { level = level, version = build }
  end
  if level ~= CHANNEL_LEVEL then return nil, "unsupported channel protocol WF" .. levelText, meta end
  if #text > CUSTOM_CHANNEL_MAX_BYTES then return nil, "channel message exceeds 255 bytes", meta end
  if not meta then return nil, "invalid addon version" end

  local _, _, id, session, sequenceText, campaign, body = string.find(tail,
    "^([A-Z][A-Z0-9]*):([0-9A-F]+):([0-9A-Z]+):([0-9A-Z%.%-]+):(.*)$")
  if not id then return nil, "envelope does not match WF" .. tostring(CHANNEL_LEVEL), meta end
  if #campaign > 20 or not P2P.CampaignFieldOk(campaign) then return nil, "invalid campaign", meta end
  if not CHANNEL_TYPE_BY_ID[id] and not CAPTURE_IDS[id] then return nil, "unknown channel event id", meta end
  if #session < 4 or #session > 12 then return nil, "invalid session id", meta end
  local sequence = #sequenceText <= 6 and tonumber(sequenceText, 36)
  if not sequence or sequence > 2147483647 then return nil, "invalid sequence", meta end
  if not IsPrintableASCII(body) then return nil, "data is not printable ASCII", meta end

  return {
    version = build,
    level = level,
    id = id,
    messageType = ChannelMessageType(id),
    session = session,
    sequence = sequence,
    campaign = campaign,
    data = body,
  }, nil, meta
end

local function CallStatus(accepted, skipped)
  if accepted then return "CALL_ACCEPTED" end
  if skipped then return "SKIPPED" end
  return "CALL_FAILED"
end

local function RecordSendResult(transport, messageType, sequence, payload, accepted, errorText, skipped)
  Storage:AddResult({
    kind = "SEND",
    status = CallStatus(accepted, skipped),
    transport = transport,
    messageType = messageType,
    sequence = sequence,
    bytes = #payload,
    error = errorText and WF.Sanitize(errorText, 200) or nil,
  })
  WF.Record("SEND", {
    status = CallStatus(accepted, skipped),
    transport = transport,
    messageType = messageType,
    sequence = sequence,
    bytes = #payload,
  })
end

-- Every client send goes through WF.SendQueue (decision 0023); the counters
-- and results are written when the call is really made or skipped.
local gateMissingReported

-- A file newly added to the TOC is only loaded by a client restart, not /reload.
-- priority: an event message, dropped last when the queue is full (risk B9).
local function Gate(fn, n, a1, a2, a3, a4, done, key, priority)
  if not WF.SendQueue then
    if not gateMissingReported then
      gateMissingReported = true
      WF.Print("send gate missing (core/send_queue.lua not loaded): restart the WoW client; /reload is not enough.")
    end
    return false, "send gate not loaded: restart the client"
  end
  return WF.SendQueue:Submit({ fn = fn, n = n, a1 = a1, a2 = a2, a3 = a3, a4 = a4, done = done, key = key,
    priority = priority })
end

local function SendRecorder(transport, messageType, sequence, payload, errorScope, extra)
  return function(ok, result, skipped)
    if ok then
      Storage:IncrementSend(transport, "acceptedCalls")
    elseif skipped then
      Storage:IncrementSend(transport, "skippedCalls")
    else
      Storage:IncrementSend(transport, "failedCalls")
      WF.RecordError(errorScope, result)
    end
    RecordSendResult(transport, messageType, sequence, payload, ok, result, skipped)
    if extra then extra(ok, result, skipped) end
  end
end

function P2P.SendEnvelope(messageType, transport, data, reservedSequence)
  local normalized, transportError = ValidateTransport(transport)
  if not normalized then return false, transportError end
  if not ALLOWED_TYPES[messageType] then return false, "invalid message type" end
  if not IsPrintableASCII(data or "") then return false, "data must contain printable ASCII only" end
  if string.find(data or "", "|", 1, true) then return false, "data cannot contain | (rejected by the client)" end

  local db = Storage:GetDB()
  if not db then return false, "SavedVariables are unavailable" end
  local sequence = reservedSequence or Storage:NextSequence()
  if not sequence then return false, "sequence is unavailable" end

  local payload = Wire(messageType, db.session.id, sequence, data)
  if #payload > MAX_MESSAGE_BYTES then return false, "complete message is too large" end
  if #(data or "") > MAX_DATA_BYTES and not IsExactSizeProbe(messageType, data, #payload) then
    return false, "data is too large"
  end

  Storage:IncrementSend(normalized, "attempted")
  if type(SendAddonMessage) ~= "function" then
    Storage:IncrementSend(normalized, "failedCalls")
    RecordSendResult(normalized, messageType, sequence, payload, false, "SendAddonMessage is unavailable")
    return false, "SendAddonMessage is unavailable"
  end

  local ok, err = Gate(SendAddonMessage, 3, PREFIX, payload, normalized, nil,
    SendRecorder(normalized, messageType, sequence, payload, "SendAddonMessage"))
  if not ok then return false, tostring(err) end
  return true, nil, sequence, payload
end

-- Experimental hidden whisper to one player; see TW_WHISPER_PREFIX.
local function SendTwWhisper(target, messageType, data, reservedSequence)
  if type(target) ~= "string" or target == "" or #target > 48 or string.find(target, "[%c<>|]") then
    return false, "target must be a player name"
  end
  if not ALLOWED_TYPES[messageType] then return false, "invalid message type" end
  if not IsPrintableASCII(data or "") then return false, "data must contain printable ASCII only" end
  if string.find(data or "", "|", 1, true) then return false, "data cannot contain | on the TW whisper transport" end
  if type(SendAddonMessage) ~= "function" then return false, "SendAddonMessage is unavailable" end

  local db = Storage:GetDB()
  if not db then return false, "SavedVariables are unavailable" end
  local sequence = reservedSequence or Storage:NextSequence()
  if not sequence then return false, "sequence is unavailable" end

  local prefix = TW_WHISPER_PREFIX .. "<" .. target .. ">"
  local payload = Wire(messageType, db.session.id, sequence, data)
  if #prefix + 1 + #payload > ADDON_MESSAGE_MAX_BYTES then
    return false, "message exceeds the 255-byte addon message limit"
  end

  Storage:IncrementSend(TW_WHISPER_TRANSPORT, "attempted")
  local ok, err = Gate(SendAddonMessage, 3, prefix, payload, "GUILD", nil,
    SendRecorder(TW_WHISPER_TRANSPORT, messageType, sequence, payload, "TW whisper"))
  if not ok then return false, tostring(err) end
  return true, nil, sequence, payload
end

local function PackArguments(a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16)
  local values = {}
  values[1], values[2], values[3], values[4], values[5] = a1, a2, a3, a4, a5
  values[6], values[7], values[8], values[9], values[10] = a6, a7, a8, a9, a10
  values[11], values[12], values[13] = a11, a12, a13
  values[14], values[15], values[16] = a14, a15, a16

  local count = 0
  for i = 1, MAX_CAPTURED_ARGS do
    if values[i] ~= nil then count = i end
  end

  local descriptors = {}
  for i = 1, count do
    local value = values[i]
    local valueType = type(value)
    local representation, truncated, originalLength = WF.Sanitize(value, 160)
    descriptors[i] = {
      index = i,
      valueType = valueType,
      value = representation,
      truncated = truncated or nil,
      stringBytes = valueType == "string" and originalLength or nil,
    }
  end
  return values, descriptors, count
end

local function FindTransport(values, count)
  for i = 1, count do
    if type(values[i]) == "string" then
      local candidate = Upper(values[i])
      if EVENT_TRANSPORTS[candidate] then return candidate, i end
    end
  end
  return nil
end

local function FindCandidateSender(values, count, prefixIndex, payloadIndex, transportIndex)
  for i = 1, count do
    if i ~= prefixIndex and i ~= payloadIndex and i ~= transportIndex and type(values[i]) == "string" and values[i] ~= "" then
      return WF.Sanitize(values[i], 100), i
    end
  end
  return nil
end

local function RecordMalformed(rawEntry, reason, oversized)
  if oversized then
    Storage:IncrementReceive("oversized")
  else
    Storage:IncrementReceive("malformed")
  end
  rawEntry.parseStatus = oversized and "OVERSIZED" or "MALFORMED"
  rawEntry.parseError = WF.Sanitize(reason, 160)
  Storage:AddMessage(rawEntry)
  WF.Record("RECEIVE_REJECTED", { reason = rawEntry.parseError, argCount = rawEntry.argCount })
end

local function ValidateMeasuredSize(parsed, rawPayload)
  local _, _, requested = string.find(parsed.data, "^SIZE=(%d+);BODY=")
  if not requested then return nil end
  local expected = tonumber(requested)
  local actual = #rawPayload
  return expected, actual, expected == actual
end

local function HandleParsed(parsed, rawPayload, transport, rawEntry)
  local db = Storage:GetDB()
  local key = parsed.session .. ":" .. tostring(parsed.sequence) .. ":" .. parsed.messageType
  local fresh = AddSeen(key)
  if not fresh then Storage:IncrementReceive("duplicates") end

  local sequences = lastSequence.bySession
  local previous = sequences[parsed.session]
  if previous and parsed.sequence < previous then Storage:IncrementReceive("outOfOrder") end
  if previous and parsed.sequence > previous + 1 then
    Storage:AddReceiveAmount("missingSequences", parsed.sequence - previous - 1)
  end
  if not previous then
    local order = lastSequence.order
    order[#order + 1] = parsed.session
    while #order > 256 do sequences[table.remove(order, 1)] = nil end
  end
  if not previous or parsed.sequence > previous then sequences[parsed.session] = parsed.sequence end

  if db and parsed.session == db.session.id then Storage:IncrementReceive("echoes") end

  local expectedSize, actualSize, exactSize = ValidateMeasuredSize(parsed, rawPayload)
  rawEntry.parseStatus = "VALID"
  rawEntry.messageType = parsed.messageType
  rawEntry.session = parsed.session
  rawEntry.sequence = parsed.sequence
  rawEntry.transportCandidate = transport
  rawEntry.duplicate = not fresh
  rawEntry.expectedBytes = expectedSize
  rawEntry.actualBytes = actualSize or #rawPayload
  rawEntry.exactSize = exactSize
  Storage:AddMessage(rawEntry)
  Storage:IncrementReceive("validMessages", transport)

  if expectedSize then
    Storage:AddResult({
      kind = "SIZE_RECEIVE",
      status = exactSize and "EXACT" or "MISMATCH",
      messageType = parsed.messageType,
      transport = transport,
      session = parsed.session,
      sequence = parsed.sequence,
      requestedBytes = expectedSize,
      receivedBytes = actualSize,
    })
  end

  local whisperBack = transport == TW_WHISPER_TRANSPORT and rawEntry.senderCandidate
  if parsed.messageType == "PING" and (SAFE_AUTO_REPLY[transport] or whisperBack)
      and db and parsed.session ~= db.session.id then
    local ok, err
    if whisperBack then
      ok, err = SendTwWhisper(rawEntry.senderCandidate, "PONG", parsed.data)
    else
      ok, err = P2P.SendEnvelope("PONG", transport, parsed.data)
    end
    Storage:AddResult({
      kind = "AUTO_PONG",
      status = ok and "CALL_ACCEPTED" or "CALL_FAILED",
      transport = transport,
      requestSession = parsed.session,
      requestSequence = parsed.sequence,
      error = err,
    })
  elseif parsed.messageType == "PONG" then
    local pending = pendingPings[parsed.data]
    if pending then
      local rtt = math.floor(((WF.Now() - pending.sentAt) * 1000) + 0.5)
      pendingPings[parsed.data] = nil
      Storage:IncrementReceive("pongs")
      Storage:RecordRTT(rtt)
      Storage:AddResult({
        kind = "PING_RTT",
        status = "ROUND_TRIP_OBSERVED",
        transport = transport,
        token = parsed.data,
        rttMs = rtt,
        responderSession = parsed.session,
      })
      WF.Print("PONG received on " .. tostring(transport or "unknown") .. ": " .. rtt .. " ms")
    end
  end
end

local function OnAddonMessage(eventName, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16)
  Storage:IncrementReceive("events")
  -- CHAT_MSG_ADDON passes the prefix first: skip other addons' traffic and legacy
  -- TW_ whispers, before building any capture.
  local twWhisper = a1 == TW_WHISPER_PREFIX and type(a2) == "string" and IsWire(a2)
  if a1 ~= PREFIX and not twWhisper then return end
  -- A WF<level> capture line is modules/transport.lua's (decision 0077), not a diagnostic.
  if a1 == PREFIX and type(a2) == "string" and string.find(a2, "^WF%d") then return end
  local values, descriptors, count = PackArguments(a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16)
  local rawEntry = {
    at = WF.Epoch(),
    elapsed = WF.Now(),
    event = eventName,
    handlerShape = WF.handlerShape,
    argCount = count,
    args = descriptors,
  }

  local prefixIndex
  local payloadIndex
  local payload
  for i = 1, count do
    if values[i] == PREFIX or values[i] == TW_WHISPER_PREFIX then prefixIndex = i end
    if type(values[i]) == "string" and IsWire(values[i]) then
      payloadIndex = i
      payload = values[i]
    end
  end

  local transport, transportIndex = FindTransport(values, count)
  local senderCandidate, senderIndex = FindCandidateSender(values, count, prefixIndex, payloadIndex, transportIndex)
  if twWhisper then
    transport = TW_WHISPER_TRANSPORT
    if type(a4) == "string" and a4 ~= "" then senderCandidate, senderIndex = WF.Sanitize(a4, 100), 4 end
  end
  rawEntry.prefixArgIndex = prefixIndex
  rawEntry.payloadArgIndex = payloadIndex
  rawEntry.transportArgIndex = transportIndex
  rawEntry.senderCandidate = senderCandidate
  rawEntry.senderCandidateArgIndex = senderIndex

  if not prefixIndex then
    rawEntry.parseStatus = "OTHER_PREFIX_OR_UNKNOWN_SIGNATURE"
    Storage:AddMessage(rawEntry)
    WF.Record("CHAT_MSG_ADDON", { argCount = count, prefixMatch = false })
    return
  end

  Storage:IncrementReceive("prefixMatches")
  if not payload then
    RecordMalformed(rawEntry, "WF prefix found but no V1 payload argument was identified", false)
    return
  end

  local parsed, parseError = P2P.Parse(payload)
  if not parsed then
    RecordMalformed(rawEntry, parseError, #payload > MAX_MESSAGE_BYTES)
    return
  end

  HandleParsed(parsed, payload, transport, rawEntry)
  WF.Record("CHAT_MSG_ADDON", {
    argCount = count,
    prefixMatch = true,
    messageType = parsed.messageType,
    transportCandidate = transport,
    senderCandidate = senderCandidate,
  })
end

-- This client delivers every prefix; nothing is registered.
local registered, registrationError = WF.RegisterEvent("CHAT_MSG_ADDON", OnAddonMessage)
P2P.registration = {
  attempted = true,
  accepted = registered and true or false,
  error = registrationError and WF.Sanitize(registrationError, 200) or nil,
}
Storage:AddResult({
  kind = "EVENT_REGISTRATION",
  event = "CHAT_MSG_ADDON",
  status = registered and "REGISTER_ACCEPTED" or "REGISTER_FAILED",
  error = P2P.registration.error,
})

local function SendHello(transport)
  return P2P.SendEnvelope("HELLO", transport, WF.version)
end

local function GetJoinedChannels()
  if type(GetChannelList) ~= "function" then return nil, "GetChannelList is unavailable" end
  local values = { pcall(GetChannelList) }
  if not values[1] then return nil, tostring(values[2]) end

  local channels = {}
  -- Repeating id, name pairs; any other value between two pairs is passed over.
  local i, count = 2, table.maxn(values)
  while i < count do
    local channelId, channelName = values[i], values[i + 1]
    if type(channelId) == "number" and channelId > 0 and type(channelName) == "string" then
      channels[#channels + 1] = { id = channelId, name = channelName }
      i = i + 2
    else
      i = i + 1
    end
  end
  return channels
end

local function PrintJoinedChannels()
  local channels, err = GetJoinedChannels()
  if not channels then
    WF.Print("channel list unavailable: " .. tostring(err))
    return false
  end
  if #channels == 0 then
    WF.Print("joined channels: none")
    return true
  end

  local parts = {}
  for i = 1, #channels do
    parts[#parts + 1] = tostring(channels[i].id) .. "=" .. WF.Sanitize(channels[i].name, 40)
  end
  WF.Print("joined channels: " .. table.concat(parts, ", "))
  return true
end

-- The joined default channel, read again at most once a second: transport asks
-- for it on every tick and every line. A join or a leave clears it at once.
local joinedCache = { at = nil, channel = nil }

local function JoinDiagnosticChannel(requestedName, quiet)
  local name = requestedName
  if not name or name == "" then name = DEFAULT_CUSTOM_CHANNEL end
  if #name > 40 or not IsPrintableASCII(name) then
    if not quiet then WF.Print("channel join failed: name must be 1-40 printable ASCII characters") end
    return false, "name must be 1-40 printable ASCII characters"
  end
  if type(JoinChannelByName) ~= "function" then
    if not quiet then WF.Print("channel join failed: JoinChannelByName is unavailable") end
    return false, "JoinChannelByName is unavailable"
  end

  joinedCache.at = nil
  local ok, result = pcall(JoinChannelByName, name)
  local channelId = ok and tonumber(result) or nil
  if ok and (not channelId or channelId <= 0) and type(GetChannelName) == "function" then
    local lookupOk, lookupResult = pcall(GetChannelName, name)
    if lookupOk then channelId = tonumber(lookupResult) end
  end
  Storage:AddResult({
    kind = "CHANNEL_JOIN",
    status = ok and "CALL_ACCEPTED" or "CALL_FAILED",
    channelName = name,
    channelId = channelId,
    error = not ok and tostring(result) or nil,
  })
  if not ok then
    if not quiet then WF.Print("channel join failed: " .. tostring(result)) end
    return false, tostring(result)
  end

  if not quiet then
    WF.Print("channel join call accepted: " .. name .. " id=" .. tostring(channelId or "pending"))
    PrintJoinedChannels()
  end
  return true, nil, channelId, name
end

local function FindJoinedChannel(requestedName)
  local name = requestedName
  if not name or name == "" then name = DEFAULT_CUSTOM_CHANNEL end
  local expected = string.lower(name)
  local default = expected == string.lower(DEFAULT_CUSTOM_CHANNEL)
  local now = WF.Now()
  if default and joinedCache.at and now >= joinedCache.at and now - joinedCache.at < 1 then
    if joinedCache.channel then return joinedCache.channel end
    return nil, "channel is not joined or the join is still pending"
  end
  local channels, err = GetJoinedChannels()
  if not channels then return nil, err end

  local found
  for i = 1, #channels do
    if string.lower(channels[i].name) == expected then found = channels[i] break end
  end
  if default then joinedCache.at, joinedCache.channel = now, found end
  if found then return found end
  return nil, "channel is not joined or the join is still pending"
end

-- The channel carries Warfront's data as chat text, so the main chat window
-- never shows it. /wf tab opens a window named exactly like the channel; any
-- other window shows it only when the player adds it.
local MAIN_CHAT_WINDOW = 1

local function ChannelTabName(channelName)
  if type(channelName) ~= "string" then return nil end
  if string.lower(channelName) == string.lower(DEFAULT_CUSTOM_CHANNEL) then return DEFAULT_CUSTOM_CHANNEL end
  return channelName
end

local function MaxChatWindows()
  return type(NUM_CHAT_WINDOWS) == "number" and NUM_CHAT_WINDOWS or 7
end

-- Title, and whether the window is open: a closed one keeps its saved title.
local function ChatWindow(frameIndex)
  if type(GetChatWindowInfo) ~= "function" then return nil, false end
  local ok, tabName, _, _, _, _, _, shown, _, docked = pcall(GetChatWindowInfo, frameIndex)
  if not ok or type(tabName) ~= "string" then return nil, false end
  return tabName, (shown and shown ~= 0 or docked and docked ~= 0) and true or false
end

local function TabShowsChannel(frameIndex, channelName)
  return ChatWindow(frameIndex) == ChannelTabName(channelName)
end

local function FindChannelTab(channelName)
  for frameIndex = 1, MaxChatWindows() do
    local tabName, open = ChatWindow(frameIndex)
    if open and tabName == ChannelTabName(channelName) then return _G["ChatFrame" .. frameIndex] end
  end
  return nil
end

-- Opens the tab (only ever asked by /wf tab).
local function OpenChannelTab(channelName)
  local chatFrame = FindChannelTab(channelName)
  if chatFrame then return chatFrame end
  if type(FCF_OpenNewWindow) ~= "function" then return nil, "the client cannot open a chat window" end
  local ok, err = pcall(FCF_OpenNewWindow, ChannelTabName(channelName))
  if not ok then return nil, tostring(err) end
  chatFrame = FindChannelTab(channelName)
  if not chatFrame then return nil, "no chat window slot is available" end
  return chatFrame
end

-- Chat payloads are plain here; kept for the shared protocol code.
local function IsSecret(value)
  return type(issecretvalue) == "function" and issecretvalue(value) and true or false
end

-- A chat window prints only the channels listed on it, while CHAT_MSG_CHANNEL
-- still reaches Warfront's own frame. The list is kept twice: saved by the
-- client (RemoveChatWindowChannel) and live on the frame (channelList).
local function ListChannel(frameIndex, channelName, listed)
  local change = listed and AddChatWindowChannel or RemoveChatWindowChannel
  if type(change) == "function" then pcall(change, frameIndex, channelName) end
  local chatFrame = _G["ChatFrame" .. frameIndex]
  local list = type(chatFrame) == "table" and chatFrame.channelList
  if type(list) ~= "table" then return end
  local zones = type(chatFrame.zoneChannelList) == "table" and chatFrame.zoneChannelList or nil
  local expected, present = string.lower(channelName), false
  for index = #list, 1, -1 do
    if type(list[index]) == "string" and string.lower(list[index]) == expected then
      if listed then
        present = true
      else
        table.remove(list, index)
        if zones then table.remove(zones, index) end
      end
    end
  end
  if listed and not present then
    list[#list + 1] = channelName
    if zones then zones[#list] = 0 end
  end
end

-- openTab: /wf tab asked for the window that shows the raw lines.
local function ApplyChannelDisplay(channel, openTab)
  if not channel then return false, "channel is unavailable" end
  ListChannel(MAIN_CHAT_WINDOW, channel.name, false)
  if openTab then
    local chatFrame, tabError = OpenChannelTab(channel.name)
    if not chatFrame then return false, tabError end
  end
  for frameIndex = MAIN_CHAT_WINDOW + 1, MaxChatWindows() do
    if TabShowsChannel(frameIndex, channel.name) then ListChannel(frameIndex, channel.name, true) end
  end
  return true
end

-- Display guard: the client or another addon may list the channel on the main
-- window again, so the stock chat handler is asked to skip all of its events
-- there. In other windows only players coming and going are skipped, except in
-- the channel's own tab. Display only: reception has its own frame.
local CHANNEL_DISPLAY_EVENTS = {
  CHAT_MSG_CHANNEL = true, CHAT_MSG_CHANNEL_JOIN = true, CHAT_MSG_CHANNEL_LEAVE = true,
  CHAT_MSG_CHANNEL_NOTICE = true, CHAT_MSG_CHANNEL_NOTICE_USER = true, CHAT_MSG_CHANNEL_LIST = true,
}
local CHANNEL_CROWD_EVENTS = {
  CHAT_MSG_CHANNEL_JOIN = true, CHAT_MSG_CHANNEL_LEAVE = true, CHAT_MSG_CHANNEL_NOTICE_USER = true,
}

-- arg9 is the bare channel name; arg4 the numbered one ("7. Warfront").
local function EventChannelName(numbered, base)
  if type(base) == "string" and base ~= "" then return base end
  if type(numbered) ~= "string" then return nil end
  return string.match(numbered, "^%d+%.%s*(.+)$") or (numbered ~= "" and numbered or nil)
end

local function HidesChannelEvent(chatFrame, eventName)
  if not CHANNEL_DISPLAY_EVENTS[eventName] then return false end
  local name = EventChannelName(arg4, arg9)
  if not name or string.lower(name) ~= string.lower(DEFAULT_CUSTOM_CHANNEL) then return false end
  if type(chatFrame) == "table" and type(chatFrame.GetID) == "function" then
    local ok, frameIndex = pcall(chatFrame.GetID, chatFrame)
    if ok and type(frameIndex) == "number" and frameIndex ~= MAIN_CHAT_WINDOW then
      return CHANNEL_CROWD_EVENTS[eventName] == true and not TabShowsChannel(frameIndex, DEFAULT_CUSTOM_CHANNEL)
    end
  end
  return true
end
P2P.HidesChannelEvent = HidesChannelEvent

local function InstallChannelDisplayGuard()
  local original = ChatFrame_OnEvent
  if type(original) ~= "function" then return end
  ChatFrame_OnEvent = function(...)
    if CHANNEL_DISPLAY_EVENTS[event] then
      local ok, hidden = pcall(HidesChannelEvent, this, event)
      if ok and hidden then return end
    end
    return original(...)
  end
end
InstallChannelDisplayGuard()

-- Once the client lists the channel, synchronization starts.
local function OnChannelJoined(channel)
  local applied, applyError = ApplyChannelDisplay(channel)
  if not applied then
    WF.RecordError("chat display", applyError)
  end
  -- Tell the channel which build we run; older peers get warned, and newer
  -- ones answer so that we get warned (core/version.lua).
  if WF.Version then
    local announced, announceError = pcall(WF.Version.Announce, WF.Version)
    if not announced then WF.RecordError("version announce", announceError) end
  end
  -- Membership ticket, once per join (modules/ticket.lua, decision 0061).
  if WF.Ticket then
    local joined, joinError = pcall(WF.Ticket.OnJoined, WF.Ticket)
    if not joined then WF.RecordError("ticket join", joinError) end
  end
  -- Owner catch-up digest, 10 s later (modules/catchup.lua, decision 0038).
  if WF.Catchup then
    local joined, joinError = pcall(WF.Catchup.OnJoined, WF.Catchup)
    if not joined then WF.RecordError("catch-up join", joinError) end
  end
  if WF.Stock then
    local joined, joinError = pcall(WF.Stock.OnJoined, WF.Stock)
    if not joined then WF.RecordError("stock join", joinError) end
  end
  -- Scouts under way and discoveries (modules/scout.lua, decision 0050).
  if WF.Scout then
    local asked, askError = pcall(WF.Scout.OnJoined, WF.Scout)
    if not asked then WF.RecordError("scout join", askError) end
  end
  -- Armies under way and pending battles (modules/attack.lua, decision 0052).
  if WF.Attack then
    local asked, askError = pcall(WF.Attack.OnJoined, WF.Attack)
    if not asked then WF.RecordError("attack join", askError) end
  end
  -- Siege windows under way (modules/front.lua, decision 0098).
  if WF.Front then
    local asked, askError = pcall(WF.Front.OnJoined, WF.Front)
    if not asked then WF.RecordError("front join", askError) end
  end
  return applied, applyError
end

local function ChannelMonitorTick()
  if not channelMonitorState or WF.Now() < channelMonitorState.nextAt then return end
  channelMonitorState.nextAt = WF.Now() + CHANNEL_MONITOR_SECONDS

  local channel = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if not channel then
    channelMonitorState.channelId = nil
    return
  end
  if channelMonitorState.channelId == channel.id then return end

  channelMonitorState.channelId = channel.id
  local synchronized, syncError = OnChannelJoined(channel)
  Storage:AddResult({
    kind = "CHANNEL_SYNC_START",
    status = synchronized and "STARTED" or "DISPLAY_FAILED",
    channelId = channel.id,
    channelName = channel.name,
    error = syncError,
  })
end

local function StartChannelMonitor()
  if channelMonitorState then return end
  channelMonitorState = {
    nextAt = WF.Now() + 1,
  }
  channelMonitorFrame:SetScript("OnUpdate", ChannelMonitorTick)
end
StartChannelMonitor()

local function OpenPreparedChatNow(text)
  if type(ChatFrame_OpenChat) == "function" then
    local ok, err = pcall(ChatFrame_OpenChat, text)
    if ok then return true end
    return false, tostring(err)
  end
  return false, "the native chat composer is unavailable"
end

function P2P.ChannelJoined()
  return FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL) ~= nil
end

-- The joined channel's number (as a string, like arg8 of its lines) and name.
function P2P.ChannelTarget()
  local channel = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if not channel then return nil end
  return tostring(channel.id), channel.name
end

-- Main window "Connect" button: "joined", "joining" (call made), or nil and an
-- error. modules/channel_autojoin.lua makes the same call at login.
function P2P.JoinChannelFromUI()
  if P2P.ChannelJoined() then return "joined" end
  local joined, joinError = JoinDiagnosticChannel(DEFAULT_CUSTOM_CHANNEL, true)
  if joined then return "joining" end
  WF.RecordError("channel join", joinError)
  return nil, joinError
end
P2P.JoinChannelAuto = P2P.JoinChannelFromUI

local function PreparedChatTick()
  if not preparedChatState then return end
  if WF.Now() < preparedChatState.openAt then return end

  local state = preparedChatState
  preparedChatState = nil
  preparedChatFrame:SetScript("OnUpdate", nil)
  local opened, openError = OpenPreparedChatNow(state.commandText)
  Storage:AddResult({
    kind = "CHANNEL_CHAT_PREPARE",
    status = opened and "AWAITING_USER_SEND" or "PREPARE_FAILED",
    transport = CUSTOM_CHANNEL_TRANSPORT,
    channelId = state.channelId,
    channelName = state.channelName,
    sequence = state.sequence,
    bytes = state.bytes,
    messageType = state.messageType,
    error = openError,
  })
  if opened then
    WF.Print(state.messageType .. " ready for " .. state.channelName .. "; press Enter once to send it.")
  else
    WF.Print("channel HELLO not prepared: " .. tostring(openError) .. "; manually send: " .. state.commandText)
  end
end

local function QueuePreparedChat(commandText, channel, sequence, bytes, messageType)
  if preparedChatState then return false, "another channel message is already being prepared" end
  preparedChatState = {
    commandText = commandText,
    channelId = channel.id,
    channelName = channel.name,
    sequence = sequence,
    bytes = bytes,
    messageType = messageType,
    openAt = WF.Now() + PREPARED_CHAT_DELAY_SECONDS,
  }
  preparedChatFrame:SetScript("OnUpdate", PreparedChatTick)
  return true
end

local function PrepareChannelMessage(messageType, data, requestedName)
  local channel, channelError = FindJoinedChannel(requestedName)
  if not channel then return false, channelError end

  local id = CHANNEL_ID_BY_TYPE[messageType]
  if not id then return false, "invalid message type" end
  if not IsPrintableASCII(data or "") then return false, "data must contain printable ASCII only" end

  local attached, attachError = ApplyChannelDisplay(channel)
  if not attached then return false, attachError end

  local db = Storage:GetDB()
  local sequence = Storage:NextSequence()
  if not db or not sequence then return false, "storage is unavailable" end

  local visiblePayload = ChannelWire(id, db.session.id, sequence, data)
  if #visiblePayload > CUSTOM_CHANNEL_MAX_BYTES then
    return false, "prepared channel message exceeds 255 bytes"
  end

  local commandText = "/" .. tostring(channel.id) .. " " .. visiblePayload
  local queued, queueError = QueuePreparedChat(commandText, channel, sequence, #visiblePayload, messageType)
  Storage:AddResult({
    kind = "CHANNEL_CHAT_PREPARE",
    status = queued and "QUEUED" or "PREPARE_FAILED",
    transport = CUSTOM_CHANNEL_TRANSPORT,
    channelId = channel.id,
    channelName = channel.name,
    sequence = sequence,
    bytes = #visiblePayload,
    messageType = messageType,
    error = queueError,
  })
  if not queued then return false, queueError .. "; manually send: " .. commandText end

  WF.Print(messageType .. " queued for " .. channel.name .. "; the populated chat input will open next.")
  return true
end

local function PrepareChannelHello(requestedName)
  return PrepareChannelMessage("HELLO", WF.version, requestedName)
end

local function PrepareChannelData(data)
  if not data or data == "" then return false, "text is required" end
  return PrepareChannelMessage("DATA", data, DEFAULT_CUSTOM_CHANNEL)
end

-- retryCall: only the channel retry (decision 0076) passes it; it goes past
-- CHANNEL_SEND_OFF and runs right before the client call.
local function SendChannelDataInternal(id, data, reservedSequence, maximumBytes, resultKind, key, priority, retryCall)
  if not data or data == "" then return false, "text is required" end
  if not IsPrintableASCII(data) then return false, "data must contain printable ASCII only" end
  if string.find(data, "|", 1, true) then return false, "data cannot contain | on the visible channel transport" end

  if CHANNEL_SEND_OFF and not retryCall then
    -- A capture line still crosses to the other faction (decision 0068) and
    -- reaches the supplementary hidden channel, group, guild and contacts as
    -- addon messages (decisions 0077 and 0134).
    if CAPTURE_IDS[id] then
      local db = Storage:GetDB()
      local sequence = reservedSequence or Storage:NextSequence()
      if db and db.session and sequence then
        if WF.Relay and WF.Relay.OnLocalSend then
          local hooked, hookError = pcall(WF.Relay.OnLocalSend, WF.Relay, id, db.session.id, sequence, data, "own")
          if not hooked then WF.RecordError("relay local send", hookError) end
        end
        if WF.Transport and WF.Transport.Send then
          local called, taken, reason = pcall(WF.Transport.Send, WF.Transport, id, data, db.session.id, sequence,
            key, priority)
          if not called then
            WF.RecordError("transport send", taken)
          elseif taken then
            return true, nil, sequence
          else
            return false, tostring(reason or CHANNEL_SEND_OFF_ERROR)
          end
        end
      end
    end
    -- The relay's beacons and far rebroadcasts, and the version announce, go
    -- to our group instead (decision 0077 step 5 and § 5f); a group is a
    -- broadcast medium like the channel.
    if (id == "B" or id == "R" or id == "V") and WF.Transport and WF.Transport.SendRelayLine then
      local db = Storage:GetDB()
      local sequence = reservedSequence or Storage:NextSequence()
      if db and db.session and sequence then
        local called, taken = pcall(WF.Transport.SendRelayLine, WF.Transport, id, data, db.session.id, sequence,
          key, priority)
        if not called then
          WF.RecordError("transport relay line", taken)
        elseif taken then
          return true, nil, sequence
        end
      end
    end
    return false, CHANNEL_SEND_OFF_ERROR
  end

  local channel, channelError = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if not channel then return false, channelError end
  if type(SendChatMessage) ~= "function" then return false, "SendChatMessage is unavailable" end

  local db = Storage:GetDB()
  local sequence = reservedSequence or Storage:NextSequence()
  if not db or not sequence then return false, "storage is unavailable" end

  local visiblePayload = ChannelWire(id, db.session.id, sequence, data)
  local messageType = ChannelMessageType(id)
  local allowedBytes = maximumBytes or CUSTOM_CHANNEL_MAX_BYTES
  if #visiblePayload > allowedBytes then
    return false, "complete visible channel message exceeds " .. tostring(allowedBytes) .. " bytes"
  end

  Storage:IncrementSend(CUSTOM_CHANNEL_TRANSPORT, "attempted")
  -- 1.12 targets a channel by its number: FrameXML resolves it with
  -- GetChannelName before SendChatMessage; a name is not delivered on OctoWoW.
  local channelId, channelName = channel.id, channel.name
  local sendFn = SendChatMessage
  if retryCall then
    sendFn = function(a1, a2, a3, a4)
      pcall(retryCall, WF.Now())
      return SendChatMessage(a1, a2, a3, a4)
    end
  end
  local ok, result = Gate(sendFn, 4, visiblePayload, "CHANNEL", nil, channelId,
    SendRecorder(CUSTOM_CHANNEL_TRANSPORT, messageType, sequence, visiblePayload, "SendChatMessage CHANNEL",
      function(sent, errorText, skipped)
        Storage:AddResult({
          kind = resultKind or "CHANNEL_VISIBLE_SEND",
          status = CallStatus(sent, skipped),
          apiVariant = "DIRECT_DEFAULT_NUMBER",
          transport = CUSTOM_CHANNEL_TRANSPORT,
          channelId = channelId,
          channelName = channelName,
          sequence = sequence,
          bytes = #visiblePayload,
          messageType = messageType,
          error = errorText,
        })
        -- A capture line also crosses to the other faction (decision 0068),
        -- unless the send gate superseded or dropped it.
        if not skipped and CAPTURE_IDS[id] and WF.Relay and WF.Relay.OnLocalSend then
          local hooked, hookError = pcall(WF.Relay.OnLocalSend, WF.Relay, id, db.session.id, sequence, data)
          if not hooked then WF.RecordError("relay local send", hookError) end
        end
      end), key, priority)
  if not ok then return false, tostring(result) end
  return true, nil, sequence, visiblePayload
end

-- key: a queued message with the same key is superseded (WF.SendQueue).
function P2P.SendChannelData(data, reservedSequence, key)
  return SendChannelDataInternal("D", data, reservedSequence, CUSTOM_CHANNEL_MAX_BYTES, "CHANNEL_VISIBLE_SEND", key)
end

-- Capture traffic: id is one of CAPTURE_IDS, body its comma-separated fields.
-- priority marks an event (START/CAPTURED state, kill), which is never
-- replaceable (rule R12) and is dropped last when the send queue is full.
function P2P.SendChannelEvent(id, body, key, priority)
  if not CAPTURE_IDS[id] then return false, "unknown channel event id" end
  if key and priority then return false, "an event message cannot be replaceable" end
  return SendChannelDataInternal(id, body, nil, CUSTOM_CHANNEL_MAX_BYTES, "CHANNEL_VISIBLE_SEND", key,
    priority and true or nil)
end

-- Version announce (core/version.lua): flag A at channel join, R in reply.
function P2P.SendVersion(flag)
  if flag ~= "A" and flag ~= "R" then return false, "invalid version flag" end
  return SendChannelDataInternal("V", flag, nil, CUSTOM_CHANNEL_MAX_BYTES, "CHANNEL_VISIBLE_SEND")
end

-- Channel retry, visible test (decision 0076): one version announce past
-- CHANNEL_SEND_OFF. onCall(now) runs right before the client call.
-- Returns ok, error, sequence, payload.
function P2P.TestChannelSend(onCall)
  if type(onCall) ~= "function" then return false, "onCall is required" end
  return SendChannelDataInternal("V", "A", nil, CUSTOM_CHANNEL_MAX_BYTES, "CHANNEL_RETRY_SEND", nil, nil, onCall)
end

-- Relay lines (modules/relay.lua, decision 0068): B bridge beacon, R packet
-- relayed from the other faction. Never bridged again.
function P2P.SendRelayLine(id, body, key, priority)
  if id ~= "B" and id ~= "R" then return false, "unknown relay line id" end
  if key and priority then return false, "an event message cannot be replaceable" end
  return SendChannelDataInternal(id, body, nil, CUSTOM_CHANNEL_MAX_BYTES, "CHANNEL_VISIBLE_SEND", key,
    priority and true or nil)
end

-- CHAT_MSG_CHANNEL: 1 text, 2 author, 4 numbered channel name, 8 its number,
-- 9 its bare name, 11 the author's race, 13 the class, written by the server. A line of
-- another channel or without an author is refused like a lost line.
local CHANNEL_KEY = string.lower(DEFAULT_CUSTOM_CHANNEL)

local function ChannelLine(text, author, baseName)
  if type(text) ~= "string" or IsSecret(text) then return nil, nil, "no text" end
  if type(baseName) ~= "string" or IsSecret(baseName) or string.lower(baseName) ~= CHANNEL_KEY then
    return nil, nil, "other channel"
  end
  if type(author) ~= "string" or IsSecret(author) or author == "" then return nil, nil, "no author" end
  -- The name keeps its own bytes: an escaped copy would be a second identity
  -- for a non-Latin name, beside the one units, guild and saved data give.
  if #author > 100 or string.find(author, "[%z\1-\31\127]") then return nil, nil, "bad author" end
  return text, author
end

P2P.ChannelLine = ChannelLine

-- Ours goes to modules/transport.lua, the one reception path: its duplicate
-- check, admission and routing are the same for every transport. The diagnostic
-- envelopes of /wfd p2p stay here.
local function OnChannelMessage(_, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13)
  local text, sender, refusal = ChannelLine(a1, a2, EventChannelName(a4, a9))
  if refusal == "other channel" then return end
  P2P.channelEvents = (P2P.channelEvents or 0) + 1
  if not text then
    P2P.channelRefused = (P2P.channelRefused or 0) + 1
    return
  end
  if WF.Transport and WF.Transport.OnChannelChat then
    local ok, err = pcall(WF.Transport.OnChannelChat, WF.Transport, text, sender, a8,
      EventChannelName(a4, a9), a11, a13)
    if not ok then WF.RecordError("channel line", err) end
  end
end

local channelRegistered, channelRegistrationError = WF.RegisterEvent("CHAT_MSG_CHANNEL", OnChannelMessage)
WF.RegisterEvent("CHAT_MSG_CHANNEL_NOTICE", function() joinedCache.at = nil end)
P2P.channelRegistration = {
  attempted = true,
  accepted = channelRegistered and true or false,
  error = channelRegistrationError and WF.Sanitize(channelRegistrationError, 200) or nil,
}
Storage:AddResult({
  kind = "EVENT_REGISTRATION",
  event = "CHAT_MSG_CHANNEL",
  status = channelRegistered and "REGISTER_ACCEPTED" or "REGISTER_FAILED",
  error = P2P.channelRegistration.error,
})

-- Independent probe: a bare frame counting CHAT_MSG_CHANNEL outside the shared
-- dispatcher, to tell a client that stops delivering from a dispatcher fault.
P2P.probeChannelEvents = 0
local probeOk, probe = pcall(CreateFrame, "Frame", "WarfrontChannelProbe", UIParent)
if probeOk and probe then
  P2P.probeRegistered = pcall(probe.RegisterEvent, probe, "CHAT_MSG_CHANNEL") and true or false
  probe:SetScript("OnEvent", function()
    P2P.probeChannelEvents = P2P.probeChannelEvents + 1
  end)
end

local function SendAutomaticChannelProbe(channel, apiVariant, sender)
  local db = Storage:GetDB()
  local sequence = Storage:NextSequence()
  if not db or not sequence then return false, "storage is unavailable" end

  local tag = "AUTO_" .. apiVariant
  local payload = Wire("DATA", db.session.id, sequence, tag)
  if #payload > MAX_MESSAGE_BYTES then return false, "probe payload exceeds the 1.12 addon message limit" end

  Storage:IncrementSend("CHANNEL", "attempted")
  local ok, result = Gate(sender, 1, payload, nil, nil, nil,
    SendRecorder("CHANNEL", "DATA", sequence, payload, "automatic CHANNEL probe " .. apiVariant,
      function(sent, errorText, skipped)
        Storage:AddResult({
          kind = "CHANNEL_AUTOMATIC_PROBE",
          status = CallStatus(sent, skipped),
          apiVariant = apiVariant,
          channelId = channel.id,
          channelName = channel.name,
          sequence = sequence,
          tag = tag,
          error = errorText,
        })
      end))
  return ok, ok and nil or tostring(result), payload
end

local function SendAutomaticChannelProbes()
  if CHANNEL_SEND_OFF then return false, CHANNEL_SEND_OFF_ERROR end
  local channel, channelError = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if not channel then return false, channelError end

  local attempted = 0
  local accepted = 0
  local function Probe(apiVariant, sender)
    attempted = attempted + 1
    local ok = SendAutomaticChannelProbe(channel, apiVariant, sender)
    if ok then accepted = accepted + 1 end
  end

  if type(SendAddonMessage) == "function" then
    Probe("GLOBAL_THREE", function(payload)
      return SendAddonMessage(PREFIX, payload, "CHANNEL")
    end)
    Probe("GLOBAL_FOUR_ID", function(payload)
      return SendAddonMessage(PREFIX, payload, "CHANNEL", channel.id)
    end)
    Probe("GLOBAL_FOUR_NAME", function(payload)
      return SendAddonMessage(PREFIX, payload, "CHANNEL", channel.name)
    end)
  end

  if type(SendChatMessage) == "function" then
    Probe("CHAT_ADDON_DIRECT", function(payload)
      return SendChatMessage(PREFIX .. "\t" .. payload, "CHANNEL", "ADDON", channel.id)
    end)
  end

  Storage:AddResult({
    kind = "CHANNEL_AUTOMATIC_PROBE_SET",
    status = attempted > 0 and "COMPLETED" or "NO_API",
    channelId = channel.id,
    channelName = channel.name,
    attempted = attempted,
    submitted = accepted,
  })
  if attempted == 0 then return false, "no automatic channel API is available" end
  return true, nil, attempted, accepted
end

-- Channel retry, hidden test (decision 0076): one addon message on the
-- channel past CHANNEL_SEND_OFF. onCall(now) runs right before the client
-- call, onResult(result) gets the client's return value.
-- Returns ok, error, payload.
function P2P.TestChannelAddon(onCall, onResult)
  if type(onCall) ~= "function" or type(onResult) ~= "function" then
    return false, "onCall and onResult are required"
  end
  local channel, channelError = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if not channel then return false, channelError end
  if type(SendAddonMessage) ~= "function" then return false, "SendAddonMessage is unavailable" end
  return SendAutomaticChannelProbe(channel, "RETRY", function(payload)
    pcall(onCall, WF.Now())
    local result = SendAddonMessage(PREFIX, payload, "CHANNEL", channel.id)
    pcall(onResult, result)
    return result
  end)
end

local function BuildVisibleAutomaticProbe(channel, apiVariant)
  local db = Storage:GetDB()
  local sequence = Storage:NextSequence()
  if not db or not sequence then return nil, nil, nil, "storage is unavailable" end
  local tag = "AUTO_VISIBLE_" .. apiVariant
  local visiblePayload = ChannelWire("D", db.session.id, sequence, tag)
  if #visiblePayload > CUSTOM_CHANNEL_MAX_BYTES then
    return nil, nil, nil, "visible probe exceeds 255 bytes"
  end
  return visiblePayload, sequence, tag
end

local function RecordVisibleAutomaticProbe(channel, apiVariant, sequence, tag, visiblePayload, ok, errorText, skipped)
  Storage:AddResult({
    kind = "CHANNEL_VISIBLE_AUTOMATIC_PROBE",
    status = CallStatus(ok, skipped),
    apiVariant = apiVariant,
    transport = CUSTOM_CHANNEL_TRANSPORT,
    channelId = channel.id,
    channelName = channel.name,
    sequence = sequence,
    bytes = visiblePayload and #visiblePayload or nil,
    messageType = "DATA",
    tag = tag,
    error = errorText,
  })
end

local function SendVisibleAutomaticChannelProbes()
  if CHANNEL_SEND_OFF then return false, CHANNEL_SEND_OFF_ERROR end
  local channel, channelError = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if not channel then return false, channelError end
  if type(SendChatMessage) ~= "function" then return false, "SendChatMessage is unavailable" end

  local attempted = 0
  local accepted = 0
  local function Probe(apiVariant, sender)
    local visiblePayload, sequence, tag, buildError = BuildVisibleAutomaticProbe(channel, apiVariant)
    if not visiblePayload then return false, buildError end
    attempted = attempted + 1
    local ok = Gate(sender, 1, visiblePayload, nil, nil, nil, function(sent, errorText, skipped)
      RecordVisibleAutomaticProbe(channel, apiVariant, sequence, tag, visiblePayload, sent, errorText, skipped)
    end)
    if ok then accepted = accepted + 1 end
    return ok
  end

  Probe("DIRECT_DEFAULT_NAME", function(payload)
    return SendChatMessage(payload, "CHANNEL", nil, channel.name)
  end)

  local defaultLanguage
  if type(GetDefaultLanguage) == "function" then
    local languageOk, language = pcall(GetDefaultLanguage)
    if languageOk and type(language) == "string" and language ~= "" then defaultLanguage = language end
  end
  if defaultLanguage then
    Probe("DIRECT_LANGUAGE_NAME", function(payload)
      return SendChatMessage(payload, "CHANNEL", defaultLanguage, channel.name)
    end)
  end

  Probe("DIRECT_DEFAULT_ID", function(payload)
    return SendChatMessage(payload, "CHANNEL", nil, tostring(channel.id))
  end)

  if type(RunScript) == "function" then
    Probe("RUNSCRIPT_NAME", function(payload)
      local code = string.format("SendChatMessage(%q, %q, nil, %q)", payload, "CHANNEL", channel.name)
      return RunScript(code)
    end)
  end

  Storage:AddResult({
    kind = "CHANNEL_VISIBLE_AUTOMATIC_PROBE_SET",
    status = "COMPLETED",
    channelId = channel.id,
    channelName = channel.name,
    attempted = attempted,
    submitted = accepted,
  })
  return true, nil, attempted, accepted
end

local function SendInvisibleTransportProbe(apiVariant, transport, target, sender)
  local db = Storage:GetDB()
  local sequence = Storage:NextSequence()
  if not db or not sequence then return false, "storage is unavailable" end

  local tag = "AUTO_" .. apiVariant
  local payload = Wire("DATA", db.session.id, sequence, tag)
  if #payload > MAX_MESSAGE_BYTES then return false, "probe payload exceeds the 1.12 addon message limit" end

  Storage:IncrementSend(transport, "attempted")
  local ok, result = Gate(sender, 1, payload, nil, nil, nil,
    SendRecorder(transport, "DATA", sequence, payload, "invisible probe " .. apiVariant,
      function(sent, errorText, skipped)
        Storage:AddResult({
          kind = "INVISIBLE_AUTOMATIC_PROBE",
          status = CallStatus(sent, skipped),
          apiVariant = apiVariant,
          transport = transport,
          target = target,
          sequence = sequence,
          tag = tag,
          error = errorText,
        })
      end))
  return ok, ok and nil or tostring(result)
end

local function SendInvisibleTransportProbes(requestedTarget)
  if type(SendAddonMessage) ~= "function" then
    return false, "SendAddonMessage is unavailable"
  end

  local target = requestedTarget
  if target == "" then target = nil end
  -- Accented names (UTF-8) are valid player names too.
  local validName = WF.Names and WF.Names.Valid(target)
  if target and (#target > 48 or not (validName or IsPrintableASCII(target))) then
    return false, "target must be a player name of at most 48 bytes"
  end

  local attempted = 0
  local accepted = 0
  local function Probe(apiVariant, transport, probeTarget, sender)
    attempted = attempted + 1
    local ok = SendInvisibleTransportProbe(apiVariant, transport, probeTarget, sender)
    if ok then accepted = accepted + 1 end
  end

  local untargeted = { "SAY", "YELL", "EMOTE", "GUILD", "OFFICER", "INSTANCE_CHAT" }
  for i = 1, #untargeted do
    local chatType = untargeted[i]
    Probe("GLOBAL_" .. chatType, chatType, nil, function(payload)
      return SendAddonMessage(PREFIX, payload, chatType)
    end)
  end

  Probe("GLOBAL_WHISPER_THREE", "WHISPER", target, function(payload)
    return SendAddonMessage(PREFIX, payload, "WHISPER")
  end)
  if target then
    Probe("GLOBAL_WHISPER_FOUR_TARGET", "WHISPER", target, function(payload)
      return SendAddonMessage(PREFIX, payload, "WHISPER", target)
    end)
  end

  Storage:AddResult({
    kind = "INVISIBLE_AUTOMATIC_PROBE_SET",
    status = "COMPLETED",
    target = target,
    attempted = attempted,
    submitted = accepted,
  })
  return true, nil, attempted, accepted
end

local function SendPing(transport, whisperTarget)
  local db = Storage:GetDB()
  local sequence = Storage:NextSequence()
  if not db or not sequence then return false, "storage is unavailable" end
  local token = db.session.id .. "-" .. tostring(sequence) .. "-" .. tostring(math.floor(WF.Now() * 1000))
  pendingPings[token] = {
    sentAt = WF.Now(), sequence = sequence,
    transport = whisperTarget and TW_WHISPER_TRANSPORT or Upper(transport),
  }
  pendingPingOrder[#pendingPingOrder + 1] = token
  while #pendingPingOrder > 50 do
    local old = table.remove(pendingPingOrder, 1)
    pendingPings[old] = nil
  end
  local ok, err
  if whisperTarget then
    ok, err = SendTwWhisper(whisperTarget, "PING", token, sequence)
  else
    ok, err = P2P.SendEnvelope("PING", transport, token, sequence)
  end
  if not ok then pendingPings[token] = nil end
  return ok, err
end

local function SendExactSize(transport, requestedSize)
  local db = Storage:GetDB()
  local sequence = Storage:NextSequence()
  if not db or not sequence then return false, "storage is unavailable" end
  local header = Wire("DATA", db.session.id, sequence, "")
  local marker = "SIZE=" .. tostring(requestedSize) .. ";BODY="
  local fillLength = requestedSize - #header - #marker
  if fillLength < 0 then return false, "requested size is too small for the envelope" end
  if requestedSize > MAX_MESSAGE_BYTES then return false, "requested size exceeds the safety limit" end
  return P2P.SendEnvelope("DATA", transport, marker .. MakeFill(fillLength), sequence)
end

local function StopSizeSweep(reason)
  if not sizeSweepState then return end
  local completed = sizeSweepState.index
  local total = #sizeSweepState.sizes
  local profile = sizeSweepState.profile
  sizeSweepState = nil
  sizeSweepFrame:SetScript("OnUpdate", nil)
  Storage:AddResult({ kind = "SIZE_SWEEP_END", status = reason, profile = profile, completed = completed, requested = total })
  WF.Print("size sweep " .. profile .. " stopped: " .. tostring(reason) .. " (" .. completed .. "/" .. total .. ")")
end

local function SizeSweepTick()
  if not sizeSweepState then return end
  local now = WF.Now()
  if now < sizeSweepState.nextAt then return end

  local nextIndex = sizeSweepState.index + 1
  local requestedSize = sizeSweepState.sizes[nextIndex]
  local total = #sizeSweepState.sizes
  WF.Print("SIZE TRY bytes=" .. requestedSize .. " profile=" .. sizeSweepState.profile .. " step=" .. nextIndex .. "/" .. total)
  local ok, err = SendExactSize(sizeSweepState.transport, requestedSize)
  sizeSweepState.index = nextIndex
  sizeSweepState.nextAt = now + sizeSweepState.intervalSeconds
  Storage:AddResult({
    kind = "SIZE_SWEEP_STEP",
    status = ok and "CALL_ACCEPTED" or "CALL_FAILED",
    transport = sizeSweepState.transport,
    index = nextIndex,
    requestedBytes = requestedSize,
    error = err,
  })
  if ok then
    WF.Print("SIZE ACCEPTED bytes=" .. requestedSize)
  else
    WF.Print("SIZE FAILED bytes=" .. requestedSize .. " error=" .. tostring(err))
  end

  if nextIndex >= #sizeSweepState.sizes then
    StopSizeSweep("COMPLETED")
  end
end

sizeSweepFrame:SetScript("OnUpdate", nil)

local function StartSizeSweep(transport, requestedProfile)
  if sizeSweepState then return false, "a size sweep is already active" end
  if burstState then return false, "a burst is already active" end
  local normalized, transportError = ValidateTransport(transport)
  if not normalized then return false, transportError end

  local profile = string.lower(requestedProfile or "")
  local sizes
  local intervalSeconds = 1
  if profile == "" or profile == "baseline" then
    profile = "baseline"
    sizes = SIZE_SWEEP_BASELINE_BYTES
  elseif profile == "boundary" or profile == "extended" then
    profile = "boundary"
    sizes = SIZE_SWEEP_BOUNDARY_BYTES
  else
    return false, "profile must be baseline or boundary"
  end

  sizeSweepState = {
    transport = normalized,
    profile = profile,
    sizes = sizes,
    intervalSeconds = intervalSeconds,
    index = 0,
    startedAt = WF.Now(),
    nextAt = WF.Now(),
  }
  Storage:AddResult({
    kind = "SIZE_SWEEP_START",
    status = "STARTED",
    transport = normalized,
    profile = profile,
    messages = #sizes,
    intervalSeconds = intervalSeconds,
  })
  sizeSweepFrame:SetScript("OnUpdate", SizeSweepTick)
  return true, nil, profile, #sizes, intervalSeconds
end

local function BuildBurstData(index, count, dataBytes)
  local marker = "B=" .. tostring(index) .. "/" .. tostring(count) .. ";"
  if #marker > dataBytes then return nil end
  return marker .. MakeFill(dataBytes - #marker)
end

local function StopBurst(reason)
  if not burstState then return end
  local completed = burstState.sent
  local total = burstState.count
  burstState = nil
  burstFrame:SetScript("OnUpdate", nil)
  Storage:AddResult({ kind = "BURST_END", status = reason, sent = completed, requested = total })
  WF.Print("burst stopped: " .. tostring(reason) .. " (" .. completed .. "/" .. total .. ")")
end

local function BurstTick()
  if not burstState then return end
  local now = WF.Now()
  if now < burstState.nextAt then return end
  if now - burstState.startedAt > MAX_BURST_SECONDS + 1 then
    StopBurst("TIME_LIMIT")
    return
  end

  local nextIndex = burstState.sent + 1
  local data = BuildBurstData(nextIndex, burstState.count, burstState.dataBytes)
  if not data then
    StopBurst("INVALID_SIZE")
    return
  end

  local ok, err = P2P.SendEnvelope("BURST", burstState.transport, data)
  if not ok then
    Storage:AddResult({ kind = "BURST_ERROR", status = "CALL_FAILED", error = err, index = nextIndex })
    StopBurst("SEND_FAILED")
    return
  end

  burstState.sent = nextIndex
  burstState.nextAt = now + (1 / burstState.rate)
  if burstState.sent >= burstState.count then StopBurst("COMPLETED") end
end

burstFrame:SetScript("OnUpdate", nil)

local function StartBurst(transport, count, dataBytes, rate)
  if burstState then return false, "a burst is already active" end
  if sizeSweepState then return false, "a size sweep is already active" end
  local normalized, transportError = ValidateTransport(transport)
  if not normalized then return false, transportError end
  if count < 1 or count > MAX_BURST_COUNT then return false, "count must be between 1 and 50" end
  if dataBytes < 12 or dataBytes > MAX_DATA_BYTES then return false, "data bytes must be between 12 and " .. MAX_DATA_BYTES end
  if rate ~= 1 and rate ~= 2 and rate ~= 4 then return false, "rate must be 1, 2, or 4 messages/second (send gate: 0.25 s apart, a 1.1 s pause after 6 close sends)" end
  if ((count - 1) / rate) > MAX_BURST_SECONDS then return false, "burst duration would exceed 10 seconds" end

  burstState = {
    transport = normalized,
    count = count,
    dataBytes = dataBytes,
    rate = rate,
    sent = 0,
    startedAt = WF.Now(),
    nextAt = WF.Now(),
  }
  Storage:AddResult({
    kind = "BURST_START",
    status = "STARTED",
    transport = normalized,
    count = count,
    dataBytes = dataBytes,
    rate = rate,
  })
  burstFrame:SetScript("OnUpdate", BurstTick)
  return true
end

local function PrintStatus()
  local db = Storage:GetDB()
  local receive = db and db.receiveStats or {}
  local send = db and db.sendStats or {}
  local registration = P2P.registration or {}
  local channelRegistration = P2P.channelRegistration or {}
  WF.Print("version=" .. WF.version .. " channel=WF" .. tostring(CHANNEL_LEVEL) .. " addon=V1 prefix=" .. PREFIX .. " session=" .. tostring(db and db.session.id or "none"))
  if WF.Version then WF.Print(WF.Version:Summary()) end
  WF.Print("CHAT_MSG_ADDON registration=" .. (registration.accepted and "accepted" or "failed") .. " handler=" .. WF.handlerShape)
  WF.Print("CHAT_MSG_CHANNEL registration=" .. (channelRegistration.accepted and "accepted" or "failed") .. " assisted transport=" .. CUSTOM_CHANNEL_TRANSPORT)
  local joinedChannel = FindJoinedChannel(DEFAULT_CUSTOM_CHANNEL)
  if joinedChannel then
    WF.Print("custom channel=" .. joinedChannel.name .. " id=" .. tostring(joinedChannel.id) .. " joined=yes chat=tab "
      .. DEFAULT_CUSTOM_CHANNEL .. " only")
  else
    WF.Print("custom channel=" .. DEFAULT_CUSTOM_CHANNEL .. " joined=no")
  end
  WF.Print("send calls attempted=" .. tostring(send.attempted or 0) .. " accepted=" .. tostring(send.acceptedCalls or 0) .. " failed=" .. tostring(send.failedCalls or 0) .. " skipped=" .. tostring(send.skippedCalls or 0))
  WF.Print(WF.SendQueue:Summary())
  WF.Print("receive events=" .. tostring(receive.events or 0) .. " prefix=" .. tostring(receive.prefixMatches or 0) .. " valid=" .. tostring(receive.validMessages or 0) .. " malformed=" .. tostring(receive.malformed or 0))
  WF.Print("missing=" .. tostring(receive.missingSequences or 0) .. " duplicates=" .. tostring(receive.duplicates or 0) .. " out-of-order=" .. tostring(receive.outOfOrder or 0) .. " echoes=" .. tostring(receive.echoes or 0))
  if (receive.rttCount or 0) > 0 then
    local average = math.floor(((receive.rttTotalMs or 0) / receive.rttCount) + 0.5)
    WF.Print("RTT ms min/avg/max=" .. tostring(receive.rttMinMs) .. "/" .. tostring(average) .. "/" .. tostring(receive.rttMaxMs) .. " samples=" .. tostring(receive.rttCount))
  else
    WF.Print("PONG round trips observed=0")
  end
  if registration.error then WF.Print("registration error: " .. registration.error) end
  if channelRegistration.error then WF.Print("channel registration error: " .. channelRegistration.error) end
  if burstState then WF.Print("burst active: " .. burstState.sent .. "/" .. burstState.count .. " at " .. burstState.rate .. "/s") end
  if sizeSweepState then WF.Print("size sweep " .. sizeSweepState.profile .. " active: " .. sizeSweepState.index .. "/" .. #sizeSweepState.sizes) end
end

local function PrintLog(requested)
  local db = Storage:GetDB()
  local messages = db and db.lastMessages or {}
  local count = tonumber(requested) or 10
  if count < 1 then count = 1 end
  if count > 20 then count = 20 end
  local first = #messages - count + 1
  if first < 1 then first = 1 end
  if #messages == 0 then
    WF.Print("no P2P receive events captured")
    return
  end

  for i = first, #messages do
    local item = messages[i]
    local sizeSummary = ""
    if item.expectedBytes then
      sizeSummary = " size=" .. tostring(item.actualBytes) .. "/" .. tostring(item.expectedBytes) .. " exact=" .. tostring(item.exactSize)
    end
    WF.Print("#" .. i .. " " .. tostring(item.parseStatus) .. " args=" .. tostring(item.argCount) .. " type=" .. tostring(item.messageType or "-") .. " transport=" .. tostring(item.transportCandidate or "-") .. " sender?=" .. tostring(item.senderCandidate or "-") .. sizeSummary)
    local parts = {}
    for j = 1, #(item.args or {}) do
      local argument = item.args[j]
      parts[#parts + 1] = tostring(argument.index) .. ":" .. tostring(argument.valueType) .. "=" .. WF.Sanitize(argument.value, 60)
    end
    if #parts > 0 then
      WF.Print("  " .. WF.Sanitize(table.concat(parts, "; "), 300))
    end
  end
end

-- /wf help lists gameplay commands only. Diagnostics live in the separate
-- WarfrontDev addon (/wfd, decision 0115), never in Warfront's own commands.
local function PrintHelp()
  WF.Print("/wf or /wf ui (open or close the Warfront window); /wf help (this list)")
  WF.Print("/wf welcome (show the welcome window again)")
  WF.Print("/wf tab (reopen the Warfront chat tab after closing it)")
  WF.Print("/wf where (your position and the place you stand in)")
  WF.Print("/wf groups (open the Group Finder)")
  WF.Print("/wf settings (open the settings)")
  WF.Print("/wf paste (paste cloud data)")
  WF.Print("/wf army (reserve, unit costs and whether you can recruit here)")
  WF.Print("/wf recruit <unit> [count] (in your capital, or a Stronghold or War Camp held by your faction; footman, rifleman, mortar, scout)")
  WF.Print("/wf res (your resources, and the stock of the Gold Mine, Forest or Farm you stand in)")
  WF.Print("/wf garrison (garrison, Stronghold level and War Chest of the place you stand in)")
  WF.Print("/wf pledge <unit|gold|wood> [count] confirm (irreversible gift to the garrison or Stronghold War Chest)")
  WF.Print("/wf scout [POI id] (scouting status and targets, or send your scout to an enemy Outpost or Stronghold)")
  WF.Print("/wf attack [POI id footmen riflemen mortars] (armies and battles, or send an army to a discovered enemy place)")
end

-- /wfd p2p help (WarfrontDev, decision 0115); kept here for the size limits.
function P2P.PrintDevHelp()
  WF.Print("/wfd p2p status")
  WF.Print("/wfd p2p join [channel-name] | channels")
  WF.Print("/wfd p2p channelauto (hidden CHANNEL SendAddonMessage experiments; no Enter)")
  WF.Print("/wfd p2p channelvisibleauto (automatic visible API probes; no Enter)")
  WF.Print("/wfd p2p channelsend <printable ASCII text> (automatic visible P2P)")
  WF.Print("/wfd p2p invisible [target-player] (all non-group hidden probes)")
  WF.Print("/wfd p2p channelhello [channel-name] (then press Enter)")
  WF.Print("/wfd p2p channeldata <printable ASCII text> (then press Enter)")
  WF.Print("/wfd p2p hello PARTY|RAID|GUILD|INSTANCE_CHAT")
  WF.Print("/wfd p2p ping PARTY|RAID|GUILD")
  WF.Print("/wfd p2p twhisper <player> [ping|hello] (experimental hidden whisper through the server)")
  WF.Print("/wfd p2p send <transport> <printable ASCII text>")
  WF.Print("/wfd p2p size <transport> <complete message bytes>")
  WF.Print("/wfd p2p sizes <transport> [baseline|boundary]")
  WF.Print("  maximum=" .. MAX_MESSAGE_BYTES .. " message bytes (" .. ADDON_MESSAGE_MAX_BYTES .. " with prefix)")
  WF.Print("/wfd p2p burst <transport> <count> <data bytes> [1|2|4 per second]")
  WF.Print("/wfd p2p report | stop | log [1-20] | clear")
  WF.Print("channelsend uses the automatic visible custom-channel transport.")
end

local function ReportCommandResult(ok, err)
  if ok then
    WF.Print("SendAddonMessage call accepted or queued by the send gate; delivery is not yet proven.")
  else
    WF.Print("test not sent: " .. tostring(err))
  end
end

local function ChannelCommand(command, rest)
  if command == "join" then
    local channelName = TakeWord(rest)
    local joined, joinError = JoinDiagnosticChannel(channelName)
    if not joined and joinError then
      WF.Print("Warfront could not connect: " .. tostring(joinError))
    end
  elseif command == "channels" then
    PrintJoinedChannels()
  elseif command == "twhisper" then
    local target, option = TakeTarget(rest, { hello = true, ping = true })
    local ok, err
    if option == "hello" then
      ok, err = SendTwWhisper(target, "HELLO", WF.version)
    else
      ok, err = SendPing(nil, target)
    end
    if ok then
      WF.Print("hidden TW whisper sent to " .. tostring(target) .. "; only a PONG or a capture on that client proves delivery.")
    else
      WF.Print("TW whisper not sent: " .. tostring(err))
    end
  elseif command == "channelauto" then
    local ok, err, attempted, accepted = SendAutomaticChannelProbes()
    if ok then
      WF.Print("automatic hidden CHANNEL probes completed: " .. tostring(attempted) .. " attempted, " .. tostring(accepted) .. " submitted to the send gate (0.25 s apart, 1.1 s pause after 6 close sends); no Enter was required.")
    else
      WF.Print("automatic hidden CHANNEL probes not completed: " .. tostring(err))
    end
  elseif command == "channelvisibleauto" then
    local ok, err, attempted, accepted = SendVisibleAutomaticChannelProbes()
    if ok then
      WF.Print("automatic visible CHANNEL probes completed: " .. tostring(attempted) .. " attempted, " .. tostring(accepted) .. " submitted to the send gate (0.25 s apart, 1.1 s pause after 6 close sends); no Enter is required.")
    else
      WF.Print("automatic visible CHANNEL probes not started: " .. tostring(err))
    end
  elseif command == "channelsend" then
    local ok, err, sequence = P2P.SendChannelData(rest)
    if ok then
      WF.Print("automatic visible CHANNEL DATA sent as sequence " .. tostring(sequence) .. "; no user confirmation was required.")
    else
      WF.Print("automatic visible CHANNEL DATA not sent: " .. tostring(err))
    end
  elseif command == "invisible" then
    local target = TakeTarget(rest)
    local ok, err, attempted, accepted = SendInvisibleTransportProbes(target)
    if ok then
      WF.Print("non-group invisible probes completed: " .. tostring(attempted) .. " attempted, " .. tostring(accepted) .. " submitted to the send gate (0.25 s apart, 1.1 s pause after 6 close sends); no Enter was required.")
    else
      WF.Print("non-group invisible probes not completed: " .. tostring(err))
    end
  elseif command == "channelhello" then
    local channelName = TakeWord(rest)
    local ok, err = PrepareChannelHello(channelName)
    if not ok then WF.Print("channel HELLO not prepared: " .. tostring(err)) end
  elseif command == "channeldata" then
    local ok, err = PrepareChannelData(rest)
    if not ok then WF.Print("channel DATA not prepared: " .. tostring(err)) end
  else
    return false
  end
  return true
end

local function SlashCommand(message)
  local scope, rest = TakeWord(message)
  if scope == nil or string.lower(scope) == "ui" then
    if not WF.MainWindow or not WF.MainWindow.Toggle then
      WF.Print("the Warfront window is unavailable (restart the client after an update)")
      return
    end
    WF.MainWindow:Toggle()
    return
  end
  if string.lower(scope) == "unlock" then
    if not WF.MainWindow or not WF.MainWindow.ToggleLevelOpen or not WF.MainWindow:ToggleLevelOpen() then
      WF.Print("the Warfront window is unavailable (restart the client after an update)")
    end
    return
  end
  if string.lower(scope) == "welcome" then
    if not WF.Welcome or not WF.Welcome.Toggle or not WF.Welcome:Toggle() then
      WF.Print("the welcome window is unavailable (restart the client after an update)")
    end
    return
  end
  if string.lower(scope) == "tab" then
    local channel = FindJoinedChannel(nil)
    if not channel then
      WF.Print("Warfront is not connected yet")
      return
    end
    local applied, applyError = ApplyChannelDisplay(channel, true)
    if applied then
      WF.Print("Warfront chat tab restored")
    else
      WF.Print("Warfront chat tab not restored: " .. tostring(applyError))
    end
    return
  end
  if string.lower(scope or "") == "groups" or string.lower(scope or "") == "group" then
    if not WF.MainWindow or not WF.MainWindow.OpenGroups or not WF.MainWindow:OpenGroups() then
      WF.Print("the Warfront window is unavailable (restart the client after an update)")
    end
    return
  end
  if string.lower(scope or "") == "settings" then
    if not WF.SettingsPanel or not WF.SettingsPanel:Open() then WF.Print("the Warfront window is unavailable") end
    return
  end
  if string.lower(scope or "") == "paste" then
    if not WF.SettingsPanel or not WF.SettingsPanel:OpenCloudPaste() then WF.Print("the Warfront window is unavailable") end
    return
  end
  if string.lower(scope or "") == "where" then
    if not WF.Presence or not WF.Presence.PrintStatus then
      WF.Print("POI presence detection is unavailable")
      return
    end
    WF.Presence:PrintStatus()
    return
  end
  if string.lower(scope or "") == "companion" then
    if not WF.Companion then
      WF.Print("companion bridge is unavailable (restart the client after an update)")
      return
    end
    local action = string.lower(TakeWord(rest) or "")
    if action == "hide" or action == "show" then
      if WF.Companion:SetHintHidden(action == "hide") then
        WF.Print(action == "hide" and "Companion tips hidden. /wf companion show brings them back."
          or "Companion tips shown when the Companion would help.")
      else
        WF.Print("companion tips cannot be saved right now (read-only storage)")
      end
      return
    end
    WF.Companion:PrintStatus()
    return
  end
  if string.lower(scope or "") == "res" or string.lower(scope or "") == "resources" then
    if not WF.Stock or not WF.Stock.PrintStatus then
      WF.Print("resources are unavailable")
      return
    end
    WF.Stock:PrintStatus()
    return
  end
  if string.lower(scope or "") == "army" or string.lower(scope or "") == "recruit" then
    if not WF.Army or not WF.Army.PrintStatus then
      WF.Print("army is unavailable")
      return
    end
    if string.lower(scope) == "recruit" then
      WF.Army:RecruitCommand(rest)
    else
      WF.Army:PrintStatus()
    end
    return
  end
  if string.lower(scope or "") == "garrison" or string.lower(scope or "") == "pledge" then
    if not WF.Garrison or not WF.Garrison.PrintStatus then
      WF.Print("garrisons are unavailable")
      return
    end
    if string.lower(scope) == "pledge" then
      WF.Garrison:PledgeCommand(rest)
    else
      WF.Garrison:PrintStatus()
    end
    return
  end
  if string.lower(scope or "") == "scout" then
    if not WF.Scout or not WF.Scout.Command then
      WF.Print("scouting is unavailable")
      return
    end
    WF.Scout:Command(rest)
    return
  end
  if string.lower(scope or "") == "attack" then
    if not WF.Attack or not WF.Attack.Command then
      WF.Print("attacks are unavailable")
      return
    end
    WF.Attack:Command(rest)
    return
  end
  PrintHelp()
end

-- /wfd p2p (WarfrontDev addon, decision 0115). The probes stay in this file,
-- beside the locals they use; WarfrontDev only routes to them.
function P2P.DevCommand(message)
  local command, rest = TakeWord(message)
  command = string.lower(command or "")
  if ChannelCommand(command, rest) then return end
  if command == "status" then
    PrintStatus()
  elseif command == "report" then
    PrintLog(20)
    PrintStatus()
  elseif command == "hello" then
    local transport = TakeWord(rest)
    ReportCommandResult(SendHello(transport))
  elseif command == "ping" then
    local transport = TakeWord(rest)
    local normalized = Upper(transport)
    if not SAFE_AUTO_REPLY[normalized] then
      WF.Print("automatic PONG is limited to PARTY, RAID, and GUILD until targeting semantics are known")
      return
    end
    ReportCommandResult(SendPing(normalized))
  elseif command == "send" then
    local transport, text = TakeWord(rest)
    if text == "" then
      WF.Print("test not sent: text is required")
      return
    end
    ReportCommandResult(P2P.SendEnvelope("DATA", transport, text))
  elseif command == "size" then
    local transport, sizeText = TakeWord(rest)
    local requestedSize = tonumber(sizeText)
    if not requestedSize or requestedSize ~= math.floor(requestedSize) then
      WF.Print("test not sent: size must be a whole number")
      return
    end
    WF.Print("SIZE TRY bytes=" .. requestedSize .. " profile=manual step=1/1")
    local ok, err = SendExactSize(transport, requestedSize)
    if ok then
      WF.Print("SIZE ACCEPTED bytes=" .. requestedSize)
    else
      WF.Print("SIZE FAILED bytes=" .. requestedSize .. " error=" .. tostring(err))
    end
  elseif command == "sizes" then
    local transport, tail = TakeWord(rest)
    local profile = TakeWord(tail)
    local ok, err, activeProfile, messageCount, intervalSeconds = StartSizeSweep(transport, profile)
    if ok then
      WF.Print("automatic " .. activeProfile .. " size sweep started: " .. messageCount .. " messages, one every " .. intervalSeconds .. " second(s)")
    else
      WF.Print("size sweep not started: " .. tostring(err))
    end
  elseif command == "burst" then
    local transport, tail = TakeWord(rest)
    local countText
    countText, tail = TakeWord(tail)
    local dataBytesText
    dataBytesText, tail = TakeWord(tail)
    local rateText = TakeWord(tail)
    local count = tonumber(countText)
    local dataBytes = tonumber(dataBytesText)
    local rate = tonumber(rateText) or 1
    if not count or count ~= math.floor(count) or not dataBytes or dataBytes ~= math.floor(dataBytes) then
      WF.Print("burst not started: count and data bytes must be whole numbers")
      return
    end
    local ok, err = StartBurst(transport, count, dataBytes, rate)
    if ok then
      WF.Print("bounded burst started; use /wfd p2p stop to cancel")
    else
      WF.Print("burst not started: " .. tostring(err))
    end
  elseif command == "stop" then
    if burstState then
      StopBurst("USER_STOPPED")
    elseif sizeSweepState then
      StopSizeSweep("USER_STOPPED")
    else
      WF.Print("no burst or size sweep is active")
    end
  elseif command == "log" then
    local amount = TakeWord(rest)
    PrintLog(amount)
  elseif command == "clear" then
    if burstState then StopBurst("DIAGNOSTICS_CLEARED") end
    if sizeSweepState then StopSizeSweep("DIAGNOSTICS_CLEARED") end
    pendingPings = {}
    pendingPingOrder = {}
    seen = {}
    seenOrder = {}
    lastSequence = { bySession = {}, order = {} }
    Storage:ClearDiagnostics()
    WF.Print("P2P diagnostics cleared; session and sequence were preserved.")
  else
    P2P.PrintDevHelp()
  end
end

if type(SlashCmdList) == "table" then
  SLASH_WARFRONT1 = "/wf"
  SLASH_WARFRONT2 = "/warfront"
  SlashCmdList.WARFRONT = SlashCommand
else
  WF.RecordError("slash registration", "SlashCmdList is unavailable; /wf was not registered")
end

WF.Record("P2P_READY", {
  prefix = PREFIX,
  protocol = "V1",
  registrationAccepted = registered and true or false,
  maxMessageBytes = MAX_MESSAGE_BYTES,
})
