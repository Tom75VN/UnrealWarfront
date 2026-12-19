Warfront = Warfront or {}

local WF = Warfront
local Window = WF.MainWindow
local K = Window.Kit
local Panel = WF.SettingsPanel

-- Warfront's settings on the mobile client, in the layout of unrealUI's touch
-- settings window: a title and a line of explanation per option, the control at
-- the right (a switch, - value +, or a row of choices under the text), pages
-- picked at the top.
--
-- With unrealUI installed the options are a Warfront category of that window
-- (Mobile.Install adds it to unrealUI's list of sibling addons; unrealUI is
-- not changed). Without it, or if it lacks the calls, the same rows fill the
-- Settings page of the Warfront window (Mobile.BuildPage). Both read and write
-- the rows of modules/settings.lua, so the two always agree.
local Mobile = {}
Panel.Mobile = Mobile

local UI = {
  PAD = 12, GAP = 6, MIN = 48, TOGGLE = 96, STEP = 38, VALUE = 56, SEGMENT = 38,
  BAR = 6, THUMB_MIN = 12, TAB_WIDTH = 196, TAB_STEP = 204, TAB_HEIGHT = 38,
  PANEL_TOP = 46, PANEL_HEIGHT = 342, RELOAD_TOP = 396, ROW_GAP = 4,
}
-- unrealUI's settings window writes a title at 31 and an explanation at 25 of
-- its 941-high design units: the window's heading and text sizes here.
local TITLE, DESC = "GameFontNormalLarge", "GameFontHighlight"

local function RecordError(where, err)
  if WF.RecordError then WF.RecordError(where, err) end
end

-- unrealUI's touch settings window --------------------------------------------

-- unrealUI's settings data and window; nil without its touch window.
local function Native()
  local compat = WF.Compat
  if compat and compat.MobileSettings then return compat.MobileSettings() end
  return nil
end

-- The flag before each language, as in unrealUI's own language row (media/
-- Textures/UI/Flag, built by tools/build_language_flags.py). The path is
-- rebuilt here, never saved.
local FLAG_PATH = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Flag\\WFLang"
local FLAG_STEM = { enUS = "EnUS", frFR = "FrFR", esES = "EsES", ruRU = "RuRU", zhCN = "ZhCN" }

local function FlagTexture(code)
  local stem = FLAG_STEM[code]
  return stem and (FLAG_PATH .. stem) or nil
end

-- One option as a row of unrealUI's window. Everything applies at once, as in
-- Warfront's own page, except the language: a new one shows after a reload,
-- which unrealUI's footer asks for.
local function Item(row)
  local item = {
    key = "warfront." .. row.variable,
    title = WF.L(row.label),
    desc = WF.L(row.tooltip),
    immediate = true,
  }
  local function Write(value)
    local ok, err = pcall(row.set, value)
    if not ok then RecordError("settings " .. row.variable, err) end
  end
  if row.kind == "checkbox" then
    item.kind = "toggle"
    item.get = function() return row.get() and true or false end
    item.set = function(value) Write(value and true or false) end
  elseif row.kind == "slider" then
    -- unrealUI counts in shown units: 0.50 is 50 with a scale of 100.
    item.kind, item.scale, item.suffix = "stepper", 100, "%"
    item.min, item.max = math.floor(row.min * 100 + 0.5), math.floor(row.max * 100 + 0.5)
    item.step = math.floor(row.step * 100 + 0.5)
    item.get = row.get
    item.set = Write
  else
    item.kind, item.style = "choice", "segments"
    item.get = row.get
    item.set = Write
    item.options = {}
    local language = row.variable == "Warfront_Language"
    for _, choice in ipairs(row.choices()) do
      item.options[#item.options + 1] = {
        value = choice.value, text = choice.label,
        icon = language and FlagTexture(choice.value) or nil,
      }
    end
    if language then item.immediate, item.reload, item.columns = nil, true, 3 end
  end
  return item
end

