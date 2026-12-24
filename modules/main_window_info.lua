local WF = Warfront
local Window = WF.MainWindow

-- Main window (modules/main_window.lua): the Guide, Scoreboard and Players pages.
-- The base file loads first and shares its constants and helpers through
-- Window.Kit. Keep every main_window file far below the 200-local limit.
local Kit = Window.Kit
local CONTENT_WIDTH = Kit.CONTENT_WIDTH
local CONTENT_HEIGHT = Kit.CONTENT_HEIGHT
local GAP = Kit.GAP
local GetGlobal = Kit.GetGlobal
local Paint = Kit.Paint
local Duration = Kit.Duration
local Skin = Kit.Skin
local Place = Kit.Place
local NewText = Kit.NewText
local SetText = Kit.SetText
local Show = Kit.Show
local NewPanel = Kit.NewPanel
local NewFrame = Kit.NewFrame
local Scroll = Kit.Scroll
local NewList = Kit.NewList
local FillList = Kit.FillList
local NewButton = Kit.NewButton
local ArmyTab = Kit.ArmyTab

-- Guide -----------------------------------------------------------------------

local Guide = {}
Window.Guide = Guide

-- The game loop for new players, one card per mechanic; the numbers come from
-- the modules that own them.
local function GuideSteps()
  local stock, army, scout, capture = WF.Stock, WF.Army, WF.Scout, WF.Capture
  return {
    { "Gather", "guide.gather", "In a Gold Mine, Forest or Farm, PvP flag on: +" .. stock.GATHER_AMOUNT
      .. " every " .. stock.GATHER_TICK .. "s. Stocks are shared and refill slowly." },
    { "Recruit", "guide.recruit", "Inside your capital, or a Stronghold or War Camp your faction holds, spend resources on units. Reserve: "
      .. army.RESERVE_CAPACITY .. " Unit Size." },
    { "Capture", "guide.capture", "Stay in an enemy or neutral Outpost or War Camp, PvP flag on, until the bar is full."
      .. " War Camps your side holds speed its travel and captures on their continent." },
    { "Garrison", "guide.garrison", "Give units to a place of your faction: they defend it. A gift never comes back." },
    { "Scout", "guide.scout", "Send a " .. army:Name("SCOUT") .. " to an enemy place: your faction sees it for "
      .. math.floor(scout.DISCOVERY / 60) .. " minutes." },
    { "Attack", "guide.attack", "Pick a found target, choose units within your Assault Capacity and send them. They never come back." },
    { "Conquer", "guide.conquer", "Only Strongholds on your faction's front. Take every Outpost of the zone to open a "
      .. math.floor((WF.Front and WF.Front.WINDOW or 10800) / 3600) .. "-hour siege, scout it, then " .. capture.SIEGE_ATTACKERS
      .. " players stand inside. A garrison slows it, never blocks it." },
    { "A living world", "icon.warning", "The war moves as players play; news can arrive late. Optional: the Warfront Companion keeps your map fresher." },
  }
end
Window.GuideSteps = GuideSteps

-- Two Scoreboard-style sub-tabs: the main Guide (a wiki: categories and pages
-- in a contents list, linked pages in a reader, roadmap item 12) and Basics
-- (the game loop cards). The wiki's pages and its home view (BuildHome,
-- UpdateHome) are in modules/main_window_wiki.lua.
Guide.view = "home"
Guide.VIEWS = { { "home", "Guide" }, { "basics", "Basics" } }
Guide.SUBMENU_ALPHA = 0.72

-- A darker field inside a panel, under its texts.
function Guide:Backdrop(frame)
  local background = frame:CreateTexture(nil, "BORDER")
  background:SetTexture("Interface\\Buttons\\WHITE8X8")
  background:SetVertexColor(0.04, 0.04, 0.04, 0.6)
  background:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
  background:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)
  return background
end

function Guide:Build()
  ArmyTab.Backdrop(self)
  local height = CONTENT_HEIGHT - ArmyTab.SHIFT
  self.home = NewFrame(self.frame, CONTENT_WIDTH, height)
  Place(self.home, self.frame, 0, -ArmyTab.SHIFT)
  self.basics = NewFrame(self.frame, CONTENT_WIDTH, height)
  Place(self.basics, self.frame, 0, -ArmyTab.SHIFT)
  local mobile = self.frame.wfMobile
  if mobile then
    mobile.OnWidth(self.frame, function(width)
      mobile.SetWidth(self.home, width)
      mobile.SetWidth(self.basics, width)
    end)
  end
  self:BuildHome(height)
  self:BuildBasics(height)
  local level = (self.frame:GetFrameLevel() or 0) + 6
  local x = 12
  self.switch = {}
  for index = 1, #self.VIEWS do
    local key, title = self.VIEWS[index][1], self.VIEWS[index][2]
    local tab = ArmyTab.New(self, level, key, title)
    tab:SetScript("OnClick", function(b) Guide.view = b.key Guide:Update() end)
    Place(tab, self.frame, x, -ArmyTab.TOP)
    x = x + tab:GetWidth() + 2
    self.switch[key] = tab
  end
  local backHeight = Window.host and ArmyTab.HEIGHT or 16
  self.back = Skin():Button(self.frame, "dark", 56, backHeight, function() self:Back() end)
  self.back:SetFrameLevel(level)
  self.back:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -8,
    -ArmyTab.TOP - (ArmyTab.HEIGHT - backHeight) / 2)
end

