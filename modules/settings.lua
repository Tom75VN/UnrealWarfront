Warfront = Warfront or {}

local WF = Warfront
local Window = WF.MainWindow
local K = Window.Kit

-- Warfront's settings. With unrealUI installed they are a Warfront category of
-- its Game Settings window (pages Settings, Map, Alerts), drawn with its own
-- controls; on the mobile client they are rows of its touch settings window
-- (modules/settings_mobile.lua). Without it, the same category goes into the
-- settings window every Unreal addon carries a copy of (libs/UnrealSettings),
-- which lists them all, on desktop and on mobile. If refused, they are the
-- Settings page of the main window. Opened by a right-click on the minimap
-- button and by /wf settings. Every choice applies at once and is saved.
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

-- The flag before each language (media/Textures/UI/Flag, built by
-- tools/build_language_flags.py). The path is rebuilt here, never saved.
local FLAG_PATH = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Flag\\WFLang"
local FLAG_STEM = { enUS = "EnUS", frFR = "FrFR", esES = "EsES", ruRU = "RuRU", zhCN = "ZhCN" }

local function LanguageChoices()
  local locale = WF.Locale
  local choices = locale and locale.Choices and locale:Choices() or {}
  for _, choice in ipairs(choices) do
    local stem = FLAG_STEM[choice.value]
    choice.icon = stem and (FLAG_PATH .. stem) or nil
  end
  return choices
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

-- "Sync at login" exists only where the link can open.
local function WebSyncShown()
  local web = WF.WebSync
  return web and web.Supported and web:Supported() or false
end

-- Turning it off goes through a warning first; turning it on applies at once.
local function SetWebSync(value)
  if value == false and Preference("webSync", true) then
    if Panel.ConfirmWebSyncOff and Panel:ConfirmWebSyncOff() then return end
  end
  SetPreference("webSync", value)
end

-- The minimap button is a desktop option, the HUD button a mobile one.
local function MobileShown()
  local hud = WF.HudButton
  return hud and hud.Supported and hud:Supported() or false
end

local function DesktopShown()
  return not MobileShown()
end

-- unrealUI's Edit Mode moves the capture panel itself.
local function PanelLockShown()
  local hud = WF.CaptureHUD
  return hud and hud.Lockable and hud:Lockable() or false
end

