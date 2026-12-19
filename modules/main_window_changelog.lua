local WF = Warfront
local Window = WF.MainWindow
local K = Window.Kit
-- What's new: the release notes of data/changelog.lua on one scrolling page,
-- opened from the version beside the title or in the footer (2026-11-24, user).
local Page = {}
local UI = {
  TOP = 30, PAD = 12, BAR = 6, THUMB_MIN = 12, WHEEL = 40, BULLET = 12,
  VERSION_GAP = 14, SECTION_GAP = 6, AFTER_TITLE = 3, AFTER_LINE = 3,
}

function Page:ScrollTo(offset)
  offset = math.floor((offset or 0) + 0.5)
  if offset > self.range then offset = self.range end
  if offset < 0 then offset = 0 end
  self.offset = offset
  if Window.host then K.Place(self.sheet,self.sheet:GetParent(),0,offset)
  else self.scroll:SetVerticalScroll(offset) end
  local bar, view = self.bar, self.viewHeight
  if self.range <= 0 then
    bar.thumbHeight = nil
    bar.thumb:Hide()
    return
  end
  local thumb = math.max(UI.THUMB_MIN, math.floor(view * view / (view + self.range) + 0.5))
  bar.thumbTop, bar.thumbHeight = math.floor((view - thumb) * offset / self.range + 0.5), thumb
  bar.thumb:ClearAllPoints()
  bar.thumb:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -bar.thumbTop)
  bar.thumb:SetHeight(thumb)
  bar.thumb:Show()
end

-- The scrollbar of the Guide's reader: wheel, click on the track, drag the thumb.
function Page:BuildBar(panel)
  local bar = K.NewFrame(panel, UI.BAR, self.viewHeight)
  K.Place(bar, panel, panel.width - 6 - UI.BAR, -UI.TOP)
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetTexture("Interface\\Buttons\\WHITE8X8")
  track:SetVertexColor(0, 0, 0, 0.35)
  track:SetAllPoints(bar)
  bar.thumb = bar:CreateTexture(nil, "ARTWORK")
  bar.thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
  bar.thumb:SetVertexColor(0.85, 0.7, 0.35, 0.85)
  bar.thumb:SetWidth(UI.BAR)
  bar.thumb:Hide()
  local function Depth()
    local cursor = K.GetGlobal("GetCursorPosition")
    local top = bar:GetTop()
    if type(cursor) ~= "function" or not top then return nil end
    local _, y = cursor()
    return top - y / bar:GetEffectiveScale()
  end
  local function Drag()
    local depth, room = Depth(), self.viewHeight - (bar.thumbHeight or 0)
    if not depth or not bar.thumbHeight or room <= 0 then return end
    self:ScrollTo((depth - bar.grab) / room * self.range)
  end
  bar:EnableMouse(true)
  bar:SetScript("OnMouseDown", function(_, button)
    if button and button ~= "LeftButton" then return end
    local depth = Depth()
    if not depth or not bar.thumbHeight then return end
    local within = depth - bar.thumbTop
    if within >= 0 and within <= bar.thumbHeight then bar.grab = within else bar.grab = bar.thumbHeight / 2 end
    bar:SetScript("OnUpdate", Drag)
    Drag()
  end)
  bar:SetScript("OnMouseUp", function() bar:SetScript("OnUpdate", nil) end)
  bar:SetScript("OnHide", function() bar:SetScript("OnUpdate", nil) end)
  self.bar = bar
end