function Guide:BuildBasics(height)
  local layout = setmetatable({}, { __index = Guide })
  self.basicsLayout = layout
  local panel = self.basics
  panel.width = panel:GetWidth()
  layout:BuildSheet(panel, height, 0)
  layout.sheet.wfMobile = panel.wfMobile
  self:Backdrop(panel)

  self.cards = {}
  for index = 1, 8 do
    local card = NewFrame(layout.sheet, 1, 1)
    if Window.host then Window.Mobile.Panel(card)
    else Skin():Slice9(card, "panel", 0.25, "BACKGROUND") end
    self:Backdrop(card)
    if index < 8 then
      local ring = Skin():Icon(card, "icon.ring", 22, 22)
      Place(ring, card, 8, -8)
      local number = NewText(card, "GameFontNormalSmall", 8, -12, 22, "CENTER")
      SetText(number, tostring(index))
    end
    card.title = Kit.NewBlock(card, "GameFontNormal", index < 8 and 34 or 10, -12, 1)
    card.picture = Skin():Icon(card, nil, 96, 72)
    card.text = Kit.NewBlock(card, "GameFontHighlightSmall", 10, -108, 1)
    self.cards[index] = card
  end
  if panel.wfMobile then
    panel.wfMobile.OnWidth(panel, function(room)
      layout:ResizeSheet(panel, room)
      if self.steps then self:LayoutBasics() end
    end)
  end
end

function Guide:Update()
  local home = self.view ~= "basics"
  Show(self.home, home)
  Show(self.basics, not home)
  Show(self.back, home)
  for key, tab in pairs(self.switch) do
    tab.selected = key == self.view
    ArmyTab.Paint(tab)
  end
  if home then self:UpdateHome() else self:UpdateBasics() end
end

function Guide:UpdateBasics()
  if not WF.Stock or not WF.Army or not WF.Scout or not WF.Capture then return end
  if self.steps then return end
  self.steps = GuideSteps()
  for index = 1, #self.cards do
    local card, step = self.cards[index], self.steps[index]
    Skin():Apply(card.picture, step[2])
    local piece = Skin():Piece(step[2])
    if piece then
      local scale = math.min(96 / piece.w, 72 / piece.h)
      card.picture:SetWidth(piece.w * scale)
      card.picture:SetHeight(piece.h * scale)
    end
  end
  self:LayoutBasics()
end

function Guide:LayoutBasics()
  local layout = self.basicsLayout
  local columns = self.basics.wfMobile and 2 or 4
  local width = math.floor((layout.sheetWidth - (columns - 1) * GAP) / columns)
  local top = 0
  for first = 1, #self.cards, columns do
    local height = 0
    for column = 0, columns - 1 do
      local index = first + column
      local card, step = self.cards[index], self.steps[index]
      card:SetWidth(width)
      Place(card, layout.sheet, column * (width + GAP), -top)

      Kit.SetRoom(card.title, width - (index < 8 and 44 or 20))
      SetText(card.title, step[1])
      local pictureTop = math.max(32, 18 + card.title.blockHeight)
      card.picture:ClearAllPoints()
      card.picture:SetPoint("TOP", card, "TOP", 0, -pictureTop)

      local bodyTop = pictureTop + 76
      Place(card.text, card, 10, -bodyTop)
      Kit.SetRoom(card.text, width - 20)
      SetText(card.text, step[3])
      height = math.max(height, bodyTop + card.text.blockHeight + 10)
    end
    for index = first, first + columns - 1 do self.cards[index]:SetHeight(height) end
    top = top + height + GAP
  end
  local height = top - GAP
  layout.sheet:SetHeight(height)
  layout.range = math.max(0, height - layout.viewHeight)
  layout:ScrollTo(layout.offset)
end


-- Scoreboard -----------------------------------------------------------------

-- Read-only boards (decisions 0104, 0105, 0109): WF.Scoreboard builds the
-- rows; this page only draws them. Current campaign / History, Players /
-- Guilds, Territory / PvP / War effort; the own row inserted or pinned.
local Ranks = { period = "current", who = "players", board = "territory", sorts = {} }
Window.Ranks = Ranks
-- One filter row (board sub-tabs left, Players/Guilds and Current/History
-- pairs right); sortable column titles are clicked to sort.
-- The page panel starts under the menu tabs like every page; the board panel
-- is nested in it, RANK_INSET_TOP from its top and RANK_INSET from its sides.
-- Board tabs stand on the board panel's top edge, overlapping its rim; the two
-- segmented toggles sit right of them, inside the page panel.
local RANK_INSET_TOP = 27
local RANK_INSET = 5
local RANK_MOBILE_FILTER_TOP, RANK_MOBILE_GROUP_HEIGHT = 2, 63
local RANK_MOBILE_TAB_TOP, RANK_MOBILE_TAB_HEIGHT = 22, 36
local RANK_TAB_MIN = 72
local RANK_TAB_HEIGHT = 24
local RANK_TAB_OVERLAP = 3
local RANK_SEGMENT_HEIGHT = 20
local RANK_HEADER_TOP = -10
local RANK_LIST_TOP = -28
local RANK_BOARD_ICONS = { territory = "scoreboard.icon.territory", pvp = "scoreboard.icon.pvp", effort = "scoreboard.icon.effort" }
local RANK_FOOTER = 34
-- 23 px since 2026-11-16 (22 before; user: the tab fills its full height).
local RANK_ROW = 23
local RANK_SLOTS = 12
-- Scoreboard row texts are this high.
local RANK_TEXT_HEIGHT = 18
-- Rows taken by the pinned own row and its note; the list uses them when it is hidden.
local RANK_PINNED_SLOTS = 2
-- The client has no class and race icons to draw: the name's colour tells the class.
local RANK_NAME_X = 38
local RANK_NAME_WIDTH = 210
-- Faction emblem before the name, larger on mobile's taller rows.
local RANK_EMBLEM = { W = 15, H = 18, GAP = 5, MOBILE = 1.33, Alliance = "badge.alliance", Horde = "badge.horde" }
local RANK_VALUES_X = 252
local RANK_VALUE_WIDTH = 66

