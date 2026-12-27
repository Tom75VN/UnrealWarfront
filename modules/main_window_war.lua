local WF = Warfront
local Window = WF.MainWindow

-- Main window (modules/main_window.lua): the Garrison and War pages.
-- The base file loads first and shares its constants and helpers through
-- Window.Kit. Keep every main_window file far below the 200-local limit.
local Kit = Window.Kit
local CONTENT_WIDTH = Kit.CONTENT_WIDTH
local CONTENT_HEIGHT = Kit.CONTENT_HEIGHT
local GAP = Kit.GAP
local RESOURCE_NAMES = Kit.RESOURCE_NAMES
local Paint = Kit.Paint
local FactionText = Kit.FactionText
local Duration = Kit.Duration
local AreaName = Kit.AreaName
local AreaZone = Kit.AreaZone
local MyFaction = Kit.MyFaction
local OtherFaction = Kit.OtherFaction
local UnitIcon = Kit.UnitIcon
local Skin = Kit.Skin
local Place = Kit.Place
local NewText = Kit.NewText
local SetText = Kit.SetText
local Show = Kit.Show
local NewPanel = Kit.NewPanel
local NewFrame = Kit.NewFrame
local NewList = Kit.NewList
local FillList = Kit.FillList
local NewButton = Kit.NewButton
local SetAction = Kit.SetAction
local Collect = Kit.Collect
local PlayerDistanceContext = Kit.PlayerDistanceContext
local SortByPlayerDistance = Kit.SortByPlayerDistance
local ArmyTab = Kit.ArmyTab
local ArmySwitch = Kit.ArmySwitch
local RefreshArmySwitch = Kit.RefreshArmySwitch

-- Confirmation strip (user, 2026-11-20): a dark fill inside the chamfered
-- gold section frame of the Territory front boxes (WFSectionBorder, nine-slice
-- of 16 / 128 drawn with 6 px corners). `back`, when given, is the plain
-- strip the frame replaces while hidden.
local GoldNotice = {
  TEXTURE = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Border\\WFSectionBorder",
  SLICE = 16 / 128, CORNER = 6,
}

