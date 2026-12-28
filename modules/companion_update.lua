local WF = Warfront

-- The Android app is outdated: a window at login, once a day at most, and a word
-- in the Territory tab until it is updated. Android never updates it alone and most
-- players never open it. The Windows companion updates itself: nothing here.
--
-- The app writes a second global in its live copy only (LIVE_ADDON of
-- modules/web_sync.lua): WarfrontApp = { version = "0.4.0", update = "0.5.0" or nil }.
-- An app older than 0.4.0 writes none. It counts only with a copy the app has just
-- written for this login: an older copy says nothing of the app installed now.
--
-- WarfrontDB.companionUpdate = { due = true, version = "0.5.0" or nil, askedAt }.
-- WF.appNotice (core/init.lua) tells the app that this window exists; Unreal Homefront
-- shows its own only without WF.CompanionUpdate.
local Update = { WIDTH = 380, WIDTH_MOBILE = 460, STEP = 2, DAY = 86400 }
WF.CompanionUpdate = Update

local TEXT = {
  title = "Unreal Companion update",
  named = "Unreal Companion %s is available.",
  unnamed = "A new version of Unreal Companion is available.",
  how = "Tap Update to download it, then open the downloaded file and confirm the installation.",
}
Update.TEXT = TEXT

local function GetGlobal(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  return _G and _G[name] or nil
end

local function DB()
  local storage = WF.Storage
  if not storage or not storage.GetDB or storage.readOnly then return nil end
  local db = storage:GetDB()
  return type(db) == "table" and db or nil
end

local function Epoch() return WF.Epoch and WF.Epoch() or 0 end

local function Newer(update, version)
  local order = WF.Version and WF.Version.Compare(update, version or "0.0.0")
  return order ~= nil and order > 0
end

-- True while the app of this device is outdated, then the version to install when known.
function Update:Due()
  local db, web = DB(), WF.WebSync
  local saved = db and db.companionUpdate
  if type(saved) ~= "table" or saved.due ~= true then return false end
  if not web or not web.NativeReady or not web:NativeReady(db.webSync) then return false end
  return true, WF.Version and WF.Version.Compare(saved.version, saved.version) and saved.version or nil
end

-- From modules/web_sync.lua, once the app has answered this login.
function Update:Heard()
  local db = DB()
  if not db then return end
  local saved = type(db.companionUpdate) == "table" and db.companionUpdate or {}
  local app = GetGlobal("WarfrontApp")
  local update = type(app) == "table" and app.update or nil
  saved.due = (type(app) ~= "table" or Newer(update, app.version)) and true or nil
  saved.version = saved.due and update or nil
  db.companionUpdate = saved
  if WF.Record then
    WF.Record("COMPANION_UPDATE", { app = type(app) == "table" and tostring(app.version) or "none",
      update = tostring(update or "none"), due = saved.due == true })
  end
  if saved.due then self:Ask() end
end

local function Shown(frame)
  local shown = type(frame) == "table" and frame.IsShown and frame:IsShown()
  return shown and shown ~= 0 and true or false
end

-- No moment for a window: a fight, a capture, or another window of ours.
local function Busy()
  if not Shown(GetGlobal("UIParent")) then return true end
  local ok, combat = pcall(GetGlobal("UnitAffectingCombat"), "player")
  if ok and combat and combat ~= 0 then return true end
  if WF.Capture and WF.Capture.here then return true end
  local shared = GetGlobal("UnrealSettings")
  if type(shared) == "table" and shared.LikesShown and shared.LikesShown() then return true end
  return Shown(GetGlobal("UnrealSettingsUpdate")) or Shown(WF.Welcome and WF.Welcome.frame)
end

-- Opens the window at the first calm moment, unless it was shown less than a day ago.
function Update:Ask()
  local timer = GetGlobal("C_Timer")
  if self.asking or type(timer) ~= "table" or type(timer.NewTicker) ~= "function" then return end
  local saved, now = DB().companionUpdate, Epoch()
  local last = tonumber(saved.askedAt)
  if last and now >= last and now - last < self.DAY then return end
  self.asking = true
  timer.NewTicker(self.STEP, function(ticker)
    if Busy() then return end
    ticker:Cancel()
    self.asking = nil
    if not self:Due() then return end
    local ok, err = pcall(self.Show, self)
    if not ok and WF.RecordError then WF.RecordError("CompanionUpdate:Show", err) end
    -- Also when it could not be built: never again at each login.
    saved.askedAt = Epoch()
  end)
end

function Update:Build()
  if self.frame then return self.frame end
  local skin, parent = WF.Skin, GetGlobal("UIParent")
  local mobile = WF.Compat.IsMobile()
  local width, high = mobile and self.WIDTH_MOBILE or self.WIDTH, mobile and 36 or 24
  local frame = skin:Panel(parent, TEXT.title, width, 160)
  frame:SetFrameStrata(mobile and "DIALOG" or "TOOLTIP")
  frame:SetPoint("CENTER", parent, "CENTER", 0, 60)
  frame:EnableMouse(true)
  frame:Hide()
  frame.what = skin:Text(frame, "GameFontHighlight", "LEFT")
  frame.how = skin:Text(frame, "GameFontHighlightSmall", "LEFT")
  local wide = math.floor((width - 40) / 2)
  frame.get = skin:Button(frame, "red", wide, high, function() Update:Get() end)
  frame.get:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 12)
  frame.later = skin:Button(frame, "dark", wide, high, function() Update:Hide() end)
  frame.later:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 12)
  frame.width, frame.high = width, high
  self.frame = frame
  return frame
end

function Update:Show()
  local frame, skin = self:Build(), WF.Skin
  local _, version = self:Due()
  local top, inner = -(skin.HEADER + 14), frame.width - 32
  local what = version and string.format(WF.L(TEXT.named), version) or WF.L(TEXT.unnamed)
  frame.title:SetText(WF.L(TEXT.title))
  frame.what:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, top)
  top = top - WF.Text.SetWrapped(frame.what, what, inner) - 8
  frame.how:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, top)
  top = top - WF.Text.SetWrapped(frame.how, WF.L(TEXT.how), inner) - 16
  skin:SetButton(frame.get, "Update")
  skin:SetButton(frame.later, "Later")
  frame:SetHeight(-top + frame.high + 12)
  frame:Show()
end

function Update:Hide()
  if self.frame then self.frame:Hide() end
end

-- Downloads the installer in the device's browser.
function Update:Get()
  self:Hide()
  WF.CompanionDownload.Open()
end