-- Every option is declared here; its section's panel lists it. A row with
-- `shown` appears only while it returns true.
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
    section = "alerts", kind = "checkbox", variable = "Warfront_CaptureAlerts", label = "Show notifications",
    tooltip = "Show Warfront notification banners and their sounds. Drag a banner to move it.",
    default = true, get = function() return Preference("captureAlerts", true) end,
    set = function(value) SetPreference("captureAlerts", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertAttacks", label = "Enemy attacks",
    tooltip = "Show alerts when the enemy starts capturing a place.",
    default = true, get = function() return Preference("alertAttacks", true) end,
    set = function(value) SetPreference("alertAttacks", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertWins", label = "Your captures",
    tooltip = "Show alerts when your faction captures a place.",
    default = true, get = function() return Preference("alertWins", true) end,
    set = function(value) SetPreference("alertWins", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertLosses", label = "Your losses",
    tooltip = "Show alerts when your faction loses a place.",
    default = true, get = function() return Preference("alertLosses", true) end,
    set = function(value) SetPreference("alertLosses", value) end,
  },
  {
    section = "alerts", kind = "checkbox", variable = "Warfront_AlertEnemyTakes", label = "Other enemy captures",
    tooltip = "Show alerts when the enemy takes a place your faction did not hold.",
    default = true, get = function() return Preference("alertEnemyTakes", true) end,
    set = function(value) SetPreference("alertEnemyTakes", value) end,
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
    section = "general", kind = "slider", variable = "Warfront_UIScale", label = "Interface scale",
    tooltip = "Adjust the size of the Warfront window.",
    default = 1, shown = DesktopShown, get = function() return Preference("interfaceScale", 1) end,
    set = function(value) SetPreference("interfaceScale", value) end,
    min = 0.70, max = 1.30, step = 0.05, format = Percent,
  },
  {
    section = "general", kind = "checkbox", variable = "Warfront_MinimapButton", label = "Minimap button",
    tooltip = "Show the Warfront button around the minimap.",
    default = true, shown = DesktopShown, get = function() return Preference("minimapButton", true) end,
    set = function(value) SetPreference("minimapButton", value) end,
  },
  {
    section = "general", kind = "checkbox", variable = "Warfront_HudButton", label = "HUD button",
    tooltip = "Show the Warfront button on your screen. Hold it to move it.",
    default = true, shown = MobileShown, get = function() return Preference("hudButton", true) end,
    set = function(value) SetPreference("hudButton", value) end,
  },
  {
    section = "general", kind = "checkbox", variable = "Warfront_HudLocked", label = "Lock the capture panel",
    tooltip = "Unlock it, then hold the capture panel to move it.",
    default = true, shown = PanelLockShown, get = function() return Preference("hudLocked", true) end,
    set = function(value) SetPreference("hudLocked", value) end,
  },
  {
    section = "general", kind = "checkbox", variable = "Warfront_WebSync", label = "Sync at login",
    tooltip = "Sync through the Warfront page at login when the companion is unavailable.",
    default = true, shown = WebSyncShown, get = function() return Preference("webSync", true) end,
    set = SetWebSync,
  },
  {
    section = "map",
    kind = "checkbox",
    variable = "Warfront_MapPointsOfInterest",
    label = "Points of interest",
    tooltip = "Show Outposts, Strongholds, War Camps and resources on the map and minimap.",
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

local UI = { PAD = 12, ROW = 24, BOX = 22, VALUE = 44, STEP = 24, CYCLE = 130, BUTTON = 20,
  TAB_WIDTH = 196, TAB_HEIGHT = 28 }

local function ShowRowTip(owner, row)
  local tooltip = K.GetGlobal("GameTooltip")
  tooltip:SetOwner(owner, "ANCHOR_RIGHT")
  tooltip:AddLine(WF.L(row.label), 1, 1, 1)
  tooltip:AddLine(WF.L(row.tooltip), 1, 0.82, 0, 1)
  tooltip:Show()
end

local function ShowTip(control)
  ShowRowTip(control, control.row)
end

local function HideTip()
  K.GetGlobal("GameTooltip"):Hide()
end

local function Change(row, value)
  local ok, err = pcall(row.set, value)
  if not ok and WF.RecordError then WF.RecordError("settings " .. row.variable, err) end
  Panel:Refresh()
end
Panel.Change, Panel.Language = Change, Language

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
  line.wfMobile = panel.wfMobile
  line:SetWidth(width)
  line:SetHeight(panel.wfMobile and 48 or UI.ROW)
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
  local step, height = line.wfMobile and 38 or UI.STEP, line.wfMobile and 38 or UI.BUTTON
  local more = skin:Button(line, "dark", step, height, function() Change(row, Panel.Step(row, 1)) end)
  more:SetPoint("RIGHT", line, "RIGHT", 0, 0)
  local value = skin:Text(line, "GameFontHighlightSmall", "CENTER")
  value:SetWidth(UI.VALUE)
  value:SetPoint("RIGHT", line, "RIGHT", -step, 0)
  local less = skin:Button(line, "dark", step, height, function() Change(row, Panel.Step(row, -1)) end)
  less:SetPoint("RIGHT", line, "RIGHT", -step - UI.VALUE, 0)
  line.label:SetPoint("LEFT", line, "LEFT", 0, 0)
  WF.Text.SetFitted(line.label, WF.L(row.label), width - 2 * step - UI.VALUE - 6)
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
  local button = skin:Button(line, "dark", UI.CYCLE, line.wfMobile and 38 or UI.BUTTON, function() Change(row, Panel.Next(row)) end)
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
      if row.section == section and (row.kind == first) == (pass == 1)
          and (not row.shown or row.shown()) then
        rows[#rows + 1] = row
      end
    end
  end
  return rows
end

-- A panel with its rows in two columns (one when it is narrow, unless `columns`
-- says otherwise), the left one filled first. Returns its height and itself.
function Panel:AddSection(title, rows, y, panelWidth, columns)
  local skin = K.Skin()
  panelWidth = panelWidth or K.CONTENT_WIDTH
  columns = columns or (panelWidth >= K.CONTENT_WIDTH and 2 or 1)
  local lines = math.ceil(#rows / columns)
  local rowHeight = self.page.frame and self.page.frame.wfMobile and 48 or UI.ROW
  local height = skin.HEADER + 14 + lines * rowHeight
  local panel = K.NewPanel(self.page, title, 0, -y, panelWidth, height)
  local width = math.floor((panelWidth - 2 * UI.PAD * columns) / columns)
  for index, row in ipairs(rows) do
    local column = index > lines and 1 or 0
    local line = index - column * lines
    local control = NEW[row.kind](panel, row, UI.PAD + column * (width + 2 * UI.PAD),
      skin.HEADER + 8 + (line - 1) * rowHeight, width)
    self.controls[(self.tag or "") .. row.variable] = control
  end
  return height, panel
end

-- Show notifications and alert sound first, then each kind.
local function AlertRows()
  local rows = {}
  for _, row in ipairs(ROWS) do
    if row.variable == "Warfront_CaptureAlerts" then table.insert(rows, 1, row)
    elseif row.section == "alerts" then rows[#rows + 1] = row end
  end
  return rows
end

-- unrealUI's controls ---------------------------------------------------------

local function SettingsHost()
  local compat = WF.Compat
  return compat and compat.SettingsHost and compat.SettingsHost() or nil
end

local HOST_WIDGETS = { "CreatePanel", "CreateLabel", "CreateSettingsLabel", "CreateSectionHeader",
  "CreateCheckbox", "CreateSlider", "CreateDropdown", "CreateButton" }

-- With unrealUI its own controls draw the settings, never Warfront's art. nil
-- without it, or when it lacks one of them.
local function HostUI()
  local ui = SettingsHost()
  if not ui then return nil end
  for _, name in ipairs(HOST_WIDGETS) do
    if type(ui[name]) ~= "function" then return nil end
  end
  return ui
end

local NATIVE = { TOP = 34, CHECK = 24, FIELD = 18, SLIDER = 62, DROPDOWN = 62, WIDTH = 220,
  GOLD = { 1.00, 0.82, 0.00, 1.00 }, make = {} }

-- unrealUI's sliders and menus take no tooltip: it is added to their own.
function NATIVE.Tip(ui, frame, row)
  if not frame or type(ui.PostHookScript) ~= "function" then return end
  ui.PostHookScript(frame, "OnEnter", function() ShowRowTip(frame, row) end)
  ui.PostHookScript(frame, "OnLeave", HideTip)
end

-- Each maker returns its control (with Paint) and the height it takes.
function NATIVE.make.checkbox(ui, parent, row, x, y, width)
  local control
  control = ui.CreateCheckbox(parent, {
    name = row.variable .. "Host", text = WF.L(row.label), textWidth = width - 20,
    rowHover = true, rowWidth = width, rowHeight = 22,
    onChange = function(value) Change(row, value) end,
    onEnter = function() ShowRowTip(control.row, row) end,
    onLeave = HideTip,
  })
  control.SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  control.Paint = function() control.SetValue(row.get()) end
  return control, NATIVE.CHECK
end

-- The sliders count whole numbers: 0.50 is shown as 50.
function NATIVE.make.slider(ui, parent, row, x, y, width)
  local function Units(value) return math.floor((tonumber(value) or 0) * 100 + 0.5) end
  local control = ui.CreateSlider(parent, {
    name = row.variable .. "Host", text = WF.L(row.label) .. " (%)", width = NATIVE.WIDTH,
    min = Units(row.min), max = Units(row.max), step = Units(row.step), value = Units(row.get()),
    onChange = function(value) Change(row, value / 100) end,
  })
  control.SetPoint("TOPLEFT", parent, "TOPLEFT", x, -(y + NATIVE.FIELD))
  control.Paint = function()
    -- unrealUI narrows the caption with the track: a long name needs the page.
    if control.caption then control.caption:SetWidth(width) end
    control.SetValue(Units(row.get()))
  end
  NATIVE.Tip(ui, control.thumb, row)
  NATIVE.Tip(ui, control.track, row)
  return control, NATIVE.SLIDER
end

function NATIVE.make.dropdown(ui, parent, row, x, y, width, widgets)
  local label = ui.CreateSettingsLabel(parent, { inherits = "GameFontNormalSmall", color = NATIVE.GOLD,
    width = width, height = 14 })
  label:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  label:SetText(WF.L(row.label))
  table.insert(widgets, label)
  local items = {}
  for _, choice in ipairs(row.choices()) do
    table.insert(items, { value = choice.value, text = choice.label, icon = choice.icon })
  end
  local control = ui.CreateDropdown(parent, {
    name = row.variable .. "Host", width = NATIVE.WIDTH, items = items, value = row.get(),
    onChange = function(value) Change(row, value) end,
  })
  control.SetPoint("TOPLEFT", parent, "TOPLEFT", x, -(y + NATIVE.FIELD))
  control.Paint = function() control.SetValue(row.get()) end
  NATIVE.Tip(ui, control.button, row)
  return control, NATIVE.DROPDOWN
end

-- One page of unrealUI's window under its section header, the left column
-- filled first. Returns the regions and the height used.
function NATIVE.Page(ui, parent, title, rows, width, columns)
  local widgets = {}
  table.insert(widgets, ui.CreateSectionHeader(parent, { text = WF.L(title), width = width, y = -4 }))
  local lines = math.ceil(#rows / columns)
  local second = columns > 1 and (tonumber(ui.SETTINGS_COLUMN_X) or math.floor(width / 2)) or width
  local y, bottom = NATIVE.TOP, NATIVE.TOP
  for index, row in ipairs(rows) do
    if index == lines + 1 then y = NATIVE.TOP end
    local x = index > lines and second or 0
    local room = columns > 1 and math.min(second - 8, width - x) or width
    local control, height = NATIVE.make[row.kind](ui, parent, row, x, y, room, widgets)
    Panel.controls[(Panel.tag or "") .. row.variable] = control
    table.insert(widgets, control)
    y = y + height
    bottom = math.max(bottom, y)
  end
  return widgets, bottom
end

-- The warning shown before "Sync at login" is turned off -------------------

local WEB_SYNC_OFF = {
  title = "Turn off sync at login?",
  body = "The Warfront page will no longer open at login. It still opens at logout to upload new progress. For automatic sync, download the Android companion.",
  -- Windows: the desktop companion replaces the page.
  desktopBody = "The Warfront page will no longer open at login. It still opens at logout to upload new progress. For automatic sync, download the Windows companion.",
  off = "Turn off",
  keep = "Keep it on",
  -- This client has no GetStringHeight: the height fits the longest catalog
  -- (a few lines) above the buttons.
  WIDTH = 380,
  HEIGHT = 200,
}
Panel.WEB_SYNC_OFF = WEB_SYNC_OFF

local function CloseWebSyncOff(panel, turnOff)
  panel:Hide()
  if turnOff then SetPreference("webSync", false) end
  Panel:Refresh()
end

local function PlaceWebSyncOff(panel, parent)
  -- Above unrealUI's Game Settings window, which sits over every dialog strata
  -- on Android (MuMu, 2026-12-16).
  panel:SetFrameStrata("TOOLTIP")
  panel:SetPoint("CENTER", parent, "CENTER", 0, 0)
  panel:EnableMouse(true)
  panel:Hide()
end

local function BuildNativeWebSyncOff(ui)
  local text, parent = WEB_SYNC_OFF, K.GetGlobal("UIParent")
  local panel = ui.CreatePanel(parent, { width = text.WIDTH, height = text.HEIGHT })
  PlaceWebSyncOff(panel, parent)
  local title = ui.CreateLabel(panel, { inherits = "GameFontNormal", color = NATIVE.GOLD })
  title:SetPoint("TOP", panel, "TOP", 0, -16)
  title:SetText(WF.L(text.title))
  local body = ui.CreateLabel(panel, { inherits = "GameFontNormalSmall", width = text.WIDTH - 32,
    justify = "CENTER" })
  body:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -44)
  body:SetText(WF.L(text.body))
  local off = ui.CreateButton(panel, { text = WF.L(text.off), width = 150, height = 24,
    onClick = function() CloseWebSyncOff(panel, true) end })
  off:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 16, 14)
  local keep = ui.CreateButton(panel, { text = WF.L(text.keep), width = 150, height = 24,
    onClick = function() CloseWebSyncOff(panel, false) end })
  keep:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -16, 14)
  if type(ui.StyleGameSettingsWidgets) == "function" then
    pcall(ui.StyleGameSettingsWidgets, { off, keep }, true)
  end
  panel.body, panel.off, panel.keep = body, off, keep
  return panel
end

local function BuildWebSyncOff()
  local ui = HostUI()
  if ui then return BuildNativeWebSyncOff(ui) end
  local skin, text = K.Skin(), WEB_SYNC_OFF
  local parent = K.GetGlobal("UIParent")
  local panel = skin:Panel(parent, text.title, text.WIDTH, text.HEIGHT)
  PlaceWebSyncOff(panel, parent)
  local body = skin:Text(panel, "GameFontHighlight", "LEFT")
  body:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -(skin.HEADER + 14))
  body:SetWidth(text.WIDTH - 32)
  body:SetText(WF.L(text.body))
  panel.body = body
  local function Close(turnOff) CloseWebSyncOff(panel, turnOff) end
  local off = skin:Button(panel, "red", 150, 24, function() Close(true) end)
  off:SetPoint("BOTTOMRIGHT", panel, "BOTTOM", -6, 12)
  skin:SetButton(off, text.off)
  local keep = skin:Button(panel, "dark", 150, 24, function() Close(false) end)
  keep:SetPoint("BOTTOMLEFT", panel, "BOTTOM", 6, 12)
  skin:SetButton(keep, text.keep)
  local close = skin:CloseButton(panel, 22, function() Close(false) end)
  close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -1)
  panel.off, panel.keep = off, keep
  return panel
end

-- The scale of the page the option sits on, relative to UIParent: unrealUI's
-- window is drawn larger than UIParent on Android.
local function PageScale()
  local page = Panel.page and Panel.page.frame
  local parent = K.GetGlobal("UIParent")
  if not page or not parent then return 1 end
  local okPage, pageScale = pcall(page.GetEffectiveScale, page)
  local okParent, parentScale = pcall(parent.GetEffectiveScale, parent)
  pageScale, parentScale = okPage and tonumber(pageScale), okParent and tonumber(parentScale)
  if not pageScale or not parentScale or parentScale <= 0 then return 1 end
  return math.max(0.5, math.min(3, pageScale / parentScale))
end

-- One chat line: what the paste brought, the empty parts left out.
local SUMMARY = {
  { "territories", "Territories: %d" }, { "garrisons", "Garrisons: %d" },
  { "players", "Ranked players: %d" }, { "achievements", "Achievements: %d" },
}

local function AnnounceImport()
  local count, parts = WF.Import and WF.Import.summary or {}, {}
  for _, row in ipairs(SUMMARY) do
    local value = count[row[1]] or 0
    if value > 0 then parts[#parts + 1] = string.format(WF.L(row[2]), value) end
  end
  if #parts == 0 then WF.Print("Cloud data imported.") return end
  WF.Print(string.format(WF.L("Cloud data imported: %s."), table.concat(parts, ", ")))
end

local function BuildCloudPaste()
  local skin, parent = K.Skin(), K.GetGlobal("UIParent")
  -- Wider on mobile: its larger letters cut the button's label.
  local mobile = WF.Compat.IsMobile()
  local width, buttonWidth = mobile and 460 or 380, mobile and 320 or 150
  local inner = width - 32
  local panel = skin:Panel(parent, "Paste cloud data", width, 190)
  panel:SetFrameStrata("TOOLTIP")
  panel:SetPoint("CENTER", parent, "CENTER", 0, 0)
  panel:EnableMouse(true)
  panel:Hide()

  local hint = skin:Text(panel, "GameFontHighlight", "LEFT")
  hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -(skin.HEADER + 10))
  local steps = mobile
    and WF.L("1. On the Warfront page, tap Copy cloud data.\n2. Tap the box below and paste.\n3. Tap Import cloud data.")
    or WF.L("1. On the Warfront page, click Copy cloud data.\n2. Click the box below and press Ctrl+V.\n3. Click Import cloud data.")
  local stepsHeight = WF.Text.SetWrapped(hint, steps, inner)
  local boxTop = skin.HEADER + 18 + stepsHeight

  -- The client neither clips nor hides an EditBox's text, and a paste is one
  -- very long line (compat widgets.editbox_text_not_clipped): the box is
  -- emptied as soon as it is filled, and the field shows a cut copy.
  local holder = K.GetGlobal("CreateFrame")("Frame", nil, panel)
  holder:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -boxTop)
  holder:SetWidth(inner)
  holder:SetHeight(26)
  holder:EnableMouse(true)
  skin:RowBackground(holder, 26)
  local shown = skin:Text(holder, "GameFontHighlightSmall", "LEFT")
  shown:SetPoint("LEFT", holder, "LEFT", 8, 0)

  local box = K.GetGlobal("CreateFrame")("EditBox", nil, holder)
  box:SetPoint("LEFT", holder, "LEFT", 8, 0)
  box:SetWidth(inner - 16)
  box:SetHeight(WF.Text.LineHeight("GameFontHighlightSmall") + 2)
  box:SetFontObject(K.GetGlobal("GameFontHighlightSmall"))
  box:SetAutoFocus(false)
  box:EnableMouse(true)
  if box.SetMaxLetters then box:SetMaxLetters(0) end
  if box.SetMaxBytes then box:SetMaxBytes(WF.WebSync.MAX_PASTE + WF.WebSync.MAX_PARTNER + 1) end
  panel.box, panel.shown = box, shown

  local status = skin:Text(panel, "GameFontHighlightSmall", "CENTER")
  status:SetPoint("TOP", holder, "BOTTOM", 0, -6)
  status:SetWidth(inner)
  panel.status = status
  local function Say(message) WF.Text.SetWrapped(status, message ~= "" and WF.L(message) or "", inner) end
  panel.Say = Say

  local apply
  -- Grey and off while the field is empty, red once it holds a paste.
  local function Refresh()
    local text = panel.pasted
    if text then
      WF.Text.SetFitted(shown, string.sub(text, 1, 80), inner - 16, true)
    else
      local hintText = mobile and "Tap here, then paste." or "Click here, then press Ctrl+V."
      WF.Text.SetFitted(shown, WF.L(hintText), inner - 16, true)
    end
    apply.style = text and "red" or "dark"
    skin:SetButton(apply, "Import cloud data", text ~= nil)
  end
  panel.Refresh = Refresh

  local function Done(ok, reason)
    panel.busy = nil
    if ok then
      AnnounceImport()
      panel:Hide()
      return
    end
    local message = "Could not import. Copy fresh cloud data and try again."
    if reason == "scope" or reason == "other character" then
      message = "Copy cloud data for this character and world."
    elseif reason == "older" then
      message = "You already have newer cloud data."
    end
    Say(message)
  end
  local function Apply()
    if panel.busy or not panel.pasted then return end
    panel.busy = true
    Say("Importing cloud data…")
    local queued, reason = WF.WebSync:ImportPaste(panel.pasted, Done)
    if not queued then Done(false, reason) end
  end
  apply = skin:Button(panel, "dark", buttonWidth, 26, Apply)
  apply:SetPoint("BOTTOM", panel, "BOTTOM", 0, 10)
  panel.apply = apply

  -- Under the import button, while no companion helps: how to stop this window
  -- and where to get the app.
  local note = skin:Text(panel, "GameFontHighlightSmall", "CENTER")
  note:SetPoint("BOTTOM", panel, "BOTTOM", 0, 42)
  note:SetWidth(inner)
  local noteHeight = WF.Text.SetWrapped(note,
    WF.L("You can turn off Sync at login in Settings, but we recommend the Warfront Companion app: it syncs automatically."),
    inner)
  local get = skin:Button(panel, "dark", math.max(buttonWidth, 240), 26, function() WF.CompanionDownload.Open() end)
  get:SetPoint("BOTTOM", panel, "BOTTOM", 0, 10)
  skin:SetButton(get, "Download the Companion")
  panel.note, panel.get = note, get
  function panel.Footer()
    local download = WF.CompanionDownload
    local show = download and download.Wanted() and true or false
    local extra = show and noteHeight + 40 or 0
    if show then note:Show(); get:Show() else note:Hide(); get:Hide() end
    apply:SetPoint("BOTTOM", panel, "BOTTOM", 0, 10 + extra)
    panel:SetHeight(boxTop + 108 + extra)
  end

  holder:SetScript("OnMouseDown", function() box:SetFocus() end)
  box:SetScript("OnTextChanged", function(edit)
    local text = edit:GetText() or ""
    if text == "" then return end
    panel.pasted = text
    edit:SetText("")
    edit:ClearFocus()
    Refresh()
    if not panel.busy then Say("Text pasted.") end
  end)
  local close = skin:CloseButton(panel, 22, function() panel:Hide() end)
  close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -1)
  panel:SetScript("OnHide", function()
    panel.pasted = nil
    box:ClearFocus()
    box:SetText("")
    Refresh()
  end)
  box:SetScript("OnEnterPressed", Apply)
  box:SetScript("OnEscapePressed", function(edit) edit:ClearFocus() end)
  Refresh()
  return panel
