-- Window: look up from anywhere the prices already read at the auction house. Opened with a
-- key (Bindings.xml: the player picks it in the game's keybinding menu, none is set by
-- default), /subasta window or the addon menu.
--
-- It only shows what Prices.lua and Names.lua saved, with how long ago each price was seen.
-- It asks the auction house for nothing, so it works anywhere, in combat too.

local _, ns = ...
local T = ns.Theme

local WIDTH, HEIGHT, PAD = 520, 460, 12
local TITLE_H, SEARCH_H, FOOTER_H = 36, 28, 28
local ROW_H, ICON = 30, 24
local SIDE_W = 84
local BAR_ROOM = 10                 -- right of the list, for its scroll bar
local LIST_W = WIDTH - 2 * PAD - 12 - BAR_ROOM
local AGE_W, PRICE_W = 90, 140
local MAX_ROWS = 100                -- more results than this only show how many are left
local OLD = 3 * 24 * 60 * 60        -- prices older than this are dimmed
local REFRESH = 1                   -- seconds between redraws while data is arriving
local AGE_REFRESH = 30              -- seconds between redraws otherwise ("x min ago")
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local SIDE_NAMES = { Alliance = "Alianza", Horde = "Horda", Neutral = "Neutral" }

BINDING_HEADER_AUCTIONTOOLS = "AuctionTools"
BINDING_NAME_AUCTIONTOOLS_TOGGLE = "Consultar precios de la subasta"

local window, search, list, message, footer, loading, ticker
local sideButtons = {}              -- "own" / "neutral" -> its button
local rows = {}                     -- result rows, reused
local hovered
local words, needle = {}, ""
local index                         -- items of the market shown (see buildIndex)
local folded = {}                   -- itemID -> name as compared in searches
local dirty, drawnAt = false, 0

------------------------------------------------------------------------------------------
-- Data
------------------------------------------------------------------------------------------

local ACCENTS = {
  ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
  ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n",
}

-- Lower case without Spanish accents, to search.
local function plainText(s)
  return (s:gsub("\195[\128-\191]", ACCENTS):lower())
end

local function currentSide()
  return ns.db.window.side == "Neutral" and "Neutral" or ns.PlayerSide() or "Neutral"
end

