local WF = Warfront
local Map = WF.Map

-- "Warfront" button in the world map's header, beside Zoom Out (or beside the
-- Filters button of unrealQuest): opens three checkboxes for what Warfront
-- draws on the maps. With unrealQuest's Filters menu or unrealMap's mobile
-- layers menu there is no button: the same three are switches in that menu,
-- under Warfront's name. The choices are saved (Map:SetHidden and its
-- siblings).
local Filter = {}
WF.MapFilter = Filter

local BUTTON_GAP = 8
local ROW_HEIGHT, PAD, BOX_SIZE, TEXT_LEFT = 22, 10, 22, 36

local ROWS = {
  {
    text = "Points of interest",
    tooltip = "Show Outposts, Settlements, War Camps and resources on the map and minimap.",
    get = "Hidden", set = "SetHidden",
  },
  {
    text = "Scouts and armies",
    tooltip = "Show scouts and armies on their way, with their path.",
    get = "UnitsHidden", set = "SetUnitsHidden",
  },
  {
    text = "Campaign routes",
    tooltip = "Show the front line and captured zones on continent maps.",
    get = "RoutesHidden", set = "SetRoutesHidden",
  },
}
Filter.ROWS = ROWS

local function Global(name)
  return WF.Compat.Global(name)
end

local function Toggle(row)
  local ok, err = pcall(Map[row.set], Map, not Map[row.get](Map))
  if not ok and WF.RecordError then WF.RecordError("map filter", err) end
  Filter:Update()
end

-- The checkboxes follow the saved choices.
function Filter:Update()
  if not self.panel then return end
  for index = 1, #ROWS do
    self.boxes[index]:SetChecked(not Map[ROWS[index].get](Map) and 1 or nil)
  end
end

local function NewRow(panel, index, row)
  local create = Global("CreateFrame")
  local line = create("Button", nil, panel)
  line:SetHeight(ROW_HEIGHT)
  line:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(WF.Skin.HEADER + 8 + (index - 1) * ROW_HEIGHT))
  line:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
  line:RegisterForClicks("LeftButtonUp")
  local box = create("CheckButton", nil, line, "UICheckButtonTemplate")
  box:SetWidth(BOX_SIZE)
  box:SetHeight(BOX_SIZE)
  box:SetPoint("LEFT", line, "LEFT", 0, 0)
  local label = WF.Skin:Text(line, "GameFontHighlightSmall")
  label:SetPoint("LEFT", line, "LEFT", TEXT_LEFT - PAD, 0)
  label:SetText(WF.L(row.text))
  local function Enter()
    local tooltip = WF.MapTooltip
    if not tooltip then return end
    tooltip:SetOwner()
    tooltip:AddLine(row.text, 1, 1, 1)
    tooltip:AddLine(row.tooltip, 1, 0.82, 0, true)
    tooltip:Show()
  end
  local function Leave()
    if WF.MapTooltip then WF.MapTooltip:Hide() end
  end
  line:SetScript("OnClick", function() Toggle(row) end)
  box:SetScript("OnClick", function() Toggle(row) end)
  line:SetScript("OnEnter", Enter)
  line:SetScript("OnLeave", Leave)
  box:SetScript("OnEnter", Enter)
  box:SetScript("OnLeave", Leave)
  return box
end

local function LayerSpec(row)
  return {
    label = function() return WF.L(row.text) end,
    category = "Warfront",
    categoryIcon = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\WarfrontMinimapIcon",
    get = function() return not Map[row.get](Map) end,
    set = function(shown)
      if (not Map[row.get](Map)) ~= (shown and true or false) then Toggle(row) end
    end,
  }
end

-- The mobile map's header is full (coordinates, close) and covers a panel of
-- ours, and unrealQuest's Filters menu already stands in the desktop header:
-- the choices join the menu there, once, and the button stays away.
function Filter:JoinLayers()
  if not self.layered then
    local add = WF.Compat.MobileMapAddLayer() or WF.Compat.QuestFilterAddLayer()
    if not add then return false end
    self.layered = true
    for index = 1, #ROWS do
      local ok, err = pcall(add, LayerSpec(ROWS[index]))
      if not ok and WF.RecordError then WF.RecordError("map filter", err) end
    end
  end
  self.button:Hide()
  self:Close()
  return true
end

function Filter:BuildPanel()
  local width = 0
  for index = 1, #ROWS do
    width = math.max(width, WF.Text.Width("GameFontHighlightSmall", WF.L(ROWS[index].text)))
  end
  local map = Global("WorldMapFrame")
  width = math.max(150, math.ceil(width) + TEXT_LEFT + PAD)
  local height = WF.Skin.HEADER + 16 + #ROWS * ROW_HEIGHT
  -- A dark fill under the panel's art, which lets the map through.
  local back = Global("CreateFrame")("Frame", "WarfrontMapFilterPanel", map)
  back:SetWidth(width)
  back:SetHeight(height)
  back:EnableMouse(true)
  local fill = back:CreateTexture(nil, "BACKGROUND")
  fill:SetTexture("Interface\\Buttons\\WHITE8X8")
  fill:SetVertexColor(0.03, 0.04, 0.05, 0.94)
  fill:SetPoint("TOPLEFT", back, "TOPLEFT", 2, -2)
  fill:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -2, 2)
  local panel = WF.Skin:Panel(back, "Warfront", width, height)
  panel:SetPoint("TOPLEFT", back, "TOPLEFT", 0, 0)
  self.panel, self.boxes = back, {}
  back:SetPoint("TOPLEFT", self.button, "BOTTOMLEFT", 0, -4)
  back:SetFrameLevel((self.button:GetFrameLevel() or 0) + 140)
  for index = 1, #ROWS do self.boxes[index] = NewRow(panel, index, ROWS[index]) end
end

function Filter:Build()
  if self.button or self.failed then return end
  self.failed = true
  local map, zoomOut = Global("WorldMapFrame"), Global("WorldMapZoomOutButton")
  if not map or not zoomOut or not WF.Skin then return end
  local button = Global("CreateFrame")("Button", "WarfrontMapFilterButton", map, "UIPanelButtonTemplate")
  button:SetWidth(math.max(90, math.ceil(WF.Text.Width("GameFontNormal", "Warfront")) + 28))
  button:SetHeight(zoomOut:GetHeight() or 22)
  button:SetText("Warfront")
  button:RegisterForClicks("LeftButtonUp")
  button:SetScript("OnClick", function()
    if not Filter.panel then Filter:BuildPanel() else
      if Filter.panel:IsShown() then Filter.panel:Hide() return end
      Filter.panel:Show()
    end
    Filter:Update()
  end)
  self.button = button
  self.failed = nil
end

-- Every map refresh: the place beside the header's buttons, shown with them
-- (unrealMap hides the header on dungeon maps).
function Filter:Sync()
  self:Build()
  local button, zoomOut = self.button, Global("WorldMapZoomOutButton")
  if not button or self:JoinLayers() then return end
  local other = Global("UnrealQuestWorldMapFilterButton")
  local anchor = other and other:IsShown() and other or zoomOut
  local name = anchor:GetName()
  if self.anchor ~= name then
    self.anchor = name
    button:ClearAllPoints()
    button:SetPoint("LEFT", anchor, "RIGHT", BUTTON_GAP, 0)
  end
  if zoomOut:IsShown() then
    button:Show()
  else
    button:Hide()
    self:Close()
  end
end

-- The map closed: the panel does not come back with it.
function Filter:Close()
  if self.panel then self.panel:Hide() end
end