function GoldNotice.New(frame, back)
  local c, u = GoldNotice.CORNER, GoldNotice.SLICE
  local fill = frame:CreateTexture(nil, "BACKGROUND")
  fill:SetTexture("Interface\\Buttons\\WHITE8X8")
  fill:SetVertexColor(0.07, 0.085, 0.095, 1)
  fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -2)
  fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
  local box = { back = back, pieces = { fill } }
  -- Per column / row: offset and frame side of the piece's two edges.
  local xL, sL, xR, sR = { 0, c, -c }, { "LEFT", "LEFT", "RIGHT" }, { c, -c, 0 }, { "LEFT", "RIGHT", "RIGHT" }
  local yT, vT, yB, vB = { 0, -c, c }, { "TOP", "TOP", "BOTTOM" }, { -c, c, 0 }, { "TOP", "BOTTOM", "BOTTOM" }
  local uv = { 0, u, 1 - u, 1 }
  for row = 1, 3 do
    for column = 1, 3 do
      if row ~= 2 or column ~= 2 then
        local piece = frame:CreateTexture(nil, "BORDER")
        piece:SetTexture(GoldNotice.TEXTURE)
        piece:SetTexCoord(uv[column], uv[column + 1], uv[row], uv[row + 1])
        piece:SetPoint("TOPLEFT", frame, vT[row] .. sL[column], xL[column], yT[row])
        piece:SetPoint("BOTTOMRIGHT", frame, vB[row] .. sR[column], xR[column], yB[row])
        box.pieces[#box.pieces + 1] = piece
      end
    end
  end
  return box
end

function GoldNotice.Show(box, gold)
  for _, piece in ipairs(box.pieces) do
    if gold then piece:Show() else piece:Hide() end
  end
  if box.back then
    for _, key in ipairs({ "L", "M", "R" }) do
      if gold then box.back[key]:Hide() else box.back[key]:Show() end
    end
  end
end

-- Garrison --------------------------------------------------------------------

local Garrison = {}
Window.Garrison = Garrison

-- The Garrison tab only opens while the player stands in an Outpost or a
-- Settlement.
function Window.InGarrison()
  local area = WF.Presence and WF.Presence.current
  return area ~= nil and WF.Garrison ~= nil and WF.Garrison:Area(area.id) ~= nil
end

function Garrison:Build()
  ArmyTab.Backdrop(self)
  local panel = NewPanel(self, "Garrison", 0, 0, CONTENT_WIDTH, 64)
  local mobile = panel.wfMobile
  local header = panel
  self.icon = Skin():Icon(panel, nil, 40, 40)
  Place(self.icon, panel, 8, -22)
  SetText(NewText(panel, "GameFontDisableSmall", 56, -24, 60), "Held by")
  self.badge = Skin():Icon(panel, nil, 14, 16)
  Place(self.badge, panel, 56, -40)
  self.owner = NewText(panel, "GameFontHighlight", 74, -41, 120)
  local columns = { { "Level", 236 }, { "Garrison", 336 }, { "Capture time", 486 } }
  self.columns = {}
  local index = 1
  while index <= 3 do
    local label = NewText(panel, "GameFontDisableSmall", columns[index][2], -24, 140)
    SetText(label, columns[index][1])
    self.columns[index] = NewText(panel, "GameFontHighlight", columns[index][2], -41, 140)
    if mobile then
      local value, x, share = self.columns[index], columns[index][2], index / 3
      mobile.OnWidth(panel, function(width)
        local left = x + (width - CONTENT_WIDTH) * share
        Place(label, header, left, -24)
        Place(value, header, left, -41)
      end)
    end
    index = index + 1
  end
  self.header = panel
  ArmySwitch(self, panel)

  local notice = NewFrame(self.frame, CONTENT_WIDTH, 26)
  Place(notice, self.frame, 0, -66 - ArmyTab.SHIFT)
  self.noticeBack = GoldNotice.New(notice, Skin():Slice3(notice, "row", 26, "BACKGROUND"))
  GoldNotice.Show(self.noticeBack, false)
  self.noticeText = NewText(notice, "GameFontHighlightSmall", 24, -7, 430)
  -- The pledge basket as pictures with counts (user, 2026-11-20): "Give",
  -- then one icon and count per kind (unit order, then gold and wood). No
  -- "? Irreversible." tail (user): the War Chest line already says it.
  self.give = NewText(notice, "GameFontHighlightSmall", 24, -7, 90)
  self.picks = {}
  index = 1
  while index <= 5 do
    self.picks[index] = { icon = Skin():Icon(notice, nil, 16, 16),
      text = NewText(notice, "GameFontHighlightSmall", 0, -7, 44) }
    index = index + 1
  end
  self.yes = NewButton(notice, "red", 56, 22, "Yes", Window.Pledge)
  Place(self.yes, notice, 470, -2)
  self.no = NewButton(notice, "dark", 56, 22, "No", Window.CancelPledge)
  Place(self.no, notice, 530, -2)
  if Window.host then
    self.yes:SetHitRectInsets(0,0,-7,-7)
    self.no:SetHitRectInsets(0,0,-7,-7)
    mobile.OnWidth(self.frame, function(width)
      notice:SetWidth(width)
      Place(self.yes, notice, width - 138, -2)
      Place(self.no, notice, width - 78, -2)
      Kit.SetRoom(self.noticeText, width - 178)
    end)
  end
  self.notice = notice

  panel = NewPanel(self, "Current Situation", 0, -94, CONTENT_WIDTH, 118)
  self.strips = {}
  local kinds = { { "strip.red", "icon.swords" }, { "strip.blue", "icon.shield" }, { "strip.gold", "icon.hourglass" } }
  index = 1
  while index <= 3 do
    local strip = NewFrame(panel, CONTENT_WIDTH - 12, 22)
    Place(strip, panel, 6, -24 - (index - 1) * 23)
    Skin():Slice3(strip, kinds[index][1], 22, "BACKGROUND")
    strip.icon = Skin():Icon(strip, kinds[index][2], 18, 18)
    Place(strip.icon, strip, 14, -2)
    strip.text = NewText(strip, "GameFontHighlight", 40, -4, 330)
    strip.right = NewText(strip, "GameFontHighlight", 380, -4, 200, "RIGHT")
    if mobile then
      mobile.OnWidth(panel, function(width)
        strip:SetWidth(width - 12)
        Kit.SetRoom(strip.text, width - 278)
        Place(strip.right, strip, width - 228, -4)
      end)
    end
    self.strips[index] = strip
    index = index + 1
  end
  self.calm = NewText(panel, "GameFontHighlightSmall", 14, -28, CONTENT_WIDTH - 30)
  local lock = Skin():Icon(panel, "icon.lock", 15, 18)
  Place(lock, panel, 12, -95)
  self.reinforce = NewText(panel, "GameFontHighlight", 34, -97, 180)
  self.reinforceWhy = NewText(panel, "GameFontHighlightSmall", 200, -98, 390)
  if mobile then
    mobile.OnWidth(panel, function(width)
      Kit.SetRoom(self.calm, width - 30)
      Kit.SetRoom(self.reinforceWhy, width - 218)
    end)
  end

  -- Cells 66 px high (2026-11-16, user: the tab fills its full height; 54,
  -- then 46 before), their contents in a 54 px box centred in the cell.
  panel = NewPanel(self, "Garrison Units", 0, -216, CONTENT_WIDTH, 96)
  self.unitsPanel = panel
  self.units = {}
  index = 1
  local cellWidth = math.floor((CONTENT_WIDTH - 12) / 3) - 4
  while index <= 3 do
    local row = NewFrame(panel, cellWidth, 66)
    Place(row, panel, 6 + (index - 1) * (cellWidth + 6), -24)
    Skin():RowBackground(row, 66)
    row.hover = Skin():RowStripe(row, Skin().HOVER_ALPHA)
    local box = NewFrame(row, cellWidth, 54)
    Place(box, row, 0, -6)
    -- The Army tab's framed portrait with the reserve on its corner (user,
    -- 2026-11-20: a "you have" line overlapped the buttons); dark buttons.
    row.portrait = Skin():Icon(box, nil, 40, 40, "ARTWORK")
    Place(row.portrait, box, 8, -7)
    Place(Skin():Icon(box, "portrait", 48, 48, "OVERLAY"), box, 4, -3)
    local badge = NewFrame(box, 40, 40)
    Place(badge, box, 8, -7)
    row.have = badge:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    row.have:SetPoint("BOTTOMRIGHT", badge, "BOTTOMRIGHT", -1, 2)
    row.name = NewText(box, "GameFontHighlight", 58, -9, cellWidth - 62)
    row.count = NewText(box, "GameFontHighlight", 58, -31, cellWidth - 136)
    local h = Window.host and 36 or 20
    row.one = NewButton(box, "dark", 36, h, "+1")
    Place(row.one, box, cellWidth - 78, h / 2 - 38)
    row.five = NewButton(box, "dark", 36, h, "+5")
    Place(row.five, box, cellWidth - 40, h / 2 - 38)
    if mobile then
      local column = index - 1
      local unitsPanel = panel
      mobile.OnWidth(unitsPanel, function(width)
        local room = (width - 24) / 3
        Place(row, unitsPanel, 6 + column * (room + 6), -24)
        row:SetWidth(room)
        box:SetWidth(room)
        Kit.SetRoom(row.name, room - 62)
        Kit.SetRoom(row.count, room - 136)
        Place(row.one, box, room - 78, h / 2 - 38)
        Place(row.five, box, room - 40, h / 2 - 38)
      end)
    end
    self.units[index] = row
    index = index + 1
  end
  Window.WatchHover(panel, self.units)

  -- 12 px lower, its lines spread over the gain (2026-11-16, user: full height).
  panel = NewPanel(self, "War Chest", 0, -316, CONTENT_WIDTH, CONTENT_HEIGHT - ArmyTab.SHIFT - 316)
  self.chestPanel = panel
  self.chest = {}
  local kindsChest = { { "gold", 100, 500 }, { "wood", 50, 100 } }
  local width = math.floor((CONTENT_WIDTH - 12) / 2)
  index = 1
  while index <= 2 do
    local cell = NewFrame(panel, width, 30)
    Place(cell, panel, 6 + (index - 1) * width, -25)
    cell.icon = Skin():Icon(cell, "icon." .. kindsChest[index][1], 26, 26)
    Place(cell.icon, cell, 4, -2)
    -- The wallet on the icon's corner, as the reserve on unit portraits.
    local badge = NewFrame(cell, 26, 26)
    Place(badge, cell, 4, -2)
    cell.have = badge:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    cell.have:SetPoint("BOTTOMRIGHT", badge, "BOTTOMRIGHT", 3, -2)
    cell.value = NewText(cell, "GameFontHighlightSmall", 36, -2, 150)
    local colour = kindsChest[index][1] == "gold" and "gold" or "brown"
    cell.bar = Skin():Bar(cell, 150, 10, colour)
    Place(cell.bar, cell, 34, -17)
    -- The basket's share, a lighter segment after the War Chest's fill.
    cell.ghost = WF.Gauge.New(cell.bar, cell.bar.faces[colour], "ARTWORK", nil, 0.45)
    cell.ghost:Hide()
    local h = Window.host and 36 or 20
    cell.small = NewButton(cell, "dark", 52, h, "+" .. kindsChest[index][2])
    Place(cell.small, cell, 190, h / 2 - 15)
    cell.large = NewButton(cell, "dark", 52, h, "+" .. kindsChest[index][3])
    Place(cell.large, cell, 244, h / 2 - 15)
    if mobile then
      local column = index - 1
      local chestPanel = panel
      mobile.OnWidth(chestPanel, function(panelWidth)
        local room = (panelWidth - 12) / 2
        Place(cell, chestPanel, 6 + column * room, -25)
        cell:SetWidth(room)
        Place(cell.small, cell, room - 108, h / 2 - 15)
        Place(cell.large, cell, room - 54, h / 2 - 15)
      end)
    end
    cell.kind, cell.smallCount, cell.largeCount = kindsChest[index][1], kindsChest[index][2], kindsChest[index][3]
    self.chest[index] = cell
    index = index + 1
  end
  -- 4 px higher since the sub-tabs moved down (2026-11-16): the panel is 6 px shorter.
  self.nextLevel = NewText(panel, "GameFontHighlightSmall", 12, -60, CONTENT_WIDTH - 24)
  local pouch = Skin():Icon(panel, "icon.pouch", 20, 20)
  Place(pouch, panel, 10, Window.host and -72 or -82)
  self.effort = NewText(panel, "GameFontHighlightSmall", 36, Window.host and -74 or -84, CONTENT_WIDTH - 50)
  if mobile then
    mobile.OnWidth(panel, function(room)
      Kit.SetRoom(self.nextLevel, room - 24)
      Kit.SetRoom(self.effort, room - 50)
    end)
  end
end