-- A faint white band over a rank row, inside its rounded edges.
local function RankTint(row, layer, alpha)
  local tint = row:CreateTexture(nil, layer)
  tint:SetTexture("Interface\\Buttons\\WHITE8X8")
  tint:SetVertexColor(1, 1, 1, alpha)
  tint:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -1)
  tint:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 1)
  return tint
end

local function RankText(parent, template, x, y, width, justify)
  local text = NewText(parent, template, x, y, width, justify)
  text:SetHeight(RANK_TEXT_HEIGHT)
  return text
end

local function RankRow(parent, width, height)
  local row = NewFrame(parent, width, height)
  -- Lit while the cursor is over the row (Ranks:WatchHover).
  row.hover = RankTint(row, "BORDER", Skin().HOVER_ALPHA)
  row.hover:Hide()
  -- Texts and icons are vertically centered in the row.
  local y = -math.floor((height - RANK_TEXT_HEIGHT) / 2)
  row.rank = RankText(row, "GameFontHighlightSmall", 2, y, 30, "RIGHT")
  local scale = row.wfMobile and RANK_EMBLEM.MOBILE or 1
  local emblemWidth, emblemHeight = RANK_EMBLEM.W * scale, RANK_EMBLEM.H * scale
  row.emblem = Skin():Icon(row, nil, emblemWidth, emblemHeight)
  Place(row.emblem, row, RANK_NAME_X, -(height - emblemHeight) / 2)
  row.emblem:Hide()
  -- The name keeps its place without an emblem, so names stay aligned.
  local indent = emblemWidth + RANK_EMBLEM.GAP
  row.name = RankText(row, "GameFontHighlightSmall", RANK_NAME_X + indent, y, RANK_NAME_WIDTH - indent)
  row.values = {}
  for column = 1, 5 do
    row.values[column] = RankText(row, "GameFontHighlightSmall",
      RANK_VALUES_X + (column - 1) * RANK_VALUE_WIDTH, y, RANK_VALUE_WIDTH - 6, "RIGHT")
  end
  if row.wfMobile then
    local mobile = row.wfMobile
    mobile.OnWidth(row, function(room)
      local extra = room - (CONTENT_WIDTH - 2 * RANK_INSET - 12 - Scroll.GUTTER)
      Kit.SetRoom(row.name, RANK_NAME_WIDTH - indent + extra * 0.5)
      local columnWidth = RANK_VALUE_WIDTH + extra * 0.1
      for column, value in ipairs(row.values) do
        Place(value, row, RANK_VALUES_X + extra * 0.5 + (column - 1) * columnWidth, y)
        Kit.SetRoom(value, columnWidth - 6)
      end
    end)
  end
  return row
end

-- The row's own faction, else the one the Players tab knows for that player.
local function FillRankEmblem(emblem, item, who)
  local faction = item.faction
  if not faction and who == "players" and WF.Players and item.name then
    faction = WF.Players:Faction(item.name, WF.Now())
  end
  local piece = RANK_EMBLEM[faction or ""]
  if emblem.piece == piece then return end
  emblem.piece = piece
  if piece then Skin():Apply(emblem, piece) end
  Show(emblem, piece ~= nil)
end

local function FillRankRow(row, item, view, who)
  local board = view.board
  FillRankEmblem(row.emblem, item, who)
  local rank = item.rank and tostring(item.rank) or ""
  SetText(row.rank, item.own and Paint("GOLD", rank) or rank)
  local name = WF.Scoreboard.NameText(item, who)
  if item.own then name = name .. Paint("GOLD", WF.L(" (you)")) end
  if item.share then
    name = name .. Paint("DIM", WF.L(" your part: ") .. WF.Scoreboard.Format({ v = item.share }, "v"))
  end
  if item.plus and item.plus > 0 then
    name = name .. Paint("GOOD", " +" .. WF.Scoreboard.Format({ v = item.plus }, "v") .. WF.L(" this campaign"))
  end
  -- Raw: a player or guild name is never translated.
  SetText(row.name, name, true)
  for column = 1, 5 do
    local spec = board.columns[column]
    local text = ""
    if spec then
      text = item.blank and "-" or WF.Scoreboard.Format(item.columns, spec.key)
      if spec.key == view.rankKey then text = Paint("GOLD", text) end
    end
    SetText(row.values[column], text)
  end
end

-- Board tab look: the selected tab merges into the panel, hover warms the rim.
-- Unselected tab art sits 2 px lower, so its icon and label follow.
local function PaintBoardTab(tab)
  local state = tab.selected and "selected" or (tab.over and "hover" or "normal")
  Skin():SetSlice3(tab.art, "scoreboard.tab." .. state)
  Skin():Color(tab.label, tab.selected and "GOLD" or (tab.over and "WHITE" or "N"))
  local drop = tab.selected and 0 or 2
  Place(tab.icon, tab, 12, -3 - drop)
  tab.label:ClearAllPoints()
  tab.label:SetPoint("LEFT", tab, "LEFT", 33, 1 - drop)
end

