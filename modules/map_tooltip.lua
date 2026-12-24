local WF = Warfront

-- Tooltip of the world map ----------------------------------------------------
-- The client hides GameTooltip with the interface while the full map is open,
-- and measures a line of its own tooltips only once, when its text is set. So
-- the map has its own: rows of plain labels on a panel above the map, laid out
-- with known widths and kept beside the cursor. Same calls as a GameTooltip for
-- what the map uses (modules/map_hover.lua), plus AddUnits for unit icons.
local Tooltip = { rows = {}, used = 0 }
WF.MapTooltip = Tooltip

local TITLE, BODY = "GameFontNormal", "GameFontHighlightSmall"
local PAD, MAX_TEXT, COLUMN_GAP, CURSOR = 10, 270, 16, 16
local ICON_SIZE, ICON_STEP = 20, 46

local function Global(name)
  return WF.Compat.Global(name)
end

function Tooltip:Build()
  if self.frame then return self.frame end
  local parent = Global("WorldMapFrame")
  if not parent or not WF.Skin then return nil end
  local frame = Global("CreateFrame")("Frame", "WarfrontMapTooltip", parent)
  frame:SetFrameStrata("TOOLTIP")
  frame:SetFrameLevel((parent:GetFrameLevel() or 0) + 200)
  frame:EnableMouse(false)
  local fill = frame:CreateTexture(nil, "BACKGROUND")
  fill:SetTexture("Interface\\Buttons\\WHITE8X8")
  fill:SetVertexColor(0.03, 0.04, 0.05, 0.94)
  fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
  fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
  WF.Skin:Slice9(frame, "panel", 0.25, "BORDER")
  frame:Hide()
  frame:SetScript("OnUpdate", function() Tooltip:Follow() end)
  self.frame = frame
  return frame
end

function Tooltip:ClearLines()
  self.used = 0
end

-- Starts a new tooltip.
function Tooltip:SetOwner()
  self:Build()
  self:ClearLines()
end

function Tooltip:NumLines()
  return self.used
end

local function Row(self)
  self.used = self.used + 1
  local row = self.rows[self.used]
  if not row then
    row = { icons = {} }
    self.rows[self.used] = row
  end
  row.left, row.right, row.units, row.gap = nil, nil, nil, nil
  return row
end

-- A line in the player's language; the first one is the title. `wrap` breaks it
-- at the tooltip's widest.
function Tooltip:AddLine(text, r, g, b, wrap)
  text = WF.L(tostring(text or ""))
  local template = self.used == 0 and TITLE or BODY
  local lines = wrap and WF.Text.Split(template, text, MAX_TEXT) or { text }
  for index = 1, #lines do
    local row = Row(self)
    row.template, row.left, row.r, row.g, row.b = template, lines[index], r or 1, g or 1, b or 1
  end
end

-- `name`: the right side is a player's name, shown as it is.
function Tooltip:AddDoubleLine(left, right, r, g, b, r2, g2, b2, name)
  local template = self.used == 0 and TITLE or BODY
  local row = Row(self)
  row.template, row.left, row.r, row.g, row.b = template, WF.L(tostring(left or "")), r or 1, g or 1, b or 1
  right = tostring(right or "")
  row.right, row.r2, row.g2, row.b2 = name and right or WF.L(right), r2 or 1, g2 or 1, b2 or 1
end

function Tooltip:AddGap(height)
  Row(self).gap = height or 5
end

-- units = { { key, count, faded } }, with the icons of `faction`.
function Tooltip:AddUnits(units, faction)
  if #units == 0 then return end
  local row = Row(self)
  row.units, row.faction = units, faction
end

local function Label(self, row, key)
  if not row[key] then row[key] = WF.Skin:Text(self.frame, BODY) end
  return row[key]
end

local function HideRow(row)
  if row.leftLabel then row.leftLabel:Hide() end
  if row.rightLabel then row.rightLabel:Hide() end
  for index = 1, #row.icons do
    row.icons[index].picture:Hide()
    row.icons[index].count:Hide()
  end
end

