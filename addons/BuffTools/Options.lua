-- Settings window. A list of pages on the left and the page on the right, so new settings
-- only need a new row, or a new entry in PAGES. Same look as the other addons (Theme.lua).
-- Texts in Spanish, the player reads them.

local _, ns = ...
local T, Data, Box, Strip = ns.Theme, ns.Data, ns.Box, ns.Strip

local WIDTH, HEIGHT = 690, 544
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

local function checkBox(parent, x, onClick, y)
  local box = CreateFrame("Button", nil, parent, "BackdropTemplate")
  box:SetSize(16, 16)
  box:SetPoint("CENTER", parent, "LEFT", x, y or 0)
  T.Inset(box)
  local mark = box:CreateTexture(nil, "ARTWORK")
  T.Gradient(mark, T.color.barTop, T.color.barBottom)
  box:SetScript("OnClick", onClick)
  -- `checked` is true, false or "some": a header whose rows are not all alike shows a dash.
  function box:SetState(checked, enabled)
    local inset = checked == "some" and 7 or 4
    mark:ClearAllPoints()
    mark:SetPoint("TOPLEFT", 4, -inset)
    mark:SetPoint("BOTTOMRIGHT", -4, inset)
    mark:SetShown(checked ~= false)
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

  y = header(page, y - 4, PAGE_WIDTH, "Caja original del juego")
  y = choiceRow(page, y, "La caja del juego", "hideOriginal", {
    { value = false, text = "Se ve" }, { value = true, text = "Oculta" } })

  y = header(page, y - 4, PAGE_WIDTH, "Posición")
  local move = flatButton(page, 200, nil, function() ns.SetUnlocked(not ns.unlocked) end)
  move:SetPoint("TOPLEFT", 8, y)
  flatButton(page, 200, "Volver a lo de fábrica", ns.ResetBox):SetPoint("TOPLEFT", 216, y)
  refreshers[#refreshers + 1] = function()
    move.caption:SetText(ns.unlocked and "Bloquear la caja" or "Mover la caja")
  end
end

------------------------------------------------------------------------------------------
-- Table of buffs with columns of boxes
------------------------------------------------------------------------------------------

local TABLE_WIDTH, HEAD = PAGE_WIDTH - 20, 44

-- Scroll area with a bar in the theme's colours; the mouse wheel moves it too. Returns the
-- function that puts a content in it.
local function scrollArea(page, top, bottom)
  local scroll = CreateFrame("ScrollFrame", nil, page)
  scroll:SetPoint("TOPLEFT", 0, -top)
  scroll:SetPoint("BOTTOMRIGHT", -16, bottom)
  local bar = CreateFrame("Slider", nil, page, "BackdropTemplate")
  bar:SetPoint("TOPRIGHT", 0, -top)
  bar:SetPoint("BOTTOMRIGHT", 0, bottom)
  bar:SetWidth(10)
  T.Inset(bar)
  bar:SetOrientation("VERTICAL")
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetSize(8, 40)
  local c = T.color.barBottom
  thumb:SetColorTexture(c[1], c[2], c[3], 1)
  bar:SetThumbTexture(thumb)
  bar:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * ROW * 2) end)
  return function(content, height)
    content:SetParent(scroll)
    scroll:SetScrollChild(content)
    bar:SetMinMaxValues(0, math.max(height - (PAGE_HEIGHT - top - bottom), 0))
    bar:SetValue(0)
  end
end