end

function Panel:OpenCloudPaste()
  if not WF.WebSync or not WF.WebSync.ImportPaste then return false end
  if not self.cloudPaste then self.cloudPaste = BuildCloudPaste() end
  local panel = self.cloudPaste
  if not panel.busy then
    panel.Refresh()
    panel.Say(panel.pasted and "Text pasted." or "")
  end
  panel.title:SetText(WF.L("Paste cloud data"))
  panel.Footer()
  panel:SetScale(PageScale())
  panel:Show()
  return true
end

-- The warning's text for this client: the mobile companion on Android, the
-- Windows companion elsewhere.
function Panel.WebSyncOffBody()
  local web = WF.WebSync
  local android = web and web.OnAndroid and web.OnAndroid()
  return (android or not web) and WEB_SYNC_OFF.body or WEB_SYNC_OFF.desktopBody
end

-- Shows the warning; false when it cannot be shown (the choice then applies).
function Panel:ConfirmWebSyncOff()
  if not self.webSyncOff then
    local ok, panel = pcall(BuildWebSyncOff)
    if not ok or not panel then
      if WF.RecordError then WF.RecordError("settings web sync warning", ok and "unavailable" or panel) end
      return false
    end
    self.webSyncOff = panel
  end
  self.webSyncOff.body:SetText(WF.L(Panel.WebSyncOffBody()))
  self.webSyncOff:SetScale(PageScale())
  self.webSyncOff:Show()
  return true