local function NewBoardTab(parent, level, key)
  local tab = GetGlobal("CreateFrame")("Button", nil, parent)
  tab:SetHeight(RANK_TAB_HEIGHT)
  tab:SetFrameLevel(level)
  tab.art = Skin():Slice3(tab, "scoreboard.tab.normal", RANK_TAB_HEIGHT, "BACKGROUND")
  tab.icon = Skin():Icon(tab, RANK_BOARD_ICONS[key], 16, 16)
  tab.label = Skin():Text(tab, "GameFontNormal", nil, nil, true)
  tab.label:SetText(WF.L(WF.Scoreboard.BOARDS[key].title))
  -- Sized to its label: icon and left pad 33, right pad 16.
  tab:SetWidth(math.max(RANK_TAB_MIN, math.floor(WF.Text.WidthOf(tab.label) + 0.5) + 49))
  tab:SetScript("OnClick", function() Ranks:Set("board", key) end)
  tab:SetScript("OnEnter", function(b) b.over = true PaintBoardTab(b) end)
  tab:SetScript("OnLeave", function(b) b.over = false PaintBoardTab(b) end)
  PaintBoardTab(tab)
  return tab
end

-- Segmented toggle half: the raised plate marks the chosen half.
local function PaintSegment(half)
  local selected = Ranks[half.field] == half.value
  for _, part in pairs({ half.plate.L, half.plate.M, half.plate.R }) do Show(part, selected) end
  Skin():Color(half.label, selected and "GOLD" or (half.over and "WHITE" or "N"))
end

-- A two-way toggle of `field`: options = { { value, label }, { value, label } }.
-- Both halves share the width of the longer label plus 24.
local function NewSegments(parent, level, field, options)
  local create = GetGlobal("CreateFrame")
  local control = create("Frame", nil, parent)
  control:SetHeight(RANK_SEGMENT_HEIGHT)
  control:SetFrameLevel(level)
  Skin():Slice3(control, "scoreboard.segment.frame", RANK_SEGMENT_HEIGHT, "BACKGROUND")
  control.halves = {}
  local size = 0
  for index = 1, 2 do
    local option = options[index]
    local half = create("Button", nil, control)
    half:SetHeight(RANK_SEGMENT_HEIGHT)
    -- The plate is drawn on the half itself, under its label.
    half.plate = Skin():Slice3(half, index == 1 and "scoreboard.segment.left" or "scoreboard.segment.right",
      RANK_SEGMENT_HEIGHT, "BACKGROUND")
    half.label = Skin():Text(half, "GameFontNormalSmall", "CENTER", nil, true)
    half.label:SetPoint("CENTER", half, "CENTER", 0, 0)
    half.label:SetText(WF.L(option[2]))
    size = math.max(size, math.floor(WF.Text.WidthOf(half.label) + 0.5) + 24)
    half.field, half.value = field, option[1]
    half:SetScript("OnClick", function(b) Ranks:Set(b.field, b.value) end)
    half:SetScript("OnEnter", function(b) b.over = true PaintSegment(b) end)
    half:SetScript("OnLeave", function(b) b.over = false PaintSegment(b) end)
    control.halves[index] = half
  end
  control:SetWidth(2 * size)
  for index = 1, 2 do
    control.halves[index]:SetWidth(size)
    Place(control.halves[index], control, (index - 1) * size, 0)
  end
  -- The divider stays above both plates.
  local top = NewFrame(control, 4, RANK_SEGMENT_HEIGHT)
  top:SetFrameLevel(level + 3)
  Place(top, control, size - 2, 0)
  local divider = Skin():Icon(top, "scoreboard.segment.divider", 4, RANK_SEGMENT_HEIGHT)
  divider:SetPoint("TOPLEFT", top, "TOPLEFT", 0, 0)
  return control
end

