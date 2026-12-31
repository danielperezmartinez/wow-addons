-- Settings window. A list of pages on the left and the page on the right, so new settings
-- only need a new row, or a new entry in PAGES. Same look as the other addons (Theme.lua).
-- Texts in Spanish, the player reads them.

local _, ns = ...
local T, Data, Box = ns.Theme, ns.Data, ns.Box

local WIDTH, HEIGHT = 640, 480
local MENU_WIDTH, TOP = 130, 48
local PAGE_WIDTH, PAGE_HEIGHT = WIDTH - MENU_WIDTH - 44, HEIGHT - TOP - 16
local ROW = 26

local window
local refreshers = {} -- functions that bring the controls up to date

local function refresh()
  for _, update in ipairs(refreshers) do update() end
end

-- After any change: apply it, and say so when it has to wait.
local function changed()
  refresh()
  ns.ApplyOptions()
  if Box.pending then ns.p("el cambio se aplicará al terminar el combate.") end
end
ns.RefreshOptions = function() if window then refresh() end end

------------------------------------------------------------------------------------------
-- Controls
------------------------------------------------------------------------------------------

local function label(parent, size, color, text)
  local fontString = parent:CreateFontString(nil, "OVERLAY")
  T.SetFont(fontString, "text", size)
  T.SetColor(fontString, color)
  if text then fontString:SetText(text) end
  return fontString
end

local function note(parent, y, height, text)
  local fontString = label(parent, T.size.small, T.color.textMuted, text)
  fontString:SetPoint("TOPLEFT", 8, y)
  fontString:SetWidth(PAGE_WIDTH - 16)
  fontString:SetJustifyH("LEFT")
  return y - height
end

local function header(parent, y, width, text)
  local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  bar:SetSize(width, 22)
  bar:SetPoint("TOPLEFT", 0, y)
  T.Section(bar)
  label(bar, T.size.text, T.color.gold, text):SetPoint("LEFT", 8, 0)
  return y - 28
end

-- Flat button; SetSelected marks the chosen one of a set.
local function flatButton(parent, width, text, onClick)
  local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
  button:SetSize(width, 22)
  T.Inset(button)
  local caption = label(button, T.size.text, T.color.text, text)
  caption:SetPoint("CENTER")
  button.caption = caption
  button:SetScript("OnClick", onClick)
  function button:SetSelected(selected)
    local edge = selected and T.color.frameLight or T.color.insetBorder
    self:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
    T.SetColor(caption, selected and T.color.gold or T.color.textMuted)
  end
  return button
end

