-- Window: what each character keeps in its bags, bank and mail, one tab per character,
-- to look at from any other character. Opened with a key (Bindings.xml: the player picks it
-- in the game's keybinding menu, none is set by default), /roster window or the addon menu.
--
-- It only shows what RosterReport.lua saved: totals per item, as last seen, with the date.
-- Nothing can be moved or used from here. Works in combat too, since it reads no game data.
--
-- Its own settings (tab order, position) live in RosterReportUI, apart from
-- RosterReportDB, so the data format and the export are not affected:
--   RosterReportUI = { order = { "First Surname", ... }, pos = { point, relPoint, x, y } }

local _, ns = ...
local T = ns.Theme

local WIDTH, HEIGHT, PAD = 880, 600, 12
local TITLE_H, SEARCH_H, SECTION_H = 36, 28, 26
local TAB_W, TAB_H, TAB_GAP = 172, 48, 4
local SLOT, SLOT_GAP = 40, 5
local BAR_ROOM = 10                 -- right of a scroll area, for its bar
local DRAG_REFRESH = 0.05           -- seconds between updates while a tab is dragged
local INNER = WIDTH - 2 * PAD - TAB_W - BAR_ROOM - 8 - 2 * PAD - BAR_ROOM
local COLUMNS = math.floor((INNER + SLOT_GAP) / (SLOT + SLOT_GAP))

local PLACES = {
  { key = "bags", title = "Bolsas", short = "bolsas" },
  { key = "bank", title = "Banco", short = "banco", never = "Abre el banco una vez con %s para verlo aquí." },
  { key = "mail", title = "Correo", short = "correo", never = "Abre el buzón una vez con %s para verlo aquí." },
}

BINDING_HEADER_ROSTERREPORT = "RosterReport"
BINDING_NAME_ROSTERREPORT_TOGGLE = "Inventario de tus personajes"

local window, search, summary, tabArea, content, nameText, classText, moneyText
local tabs = {}                     -- character key -> its tab button
local sections = {}                 -- place key -> its header and note
local slots = {}                    -- item buttons, reused
local selected, needle = nil, ""
local order = {}                    -- character keys as shown
local dragged, hovered

------------------------------------------------------------------------------------------
-- Data helpers
------------------------------------------------------------------------------------------

local function settings()
  if type(RosterReportUI) ~= "table" then RosterReportUI = {} end
  return RosterReportUI
end

local ACCENTS = {
  ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ú"] = "u", ["ü"] = "u", ["ñ"] = "n",
  ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ñ"] = "n",
}

-- Lower case without Spanish accents, to search.
local function plainText(s)
  return (s:gsub("\195[\128-\191]", ACCENTS):lower())
end

local function matches(db, id)
  if needle == "" then return true end
  local name = db.items[id] and db.items[id].name
  return name ~= nil and plainText(name):find(needle, 1, true) ~= nil
end

-- How many different items of a character match the search.
local function countMatches(db, c)
  local found, n = {}, 0
  for _, place in ipairs(PLACES) do
    for id in pairs(c[place.key] or {}) do
      if not found[id] and matches(db, id) then
        found[id] = true
        n = n + 1
      end
    end
  end
  return n
end

-- The player's tab order; characters not placed yet go last, highest level first.
local function refreshOrder(db)
  local list, placed = {}, {}
  local saved = settings().order
  for _, key in ipairs(type(saved) == "table" and saved or {}) do
    if db.chars[key] and not placed[key] then
      placed[key] = true
      list[#list + 1] = key
    end
  end
  local rest = {}
  for key in pairs(db.chars) do
    if not placed[key] then rest[#rest + 1] = key end
  end
  table.sort(rest, function(a, b)
    local la, lb = db.chars[a].level or 0, db.chars[b].level or 0
    if la ~= lb then return la > lb end
    return a < b
  end)
  for _, key in ipairs(rest) do list[#list + 1] = key end
  order = list
end

local function firstName(key) return key:match("^(%S+)") or key end

-- The first name, or the full name when two characters share it.
local function shortName(key)
  local first = firstName(key)
  for _, other in ipairs(order) do
    if other ~= key and firstName(other) == first then return key end
  end
  return first
end

local function classColor(c)
  local color = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
  if color then return { color.r, color.g, color.b } end
  return T.color.text
end

local function qualityColor(quality)
  local color = quality and quality ~= 1 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if color then return { color.r, color.g, color.b } end
  return T.color.fieldBorder
end

local function itemIcon(id)
  local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
  return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Items of a place, grouped by kind, then best quality first, then by name.
local function sortedItems(db, items)
  local list = {}
  for id in pairs(items or {}) do list[#list + 1] = id end
  local none = {}
  table.sort(list, function(a, b)
    local x, y = db.items[a] or none, db.items[b] or none
    if (x.classID or 99) ~= (y.classID or 99) then return (x.classID or 99) < (y.classID or 99) end
    if (x.subclassID or 99) ~= (y.subclassID or 99) then return (x.subclassID or 99) < (y.subclassID or 99) end
    if (x.quality or 0) ~= (y.quality or 0) then return (x.quality or 0) > (y.quality or 0) end
    if (x.name or "") ~= (y.name or "") then return (x.name or "") < (y.name or "") end
    return a < b
  end)
  return list
end

local function lastSeen(c, place)
  local seen = c.seen and c.seen[place]
  local sent = place == "mail" and c.seen and c.seen.mailSent
  if sent and sent > (seen or 0) then return sent end
  return seen
end

local function seenText(when)
  local day = date("%Y%m%d", when)
  if day == date("%Y%m%d") then return "Visto: hoy, " .. date("%H:%M", when) end
  if day == date("%Y%m%d", time() - 86400) then return "Visto: ayer, " .. date("%H:%M", when) end
  return "Visto: " .. date("%d/%m/%Y, %H:%M", when)
end

------------------------------------------------------------------------------------------
-- Item tooltip: the game's own, plus who has the item. Only for this window's items.
------------------------------------------------------------------------------------------

local function addOwners(tooltip, id)
  local db = ns.GetData()
  local total, title = 0, false
  for _, key in ipairs(order) do
    local c, parts = db.chars[key], {}
    for _, place in ipairs(PLACES) do
      local count = c and c[place.key] and c[place.key][id]
      if count then
        parts[#parts + 1] = place.short .. " " .. count
        total = total + count
      end
    end
    if #parts > 0 then
      if not title then
        tooltip:AddLine(" ")
        title = true
      end
      local color = classColor(c)
      tooltip:AddDoubleLine(shortName(key), table.concat(parts, ", "), color[1], color[2], color[3], 1, 1, 1)
    end
  end
  if title then tooltip:AddDoubleLine("Total", tostring(total), 1, 0.82, 0, 1, 0.82, 0) end
end

local processed = false
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
  processed = true
  -- Called again if the game rebuilds the tooltip once the item has loaded.
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
    if hovered and tooltip == GameTooltip and tooltip:GetOwner() == hovered then
      addOwners(tooltip, hovered.itemID)
    end
  end)
end

local function slotEnter(slot)
  hovered = slot
  GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then
    GameTooltip:SetItemByID(slot.itemID)
  else
    GameTooltip:SetHyperlink("item:" .. slot.itemID)
  end
  if not processed then addOwners(GameTooltip, slot.itemID) end
  GameTooltip:Show()
end

local function slotLeave()
  hovered = nil
  GameTooltip:Hide()
end

------------------------------------------------------------------------------------------
-- Drawing
------------------------------------------------------------------------------------------

local function getSlot(index)
  local slot = slots[index]
  if slot then return slot end
  slot = CreateFrame("Button", nil, content.child)
  slot:SetSize(SLOT, SLOT)
  T.Well(slot, T.color.slot, T.color.fieldBorder)
  slot.icon = slot:CreateTexture(nil, "ARTWORK")
  slot.icon:SetPoint("TOPLEFT", 2, -2)
  slot.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  slot.count = T.Text(slot, T.size.numbers, T.color.text, "numbers", "OUTLINE")
  slot.count:SetPoint("BOTTOMRIGHT", -2, 2)
  slot:SetScript("OnEnter", slotEnter)
  slot:SetScript("OnLeave", slotLeave)
  slots[index] = slot
  return slot
end

local function drawContent(db, currentKey)
  local c = db.chars[selected]
  T.SetColor(nameText, classColor(c))
  nameText:SetText(selected)
  classText:SetText(("%s, nivel %s"):format(c.className or c.class or "?", tostring(c.level or "?")))
  moneyText:SetText(c.money and GetMoneyString(c.money, true) or "")

  local y, used = 0, 0
  for _, place in ipairs(PLACES) do
    local section = sections[place.key]
    section:SetPoint("TOPLEFT", 0, -y)
    y = y + SECTION_H + 8

    local list = sortedItems(db, c[place.key])
    local when = lastSeen(c, place.key)
    if place.key == "bags" and selected == currentKey then
      section.seen:SetText("Al día")
    else
      section.seen:SetText(when and seenText(when) or "Sin leer")
    end
    section.note:SetShown(#list == 0)
    if #list == 0 then
      section.note:SetText(not when and place.never and place.never:format(firstName(selected)) or "Vacío.")
      y = y + 24
    end
    for i, id in ipairs(list) do
      used = used + 1
      local slot = getSlot(used)
      local column, row = (i - 1) % COLUMNS, math.floor((i - 1) / COLUMNS)
      local item, count, hit = db.items[id] or {}, c[place.key][id], matches(db, id)
      slot.itemID = id
      slot:ClearAllPoints()
      slot:SetPoint("TOPLEFT", column * (SLOT + SLOT_GAP), -(y + row * (SLOT + SLOT_GAP)))
      slot.icon:SetTexture(itemIcon(id))
      slot.count:SetText(count > 1 and tostring(count) or "")
      slot:SetEdge(not hit and T.color.divider or needle ~= "" and T.color.gold or qualityColor(item.quality))
      slot:SetAlpha(hit and 1 or 0.2)
      slot:Show()
    end
    y = y + math.ceil(#list / COLUMNS) * (SLOT + SLOT_GAP) + 6
  end
  for i = used + 1, #slots do slots[i]:Hide() end
  content:SetContentHeight(y)
end

local function placeTabs()
  for i, key in ipairs(order) do
    tabs[key]:ClearAllPoints()
    tabs[key]:SetPoint("TOPLEFT", 0, -(i - 1) * (TAB_H + TAB_GAP))
  end
  tabArea:SetContentHeight(#order * (TAB_H + TAB_GAP) - TAB_GAP)
end

local function paintTab(tab, over)
  local on = tab.key == selected
  T.Gradient(tab.bg, on and T.fill.tabSelected or over and T.fill.tabHover or T.fill.tab)
  tab:SetEdge(tab == dragged and T.color.gold or on and T.color.frameLight or T.color.divider)
end

local function stopDrag()
  local tab = dragged
  if not tab then return end
  dragged = nil
  tab:SetScript("OnUpdate", nil)
  tab:SetFrameLevel(tab.level)
  paintTab(tab)
  local saved = {}
  for i, key in ipairs(order) do saved[i] = key end
  settings().order = saved
  ns.RefreshWindow()                -- it waits while a tab is dragged
end

-- While a tab is dragged it takes the place under the pointer and the others make room.
local function dragUpdate(tab, elapsed)
  tab.wait = tab.wait - elapsed
  if tab.wait > 0 then return end
  tab.wait = DRAG_REFRESH
  local top = tabArea.child:GetTop()
  if not top then return end
  local _, cursor = GetCursorPosition()
  local depth = top - cursor / tabArea.child:GetEffectiveScale()
  local target = math.max(1, math.min(#order, math.floor(depth / (TAB_H + TAB_GAP)) + 1))
  for i, key in ipairs(order) do
    if key == tab.key then
      if i ~= target then
        table.insert(order, target, table.remove(order, i))
        placeTabs()
      end
      return
    end
  end
end

local function startDrag(tab)
  if dragged then stopDrag() end
  dragged = tab
  tab.wait = 0
  tab.level = tab:GetFrameLevel()
  tab:SetFrameLevel(tab.level + 5)
  paintTab(tab)
  tab:SetScript("OnUpdate", dragUpdate)
end

local function getTab(key)
  local tab = tabs[key]
  if tab then return tab end
  tab = CreateFrame("Button", nil, tabArea.child)
  tab.key = key
  tab:SetSize(TAB_W, TAB_H)
  T.Bordered(tab, T.color.divider, 1)
  tab.hits = T.Text(tab, T.size.numbers, T.color.gold, "numbers")
  tab.hits:SetPoint("TOPRIGHT", -10, -8)
  tab.name = T.Text(tab, T.size.tab, T.color.text)
  tab.name:SetPoint("TOPLEFT", 10, -7)
  tab.name:SetWidth(TAB_W - 48)       -- leaves room for the number of matches
  tab.name:SetJustifyH("LEFT")
  tab.info = T.Text(tab, T.size.small, T.color.textMuted)
  tab.info:SetPoint("BOTTOMLEFT", 10, 7)
  tab:RegisterForDrag("LeftButton")
  tab:SetScript("OnDragStart", startDrag)
  tab:SetScript("OnDragStop", stopDrag)
  tab:SetScript("OnClick", function()
    selected = key
    content:ScrollToTop()
    ns.RefreshWindow()
  end)
  tab:SetScript("OnEnter", function() paintTab(tab, true) end)
  tab:SetScript("OnLeave", function() paintTab(tab) end)
  tabs[key] = tab
  return tab
end

local function drawTabs(db)
  local owners = 0
  for _, key in ipairs(order) do
    local c, tab = db.chars[key], getTab(key)
    local hits = needle ~= "" and countMatches(db, c) or 0
    if hits > 0 then owners = owners + 1 end
    T.SetColor(tab.name, classColor(c))
    tab.name:SetText(shortName(key))
    tab.info:SetText(("%s %s"):format(c.className or c.class or "?", tostring(c.level or "?")))
    tab.hits:SetText(hits > 0 and tostring(hits) or "")
    tab:SetAlpha((needle == "" or hits > 0 or key == selected) and 1 or 0.55)
    paintTab(tab)
    tab:Show()
  end
  for key, tab in pairs(tabs) do
    if not db.chars[key] then tab:Hide() end
  end
  placeTabs()
  if needle == "" then
    summary:SetText("Arrastra las pestañas para cambiar su orden")
  elseif owners == 0 then
    summary:SetText("No lo tiene ningún personaje")
  else
    summary:SetText(("Lo tienen %d de %d personajes"):format(owners, #order))
  end
end

-- Redraws the window if it is open. RosterReport.lua calls it when the data changes.
function ns.RefreshWindow()
  if not (window and window:IsShown()) or dragged then return end
  local db, currentKey = ns.GetData()
  if not db then return end
  refreshOrder(db)
  if not (selected and db.chars[selected]) then
    selected = currentKey and db.chars[currentKey] and currentKey or order[1]
  end
  if not selected then return end
  drawTabs(db)
  drawContent(db, currentKey)
  -- The item under the pointer may have changed place.
  if hovered then
    if hovered:IsShown() and hovered:IsMouseOver() then slotEnter(hovered) else slotLeave() end
  end
end

------------------------------------------------------------------------------------------
-- Building
------------------------------------------------------------------------------------------

local function createSearch(parent)
  search = CreateFrame("EditBox", nil, parent)
  search:SetSize(270, SEARCH_H)
  search:SetPoint("TOPLEFT", PAD, -(TITLE_H + 10))
  T.Well(search, T.color.field, T.color.fieldBorder)
  T.SetFont(search, "text", T.size.text)
  search:SetTextColor(1, 1, 1)
  search:SetTextInsets(10, 10, 0, 0)
  search:SetAutoFocus(false)
  search:SetMaxLetters(60)
  local hint = T.Text(search, T.size.text, T.color.textMuted)
  hint:SetPoint("LEFT", 10, 0)
  hint:SetText("Buscar en todos los personajes")
  search:SetScript("OnTextChanged", function(self)
    local text = self:GetText()
    hint:SetShown(text == "")
    needle = plainText(text:match("^%s*(.-)%s*$"))
    ns.RefreshWindow()
  end)
  search:SetScript("OnEnterPressed", search.ClearFocus)
  search:SetScript("OnEscapePressed", search.ClearFocus)
end

local function createSection(place)
  local section = CreateFrame("Frame", nil, content.child)
  section:SetSize(INNER, SECTION_H)
  T.Gradient(T.Bordered(section, T.color.sectionBorder, 1), T.fill.section)
  local title = T.Text(section, T.size.text + 1, T.color.gold)
  title:SetPoint("LEFT", 10, 0)
  title:SetText(place.title)
  section.seen = T.Text(section, T.size.small, T.color.textMuted)
  section.seen:SetPoint("RIGHT", -10, 0)
  section.note = T.Text(section, T.size.text, T.color.textMuted)
  section.note:SetPoint("TOPLEFT", section, "BOTTOMLEFT", 10, -8)
  sections[place.key] = section
end

local function create()
  window = CreateFrame("Frame", "RosterReportWindow", UIParent)
  window:Hide()
  window:SetSize(WIDTH, HEIGHT)
  window:SetFrameStrata("HIGH")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  T.Panel(window)
  local pos = settings().pos
  if type(pos) == "table" and pos.point then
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
  title:SetText("Inventario de tus personajes")
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() window:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    window:StopMovingOrSizing()
    local point, _, relPoint, x, y = window:GetPoint()
    settings().pos = { point = point, relPoint = relPoint, x = x, y = y }
  end)
  T.CloseButton(bar, function() window:Hide() end):SetPoint("RIGHT", -7, 0)

  createSearch(window)
  summary = T.Text(window, T.size.text, T.color.textMuted)
  summary:SetPoint("RIGHT", window, "TOPRIGHT", -PAD, -(TITLE_H + 10 + SEARCH_H / 2))

  local top = TITLE_H + 10 + SEARCH_H + 10
  tabArea = T.ScrollArea(window, TAB_H + TAB_GAP)
  tabArea:SetPoint("TOPLEFT", PAD, -top)
  tabArea:SetSize(TAB_W, HEIGHT - top - PAD)
  tabArea.child:SetWidth(TAB_W)

  local well = CreateFrame("Frame", nil, window)
  well:SetPoint("TOPLEFT", PAD + TAB_W + BAR_ROOM + 8, -top)
  well:SetPoint("BOTTOMRIGHT", -PAD, PAD)
  T.Well(well, T.color.inset, T.color.sectionBorder)
  nameText = T.Text(well, T.size.heading, T.color.text)
  nameText:SetPoint("TOPLEFT", PAD, -PAD)
  classText = T.Text(well, T.size.text, T.color.textMuted)
  classText:SetPoint("BOTTOMLEFT", nameText, "BOTTOMRIGHT", 10, 1)
  moneyText = T.Text(well, T.size.numbers + 1, T.color.text, "numbers")
  moneyText:SetPoint("TOPRIGHT", -PAD, -PAD)

  content = T.ScrollArea(well, 2 * (SLOT + SLOT_GAP))
  content:SetPoint("TOPLEFT", PAD, -42)
  content:SetSize(INNER, HEIGHT - top - PAD - 42 - PAD)
  content.child:SetWidth(INNER)
  for _, place in ipairs(PLACES) do createSection(place) end

  window:SetScript("OnShow", ns.RefreshWindow)
  window:SetScript("OnHide", function()
    stopDrag()
    search:ClearFocus()
    if hovered then slotLeave() end
  end)
  tinsert(UISpecialFrames, "RosterReportWindow")   -- Esc closes it
end

function ns.ToggleWindow()
  if not ns.GetData() then return end
  if not window then create() end
  window:SetShown(not window:IsShown())
end

-- Called by the key binding (Bindings.xml).
function RosterReport_ToggleWindow() ns.ToggleWindow() end