function Garrison:Update(now)
  RefreshArmySwitch(self)
  local garrison = WF.Garrison
  local area = WF.Presence and WF.Presence.current
  local view = garrison and area and garrison:View(area.id, now)
  if not view then
    SetText(self.header.title, "Garrison")
    SetText(self.owner, Paint("DIM", "Stand in an Outpost or a Stronghold to see its garrison"))
    return
  end
  local mine = MyFaction()
  SetText(self.header.title, AreaName(view.area) .. "  " .. AreaZone(view.area))
  Window.SetPoiIcon(self.icon, view.area, view.owner)
  Skin():Apply(self.badge, view.owner == "A" and "badge.alliance" or view.owner == "H" and "badge.horde" or "badge.neutral")
  SetText(self.owner, FactionText(view.owner))
  SetText(self.columns[1], view.settlement and (view.level .. " / 3") or Paint("DIM", "-"))
  -- The pledge basket of this place (Window.confirm): a green "+N" after
  -- every number it would change (user, 2026-11-20).
  local confirm = Window.confirm
  if confirm and confirm.id ~= view.id then confirm = nil end
  local size, during = confirm and Window.PledgeSize(confirm) or 0, WF.Capture and WF.Capture.DurationFor
  local added = 0
  if size > 0 and during and view.captureDuration and view.used + size <= view.capacity then
    added = during(view.area, view.used + size, view.capacity) - view.captureDuration
  end
  SetText(self.columns[2], view.used .. (size > 0 and Paint("GOOD", " +" .. size) or "") .. " / " .. view.capacity
    .. Paint("DIM", " Unit Size") .. (view.used >= view.capacity and Paint("BAD", " full") or ""))
  SetText(self.columns[3], view.captureDuration and (Duration(view.captureDuration)
    .. (added > 0 and Paint("GOOD", " +" .. Duration(added)) or "")) or Paint("DIM", "-"))

  -- Confirmation, pending pledge or nothing.
  local pending = garrison:Pending()
  local items = confirm and Window.PledgeItems(confirm) or {}
  Show(self.noticeText, not confirm)
  Show(self.give, confirm)
  local x = 24
  if confirm then
    SetText(self.give, Paint("GOLD", "Give "))
    x = x + WF.Text.WidthOf(self.give) + 2
  end
  for index = 1, #self.picks do
    local pick, item = self.picks[index], items[index]
    Show(pick.icon, item)
    Show(pick.text, item)
    if item then
      if WF.Army and WF.Army.UNITS and WF.Army.UNITS[item.kind] then
        UnitIcon(pick.icon, item.kind, view.owner == "H" and "H" or view.owner == "A" and "A" or mine)
      else
        Skin():Apply(pick.icon, "icon." .. item.kind)
      end
      Place(pick.icon, self.notice, x, -5)
      SetText(pick.text, Paint("GOLD", item.count))
      Place(pick.text, self.notice, x + 18, -7)
      x = x + 18 + WF.Text.WidthOf(pick.text) + 8
    end
  end
  if confirm then
    GoldNotice.Show(self.noticeBack, true)
    self.yes:Show()
    self.no:Show()
  elseif pending and pending.id == view.id then
    GoldNotice.Show(self.noticeBack, true)
    SetText(self.noticeText, Paint("DIM", "Waiting for the garrison keeper to accept " .. pending.count .. " "
      .. garrison:Name(pending.kind, pending.owner)))
    self.yes:Hide()
    self.no:Hide()
  else
    GoldNotice.Show(self.noticeBack, false)
    SetText(self.noticeText, Paint("DIM", "Garrison data: " .. view.source .. "."))
    self.yes:Hide()
    self.no:Hide()
  end

  -- Armies on their way and the post-combat lock (modules/attack.lua).
  local attack = WF.Attack
  local threat = attack and attack:TooltipInfo(view.id, now)
  local shown = 0
  local strip = self.strips[1]
  if threat and threat.enemy then
    shown = shown + 1
    SetText(strip.text, Paint("BAD", "Enemy army on its way"))
    SetText(strip.right, Paint("BAD", "Arrives in " .. Duration(threat.enemy)))
  end
  Show(strip, threat and threat.enemy)
  strip = self.strips[2]
  if threat and threat.allied then
    shown = shown + 1
    SetText(strip.text, Paint("A", "Allied army on its way"))
    SetText(strip.right, Paint("GOOD", "Arrives in " .. Duration(threat.allied.left)))
  end
  Show(strip, threat and threat.allied)
  strip = self.strips[3]
  if threat and threat.pending then
    shown = shown + 1
    SetText(strip.text, Paint("GOLD", "A battle here is waiting to be resolved"))
    SetText(strip.right, "")
  end
  Show(strip, threat and threat.pending)
  SetText(self.calm, shown == 0 and Paint("DIM", "No army on its way and no battle waiting here.") or "")
  local frozen = attack and attack:Freeze(view.id, now)
  -- Attackers inside a Settlement under siege block units too (decision 0082).
  if not frozen and WF.Garrison and WF.Garrison.SiegePressure and view.owner then
    frozen = WF.Garrison:SiegePressure(view.id, view.owner, now)
  end
  SetText(self.reinforce, "Reinforcements: " .. (frozen and Paint("BAD", WF.L("blocked")) or Paint("GOOD", WF.L("allowed"))))
  SetText(self.reinforceWhy, frozen and Paint("BAD", frozen) or "")

  local closed = garrison:Closed(view.area, now)
  local reserve = WF.Army and WF.Army:Reserve()
  local wallet = WF.Economy and WF.Economy:Wallet()
  SetText(self.unitsPanel.note, view.used .. " / " .. view.capacity .. " Unit Size   Defense " .. view.defense)
  local index = 1
  for index = 1, #self.units do
    local row = self.units[index]
    local key = garrison.UNIT_ORDER[index]
    UnitIcon(row.portrait, key, view.owner == "H" and "H" or view.owner == "A" and "A" or mine)
    SetText(row.name, garrison:Name(key, view.owner))
    local picked = confirm and confirm.items[key] or 0
    SetText(row.count, "x" .. view[key] .. (picked > 0 and Paint("GOOD", " +" .. picked) or ""))
    -- What stays in the reserve once the basket is given.
    SetText(row.have, reserve and (picked > 0 and Paint("GOLD", reserve[key] - picked) or tostring(reserve[key])) or "")
    local open = not closed and not frozen
    Show(row.one, open)
    Show(row.five, open)
    SetAction(row.one, "+1", open and Window.AskPledge or nil, key, 1)
    SetAction(row.five, "+5", open and Window.AskPledge or nil, key, 5)
  end

  SetText(self.chestPanel.title, view.settlement and "War Chest" or "War Effort")
  index = 1
  while index <= 2 do
    local cell = self.chest[index]
    if view.settlement then
      local value, goal = view[cell.kind], cell.kind == "gold" and view.nextGold or view.nextWood
      local picked = confirm and confirm.items[cell.kind] or 0
      SetText(cell.value, RESOURCE_NAMES[cell.kind] .. "  " .. value .. (picked > 0 and Paint("GOOD", " +" .. picked) or "")
        .. (goal and (" / " .. goal) or ""))
      SetText(cell.have, wallet and (picked > 0 and Paint("GOLD", wallet[cell.kind] - picked)
        or tostring(wallet[cell.kind])) or "")
      local filled = goal and goal > 0 and math.min(value / goal, 1) or 1
      Skin():SetBar(cell.bar, filled, cell.kind == "gold" and "gold" or "brown")
      local extra = goal and goal > 0 and math.min((value + picked) / goal, 1) - filled or 0
      if extra > 0 then
        local bar = cell.bar
        cell.ghost:Size(bar.inner * extra, bar.depth)
        cell.ghost.area:ClearAllPoints()
        cell.ghost.area:SetPoint("TOPLEFT", bar, "TOPLEFT", bar.edge + bar.inner * filled, -bar.inset)
      end
      Show(cell.ghost, extra > 0)
      Show(cell.small, not closed)
      Show(cell.large, not closed)
      -- Greyed once the basket reaches the next level's goal (Window:AskPledge caps it).
      local room = not goal or value + picked < goal
      SetAction(cell.small, "+" .. cell.smallCount, not closed and Window.AskPledge or nil, cell.kind, cell.smallCount, room)
      SetAction(cell.large, "+" .. cell.largeCount, not closed and Window.AskPledge or nil, cell.kind, cell.largeCount, room)
      cell:Show()
    else
      cell:Hide()
    end
    index = index + 1
  end
  if not view.settlement then
    SetText(self.nextLevel, Paint("DIM", "Only Strongholds take gold and wood, to reach levels 2 and 3."))
  elseif view.nextGold then
    SetText(self.nextLevel, Paint("DIM", "Level " .. (view.level + 1) .. " once both are reached: garrison capacity "
      .. view.nextCapacity))
  else
    SetText(self.nextLevel, Paint("GOOD", "Maximum level reached"))
  end
  if closed then
    SetText(self.effort, Paint("BAD", "Closed: ") .. closed)
  else
    SetText(self.effort, Paint("GOOD", "Open: ") .. "what you give can never be taken back")
  end
