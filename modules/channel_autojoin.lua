local WF = Warfront

-- Joins the Warfront channel by itself. Nothing is shared outside it, so a
-- client that is not in the channel asks for it START_DELAY seconds after
-- loading, once the client has put the player in its own channels: a custom
-- channel joined first would take their number 1. A refused or lost channel is
-- asked for again, at most MAX_PER_SESSION times a session, so a player who
-- keeps leaving it is left alone; the window's Connect button always works.
local AutoJoin = {
  START_DELAY = 5,
  CHANNELS_WAIT = 20,     -- seconds after load the default channels may still come
  MIN_GAP = 30,           -- seconds between two calls
  MAX_PER_SESSION = 8,
  CHECK_GAP = 1,
  attempts = 0,
}
AutoJoin.loadedAt = WF.Now()
AutoJoin.nextAt = AutoJoin.loadedAt + AutoJoin.START_DELAY
AutoJoin.checkAt = AutoJoin.nextAt
WF.ChannelAutoJoin = AutoJoin

-- True once the client lists a channel of its own.
local function HasChannels()
  local list = WF.Compat.Global("GetChannelList")
  if type(list) ~= "function" then return true end
  local ok, first = pcall(list)
  return not ok or first ~= nil
end

function AutoJoin:Tick(now)
  -- A clock still at zero while loading: the delays start with the clock.
  if self.loadedAt <= 0 then
    if now > 0 then
      self.loadedAt, self.nextAt, self.checkAt = now, now + self.START_DELAY, now + self.START_DELAY
    end
    return
  end
  if now < self.checkAt or now < self.nextAt or self.attempts >= self.MAX_PER_SESSION then return end
  self.checkAt = now + self.CHECK_GAP
  local storage, p2p = WF.Storage, WF.P2PTest
  if not (storage and storage.initialized) or not (p2p and p2p.ChannelJoined and p2p.JoinChannelAuto) then return end
  if p2p.ChannelJoined() then return end
  if not HasChannels() and now - self.loadedAt < self.CHANNELS_WAIT then return end

  self.attempts = self.attempts + 1
  self.nextAt = now + self.MIN_GAP
  local status, err = p2p.JoinChannelAuto()
  storage:AddResult({
    kind = "CHANNEL_AUTO_JOIN",
    status = status or "CALL_FAILED",
    attempt = self.attempts,
    error = err,
  })
end

local frame = CreateFrame("Frame", "WarfrontAutoJoinFrame", WorldFrame)
frame:SetScript("OnUpdate", function() AutoJoin:Tick(WF.Now()) end)