-- A row to pick one of several values. `text` and each choice's text may be functions, for
-- rows whose words depend on another setting.
local function choiceRow(parent, y, text, key, choices)
  local title = label(parent, T.size.text, T.color.text)
  title:SetPoint("TOPLEFT", 8, y - 4)
  local buttons, x, width = {}, 200, (PAGE_WIDTH - 200 - (#choices - 1) * 4) / #choices
  for i, choice in ipairs(choices) do
    local button = flatButton(parent, width, nil, function()
      ns.db[key] = choice.value
      changed()
    end)
    button:SetPoint("TOPLEFT", x, y)
    x = x + width + 4
    buttons[i] = button
  end
  refreshers[#refreshers + 1] = function()
    title:SetText(type(text) == "function" and text() or text)
    for i, choice in ipairs(choices) do
      buttons[i].caption:SetText(type(choice.text) == "function" and choice.text() or choice.text)
      buttons[i]:SetSelected(ns.db[key] == choice.value)
    end
  end
  return y - 28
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

------------------------------------------------------------------------------------------
-- Page: the box
------------------------------------------------------------------------------------------

-- Small drawing of the box: each line with its first icons numbered in the order they appear.
local PREVIEW_CELLS, PREVIEW_LINES = 5, 3
local function preview(parent, y)
  local size, step, height = 18, 22, 126
  local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  frame:SetSize(height, height)
  frame:SetPoint("TOPLEFT", 200, y)
  T.Inset(frame)
  local cells = {}
  for line = 0, PREVIEW_LINES - 1 do
    for cell = 0, PREVIEW_CELLS - 1 do
      local square = frame:CreateTexture(nil, "ARTWORK")
      square:SetSize(size, size)
      local c = line == 0 and T.color.barBottom or T.color.insetBorder
      square:SetColorTexture(c[1], c[2], c[3], 1)
      local number = label(frame, T.size.small, line == 0 and T.color.text or T.color.textMuted, tostring(cell + 1))
      number:SetPoint("CENTER", square, "CENTER")
      cells[#cells + 1] = { square = square, line = line, cell = cell }
    end
  end
  local text = label(parent, T.size.small, T.color.textMuted,
    "Así se llena la caja.\nEl 1 es el primer icono de cada línea; la primera línea va resaltada.")
  text:SetPoint("TOPLEFT", 8, y - 4)
  text:SetWidth(180)
  text:SetJustifyH("LEFT")
  refreshers[#refreshers + 1] = function()
    local g = Box.Geometry(ns.db)
    g.stepX, g.stepY = step, step
    for _, item in ipairs(cells) do
      local x, dy = Box.Offset(g, item.line, item.cell)
      item.square:ClearAllPoints()
      item.square:SetPoint(g.corner, frame, g.corner, x + (g.right and 10 or -10), dy + (g.up and 10 or -10))
    end
  end
  return y - height - 10
end

local function buildBoxPage(page)
  local function vertical() return ns.db.vertical end
  local y = header(page, 0, PAGE_WIDTH, "Dirección")
  y = choiceRow(page, y, "Cada categoría es", "vertical", {
    { value = false, text = "Una fila" }, { value = true, text = "Una columna" } })
  -- `right` and `up` swap roles with the orientation: one moves the icons, the other the lines.
  y = choiceRow(page, y, function()
    return vertical() and "Las columnas se añaden hacia" or "Los iconos salen hacia"
  end, "right", { { value = false, text = "La izquierda" }, { value = true, text = "La derecha" } })
  y = choiceRow(page, y, function()
    return vertical() and "Los iconos salen hacia" or "Las filas se añaden hacia"
  end, "up", { { value = false, text = "Abajo" }, { value = true, text = "Arriba" } })
  y = preview(page, y - 4)

  y = header(page, y, PAGE_WIDTH, "Tamaño")
  local scales, counts = {}, {}
  for _, value in ipairs({ 0.8, 1, 1.2, 1.4, 1.6 }) do
    scales[#scales + 1] = { value = value, text = ("%d %%"):format(value * 100 + 0.5) }
  end
  for _, value in ipairs({ 6, 8, 10, 12, 16 }) do
    counts[#counts + 1] = { value = value, text = tostring(value) }
  end
  y = choiceRow(page, y, "Tamaño de los iconos", "scale", scales)
  y = choiceRow(page, y, function()
    return vertical() and "Iconos por columna" or "Iconos por fila"
  end, "perRow", counts)
  y = note(page, y, 18, "El límite solo parte «Todo lo demás», no las otras categorías.")

  y = header(page, y - 4, PAGE_WIDTH, "Posición")
  local move = flatButton(page, 200, nil, function() ns.SetUnlocked(not ns.unlocked) end)
  move:SetPoint("TOPLEFT", 8, y)
  flatButton(page, 200, "Volver a lo de fábrica", ns.ResetBox):SetPoint("TOPLEFT", 216, y)
  refreshers[#refreshers + 1] = function()
    move.caption:SetText(ns.unlocked and "Bloquear la caja" or "Mover la caja")
  end
end

------------------------------------------------------------------------------------------
-- Page: faded buffs
------------------------------------------------------------------------------------------

local MISSING_X, ALWAYS_X = 285, 385 -- centres of the two columns of boxes

-- Only true values are saved: the defaults are "not kept" and "only if obtainable".
local function toggle(set, key)
  set[key] = not set[key] or nil
  changed()
end

local function buffRow(content, y, width, entry)
  local row = CreateFrame("Frame", nil, content)
  row:SetSize(width, ROW)
  row:SetPoint("TOPLEFT", 0, y)
  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("LEFT", 6, 0)
  icon:SetTexture((C_Spell.GetSpellTexture(entry.icon)))
  local name = label(row, T.size.text, T.color.text,
    entry.label or C_Spell.GetSpellName(entry.icon) or entry.key)
  name:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  name:SetWidth(MISSING_X - 50)
  name:SetJustifyH("LEFT")
  name:SetWordWrap(false)
  local key = entry.key
  local missing = checkBox(row, MISSING_X, function() toggle(ns.charDB.missing, key) end)
  local obtainable = checkBox(row, ALWAYS_X, function() toggle(ns.charDB.always, key) end)
  refreshers[#refreshers + 1] = function()
    local kept = ns.charDB.missing[key] == true
    missing:SetState(kept, true)
    obtainable:SetState(kept and not ns.charDB.always[key], kept)
  end
  return y - ROW
end

-- Scroll area with a bar in the theme's colours; the mouse wheel moves it too.
local function scrollArea(page, top, contentHeight, content)
  local scroll = CreateFrame("ScrollFrame", nil, page)
  scroll:SetPoint("TOPLEFT", 0, top)
  scroll:SetPoint("BOTTOMRIGHT", -16, 0)
  content:SetParent(scroll)
  scroll:SetScrollChild(content)
  local bar = CreateFrame("Slider", nil, page, "BackdropTemplate")
  bar:SetPoint("TOPRIGHT", 0, top)
  bar:SetPoint("BOTTOMRIGHT", 0, 0)
  bar:SetWidth(10)
  T.Inset(bar)
  bar:SetOrientation("VERTICAL")
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetSize(8, 40)
  local c = T.color.barBottom
  thumb:SetColorTexture(c[1], c[2], c[3], 1)
  bar:SetThumbTexture(thumb)
  bar:SetMinMaxValues(0, math.max(contentHeight - (PAGE_HEIGHT + top), 0))
  bar:SetValue(0)
  bar:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * ROW * 2) end)
end

local function buildFadedPage(page)
  note(page, 0, 0, "Bufos que dejan un icono apagado si te faltan, en este personaje.\n"
    .. "«Obtenible»: te lo puedes poner tú, o hay alguien en tu grupo que puede.")
  local function column(x, text)
    local title = label(page, T.size.small, T.color.gold, text)
    title:SetPoint("CENTER", page, "TOPLEFT", x, -48)
    title:SetWidth(96)
  end
  column(MISSING_X, "Apagado si me falta")
  column(ALWAYS_X, "Solo si es obtenible")

  local width = PAGE_WIDTH - 20
  local content = CreateFrame("Frame", nil, page)
  local _, class = UnitClass("player")
  local y = header(content, 0, width, "Tus bufos")
  local first = y
  for _, entry in ipairs(Data.own) do
    if entry.class == class then y = buffRow(content, y, width, entry) end
  end
  if y == first then
    label(content, T.size.text, T.color.textDisabled, "Tu clase no tiene ninguno en la lista.")
      :SetPoint("TOPLEFT", 8, y - 5)
    y = y - ROW
  end
  y = header(content, y - 6, width, "Bufos de grupo")
  y = buffRow(content, y, width, ns.ANY_BLESSING)
  for _, entry in ipairs(Data.group) do y = buffRow(content, y, width, entry) end
  content:SetSize(width, -y)
  scrollArea(page, -68, -y, content)
end

------------------------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------------------------

local PAGES = {
  { title = "Caja", build = buildBoxPage },
  { title = "Bufos apagados", build = buildFadedPage },
}

local function selectPage(index)
  for i, page in ipairs(PAGES) do
    page.frame:SetShown(i == index)
    page.button:SetSelected(i == index)
  end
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

  label(window, T.size.title, T.color.gold, "BuffTools"):SetPoint("TOP", 0, -14)
  T.CloseButton(window, function() window:Hide() end):SetPoint("TOPRIGHT", -8, -8)

  for i, page in ipairs(PAGES) do
    page.button = flatButton(window, MENU_WIDTH, page.title, function() selectPage(i) end)
    page.button:SetPoint("TOPLEFT", 14, -TOP - (i - 1) * 26)
    page.frame = CreateFrame("Frame", nil, window)
    page.frame:SetSize(PAGE_WIDTH, PAGE_HEIGHT)
    page.frame:SetPoint("TOPLEFT", MENU_WIDTH + 28, -TOP)
    page.build(page.frame)
  end
  selectPage(1)
  window:SetScript("OnShow", refresh)
end

function ns.ToggleOptions()
  if not window then build() end
  window:SetShown(not window:IsShown())
end