end

function Garrison:Summary()
  local last = WF.Garrison and WF.Garrison.last
  if last then return Paint(last.ok and "GOOD" or "BAD", last.text) end
  return ""
end

-- War -------------------------------------------------------------------------

local War = {}
Window.War = War

-- The attack being built (target POI and unit counts f, r, m): local until
-- the player confirms Send, then WF.Attack:Launch takes it as /wf attack does.
Window.army = { f = 0, r = 0, m = 0 }

local function Arrives(r, now)
  local left = r.depart + r.dur - now
  if left > 0 then return "Arrives in " .. Duration(left) end
  return "Battle pending"
end

local function Progress(r, now)
  if not r.dur or r.dur <= 0 then return 1 end
  return (now - r.depart) / r.dur
end

local AttackHeader = {}

function AttackHeader.Build(builder, inset, gap, OnWidth)
  local atlas = WF.UIAtlas
  local page, unit = #atlas.pages + 1, atlas.page / 128
  atlas.pages[page] = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Atlas\\WFAttackHeader"
  atlas.pieces["attack.origin"] = { p = page, x = 4 * unit, y = 4 * unit, w = 64 * unit, h = 40 * unit,
    insets = { 12 * unit, 12 * unit, 0, 0 } }
  atlas.pieces["attack.target"] = { p = page, x = 4 * unit, y = 48 * unit, w = 64 * unit, h = 40 * unit,
    insets = { 12 * unit, 12 * unit, 0, 0 } }
  atlas.pieces["attack.info"] = { p = page, x = 4 * unit, y = 92 * unit, w = 24 * unit, h = 24 * unit }

  local height, capacityWidth = 38, 184
  local capacity = NewFrame(builder, capacityWidth, height)
  Place(capacity, builder, inset, -27)
  local swords = Skin():Icon(capacity, "icon.swords", 24, 24)
  Place(swords, capacity, 6, -7)
  local label = NewText(capacity, "GameFontHighlight", 36, -3, 104)
  Window.Mobile.Size(label, 12)
  SetText(label, "Assault Capacity")
  local count = NewText(capacity, "GameFontHighlight", 140, -3, 39, "RIGHT")
  Window.Mobile.Size(count, 12)
  local bar = Skin():Bar(capacity, 143, 9, "gold")
  Place(bar, capacity, 36, -23)

  local cardLeft = inset + capacityWidth + gap
  local function Card(offset, art, icon, prompt, selected, copy, red, green, blue)
    local card = NewFrame(builder, (CONTENT_WIDTH - cardLeft - gap - inset) / 2, height)
    Skin():Slice3(card, art, height, "BACKGROUND")
    card.icon = Skin():Icon(card, icon, 20, 20)
    Place(card.icon, card, 9, -6)
    card.idleIcon, card.prompt, card.selected = icon, prompt, selected
    card.hint, card.hintMore = string.match(WF.L(copy), "^(.-)\n(.*)$")
    card.title = NewText(card, "GameFontHighlight", 37, -1)
    Window.Mobile.Size(card.title, 11)
    card.title:SetTextColor(red, green, blue)
    card.line = NewText(card, "GameFontHighlightSmall", 37, -15)
    card.more = NewText(card, "GameFontHighlightSmall", 37, -25)
    for _, line in ipairs({ card.line, card.more }) do
      Window.Mobile.Size(line, 9)
      line:SetHeight(10)
      line:SetTextColor(0.82, 0.84, 0.85)
    end
    OnWidth(builder, function(width)
      local room = (width - cardLeft - gap - inset) / 2
      Place(card, builder, cardLeft + offset * (room + gap), -27)
      card:SetWidth(room)
      Kit.SetRoom(card.title, room - 44)
      Kit.SetRoom(card.line, room - 44)
      Kit.SetRoom(card.more, room - 44)
    end)
    return card
  end

  return {
    count = count,
    bar = bar,
    origin = Card(0, "attack.origin", "icon.warning", "Choose starting point", "Starting point",
      "Leave from inside your capital, a friendly\nOutpost, or a Stronghold.", 1, 0.86, 0.34),
    target = Card(1, "attack.target", "attack.info", "Select a target below", "Your target",
      "Pick an enemy target in Enemy Targets.\nSee Stronghold Sieges for siege status.", 0.84, 0.94, 1),
  }
end

function AttackHeader.Place(card, area, owner)
  SetText(card.title, area and card.selected or card.prompt)
  SetText(card.line, area and AreaName(area) or card.hint, true)
  SetText(card.more, not area and card.hintMore or "", true)
  if area then Window.SetPoiIcon(card.icon, area, owner)
  elseif card.area then Skin():Apply(card.icon, card.idleIcon) end
  card.area = area
end

local function SetSendButton(page, enabled)
  local send = page.send
  if send.enabled ~= enabled then
    for _, part in ipairs({ "L", "M", "R" }) do
      Show(send.face[part], enabled)
      Show(page.sendDisabled[part], not enabled)
    end
    local tone = enabled and 1 or 0.55
    page.sendIcon:SetVertexColor(tone, tone, tone)
  end
  Skin():SetButton(send, "Send", enabled)
end