end

function Panel:Refresh()
  for _, control in pairs(self.controls or {}) do control.Paint() end
  -- unrealUI's touch window lists the same rows (modules/settings_mobile.lua).
  if self.redraw then self.redraw() end
  local changed = self.language ~= Language()
  if self.reload then K.Show(self.reload, changed) end
  if self.hostReload then K.Show(self.hostReload, changed) end
end

local Page = {}

function Page:Build()
  Panel.page, Panel.tag, Panel.controls = self, nil, Panel.controls or {}
  Panel.language = Panel.language or Language()
  -- The mobile client lists the rows as unrealUI's touch window does.
  if Window.host and Panel.Mobile then
    Panel.Mobile.BuildPage(self)
    return
  end
  local skin = K.Skin()
  local tabs = {}
  local function Pick(picked)
    for _, tab in ipairs(tabs) do
      skin:SetButton(tab, tab.caption, true, tab == picked)
      for _, region in ipairs(tab.regions) do K.Show(region, tab == picked) end
    end
    Panel:Refresh()
  end
  for index, caption in ipairs({ "Settings", "Notifications" }) do
    local tab = skin:Button(self.frame, "tab", UI.TAB_WIDTH, UI.TAB_HEIGHT, Pick)
    K.Place(tab, self.frame, (index - 1) * (UI.TAB_WIDTH + K.GAP), 0)
    tab.caption, tab.regions = caption, {}
    tabs[index] = tab
  end
  local top = UI.TAB_HEIGHT + K.GAP
  local height, general = Panel:AddSection("Settings", SectionRows("general", "dropdown"), top)
  local y = top + height + K.GAP
  local mapHeight, map = Panel:AddSection("Map", SectionRows("map", "slider"), y)
  y = y + mapHeight + K.GAP
  local _, alerts = Panel:AddSection("Notifications", AlertRows(), top)
  -- A new language reaches the texts already on screen after a reload.
  Panel.reload = skin:Button(self.frame, "red", 130, 24, function() K.GetGlobal("ReloadUI")() end)
  skin:SetButton(Panel.reload, "Reload interface", true)
  K.Place(Panel.reload, self.frame, 0, -y)
  tabs[1].regions = { general, map }
  tabs[2].regions = { alerts }
  self.tabs = tabs
  Pick(tabs[1])
