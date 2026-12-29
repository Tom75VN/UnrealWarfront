Warfront = Warfront or {}

local WF = Warfront
local Hud = {}

WF.HudButton = Hud

-- Mobile client: the Warfront button on the HUD, a round button the size of the
-- Quick Menu icon (not the larger tap frame) and independent of unrealUI: nothing
-- here needs it. It
-- replaces the minimap button there (Preferences "hudButton"). It carries the
-- Warfront emblem alone: no client art. A tap opens or closes the window;
-- holding it still starts a move, the finger drags it, a tap anywhere else ends
-- the move, as unrealUI's HUD buttons (its mobile/quickmove.lua). A moving touch
-- sends no mouse event to any frame, so the move is read from the cursor
-- (compat record for GetCursorPosition), relative to where the finger first
-- is: a touch that lands elsewhere moves nothing. The button never leaves the
-- screen. Its place is saved as shares of the screen in
-- WarfrontDB.settings.hudButtonPos. Without a saved place it sits below the
-- Quick Menu button when the client shows one, else near the top right corner
-- (FALLBACK_*: not measured, the player moves it).
-- With unrealUI the button is also an anchor of its Edit Mode. The anchor then
-- carries the place (unrealUI moves, sizes and resets it) and the button sits
-- on it; the shares above follow, so the spot stays without unrealUI.
local NAME = "WarfrontHudButton"
local ICON_TEXTURE = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\WarfrontMinimapIcon"
local QUICK_MENU = "QuickActionsButton"
-- Quick Menu icon width, not QuickActionsButton (68); both from compat mobilehud.
local DEFAULT_SIZE = 57
local ICON_SHARE = 57 / 68
local FALLBACK_X, FALLBACK_Y = -60, -250
local HOLD = 0.5 -- seconds held still that start a move
local SLOP = 12 -- finger travel that cancels a hold, UIParent units
local GRACE = 0.35 -- a click this soon after a move starts or moves is not a tap
local TOUCH_GAP = 0.2 -- a cursor move after this pause is a new touch
local MAX_JUMP = 120 -- and so is a longer jump, UIParent units
local POLL = 0.25
local MOVER_ID = "warfront.hudbutton" -- unrealUI's saved key: never rename

