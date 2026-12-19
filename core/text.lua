Warfront = Warfront or {}

local WF = Warfront
local Text = {}

WF.Text = Text

-- Text layout on the Unreal client. A FontString with a set width wraps on its
-- own terms there (inside a word, or cut to "..."), and what it measures is
-- cut to that width until the next frame. So nothing here measures the label
-- that is shown: every width comes from a hidden label that never gets one,
-- long lines are cut or wrapped beforehand, and the shown label only receives
-- text that already fits.

-- Font templates of one colour, large to small: text that must shrink steps
-- down this ladder (FontString:SetFont with a size is not reliable here).
local LADDERS = {
  { "GameFontNormalLarge", "GameFontNormal", "GameFontNormalSmall" },
  { "GameFontHighlightLarge", "GameFontHighlight", "GameFontHighlightSmall" },
  { "GameFontDisableLarge", "GameFontDisable", "GameFontDisableSmall" },
}
-- Average glyph width and line height per template, for a client that answers
-- 0 before its first layout.
local SIZES = {
  GameFontNormalLarge = 16, GameFontHighlightLarge = 16, GameFontDisableLarge = 16,
  GameFontNormal = 12, GameFontHighlight = 12, GameFontDisable = 12,
  GameFontNormalSmall = 10, GameFontHighlightSmall = 10, GameFontDisableSmall = 10,
  NumberFontNormal = 14, NumberFontNormalSmall = 12, NumberFontNormalLarge = 16,
}
local DEFAULT_TEMPLATE = "GameFontHighlightSmall"
local CACHE_MAX = 3000

-- The mobile window draws its labels at its own sizes (Text.SetSizes: template
-- name -> size). Such a label carries the key "<template>@m", so every width
-- and height measured for it uses that size, while the same template meant for
-- the HUD or a tooltip keeps its native one.
local MOBILE = "@m$"
local sizes

local holder
local measures = {}
local heights = {}
local widths, cached = {}, 0

local function Global(name)
  if WF.Compat and WF.Compat.Global then return WF.Compat.Global(name) end
  return _G and _G[name] or nil
end

local function BaseOf(template)
  return (string.gsub(template, MOBILE, ""))
end

local function SizeOf(template)
  if sizes and string.find(template, MOBILE) then return sizes[BaseOf(template)] end
  return nil
end

-- Draws `label` at the size of its key (stock font file, as the mobile window's
-- own labels do); a label without one is left alone.
local function Face(label, template)
  local size = SizeOf(template)
  if not size or type(label.SetFont) ~= "function" then return end
  local font = type(label.GetFont) == "function" and label:GetFont() or nil
  if type(font) ~= "string" or not string.find(string.lower(font), "^fonts[\\/]") then
    font = "Fonts\\FRIZQT__.TTF"
  end
  pcall(label.SetFont, label, font, size)
end

function Text.BaseOf(template)
  return BaseOf(template or DEFAULT_TEMPLATE)
end

-- Turns the sizes on (a table) or off (nil); measurements start again.
function Text.SetSizes(map)
  sizes = map
  measures, heights, widths, cached = {}, {}, {}, 0
end

-- The key to measure and draw `template` with in the mobile window; `large`
-- takes the heading size of the same colour. Unchanged without sizes.
function Text.Key(template, large)
  template = template or DEFAULT_TEMPLATE
  if not sizes or string.find(template, MOBILE) then return template end
  if large and not string.find(template, "Large$") then
    template = (string.gsub(template, "Small$", "")) .. "Large"
  end
  if sizes[template] then return template .. "@m" end
  return template
end

local function Measure(template)
  local label = measures[template]
  if label ~= nil then return label or nil end
  local create = Global("CreateFrame")
  if not holder and type(create) == "function" then
    local ok, frame = pcall(create, "Frame", nil, Global("UIParent"))
    if ok and frame then
      frame:SetWidth(1)
      frame:SetHeight(1)
      frame:SetPoint("TOPLEFT", Global("UIParent"), "TOPLEFT", 0, 0)
      frame:Hide()
      holder = frame
    end
  end
  local ok, made
  if holder then ok, made = pcall(holder.CreateFontString, holder, nil, "ARTWORK", BaseOf(template)) end
  if ok and made then
    Face(made, template)
    made:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
    measures[template] = made
    return made
  end
  measures[template] = false
  return nil