end

function Page:Update()
  Panel:Refresh()
end

Window:AddTab("settings", "Settings", Page, nil, true)

-- One page drawn with the controls of `ui`, its own kept under `tag`. Returns the regions, the height used and, on
-- the general page, the button that reloads for a new language.
function Panel.Draw(ui, parent, spec, tag, columns, width)
  Panel.tag, Panel.controls = tag, Panel.controls or {}
  Panel.language = Panel.language or Language()
  width = width or ui.SETTINGS_PAGE_WIDTH
  local widgets, y = NATIVE.Page(ui, parent, spec.title, Panel.RowsFor(spec), width, columns)
  if spec.section ~= "general" then return widgets, y end
  -- A new language reaches the texts already on screen after a reload.
  local button = ui.CreateButton(parent, { text = WF.L("Reload interface"), width = 150, height = 22,
    onClick = function() K.GetGlobal("ReloadUI")() end })
  K.Place(button, parent, 0, -(y + K.GAP))
  table.insert(widgets, button)
  Panel.hostReload = button
  return widgets, y, button
end

-- unrealUI's Game Settings window ---------------------------------------------

-- The same rows as pages of a Warfront group there, in one column unless a page
-- asks for more on desktop. Absent or refused, Warfront keeps the page above.
local Host = {
  GROUP = "warfront",
  ICON = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\WarfrontMinimapIcon",
  WIDTH = 460,
  TRIES = 10,
  WAIT = 2,
  PAGES = {
    { id = "warfront_general", title = "Settings", section = "general", first = "dropdown" },
    { id = "warfront_map", title = "Map", section = "map", first = "slider" },
    { id = "warfront_alerts", title = "Notifications", section = "alerts", columns = 2 },
  },
  registered = {},
  tries = 0,
}

