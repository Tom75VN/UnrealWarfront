Warfront = Warfront or {}

local WF = Warfront
local Locale = {}

WF.Locale = Locale
WF.Locales = WF.Locales or {}

local DEFAULT_LANGUAGE = "enUS"
local CLIENT_LANGUAGE = {
  enUS = "enUS",
  enGB = "enUS",
  frFR = "frFR",
  esES = "esES",
  esMX = "esES",
  ruRU = "ruRU",
  zhCN = "zhCN",
}
local LANGUAGES = {
  { value = "enUS", label = "English" },
  { value = "frFR", label = "French" },
  { value = "esES", label = "Spanish" },
  { value = "ruRU", label = "Russian" },
  { value = "zhCN", label = "Simplified Chinese" },
}
local SUPPORTED = {}

for _, language in ipairs(LANGUAGES) do SUPPORTED[language.value] = true end

Locale.DEFAULT = DEFAULT_LANGUAGE

-- Sentences the addon builds from pieces, matched back by Locale:Sentence. An
-- explicit list: a short generic key such as "%s to %s" would swallow others.
local SENTENCES = {
  "The %s is attacking %s!",
  "Enemy capture at %s!",
  "%s captures. See the Journal.",
  "The %s captured %s.",
  "The %s captured the neutral place %s.",
  "Players %s   Full in %s",
  "You cannot gather: %s",
  "You are not gathering: %s",
  "You cannot capture: %s",
  "You are not counted: %s",
  "Horde %s  Alliance %s",
  "Horde %s  Alliance %s  -  %s",
  "Warfront %s is outdated: players on %s no longer see your captures. Update the addon.",
  "Warfront %s is outdated: version %s is available. Please update.",
  "Addon outdated: captures not shared. Update to %s",
  "Controlled by %s",
  "Defending - %s",
  "Capturing - %s",
  "Contested (%s vs %s)",
  "Returning to %s",
  "Frozen - %s needs a second attacker",
  "Frozen - %s needs %s attackers",
  "%s attackers",
  "%s/%s attackers inside",
  "%s. %s/%s attackers inside",
  "%s siege: %s/%s attackers inside",
  "Siege open: 1 %s attacker inside starts it",
  "Siege locked: %s",
  "%s. Siege locked: %s",
  "Siege: %s for a full bar, %s needed to advance",
  "Siege: %s for a full bar, %s needed to advance. %s",
  "Siege: %s for a full bar (garrison %s/%s Unit Size), %s needed to advance",
  "Siege: %s for a full bar (garrison %s/%s Unit Size), %s needed to advance. %s",
  "Capture time %s",
  "Capture time %s (empty garrison)",
  "empty, seen %s ago",
  "Capture time %s (garrison %s/%s Unit Size)",
  "Locked: the %s front is not active here",
  "reach level %s to take part",
  "%s (%s player(s), %s ago)",
  "Siege by the %s: %s left",
  "The %s siege time is over",
  "Locked during the siege of %s (%s left)",
  "Closed during the siege of %s (%s left)",
  "Capital siege under way (%s left)",
  "Siege under way (%s left)",
  "not on the %s front",
  "%s is not held by the %s",
  "Every Outpost of the zone held (%s/%s)",
  "Every Outpost of the zone held (%s/%s, %s unconfirmed accepted)",
  "not scouted by the %s",
  "already held by the %s",
  "The siege of %s has begun: the %s has %s to take it.",
  "Siege of %s: the %s has %s to take it.",
  "Siege of %s: the %s has %s left to take it.",
  "The siege of %s is under way: the %s has %s left to take it.",
  "%s held: the siege has failed.",
  "The %s front moves: the siege of %s is over.",
  "The siege of %s failed: the Outposts of %s are neutral again.",
  "%s besieged by the %s, %s left",
  "the %s marches on %s, the %s on %s",
  "front between %s and %s",
  "The first campaign begins in %s",
  "Campaign ends in %s",
  "%s days",
  "%s hours",
  "%s minutes",
  "%s has fallen: the %s wins the campaign.",
  "The campaign is over: the %s wins.",
  "A new campaign begins: %s.",
  "%s capital",
  "reinforcements are locked after a battle (%s left)",
  "your army is still marching (%s left)",
  "army too large: %s Unit Size, your Assault Capacity is %s",
  "your scout is still travelling (%s left)",
  "already discovered by your faction (%s left)",
  "a scout of your faction is already on its way (%s left)",
  "no %s in your reserve (/wf recruit scout)",
  "this %s is not held by your faction",
  "reserve full: needs %s Unit Size, %s/%s used",
  "Recruitment Capacity: %s/%s",
  "Recruitment Capacity: %s/%s, full in %s",
  "not enough Recruitment Capacity: needs %s, %s/%s left, enough in %s",
  "garrison full: needs %s Unit Size, %s/%s used",
  "not enough %s: you have %s",
  "the War Chest needs only %s more %s",
  "Irreversible: %s %s can never be taken back. Type /wf pledge %s %s confirm",
  "Irreversible: %s %s can never be taken back. Capture time: +%s (%s to %s). Type /wf pledge %s %s confirm",
  "Battle at %s: %s attack killed nobody",
  "Battle at %s: %s attack resolved by another player",
  "Battle at %s: %s attack killed %s; reinforcements locked %s",
  "recruited %s %s for %s gold, %s wood, %s food - reserve %s/%s",
  "reserve %s/%s Unit Size: %s",
  "reserve %s/%s Unit Size (full): %s",
  "resources gold %s  wood %s  food %s",
  "resources gold %s/%s  wood %s/%s  food %s/%s",
  "recruitment open here: %s",
  "  %s: %s gold, %s wood, %s food, size %s, %s - up to %s",
  "Assault Capacity %s Unit Size; reserve: %s",
  "your army (%s) arrives at %s in %s",
  "your attack on %s is waiting for its battle",
  "arrives in %s",
  "allied army (%s) toward %s: %s",
  "enemy army toward %s: %s",
  "%s garrison %s/%s Unit Size:%s - defense %s - capture time %s - %s",
  "level %s/3, War Chest gold %s wood %s",
  "level %s/3, War Chest gold %s wood %s (level %s at %s gold and %s wood)",
  "pledges closed: %s",
  "units cannot be given right now: %s",
  "waiting for the keeper to answer your pledge of %s %s",
  "%s in reserve: %s",
  "your %s travels to %s: %s left",
  "%s min",
  "Empty, %s gatherer(s)",
  "Being gathered by %s player(s)",
  "Regenerating, full in %s",
  "%s stock %s/%s - %s - you: %s",
  "Level %s required",
  "Reach level %s to join the conquest",
  " You are level %s.",
  "Warfront opens at level %s; before that, what it would show could be wrong.%s\n\nUntil then you cannot capture, gather, send scouts or attack, and the world map and minimap show no conquest places.\n\nAt level %s you join automatically, no /reload needed. Meanwhile the Guide tab explains how the conquest works.",
  "Players Online (%s)",
  "Last news: %s ago.",
  "%s / %s Unit Size   Defense %s",
  "Updated %s ago",
  "Updated %s minutes ago",
}