function War:BuildActions(builder, inset, top, height, OnWidth)
  local atlas = WF.UIAtlas
  local page, unit = #atlas.pages + 1, atlas.page / 128
  atlas.pages[page] = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Atlas\\WFAttackControls"
  atlas.pieces["attack.send.disabled"] = { p = page, x = 4 * unit, y = 2 * unit, w = 64 * unit, h = 34 * unit,
    insets = { 12 * unit, 12 * unit, 0, 0 } }
  atlas.pieces["attack.travel"] = { p = page, x = 4 * unit, y = 38 * unit, w = 24 * unit, h = 24 * unit }
  atlas.pieces["attack.reticle"] = { p = page, x = 32 * unit, y = 38 * unit, w = 24 * unit, h = 24 * unit }
  atlas.pieces["attack.send"] = { p = page, x = 60 * unit, y = 38 * unit, w = 24 * unit, h = 24 * unit }

  local actions = NewFrame(builder, CONTENT_WIDTH - 2 * inset, height)
  Place(actions, builder, inset, -top)
  self.actions = actions
  local summary = NewFrame(actions, 230, height)
  local targetCard = NewFrame(actions, 350, height)
  Place(summary, actions, 0, 0)
  Skin():RowBackground(summary, height)
  Skin():RowBackground(targetCard, height)

  local lineTop = (14 - height) / 2
  local armyIcon = Skin():Icon(summary, "icon.unitsize", 14, 12)
  Place(armyIcon, summary, 8, (12 - height) / 2)
  self.size = NewText(summary, "GameFontHighlightSmall", 30, lineTop)
  Window.Mobile.Size(self.size, 11)
  local divider = Skin():Icon(summary, "divider.v", 1, 16)
  local travelIcon = Skin():Icon(summary, "attack.travel", 14, 14)
  self.travel = NewText(summary, "GameFontHighlightSmall", 0, lineTop)
  Window.Mobile.Size(self.travel, 11)

  local targetIcon = Skin():Icon(targetCard, "attack.reticle", 14, 14)
  Place(targetIcon, targetCard, 8, lineTop)
  self.actionTarget = NewText(targetCard, "GameFontHighlightSmall", 27, lineTop)
  Window.Mobile.Size(self.actionTarget, 11)
  self.reason = NewText(targetCard, "GameFontHighlightSmall", 27, (26 - height) / 2 - 14)
  Window.Mobile.Size(self.reason, 9)
  self.reason:SetHeight(11)

  local sendWidth = 90
  self.send = NewButton(targetCard, "red", sendWidth, height, "Send", Window.AskLaunch)
  self.send.labelInset = 22
  self.send.label:ClearAllPoints()
  self.send.label:SetPoint("CENTER", self.send, "CENTER", 9, 0)
  self.sendDisabled = Skin():Slice3(self.send, "attack.send.disabled", height, "BORDER")
  self.sendIcon = Skin():Icon(self.send, "attack.send", 15, 15)
  Place(self.sendIcon, self.send, 16, (15 - height) / 2)
  SetSendButton(self, false)

  OnWidth(builder, function(width)
    local room = width - 2 * inset
    local summaryWidth = math.floor(room * 0.4)
    local split = math.floor(summaryWidth / 2)
    local targetWidth = room - summaryWidth - 4
    actions:SetWidth(room)
    summary:SetWidth(summaryWidth)
    Place(divider, summary, split, (16 - height) / 2)
    Place(travelIcon, summary, split + 12, lineTop)
    Place(self.travel, summary, split + 34, lineTop)
    Kit.SetRoom(self.size, split - 37)
    Kit.SetRoom(self.travel, summaryWidth - split - 42)
    Place(targetCard, actions, summaryWidth + 4, 0)
    targetCard:SetWidth(targetWidth)
    Kit.SetRoom(self.actionTarget, targetWidth - sendWidth - 35)
    Kit.SetRoom(self.reason, targetWidth - sendWidth - 35)
    Place(self.send, targetCard, targetWidth - sendWidth, 0)
  end)
end

local SiegeRow = {}

function SiegeRow.RegisterArt()
  local atlas = WF.UIAtlas
  local page, unit = #atlas.pages + 1, atlas.page / 128
  atlas.pages[page] = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Atlas\\WFSiegeBadges"
  atlas.pieces["siege.badge"] = { p = page, x = 4 * unit, y = 4 * unit, w = 64 * unit, h = 24 * unit,
    insets = { 12 * unit, 12 * unit, 0, 0 } }
  atlas.pieces["siege.active"] = { p = page, x = 4 * unit, y = 32 * unit, w = 64 * unit, h = 24 * unit,
    insets = { 12 * unit, 12 * unit, 0, 0 } }
  atlas.pieces["siege.tower"] = { p = page, x = 4 * unit, y = 60 * unit, w = 24 * unit, h = 24 * unit }
end

function SiegeRow.Build(row, OnWidth)
  local height = row:GetHeight()
  local nameTop = (28 - height) / 2
  local badgeHeight, gap = 20, 12
  row.icon = Skin():Icon(row, nil, 28, 28)
  Place(row.icon, row, 12, nameTop)
  row.name = NewText(row, "GameFontHighlight", 50, nameTop)
  row.badge = Skin():Icon(row, nil, 10, 12)
  Place(row.badge, row, 51, nameTop - 15)
  row.owner = NewText(row, "GameFontHighlightSmall", 66, nameTop - 14)
  local divider = Skin():Icon(row, "divider.v", 1, height - 12)

  local function Badge(icon)
    local badge = NewFrame(row, 125, badgeHeight)
    badge.face = Skin():Slice3(badge, "siege.badge", badgeHeight, "BACKGROUND")
    local mark = Skin():Icon(badge, icon, 13, 13)
    Place(mark, badge, 8, (13 - badgeHeight) / 2)
    badge.label = NewText(badge, "GameFontHighlightSmall", 28, (14 - badgeHeight) / 2)
    Window.Mobile.Size(badge.label, 11)
    badge:Hide()
    return badge
  end
  row.outposts = Badge("icon.swords")
  row.siege = Badge("siege.tower")
  row.scouted = Badge("war.empty.target")
  row.siegeTime = NewText(row, "GameFontHighlightSmall", 0, nameTop - badgeHeight - 1, nil, "CENTER")
  Window.Mobile.Size(row.siegeTime, 8)
  row.siegeTime:SetHeight(10)

  OnWidth(row, function(width)
    local identity = math.floor(width * 0.30)
    local badgeWidth = math.min(132, (width - identity - 3 * gap - 8) / 3)
    local siegeLeft = identity + 2 * gap + badgeWidth
    Place(divider, row, identity, -6)
    Kit.SetRoom(row.name, identity - 58)
    Kit.SetRoom(row.owner, identity - 74)
    for _, badge in ipairs({ row.outposts, row.siege, row.scouted }) do
      badge:SetWidth(badgeWidth)
      Kit.SetRoom(badge.label, badgeWidth - 35)
    end
    Place(row.outposts, row, identity + gap, nameTop)
    Place(row.siege, row, siegeLeft, nameTop)
    Place(row.siegeTime, row, siegeLeft, nameTop - badgeHeight - 1)
    Kit.SetRoom(row.siegeTime, badgeWidth)
  end)
end

function SiegeRow.SetChecks(row, checks)
  local outposts, siege, scouted
  for index = 1, #checks do
    local check = checks[index]
    if check.key == "outposts" then outposts = check
    elseif check.key == "siege" then siege = check
    elseif check.key == "scouted" then scouted = check end
  end
  if outposts then
    SetText(row.outposts.label, WF.L("Outposts Held: ") .. outposts.held .. " / " .. outposts.total, true)
  end
  if siege then
    Skin():SetSlice3(row.siege.face, siege.ok and "siege.active" or "siege.badge")
    SetText(row.siege.label, siege.ok and Paint("GOLD", "Siege Under Way") or "Siege Inactive")
  end
  SetText(row.siegeTime, siege and siege.remaining and Paint("N", siege.remaining .. " left") or "")
  if scouted then
    local anchor = siege and row.siege or row.outposts
    if row.scouted.anchor ~= anchor then
      row.scouted.anchor = anchor
      row.scouted:ClearAllPoints()
      row.scouted:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 12, 0)
    end
    SetText(row.scouted.label, scouted.ok and "Scouted" or Paint("BAD", "Not scouted"))
  end
  if (not not row.outposts:IsShown()) ~= (outposts ~= nil) then Show(row.outposts, outposts) end
  if (not not row.siege:IsShown()) ~= (siege ~= nil) then Show(row.siege, siege) end
  if (not not row.scouted:IsShown()) ~= (scouted ~= nil) then Show(row.scouted, scouted) end
end

