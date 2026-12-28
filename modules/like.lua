local WF = Warfront

-- Asks the player to like Warfront on its web page, with the window the Unreal addons
-- share (libs/UnrealSettings/Like.lua), one addon a login, until the player says it is
-- done: WarfrontDB.likeDismissed = true then. WarfrontDB.likeTurn, likeAt: its last turn.
local function DB()
  local storage = WF.Storage
  if not storage or type(storage.GetDB) ~= "function" or storage.readOnly then return nil end
  local db = storage:GetDB()
  return type(db) == "table" and db or nil
end

local shared = UnrealSettings
if type(shared) ~= "table" or type(shared.WatchLike) ~= "function" then return end
shared.WatchLike("warfront", {
  url = "https://emberveil.org/wiki/addons/unreal-warfront",
  language = function() return WF.Locale and WF.Locale:Get() end,
  -- A new player gets the welcome window at that login, and has seen nothing yet.
  dismissed = function()
    local db = DB()
    return not db or db.likeDismissed == true or WF.Storage.newProfile == true
  end,
  dismiss = function()
    local db = DB()
    if db then db.likeDismissed = true end
  end,
  turn = function()
    local db = DB()
    if db then return db.likeTurn, db.likeAt end
  end,
  remember = function(turn, at)
    local db = DB()
    if db then db.likeTurn, db.likeAt = turn, at end
  end,
  busy = function()
    local update = WF.CompanionUpdate and WF.CompanionUpdate.frame
    local shown = update and update:IsShown()
    return shown and shown ~= 0 and true or false
  end,
})
