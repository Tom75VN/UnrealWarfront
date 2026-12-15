Warfront = Warfront or {}

local WF = Warfront
local Window = WF.MainWindow
local K = Window.Kit

-- The Settings page of the main window: this client has no options menu an
-- addon could join. Opened by a right-click on the minimap button and by
-- /wf settings. Every choice applies at once and is saved.
local Panel = {}
WF.SettingsPanel = Panel

local function IsVisible(methodName)
  local map = WF.Map
  local method = map and map[methodName]
  if type(method) ~= "function" then return true end
  return not method(map)
end

local function SetVisible(methodName, visible)
  local map = WF.Map
  local method = map and map[methodName]
  if type(method) == "function" then method(map, visible ~= true) end
end

local function Language()
  local locale = WF.Locale
  return locale and locale.Get and locale:Get() or "enUS"
end

local function SetLanguage(language)
  local locale = WF.Locale
  if locale and locale.Set then locale:Set(language) end
end

local function ClientLanguage()
  local locale = WF.Locale
  return locale and locale.ClientDefault and locale:ClientDefault() or "enUS"
end

local function LanguageChoices()
  local locale = WF.Locale
  return locale and locale.Choices and locale:Choices() or {}
end

local function Preference(key, fallback)
  local preferences = WF.Preferences
  if preferences and preferences.Get then return preferences:Get(key) end
  return fallback
end

local function SetPreference(key, value)
  local preferences = WF.Preferences
  if preferences and preferences.Set then preferences:Set(key, value) end
end

local function Percent(value)
  return string.format("%d%%", math.floor((tonumber(value) or 0) * 100 + 0.5))
end

local function LabelChoices()
  return {
    { value = "always", label = WF.L("Always") },
    { value = "hover", label = WF.L("On hover") },
    { value = "hidden", label = WF.L("Hidden") },
  }
end