-- Warning window before an army leaves for a place without a known defender
-- (Attack:NoGarrisonKnown). Its cover takes every press of the main window until
-- the player answers; made in the page, it hides with it.
local WasteWarning = {
  WIDTH = 380, PAD = 18, ICON = 24,
  TITLE = "This army may be wasted",
  UNKNOWN = "No garrison is known at %s.\n\nYour army may find nobody to fight. Units sent never come back.",
  EMPTY = "The garrison of %s is empty.\n\nUnless defenders arrive first, your army will find nobody to fight. Units sent never come back.",
}

function WasteWarning.Build(page)
  local width, pad = WasteWarning.WIDTH, WasteWarning.PAD
  local cover = NewFrame(page.frame, 1, 1)
  cover:SetAllPoints(Window.frame)
  cover:SetFrameLevel((Window.frame:GetFrameLevel() or 0) + 80)
  cover:EnableMouse(true)
  local shade = cover:CreateTexture(nil, "BACKGROUND")
  shade:SetTexture("Interface\\Buttons\\WHITE8X8")
  shade:SetVertexColor(0, 0, 0, 0.6)
  shade:SetAllPoints(cover)

  local box = NewFrame(cover, width, 150)
  box:SetPoint("CENTER", cover, "CENTER", 0, 0)
  GoldNotice.New(box)
  local icon = Skin():Icon(box, "icon.warning", WasteWarning.ICON, WasteWarning.ICON)
  Place(icon, box, pad, -14)
  local title = NewText(box, "GameFontNormalLarge", pad + WasteWarning.ICON + 8, -16,
    width - 2 * pad - WasteWarning.ICON - 8)
  title:SetHeight(20)
  Kit.FitText(title, WasteWarning.TITLE, title.room)
  cover.body = Kit.NewBlock(box, "GameFontHighlight", pad, -50, width - 2 * pad)

  local buttonWidth, buttonHeight = (width - 2 * pad - 10) / 2, box.wfMobile and 34 or 26
  cover.send = NewButton(box, "red", buttonWidth, buttonHeight, "Send anyway", Window.Launch)
  cover.send:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", pad, 14)
  cover.cancel = NewButton(box, "dark", buttonWidth, buttonHeight, "Cancel", Window.CancelLaunch)
  cover.cancel:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -pad, 14)
  cover.box, cover.room = box, 50 + 16 + buttonHeight + 14
  cover:Hide()
  return cover
end

-- target: the place to warn about, nil to close.
function WasteWarning.Update(page, target)
  if not target then
    if page.waste then page.waste:Hide() end
    return
  end
  if not page.waste then page.waste = WasteWarning.Build(page) end
  local cover = page.waste
  local text = WF.Garrison:Known(target.id) and WasteWarning.EMPTY or WasteWarning.UNKNOWN
  SetText(cover.body, string.format(WF.L(text), AreaName(target)), true)
  cover.box:SetHeight(cover.room + cover.body.blockHeight)
  cover:Show()
end

