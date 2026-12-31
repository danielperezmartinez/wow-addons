-- Options window: for each buff, whether to keep a faded icon when it is missing and whether
-- to do so only when somebody could give it. Same look as the other addons (Theme.lua).
-- Texts in Spanish, the player reads them.

local _, ns = ...
local T, Data = ns.Theme, ns.Data

local WIDTH, HEIGHT, ROW = 470, 460, 26
local MISSING_X, ALWAYS_X = 270, 365 -- centres of the two columns of boxes

local window, rows

local function label(parent, size, color, text)
  local fontString = parent:CreateFontString(nil, "OVERLAY")
  T.SetFont(fontString, "text", size)
  T.SetColor(fontString, color)
  if text then fontString:SetText(text) end
  return fontString
end

local function checkBox(parent, x, onClick)
  local box = CreateFrame("Button", nil, parent, "BackdropTemplate")
  box:SetSize(16, 16)
  box:SetPoint("CENTER", parent, "LEFT", x, 0)
  T.Inset(box)
  local mark = box:CreateTexture(nil, "ARTWORK")
  mark:SetPoint("TOPLEFT", 4, -4)
  mark:SetPoint("BOTTOMRIGHT", -4, 4)
  T.Gradient(mark, T.color.barTop, T.color.barBottom)
  box:SetScript("OnClick", onClick)
  function box:SetState(checked, enabled)
    mark:SetShown(checked)
    self:SetEnabled(enabled)
    self:SetAlpha(enabled and 1 or 0.3)
  end
  return box
end

local function refresh()
  local options = ns.charDB
  for _, row in ipairs(rows) do
    local key = row.entry.key
    local missing = options.missing[key] == true
    row.missing:SetState(missing, true)
    row.obtainable:SetState(missing and not options.always[key], missing)
  end
end

-- Only true values are saved: the defaults are "not kept" and "only if obtainable".
local function toggle(set, key)
  set[key] = not set[key] or nil
  refresh()
  ns.Box.Apply()
  if ns.Box.pending then ns.p("el cambio se aplicará al terminar el combate.") end
end

local function entryName(entry)
  return entry.label or C_Spell.GetSpellName(entry.icon) or entry.key
end

local function addHeader(content, y, text)
  local header = CreateFrame("Frame", nil, content, "BackdropTemplate")
  header:SetSize(WIDTH - 44, 22)
  header:SetPoint("TOPLEFT", 0, y)
  T.Section(header)
  label(header, T.size.text, T.color.gold, text):SetPoint("LEFT", 8, 0)
  return y - 26
end

local function addRow(content, y, entry)
  local row = CreateFrame("Frame", nil, content)
  row:SetSize(WIDTH - 44, ROW)
  row:SetPoint("TOPLEFT", 0, y)
  row.entry = entry
  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("LEFT", 6, 0)
  icon:SetTexture((C_Spell.GetSpellTexture(entry.icon)))
  local name = label(row, T.size.text, T.color.text, entryName(entry))
  name:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  name:SetWidth(MISSING_X - 50)
  name:SetJustifyH("LEFT")
  name:SetWordWrap(false)
  row.missing = checkBox(row, MISSING_X, function() toggle(ns.charDB.missing, entry.key) end)
  row.obtainable = checkBox(row, ALWAYS_X, function() toggle(ns.charDB.always, entry.key) end)
  rows[#rows + 1] = row
  return y - ROW
end

local function build()
  window = CreateFrame("Frame", "BuffToolsOptions", UIParent, "BackdropTemplate")
  window:SetSize(WIDTH, HEIGHT)
  window:SetPoint("CENTER")
  window:SetFrameStrata("DIALOG")
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  T.Panel(window)
  window:Hide()
  tinsert(UISpecialFrames, "BuffToolsOptions") -- closes with Esc

  label(window, T.size.title, T.color.gold, "Bufos que quieres ver apagados"):SetPoint("TOP", 0, -12)
  T.CloseButton(window, function() window:Hide() end):SetPoint("TOPRIGHT", -8, -8)
  local help = label(window, T.size.small, T.color.textMuted,
    "Solo para este personaje. «Obtenible»: te lo puedes poner tú, o hay alguien en tu grupo que puede.")
  help:SetPoint("TOP", 0, -34)
  help:SetWidth(WIDTH - 40)

  local function column(x, text)
    local title = label(window, T.size.small, T.color.gold, text)
    title:SetPoint("CENTER", window, "TOPLEFT", 16 + x, -74)
    title:SetWidth(92)
  end
  column(MISSING_X, "Apagado si me falta")
  column(ALWAYS_X, "Solo si es obtenible")

  local scroll = CreateFrame("ScrollFrame", nil, window)
  scroll:SetPoint("TOPLEFT", 16, -92)
  scroll:SetPoint("BOTTOMRIGHT", -28, 14)
  local content = CreateFrame("Frame", nil, scroll)
  scroll:SetScrollChild(content)

  rows = {}
  local _, class = UnitClass("player")
  local y = addHeader(content, 0, "Tus bufos")
  local first = y
  for _, entry in ipairs(Data.own) do
    if entry.class == class then y = addRow(content, y, entry) end
  end
  if y == first then
    label(content, T.size.text, T.color.textDisabled, "Tu clase no tiene ninguno en la lista.")
      :SetPoint("TOPLEFT", 8, y - 5)
    y = y - ROW
  end
  y = addHeader(content, y - 6, "Bufos de grupo")
  y = addRow(content, y, ns.ANY_BLESSING)
  for _, entry in ipairs(Data.group) do y = addRow(content, y, entry) end
  content:SetSize(WIDTH - 44, -y)

  -- Scroll bar: a slider with the theme's colours, also moved by the mouse wheel.
  local viewHeight = HEIGHT - 92 - 14
  local range = math.max(-y - viewHeight, 0)
  local bar = CreateFrame("Slider", nil, window, "BackdropTemplate")
  bar:SetPoint("TOPRIGHT", -12, -92)
  bar:SetPoint("BOTTOMRIGHT", -12, 14)
  bar:SetWidth(10)
  T.Inset(bar)
  bar:SetOrientation("VERTICAL")
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetSize(8, 40)
  local c = T.color.barBottom
  thumb:SetColorTexture(c[1], c[2], c[3], 1)
  bar:SetThumbTexture(thumb)
  bar:SetMinMaxValues(0, range)
  bar:SetValue(0)
  bar:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * ROW * 2) end)
  window:SetScript("OnShow", refresh)
end

function ns.ToggleOptions()
  if not window then build() end
  window:SetShown(not window:IsShown())
end
