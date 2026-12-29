Warfront = Warfront or {}

local WF = Warfront
local Preferences = {}

WF.Preferences = Preferences

local DEFINITIONS = {
  mapIconScale = { default = 1.00, min = 0.50, max = 1.50 },
  mapAreaOpacity = { default = 1.00, min = 0.00, max = 1.00 },
  minimapIconScale = { default = 1.00, min = 0.50, max = 1.50 },
  minimapAreaOpacity = { default = 0.60, min = 0.00, max = 1.00 },
  mapPathOpacity = { default = 0.40, min = 0.00, max = 1.00 },
  mapLabelMode = { default = "always", choices = { always = true, hover = true, hidden = true } },
  soundEnabled = { default = true },
  captureAlerts = { default = true },
  alertCaptures = { default = true },
  -- One per capture event (decision UW-0023). Never chosen: the value of the
  -- former single "Capture alerts" option applies.
  alertAttacks = { default = true, inherit = "alertCaptures" },
  alertWins = { default = true, inherit = "alertCaptures" },
  alertLosses = { default = true, inherit = "alertCaptures" },
  alertEnemyTakes = { default = true, inherit = "alertCaptures" },
  alertArmies = { default = true },
  alertBattles = { default = true },
  alertScouts = { default = true },
  alertSieges = { default = true },
  alertCampaigns = { default = true },
  alertOrders = { default = true },
  alertUpdates = { default = true },
  interfaceScale = { default = 1.00, min = 0.70, max = 1.30 },
  minimapButton = { default = true },
  hudButton = { default = true },
  hudLocked = { default = true },
  webSync = { default = true },
}

local function Settings()
  local storage = WF.Storage
  if not storage or type(storage.GetDB) ~= "function" or storage.readOnly then return nil end
  local db = storage:GetDB()
  if type(db) ~= "table" or type(db.settings) ~= "table" then return nil end
  return db.settings
end

local function Normalize(definition, value)
  if definition.choices then
    return definition.choices[value] and value or definition.default
  end
  if type(definition.default) == "boolean" then return value == true end
  local number = tonumber(value)
  if not number or number ~= number then return definition.default end
  if number < definition.min then number = definition.min end
  if number > definition.max then number = definition.max end
  return number
end

function Preferences:Get(key)
  local definition = DEFINITIONS[key]
  if not definition then return nil end
  local settings = Settings()
  if not settings or settings[key] == nil then return self:Default(definition) end
  return Normalize(definition, settings[key])
end

-- The value of a preference the player never chose.
function Preferences:Default(definition)
  if definition.inherit then return self:Get(definition.inherit) end
  return definition.default
end

function Preferences:Set(key, value)
  local definition = DEFINITIONS[key]
  local settings = Settings()
  if not definition or not settings then return false end
  local normalized = Normalize(definition, value)
  if normalized == self:Default(definition) then settings[key] = nil else settings[key] = normalized end
  self:Apply(key)
  return true
end

-- Always 1 on the Unreal client: a frame with its own scale draws its
-- textures and its texts at different sizes there, so the windows keep their
-- natural size and no interface scale is offered.
function Preferences:ScaleFactor()
  return 1
end

function Preferences:Apply(key)
  if key == "minimapIconScale" or key == "minimapAreaOpacity" then
    if WF.MinimapAreas and WF.MinimapAreas.ApplyPreferences then WF.MinimapAreas:ApplyPreferences() end
  elseif key == "interfaceScale" then
    if WF.MainWindow and WF.MainWindow.ApplyScale then WF.MainWindow:ApplyScale() end
  elseif key == "minimapButton" then
    if WF.MinimapButton and WF.MinimapButton.ApplyVisibility then WF.MinimapButton:ApplyVisibility() end
  elseif key == "hudButton" then
    if WF.HudButton and WF.HudButton.ApplyVisibility then WF.HudButton:ApplyVisibility() end
  elseif key == "hudLocked" then
    if WF.CaptureHUD and WF.CaptureHUD.ApplyLock then WF.CaptureHUD:ApplyLock() end
  elseif key == "captureAlerts" or string.sub(key or "", 1, 5) == "alert" then
    if WF.Alerts and WF.Alerts.ApplyPreferences then WF.Alerts:ApplyPreferences() end
  elseif key == "mapIconScale" or key == "mapAreaOpacity"
      or key == "mapPathOpacity" or key == "mapLabelMode" then
    if WF.Map and WF.Map.ApplyPreferences then WF.Map:ApplyPreferences() end
  end
end
