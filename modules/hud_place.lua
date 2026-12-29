Warfront = Warfront or {}

local WF = Warfront
local HUD = WF.CaptureHUD
local Tools = WF.HudButton and WF.HudButton.Tools

if not HUD or not Tools then return end

-- Where the capture panel stands. It hangs from an empty frame that is always
-- there, as large as the panel. With unrealUI that frame is an anchor of its
-- Edit Mode, which moves it, sizes it and keeps both. Without it the panel is
-- dragged with the mouse on desktop; on mobile it is held, then follows the
-- finger, once it is unlocked in the settings (Preferences "hudLocked", on by
-- default). That place is saved as shares of the screen, the middle and the top
-- of the panel, in WarfrontDB.settings.hudPanelX/Y (scalars, as hudButtonX/Y).
-- A moving touch sends no mouse event to any frame: it is read from the cursor
-- (compat mobile.touch_drag_no_mouse_events).
local NAME = "WarfrontCaptureHUDAnchor"
local MOVER_ID = "warfront.capturepanel" -- unrealUI's saved key: never rename
local HOLD = 0.5 -- seconds held still that start a move
local SLOP = 12 -- finger travel that cancels a hold, UIParent units
local TOUCH_GAP = 0.2 -- a cursor move after this pause is counted from there
local TOUCH_REST = 1.5 -- seconds without a move that end it
local MAX_JUMP = 120 -- a longer jump is another touch, UIParent units
local POLL = 0.5
local SETTLE = 10 -- polls that place it again: a place set at login may not hold

local MOBILE = WF.Compat and WF.Compat.IsMobile and WF.Compat.IsMobile() or false
local HEAD = MOBILE and 49 or 15 -- what the medallion adds above the panel

local place = { settle = SETTLE }
HUD.place = place

local function Now()
  local time = Tools.Global("GetTime")
  return type(time) == "function" and time() or 0
end

function HUD:Locked()
  return not WF.Preferences or WF.Preferences:Get("hudLocked") ~= false
end

-- The lock is a choice only where the panel can be held: mobile without unrealUI.
function HUD:Lockable()
  return MOBILE and type(Tools.Global("UnrealUI")) ~= "table"
end

function HUD:Movable()
  return not place.host and (not MOBILE or not self:Locked())
end

function HUD:Editing()
  if not place.host then return false end
  local ok, open = pcall(place.host.IsUnlocked)
  return ok and open and true or false
end

-- The frame the panel hangs from (HUD:Build), at `top` under the top of the
-- screen until it is moved.
function HUD:Anchor(width, height, top)
  if place.anchor then return place.anchor end
  local anchor = Tools.Global("CreateFrame")("Frame", NAME, UIParent)
  -- Under every window; set before the panel is built, which takes it.
  if anchor.SetFrameStrata then anchor:SetFrameStrata("LOW") end
  anchor:SetWidth(width)
  anchor:SetHeight(height)
  anchor:SetPoint("TOP", UIParent, "TOP", 0, -top)
  place.anchor, place.top = anchor, top
  return anchor
end

function HUD:SizeAnchor(width, height)
  place.anchor:SetWidth(width)
  place.anchor:SetHeight(height)
  self:PlaceAnchor()
end

local function Saved()
  local settings = Tools.Settings()
  local x, y = settings and tonumber(settings.hudPanelX), settings and tonumber(settings.hudPanelY)
  if not x or not y or x ~= x or y ~= y then return nil end
  return x, y
end

-- x: the middle, y: the top, UIParent units from the bottom-left corner. The
-- whole panel stays on the screen, its medallion too.
local function Inside(x, y, w, h)
  local half, tall = place.anchor:GetWidth() / 2, place.anchor:GetHeight()
  return Tools.Clamp(x, half, w - half), Tools.Clamp(y, tall, h - HEAD)
end

-- Without unrealUI, which places its anchors itself.
function HUD:PlaceAnchor(force)
  if place.host or place.dragging or place.move or not place.anchor then return end
  local w, h = Tools.Screen()
  if not w then return end
  local sx, sy = Saved()
  local x, y
  if sx then x, y = Inside(sx * w, sy * h, w, h) end
  if not force and place.x == x and place.y == y then return end
  place.x, place.y = x, y
  place.anchor:ClearAllPoints()
  if x then
    place.anchor:SetPoint("TOP", UIParent, "BOTTOMLEFT", x, y)
  else
    place.anchor:SetPoint("TOP", UIParent, "TOP", 0, -place.top)
  end
end

local function Save(x, y)
  local settings, w, h = Tools.Settings(), Tools.Screen()
  if not settings or not w then return end
  settings.hudPanelX = math.floor(x / w * 10000 + 0.5) / 10000
  settings.hudPanelY = math.floor(y / h * 10000 + 0.5) / 10000
end

-- unrealUI's Edit Mode, once its profile is loaded. A place chosen without it
-- is given to it, once.
local function Join()
  if place.host or place.refused or place.dragging or place.move then return end
  local host = Tools.Host()
  if not host then return end
  local sx, sy = Saved()
  local w, h = Tools.Screen()
  if sx and w and not host.GetPosition(MOVER_ID) then
    local x, y = Inside(sx * w, sy * h, w, h)
    host.SavePosition(MOVER_ID, "TOP", "BOTTOMLEFT", x, y)
  end
  local ok, entry = pcall(host.RegisterMover, MOVER_ID, place.anchor, {
    label = WF.L("Warfront: capture panel"),
    default = { point = "TOP", relativePoint = "TOP", x = 0, y = -place.top },
    -- The bar and the -/+ button sit above the anchor's own handle.
    inputStrata = "HIGH",
    scalable = true,
    resettable = true,
    resetScale = true,
  })
  if not ok or type(entry) ~= "table" then
    place.refused = true
    return HUD:PlaceAnchor(true)
  end
  place.host = host
  if sx then
    local settings = Tools.Settings()
    settings.hudPanelX, settings.hudPanelY = nil, nil
  end
