local WF = Warfront
local Window = WF.MainWindow
local K = Window.Kit
local History = WF.AlertHistory
local Journal = { category = "all", items = {} }
local JOURNAL_ICON = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Journal\\JournalTabIcon"

local function Tooltip(row)
  if not row.entry then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  local color = K.Skin().COLORS[row.entry.side] or K.Skin().COLORS.N
  GameTooltip:AddLine(History:Category(row.entry.category), color[1], color[2], color[3])
  GameTooltip:AddLine(row.entry.text, 1, 1, 1, true)
  GameTooltip:AddLine(WF.L("Received: %s", date("%Y-%m-%d %H:%M:%S", row.entry.at)), 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

-- One filter of the Alerts menu. Desktop: a row of the Guide's Contents menu.
-- Mobile keeps its tab button.
local function NewFilter(parent, height, click)
  if Window.host then return K.NewButton(parent, "tab", 116, height, "", click) end
  local row = K.GetGlobal("CreateFrame")("Button", nil, parent)
  row:SetWidth(116)
  row:SetHeight(height)
  K.NavRow(row, height, true)
  row.text = K.NewText(row, "GameFontHighlightSmall", 8, -3, 100)
  row:SetScript("OnClick", click)
  return row
end

function Journal:Build()
  self.filters = {}
  local skin = K.Skin()
  local filters = K.NewPanel(self, "Alerts", 0, 0, 128, K.CONTENT_HEIGHT)
  Window.Guide:Backdrop(filters)
  local step = Window.host and 40 or 22
  for index, category in ipairs(History.categories) do
    local key = category[1]
    local button = NewFilter(filters, Window.host and step - 3 or step - 1, function()
      self.category, self.revision, self.list.offset = key, nil, 0
      self:Update()
    end)
    K.Place(button, filters, 6, -24 - (index - 1) * step)
    self.filters[index] = button
  end
  self.campaigns = K.NewButton(filters, "dark", 116, Window.host and 36 or 24, "Campaigns", function() Window:Select("campaign_history") end)
  K.Place(self.campaigns, filters, 6, -34 - #History.categories * step)
  local panel = K.NewPanel(self, "Journal", 132, 0, K.CONTENT_WIDTH - 132, K.CONTENT_HEIGHT)
  self.emptyIcon = skin:Icon(panel, nil, 30, 30)
  self.emptyIcon:SetTexture(JOURNAL_ICON)
  self.emptyIcon:SetPoint("TOP", panel, "TOP", 0, -37)
  self.empty = K.NewBlock(panel, "GameFontHighlightSmall", 16, -75, panel.width - 32, "CENTER")
  self.list = K.NewList(panel, 7, 54, -30, function(row)
    row.faction = K.Skin():Icon(row, nil, 20, 24)
    K.Place(row.faction, row, 8, -14)
    row.category = K.NewText(row, "GameFontNormalSmall", 36, -4, 192)
    row.age = K.NewText(row, "GameFontHighlightSmall", row:GetWidth() - 150, -4, 142, "RIGHT")
    row.text = K.NewBlock(row, "GameFontHighlightSmall", 36, -22, row:GetWidth() - 44)
    if row.wfMobile then
      row.wfMobile.OnWidth(row, function(width)
        K.Place(row.age, row, width - 150, -4)
        K.SetRoom(row.text, width - 44)
      end)
    end
    row:EnableMouse(true)
    row:SetScript("OnEnter", Tooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnHide", function() if GameTooltip:IsOwned(row) then GameTooltip:Hide() end end)
  end)
  if panel.wfMobile then
    panel.wfMobile.OnWidth(panel, function(width) K.SetRoom(self.empty, width - 32) end)
  end
end

function Journal:Update()
  if self.revision ~= History.revision then
    -- Retain the first visible event while the player reads older entries.
    local offset = math.floor(self.list.offset)
    local fraction = self.list.offset - offset
    local anchor = self.list.offset > 0 and self.items[offset + 1]
    self.items = {}
    for _, entry in ipairs(History:Entries()) do
      if self.category == "all" or entry.category == self.category then
        self.items[#self.items + 1] = entry
        if entry == anchor then self.list.offset = #self.items - 1 + fraction end
      end
    end
    self.revision = History.revision
  end
  local skin = K.Skin()
  for index, button in ipairs(self.filters) do
    local category = History.categories[index]
    local chosen = self.category == category[1]
    if Window.host then
      skin:SetButton(button, category[2], true, chosen)
    else
      K.Show(button.mark, chosen)
      K.SetText(button.text, category[2])
      skin:Color(button.text, chosen and "GOLD" or "WHITE")
    end
  end
  K.SetText(self.empty, "No events to display.")
  local empty = #self.items == 0
  K.Show(self.empty, empty)
  K.Show(self.emptyIcon, empty)
  local now = WF.Epoch()
  K.FillList(self.list, #self.items, function(row, index, inSlot)
    local entry = self.items[index]
    if row.entry ~= entry and GameTooltip:IsOwned(row) then GameTooltip:Hide() end
    row.entry = entry
    local side = (entry.side == "A" or entry.side == "H") and entry.side or "N"
    if side ~= "N" then K.Skin():Apply(row.faction, side == "A" and "badge.alliance" or "badge.horde") end
    K.Show(row.faction, side ~= "N")
    K.Skin():Color(row.category, side)
    K.Skin():Color(row.text, "WHITE")
    K.SetText(row.category, History:Category(entry.category))
    K.SetText(row.age, History:Age(entry.at, now))
    -- Stored text is already localized; do not translate names a second time.
    K.SetText(row.text, entry.text, true)
    if inSlot ~= false then entry.read = true end
  end)
end

function Journal:Summary() return WF.L("%d events", #self.items) end

function Window:BuildJournalButton(parent, x, y)
  self.journal = K.NewButton(parent, "tab", self.JOURNAL_WIDTH, 26, "", function() self:ToggleHidden(self.selected == "campaign_history" and "campaign_history" or "journal") end)
  K.Place(self.journal, parent, x, y)
  self.journal.icon = K.Skin():Icon(self.journal, nil, 19, 19, "ARTWORK")
  self.journal.icon:SetTexture(JOURNAL_ICON)
  self.journal.icon:SetPoint("CENTER", self.journal, "CENTER", 0, -1)
  self.journal.unreadMark = K.NewText(self.journal, "GameFontNormalSmall", self.JOURNAL_WIDTH - 15, 3, 12, "CENTER")
  self.journal.unreadMark:SetText("*")
  local enter, leave = self.journal:GetScript("OnEnter"), self.journal:GetScript("OnLeave")
  self.journal:SetScript("OnEnter", function(button)
    if enter then enter(button) end
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine(WF.L("Journal"), 1, 1, 1)
    GameTooltip:AddLine(WF.L("Recent events, kept between sessions."), 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(WF.L("%d unread events", History:Unread()), 1, 0.82, 0)
    GameTooltip:Show()
  end)
  self.journal:SetScript("OnLeave", function(button)
    if leave then leave(button) end
    GameTooltip:Hide()
  end)
  self:RefreshJournalButton()
end

function Window:RefreshJournalButton()
  if not self.journal then return end
  K.Skin():SetButton(self.journal, self.host and "Journal" or "", true, self.selected == "journal" or self.selected == "campaign_history")
  K.Show(self.journal.unreadMark, History:Unread() > 0)
end

Window:AddTab("journal", "Journal", Journal, nil, true)