function Locale:Patterns()
  if self.patterns then return self.patterns end
  local patterns = {}
  for index, source in ipairs(SENTENCES) do
    local escaped = string.gsub(source, "([%^%$%(%)%.%[%]%*%+%-%?%%])", "%%%1")
    -- Its longest fixed piece: a text without it cannot match.
    local piece = ""
    for part in string.gmatch(string.gsub(source, "%%s", "\1"), "[^\1]+") do
      if string.len(part) > string.len(piece) then piece = part end
    end
    patterns[index] = {
      source = source,
      piece = piece,
      size = string.len((string.gsub(source, "%%s", ""))),
      match = "^" .. string.gsub(escaped, "%%%%s", "(.-)") .. "$",
    }
  end
  -- The most literal first: it is the most specific.
  table.sort(patterns, function(left, right)
    if left.size == right.size then return left.source < right.source end
    return left.size > right.size
  end)
  self.patterns = patterns
  return patterns
end

-- The translation of a built sentence, its pieces translated too; nil if none.
function Locale:Sentence(text, catalog)
  for _, pattern in ipairs(self:Patterns()) do
    local replacement = catalog[pattern.source]
    if replacement and string.find(text, pattern.piece, 1, true) then
      local found = { string.find(text, pattern.match) }
      if found[1] then
        local index = 2
        return (string.gsub(replacement, "%%s", function()
          index = index + 1
          return self:Translate(found[index])
        end))
      end
    end
  end
  return nil
end

