local WF = Warfront

-- Download links of the optional Warfront Companion (decision 0046), shown as
-- plain text to type into a browser (nothing can be copied out of the Unreal
-- client). Opened from the Territory tab, the
-- Synchronization drawer and the welcome window while the companion does not
-- help (Companion:Helping).
--
-- One short address, the home page: its Download buttons try GitHub, then
-- Codeberg, then the Cloudflare mirror, so players who cannot reach GitHub
-- (mainland China) install the same way the companions update, and a changed
-- download link never needs an addon release (companion repository,
-- docs/first-release.md). Empty LINKS: nothing offers a download or
-- recommends the companion. At most 3 links.
local Download = {
  LINKS = {
    { label = "Windows and Android", url = "warfront.dpdns.org" },
  },
  WIDTH = 600, LEFT = 14, FIELD_H = 22, TOP = -30, ROW_STEP = 44,
  -- Installers opened by the paste window's button (fixed names, companion
  -- repository, worker/web/src/companion.ts).
  DIRECT = {
    android = "https://github.com/Tom75VN/UnrealWarfront/releases/latest/download/UnrealWarfront-Companion-android.apk",
    windows = "https://github.com/Tom75VN/UnrealWarfront/releases/latest/download/Warfront-Companion-win-x64.msi",
  },
}
WF.CompanionDownload = Download

local function GetGlobal(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  return _G and _G[name] or nil
end

local function L(text)
  if WF.L then return WF.L(text) end
  return text
end

-- True once there is something to download.
function Download.Available()
  return #Download.LINKS > 0
end

-- True while the companion could be downloaded and does not feed Warfront yet.
function Download.Wanted()
  local companion = WF.Companion
  return Download.Available() and companion ~= nil and not companion:Helping()
end

-- The buttons of the main window: the update of an outdated app, else the links.
function Download:Click()
  local update = WF.CompanionUpdate
  if update and update:Due() then update:Get() else self:Toggle() end
end

-- Shows such a button when it helps, under the name that fits.
function Download.Offer(button, wanted, label, updateLabel)
  local update = WF.CompanionUpdate
  local due = update ~= nil and update:Due()
  if button.due ~= due then
    button.due = due
    WF.Skin:SetButton(button, due and updateLabel or label)
  end
  if due or wanted then button:Show() else button:Hide() end
  return due
end

-- Opens this platform's installer in the device's browser.
function Download.Open()
  local web = WF.WebSync
  local android = web and web.OnAndroid and web.OnAndroid()
  local ok, err = pcall(GetGlobal("LaunchURL"), Download.DIRECT[android and "android" or "windows"])
  if not ok and WF.RecordError then WF.RecordError("LaunchURL", err) end
  return ok
end

function Download:Build()
  if self.frame then return self.frame end
  local skin, width = WF.Skin, self.WIDTH - 2 * self.LEFT
  local frame = skin:Panel(GetGlobal("UIParent"), "Warfront Companion", self.WIDTH, 100)
  frame:SetPoint("CENTER", GetGlobal("UIParent"), "CENTER", 0, 80)
  frame:SetFrameStrata(WF.Compat.IsMobile() and "DIALOG" or "TOOLTIP")
  frame:EnableMouse(true)
  frame:Hide()
  local close = skin:CloseButton(frame, 18, function() Download:Hide() end)
  close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -5, -4)
  local y = self.TOP
  local function Line(template, text, left)
    local label = skin:Text(frame, template, "LEFT")
    label:SetPoint("TOPLEFT", frame, "TOPLEFT", left or self.LEFT, y)
    return label, WF.Text.SetWrapped(label, text, width)
  end
  local _, height = Line("GameFontHighlightSmall", L(WF.Companion and WF.Companion.HINT_PITCH or ""))
  y = y - height - 10
  for index = 1, #self.LINKS do
    local link = self.LINKS[index]
    Line("GameFontNormalSmall", L(link.label))
    local holder = GetGlobal("CreateFrame")("Frame", nil, frame)
    holder:SetWidth(width)
    holder:SetHeight(self.FIELD_H)
    holder:SetPoint("TOPLEFT", frame, "TOPLEFT", self.LEFT, y - 14)
    skin:RowBackground(holder, self.FIELD_H)
    local url = skin:Text(holder, "GameFontHighlightSmall", "LEFT")
    url:SetPoint("LEFT", holder, "LEFT", 8, 0)
    WF.Text.SetFitted(url, link.url, width - 16)
    y = y - self.ROW_STEP
  end
  _, height = Line("GameFontDisableSmall", L("Type this address into your web browser."))
  frame:SetHeight(-y + height + 12)
  self.frame = frame
  return frame
end

function Download:Show()
  if self.Available() then self:Build():Show() end
end

function Download:Hide()
  if self.frame then self.frame:Hide() end
end

function Download:Toggle()
  if self.frame and self.frame:IsShown() then self:Hide() else self:Show() end
end