-- The rows of one page (Host.PAGES).
function Panel.RowsFor(spec)
  return spec.section == "alerts" and AlertRows() or SectionRows(spec.section, spec.first)
end
Panel.PAGES = Host.PAGES

local function BuildHostPage(spec)
  return function(parent)
    local ui = SettingsHost()
    local width = ui and tonumber(ui.SETTINGS_PAGE_WIDTH) or Host.WIDTH
    local columns = DesktopShown() and spec.columns or nil
    local native = HostUI()
    Panel.page = { frame = parent }
    local widgets
    if native then
      widgets = Panel.Draw(native, parent, spec, "host:", columns or 1, width)
    else
      -- unrealUI without its controls: Warfront's own panel.
      Panel.tag, Panel.controls = "host:", Panel.controls or {}
      Panel.language = Panel.language or Language()
      local y, panel = Panel:AddSection(spec.title, Panel.RowsFor(spec), 0, width, columns)
      widgets = { panel }
      if spec.section == "general" then
        local skin = K.Skin()
        local button = skin:Button(parent, "red", 130, 24, function() K.GetGlobal("ReloadUI")() end)
        skin:SetButton(button, "Reload interface", true)
        K.Place(button, parent, 0, -(y + K.GAP))
        Panel.hostReload = button
        table.insert(widgets, button)
      end
    end
    return widgets, function() Panel:Refresh() end
  end