function Ranks:BuildMobileFilters(frame, order)
  local mobile, skin = frame.wfMobile, Skin()
  local groups, buttons = {}, {}
  -- The tab face sizes its end caps on the first paint.
  local initialWidth = CONTENT_WIDTH / (#order + 4)
  self.mobileFilters = buttons
  local function Group(title, iconKey)
    local group = NewFrame(frame, 1, RANK_MOBILE_GROUP_HEIGHT)
    mobile.Panel(group)
    local label = skin:Text(group, "GameFontHighlight", "CENTER", nil, true)
    label:SetText(WF.L(title))
    local iconSize, iconGap = 14, 4
    label:SetPoint("TOP", group, "TOP", (iconSize + iconGap) / 2, -5)
    local icon = skin:Icon(group, iconKey, iconSize, iconSize)
    icon:SetPoint("RIGHT", label, "LEFT", -iconGap, 0)
    group.buttons = {}
    groups[#groups + 1] = group
    return group
  end
  local function Choose(button) self:Set(button.field, button.value) end
  local function Filter(group, field, value, caption)
    local button = skin:Button(group, "tab", initialWidth, RANK_MOBILE_TAB_HEIGHT, Choose)
    button.field, button.value, button.caption = field, value, caption
    group.buttons[#group.buttons + 1] = button
    buttons[#buttons + 1] = button
  end
  local warfront = Group("Warfront", "icon.swords")
  for _, key in ipairs(order) do
    Filter(warfront, "board", key, WF.Scoreboard.BOARDS[key].title)
  end
  local social = Group("Social", "icon.unitsize")
  Filter(social, "who", "players", "Players")
  Filter(social, "who", "guilds", "Guilds")
  local activity = Group("Activity", "icon.clock")
  Filter(activity, "period", "current", "Current")
  Filter(activity, "period", "history", "History")
  mobile.OnWidth(frame, function(width)
    local inset, padding, gap, groupGap = 6, 5, 4, 8
    local fixedWidth = 2 * inset + 2 * padding * #groups + (#groups - 1) * groupGap + (#buttons - #groups) * gap
    local buttonWidth = (width - fixedWidth) / #buttons
    local x = inset
    for _, group in ipairs(groups) do
      local groupWidth = 2 * padding + #group.buttons * buttonWidth + (#group.buttons - 1) * gap
      group:SetWidth(groupWidth)
      Place(group, frame, x, -RANK_MOBILE_FILTER_TOP)
      for index, button in ipairs(group.buttons) do
        button:SetWidth(buttonWidth)
        Place(button, group, padding + (index - 1) * (buttonWidth + gap), -RANK_MOBILE_TAB_TOP)
        skin:FitButton(button)
      end
      x = x + groupWidth + groupGap
    end
  end)
end

-- Desktop tabs and toggles belong to the page panel, placed against the board panel.
function Ranks:BuildFilters(frame, panel)
  local order = WF.Scoreboard.BOARD_ORDER
  if Window.host then return self:BuildMobileFilters(frame, order) end
  local level = panel:GetFrameLevel() + 3
  self.boardTabs = {}
  local x = 12
  for index = 1, #order do
    local tab = NewBoardTab(frame, level, order[index])
    Place(tab, panel, x, RANK_TAB_HEIGHT - RANK_TAB_OVERLAP)
    x = x + tab:GetWidth() + 2
    self.boardTabs[order[index]] = tab
  end
  local segmentY = RANK_SEGMENT_HEIGHT + 2
  self.periodToggle = NewSegments(frame, level, "period", { { "current", "Current" }, { "history", "History" } })
  local right = panel.width - 4 - self.periodToggle:GetWidth()
  Place(self.periodToggle, panel, right, segmentY)
  self.whoToggle = NewSegments(frame, level, "who", { { "players", "Players" }, { "guilds", "Guilds" } })
  Place(self.whoToggle, panel, right - 8 - self.whoToggle:GetWidth(), segmentY)
end

function Ranks:RefreshFilters()
  if self.mobileFilters then
    for _,b in ipairs(self.mobileFilters) do
      Skin():SetButton(b,b.caption,true,self[b.field] == b.value)
    end
    return
  end
  for key, tab in pairs(self.boardTabs) do
    if tab.selected ~= (key == self.board) then
      tab.selected = key == self.board
      PaintBoardTab(tab)
    end
  end
  for _, control in ipairs({ self.periodToggle, self.whoToggle }) do
    for index = 1, 2 do PaintSegment(control.halves[index]) end
  end
end

function Ranks:Build()
  if Window.host then
    RANK_INSET_TOP = RANK_MOBILE_FILTER_TOP + RANK_MOBILE_GROUP_HEIGHT + 5
    RANK_LIST_TOP, RANK_HEADER_TOP = -40, -12
    RANK_ROW, RANK_SLOTS = 34, 6
  end
  local frame = self.frame
  local outerHeight = CONTENT_HEIGHT - RANK_FOOTER
  local outer = NewPanel(self, "", 0, 0, CONTENT_WIDTH, outerHeight)
  -- The tabs and toggles say what is shown: no title strips. The list's
  -- "1-14 of 100, scroll" note moves under the list.
  outer.title:GetParent():Hide()
  local height = outerHeight - RANK_INSET_TOP - RANK_INSET
  local panel = Skin():Panel(outer, "", CONTENT_WIDTH - 2 * RANK_INSET, height)
  Place(panel, outer, RANK_INSET, -RANK_INSET_TOP)
  panel.title:GetParent():Hide()
  self.panel = panel
  panel.note = NewText(panel, "GameFontHighlightSmall", panel.width - 212, -(height - 18), 200, "RIGHT")
  self:BuildFilters(outer, panel)
  local width = panel.width - 12
  local header = NewFrame(panel, width, 16)
  Place(header, panel, 6, RANK_HEADER_TOP)
  header.rank = NewText(header, "GameFontNormalSmall", 2, -1, 30, "RIGHT")
  header.name = NewText(header, "GameFontNormalSmall", RANK_NAME_X, -1, RANK_NAME_WIDTH)
  header.values = {}
  header.sorters = {}
  for column = 1, 5 do
    local x = RANK_VALUES_X + (column - 1) * RANK_VALUE_WIDTH
    -- Desktop titles are unconstrained so they can center over the values.
    header.values[column] = NewText(header, "GameFontNormalSmall", x, -1, nil, "CENTER")
    -- Shown over a sortable column title while the board has several sorts.
    local sorter = GetGlobal("CreateFrame")("Button", nil, header)
    sorter:SetWidth(RANK_VALUE_WIDTH - 2)
    sorter:SetHeight(Window.host and 36 or 16)
    Place(sorter, header, x - 2, Window.host and 10 or 0)
    sorter.column = column
    sorter:SetScript("OnClick", function(b) Ranks:SortBy(b.column) end)
    sorter:SetScript("OnEnter", function(b)
      local spec = Ranks.view and Ranks.view.board.columns[b.column]
      if not spec then return end
      GameTooltip:SetOwner(b, "ANCHOR_TOP")
      GameTooltip:AddLine(spec.key == Ranks.view.sortKey and ("Ranked by " .. WF.L(spec.label))
        or ("Click to rank by " .. WF.L(spec.label)), 1, 1, 1)
      if spec.note then GameTooltip:AddLine(spec.note, 0.8, 0.8, 0.8) end
      Window.LocalizeTooltip(GameTooltip)
      GameTooltip:Show()
    end)
    sorter:SetScript("OnLeave", function() GameTooltip:Hide() end)
    sorter:Hide()
    header.sorters[column] = sorter
  end
  SetText(header.rank, "#")
  self.header = header
  self.list = NewList(panel, RANK_SLOTS + RANK_PINNED_SLOTS, RANK_ROW, RANK_LIST_TOP, function(row)
    local inner = RankRow(row, width - Scroll.GUTTER, RANK_ROW - 2)
    Place(inner, row, 0, 0)
    -- Every other row is slightly lighter.
    row.stripe = Skin():RowStripe(inner)
    row.inner = inner
    -- Lit by the list's own hover watcher (NewList).
    row.hover = inner.hover
    if row.wfMobile then
      row.wfMobile.OnWidth(row, function(room) row.wfMobile.SetWidth(inner, room) end)
    end
  end)
  local pinnedTop = RANK_LIST_TOP - RANK_SLOTS * RANK_ROW
  self.pinnedNote = NewText(panel, "GameFontHighlightSmall", 12, pinnedTop - 3, width - 12)
  -- As wide as the list rows above it, left of their scrollbar.
  self.pinned = RankRow(panel, width - Scroll.GUTTER, RANK_ROW - 2)
  Place(self.pinned, panel, 6, pinnedTop - RANK_ROW)
  Skin():RowBackground(self.pinned, RANK_ROW - 2)
  -- The list's rows light through NewList; the pinned own row has its own watcher.
  Window.WatchHover(panel, { self.pinned })
  self.empty = NewText(panel, "GameFontHighlight", 12, -90, width - 12, "CENTER")
  self.subtitle = NewText(frame, "GameFontHighlightSmall", 4, -(outerHeight + 4), CONTENT_WIDTH - 8)
  self.updated = NewText(frame, "GameFontHighlightSmall", 4, -(outerHeight + 18), CONTENT_WIDTH - 8)
  local mobile = frame.wfMobile
  if mobile then
    mobile.OnWidth(outer, function(room)
      panel.width = room - 2 * RANK_INSET
      local innerWidth = panel.width - 12
      local extra = room - CONTENT_WIDTH
      mobile.SetWidth(panel, panel.width)
      mobile.SetWidth(self.pinned, innerWidth - Scroll.GUTTER)
      header:SetWidth(innerWidth)
      Place(panel.note, panel, panel.width - 212, -(height - 18))
      Kit.SetRoom(header.name, RANK_NAME_WIDTH + extra * 0.5)
      local columnWidth = RANK_VALUE_WIDTH + extra * 0.1
      for column, value in ipairs(header.values) do
        local x = RANK_VALUES_X + extra * 0.5 + (column - 1) * columnWidth
        Place(value, header, x, -1)
        Kit.SetRoom(value, columnWidth - 6)
        Place(header.sorters[column], header, x - 2, 10)
        header.sorters[column]:SetWidth(columnWidth - 2)
      end
      Kit.SetRoom(self.pinnedNote, innerWidth - 12)
      Kit.SetRoom(self.empty, innerWidth - 12)
      Kit.SetRoom(self.subtitle, room - 8)
      Kit.SetRoom(self.updated, room - 8)
    end)
  end
end

function Ranks:Set(field, value)
  self[field] = value
  if self.list then self.list.offset = 0 end
  Window:Refresh()
end

-- A click on a sortable column title ranks the board by that column.
function Ranks:SortBy(column)
  local board = WF.Scoreboard.BOARDS[self.board]
  local spec = board and board.columns[column]
  if not spec or not board.sorts[spec.key] then return end
  self.sorts[self.board] = spec.key
  if self.list then self.list.offset = 0 end
  Window:Refresh()
end

local function SortCount(board)
  local count = 0
  for _ in pairs(board.sorts) do count = count + 1 end
  return count
end

function Ranks:Update(now)
  local scoreboard = WF.Scoreboard
  if not scoreboard then return end
  local view = scoreboard:View(self.period, self.who, self.board, self.sorts[self.board])
  self.view = view
  local language = WF.Locale and WF.Locale:Get()
  local width = self.list.panel.width
  local hint = scoreboard.CompanionHint and scoreboard.CompanionHint()
  SetText(self.updated, hint and Paint("GOLD", hint) or Paint("DIM", scoreboard.UpdatedText(view.updated) or ""))
  -- Changes when a new player's faction is learned: an emblem may be missing.
  local factions = WF.Players and WF.Players.savedCount
  if self.drawnView == view and self.drawnOffset == self.list.offset and self.drawnFactions == factions
    and self.drawnLanguage == language and self.drawnWidth == width then return end
  local board = view.board
  self:RefreshFilters()
  SetText(self.header.name, self.who == "guilds" and "Guild" or "Player")
  -- Several sorts: each sortable title is clickable, the ranked one in white.
  local several = SortCount(board) > 1
  for column = 1, 5 do
    local spec = board.columns[column]
    local sortable = several and spec ~= nil and board.sorts[spec.key] ~= nil
    local label = spec and WF.L(spec.label) or ""
    if sortable and spec.key == view.sortKey then label = Paint("WHITE", label) end
    SetText(self.header.values[column], label)
    Show(self.header.sorters[column], sortable)
  end
  local rows, who = view.rows, self.who
  self.list.slots = view.own and RANK_SLOTS or (RANK_SLOTS + RANK_PINNED_SLOTS)
  FillList(self.list, #rows, function(row, item)
    FillRankRow(row.inner, rows[item], view, who)
    Show(row.stripe, item % 2 == 0)
  end)
  if view.own then
    FillRankRow(self.pinned, view.own, view, who)
    self.pinned:Show()
    local note = ""
    if view.outside then
      note = "Outside the top 100 - " .. scoreboard.Format({ v = view.gap }, "v") .. " more to reach the top 100"
    end
    SetText(self.pinnedNote, Paint("DIM", note))
  else
    self.pinned:Hide()
    SetText(self.pinnedNote, "")
  end
  SetText(self.empty, (#rows == 0 and view.empty) and Paint("DIM", "No ranking received yet.") or "")
  if not self.header.wfMobile then self:CenterTitles(view) end
  SetText(self.subtitle, Paint("DIM", board.subtitle))
  -- Decision 0110 § 6: the Companion hint, highlighted, takes the update line.
  self.drawnView, self.drawnOffset = view, self.list.offset
  self.drawnLanguage, self.drawnWidth, self.drawnFactions = language, width, factions
end

-- Each column title is centered over the widest right-aligned value of the
-- whole board (every row and the own row, not only the rows on screen), so
-- scrolling never moves the titles.
function Ranks:CenterTitles(view)
  local format = WF.Scoreboard.Format
  local all = view.rows
  for column = 1, 5 do
    local title = self.header.values[column]
    local spec = view.board.columns[column]
    -- The longest value text is the widest one in the row font.
    local longest = ""
    local function Consider(item)
      local text = item.blank and "-" or format(item.columns, spec.key)
      if string.len(text) > string.len(longest) then longest = text end
    end
    if spec then
      for index = 1, #all do Consider(all[index]) end
      if view.own then Consider(view.own) end
    end
    local widest = 0
    if longest ~= "" then widest = WF.Text.Width(WF.Text.Key("GameFontHighlightSmall"), longest) end
    -- No value: the title stays right-aligned with the column.
    if widest == 0 then widest = WF.Text.WidthOf(title) end
    local right = RANK_VALUES_X + column * RANK_VALUE_WIDTH - 6
    local x = math.floor(right - widest / 2 + 0.5)
    if title.x ~= x then
      title.x = x
      Place(title, self.header, x, -1, "TOP")
    end
  end
end

function Ranks:Summary()
  return ""
end

-- Players ---------------------------------------------------------------------

-- Everyone online with Warfront right now (WF.Players), three names per row.
local Online = {}
Window.Online = Online
local ONLINE_COLUMNS = 3
local ONLINE_FOOTER = 30
-- Where we know a player from, beyond the Warfront channel.
local ONLINE_TAGS = { group = "(group)", guild = "(guild)" }
-- A cell: faction emblem (the map's front emblems), then the name.
-- The emblem (user, 2026-11-24) fills the cell between its borders: cropped
-- to the ink of both 64 x 64 emblems (CROP = left, right, top, bottom px),
-- ICON_H tall and centred on ICON_X, where the first 12-unit emblem sat, so
-- the name keeps its place.
Online.CELL = { ICON_H = 18, ICON_X = 12, CROP = { 11, 53, 6, 58 }, NAME_X = 22, PAD = 6 }
Online.FACTION_ICONS = {
  Alliance = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Front\\FactionAlliance",
  Horde = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Front\\FactionHorde",
}

function Online:Build()
  local height = CONTENT_HEIGHT - (Window.host and 42 or ONLINE_FOOTER)
  local panel = NewPanel(self, "Players Online", 0, 0, CONTENT_WIDTH, height)
  self.panel = panel
  local layout = self.CELL
  local scale = panel.wfMobile and 1.33 or 1
  local cellHeight = 20 * scale
  local iconHeight = layout.ICON_H * scale
  local crop = layout.CROP
  local baseIconWidth = layout.ICON_H * (crop[2] - crop[1]) / (crop[4] - crop[3])
  local iconWidth = baseIconWidth * scale
  local nameX = layout.NAME_X + iconWidth - baseIconWidth
  local cell = math.floor((panel.width - 12 - Scroll.GUTTER) / ONLINE_COLUMNS)
  self.nameRoom = cell - 4 - nameX - layout.PAD
  local listHeight = height - 26
  local trim = panel.wfMobile and panel.wfTrim or 0
  local rowSpacing = panel.wfMobile and 8 or 2
  local slots = math.floor((listHeight - trim) / (cellHeight + rowSpacing))
  self.list = NewList(panel, slots, listHeight / slots, -24, function(row)
    row.cells = {}
    local column = 1
    while column <= ONLINE_COLUMNS do
      local box = NewFrame(row, cell - 4, cellHeight)
      Place(box, row, (column - 1) * cell, 0)
      Skin():RowBackground(box, cellHeight, true)
      row.boxes = row.boxes or {}
      row.boxes[column] = box
      -- A grid of names, not a list: no alternating bands, and only the
      -- name under the cursor lights up (Window.WatchHover, `cellHover`).
      row.hovers = row.hovers or {}
      row.hovers[column] = Skin():RowStripe(box, Skin().HOVER_ALPHA)
      row.cellHover = true
      row.icons = row.icons or {}
      local icon = box:CreateTexture(nil, "OVERLAY")
      icon:SetWidth(iconWidth)
      icon:SetHeight(iconHeight)
      Place(icon, box, layout.ICON_X - baseIconWidth / 2, -(cellHeight - iconHeight) / 2)
      icon:Hide()
      row.icons[column] = icon
      row.cells[column] = NewText(box, "GameFontHighlightSmall", nameX, -4 - (cellHeight - 20) / 2, self.nameRoom)
      column = column + 1
    end
  end, true)
  -- Class and level of the name under the cursor, polled like the hover band
  -- so the cells never take the mouse (wheel scrolling keeps working).
  local tip = NewFrame(panel, 1, 1)
  local wait, shown, shownName = 0, nil, nil
  local function Release()
    local tooltip = GetGlobal("GameTooltip")
    if shown and tooltip then tooltip:Hide() end
    shown, shownName = nil, nil
  end
  tip:SetScript("OnUpdate", function(_, elapsed)
    wait = wait - (elapsed or 0)
    if wait > 0 then return end
    wait = Window.HOVER_PERIOD
    local box, name = Online:CellUnder()
    if box == shown and name == shownName then return end
    Release()
    if box and Online:ShowDetails(box, name) then shown, shownName = box, name end
  end)
  tip:SetScript("OnHide", Release)
  self.empty = NewText(panel, "GameFontHighlight", 12, -48, panel.width - 24, "CENTER")
  -- Turning arrow under "Not connected yet", shown only while waiting.
  self.spinner = Kit.NewSpinner(panel, math.floor((panel.width - 32) / 2), -72)
  self.updated = NewText(self.frame, "GameFontHighlightSmall", 6, -(height + 9), CONTENT_WIDTH - 250)
  self.refresh = NewButton(self.frame, "dark", 100, Window.host and 36 or 24, "Refresh", Window.RefreshPlayers)
  Place(self.refresh, self.frame, CONTENT_WIDTH - 100, -(height + 4))
  -- The Group Finder page (decision 0145).
  self.groups = NewButton(self.frame, "dark", 128, Window.host and 36 or 24, "Group Finder", function() Window:ToggleHidden("groups") end)
  Place(self.groups, self.frame, CONTENT_WIDTH - 234, -(height + 4))
  if panel.wfMobile then
    panel.wfMobile.OnWidth(panel, function(width)
      local columnWidth = (width - 12 - Scroll.GUTTER) / ONLINE_COLUMNS
      self.nameRoom = columnWidth - 4 - nameX - layout.PAD
      for _, row in ipairs(self.list.rows) do
        for column, box in ipairs(row.boxes) do
          box:SetWidth(columnWidth - 4)
          Place(box, row, (column - 1) * columnWidth, 0)
          Kit.SetRoom(row.cells[column], self.nameRoom)
        end
      end
      Kit.SetRoom(self.empty, width - 24)
      Kit.SetRoom(self.updated, width - 250)
      Place(self.spinner, panel, (width - 32) / 2, -72)
      Place(self.refresh, self.frame, width - 100, -(height + 4))
      Place(self.groups, self.frame, width - 234, -(height + 4))
    end)
  end
end

-- The shown name box under the cursor and its player name, or nil.
function Online:CellUnder()
  local list, panel = self.list, self.panel
  if not list or not panel or not (list.clip or panel):IsMouseOver() then return nil end
  for index = 1, #list.rows do
    local row = list.rows[index]
    if row:IsShown() and row.boxes and row:IsMouseOver() then
      for column = 1, #row.boxes do
        local box = row.boxes[column]
        local name = row.names and row.names[column]
        if name and box:IsShown() and box:IsMouseOver() then return box, name end
      end
      return nil
    end
  end
  return nil
end

-- Tooltip over a name: the class in its colour (Players:Details). False when
-- nothing is known about the player.
function Online:ShowDetails(box, name)
  local players, tooltip = WF.Players, GetGlobal("GameTooltip")
  if not players or not tooltip then return false end
  local class, classFile = players:Details(name)
  if not class then return false end
  local colors = GetGlobal("RAID_CLASS_COLORS")
  local color = type(colors) == "table" and colors[classFile] or nil
  tooltip:SetOwner(box, "ANCHOR_TOP")
  tooltip:AddLine(name, 1, 1, 1)
  if type(color) == "table" and type(color.r) == "number" and type(color.g) == "number" and type(color.b) == "number" then
    tooltip:AddLine(class, color.r, color.g, color.b)
  else
    tooltip:AddLine(class, 0.8, 0.8, 0.8)
  end
  tooltip:Show()
  return true
end

function Online:Update(now)
  local players = WF.Players
  if not players then return end
  players:Tick(now)
  local names, me = players.names, players.me
  local count = players.count
  FillList(self.list, math.ceil(count / ONLINE_COLUMNS), function(row, item)
    local column = 1
    while column <= ONLINE_COLUMNS do
      local name = names[(item - 1) * ONLINE_COLUMNS + column]
      row.names = row.names or {}
      row.names[column] = name
      local tag = name and players.tags and players.tags[name]
      local icon = row.icons[column]
      local faction = name and players:Faction(name, now)
      local path = faction and self.FACTION_ICONS[faction]
      if path then
        local crop = self.CELL.CROP
        icon:SetTexture(path)
        icon:SetTexCoord(crop[1] / 64, crop[2] / 64, crop[3] / 64, crop[4] / 64)
        icon:Show()
      else
        icon:Hide()
      end
      if name == me then name = Paint("GOLD", name .. WF.L(" (you)"))
      elseif tag then name = name .. " " .. Paint("DIM", WF.L(ONLINE_TAGS[tag] or "")) end
      SetText(row.cells[column], name or "", true)
      if name then row.boxes[column]:Show() else row.boxes[column]:Hide() end
      column = column + 1
    end
  end)
  SetText(self.panel.title, count > 0 and ("Players Online (" .. count .. ")") or "Players Online")
  local empty = ""
  if count == 0 then
    empty = players.requestedAt and "Looking for players..." or "Not connected yet. Try again in a moment."
  end
  SetText(self.empty, Paint("DIM", empty))
  Show(self.spinner, count == 0 and not players.requestedAt)
  local updated = ""
  if players.updatedAt then
    updated = "Updated " .. Duration(math.max(0, now - players.updatedAt)) .. " ago"
  end
  SetText(self.updated, Paint("DIM", updated))
end

function Online:Summary()
  local count = WF.Players and WF.Players.count or 0
  if count == 1 then return "1 player online" end
  return count .. " players online"
end

Window:AddTab("ranks", "Leaderboard", Ranks)
Window:AddTab("players", "Players", Online, nil, true)
Window:AddTab("guide", "Guide", Guide, nil, true)