function War:Build()
  local mobile = self.frame.wfMobile
  local gap, inset, sectionGap = 8, 10, 2
  local ordersHeight = 68
  local orders = NewPanel(self, "Your Orders", 0, 0, CONTENT_WIDTH, ordersHeight)
  local function OnWidth(frame, resize)
    if mobile then mobile.OnWidth(frame, resize)
    else resize(frame:GetWidth()) end
  end

  self.orders = {}
  for index, icon in ipairs({ "icon.scout", "icon.swords" }) do
    local row = NewFrame(orders, (CONTENT_WIDTH - 2 * inset - gap) / 2, 36)
    Skin():RowBackground(row, 36)
    row.idleIcon = Skin():Icon(row, icon, 22, 22)
    row.icon = Skin():Icon(row, nil, 22, 22)
    Place(row.idleIcon, row, 8, -7)
    Place(row.icon, row, 8, -7)
    row.text = NewText(row, "GameFontHighlight", 38, -3)
    row.caption = NewText(row, "GameFontHighlightSmall", 38, -19)
    Window.Mobile.Size(row.caption, mobile and 10 or 9)
    row.caption:SetTextColor(0.75, 0.75, 0.75)
    row.captionKey = index == 1 and "Start a scout to reveal targets" or "Launch an army from the Attack Builder"
    row.bar = Skin():Bar(row, 86, 8, "green")
    Place(row.bar, row, 38, -22)
    row.right = NewText(row, "GameFontHighlightSmall", 132, -19, nil, "RIGHT")
    OnWidth(orders, function(width)
      local room = (width - 2 * inset - gap) / 2
      Place(row, orders, inset + (index - 1) * (room + gap), -27)
      row:SetWidth(room)
      Kit.SetRoom(row.text, room - 46)
      Kit.SetRoom(row.caption, room - 46)
      Kit.SetRoom(row.right, room - 140)
    end)
    self.orders[index] = row
  end

  local builderTop = ordersHeight + sectionGap
  local cellHeight, actionHeight = mobile and 38 or 32, mobile and 32 or 28
  local cellsTop = 67
  local actionTop = cellsTop + cellHeight + 6
  local builderHeight = actionTop + actionHeight + 5
  local builder = NewPanel(self, "Attack Builder", 0, -builderTop, CONTENT_WIDTH, builderHeight)
  self.builder = builder
  self.attackHeader = AttackHeader.Build(builder, inset, gap, OnWidth)

  self.cells = {}
  local stepWidth, stepHeight = mobile and 32 or 25, mobile and 24 or 16
  for index = 1, 3 do
    local cell = NewFrame(builder, (CONTENT_WIDTH - 2 * (inset + gap)) / 3, cellHeight)
    Skin():RowBackground(cell, cellHeight)
    cell.portrait = Skin():Icon(cell, nil, 24, 24)
    Place(cell.portrait, cell, 7, (24 - cellHeight) / 2)
    local nameTop = (28 - cellHeight) / 2
    cell.name = NewText(cell, "GameFontHighlightSmall", 37, nameTop)
    cell.count = NewText(cell, "GameFontHighlightSmall", 37, nameTop - 14)
    cell.minus = NewButton(cell, "dark", stepWidth, stepHeight, "-")
    cell.plus = NewButton(cell, "dark", stepWidth, stepHeight, "+")
    OnWidth(builder, function(width)
      local room = (width - 2 * (inset + gap)) / 3
      local buttonsLeft = room - 2 * stepWidth - 11
      Place(cell, builder, inset + (index - 1) * (room + gap), -cellsTop)
      cell:SetWidth(room)
      Kit.SetRoom(cell.name, buttonsLeft - 42)
      Kit.SetRoom(cell.count, buttonsLeft - 42)
      Place(cell.minus, cell, buttonsLeft, (stepHeight - cellHeight) / 2)
      Place(cell.plus, cell, room - stepWidth - 6, (stepHeight - cellHeight) / 2)
    end)
    self.cells[index] = cell
  end

  self:BuildActions(builder, inset, actionTop, actionHeight, OnWidth)
  local lineTop = (14 - actionHeight) / 2
  local confirm = NewFrame(builder, CONTENT_WIDTH - 2 * inset, actionHeight)
  Place(confirm, builder, inset, -actionTop)
  GoldNotice.New(confirm)
  self.confirmText = NewText(confirm, "GameFontHighlightSmall", 12, lineTop)
  local yes = NewButton(confirm, "red", 60, actionHeight - 4, "Yes", Window.Launch)
  local no = NewButton(confirm, "dark", 60, actionHeight - 4, "No", Window.CancelLaunch)
  if mobile then
    self.send:SetHitRectInsets(0, 0, -2, -2)
    yes:SetHitRectInsets(0, 0, -4, -4)
    no:SetHitRectInsets(0, 0, -4, -4)
  end
  OnWidth(builder, function(width)
    local room = width - 2 * inset
    confirm:SetWidth(room)
    Kit.SetRoom(self.confirmText, room - 152)
    Place(yes, confirm, room - 133, -2)
    Place(no, confirm, room - 66, -2)
  end)
  self.confirm = confirm
  confirm:Hide()

  local listTop = builderTop + builderHeight + sectionGap
  local rowsTop, siegeRowHeight = 27, 44
  local siegesHeight = rowsTop + siegeRowHeight + 3
  -- The mobile stack drops by two gaps above the bottom drawer handle.
  local bottomInset = mobile and 2 * Kit.MOBILE_PANEL_GAP + 8 or 3
  local siegesTop = CONTENT_HEIGHT - bottomInset - siegesHeight
  local listHeight = siegesTop - sectionGap - listTop
  local slots = mobile and 3 or 4
  local listRow = math.floor((listHeight - rowsTop - 4) / slots)
  local columnGap = mobile and GAP or 10
  local half = (CONTENT_WIDTH - columnGap) / 2

  local atlas = WF.UIAtlas
  local page, unit = #atlas.pages + 1, atlas.page / 64
  atlas.pages[page] = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Atlas\\WFWarListEmpty"
  atlas.pieces["war.empty.target"] = { p = page, x = 4 * unit, y = 4 * unit, w = 24 * unit, h = 24 * unit }
  atlas.pieces["war.empty.threat"] = { p = page, x = 32 * unit, y = 4 * unit, w = 24 * unit, h = 24 * unit }

  local function IntelList(title, right, icon, caption, build)
    local panel = NewPanel(self, title, right and half + columnGap or 0, -listTop,
      half, listHeight, 0.5, right and 0.5 or nil)
    local list = NewList(panel, slots, listRow, -rowsTop, build)
    local listInsets = 12 + Kit.Scroll.GUTTER
    local height = list.bar.height
    local empty = NewFrame(panel, panel.width - listInsets, height)
    Place(empty, panel, 6, -rowsTop)
    if mobile then Skin():RowBackground(empty, height) end
    list.empty = empty

    local textTop = (30 - height) / 2
    local heading = Skin():Text(empty, "GameFontHighlight", nil, nil, true)
    heading:SetHeight(14)
    heading:SetPoint("TOP", empty, "TOP", 12, textTop)
    SetText(heading, "None known")
    local symbol = Skin():Icon(empty, icon, 16, 16)
    symbol:SetPoint("RIGHT", heading, "LEFT", -8, 0)
    local detail = NewText(empty, "GameFontHighlightSmall", 6, textTop - 15, nil, "CENTER")
    Window.Mobile.Size(detail, mobile and 10 or 9)
    detail:SetTextColor(0.75, 0.75, 0.75)
    OnWidth(panel, function(width)
      local room = width - listInsets
      empty:SetWidth(room)
      Kit.SetRoom(detail, room - 12)
      SetText(detail, caption)
    end)
    return list
  end
  self.targets = IntelList("Enemy Targets", false, "war.empty.target", "No enemy targets have been discovered.", function(row)
    local height = row:GetHeight()
    local textTop = (14 - height) / 2
    row.icon = Skin():Icon(row, nil, 16, 16)
    Place(row.icon, row, 6, (16 - height) / 2)
    row.name = NewText(row, "GameFontHighlightSmall", 28, textTop)
    row.state = NewText(row, "GameFontHighlightSmall", 0, textTop, 91)
    local buttonHeight = height - 2
    row.button = NewButton(row, "dark", 49, buttonHeight, "Scout")
    if mobile then row.button:SetHitRectInsets(0, 0, -3, -3) end
    OnWidth(row, function(width)
      Kit.SetRoom(row.name, width - 182)
      Place(row.state, row, width - 148, textTop)
      Place(row.button, row, width - 53, -1)
    end)
  end)
  self.targetIds = {}
  self.threats = IntelList("Threats to Your Faction", true, "war.empty.threat", "No active threats against your faction.", function(row)
    local height = row:GetHeight()
    local textTop = (14 - height) / 2
    row.icon = Skin():Icon(row, nil, 16, 16)
    Place(row.icon, row, 6, (16 - height) / 2)
    row.name = NewText(row, "GameFontHighlightSmall", 28, textTop)
    row.state = NewText(row, "GameFontHighlightSmall", 0, textTop, 112, "RIGHT")
    OnWidth(row, function(width)
      Kit.SetRoom(row.name, width - 152)
      Place(row.state, row, width - 118, textTop)
    end)
  end)
  self.threatList = {}
  self.threatPool = {}

  local sieges = NewPanel(self, "Stronghold Sieges", 0, -siegesTop, CONTENT_WIDTH, siegesHeight)
  SiegeRow.RegisterArt()
  self.sieges = NewList(sieges, 1, siegeRowHeight, -rowsTop, function(row) SiegeRow.Build(row, OnWidth) end)
  self.siegeIds = {}
  local emptyTop = -rowsTop + (14 - self.sieges.bar.height) / 2
  self.sieges.empty = NewText(sieges, "GameFontHighlightSmall", inset, emptyTop, nil, "CENTER")
  OnWidth(sieges, function(width) Kit.SetRoom(self.sieges.empty, width - 2 * inset) end)
end

local function OrderRow(row, kind, order, now, faction)
  local active = order ~= nil
  if row.active ~= active then
    row.active = active
    Show(row.idleIcon, not active)
    Show(row.icon, active)
    Show(row.bar, active)
  end
  SetText(row.caption, not active and faction and row.captionKey or "")
  if order then
    UnitIcon(row.icon, kind == "scout" and "SCOUT" or "FOOTMAN", faction)
    if kind == "scout" then
      SetText(row.text, WF.Army:Name("SCOUT", faction) .. Paint("DIM", "  to  ") .. WF.Scout:Label(order.target))
    else
      SetText(row.text, WF.L("Army") .. Paint("DIM", "  to  ") .. WF.Attack:Label(order.target) .. Paint("DIM", "  ("
        .. WF.Attack.Composition(order, faction) .. ")"))
    end
    Skin():SetBar(row.bar, Progress(order, now), kind == "scout" and "green" or (faction == "H" and "red" or "blue"))
    SetText(row.right, Paint("GOOD", Arrives(order, now)))
  else
    SetText(row.text, kind == "scout" and "No scout travelling" or "No army marching")
    SetText(row.right, "")
  end
end

local function TargetState(id, faction, now)
  local scout, attack = WF.Scout, WF.Attack
  local _, finish = scout:Discovery(id, faction, now)
  local info = attack:TooltipInfo(id, now)
  if info and info.pending then return Paint("GOLD", "Battle pending"), finish end
  if finish and Window.target == id then return Paint("GOLD", "Your target"), finish end
  if finish then return Paint("A", "Found (" .. Duration(finish - now) .. ")"), finish end
  local travelling = scout:Travelling(id, faction, now)
  if travelling then return Paint("GOOD", "Scout: " .. Duration(math.max(0, travelling.depart + travelling.dur - now))), nil end
  if info and info.locked then return Paint("DIM", "Locked " .. Duration(info.locked)), nil end
  return Paint("BAD", "Not scouted"), nil
end