-- Every option is declared here; its section's panel lists it.
local ROWS = {
  {
    section = "general",
    kind = "dropdown",
    variable = "Warfront_Language",
    label = "Language",
    tooltip = "Choose the language used by Warfront. Reload the interface to update every open panel.",
    default = ClientLanguage,
    get = Language,
    set = SetLanguage,
    choices = LanguageChoices,
  },
  {
    section = "map", kind = "slider", variable = "Warfront_MapIconScale", label = "Map icon size",
    tooltip = "Adjust the size of Warfront points of interest on the world map.",
    default = 1, get = function() return Preference("mapIconScale", 1) end,
    set = function(value) SetPreference("mapIconScale", value) end,
    min = 0.50, max = 1.50, step = 0.10, format = Percent,
  },
  {
    section = "map", kind = "slider", variable = "Warfront_MapAreaOpacity", label = "Map area opacity",
    tooltip = "Adjust the coloured area shown around points of interest on the world map.",
    default = 1, get = function() return Preference("mapAreaOpacity", 1) end,
    set = function(value) SetPreference("mapAreaOpacity", value) end,
    min = 0, max = 1, step = 0.10, format = Percent,
  },
  {
    section = "map", kind = "slider", variable = "Warfront_MinimapIconScale", label = "Minimap icon size",
    tooltip = "Adjust the size of Warfront points of interest on the minimap.",
    default = 1, get = function() return Preference("minimapIconScale", 1) end,
    set = function(value) SetPreference("minimapIconScale", value) end,
    min = 0.50, max = 1.50, step = 0.10, format = Percent,
  },
  {
    section = "map", kind = "slider", variable = "Warfront_MinimapAreaOpacity", label = "Minimap area opacity",
    tooltip = "Adjust the coloured area shown around points of interest on the minimap.",
    default = 0.60, get = function() return Preference("minimapAreaOpacity", 0.60) end,
    set = function(value) SetPreference("minimapAreaOpacity", value) end,
    min = 0, max = 1, step = 0.10, format = Percent,
  },
  {
    section = "map", kind = "slider", variable = "Warfront_MapPathOpacity", label = "Scout and army path opacity",
    tooltip = "Adjust the opacity of scout and army paths on the map.",
    default = 0.40, get = function() return Preference("mapPathOpacity", 0.40) end,
    set = function(value) SetPreference("mapPathOpacity", value) end,
    min = 0, max = 1, step = 0.10, format = Percent,
  },
  {
    section = "map", kind = "dropdown", variable = "Warfront_MapLabels", label = "Map icon details",
    tooltip = "Choose when resource stocks are shown below map icons.",
    default = "always", get = function() return Preference("mapLabelMode", "always") end,
    set = function(value) SetPreference("mapLabelMode", value) end, choices = LabelChoices,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_Sounds", label = "Alert sounds",
    tooltip = "Play a sound for important Warfront alerts.",
    default = true, get = function() return Preference("soundEnabled", true) end,
    set = function(value) SetPreference("soundEnabled", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_CaptureAlerts", label = "All alerts",
    tooltip = "Show every Warfront alert banner and sound.",
    default = true, get = function() return Preference("captureAlerts", true) end,
    set = function(value) SetPreference("captureAlerts", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertCaptures", label = "Capture alerts",
    tooltip = "Show alerts when captures start, finish, or are lost.",
    default = true, get = function() return Preference("alertCaptures", true) end,
    set = function(value) SetPreference("alertCaptures", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertArmies", label = "Army alerts",
    tooltip = "Show alerts for enemy armies marching toward your faction.",
    default = true, get = function() return Preference("alertArmies", true) end,
    set = function(value) SetPreference("alertArmies", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertBattles", label = "Battle alerts",
    tooltip = "Show battle results and reinforcement availability.",
    default = true, get = function() return Preference("alertBattles", true) end,
    set = function(value) SetPreference("alertBattles", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertScouts", label = "Scout alerts",
    tooltip = "Show alerts when your scouts arrive and reveal a target.",
    default = true, get = function() return Preference("alertScouts", true) end,
    set = function(value) SetPreference("alertScouts", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertSieges", label = "Siege alerts",
    tooltip = "Show alerts when sieges start, near their end, or finish.",
    default = true, get = function() return Preference("alertSieges", true) end,
    set = function(value) SetPreference("alertSieges", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertCampaigns", label = "Campaign alerts",
    tooltip = "Show campaign victories, defeats, and new campaigns.",
    default = true, get = function() return Preference("alertCampaigns", true) end,
    set = function(value) SetPreference("alertCampaigns", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertOrders", label = "Order alerts",
    tooltip = "Show alerts for your armies and scouts sent, cancelled, or expired.",
    default = true, get = function() return Preference("alertOrders", true) end,
    set = function(value) SetPreference("alertOrders", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertUpdates", label = "Addon update alerts",
    tooltip = "Show important notices when Warfront should be updated.",
    default = true, get = function() return Preference("alertUpdates", true) end,
    set = function(value) SetPreference("alertUpdates", value) end,
  },
  {
    section = "general", kind = "checkbox", variable = "Warfront_MinimapButton", label = "Minimap button",
    tooltip = "Show the Warfront button around the minimap.",
    default = true, get = function() return Preference("minimapButton", true) end,
    set = function(value) SetPreference("minimapButton", value) end,
  },
  {
    section = "map",
    kind = "checkbox",
    variable = "Warfront_MapPointsOfInterest",
    label = "Points of interest",
    tooltip = "Show Outposts, Settlements, War Camps and resources on the map and minimap.",
    default = true,
    get = function() return IsVisible("Hidden") end,
    set = function(value) SetVisible("SetHidden", value) end,
  },
  {
    section = "map",
    kind = "checkbox",
    variable = "Warfront_MapUnits",
    label = "Scouts and armies",
    tooltip = "Show scouts and armies on their way, with their path.",
    default = true,
    get = function() return IsVisible("UnitsHidden") end,
    set = function(value) SetVisible("SetUnitsHidden", value) end,
  },
  {
    section = "map",
    kind = "checkbox",
    variable = "Warfront_MapRoutes",
    label = "Campaign routes",
    tooltip = "Show the front line and captured zones on continent maps.",
    default = true,
    get = function() return IsVisible("RoutesHidden") end,
    set = function(value) SetVisible("SetRoutesHidden", value) end,
  },
}

Panel.ROWS = ROWS

-- Page ------------------------------------------------------------------------

local UI = { PAD = 12, ROW = 24, BOX = 22, VALUE = 44, STEP = 24, CYCLE = 130, BUTTON = 20 }

local function ShowTip(control)
  local tooltip, row = K.GetGlobal("GameTooltip"), control.row
  tooltip:SetOwner(control, "ANCHOR_RIGHT")
  tooltip:AddLine(WF.L(row.label), 1, 1, 1)
  tooltip:AddLine(WF.L(row.tooltip), 1, 0.82, 0, 1)
  tooltip:Show()
end

local function HideTip()
  K.GetGlobal("GameTooltip"):Hide()
end

local function Change(row, value)
  local ok, err = pcall(row.set, value)
  if not ok and WF.RecordError then WF.RecordError("settings " .. row.variable, err) end
  Panel:Refresh()
end

-- One step up or down, kept on the row's own grid (0.1 is never exact).
function Panel.Step(row, direction)
  local steps = math.floor((row.get() - row.min) / row.step + 0.5) + direction
  local last = math.floor((row.max - row.min) / row.step + 0.5)
  return row.min + math.max(0, math.min(last, steps)) * row.step
end

-- The choice after the current one, round and round.
function Panel.Next(row)
  local choices, current = row.choices(), row.get()
  for index = 1, #choices do
    if choices[index].value == current then return (choices[index + 1] or choices[1]).value end
  end
  return choices[1].value
end

-- A line of the panel: hovering it tells what the option does.
local function NewLine(panel, row, x, y, width)
  local line = K.GetGlobal("CreateFrame")("Button", nil, panel)
  line:SetWidth(width)
  line:SetHeight(UI.ROW)
  line:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -y)
  line.row = row
  line.label = K.Skin():Text(line, "GameFontHighlightSmall")
  line:SetScript("OnEnter", ShowTip)
  line:SetScript("OnLeave", HideTip)
  return line
end

local function NewCheckbox(panel, row, x, y, width)
  local line = NewLine(panel, row, x, y, width)
  line:RegisterForClicks("LeftButtonUp")
  local box = K.GetGlobal("CreateFrame")("CheckButton", nil, line, "UICheckButtonTemplate")
  box:SetWidth(UI.BOX)
  box:SetHeight(UI.BOX)
  box:SetPoint("LEFT", line, "LEFT", 0, 0)
  box.row = row
  box:SetScript("OnEnter", ShowTip)
  box:SetScript("OnLeave", HideTip)
  local function Flip() Change(row, not row.get()) end
  line:SetScript("OnClick", Flip)
  box:SetScript("OnClick", Flip)
  line.label:SetPoint("LEFT", line, "LEFT", UI.BOX + 4, 0)
  WF.Text.SetFitted(line.label, WF.L(row.label), width - UI.BOX - 4)
  line.box = box
  line.Paint = function() box:SetChecked(row.get() and 1 or nil) end
  return line
end

local function NewStepper(panel, row, x, y, width)
  local line = NewLine(panel, row, x, y, width)
  local skin = K.Skin()
  local more = skin:Button(line, "dark", UI.STEP, UI.BUTTON, function() Change(row, Panel.Step(row, 1)) end)
  more:SetPoint("RIGHT", line, "RIGHT", 0, 0)
  local value = skin:Text(line, "GameFontHighlightSmall", "CENTER")
  value:SetWidth(UI.VALUE)
  value:SetPoint("RIGHT", line, "RIGHT", -UI.STEP, 0)
  local less = skin:Button(line, "dark", UI.STEP, UI.BUTTON, function() Change(row, Panel.Step(row, -1)) end)
  less:SetPoint("RIGHT", line, "RIGHT", -UI.STEP - UI.VALUE, 0)
  line.label:SetPoint("LEFT", line, "LEFT", 0, 0)
  WF.Text.SetFitted(line.label, WF.L(row.label), width - 2 * UI.STEP - UI.VALUE - 6)
  line.less, line.more, line.value = less, more, value
  line.Paint = function()
    local current = row.get()
    value:SetText(row.format(current))
    skin:SetButton(less, "-", current > row.min + row.step / 2)
    skin:SetButton(more, "+", current < row.max - row.step / 2)
  end
  return line
end

local function NewCycle(panel, row, x, y, width)
  local line = NewLine(panel, row, x, y, width)
  local skin = K.Skin()
  local button = skin:Button(line, "dark", UI.CYCLE, UI.BUTTON, function() Change(row, Panel.Next(row)) end)
  button:SetPoint("RIGHT", line, "RIGHT", 0, 0)
  line.label:SetPoint("LEFT", line, "LEFT", 0, 0)
  WF.Text.SetFitted(line.label, WF.L(row.label), width - UI.CYCLE - 6)
  line.button = button
  line.Paint = function()
    local current, text = row.get(), ""
    for _, choice in ipairs(row.choices()) do
      if choice.value == current then text = choice.label end
    end
    skin:SetButton(button, text, true)
  end
  return line
end

local NEW = { checkbox = NewCheckbox, slider = NewStepper, dropdown = NewCycle }

-- The rows of one section, the kinds in `first` before the others.
local function SectionRows(section, first)
  local rows = {}
  for pass = 1, 2 do
    for _, row in ipairs(ROWS) do
      if row.section == section and (row.kind == first) == (pass == 1) then rows[#rows + 1] = row end
    end
  end
  return rows
end

-- A panel with its rows in two columns, the left one filled first. Returns
-- the height it takes.
function Panel:AddSection(title, rows, y)
  local skin = K.Skin()
  local lines = math.ceil(#rows / 2)
  local height = skin.HEADER + 14 + lines * UI.ROW
  local panel = K.NewPanel(self.page, title, 0, -y, K.CONTENT_WIDTH, height)
  local width = math.floor((K.CONTENT_WIDTH - 4 * UI.PAD) / 2)
  for index, row in ipairs(rows) do
    local column = index > lines and 1 or 0
    local line = index - column * lines
    local control = NEW[row.kind](panel, row, UI.PAD + column * (width + 2 * UI.PAD),
      skin.HEADER + 8 + (line - 1) * UI.ROW, width)
    self.controls[row.variable] = control
  end
  return height
end

-- All alerts and their sound first, then each kind.
local function AlertRows()
  local rows = {}
  for _, row in ipairs(ROWS) do
    if row.variable == "Warfront_CaptureAlerts" then table.insert(rows, 1, row)
    elseif row.section == "alerts" then rows[#rows + 1] = row end
  end
  return rows
end

function Panel:Refresh()
  for _, control in pairs(self.controls or {}) do control.Paint() end
  if self.reload then
    local changed = self.language ~= Language()
    K.Show(self.reload, changed)
  end
end

local Page = {}

function Page:Build()
  Panel.page, Panel.controls, Panel.language = self, {}, Language()
  local y = Panel:AddSection("Settings", SectionRows("general", "dropdown"), 0) + K.GAP
  y = y + Panel:AddSection("Map", SectionRows("map", "slider"), y) + K.GAP
  y = y + Panel:AddSection("Alerts", AlertRows(), y) + K.GAP
  -- A new language reaches the texts already on screen after a reload.
  Panel.reload = K.Skin():Button(self.frame, "red", 130, 24, function() K.GetGlobal("ReloadUI")() end)
  K.Skin():SetButton(Panel.reload, "Reload interface", true)
  K.Place(Panel.reload, self.frame, 0, -y)
  Panel:Refresh()
end

function Page:Update()
  Panel:Refresh()
end

Window:AddTab("settings", "Settings", Page, nil, true)

-- Shows the page, or goes back to the tab shown before it.
function Panel:Open()
  local frame = Window:Build()
  if not frame then return false end
  if not frame:IsShown() then
    frame:Show()
    if Window.selected == "settings" then return true end
  end
  return Window:ToggleHidden("settings")
end
