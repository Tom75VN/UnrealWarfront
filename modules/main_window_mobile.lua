local WF = Warfront
local W = WF.MainWindow
local K, Skin = W.Kit, WF.Skin
local Place, Show, Frame, Fit = K.Place, K.Show, K.NewFrame, K.FitText
local front, sync = W.FrontDrawer, W.SyncDrawer
-- Convert unrealUI's Character and Quick Menu measurements into the local
-- units used by the shared pages (512 high) and the drawer body (342 wide).
local U, D = 512 / 941, 342 / 587
-- The three text sizes of the mobile window, in unrealUI's design units: its
-- settings window heads a page at 38 (HEAD_TITLE_SIZE), a section at 30
-- (SECTION_SIZE) and writes a line of explanation at 25 (DESC_SIZE).
local T = { H1 = 38, H2 = 30, TEXT = 25 }
local M = { unit = U, left = 310*U, right = 12*U, statusWidth = 250*U, lists = {}, text = T }
W.Mobile = M

-- Private basenames keep the client's texture cache independent of unrealUI.
local path = "Interface\\AddOns\\unrealWarfront\\media\\Textures\\Mobile\\wf-"
local function Art(parent, layer, file, l, r, t, b)
  local texture = parent:CreateTexture(nil, layer)
  texture:SetTexture(path .. file)
  if l then texture:SetTexCoord(l,r,t,b) end
  return texture
end

local function Box(t, parent, point, x, y, w, h)
  t:SetWidth(w)
  t:SetHeight(h)
  t:SetPoint(point, parent, point, x, y)
  return t
end

local function Span(t, p, a, x, y, b, u, v)
  t:SetPoint("TOPLEFT", p, a, x, y)
  t:SetPoint("BOTTOMRIGHT", p, b, u, v)
end

local function Fill(parent, inset)
  Span(Art(parent,"BACKGROUND","mobile-list-tile"), parent,
    "TOPLEFT",inset,-inset,"BOTTOMRIGHT",-inset,inset)
end

function M.Panel(p)
  Fill(p,4*U)
  local function Edge(id)
    return Art(p,"BORDER","mobile-frame-border-"..id)
  end
  local c, e = 32*U, 16*U
  Box(Edge("tl"),p,"TOPLEFT",0,0,c,c)
  Box(Edge("bl"),p,"BOTTOMLEFT",0,0,c,c)
  Box(Edge("tr"),p,"TOPRIGHT",0,0,c,c)
  Box(Edge("br"),p,"BOTTOMRIGHT",0,0,c,c)
  Span(Edge("t"),p,"TOPLEFT",c,0,"TOPRIGHT",-c,-e)
  Span(Edge("b"),p,"BOTTOMLEFT",c,e,"BOTTOMRIGHT",-c,0)
  Span(Edge("l"),p,"TOPLEFT",0,-c,"BOTTOMLEFT",e,c)
  Span(Edge("r"),p,"TOPRIGHT",-e,-c,"BOTTOMRIGHT",0,c)
end

-- The thumb's translucent bottom overlaps the body by 56 design units.
function M.Scrollbar(bar)
  local width = 16*U
  local caps, body = "minimal-scrollbar-proportional","minimal-scrollbar-vertical"
  bar:SetWidth(width)
  bar.minimum = 88*U
  Box(Art(bar,"BACKGROUND",caps,39/64,47/64,14/64,22/64),bar,"TOP",0,0,width,width)
  Span(Art(bar,"BACKGROUND",body,1/64,9/64,0,1/1024),bar,"TOPLEFT",0,-width,"BOTTOMRIGHT",0,width)
  Box(Art(bar,"BACKGROUND",caps,49/64,57/64,1/64,9/64),bar,"BOTTOM",0,0,width,width)
  local thumb = Frame(bar,width,bar.minimum)
  bar.thumb = thumb
  Box(Art(thumb,"BACKGROUND",caps,39/64,47/64,1/64,9/64),thumb,"TOP",0,0,width,width)
  Span(Art(thumb,"BACKGROUND",body,31/64,39/64,1/1024,716/1024),thumb,"TOPLEFT",0,-width,"BOTTOMRIGHT",0,width)
  Box(Art(thumb,"ARTWORK",caps,40/64,48/64,27/64,63/64),thumb,"BOTTOM",0,0,width,72*U)
end

function M.Rule(p)
  local t = Art(p,"BORDER","mobile-heading-divider")
  Span(t,p,"BOTTOMLEFT",6,6*U,"BOTTOMRIGHT",-6,-6*U)
  return { L = t, M = t, R = t }
end

-- Art bounds in the padded TGA files, from the mobile journal slices.
-- Name, left/right cap widths, visible height, cap canvas width, canvas height.
local faces = {
  normal = {"tab-normal",32,32,59,32,64}, active = {"tab-selected",32,32,59,32,64},
  row = {"row-normal",32,32,76,32,128}, focus = {"row-selected",32,32,80,32,128},
  zone = {"section",19,24,67,32,128}, dark = {"button-dark",64,64,96,64,128},
  gold = {"button-gold",64,64,96,64,128},
}