function War:Update(now)
  local faction = MyFaction()
  local reserve = WF.Army and WF.Army:Reserve()
  if not WF.Scout or not WF.Attack or not WF.Map or not reserve or not faction then
    OrderRow(self.orders[1], "scout", nil, now)
    SetText(self.orders[2].text, Paint("BAD", "Unavailable: no saved data, identity or faction yet"))
    SetText(self.orders[2].caption, "")
    return
  end
  local attack, scout, map, capture = WF.Attack, WF.Scout, WF.Map, WF.Capture
  OrderRow(self.orders[1], "scout", scout:Mine(now), now, faction)
  OrderRow(self.orders[2], "army", attack:Mine(now), now, faction)

  -- Attack builder.
  local army = Window.army
  local capacity = attack:AssaultCapacity(faction)
  local size = attack.Size(army)
  local header = self.attackHeader
  SetText(header.count, Paint(size > capacity and "BAD" or "GOLD", size) .. " / " .. capacity)
  Skin():SetBar(header.bar, capacity > 0 and size / capacity or 0, size > capacity and "red" or "gold")
  local origin = WF.Army:DeparturePlace()
  local target = Window.target and attack:Target(Window.target)
  AttackHeader.Place(header.origin, origin, faction)
  AttackHeader.Place(header.target, target, OtherFaction(faction))
  local index = 1
  for index = 1, #self.cells do
    local cell = self.cells[index]
    local key = attack.UNIT_ORDER[index]
    local count = army[attack.FIELDS[key]]
    UnitIcon(cell.portrait, key, faction)
    SetText(cell.name, WF.Army:Name(key, faction))
    SetText(cell.count, Paint("GOLD", count) .. Paint("N", " / " .. reserve[key]))
    SetAction(cell.minus, "-", Window.ChangeArmy, key, -1, count > 0)
    SetAction(cell.plus, "+", Window.ChangeArmy, key, 1, count < reserve[key])
  end
  SetText(self.size, "Army size: " .. Paint(size > capacity and "BAD" or "GOOD", size .. " / " .. capacity)
    .. (size > capacity and Paint("BAD", " too large") or ""))
  -- The Front Network travel the order would take if it left now (0123 § 5).
  local duration = origin and target and (scout:DepartureTravel(origin, target, faction))
  SetText(self.travel, duration and ("Travel: " .. Duration(duration)) or Paint("DIM", "Travel: -"))
  local undefended = target and attack:NoGarrisonKnown(target.id, now)
  local asking = Window.launch and not undefended
  Show(self.actions, not asking)
  Show(self.confirm, asking)
  WasteWarning.Update(self, Window.launch and undefended and target)
  if asking then
    SetText(self.confirmText, Paint("GOLD", "Send " .. attack.Composition(army, faction) .. "? The units never come back."))
  end
  local ready, reason = false, "pick a target first"
  if target then ready, reason = attack:Check(target.id, army, now) end
  local hasTarget = not not target
  if self.actionTarget.hasTarget ~= hasTarget then
    self.actionTarget.hasTarget = hasTarget
    local card = self.actionTarget:GetParent()
    Place(self.actionTarget, card, 27, ((hasTarget and 26 or 14) - card:GetHeight()) / 2)
  end
  SetText(self.actionTarget, WF.L("Target: ") .. Paint(target and "WHITE" or "N",
    target and AreaName(target) or WF.L("None selected")), true)
  SetText(self.reason, target and Paint("BAD", ready and (undefended and "No garrison known there" or "The units never come back")
    or "Cannot send: " .. tostring(reason)) or "")
  SetSendButton(self, not not ready)

  -- Enemy targets: places the other faction holds, confirmed or, on a neutral
  -- registry, as the map shows them (decision 0067).
  local enemy = OtherFaction(faction)
  local count = Collect(self.targetIds, function(id)
    return scout:Target(id) ~= nil and capture:TargetOwner(id, now) == enemy
  end)
  local distance = PlayerDistanceContext()
  SortByPlayerDistance(self.targetIds, count, distance)
  if (self.targets.count == 0) ~= (count == 0) then Show(self.targets.empty, count == 0) end
  FillList(self.targets, count, function(row, item)
    local id = self.targetIds[item]
    local area = scout:Target(id)
    Window.SetPoiIcon(row.icon, area, enemy)
    SetText(row.name, AreaName(area))
    local state, found = TargetState(id, faction, now)
    SetText(row.state, state)
    if found and Window.target ~= id then
      SetAction(row.button, "Pick", Window.Pick, id)
      row.button:Show()
    elseif not found and not scout:Travelling(id, faction, now) then
      SetAction(row.button, "Scout", Window.SendScout, id)
      row.button:Show()
    else
      row.button:Hide()
    end
  end)

  -- Threats: enemy armies, battles and enemy scouts heading to our places.
  local threats, pool = self.threatList, self.threatPool
  local n = 0
  index = 1
  for index = 1, #map.order do
    local id = map.order[index]
    local area = scout:Target(id)
    if area and capture:GetOwner(id) == faction then
      local info = attack:TooltipInfo(id, now)
      local spy = scout:Travelling(id, enemy, now)
      local kinds = 0
      if info and info.enemy then kinds = 1 elseif info and info.pending then kinds = 2 end
      if kinds > 0 then
        n = n + 1
        pool[n] = pool[n] or {}
        pool[n].id, pool[n].kind, pool[n].left = id, kinds, info.enemy
        threats[n] = pool[n]
      end
      if spy then
        n = n + 1
        pool[n] = pool[n] or {}
        pool[n].id, pool[n].kind, pool[n].left = id, 3, spy.depart + spy.dur - now
        threats[n] = pool[n]
      end
    end
  end
  local extra = n + 1
  while threats[extra] do
    threats[extra] = nil
    extra = extra + 1
  end
  if (self.threats.count == 0) ~= (n == 0) then Show(self.threats.empty, n == 0) end
  FillList(self.threats, n, function(row, item)
    local threat = threats[item]
    SetText(row.name, AreaName(map.areas[threat.id]))
    if threat.kind == 1 then
      Skin():Apply(row.icon, "icon.swords")
      SetText(row.state, Paint("BAD", "Army in " .. Duration(threat.left)))
    elseif threat.kind == 2 then
      Skin():Apply(row.icon, "icon.hourglass")
      SetText(row.state, Paint("GOLD", "Battle pending"))
    else
      Skin():Apply(row.icon, "icon.scout")
      SetText(row.state, Paint("BAD", "Scout in " .. Duration(math.max(0, threat.left))))
    end
  end)

  -- Settlement sieges: the Settlements the Active Front opens to the faction
  -- (decision 0098), or, without routes, every Settlement it does not hold.
  local front = WF.Front and WF.Front:HasRoutes() and WF.Front or nil
  count = Collect(self.siegeIds, function(id)
    local area = map.areas[id]
    if not area or not area.enabled or area.type ~= "SETTLEMENT" then return false end
    if front then return front:CanBesiege(id, faction, now) end
    return capture:GetOwner(id) ~= faction
  end)
  SortByPlayerDistance(self.siegeIds, count, distance)
  FillList(self.sieges, count, function(row, item)
    local id = self.siegeIds[item]
    local area = map.areas[id]
    local owner = capture:GetOwner(id)
    Window.SetPoiIcon(row.icon, area, owner)
    SetText(row.name, AreaName(area))
    Skin():Apply(row.badge, owner == "A" and "badge.alliance" or owner == "H" and "badge.horde" or "badge.neutral")
    SetText(row.owner, FactionText(owner))
    SiegeRow.SetChecks(row, capture:SiegeChecklist(id, faction, now))
  end)
  SetText(self.sieges.empty, count == 0 and Paint("N", front and "None known" or "Your faction holds every Stronghold.") or "")
end

function War:Summary()
  local faction = MyFaction()
  if not faction or not WF.Attack then return "" end
  return "Assault Capacity " .. WF.Attack:AssaultCapacity(faction)
end

Window:AddTab("garrison", "Garrison", Garrison, Window.InGarrison, true, "army")
Window:AddTab("war", "War", War)