local function PlaceUnits(self, row, y)
  for index = 1, #row.units do
    local unit, slot = row.units[index], row.icons[index]
    if not slot then
      slot = { picture = self.frame:CreateTexture(nil, "ARTWORK"), count = WF.Skin:Text(self.frame, BODY) }
      slot.picture:SetWidth(ICON_SIZE)
      slot.picture:SetHeight(ICON_SIZE)
      row.icons[index] = slot
    end
    local x = PAD + (index - 1) * ICON_STEP
    WF.MainWindow.UnitIcon(slot.picture, unit.key, row.faction)
    slot.picture:SetAlpha(unit.faded and 0.4 or 1)
    slot.picture:ClearAllPoints()
    slot.picture:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, -y)
    slot.picture:Show()
    slot.count:ClearAllPoints()
    slot.count:SetPoint("LEFT", slot.picture, "RIGHT", 4, 0)
    slot.count:SetText(tostring(unit.count))
    slot.count:Show()
  end
end

function Tooltip:Show()
  local frame = self:Build()
  if not frame or self.used == 0 then return end
  local Text = WF.Text
  local width = 80
  for index = 1, self.used do
    local row = self.rows[index]
    if row.left then
      local room = Text.Width(row.template, row.left)
      if row.right then room = room + COLUMN_GAP + Text.Width(row.template, row.right) end
      if room > width then width = room end
    elseif row.units then
      local room = #row.units * ICON_STEP
      if room > width then width = room end
    end
  end
  local y = PAD
  for index = 1, #self.rows do
    local row = self.rows[index]
    HideRow(row)
    if index > self.used then
      row.left, row.right, row.units = nil, nil, nil
    elseif row.gap then
      y = y + row.gap
    elseif row.units then
      PlaceUnits(self, row, y + 1)
      y = y + ICON_SIZE + 4
    else
      local label = Label(self, row, "leftLabel")
      Text.SetTemplate(label, row.template)
      label:ClearAllPoints()
      label:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
      label:SetText(row.left)
      label:SetTextColor(row.r, row.g, row.b)
      label:Show()
      if row.right then
        label = Label(self, row, "rightLabel")
        Text.SetTemplate(label, row.template)
        label:ClearAllPoints()
        label:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -y)
        label:SetText(row.right)
        label:SetTextColor(row.r2, row.g2, row.b2)
        label:Show()
      end
      y = y + Text.LineHeight(row.template) + 2
    end
  end
  self.width, self.height = math.ceil(width) + 2 * PAD, math.ceil(y) + PAD - 2
  frame:SetWidth(self.width)
  frame:SetHeight(self.height)
  self.x, self.y = nil, nil
  self:Follow()
  frame:Show()
end

function Tooltip:Hide()
  if self.frame then self.frame:Hide() end
end

function Tooltip:IsShown()
  return self.frame and self.frame:IsShown() and true or false
end

-- Up and right of the cursor; on its other side at the screen's edges.
function Tooltip:Follow()
  local frame = self.frame
  local map, screen = Global("WorldMapFrame"), Global("WorldFrame")
  local x, y = Global("GetCursorPosition")()
  if not x or not y or (x == self.x and y == self.y) then return end
  self.x, self.y = x, y
  local scale = frame:GetEffectiveScale()
  local left, bottom = map:GetLeft(), map:GetBottom()
  if not scale or scale <= 0 or not left or not bottom then return end
  local screenScale = screen:GetEffectiveScale() or 1
  local width, height = (screen:GetWidth() or 0) * screenScale / scale, (screen:GetHeight() or 0) * screenScale / scale
  local mapScale = map:GetEffectiveScale() or scale
  x, y = x / scale, y / scale
  local atX, atY = x + CURSOR, y + CURSOR
  if width > 0 and atX + self.width > width then atX = math.max(0, x - CURSOR - self.width) end
  if height > 0 and atY + self.height > height then atY = math.max(0, y - CURSOR - self.height) end
  frame:ClearAllPoints()
  frame:SetPoint("BOTTOMLEFT", map, "BOTTOMLEFT", atX - left * mapScale / scale, atY - bottom * mapScale / scale)
end