local function Stretch(s,left,right,y)
  s.L:ClearAllPoints()
  s.M:ClearAllPoints()
  s.R:ClearAllPoints()
  Span(s.L,s.parent,"TOPLEFT",0,-y,"BOTTOMLEFT",left,y)
  Span(s.M,s.parent,"TOPLEFT",left,-y,"BOTTOMRIGHT",-right,y)
  Span(s.R,s.parent,"TOPRIGHT",-right,-y,"BOTTOMRIGHT",0,y)
end

function M.Paint(s, key)
  if s.key == key then return end
  s.key = key
  local f = faces[key]
  local h = s.heights and s.heights[key] or s.height
  local scale = math.min(h/f[4], (s.parent:GetWidth()-1)/(f[2]+f[3]))
  Stretch(s,f[2]*scale,f[3]*scale,(s.height-h)/2)
  local file, bottom = path.."mobile-"..f[1].."-", f[4]/f[6]
  s.L:SetTexture(file.."l")
  s.M:SetTexture(file.."m")
  s.R:SetTexture(file.."r")
  s.L:SetTexCoord(0,f[2]/f[5],0,bottom)
  s.M:SetTexCoord(0,1,0,bottom)
  s.R:SetTexCoord(0,f[3]/f[5],0,bottom)
end

function M.Face(parent, height, key, heights)
  local s = {parent=parent,height=height,heights=heights}
  for _, part in ipairs({"L","M","R"}) do
    s[part] = parent:CreateTexture(nil,"BACKGROUND")
  end
  M.Paint(s,key)
  return s
end

local function PaintButton(b)
  local lit = b.enabled and (b.selected or b.down or b.style == "gold")
  if b.routeId then
    Show(b.face.L,lit)
    Show(b.face.M,lit)
    Show(b.face.R,lit)
  elseif b.style ~= "tab" then
    M.Paint(b.face,lit and "gold" or "dark")
  else
    M.Paint(b.face,lit and "active" or "normal")
  end
  if not b.enabled then b.label:SetTextColor(.56,.53,.49)
  elseif b.style == "red" and not lit then b.label:SetTextColor(1,.51,.39)
  elseif b.face.key == "gold" then b.label:SetTextColor(.20,.12,.04)
  elseif lit then b.label:SetTextColor(1,.90,.62)
  else b.label:SetTextColor(.86,.82,.74) end
  -- Dark text on gold is bare, as in unrealUI's gold buttons.
  if b.face.key == "gold" and b.enabled then
    b.label:SetShadowOffset(0,0)
    b.label:SetShadowColor(0,0,0,0)
  else
    b.label:SetShadowOffset(1,-1)
    b.label:SetShadowColor(0,0,0,1)
  end
end
function M.StyleButton(b,h)
  b.face, b.mobileFace = M.Face(b,h,"normal"), PaintButton
end

-- Set the preferred size before fitting a translated label.
local function Size(label,size)
  label.wfSize = size
  local font = label:GetFont()
  label.wfFont = type(font) == "string" and string.find(string.lower(font),"^fonts[\\/]")
    and font or "Fonts\\FRIZQT__.TTF"
  label:SetShadowOffset(1,-1)
end
M.Size = Size

function M.Fit(label,value,room)
  label:SetFont(label.wfFont,label.wfSize)
  label:SetWidth(room*4)
  label:SetText(value)
  local width = label:GetStringWidth()
  if width and width > room then
    label:SetFont(label.wfFont,math.max(6,label.wfSize*room/width))
  end
  label:SetWidth(room)
end

local function Label(p, text, x, y, width, h, large, justify, size)
  local label = K.NewText(p,large and "GameFontHighlightLarge" or "GameFontHighlight",x,y,width,justify)
  label:SetHeight(h)
  label:SetTextColor(.96,.92,.84)
  if size then Size(label,size) end
  if text then Fit(label,text,width) end
  return label
end

local function Tap(p, width, h, click, name)
  local b = K.GetGlobal("CreateFrame")("Button",name,p)
  b:SetWidth(width)
  b:SetHeight(h)
  b:SetScript("OnClick",click)
  return b
end
local function Close(p, click, main)
  if main then
    local b = Tap(p,84*U,79*U,click)
    b:SetPoint("TOPRIGHT",p,"TOPRIGHT",-24*U,-12*U)
    Art(b,"ARTWORK","128RedButton",299/512,418/512,529/2048,641/2048):SetAllPoints(b)
    return b
  end
  local b = Tap(p,76*D,76*D,click)
  b:SetPoint("TOPRIGHT",p,"TOPRIGHT",-6*D,-14*D)
  Box(Art(b,"ARTWORK","quick-drawer-close"),b,"TOPLEFT",6*D,-10*D,57*D,57*D)
  return b
end
local function Control(p, x, y, w, h, title, action, name)
  local b = Skin:Button(p,"tab",w,h,action,name)
  Place(b,p,x,y)
  Skin:SetButton(b,title,true)
  return b
end