-- The fragments `catalog` replaces inside a line, longest first.
function Locale:Fragments(catalog, protected)
  local known = self.fragments
  if known and known.catalog == catalog and known.protected == protected then return known end
  known = { catalog = catalog, protected = protected, to = {} }
  for _, source in ipairs(self:Sources()) do
    local replacement = catalog[source]
    if not protected[source] and #source >= 4 and string.find(source, "%s")
      and replacement and replacement ~= source then
      known[#known + 1] = source
      known.to[#known] = replacement
    end
  end
  self.fragments = known
  return known
end

local function TranslateFragments(text, fragments, catalog, start)
  -- Every sentence and fragment has a letter: numbers and clocks end here.
  if not string.find(text, "[A-Za-z]") then return text end
  local sentence = Locale:Sentence(text, catalog)
  if sentence then return sentence end
  -- Search only original pieces: French "Le front" must not be translated again.
  for index = start or 1, #fragments do
    local first, last = string.find(text, fragments[index], 1, true)
    if first then
      return TranslateFragments(string.sub(text, 1, first - 1), fragments, catalog, index + 1)
        .. fragments.to[index] .. TranslateFragments(string.sub(text, last + 1), fragments, catalog, index)
    end
  end
  return text
end

-- Built lines already translated: open windows and the capture banner ask for
-- the same ones several times a second. Two generations of MEMO_SIZE lines, so
-- a full one never sends the lines on screen back to the search at once.
local MEMO_SIZE = 600
local memo = { fresh = {}, old = {}, count = 0 }

local function Remember(source, translated)
  if memo.count >= MEMO_SIZE then memo.old, memo.fresh, memo.count = memo.fresh, {}, 0 end
  memo.fresh[source] = translated
  memo.count = memo.count + 1
end

local function Remembered(source, catalog)
  if memo.catalog ~= catalog then memo = { catalog = catalog, fresh = {}, old = {}, count = 0 } end
  local translated = memo.fresh[source]
  if translated == nil then
    translated = memo.old[source]
    if translated ~= nil then Remember(source, translated) end
  end
  return translated
end

function Locale:ProtectedNames()
  if self.protectedNames then return self.protectedNames end
  if type(WF.POIData) ~= "table" or type(WF.FrontData) ~= "table" then return {} end
  local names = {}
  for _, poi in ipairs(WF.POIData) do
    if type(poi.label) == "string" and poi.label ~= "" then names[poi.label] = true end
  end
  for _, set in pairs(WF.FrontData.routeSets or {}) do
    if type(set.name) == "string" and set.name ~= "" then names[set.name] = true end
  end
  self.protectedNames = names
  return names
end

function Locale:Register(language, catalog)
  if not SUPPORTED[language] or type(catalog) ~= "table" then return false end
  WF.Locales[language] = catalog
  self.orderedSources, self.fragments = nil, nil
  memo.catalog = nil
  return true
end

function Locale:Sources()
  if self.orderedSources then return self.orderedSources end
  local sources = {}
  for source in pairs(WF.Locales.enUS or {}) do table.insert(sources, source) end
  table.sort(sources, function(left, right)
    if string.len(left) == string.len(right) then return left < right end
    return string.len(left) > string.len(right)
  end)
  self.orderedSources = sources
  return sources
end

local function SavedSettings()
  local storage = WF.Storage
  if not storage or type(storage.GetDB) ~= "function" or storage.readOnly then return nil end
  local db = storage:GetDB()
  if type(db) ~= "table" or type(db.settings) ~= "table" then return nil end
  return db.settings
end

function Locale:ClientDefault()
  local getLocale = _G and _G.GetLocale
  if type(getLocale) ~= "function" then return DEFAULT_LANGUAGE end
  local ok, clientLanguage = pcall(getLocale)
  if not ok then return DEFAULT_LANGUAGE end
  return CLIENT_LANGUAGE[clientLanguage] or DEFAULT_LANGUAGE
end

function Locale:Get()
  local settings = SavedSettings()
  local language = settings and settings.language
  if SUPPORTED[language] then return language end
  if language ~= nil then return DEFAULT_LANGUAGE end
  return self:ClientDefault()
end

function Locale:Set(language)
  if not SUPPORTED[language] then return false end
  local settings = SavedSettings()
  if not settings then return false end
  settings.language = language
  return true
end

function Locale:Choices()
  local choices = {}
  for _, language in ipairs(LANGUAGES) do
    table.insert(choices, { value = language.value, label = self:Text(language.label) })
  end
  return choices
end

function Locale:Translate(source)
  if source == nil then return "" end
  if type(source) ~= "string" then return tostring(source) end
  local protected = self:ProtectedNames()
  if protected[source] then return source end
  local english = WF.Locales.enUS or {}
  local catalog = WF.Locales[self:Get()] or english
  local exact = catalog[source] or english[source]
  if exact then return exact end

  -- Some existing UI lines are assembled from trusted static fragments. The
  -- longest registered fragments are translated here while the migration keeps
  -- player names, numbers and identifiers intact. Single words are exact-only
  -- so a character name such as "Wood" is never translated by accident.
  if catalog == english then return source end
  local known = Remembered(source, catalog)
  if known then return known end
  -- A line in one colour is read without its marks (no exact word there: a
  -- coloured character name stays as it is).
  local head, inner, foot = string.match(source, "^(|c%x%x%x%x%x%x%x%x)([^|]*)(|r)$")
  if not string.find(inner or source, "[A-Za-z]") then return source end
  local translated = TranslateFragments(inner or source, self:Fragments(catalog, protected), catalog)
  if head then translated = head .. translated .. foot end
  -- Not before the names it must leave alone are known.
  if self.protectedNames then Remember(source, translated) end
  return translated
end

function Locale:Text(source, ...)
  local translated = self:Translate(source)
  if select("#", ...) == 0 then return translated end
  local ok, formatted = pcall(string.format, translated, ...)
  if ok then return formatted end
  return translated
end

WF.L = function(source, ...) return Locale:Text(source, ...) end

function Locale:Initialize()
  local settings = SavedSettings()
  if settings and settings.language == nil then
    settings.language = self:ClientDefault()
  end
end

local function OnAddonLoaded(_, addonName)
  if string.lower(tostring(addonName or "")) == string.lower(WF.name) then
    Locale:Initialize()
  end
end

if WF.RegisterEvent then WF.RegisterEvent("ADDON_LOADED", OnAddonLoaded) end