end

local function Plain(value)
  value = string.gsub(value, "|c%x%x%x%x%x%x%x%x", "")
  return (string.gsub(value, "|r", ""))
end

-- Characters, a CJK one (3 or 4 bytes in UTF-8) counted twice.
local function Estimate(template, value)
  local plain = Plain(value)
  local chars = string.len((string.gsub(plain, "[\128-\191]", "")))
    + string.len((string.gsub(plain, "[^\224-\247]", "")))
  return chars * (SizeOf(template) or SIZES[BaseOf(template)] or 12) * 0.52
end

-- The width of one line of text in a template.
function Text.Width(template, value)
  value = tostring(value or "")
  if value == "" then return 0 end
  template = template or DEFAULT_TEMPLATE
  local label = Measure(template)
  if label then
    label:SetText(value)
    local width = tonumber(label:GetStringWidth())
    if width and width > 0 then return width end
  end
  return Estimate(template, value)
end

-- One word, remembered: long pages reuse the same words many times.
local function WordWidth(template, word)
  local key = template .. "\n" .. word
  local width = widths[key]
  if not width then
    if cached >= CACHE_MAX then widths, cached = {}, 0 end
    width = Text.Width(template, word)
    widths[key], cached = width, cached + 1
  end
  return width
end

-- The distance between two lines of a label in this template.
function Text.LineHeight(template)
  template = template or DEFAULT_TEMPLATE
  if heights[template] then return heights[template] end
  local size = SizeOf(template) or SIZES[BaseOf(template)] or 12
  local label = Measure(template)
  if label then
    label:SetText("Ag")
    local height = tonumber(label:GetHeight())
    if height and height >= size * 0.8 and height <= size * 2 then
      heights[template] = math.ceil(height)
      return heights[template]
    end
  end
  return math.ceil(size * 1.2)
end

-- Splits text into pieces that are never cut: colour marks (zero width) and
-- whole UTF-8 characters.
local function Pieces(value)
  local pieces, count, index, length = {}, 0, 1, string.len(value)
  while index <= length do
    local size = 1
    local mark = string.match(value, "^|c%x%x%x%x%x%x%x%x", index) or string.match(value, "^|r", index)
    if mark then
      size = string.len(mark)
    else
      local byte = string.byte(value, index)
      if byte >= 240 then size = 4 elseif byte >= 224 then size = 3 elseif byte >= 192 then size = 2 end
    end
    count = count + 1
    pieces[count] = { string.sub(value, index, index + size - 1), mark ~= nil }
    index = index + size
  end
  return pieces, count
end

local function Prefix(pieces, count)
  local out, open = {}, false
  for index = 1, count do
    local piece = pieces[index]
    if piece[2] then open = piece[1] ~= "|r" end
    out[index] = piece[1]
  end
  return string.gsub(table.concat(out), "%s+$", "") .. "..." .. (open and "|r" or "")
end

-- One line cut with "..." to fit `room`.
function Text.Cut(template, value, room)
  value = tostring(value or "")
  if not room or room <= 0 or value == "" or Text.Width(template, value) <= room then return value end
  local pieces, count = Pieces(value)
  local low, high = 0, count - 1
  while low < high do
    local middle = math.ceil((low + high) / 2)
    if Text.Width(template, Prefix(pieces, middle)) <= room then low = middle else high = middle - 1 end
  end
  return Prefix(pieces, low)
end