-- index = { market, ids = named items, variants = { [itemID] = true if it has random
-- suffixes }, count = all items, pending = items whose name is still to
-- come, unnamed = items the game gave no name for }
local function buildIndex()
  index = { market = ns.GetMarket(ns.MarketKey(currentSide())), ids = {}, variants = {}, count = 0,
    pending = 0, unnamed = 0 }
  if not index.market then return end
  for key in pairs(index.market.price) do
    if type(key) == "number" then
      index.count = index.count + 1
      local name = ns.db.names[key]
      if name then
        index.ids[#index.ids + 1] = key
        folded[key] = folded[key] or plainText(name)
      elseif ns.IsNamePending(key) then
        index.pending = index.pending + 1
      else
        index.unnamed = index.unnamed + 1
      end
    else
      local itemID = tonumber(key:match("^(%d+):"))
      if itemID then index.variants[itemID] = true end
    end
  end
end

local function matches(name)
  for _, word in ipairs(words) do
    if not name:find(word, 1, true) then return false end
  end
  return true
end

-- The exact name first, then names that start with the text, then the rest; each group
-- in alphabetical order.
local function findItems()
  local found, rank = {}, {}
  for _, itemID in ipairs(index.ids) do
    local name = folded[itemID]
    if matches(name) then
      found[#found + 1] = itemID
      rank[itemID] = name == needle and 1 or name:sub(1, #needle) == needle and 2 or 3
    end
  end
  table.sort(found, function(a, b)
    if rank[a] ~= rank[b] then return rank[a] < rank[b] end
    if folded[a] ~= folded[b] then return folded[a] < folded[b] end
    return a < b
  end)
  return found
end

------------------------------------------------------------------------------------------
-- Drawing
------------------------------------------------------------------------------------------

local function rowEnter(row)
  hovered = row
  row.highlight:Show()
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then
    GameTooltip:SetItemByID(row.itemID)
  else
    GameTooltip:SetHyperlink("item:" .. row.itemID)
  end
  GameTooltip:Show()
end

local function rowLeave(row)
  hovered = nil
  row.highlight:Hide()
  GameTooltip:Hide()
end

local function getRow(i)
  local row = rows[i]
  if row then return row end
  row = CreateFrame("Frame", nil, list.child)
  row:SetSize(LIST_W, ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  row:EnableMouse(true)
  row.highlight = row:CreateTexture(nil, "BACKGROUND")
  row.highlight:SetAllPoints()
  row.highlight:SetColorTexture(unpack(T.color.rowHover))
  row.highlight:Hide()
  local slot = CreateFrame("Frame", nil, row)
  slot:SetSize(ICON, ICON)
  slot:SetPoint("LEFT", 2, 0)
  T.Well(slot, T.color.slot, T.color.fieldBorder)
  row.icon = slot:CreateTexture(nil, "ARTWORK")
  row.icon:SetPoint("TOPLEFT", 1, -1)
  row.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.age = T.Text(row, T.size.small, T.color.textMuted)
  row.age:SetPoint("RIGHT", -4, 0)
  row.age:SetWidth(AGE_W)
  row.age:SetJustifyH("RIGHT")
  row.price = T.Text(row, T.size.numbers, T.color.text, "numbers")
  row.price:SetPoint("RIGHT", -4 - AGE_W, 0)
  row.price:SetWidth(PRICE_W)
  row.price:SetJustifyH("RIGHT")
  row.name = T.Text(row, T.size.text, T.color.text)
  row.name:SetPoint("LEFT", ICON + 10, 0)
  row.name:SetPoint("RIGHT", -4 - AGE_W - PRICE_W - 6, 0)
  row.name:SetJustifyH("LEFT")
  row:SetScript("OnEnter", rowEnter)
  row:SetScript("OnLeave", rowLeave)
  rows[i] = row
  return row
end

local function drawRow(i, itemID)
  local row = getRow(i)
  row.itemID = itemID
  local price, seen = ns.GetPrice(index.market, itemID)
  row.icon:SetTexture(C_Item.GetItemIconByID(itemID) or UNKNOWN_ICON)
  row.name:SetText(ns.db.names[itemID])
  local color = ITEM_QUALITY_COLORS[ns.db.quality[itemID] or 1] or ITEM_QUALITY_COLORS[1]
  row.name:SetTextColor(color.r, color.g, color.b)
  row.price:SetText((index.variants[itemID] and "desde " or "") .. GetMoneyString(price, true))
  row.age:SetText(ns.AgeText(seen))
  row:SetAlpha(time() - seen > OLD and 0.5 or 1)
  row:Show()
end

local function emptyMessage(total)
  if index.count == 0 then
    return currentSide() == "Neutral" and "Sin precios de la subasta neutral: visita a uno de sus subastadores."
      or "Todavía no hay precios: visita a un subastador."
  elseif #words == 0 then
    return "Escribe el nombre de un objeto o suéltalo sobre el buscador."
  elseif total == 0 then
    if index.pending > 0 then return "Nada por ahora: todavía se están cargando los nombres." end
    if index.unnamed > 0 then
      return ("Sin resultados (hay %s objetos de nombre desconocido)."):format(ns.Thousands(index.unnamed))
    end
    return "No se ha visto en la subasta en los últimos 30 días."
  end
end

local function draw()
  dirty, drawnAt = false, GetTime()
  local found = #words > 0 and findItems() or {}
  local shown = math.min(#found, MAX_ROWS)
  for i = 1, shown do drawRow(i, found[i]) end
  for i = shown + 1, #rows do rows[i]:Hide() end

  local text = emptyMessage(#found)
  if #found > shown then text = ("Y %s más: escribe algo más del nombre."):format(ns.Thousands(#found - shown)) end
  message:SetText(text or "")
  message:SetPoint("TOPLEFT", 6, -shown * ROW_H - 8)
  list:SetContentHeight(shown * ROW_H + (text and 30 or 0))

  sideButtons.own:SetSelected(currentSide() ~= "Neutral")
  sideButtons.neutral:SetSelected(currentSide() == "Neutral")
  local lastScan = index.market and index.market.lastScan or 0
  footer:SetText(("%s · %s objetos con precio"):format(
    lastScan > 0 and "Última lectura completa " .. ns.AgeText(lastScan) or "Sin ninguna lectura completa",
    ns.Thousands(index.count)))
  loading:SetText(index.pending > 0 and ("Cargando nombres: faltan %s"):format(ns.Thousands(index.pending)) or "")

  -- The item under the pointer may have changed place.
  if hovered then
    if hovered:IsShown() and hovered:IsMouseOver() then rowEnter(hovered) else rowLeave(hovered) end
  end
end

local function reload()
  buildIndex()
  draw()
end

-- Prices.lua and Names.lua call it when something changes; redrawn at most once a second.
function ns.PricesChanged() dirty = true end

local function refresh()
  if dirty or GetTime() - drawnAt > AGE_REFRESH then reload() end
end

------------------------------------------------------------------------------------------
-- Search box
------------------------------------------------------------------------------------------

local function setSearch(text)
  needle = plainText(text:match("^%s*(.-)%s*$"))
  words = {}
  for word in needle:gmatch("%S+") do words[#words + 1] = word end
end

-- An item link or number: searches for its name.
local function searchItem(item)
  local itemID = C_Item.GetItemInfoInstant(item)
  local name = itemID and (ns.db.names[itemID] or C_Item.GetItemNameByID(itemID))
  if name then search:SetText(name) end
end

-- An item dropped on the box; ClearCursor returns it to where it was.
local function receiveItem()
  local kind, itemID = GetCursorInfo()
  if kind ~= "item" then return end
  ClearCursor()
  searchItem(itemID)
end

-- Shift-click on an item while the search box has the cursor.
local function onInsertLink(text)
  if not (search and search:HasFocus()) or type(text) ~= "string" then return end
  if text:find("item:", 1, true) then searchItem(text) end
end

if ChatFrameUtil and ChatFrameUtil.InsertLink then
  hooksecurefunc(ChatFrameUtil, "InsertLink", onInsertLink)
elseif ChatEdit_InsertLink then
  hooksecurefunc("ChatEdit_InsertLink", onInsertLink)
end

local function createSearch()
  search = CreateFrame("EditBox", nil, window)
  search:SetPoint("TOPLEFT", PAD, -(TITLE_H + 10))
  search:SetSize(WIDTH - 2 * PAD - 2 * (SIDE_W + 6), SEARCH_H)
  T.Well(search, T.color.field, T.color.fieldBorder)
  T.SetFont(search, "text", T.size.text)
  search:SetTextColor(1, 1, 1)
  search:SetTextInsets(10, 10, 0, 0)
  search:SetAutoFocus(false)
  search:SetMaxLetters(80)
  local hint = T.Text(search, T.size.text, T.color.textMuted)
  hint:SetPoint("LEFT", 10, 0)
  hint:SetText("Buscar un objeto")
  search:SetScript("OnTextChanged", function(self)
    local text = self:GetText()
    hint:SetShown(text == "")
    setSearch(text)
    if not index then return end
    list:ScrollToTop()
    draw()
  end)
  search:SetScript("OnEnterPressed", search.ClearFocus)
  search:SetScript("OnEscapePressed", function() window:Hide() end)
  search:SetScript("OnReceiveDrag", receiveItem)
  search:SetScript("OnMouseUp", receiveItem)
end

------------------------------------------------------------------------------------------
-- Building
------------------------------------------------------------------------------------------

local function createSideButton(key, side, label, offset)
  local button = T.Tab(window, label, function()
    ns.db.window.side = side
    list:ScrollToTop()
    reload()
  end)
  button:SetSize(SIDE_W, SEARCH_H)
  button:SetPoint("TOPRIGHT", -PAD - offset, -(TITLE_H + 10))
  sideButtons[key] = button
end

local function onShow()
  reload()
  ticker = ticker or C_Timer.NewTicker(REFRESH, refresh)
  if InCombatLockdown() then return end -- the box would take the player's keys
  -- Next frame, so the key that opened the window is not typed in the box.
  C_Timer.After(0, function()
    if window:IsShown() then
      search:SetFocus()
      search:HighlightText()
    end
  end)
end

local function onHide()
  if ticker then ticker:Cancel(); ticker = nil end
  search:ClearFocus()
  if hovered then rowLeave(hovered) end
end

local function create()
  window = T.Panel(UIParent, "AuctionToolsWindow")
  window:Hide()
  window:SetSize(WIDTH, HEIGHT)
  window:SetFrameStrata("HIGH")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  local pos = ns.db.window.pos
  if pos then
    window:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
  else
    window:SetPoint("CENTER")
  end

  local bar = CreateFrame("Frame", nil, window)
  bar:SetPoint("TOPLEFT", 2, -2)
  bar:SetPoint("TOPRIGHT", -2, -2)
  bar:SetHeight(TITLE_H - 2)
  T.Well(bar, T.color.header, T.color.divider)
  local title = T.Text(bar, T.size.title, T.color.gold)
  title:SetPoint("CENTER")
  title:SetText("Precios de la subasta")
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() window:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    window:StopMovingOrSizing()
    local point, _, relPoint, x, y = window:GetPoint()
    ns.db.window.pos = { point = point, relPoint = relPoint, x = x, y = y }
  end)
  T.CloseButton(bar, function() window:Hide() end):SetPoint("RIGHT", -7, 0)

  createSearch()
  createSideButton("own", nil, SIDE_NAMES[ns.PlayerSide()] or "Tu facción", SIDE_W + 6)
  createSideButton("neutral", "Neutral", SIDE_NAMES.Neutral, 0)

  local top = TITLE_H + 10 + SEARCH_H + 10
  local well = CreateFrame("Frame", nil, window)
  well:SetPoint("TOPLEFT", PAD, -top)
  well:SetPoint("BOTTOMRIGHT", -PAD, FOOTER_H)
  T.Well(well, T.color.inset, T.color.sectionBorder)
  list = T.ScrollArea(well, 2 * ROW_H)
  list:SetPoint("TOPLEFT", 6, -6)
  list:SetSize(LIST_W, HEIGHT - top - FOOTER_H - 12)
  list.child:SetWidth(LIST_W)
  message = T.Text(list.child, T.size.text, T.color.textMuted)

  footer = T.Text(window, T.size.small, T.color.textMuted)
  footer:SetPoint("BOTTOMLEFT", PAD, 9)
  loading = T.Text(window, T.size.small, T.color.gold)
  loading:SetPoint("BOTTOMRIGHT", -PAD, 9)

  window:SetScript("OnShow", onShow)
  window:SetScript("OnHide", onHide)
  tinsert(UISpecialFrames, "AuctionToolsWindow") -- Esc closes it
end

function ns.ToggleWindow()
  if not ns.db then return end
  if not window then create() end
  window:SetShown(not window:IsShown())
end

-- Called by the key binding (Bindings.xml).
function AuctionTools_ToggleWindow() ns.ToggleWindow() end