local entries = {"map","res","army","war","ranks","settings"}
local menuButtonHeight, menuGap = 63, 8
local function Select(b)
  if b.tabKey == "settings" and WF.SettingsPanel:OpenInHost() then return end
  W:Select(b.tabKey)
end

local tabIcons = {
  map="micro-icons", army="character-tab-character",
  ranks="character-tab-stats", settings="quick-drawer-gear",
}
local function MenuButton(i, title, action, name)
  local b = Skin:Button(W.frame,"tab",262*U,menuButtonHeight*U,action,name)
  Place(b,W.frame,30*U,-(112+(i-1)*(menuButtonHeight+menuGap))*U)
  b.labelInset = 88*U-16
  b.label:SetJustifyH("LEFT")
  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT",b,"LEFT",76*U,2*U)
  Size(b.label,T.H2*U)
  Skin:SetButton(b,title,true)
  return b
end

function M.Navigation()
  for i,key in ipairs(entries) do
    local tab = W.tabs[key]
    if tab and not tab.button then
      local position = key == "settings" and #entries+3 or i
      local b = MenuButton(position,tab.title,Select,K.NAME.."Tab"..i)
      b.tabKey = key
      local icon = b:CreateTexture(nil,"ARTWORK")
      if tabIcons[key] then icon:SetTexture(path..tabIcons[key])
      else Skin:Apply(icon,key == "res" and "icon.gold" or "icon.swords") end
      if key == "map" then icon:SetTexCoord(.75,.875,.25,.5) end
      Box(icon,b,"LEFT",20*U,0,42*U,42*U)
      tab.button = b
      W.tabButtons[#W.tabButtons+1] = b
    end
  end
end

function M.OnWidth(frame, layout)
  local layouts = frame.wfWidthLayouts or {}
  frame.wfWidthLayouts = layouts
  layouts[#layouts+1] = layout
  layout(frame:GetWidth())
end

function M.SetWidth(frame, width)
  if frame:GetWidth() == width then return end
  frame:SetWidth(width)
  for _,layout in ipairs(frame.wfWidthLayouts or {}) do layout(width) end
end

function M.Page(frame)
  frame.wfMobile = M
  frame:SetWidth(M.content-30)
  frame:SetPoint("TOPLEFT",W.frame,"TOPLEFT",M.left,-112*U)
end

local function Header(frame)
  local top = Frame(frame,M.width,100*U)
  top:SetPoint("TOPLEFT",frame,"TOPLEFT",0,0)
  top:SetPoint("TOPRIGHT",frame,"TOPRIGHT",0,0)
  Art(top,"BACKGROUND","mobile-header-band",0,1,0,94/128):SetAllPoints(top)
  Box(Art(top,"BORDER","spellbook-header-emblem",0,141/256,0,112/128),top,"TOPLEFT",4*U,4*U,141*U,112*U)
  local icon = top:CreateTexture(nil,"ARTWORK")
  icon:SetTexture("Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\WarfrontMinimapIcon")
  Box(icon,top,"TOPLEFT",32*U,-4.5*U,92*U,92*U)
  local cap = T.H1*U
  local title = Skin:GoldTitle(top,"Warfront",cap,"OVERLAY",-.075)
  -- The slanted sides of W and A leave a wider gap than the other letters.
  title.goldKern = { WA = -.19 }
  Skin:SetGoldTitle(title)
  -- "UNREAL" centred above, as on the web page (tools/build_mobile_unreal.py):
  -- the two lines together are centred where the title alone was.
  title:SetPoint("LEFT",top,"TOPLEFT",152*U,-50.5*U-.416*cap)
  local unreal = top:CreateTexture(nil,"OVERLAY")
  unreal:SetTexture("Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\WFUnrealWord")
  unreal:SetTexCoord(3/256,211/256,2/64,33/64)
  local scale = .432*cap/30
  unreal:SetWidth(208*scale)
  unreal:SetHeight(31*scale)
  unreal:SetPoint("BOTTOM",title,"TOP",0,.4*cap-scale)
  W.versionLabel = Label(top,nil,0,0,136*U,36*U,false,"LEFT",18*U)
  W.versionLabel:ClearAllPoints()
  W.versionLabel:SetPoint("LEFT",title,"RIGHT",10*U,0)
  W.versionLabel:SetTextColor(.6,.6,.6)
  W:BindVersion(W.versionLabel)
  W:PaintVersion()
  W.close = Close(top,function() frame:Hide() end,true)
end

local function Menu(frame)
  W:BuildTabs()
  W.players = MenuButton(#entries,"Players",function() W:ToggleHidden("players") end,K.NAME.."Players")
  W.players.icon = Skin:Icon(W.players,"icon.unitsize",42*U,34*U,"ARTWORK")
  W.players.icon:SetPoint("LEFT",W.players,"LEFT",20*U,0)

  W.journal = MenuButton(#entries+1,"Journal",function()
    W:ToggleHidden(W.selected == "campaign_history" and "campaign_history" or "journal")
  end)
  W.journal.labelInset = 116*U-16
  W.journal.icon = Box(W.journal:CreateTexture(nil,"ARTWORK"),W.journal,"LEFT",20*U,0,42*U,42*U)
  W.journal.icon:SetTexture("Interface\\AddOns\\unrealWarfront\\media\\Textures\\UI\\Journal\\JournalTabIcon")
  W.journal.unreadMark = Label(W.journal,"*",230*U,-11*U,24*U,40*U,true,"CENTER",T.H2*U)

  W.help = MenuButton(#entries+2,"Guide",function() W:ToggleGuide() end,K.NAME.."Help")
  W.help.icon = Label(W.help,"?",20*U,-10.5*U,42*U,42*U,true,"CENTER",T.H1*U)
  W.statusBar = Frame(frame,262*U,102)
  W.statusBar:SetPoint("TOPLEFT",W.tabs.settings.button,"BOTTOMLEFT",0,-menuGap*U)
  W.statusLeft, W.statusRoom, W.summaryRoom = 6*U,M.statusWidth,M.statusWidth
  W.status = Label(W.statusBar,nil,6*U,-45,M.statusWidth,19,false,"LEFT",T.TEXT*U)
  W.summary = Label(W.statusBar,nil,6*U,-64,M.statusWidth,19,false,"LEFT",T.TEXT*U)
  W.summarySecond = Label(W.statusBar,nil,6*U,-83,M.statusWidth,19,false,"LEFT",T.TEXT*U)
  W.connect = Control(W.statusBar,0,0,262*U,68*U,"Connect",function() W:Connect() end,K.NAME.."Connect")
  W.connect:Hide()
end

-- Moving fingers can produce only cursor samples on Android. A new gesture
-- starts after a quiet interval. Retain the list until release, even at its edge.
function M.TrackList(list)
  M.lists[#M.lists+1] = list
end

-- Android multiplies SetVerticalScroll offsets. Keep the clipping child
-- stationary and move the inner page by the actual finger displacement.
local function ClipChild(scroll,width,height)
  local view = Frame(scroll,width,height)
  scroll:SetScrollChild(view)
  return view
end

function M.Reader(page,scroll,width,height)
  local view = ClipChild(scroll,width,height)
  M.TrackList({panel=scroll,reader=page,rowHeight=1})
  return view
end

function M.ListViewport(list,width,top)
  local clip = K.GetGlobal("CreateFrame")("ScrollFrame",nil,list.panel)
  local height = list.slots*list.rowHeight-2
  clip.wfMobile = M
  Box(clip,list.panel,"TOPLEFT",6,top,width,height)
  local view = ClipChild(clip,width,height)
  local content = Frame(view,width,(list.slots+1)*list.rowHeight)
  list.clip, list.view, list.content = clip,view,content
  return content
end

-- Offsets are fractional rows for a list, and UI units for a reader.
local FOLLOW, GLIDE, LIFTED = 18, 4, .05

local function Limit(list)
  if list.reader then return list.reader.range end
  local most = list.count-list.slots
  return most > 0 and most or 0
end

-- The offset the finger asks for. Past an edge the grip moves back to the
-- edge, so pulling the other way answers at once.
local function Goal(list,y)
  local most = Limit(list)
  local want = M.offset+(y-M.start)/M.step
  local goal = want < 0 and 0 or want > most and most or want
  if goal ~= want then M.start = y-(goal-M.offset)*M.step end
  return goal, goal ~= want
end

local function Move(list,pos,now)
  if list.reader then
    if math.floor(pos+.5) ~= list.reader.offset then list.reader:ScrollTo(pos) end
  elseif pos ~= list.offset then
    M.suppress = now+.12
    K.Scroll.SetOffset(list,pos)
  end
end

local function Glide(now,dt)
  local list = M.drag
  if not list then return end
  if not list.panel:IsVisible() or (list.reader or list).offset ~= M.applied then M.drag = nil return end
  if dt > .1 then dt = .1 end
  if M.moved and M.vel ~= 0 and now-M.moved > LIFTED then
    local rest = list.reader and 6 or .25
    M.offset = M.offset+M.vel*dt
    local goal, edge = Goal(list,M.y)
    M.goal = goal
    M.vel = (edge or math.abs(M.vel) < rest) and 0 or M.vel*math.exp(-GLIDE*dt)
  end
  local gap = M.goal-M.pos
  if gap ~= 0 then
    M.pos = math.abs(gap) < .01 and M.goal or M.pos+gap*(1-math.exp(-FOLLOW*dt))
    Move(list,M.pos,now)
    M.applied = (list.reader or list).offset
  elseif M.vel == 0 and now-M.moved > .2 then
    M.drag = nil
  end
end

local function StartSwipe(y)
  M.drag = nil
  for i=1,#M.lists do
    local list = M.lists[i]
    local range = Limit(list)
    if range > 0 and list.panel:IsVisible() then
      local track = (list.reader or list).bar
      local travel = 0
      if track and track.thumb:IsShown() and track:IsMouseOver() then
        travel = track:GetHeight()-track.thumb:GetHeight()
      end
      local surface = list.clip or list.panel
      if travel > 0 or surface:IsMouseOver() then
        local step = travel > 0 and -travel/range or list.rowHeight
        if travel > 0 then surface = track end
        M.drag, M.start, M.step = list,y,step*surface:GetEffectiveScale()
        M.offset = (list.reader or list).offset
        M.goal, M.pos, M.applied, M.vel = M.offset,M.offset,M.offset,0
        M.overTrack = travel > 0
        return
      end
    end
  end
end

local function Swipe(now,dt)
  if not M.cursor then return end
  local x,y = M.cursor()
  if not x or not y then return end
  if x ~= M.x or y ~= M.y then
    if not M.moved or now-M.moved > .2 then
      StartSwipe(y)
    elseif M.drag and M.step ~= 0 then
      local goal = Goal(M.drag,y)
      if not M.overTrack then
        local gap = now-M.moved
        M.vel = M.vel*.6+(goal-M.goal)/(gap > .008 and gap or .008)*.4
      end
      M.goal = goal
    end
    M.x,M.y,M.moved = x,y,now
  end
  Glide(now,dt)
end

local function Tick()
  local now = M.time()
  local dt = M.last and now-M.last or 0
  M.last = now
  if not M.block:IsShown() then Swipe(now,dt)
  else M.drag = nil end
  W:OnUpdate(dt)
end

function M.Build(frame)
  -- Every label of the window draws at H2 (the Large templates) or TEXT.
  local sizes = {}
  for _,color in ipairs({"Normal","Highlight","Disable"}) do
    sizes["GameFont"..color.."Large"] = T.H2*U
    sizes["GameFont"..color] = T.TEXT*U
    sizes["GameFont"..color.."Small"] = T.TEXT*U
  end
  WF.Text.SetSizes(sizes)
  frame:Hide()
  frame.wfMobile = M
  frame:SetPoint("CENTER",W.host,"CENTER",0,0)
  frame:SetWidth(M.width)
  frame:SetHeight(M.height)
  Fill(frame,0)
  Header(frame)
  Menu(frame)
  M.time, M.cursor = K.GetGlobal("GetTime"), K.GetGlobal("GetCursorPosition")
  M.block = Tap(frame,M.width,M.height,function()
    if sync.target > 0 then W:ToggleSyncDrawer()
    elseif front.target > 0 then W:ToggleFrontDrawer() end
  end)
  M.block:SetAllPoints(frame)
  M.block:SetFrameLevel(frame:GetFrameLevel()+24)
  M.block:Hide()
  front.target, front.position = 0,0
  -- Keep the scaled parent undecorated, just like the main window host.
  M.drawers = Frame(frame,1,1070*D)
  M.drawers:SetPoint("CENTER",frame,"CENTER",0,0)
  M.ScaleDrawers()
  sync.HEIGHT = 267*D
  W:BuildFrontDrawer()
  W:BuildSyncDrawer()
  W:PlaceDrawers()
  frame:SetScript("OnShow",function()
    WF.Compat.BlockMobileHudMove(frame)
    W:FitMobile()
    M.last, M.moved = M.time(),nil
    W:PickPlayerFrontRoute()
    W:Refresh()
  end)
  frame:SetScript("OnHide",function()
    W:SnapSyncDrawer(0)
    W:SnapFrontDrawer(0)
    M.drag = nil
  end)
  frame:SetScript("OnUpdate",Tick)
  local special = K.GetGlobal("UISpecialFrames")
  if type(special) == "table" then special[#special+1] = K.NAME end
  return frame
end

function M.ScaleDrawers()
  local scale = M.height/(1070*D)
  M.drawerSpan = M.width/scale
  M.drawers:SetScale(scale)
  M.drawers:SetWidth(M.drawerSpan)
end

-- Preserve the corner ornaments and edge proportions on the short drawer.
local function DrawerArt(p)
  local cap, cut, v = 95*D,190/840,95/1070
  local function Column(a,x,b,u,l,r)
    local function Part(top,y,bottom,z,t,h)
      local art = Art(p,"BACKGROUND","quick-drawer-list-panel",l,r,t,h)
      Span(art,p,top..a,x,y,bottom..b,u,z)
    end
    Part("TOP",0,"TOP",-cap,0,v)
    Part("TOP",-cap,"BOTTOM",cap,v,1-v)
    Part("BOTTOM",cap,"BOTTOM",0,1-v,1)
  end
  Column("LEFT",0,"LEFT",cap,0,cut)
  Column("LEFT",cap,"RIGHT",-cap,cut,1-cut)
  Column("RIGHT",-cap,"RIGHT",0,1-cut,1)
end

local function SyncDrawerChrome(p,click)
  p.wfMobile = M
  p:EnableMouse(true)
  DrawerArt(p)
  local label = Skin:Text(p,"GameFontNormalLarge","CENTER", nil, true)
  label:SetPoint("CENTER",p,"TOP",0,-57*D)
  Skin:Color(label, "TITLE")
  Size(label,T.H1*D)
  M.Fit(label,WF.L("Synchronization"),800*D)
  Span(Art(p,"ARTWORK","quick-drawer-divider"),p,"TOPLEFT",90*D,-92*D,"TOPRIGHT",-90*D,-102*D)
  p.close = Close(p,click)
end

function M.Handle(side,click,name,drawer)
  local parent = drawer or W.frame
  local b = Tap(parent,side and 36 or 92,side and 90 or 36,click,name)
  b:SetFrameLevel(drawer and drawer:GetFrameLevel()+1 or W.frame:GetFrameLevel()+26)
  local edge = side and "RIGHT" or "BOTTOM"
  b:SetPoint(edge,parent,drawer and "LEFT" or edge,0,0)
  local tile = Box(Art(b,"BACKGROUND","quick-drawer-button"),b,edge,0,0,side and 23 or 86,side and 82 or 23)
  local arrow = Box(b:CreateTexture(nil,"ARTWORK"),tile,"CENTER",0,0,16,16)
  Skin:ApplyTurned(arrow,drawer and "chevron.right" or side and "chevron.left" or "chevron.up")
  return b
end

local function PlaceFrontDrawer()
  local p = front.clip
  local roomBelow = (M.drawers:GetHeight()-p:GetHeight())/2
  local lift = math.max(0,sync.HEIGHT*sync.position-roomBelow)
  p:ClearAllPoints()
  p:SetPoint("RIGHT",M.drawers,"RIGHT",p:GetWidth()*(1-front.position),lift)
end

function M.PlaceDrawer(d,side)
  local p = d.clip
  local open = d.position > 0 or d.target > 0
  Show(p,open)
  local other = side and sync or front
  Show(M.block,open or other.position > 0 or other.target > 0)
  M.moved = nil
  if side then
    PlaceFrontDrawer()
    if W.frontToggle and open then W.frontToggle:Hide() end
    if W.frontToggle and not open then Show(W.frontToggle,not W.Locked() and WF.Front and WF.Front:HasRoutes()) end
  else
    p:ClearAllPoints()
    p:SetPoint("BOTTOM",M.drawers,"BOTTOM",0,-sync.HEIGHT*(1-d.position))
    Show(W.syncToggle,not open)
    if front.position > 0 or front.target > 0 then PlaceFrontDrawer() end
  end
end

-- The network chart fills the room right of the "Active players" label.
local function FitActivity(col)
  local spec, graph = sync.ACTIVITY, sync.activityGraph
  local bars = #sync.activityIn
  spec.barW = math.max(2,math.floor((col-46)*.55/bars))
  spec.h = 20
  spec.x = col-bars*spec.barW-4
  graph:SetWidth(bars*spec.barW)
  graph:SetHeight(spec.h)
  Place(graph,sync.panel,spec.x,-56)
  for k=1,bars do
    for _,bar in ipairs({sync.activityIn[k],sync.activityOut[k]}) do
      bar:SetWidth(spec.barW)
      bar.shown = nil
    end
  end
end
M.FitActivity = FitActivity

function M.SyncPanel(parent)
  local drawer = Frame(parent,M.drawerSpan,sync.HEIGHT)
  drawer:SetAllPoints(parent)
  SyncDrawerChrome(drawer,function() W:ToggleSyncDrawer() end)
  local content = Frame(drawer,M.drawerSpan,88)
  content:SetPoint("TOPLEFT",drawer,"TOPLEFT",0,-110*D)
  content:SetPoint("TOPRIGHT",drawer,"TOPRIGHT",0,-110*D)
  local col = (M.drawerSpan-46)/2
  local right = M.drawerSpan/2+12
  -- Same layout as the desktop panel: two plain columns split by a divider.
  local panel = Frame(content,M.drawerSpan,88)
  panel:SetAllPoints(content)
  panel:SetFrameLevel(content:GetFrameLevel()+2)
  panel.close = drawer.close
  local function Icon(key,x,y)
    local t = Skin:Icon(panel,key,16,16)
    Place(t,panel,x,y)
    return t
  end
  sync.channelDot = Icon(nil,23,-6)
  sync.channel = Label(panel,nil,46,-4,col-40,20,false,"LEFT",T.TEXT*D)
  sync.sendDot = Icon(nil,23,-32)
  sync.send = Label(panel,nil,46,-30,col-40,20,false,"LEFT",T.TEXT*D)
  sync.ACTIVITY.x, sync.ACTIVITY.y = col-120,-58
  sync:BuildActivity(panel)
  sync.panel = panel
  FitActivity(col)
  sync.activity:SetTextColor(.96,.92,.84)
  Size(sync.activity,T.TEXT*D)
  Place(sync.activity,panel,46,-58)
  sync.divider = Skin:Icon(panel,"divider.v",3,82,"BORDER")
  Place(sync.divider,panel,M.drawerSpan/2-1,-2)
  K.SetRoom(sync.activity,sync.ACTIVITY.x-52)
  sync.mapIcon = Icon("icon.sync",right+9,-6)
  sync.catchup = Label(panel,nil,right+32,-4,col-44,20,false,"LEFT",T.TEXT*D)
  sync.versionIcon = Icon("icon.warning",right+9,-32)
  sync.version = Label(panel,nil,right+32,-30,col-44,20,false,"LEFT",T.TEXT*D)
  sync.companion = Label(panel,nil,right+32,-56,col-44,20,false,"LEFT",T.TEXT*D)
  sync.companionGet = Control(panel,right+col-99,-44,94,36,"Download",function()
    if WF.CompanionDownload then WF.CompanionDownload:Toggle() end
  end)
  sync.companionGet:Hide()
  sync.room = col-44
  return panel
end

local function TapLocation(b)
  if M.suppress and M.time() < M.suppress then return end
  local t, item = W.Territory, b.item
  if type(item) == "table" then
    item.closed = not item.closed
  elseif item then
    t.focus = item
  end
  W:Refresh()
end

local pitch = 78*U
local rowHeights = {row=74*U,focus=80*U,zone=60*U}
local function LocationRow(row)
  local w = row:GetWidth()
  row.face = M.Face(row,pitch-2,"row",rowHeights)
  row.icon = Skin:Icon(row,nil,42*U,42*U)
  row.icon:SetPoint("LEFT",row,"LEFT",18*U,0)
  row.name = Label(row,nil,77*U,-9,w-369,26,true,"LEFT",T.H2*U)
  row.badge = Skin:Icon(row,nil,17,20)
  Place(row.badge,row,w-319,-12)
  row.owner = Label(row,nil,w-298,-10,93,24,false,"LEFT",T.TEXT*U)
  row.dot = Skin:Icon(row,nil,12,12)
  Place(row.dot,row,w-198,-16)
  row.source = Label(row,nil,w-179,-3,144,19,false,"LEFT",T.TEXT*U)
  row.details = Label(row,nil,w-179,-22,144,17,false,"LEFT",T.TEXT*U)
  row.tap = Tap(row,w,pitch-2,TapLocation)
  row.tap:SetAllPoints(row)
end

-- Frame corners a third larger than the desktop's 6 and 3, so the notches
-- read as on desktop at the mobile window's scale.
local CARD_CORNER, STRIP_CORNER = 8, 4
local BANNER_SCALE = 1.56

-- The note beside the banner on one line in the room left of it, its letters
-- shrunk to fit (never cut), whatever the panel's width.
local function BannerNote(t, width)
  local note = t.banner.note
  K.SetRoom(note, ((width-t.bannerWidth)/2-20)/BANNER_SCALE)
  note.value = nil
  K.SetText(note, "End sooner if a capital falls")
end

function M.Territory(t, spec)
  local net = WF.FrontNetwork
  local continents = net and net.CONTINENTS or {}
  local cardHeight, cardGap, firstCard = 80, 3, 36
  local balanceHeight = firstCard+#continents*(cardHeight+cardGap)+4
  local panel = K.NewPanel(t,"",0,0,K.CONTENT_WIDTH,balanceHeight)
  local w = panel.width
  panel.header.L:Hide()
  t.balancePanel = panel
  -- The desktop's campaign banner replaces the heading and countdown, 1.56 times
  -- its desktop size (1.2, then 30 % more), overlapping the page header by 22.
  -- The timer and the note use smaller letters, shrunk to fit.
  t.banner = spec.Banner(panel,22,BANNER_SCALE)
  t.bannerWidth = spec.BANNER_W*BANNER_SCALE
  Size(t.banner.left,8)
  Size(t.banner.note,7)
  t.banner.note.wraps = false
  BannerNote(t,w)
  t.companionGet = Control(panel,8,-2,160,35,"Get the Companion",function()
    if WF.CompanionDownload then WF.CompanionDownload:Toggle() end
  end)
  t.companionGet:Hide()
  t.siegeDriver = Frame(panel,1,1)
  t.siegeDriver.textures = {}
  t.siegeDriver:SetScript("OnUpdate",spec.AnimateSieges)
  t.siegeDriver:Hide()
  t.fronts, t.networks = {},{}
  local nameSize = spec.NAME_SIZE * 1.25
  for i,key in ipairs(continents) do
    local card = Frame(panel,w-16,cardHeight)
    Place(card,panel,8,-firstCard-(i-1)*(cardHeight+cardGap))
    -- The desktop's gold frame, its top line broken under the continent
    -- name in the gold title letters.
    local nameX = spec.BOX_LEFT+CARD_CORNER+2
    local name = Skin:GoldTitle(card,net.CONTINENT_NAMES[key],nameSize,"OVERLAY")
    Place(name,card,nameX,spec.BOX_TOP+nameSize/2)
    spec.Box(card,spec.BOX_LEFT,spec.BOX_TOP,spec.BOX_LEFT,-cardHeight,
      nameX+(name:GetWidth() or 0)+spec.BOX_GAP,CARD_CORNER)
    local rail = Frame(card,w-16,spec.RAIL_H)
    Place(rail,card,0,spec.RAIL_Y)
    t.fronts[key] = { continent=key, nodes={}, links={}, owners={}, rail=rail, right=w-55, card=card, name=name }
    -- The strip sits in the frame as on desktop: 8 inside its sides.
    local view = spec.NetworkStrip(card,w-44,nil,STRIP_CORNER)
    Place(view.frame,card,spec.NET_LEFT,spec.NET_TOP)
    t.networks[key] = view
  end
  local poiTop = balanceHeight+4
  local slots = math.max(2,math.min(5,math.floor((K.CONTENT_HEIGHT-poiTop-29-K.MOBILE_PANEL_GAP)/pitch)))
  panel = K.NewPanel(t,"Points of Interest",0,-poiTop,K.CONTENT_WIDTH,29+slots*pitch)
  Size(panel.title,T.H2*U)
  M.Fit(panel.title,WF.L("Points of Interest"),w/2)
  Skin:Color(panel.title, "TITLE")
  t.pois = K.NewList(panel,slots,pitch,-26,LocationRow,true)
  t.poiIds, t.zones, t.zoneOrder = {},{},{}
end

function M.Resize()
  M.ScaleDrawers()
  local w = M.content-30
  for _,tab in pairs(W.tabs) do
    if tab.page.frame then M.SetWidth(tab.page.frame,w) end
  end
  if W.lock then M.SetWidth(W.lock,w) end
  local col, right = (M.drawerSpan-46)/2, M.drawerSpan/2+12
  sync.clip:SetWidth(M.drawerSpan)
  Place(sync.divider,sync.panel,M.drawerSpan/2-1,-2)
  Place(sync.mapIcon,sync.panel,right+9,-6)
  Place(sync.versionIcon,sync.panel,right+9,-32)
  Place(sync.catchup,sync.panel,right+32,-4)
  Place(sync.version,sync.panel,right+32,-30)
  Place(sync.companion,sync.panel,right+32,-56)
  Place(sync.companionGet,sync.panel,right+col-99,-44)
  sync.room = col-44
  K.SetRoom(sync.version,sync.room)
  K.SetRoom(sync.channel,col-40)
  K.SetRoom(sync.send,col-40)
  FitActivity(col)
  K.SetRoom(sync.activity,sync.ACTIVITY.x-52)
  local t = W.Territory
  if not t.pois then return end
  BannerNote(t,w)
  for key,r in pairs(t.fronts) do
    r.right = w-55
    r.rail:SetWidth(w-16)
    r.card:SetWidth(w-16)
    t.networks[key].frame:SetWidth(w-44)
  end
  t:UpdateNetwork()
  for _,row in ipairs(t.pois.rows) do
    local rw = row:GetWidth()
    Place(row.badge,row,rw-319,-12)
    Place(row.owner,row,rw-298,-10)
    Place(row.dot,row,rw-198,-16)
    Place(row.details,row,rw-179,-22)
  end
end

function M.LocationStatus(row,hasDetails)
  if row.hasDetails == hasDetails then return end
  row.hasDetails = hasDetails
  row.source:ClearAllPoints()
  row.source:SetPoint("LEFT",row.dot,"LEFT",19,hasDetails and 9.5 or 0)
end

-- The first occurrence of each zone follows the existing distance sort.
-- Keep the player's zone first, and keep collapsed zones across refreshes.
function M.Group(t,areas,count,here,rows)
  local order, zones = t.zoneOrder,t.zones
  for i=#order,1,-1 do
    local items = order[i].items
    for j=#items,1,-1 do items[j] = nil end
    order[i] = nil
  end
  for i=1,count do
    local id = t.poiIds[i]
    local area = areas[id]
    local key = area.mapKey or area.map or ""
    local z = zones[key]
    if not z then
      z = {name=area.map or key,items={},closed=key~=here and (here~=nil or i>1)}
      zones[key] = z
    end
    if #z.items == 0 then
      if key == here then table.insert(order,1,z) else order[#order+1] = z end
    end
    z.items[#z.items+1] = id
  end
  local n = 0
  if order[1] and not t.grouped then
    order[1].closed = false
    t.grouped = true
  end
  for i=1,#order do
    local z = order[i]
    n = n+1
    rows[n] = z
    if not z.closed then
      for j=1,#z.items do
        n = n+1
        rows[n] = z.items[j]
        t.focus = t.focus or rows[n]
      end
    end
  end
  for i=#rows,n+1,-1 do rows[i] = nil end
  return n
end

function M.Location(t,row,item)
  local zone = type(item) == "table"
  if zone ~= (type(row.tap.item) == "table") then
    if zone then
      row.name:ClearAllPoints()
      row.name:SetPoint("LEFT",row,"LEFT",77*U,0)
    else
      Place(row.name,row,77*U,-9)
    end
  end
  row.tap.item = item
  M.Paint(row.face,zone and "zone" or t.focus == item and "focus" or "row")
  Show(row.badge,not zone)
  Show(row.dot,not zone)
  Show(row.owner,not zone)
  Show(row.source,not zone)
  Show(row.details,not zone)
  if zone then
    row.icon:SetTexture(path.."plus-minus-button")
    local top = item.closed and 0 or 24
    row.icon:SetTexCoord(2/64,22/64,top/64,(top+22)/64)
    row.name.wfSize = T.H2*U
    Fit(row.name,item.name,row:GetWidth()-75)
  else
    row.name.wfSize = T.H2*U
    Fit(row.name,K.AreaName(WF.Map.areas[item]),row:GetWidth()-369)
  end
  return zone
end