function Mobile.Items(spec)
  Panel.language = Panel.language or Panel.Language()
  local items = {}
  for _, row in ipairs(Panel.RowsFor(spec)) do items[#items + 1] = Item(row) end
  return items
end

local function Category(data, icon)
  local pages = {}
  for _, spec in ipairs(Panel.PAGES) do
    pages[#pages + 1] = {
      id = spec.id,
      label = WF.L(spec.title),
      Items = function() return Mobile.Items(spec) end,
    }
  end
  local ok, label = pcall(data.UL, "GAMESETTINGS_WARFRONT")
  return { id = "warfront", label = ok and type(label) == "string" and label or "Warfront", icon = icon, pages = pages }
end

-- Puts the category in unrealUI's list, in front of what that window already
-- does for the sibling (a page built for the desktop window, opened full
-- screen). True once done; false when unrealUI's touch window is not there.
function Mobile.Install()
  local data = Native()
  if not data then return false end
  if data == Mobile.installed then return true end
  local original = data.AddonCategories
  data.AddonCategories = function(scope, icon)
    if scope == "warfront" then
      local ok, category = pcall(Category, data, icon)
      if ok and category then return { category } end
      if not ok then RecordError("settings unrealUI category", category) end
    end
    if type(original) == "function" then return original(scope, icon) end
    return nil
  end
  -- The ids that open the Warfront pages (Panel:OpenInHost, unrealUI's game
  -- menu) land on the category.
  local routes = data.PAGE_CATEGORY
  if type(routes) == "table" then
    routes.warfront = "warfront"
    for _, spec in ipairs(Panel.PAGES) do routes[spec.id] = spec.id end
  end
  Mobile.installed = data
  return true
end

-- Tries now, then every few seconds a limited number of times: unrealUI's
-- window may not be ready yet. Without it the tries just run out.
function Mobile:Start()
  if self.done then return end
  self.done = self.Install()
  self.tries = (self.tries or 0) + 1
  if self.done or self.tries >= 10 then return end
  local compat = WF.Compat
  local timer = compat and compat.Global and compat.Global("C_Timer")
  if timer and timer.After then timer.After(2, function() Mobile:Start() end) end
end

-- Draws unrealUI's window again, after something outside its own taps changed
-- a value (the warning that turns "Sync at logout" off).
function Panel.redraw()
  local _, window = Native()
  if type(window) == "table" and window.shown and type(window.Refresh) == "function" then
    pcall(window.Refresh, window)
  end
end

if WF.RegisterEvent then
  WF.RegisterEvent("PLAYER_LOGIN", function() Mobile:Start() end)
end

-- The page of the Warfront window ---------------------------------------------

-- The lines of a text, none wider than `width`.
local function Lines(template, text, width)
  return WF.Text.Split(WF.Text.Key(template), text, width)
end

local function LineHeight(template)
  return WF.Text.LineHeight(WF.Text.Key(template))
end

local function Tint(label, red, green, blue)
  label:SetTextColor(red, green, blue)
end

-- The text of a row: its title, then its explanation. Returns the height.
local function RowText(row, option, room)
  local skin = K.Skin()
  local title = skin:Text(row, TITLE, nil, nil, true)
  title:SetPoint("TOPLEFT", row, "TOPLEFT", UI.PAD, -UI.GAP - 2)
  WF.Text.SetFitted(title, WF.L(option.label), room)
  Tint(title, 1, 0.82, 0)
  local y = UI.GAP + 2 + LineHeight(TITLE) + 2
  for _, line in ipairs(Lines(DESC, WF.L(option.tooltip), room)) do
    local piece = skin:Text(row, DESC, nil, nil, true)
    piece:SetPoint("TOPLEFT", row, "TOPLEFT", UI.PAD, -y)
    piece:SetText(line)
    Tint(piece, 0.78, 0.74, 0.66)
    y = y + LineHeight(DESC)
  end
  return y + UI.GAP
end

local function TextHeight(option, room)
  return UI.GAP + 2 + LineHeight(TITLE) + 2
    + #Lines(DESC, WF.L(option.tooltip), room) * LineHeight(DESC) + UI.GAP
end

-- A tap that ends a drag of the page is not a tap on a control.
local function Tapped()
  local mobile = Window.Mobile
  return not (mobile and mobile.suppress and mobile.time and mobile.time() < mobile.suppress)
end

local function Control(parent, width, onClick)
  return K.Skin():Button(parent, "dark", width, UI.STEP, function(button)
    if Tapped() then onClick(button) end
  end)
end

-- ON gold, OFF dark, at the row's right edge; the whole row takes the tap.
local function Toggle(row, option)
  local skin = K.Skin()
  local function Flip() Panel.Change(option, not option.get()) end
  local switch = Control(row, UI.TOGGLE, Flip)
  switch:SetPoint("RIGHT", row, "RIGHT", -UI.PAD, 0)
  row:SetScript("OnClick", function() if Tapped() then Flip() end end)
  return function()
    local on = option.get() and true or false
    skin:SetButton(switch, on and "On" or "Off", true, on)
  end, { switch }
end

local function Stepper(row, option)
  local skin = K.Skin()
  local more = Control(row, UI.STEP, function() Panel.Change(option, Panel.Step(option, 1)) end)
  more:SetPoint("RIGHT", row, "RIGHT", -UI.PAD, 0)
  local value = skin:Text(row, TITLE, "CENTER", nil, true)
  value:SetWidth(UI.VALUE)
  value:SetPoint("RIGHT", row, "RIGHT", -UI.PAD - UI.STEP, 0)
  local less = Control(row, UI.STEP, function() Panel.Change(option, Panel.Step(option, -1)) end)
  less:SetPoint("RIGHT", row, "RIGHT", -UI.PAD - UI.STEP - UI.VALUE, 0)
  return function()
    local current = option.get()
    value:SetText(option.format(current))
    skin:SetButton(less, "-", current > option.min + option.step / 2)
    skin:SetButton(more, "+", current < option.max - option.step / 2)
  end, { less, more }
end

-- One button per choice under the text, the current one gold.
local function Choices(row, option, top)
  local skin = K.Skin()
  local choices = option.choices()
  local count = math.max(1, #choices)
  local padding = 2 * UI.PAD + (count - 1) * UI.GAP
  local buttons = {}
  for index, choice in ipairs(choices) do
    buttons[index] = Control(row, (row:GetWidth() - padding) / count, function() Panel.Change(option, choice.value) end)
  end
  row.wfMobile.OnWidth(row, function(room)
    local each = (room - padding) / count
    for index, button in ipairs(buttons) do
      button:SetWidth(each)
      K.Place(button, row, UI.PAD + (index - 1) * (each + UI.GAP), -top)
    end
  end)
  return function()
    local current = option.get()
    for index, choice in ipairs(choices) do
      skin:SetButton(buttons[index], choice.label, true, choice.value == current)
    end
  end, buttons
end

-- Builds the row of `option` at `y` of the sheet; returns its height.
local function BuildRow(sheet, option, y, width)
  local create = K.GetGlobal("CreateFrame")
  local kind = option.kind
  local control = kind == "checkbox" and UI.TOGGLE or kind == "slider" and (2 * UI.STEP + UI.VALUE) or 0
  local room = width - 2 * UI.PAD - (control > 0 and control + UI.GAP or 0)
  local text = TextHeight(option, room)
  local height = math.max(UI.MIN, text)
  if kind == "dropdown" then height = text + UI.SEGMENT + UI.GAP end
  local row = create("Button", nil, sheet)
  row.wfMobile = sheet.wfMobile
  row:SetWidth(width)
  row:SetHeight(height)
  K.Place(row, sheet, 0, -y)
  row.wfMobile.OnWidth(sheet, function(room) row.wfMobile.SetWidth(row, room) end)
  K.Skin():RowBackground(row, height)
  RowText(row, option, room)
  local paint, buttons
  if kind == "checkbox" then paint, buttons = Toggle(row, option)
  elseif kind == "slider" then paint, buttons = Stepper(row, option)
  else paint, buttons = Choices(row, option, text) end
  Panel.controls["mobile:" .. option.variable] = { Paint = paint, row = row, buttons = buttons }
  return height
end

-- The scrolling of one page: the sheet moves by the finger's distance
-- (Window.Mobile.Reader). A tap that ends a drag is ignored for a moment.
local Reader = {}

function Reader:ScrollTo(offset)
  offset = math.floor((offset or 0) + 0.5)
  if offset > self.range then offset = self.range end
  if offset < 0 then offset = 0 end
  local mobile = Window.Mobile
  if offset ~= self.offset and mobile and mobile.time then mobile.suppress = mobile.time() + 0.12 end
  self.offset = offset
  if self.sheet then K.Place(self.sheet, self.view, 0, offset) end
  local bar, view = self.bar, self.viewHeight
  if self.range <= 0 then
    bar.thumb:Hide()
    return
  end
  local thumb = math.max(UI.THUMB_MIN, math.floor(view * view / (view + self.range) + 0.5))
  bar.thumb:ClearAllPoints()
  bar.thumb:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -math.floor((view - thumb) * offset / self.range + 0.5))
  bar.thumb:SetHeight(thumb)
  bar.thumb:Show()
end

-- Shows the sheet of one page and starts it at the top.
function Reader:Show(sheet)
  self.sheet = sheet
  self.range = math.max(0, sheet.height - self.viewHeight)
  self.offset = nil
  self:ScrollTo(0)
end

local function NewBar(panel, top, height)
  local bar = K.NewFrame(panel, UI.BAR, height)
  K.Place(bar, panel, panel.width - 6 - UI.BAR, -top)
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetTexture("Interface\\Buttons\\WHITE8X8")
  track:SetVertexColor(0, 0, 0, 0.35)
  track:SetAllPoints(bar)
  bar.thumb = bar:CreateTexture(nil, "ARTWORK")
  bar.thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
  bar.thumb:SetVertexColor(0.85, 0.7, 0.35, 0.85)
  bar.thumb:SetWidth(UI.BAR)
  bar.thumb:Hide()
  return bar
end

-- The Settings page of the Warfront window on the mobile client: the three
-- pages as tabs, the rows of the picked one in a scrolling panel.
function Mobile.BuildPage(page)
  local skin, frame = K.Skin(), page.frame
  local create = K.GetGlobal("CreateFrame")
  Panel.page, Panel.tag, Panel.controls = page, nil, Panel.controls or {}
  Panel.language = Panel.language or Panel.Language()
  local reader = setmetatable({ offset = 0, range = 0 }, { __index = Reader })
  local tabs = {}
  local function Pick(button)
    for _, other in ipairs(tabs) do
      skin:SetButton(other, other.caption, true, other == button)
      K.Show(other.panel, other == button)
    end
    reader.view, reader.bar, reader.viewHeight = button.view, button.bar, button.viewHeight
    reader:Show(button.sheet)
  end
  for index, spec in ipairs(Panel.PAGES) do
    local button = skin:Button(frame, "tab", UI.TAB_WIDTH, UI.TAB_HEIGHT, Pick)
    frame.wfMobile.OnWidth(frame, function(width)
      local extra = (width - K.CONTENT_WIDTH) / #Panel.PAGES
      button:SetWidth(UI.TAB_WIDTH + extra)
      K.Place(button, frame, (index - 1) * (UI.TAB_STEP + extra), 0)
    end)
    button.caption = spec.title
    skin:SetButton(button, spec.title, true)
    local panel = K.NewPanel(page, spec.title, 0, -UI.PANEL_TOP, K.CONTENT_WIDTH, UI.PANEL_HEIGHT)
    local top = skin.HEADER + UI.GAP
    local viewHeight = UI.PANEL_HEIGHT - top - UI.GAP
    local width = panel.width - 2 * UI.PAD - UI.BAR - 2
    local scroll = create("ScrollFrame", nil, panel)
    scroll.wfMobile = panel.wfMobile
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", UI.PAD, -top)
    scroll:SetWidth(width)
    scroll:SetHeight(viewHeight)
    local view = Window.Mobile.Reader(reader, scroll, width, viewHeight)
    local sheet = K.NewFrame(view, width, 1)
    K.Place(sheet, view, 0, 0)
    local y = 0
    local wrapWidth = K.CONTENT_WIDTH - 2 * UI.PAD - UI.BAR - 2
    for _, option in ipairs(Panel.RowsFor(spec)) do
      y = y + BuildRow(sheet, option, y, wrapWidth) + UI.ROW_GAP
    end
    sheet.height = math.max(1, y - UI.ROW_GAP)
    sheet:SetHeight(sheet.height)
    button.panel, button.sheet, button.view, button.viewHeight = panel, sheet, view, viewHeight
    button.bar = NewBar(panel, top, viewHeight)
    panel.wfMobile.OnWidth(panel, function(room)
      local sheetWidth = room - 2 * UI.PAD - UI.BAR - 2
      scroll:SetWidth(sheetWidth)
      view:SetWidth(sheetWidth)
      panel.wfMobile.SetWidth(sheet, sheetWidth)
      K.Place(button.bar, panel, room - 6 - UI.BAR, -top)
    end)
    tabs[index] = button
    scroll:SetScript("OnShow", function() if reader.sheet == sheet then reader:ScrollTo(0) end end)
  end
  Panel.reload = skin:Button(frame, "red", 184, UI.TAB_HEIGHT, function() K.GetGlobal("ReloadUI")() end)
  skin:SetButton(Panel.reload, "Reload interface", true)
  K.Place(Panel.reload, frame, 0, -UI.RELOAD_TOP)
  page.tabs, page.reader = tabs, reader
  Pick(tabs[1])
  Panel:Refresh()
end