-- The words of one line: { text, spaced, mark }. A colour mark stays inside
-- the word it touches; a CJK character breaks on its own.
local function Words(line)
  local pieces, count = Pieces(line)
  local words, parts, spaced, pending, seen = {}, {}, false, false, false
  local function Flush()
    if #parts > 0 then words[#words + 1] = { table.concat(parts), spaced } end
    parts, seen = {}, false
  end
  for index = 1, count do
    local piece = pieces[index]
    local text = piece[1]
    if text == " " then
      if seen then Flush() end
      pending = true
    else
      local wide = not piece[2] and string.len(text) >= 3
      if wide and seen then Flush() end
      if not seen then
        if #parts == 0 then spaced = pending else spaced = spaced or pending end
        pending = false
      end
      parts[#parts + 1] = text
      if not piece[2] then seen = true end
      if wide then Flush() end
    end
  end
  if #parts > 0 and not seen and #words > 0 then
    -- Closing marks after the last word belong to it.
    words[#words][1] = words[#words][1] .. table.concat(parts)
  else
    Flush()
  end
  return words
end

-- The colour mark still open after `text`, given the one open before it.
local function OpenMark(text, open)
  for mark in string.gmatch(text, "|[cr]%x?%x?%x?%x?%x?%x?%x?%x?") do
    if string.sub(mark, 1, 2) == "|r" then open = nil
    elseif string.len(mark) == 10 then open = mark end
  end
  return open
end

local function WrapLine(template, line, limit, out)
  local space = WordWidth(template, "a a") - WordWidth(template, "aa")
  if space <= 0 then space = 3 end
  local words = Words(line)
  local current, width, open = "", 0, nil
  for index = 1, #words do
    local word = words[index]
    local size = WordWidth(template, word[1])
    local gap = (current ~= "" and word[2]) and space or 0
    if current ~= "" and width + gap + size > limit then
      out[#out + 1] = current .. (open and "|r" or "")
      current, width, gap = open or "", 0, 0
      word = { word[1], false }
    end
    current = current .. (gap > 0 and " " or "") .. word[1]
    width = width + gap + size
    open = OpenMark(word[1], open)
  end
  out[#out + 1] = current
end

-- The lines of a text, none wider than `width`.
function Text.Split(template, value, width)
  template = template or DEFAULT_TEMPLATE
  value = tostring(value or "")
  local out = {}
  local limit = math.max(20, (width or 200) - 4)
  for line in string.gmatch(value .. "\n", "([^\n]*)\n") do
    if line == "" then out[#out + 1] = " "
    else WrapLine(template, line, limit, out) end
  end
  return out
end

-- The same as one text; returns it and its line count.
function Text.Wrap(template, value, width)
  local lines = Text.Split(template, value, width)
  return table.concat(lines, "\n"), #lines
end

-- Shown labels ---------------------------------------------------------------

-- Every label made by the addon's skin carries its template.
function Text.Bind(label, template)
  if label then label.wfTemplate, label.wfBase = template, template end
  return label
end

function Text.TemplateOf(label)
  return label and label.wfTemplate or DEFAULT_TEMPLATE
end

function Text.SetTemplate(label, template)
  if not label then return end
  if label.wfSized then template = Text.Key(template) end
  if label.wfTemplate == template then return end
  local font = Global(BaseOf(template))
  if type(label.SetFontObject) == "function" and font then
    if pcall(label.SetFontObject, label, font) then
      label.wfTemplate = template
      if label.wfSized then Face(label, template) end
    end
  end
end

-- A label of the mobile window: bound to its key and drawn at its size.
function Text.BindSized(label, template)
  Text.Bind(label, template)
  if label and SizeOf(template) then
    label.wfSized = true
    Face(label, template)
  end
  return label
end

-- The width of the text a label shows now.
function Text.WidthOf(label)
  if not label or type(label.GetText) ~= "function" then return 0 end
  return Text.Width(Text.TemplateOf(label), label:GetText() or "")
end

-- One line in `room`: a smaller template of the same colour first, then "...".
function Text.SetFitted(label, value, room, keepSize)
  value = tostring(value or "")
  local base = label.wfBase or DEFAULT_TEMPLATE
  local chosen = base
  if not keepSize and Text.Width(base, value) > room then
    for _, ladder in ipairs(LADDERS) do
      local from
      for index = 1, #ladder do
        if ladder[index] == BaseOf(base) then from = index end
        if from and Global(ladder[index]) then
          chosen = label.wfSized and Text.Key(ladder[index]) or ladder[index]
          if Text.Width(chosen, value) <= room then break end
        end
      end
      if from then break end
    end
  end
  Text.SetTemplate(label, chosen)
  label:SetText(Text.Cut(Text.TemplateOf(label), value, room))
end

-- A wrapped block `width` wide; returns its height.
function Text.SetWrapped(label, value, width)
  local template = Text.TemplateOf(label)
  local wrapped, lines = Text.Wrap(template, value, width)
  label:SetWidth(width)
  label:SetText(wrapped)
  return lines * Text.LineHeight(template), lines
end