end

-- Moving ----------------------------------------------------------------------

local function Glow(alpha)
  local glow = place.glow
  if alpha then
    glow:SetVertexColor(1, 0.82, 0, alpha)
    glow:Show()
  else
    glow:Hide()
  end
end

local function EndTouch()
  place.press, place.move = nil, nil
  place.anchor:SetScript("OnUpdate", nil)
  Glow(nil)
  HUD:PlaceAnchor(true)
end

-- Runs only while the panel is pressed or moving.
local function FollowTouch()
  local x, y = Tools.Cursor()
  if not x then return end
  local now, press, move = Now(), place.press, place.move
  if press then
    local dx, dy = x - press.x, y - press.y
    if dx * dx + dy * dy > SLOP * SLOP then return EndTouch() end
    if now - press.at < HOLD then return end
    local cx, cy = place.anchor:GetCenter()
    if type(cx) ~= "number" or type(cy) ~= "number" then return EndTouch() end
    place.press = nil
    place.move = { x = cx, y = cy + place.anchor:GetHeight() / 2, cursorX = x, cursorY = y, at = now }
    return Glow(0.3)
  end
  if not move then return EndTouch() end
  Glow(0.25 + 0.15 * math.sin(now * 6))
  local dx, dy, pause = x - move.cursorX, y - move.cursorY, now - move.at
  if dx == 0 and dy == 0 then
    if pause >= TOUCH_REST then EndTouch() end
    return
  end
  if dx * dx + dy * dy > MAX_JUMP * MAX_JUMP then return EndTouch() end
  move.cursorX, move.cursorY, move.at = x, y, now
  local w, h = Tools.Screen()
  if pause >= TOUCH_GAP or not w then return end
  move.x, move.y = move.x + dx, move.y + dy
  local px, py = Inside(move.x, move.y, w, h)
  place.anchor:ClearAllPoints()
  place.anchor:SetPoint("TOP", UIParent, "BOTTOMLEFT", px, py)
  Save(px, py)
end

local function Press()
  if place.move or not HUD:Movable() then return end
  local x, y = Tools.Cursor()
  if not x then return end
  place.press = { x = x, y = y, at = Now() }
  place.anchor:SetScript("OnUpdate", FollowTouch)
end

-- A click is a tap: it ends a move, and cancels a hold that has not begun.
local function Click()
  if place.press or place.move then EndTouch() end
end

local function Drag()
  if place.dragging or not HUD:Movable() then return end
  local anchor = place.anchor
  place.dragging = true
  anchor:SetMovable(true)
  -- A first start and stop give the frame a fresh anchor (Skin:DragHandle).
  anchor:StartMoving()
  anchor:StopMovingOrSizing()
  anchor:StartMoving()
end

local function Drop()
  if not place.dragging then return end
  place.dragging = nil
  place.anchor:StopMovingOrSizing()
  local x, y = place.anchor:GetCenter()
  if type(x) == "number" and type(y) == "number" then Save(x, y + place.anchor:GetHeight() / 2) end
  HUD:PlaceAnchor(true)
end

-- Lets a Button of the panel move it: only a Button is told of a drag
-- (compat frames.movable_drag_requires_button_handle).
function HUD:Grip(button)
  if MOBILE then
    button:SetScript("OnMouseDown", Press)
    button:SetScript("OnClick", Click)
  else
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", Drag)
    -- Any of them can be missed.
    button:SetScript("OnDragStop", Drop)
    button:SetScript("OnMouseUp", Drop)
  end
end

-- The whole panel, under its bar and its -/+ button.
function HUD:BuildGrip(frame)
  local grip = Tools.Global("CreateFrame")("Button", nil, frame)
  grip:SetAllPoints(frame)
  grip:SetFrameLevel((frame:GetFrameLevel() or 0) + 1)
  self:Grip(grip)
  grip:SetScript("OnHide", function()
    Drop()
    Click()
  end)
  local glow = grip:CreateTexture(nil, "OVERLAY")
  glow:SetTexture("Interface\\Buttons\\WHITE8X8")
  glow:SetAllPoints(grip)
  glow:Hide()
  place.grip, place.glow = grip, glow
  self:ApplyLock()
end

-- While it cannot be moved, a click goes through the panel to the game.
function HUD:ApplyLock()
  if not place.grip then return end
  local on = self:Movable()
  if place.mouse ~= on then
    place.mouse = on
    place.grip:EnableMouse(on)
  end
  if not on and (place.press or place.move) then EndTouch() end
end

-- After PLAYER_LOGIN: the saved place is known. unrealUI's profile and the size
-- of the screen can come later.
local function Tick()
  HUD:EnsureAnchor()
  Join()
  HUD:ApplyLock()
  local settling = place.settle > 0
  if settling then place.settle = place.settle - 1 end
  HUD:PlaceAnchor(settling)
end

local function Start()
  local timer = WF.Compat and WF.Compat.api and WF.Compat.api.C_Timer
  if place.ticker or not timer or not timer.NewTicker then return end
  place.ticker = timer.NewTicker(POLL, Tick)
end

if WF.RegisterEvent then
  WF.RegisterEvent("PLAYER_LOGIN", Start)
  WF.RegisterEvent("ADDON_LOADED", function(_, addonName)
    if string.lower(tostring(addonName or "")) == string.lower(WF.name or "") then Start() end
  end)
end