-- One label per wrapped line, so every height is known at once.
function Page:Render()
  local sheet, y = self.sheet, 0
  local pool = self.pool
  for _, pieces in pairs(pool) do pieces.used = 0 end
  local function Take(kind, create)
    local pieces = pool[kind] or { used = 0 }
    pool[kind] = pieces
    local index = pieces.used + 1
    pieces.used = index
    local piece = pieces[index]
    if not piece then
      piece = create()
      pieces[index] = piece
    end
    piece:ClearAllPoints()
    piece:Show()
    return piece
  end
  local function Add(template, text, x, color)
    template = WF.Text.Key(template)
    local top = y
    local function Label()
      local piece = K.Skin():Text(sheet, template, nil, nil, true)
      if color then K.Skin():Color(piece, color) end
      return piece
    end
    for _, line in ipairs(WF.Text.Split(template, text, self.sheetWidth - x)) do
      local piece = Take(template, Label)
      piece:SetPoint("TOPLEFT", sheet, "TOPLEFT", x, -y)
      piece:SetText(line)
      y = y + WF.Text.LineHeight(template)
    end
    return top
  end
  local function Dot()
    local dot = sheet:CreateTexture(nil, "ARTWORK")
    dot:SetTexture("Interface\\Buttons\\WHITE8X8")
    dot:SetVertexColor(1, 0.82, 0)
    dot:SetWidth(4)
    dot:SetHeight(4)
    return dot
  end
  for index, release in ipairs(WF.Changelog or {}) do
    if index > 1 then y = y + UI.VERSION_GAP end
    Add("GameFontNormal", "v" .. release.version .. "   " .. K.Paint("DIM", release.date), 0)
    for _, section in ipairs(release.sections) do
      y = y + UI.SECTION_GAP
      Add("GameFontNormalSmall", WF.L(section[1]), 0, "WHITE")
      y = y + UI.AFTER_TITLE - UI.AFTER_LINE
      for _, line in ipairs(section[2]) do
        y = y + UI.AFTER_LINE
        local top = Add("GameFontHighlightSmall", WF.L(line), UI.BULLET)
        Take("dot", Dot):SetPoint("TOPLEFT", sheet, "TOPLEFT", 3, -top - 4)
      end
    end
  end
  for _, pieces in pairs(pool) do
    for index = pieces.used + 1, #pieces do pieces[index]:Hide() end
  end
  sheet:SetHeight(math.max(1, y + UI.AFTER_LINE))
  self.range = math.max(0, y + UI.AFTER_LINE - self.viewHeight)
end

function Page:Build()
  local panel = K.NewPanel(self, "What's new", 0, 0, K.CONTENT_WIDTH, K.CONTENT_HEIGHT)
  local create = K.GetGlobal("CreateFrame")
  local width = panel.width - 2 * UI.PAD - UI.BAR - 2
  local scroll = create("ScrollFrame", nil, panel)
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", UI.PAD, -UI.TOP)
  scroll:SetWidth(width)
  scroll:SetHeight(K.CONTENT_HEIGHT - UI.TOP - 10)
  local view = Window.host and Window.Mobile.Reader(self,scroll,width,K.CONTENT_HEIGHT-UI.TOP-10)
  local sheet = create("Frame", nil, view or scroll)
  sheet:SetWidth(width)
  sheet:SetHeight(1)
  if not view then scroll:SetScrollChild(sheet) end
  self.scroll, self.sheet, self.sheetWidth = scroll, sheet, width
  self.viewHeight, self.offset, self.range = K.CONTENT_HEIGHT - UI.TOP - 10, 0, 0
  self.pool = {}
  K.Skin():OnWheel(scroll, function(delta) self:ScrollTo(self.offset - delta * UI.WHEEL) end)
  self:BuildBar(panel)
  if view then
    panel.wfMobile.OnWidth(panel, function(room)
      local sheetWidth = room - 2 * UI.PAD - UI.BAR - 2
      scroll:SetWidth(sheetWidth)
      view:SetWidth(sheetWidth)
      sheet:SetWidth(sheetWidth)
      self.sheetWidth = sheetWidth
      K.Place(self.bar, panel, room - 6 - UI.BAR, -UI.TOP)
      self:Render()
      self:ScrollTo(self.offset)
    end)
  else
    self:Render()
    self:ScrollTo(0)
  end
  -- Opened again: back to the newest version.
  scroll:SetScript("OnShow", function() self:ScrollTo(0) end)
end

function Page:Update() end

-- The hovered version turns to the accent colour; a newer Warfront keeps
-- both red otherwise (decision 0108).
function Window:PaintVersion()
  local notice = WF.Version and WF.Version:Notice()
  local plain = "v" .. tostring(WF.version)
  for _, text in ipairs({ self.versionLabel, self.titleVersion }) do
    local color = text.hovered and "GOLD" or (notice and "BAD")
    K.SetText(text, color and K.Paint(color, plain) or plain)
  end
end

-- A click on a version text opens What's new, a second click goes back.
function Window:BindVersion(text)
  if not text then return end
  local parent = text:GetParent()
  local hit = K.GetGlobal("CreateFrame")("Button", nil, parent)
  hit:SetPoint("TOPLEFT", text, "TOPLEFT", -2, 2)
  hit:SetPoint("BOTTOMRIGHT", text, "BOTTOMRIGHT", 2, -2)
  hit:SetFrameLevel((parent:GetFrameLevel() or 0) + 1)
  hit:SetScript("OnClick", function() Window:ToggleHidden("changelog") end)
  hit:SetScript("OnEnter", function() text.hovered = true; Window:PaintVersion() end)
  hit:SetScript("OnLeave", function() text.hovered = nil; Window:PaintVersion() end)
  text.hit = hit
end

Window:AddTab("changelog", "What's new", Page, nil, true)
