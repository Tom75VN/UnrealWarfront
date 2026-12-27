Warfront = Warfront or {}

local WF = Warfront
local mathMin = math.min

-- The pieces of the gauges, the same as Unreal Homefront's: a recessed track and a fill, each
-- drawn in three parts so that its round ends keep their shape at any width. One sheet for
-- the map, the capture panel and the window. Only local drawing.
local Gauge = {}
WF.Gauge = Gauge

local SHEET = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\WFGauges"
local WIDTH, HEIGHT = 256, 128
-- Left, top, width, height, width of an end (tools/build_gauges.py).
local PIECES = {
  track = { 2, 2, 92, 48, 12 },
  gold = { 2, 54, 48, 32, 9 }, wood = { 54, 54, 48, 32, 9 },
  red = { 2, 90, 48, 32, 9 }, blue = { 54, 90, 48, 32, 9 },
  grey = { 130, 2, 48, 32, 9 }, green = { 182, 2, 48, 32, 9 },
  -- For a gauge 10 units high or less.
  ["small.track"] = { 106, 54, 20, 16, 4 },
  ["small.gold"] = { 100, 2, 24, 11, 3 }, ["small.wood"] = { 100, 17, 24, 11, 3 }, ["small.red"] = { 100, 32, 24, 11, 3 },
  ["small.blue"] = { 130, 38, 24, 11, 3 }, ["small.green"] = { 158, 38, 24, 11, 3 },
}
-- Where the fill starts inside the track, and how high it is, as shares of the track's height.
Gauge.EDGE, Gauge.INSET, Gauge.FILL = 1 / 9, 1 / 6, 2 / 3

-- A strip answers IsShown, Show and Hide as a texture does; its area places it.
local Strip = {}
Strip.__index = Strip

function Strip:IsShown() return self.shown end

function Strip:Show()
  self.shown = true
  self.area:Show()
  for index = 1, 3 do self[index]:Show() end
end

function Strip:Hide()
  self.shown = false
  self.area:Hide()
  for index = 1, 3 do self[index]:Hide() end
end

function Strip:Face(name)
  if self.name == name then return end
  self.name = name
  local piece = PIECES[name]
  local left, right, cap = piece[1], piece[1] + piece[3], piece[5]
  local top, bottom = piece[2] / HEIGHT, (piece[2] + piece[4]) / HEIGHT
  self[1]:SetTexCoord(left / WIDTH, (left + cap) / WIDTH, top, bottom)
  self[2]:SetTexCoord((left + cap) / WIDTH, (right - cap) / WIDTH, top, bottom)
  self[3]:SetTexCoord((right - cap) / WIDTH, right / WIDTH, top, bottom)
end

function Strip:Size(width, height)
  local piece = PIECES[self.name]
  -- At a tiny width the ends are shortened, so that the middle keeps one.
  local cap = mathMin(piece[5] * height / piece[4], width / 3)
  if self.width ~= width then
    self.width = width
    self.area:SetWidth(width)
  end
  if self.height ~= height then
    self.height = height
    self.area:SetHeight(height)
  end
  if self.cap ~= cap then
    self.cap = cap
    self[1]:SetWidth(cap)
    self[3]:SetWidth(cap)
    -- On the area, not on the ends: a shorter anchor chain (Skin:SetSlice3).
    self[2]:ClearAllPoints()
    self[2]:SetPoint("TOPLEFT", self.area, "TOPLEFT", cap, 0)
    self[2]:SetPoint("BOTTOMRIGHT", self.area, "BOTTOMRIGHT", -cap, 0)
  end
end

-- Place and size it before it is seen. shade: 1 when nil, darker under a white text; alpha: 1 when nil.
function Gauge.New(owner, name, layer, shade, alpha)
  local strip = setmetatable({ shown = true, area = owner:CreateTexture(nil, layer) }, Strip)
  local area = strip.area   -- no picture: the place of the three parts
  for index = 1, 3 do
    local part = owner:CreateTexture(nil, layer)
    part:SetTexture(SHEET)
    if shade or alpha then part:SetVertexColor(shade or 1, shade or 1, shade or 1, alpha or 1) end
    strip[index] = part
  end
  strip[1]:SetPoint("TOPLEFT", area, "TOPLEFT", 0, 0)
  strip[1]:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", 0, 0)
  strip[3]:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, 0)
  strip[3]:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 0)
  strip:Face(name)
  return strip
end