local function GetGlobal(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  if _G then return _G[name] end
  return nil
end

local function Settings()
  local storage = WF.Storage
  if storage and storage.readOnly then return nil end
  local db = storage and type(storage.GetDB) == "function" and storage:GetDB()
  if type(db) == "table" and type(db.settings) == "table" then return db.settings end
  -- SavedVariables are loaded before files run; Storage:Initialize may be later.
  if type(WarfrontDB) == "table" and type(WarfrontDB.settings) == "table" then return WarfrontDB.settings end
  return nil
end

-- True on the Android client, the only place the button exists.
function Hud:Supported()
  local compat = WF.Compat
  return compat and compat.IsMobile and compat.IsMobile() or false
end

function Hud:Enabled()
  return self:Supported() and (not WF.Preferences or WF.Preferences:Get("hudButton"))
end

local function ScaleOf(frame)
  local scale = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
  if type(scale) ~= "number" or scale <= 0 then return 1 end
  return scale
end

-- Screen size in UIParent units, from its edges: with UI scaling on, UIParent's
-- GetWidth/GetHeight are smaller than its span
-- (compat frames.ui_scale_frame_anchor_space_ratio).
local function Screen()
  local parent = GetGlobal("UIParent")
  if not parent then return nil end
  local left, right = tonumber(parent:GetLeft()), tonumber(parent:GetRight())
  local bottom, top = tonumber(parent:GetBottom()), tonumber(parent:GetTop())
  local w = left and right and right - left
  local h = bottom and top and top - bottom
  if not w or w <= 0 then w = (tonumber(parent:GetWidth()) or 0) / ScaleOf(parent) end
  if not h or h <= 0 then h = (tonumber(parent:GetHeight()) or 0) / ScaleOf(parent) end
  if w <= 0 or h <= 0 then return nil end
  return w, h
end

-- The cursor in UIParent units, from the screen's bottom-left corner.
local function Cursor()
  local cursor, parent = GetGlobal("GetCursorPosition"), GetGlobal("UIParent")
  if type(cursor) ~= "function" or not parent then return nil end
  local x, y = cursor()
  if type(x) ~= "number" or type(y) ~= "number" then return nil end
  local scale = ScaleOf(parent)
  return x / scale, y / scale
end

local function Now()
  local time = GetGlobal("GetTime")
  return type(time) == "function" and time() or 0
end

local function Clamp(value, low, high)
  if high < low then return (low + high) / 2 end
  if value < low then return low end
  if value > high then return high end
  return value
end

-- The Quick Menu button as numbers read now (never kept): centre in UIParent
-- units and side; nil when the client shows none.
local function QuickMenu()
  local button, parent = GetGlobal(QUICK_MENU), GetGlobal("UIParent")
  if not button or not parent or not button.IsVisible or not button:IsVisible() then return nil end
  local x, y = button:GetCenter()
  local width = button:GetWidth()
  if type(x) ~= "number" or type(y) ~= "number" or type(width) ~= "number" or width <= 0 then return nil end
  local ratio = ScaleOf(button) / ScaleOf(parent)
  return x * ratio, y * ratio, width * ratio
end

-- unrealUI's "Lock HUD buttons" holds the move back too, when it is there.
local function Locked()
  local host = GetGlobal("UnrealUI")
  if type(host) ~= "table" or type(host.IsMobileHudLocked) ~= "function" then return false end
  local ok, locked = pcall(host.IsMobileHudLocked)
  return ok and locked and true or false
end

function Hud:Size()
  if self.anchor then return self.base * (self.factor or 1) end
  local _, _, side = QuickMenu()
  if side then return side * ICON_SHARE end
  return DEFAULT_SIZE
end

function Hud:Layout(size)
  if self.size == size then return end
  self.size = size
  self.frame:SetWidth(size)
  self.frame:SetHeight(size)
  self.icon:SetWidth(size)
  self.icon:SetHeight(size)
end

-- A centre that keeps the whole button on the screen.
function Hud:Keep(x, y, w, h)
  local half = (self.size or DEFAULT_SIZE) / 2
  return Clamp(x, half, w - half), Clamp(y, half, h - half)
end

-- Centre at (x, y) UIParent units from the bottom-left corner of the screen.
function Hud:SetCentre(x, y)
  local parent = GetGlobal("UIParent")
  if not self.frame or not parent then return end
  local target = self.anchor or self.frame
  local ratio = self.anchor and ScaleOf(target) / ScaleOf(parent) or 1
  target:ClearAllPoints()
  target:SetPoint("CENTER", parent, "BOTTOMLEFT", x / ratio, y / ratio)
end

function Hud:SavedPosition()
  local settings = Settings()
  if not settings then return nil end
  local x, y = tonumber(settings.hudButtonX), tonumber(settings.hudButtonY)
  if (not x or not y) and type(settings.hudButtonPos) == "table" then
    x, y = tonumber(settings.hudButtonPos.x), tonumber(settings.hudButtonPos.y)
  end
  if not x or not y or x ~= x or y ~= y then return nil end
  return Clamp(x, 0, 1), Clamp(y, 0, 1)
end

function Hud:SavePosition(sx, sy)
  local settings = Settings()
  if not settings then return end
  -- Scalars, like minimapAngle: nested tables have been lost across /reload.
  sx = math.floor(sx * 10000 + 0.5) / 10000
  sy = math.floor(sy * 10000 + 0.5) / 10000
  settings.hudButtonX, settings.hudButtonY = sx, sy
  settings.hudButtonPos = { x = sx, y = sy }
end

-- Below the Quick Menu button, else the top right corner.
local function DefaultSpot(w, h)
  local x, y, side = QuickMenu()
  if not x then return w + FALLBACK_X, h + FALLBACK_Y end
  y = y - side * 1.2
  if y - side / 2 < 0 then y = y + side * 2.4 end
  return x, y
end

-- Where the player put it, else the default spot; always inside the screen.
-- With an anchor, on it.
function Hud:Place(w, h)
  if not w then w, h = Screen() end
  if not self.frame or not w then return end
  if self.anchor then
    self.frame:ClearAllPoints()
    self.frame:SetPoint("CENTER", self.anchor, "CENTER", 0, 0)
    self.fromSave = true
    self.screenW, self.screenH = w, h
    return
  end
  local sx, sy = self:SavedPosition()
  local x, y
  if sx ~= nil and sy ~= nil then
    x, y = sx * w, sy * h
    self.fromSave = true
  else
    x, y = DefaultSpot(w, h)
    self.fromSave = false
  end
  self:SetCentre(self:Keep(x, y, w, h))
  self.screenW, self.screenH = w, h
end

-- unrealUI's Edit Mode -------------------------------------------------------

local function Host()
  local host = GetGlobal("UnrealUI")
  if type(host) ~= "table" or type(host.db) ~= "table" then return nil end
  if type(host.RegisterMover) ~= "function" or type(host.GetPosition) ~= "function"
    or type(host.SavePosition) ~= "function" or type(host.IsUnlocked) ~= "function" then return nil end
  return host
end

-- For the capture panel (modules/hud_place.lua).
Hud.Tools = { Global = GetGlobal, Settings = Settings, Screen = Screen, Cursor = Cursor, Clamp = Clamp, Host = Host }

function Hud:Editing()
  return self.host and self.host.IsUnlocked() and true or false
end

-- Once, when unrealUI's profile is loaded. A spot saved before the anchor
-- existed becomes its first place.
function Hud:Register(w, h)
  if self.anchor or self.hostFailed then return end
  local host = Host()
  local create, parent = GetGlobal("CreateFrame"), GetGlobal("UIParent")
  if not host or type(create) ~= "function" or not parent then return end
  local base = math.floor(self:Size() + 0.5)
  local x, y = DefaultSpot(w, h)
  x, y = self:Keep(x, y, w, h)
  local default = { point = "CENTER", relativePoint = "BOTTOMLEFT",
    x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  local sx, sy = self:SavedPosition()
  if sx and not host.GetPosition(MOVER_ID) then
    host.SavePosition(MOVER_ID, "CENTER", "BOTTOMLEFT", sx * w, sy * h)
  end
  local anchor = create("Frame", NAME .. "Anchor", parent)
  anchor:SetWidth(base)
  anchor:SetHeight(base)
  anchor:SetPoint(default.point, parent, default.relativePoint, default.x, default.y)
  self.anchor, self.base, self.host = anchor, base, host
  local ok, entry = pcall(host.RegisterMover, MOVER_ID, anchor, {
    label = "Warfront",
    default = default,
    visible = function() return Hud:Enabled() end,
    inputStrata = "HIGH",
    scalable = true,
    sizeBase = base,
    onScale = function(factor)
      Hud.factor = factor
      if Hud.frame then Hud:Layout(Hud:Size()) end
    end,
    resettable = true,
    resetScale = true,
    alignGroup = "mobilehud",
  })
  if not ok or not entry then
    self.anchor, self.host, self.factor, self.hostFailed = nil, nil, nil, true
    return
  end
  self.screenW = nil -- placed again, on the anchor
end

-- Keeps the saved shares on the anchor after unrealUI moved or reset it.
function Hud:Follow(w, h)
  local x, y = self.anchor:GetCenter()
  if type(x) ~= "number" or type(y) ~= "number" then return end
  local ratio = ScaleOf(self.anchor) / ScaleOf(GetGlobal("UIParent"))
  x, y = x * ratio, y * ratio
  if self.seenX and (math.abs(x - self.seenX) > 0.5 or math.abs(y - self.seenY) > 0.5) then
    self:SavePosition(x / w, y / h)
  end
  self.seenX, self.seenY = x, y
end

-- A hold move: saved here, and in the anchor's store when there is one.
function Hud:Moved(x, y, w, h)
  self:SavePosition(x / w, y / h)
  if not self.anchor then return end
  local ratio = ScaleOf(self.anchor) / ScaleOf(GetGlobal("UIParent"))
  self.host.SavePosition(MOVER_ID, "CENTER", "BOTTOMLEFT", x / ratio, y / ratio)
  self.seenX, self.seenY = x, y
end

-- Moving ---------------------------------------------------------------------

-- Runs while the button is pressed or moving (its OnUpdate is set only then).
local function Hold()
  local self = Hud
  local frame = self.frame
  if not frame then return end
  local x, y = Cursor()
  if not x then return end
  local now = Now()
  if self.moving then
    self.icon:SetAlpha(0.65 + 0.35 * math.sin(now * 6))
    if x ~= self.cursorX or y ~= self.cursorY then
      local dx, dy = x - self.cursorX, y - self.cursorY
      local fresh = now - self.cursorAt >= TOUCH_GAP or dx * dx + dy * dy > MAX_JUMP * MAX_JUMP
      self.cursorX, self.cursorY, self.cursorAt = x, y, now
      if fresh then
        -- A new touch (the tap that ends the move): the button stays.
        self.fromX, self.fromY, self.baseX, self.baseY = x, y, self.x, self.y
      else
        local w, h = Screen()
        if w then
          self.x, self.y = self:Keep(self.baseX + x - self.fromX, self.baseY + y - self.fromY, w, h)
          self.movedAt, self.held = now, false
          self:SetCentre(self.x, self.y)
          -- savedvariables.reload_skips_player_logout_writes
          self:Moved(self.x, self.y, w, h)
        end
      end
    end
    return
  end
  if not self.pressed then return end
  local dx, dy = x - self.startX, y - self.startY
  if dx * dx + dy * dy > SLOP * SLOP then
    self.pressed = false
    frame:SetScript("OnUpdate", nil)
  elseif now - self.pressAt >= HOLD then
    self.pressed = false
    self:BeginMove(x, y, now)
  end
end

function Hud:BeginMove(x, y, now)
  local cx, cy = self.frame:GetCenter()
  local w, h = Screen()
  if type(cx) ~= "number" or type(cy) ~= "number" or not w then return end
  -- GetCenter is in the button's own units (frames.ui_scale_frame_anchor_space_ratio).
  local ratio = ScaleOf(self.frame) / ScaleOf(GetGlobal("UIParent"))
  cx, cy = cx * ratio, cy * ratio
  local catcher = self.catcher
  if not catcher then
    local create, parent = GetGlobal("CreateFrame"), GetGlobal("UIParent")
    if type(create) ~= "function" or not parent then return end
    catcher = create("Button", NAME .. "Catcher", parent)
    catcher:SetFrameStrata("FULLSCREEN")
    catcher:SetAllPoints(parent)
    catcher:EnableMouse(true)
    catcher:SetScript("OnClick", function() Hud:Tap() end)
    self.catcher = catcher
  end
  self.moving, self.held = true, true
  self.x, self.y = self:Keep(cx, cy, w, h)
  self.cursorX, self.cursorY, self.cursorAt = x, y, now
  self.fromX, self.fromY, self.baseX, self.baseY = x, y, self.x, self.y
  self.startedAt, self.movedAt = now, nil
  catcher:Show()
end

-- A tap anywhere ends the move and keeps the place. The release of the hold
-- itself may reach here first: it ends nothing, nor does a click right after
-- the move began or moved.
function Hud:Tap()
  if not self.moving then return end
  if self.held then
    self.held = false
    return
  end
  local now = Now()
  if now - self.startedAt < GRACE then return end
  if self.movedAt and now - self.movedAt < GRACE then return end
  self:EndMove()
end

function Hud:EndMove()
  local w, h = Screen()
  if w and self.x then
    -- savedvariables.reload_skips_player_logout_writes
    self:Moved(self.x, self.y, w, h)
  end
  self.moving, self.pressed, self.held = false, false, false
  self.ignoreUntil = Now() + GRACE
  if self.frame then
    self.frame:SetScript("OnUpdate", nil)
    self.icon:SetAlpha(1)
  end
  if self.catcher then self.catcher:Hide() end
end

function Hud:OnMouseDown()
  if self.moving or Locked() then return end
  local x, y = Cursor()
  if not x then return end
  self.pressed, self.startX, self.startY, self.pressAt = true, x, y, Now()
  self.frame:SetScript("OnUpdate", Hold)
end

-- A held touch sends OnMouseDown and OnMouseUp together ~0.44 s in and no
-- OnClick (compat behavior, mobile), so the hold is read from the cursor, not
-- from the release; a click is a tap and cancels a hold that has not begun.
function Hud:OnClick()
  self.pressed = false
  if not self.moving then self.frame:SetScript("OnUpdate", nil) end
  if self.moving or Now() < (self.ignoreUntil or 0) then return end
  if WF.MainWindow and WF.MainWindow.Toggle then WF.MainWindow:Toggle() end
end

-- Building and visibility ----------------------------------------------------

function Hud:Build()
  if self.frame then return self.frame end
  local create, parent = GetGlobal("CreateFrame"), GetGlobal("UIParent")
  if type(create) ~= "function" or not parent then return nil end
  local ok, frame = pcall(create, "Button", NAME, parent)
  if not ok or not frame then return nil end
  self.frame = frame
  frame:SetFrameStrata("MEDIUM")
  frame:EnableMouse(true)
  frame:RegisterForClicks("LeftButtonUp")

  -- The emblem alone: no client border, ring or highlight.
  self.icon = frame:CreateTexture(nil, "ARTWORK")
  self.icon:SetTexture(ICON_TEXTURE)
  self.icon:SetPoint("CENTER", frame, "CENTER", 0, 0)

  frame:SetScript("OnMouseDown", function() Hud:OnMouseDown() end)
  frame:SetScript("OnClick", function() Hud:OnClick() end)
  frame:Hide()
  return frame
end

-- Shown while the client shows its Quick Menu button (it hides the HUD for a
-- cinematic or the map), or always when the client has none, and in Edit Mode.
function Hud:Refresh()
  local frame = self.frame
  if not frame then return end
  if not self:Enabled() then
    if self.moving then self:EndMove() end
    if frame:IsShown() then frame:Hide() end
    return
  end
  -- In Edit Mode a tap selects the anchor, not the button.
  local editing = self:Editing()
  if editing ~= (self.editing or false) then
    self.editing = editing
    if editing and self.moving then self:EndMove() end
    self.pressed = false
    frame:EnableMouse(not editing)
  end
  local button = GetGlobal(QUICK_MENU)
  local visible = editing or not button or (button.IsVisible and button:IsVisible() and true or false)
  if not visible then
    if self.moving then self:EndMove() end
    if frame:IsShown() then frame:Hide() end
    return
  end
  local w, h = Screen()
  if not w then return end
  if not self.anchor then self:Register(w, h) end
  self:Layout(self:Size())
  -- SetPoint on a hidden frame does not always take on this client: show first,
  -- then place. After a reload the first Place used to run while hidden, so the
  -- saved spot never appeared.
  local shown = frame:IsShown()
  if not shown then frame:Show() end
  -- Place again once SavedVariables are ready: PLAYER_LOGIN can run first and
  -- pin the default spot while the saved numbers are still unread.
  local pending = self:SavedPosition() and not self.fromSave
  if not self.moving and (not shown or pending or w ~= self.screenW or h ~= self.screenH) then
    self:Place(w, h)
  end
  if self.anchor and not self.moving then self:Follow(w, h) end
end

function Hud:ApplyVisibility()
  if not self:Enabled() then
    self:Refresh()
    return
  end
  if not self.frame and not self:Build() then return end
  self:Refresh()
end

-- After PLAYER_LOGIN: the faction and the saved place are known. A slow poll
-- follows the Quick Menu button's visibility and keeps the button on the
-- screen; it is not started on desktop.
local function Start()
  if not Hud:Supported() then return end
  Hud:ApplyVisibility()
  local timer = WF.Compat and WF.Compat.api and WF.Compat.api.C_Timer
  if timer and timer.NewTicker and not Hud.ticker then
    Hud.ticker = timer.NewTicker(POLL, function() Hud:Refresh() end)
  end
end

if WF.RegisterEvent then
  WF.RegisterEvent("PLAYER_LOGIN", Start)
  WF.RegisterEvent("ADDON_LOADED", function(_, addonName)
    if string.lower(tostring(addonName or "")) == string.lower(WF.name or "") then Start() end
  end)
end