local function buffRow(content, y, entry, columns, updates)
  local row = CreateFrame("Frame", nil, content)
  row:SetSize(TABLE_WIDTH, ROW)
  row:SetPoint("TOPLEFT", 0, y)
  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("LEFT", 6, 0)
  icon:SetTexture((C_Spell.GetSpellTexture(entry.icon)))
  local name = label(row, T.size.text, T.color.text,
    entry.label or C_Spell.GetSpellName(entry.icon) or entry.key)
  name:SetPoint("LEFT", icon, "RIGHT", 8, 0)
  name:SetWidth(columns[1].x - 62)
  name:SetJustifyH("LEFT")
  name:SetWordWrap(false)
  for _, column in ipairs(columns) do
    local box = checkBox(row, column.x, function()
      column.set(entry, not column.get(entry))
      changed()
    end)
    updates[#updates + 1] = function() box:SetState(column.get(entry), column.enabled(entry)) end
  end
  return row
end

-- What the box of a header shows: true or false when every row that counts is alike, "some"
-- when not, and whether there is any row to change.
local function bulkState(entries, column)
  local on, off, any = false, false, false
  for _, entry in ipairs(entries) do
    if column.enabled(entry) then
      local checked = column.get(entry)
      if checked then on = true elseif not entry.blessing then off = true end
      any = true
    end
  end
  return on and off and "some" or on, any
end

-- With some marked and others not, the first click marks them all; the next one, none.
-- The three blessings are left out when marking: "Bendición (una por paladín)" covers them, and
-- one paladin alone could never fill the three.
local function bulkClick(entries, column)
  local mark = bulkState(entries, column) ~= true
  for _, entry in ipairs(entries) do
    if column.enabled(entry) and not (mark and entry.blessing) then column.set(entry, mark) end
  end
  changed()
end

-- `columns`: { x =, title =, get =, set =, enabled =, bulk = box in the header }.
-- `getSections` returns { { title =, entries =, empty = text, onRow = function(row, entry) } }.
-- Returns the function that builds the rows again.
local function buffTable(page, bottom, title, columns, getSections)
  local head = CreateFrame("Frame", nil, page, "BackdropTemplate")
  head:SetSize(TABLE_WIDTH, HEAD - 4)
  head:SetPoint("TOPLEFT", 0, 0)
  T.Section(head)
  label(head, T.size.text, T.color.gold, title):SetPoint("LEFT", 8, 0)
  local entries, updates, content = {}, {}, nil
  for _, column in ipairs(columns) do
    label(head, T.size.small, T.color.gold, column.title)
      :SetPoint("CENTER", head, "LEFT", column.x, column.bulk and 10 or 0)
    if column.bulk then
      column.box = checkBox(head, column.x, function() bulkClick(entries, column) end, -8)
    end
  end
  local show = scrollArea(page, HEAD, bottom)

  local function rebuild()
    if content then content:Hide() end
    content = CreateFrame("Frame", nil, page)
    entries, updates = {}, {}
    local y = 0
    for _, section in ipairs(getSections()) do
      y = header(content, y, TABLE_WIDTH, section.title)
      for _, entry in ipairs(section.entries) do
        entries[#entries + 1] = entry
        local row = buffRow(content, y, entry, columns, updates)
        if section.onRow then section.onRow(row, entry) end
        y = y - ROW
      end
      if #section.entries == 0 then
        label(content, T.size.text, T.color.textDisabled, section.empty):SetPoint("TOPLEFT", 8, y - 5)
        y = y - ROW
      end
      y = y - 6
    end
    content:SetSize(TABLE_WIDTH, -y)
    show(content, -y)
  end
  rebuild()
  refreshers[#refreshers + 1] = function()
    for _, update in ipairs(updates) do update() end
    for _, column in ipairs(columns) do
      if column.box then column.box:SetState(bulkState(entries, column)) end
    end
  end
  return rebuild
end

-- Only true values are saved: the defaults are "not kept" and "only if obtainable".
local function kept(entry) return ns.charDB.missing[entry.key] == true end
local function setKept(entry, on) ns.charDB.missing[entry.key] = on or nil end
local function onlyObtainable(entry) return kept(entry) and not ns.charDB.always[entry.key] end
local function setObtainable(entry, on) ns.charDB.always[entry.key] = not on or nil end

local function filtered(list, test)
  local result = {}
  for _, entry in ipairs(list) do
    if test(entry) then result[#result + 1] = entry end
  end
  return result
end

------------------------------------------------------------------------------------------
-- Page: faded buffs
------------------------------------------------------------------------------------------

local function buildFadedPage(page)
  local _, class = UnitClass("player")
  buffTable(page, 40, "Dejar un icono apagado…", {
    { x = 320, title = "si me falta", bulk = true,
      get = kept, set = setKept, enabled = function() return true end },
    { x = 430, title = "solo si es obtenible", bulk = true,
      get = onlyObtainable, set = setObtainable, enabled = kept },
  }, function()
    local group = { ns.ANY_BLESSING }
    for _, entry in ipairs(Data.group) do group[#group + 1] = entry end
    return {
      { title = "Tus bufos", empty = "Tu clase no tiene ninguno en la lista.",
        entries = filtered(Data.own, function(entry) return entry.class == class end) },
      { title = "Bufos de grupo", entries = group },
    }
  end)
  note(page, -PAGE_HEIGHT + 32, 0, "Solo para este personaje. «Obtenible»: te lo puedes poner tú, o hay alguien\n"
    .. "en tu grupo que puede.")
end

------------------------------------------------------------------------------------------
-- Page: the player's own strip
------------------------------------------------------------------------------------------

local function buildStripPage(page)
  local _, class = UnitClass("player")
  local rebuild
  local function forgetButton(row, entry)
    local button = T.CloseButton(row, function()
      Strip.Forget(entry)
      rebuild()
      changed()
    end)
    button:SetPoint("LEFT", TABLE_WIDTH - 22, 0)
  end
  rebuild = buffTable(page, 72, "Bufo", {
    { x = 270, title = "en mi franja", get = Strip.Has, set = Strip.Set,
      enabled = function() return true end },
    { x = 350, title = "apagado si falta", bulk = true, get = kept, set = setKept,
      enabled = function(entry) return Strip.Has(entry) and entry.category ~= "heals" end },
    { x = 435, title = "si obtenible", bulk = true, get = onlyObtainable, set = setObtainable,
      enabled = function(entry)
        return Strip.Has(entry) and kept(entry) and entry.category ~= "heals" and entry.category ~= "custom"
      end },
  }, function()
    local mine = filtered(Data.track, function(entry) return entry.class == class end)
    for _, entry in ipairs(Data.own) do
      if entry.class == class then mine[#mine + 1] = entry end
    end
    local others = filtered(Data.track, function(entry) return entry.class ~= class and not entry.own end)
    for _, entry in ipairs(Data.group) do others[#others + 1] = entry end
    return {
      { title = "De tu clase", entries = mine, empty = "Tu clase no tiene ninguno en la lista." },
      { title = "Añadidos por ti", entries = Strip.Custom(), onRow = forgetButton,
        empty = "Ninguno. Usa el botón de abajo." },
      { title = "De otros jugadores", entries = others },
      { title = "Curas y escudos", entries = Data.heals },
    }
  end)

  local add
  add = flatButton(page, 220, "Añadir un bufo que llevo puesto", function()
    local worn = Strip.Worn()
    if not worn then
      ns.p("en combate el juego no deja leer los bufos; prueba al terminar.")
      return
    end
    MenuUtil.CreateContextMenu(add, function(_, menu)
      menu:CreateTitle(#worn > 0 and "Bufos que llevas puestos" or "No llevas ninguno más")
      for _, buff in ipairs(worn) do
        menu:CreateButton(("|T%s:16|t %s"):format(tostring(buff.icon), buff.name), function()
          Strip.Add(buff.id)
          rebuild()
          changed()
        end)
      end
    end)
  end)
  add:SetPoint("TOPLEFT", 0, -PAGE_HEIGHT + 64)
  note(page, -PAGE_HEIGHT + 32, 0, "Es la primera línea de la caja: delante los que dejan icono apagado, y en el orden en que\n"
    .. "los marques. Un bufo de tu franja sale solo ahí. Solo para este personaje.")
end

------------------------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------------------------

local PAGES = {
  { title = "Caja", build = buildBoxPage },
  { title = "Mi franja", build = buildStripPage },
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