end

-- True once the group and its pages are in the host's window. A step that
-- failed is tried again later; one that went through is never repeated for the
-- same window.
function Host:Register()
  local ui = SettingsHost()
  if not ui then return false end
  -- unrealUI's name can be taken after the shared window took the pages.
  if ui ~= self.ui then self.ui, self.grouped, self.registered = ui, nil, {} end
  if not self.grouped then
    -- unrealUI lists a group registered as "warfront" as a category of its own,
    -- headed by this icon, like Unreal Quest and Unreal Map.
    local ok, group = pcall(ui.RegisterSettingsGroup, self.GROUP, "Warfront", {
      defaultPage = self.PAGES[1].id, icon = self.ICON,
      -- For the shared window only: the language the player chose, and where
      -- its position is saved.
      language = function() return Language() ~= ClientLanguage() and Language() or nil end,
      saved = function() return WF.Storage:GetDB().settings end,
    })
    if not ok or not group then return false end
    if type(ui.RegisterTouchCategory) == "function" then
      pcall(ui.RegisterTouchCategory, self.GROUP, Panel.Mobile.SharedCategory)
    end
    self.grouped = true
  end
  for index, spec in ipairs(self.PAGES) do
    if not self.registered[spec.id] then
      local after = index == 1 and self.GROUP or self.PAGES[index - 1].id
      local ok, entry = pcall(ui.RegisterSettingsTab, spec.id, WF.L(spec.title),
        BuildHostPage(spec), { parent = self.GROUP, after = after })
      if not ok or not entry then return false end
      self.registered[spec.id] = true
    end
  end
  return true
end

-- Tries now, then every few seconds a limited number of times: the host may
-- not be ready yet, or another may appear. Without one the tries just run out.
function Host:Start()
  self:Register()
  self.tries = self.tries + 1
  if self.tries >= self.TRIES then return end
  local compat = WF.Compat
  local timer = compat and compat.Global and compat.Global("C_Timer")
  if timer and timer.After then timer.After(self.WAIT, function() Host:Start() end) end
end

-- Opens the Warfront page of the host's window. False when there is none.
function Panel:OpenInHost()
  if not Host:Register() then return false end
  local ok, opened = pcall(Host.ui.OpenSettingsPage, Host.PAGES[1].id)
  if not (ok and opened) then return false end
  -- On desktop a shared window stands under Warfront's main window.
  local compat, main = WF.Compat, Window.frame
  local _, shared = compat.SettingsHost()
  if main and (shared or Host.ui.mobile) and not (compat.IsMobile and compat.IsMobile()) then main:Hide() end
  return true
end

if WF.RegisterEvent then
  WF.RegisterEvent("PLAYER_LOGIN", function() Host:Start() end)
end

-- Shows the settings. Asked a second time, the page of the main window goes
-- back to the tab shown before it.
function Panel:Open()
  if self:OpenInHost() then return true end
  local frame = Window:Build()
  if not frame then return false end
  if not frame:IsShown() then
    frame:Show()
    if Window.selected == "settings" then return true end
  end
  return Window:ToggleHidden("settings")
end
