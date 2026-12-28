-- Window: what each character keeps in its bags, bank and mail, its professions with the
-- recipes it knows, and what the pasted plan (Plan.lua) says to do with it (three views), one tab per character, to look at from any other. Opened with a key (Bindings.xml: the player picks it
-- in the game's keybinding menu, none is set by default), /roster window or the addon menu.
--
-- It only shows what RosterReport.lua saved: totals per item, as last seen, with the date.
-- Nothing can be moved or used from here. Works in combat too, since it reads no game data.
--
-- Its own settings (tab order, position) live in RosterReportUI, apart from
-- RosterReportDB, so the data format and the export are not affected:
--   RosterReportUI = { order = { "First Surname", ... }, pos = { point, relPoint, x, y },
--                      view = "items", "skills" or "plan" }

local _, ns = ...
local T = ns.Theme

local WIDTH, HEIGHT, PAD = 880, 600, 12
local TITLE_H, SEARCH_H, SECTION_H = 36, 28, 26
local TAB_W, TAB_H, TAB_GAP = 172, 48, 4
local SLOT, SLOT_GAP = 40, 5
local ROW_H, ROW_ICON, ROW_GAP = 28, 24, 10   -- recipes, in two columns
local BAR_ROOM = 10                 -- right of a scroll area, for its bar
local DRAG_REFRESH = 0.05           -- seconds between updates while a tab is dragged
local INNER = WIDTH - 2 * PAD - TAB_W - BAR_ROOM - 8 - 2 * PAD - BAR_ROOM
local COLUMNS = math.floor((INNER + SLOT_GAP) / (SLOT + SLOT_GAP))

local ROW_W = (INNER - ROW_GAP) / 2
local PLAN_NAME_W = 220             -- item names in the plan view
local CHECK = "Interface\\Buttons\\UI-CheckBox-Check"

local PLACES = {
  { key = "bags", title = "Bolsas", short = "bolsas" },
  { key = "bank", title = "Banco", short = "banco", never = "Abre el banco una vez con %s para verlo aquí." },
  { key = "mail", title = "Correo", short = "correo", never = "Abre el buzón una vez con %s para verlo aquí." },
}

local VIEWS = {
  { key = "items", title = "Inventario" },
  { key = "skills", title = "Profesiones" },
  { key = "plan", title = "Reparto" },
}

BINDING_HEADER_ROSTERREPORT = "RosterReport"
BINDING_NAME_ROSTERREPORT_TOGGLE = "Inventario de tus personajes"

local window, search, summary, tabArea, content, nameText, classText, moneyText
local tabs = {}                     -- character key -> its tab button
local sections = {}                 -- place key -> its header and note
local slots = {}                    -- item buttons, reused
local skillHeaders, rows = {}, {}   -- profession headers and recipe buttons, reused
local viewButtons = {}              -- view key -> its button
local folded = {}                   -- profession name -> true while its recipes are hidden
local selected, needle = nil, ""
local order = {}                    -- character keys as shown
local dragged, hovered
local emptyText                     -- shown when there is nothing to list
local bankText                      -- when the bank was last seen, in the plan view
local planHeaders, planRows = {}, {}   -- plan section headers and task rows, reused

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

local function currentView()
  local view = settings().view
  return (view == "skills" or view == "plan") and view or "items"
end

local function matchesText(name)
  return needle == "" or name ~= nil and plainText(name):find(needle, 1, true) ~= nil
end

local function matches(db, id)
  return matchesText(db.items[id] and db.items[id].name)
end

-- How many recipes of a character match the search.
local function countRecipes(db, c)
  local n = 0
  for _, entry in pairs(c.recipes or {}) do
    for _, id in ipairs(entry.known) do
      if db.recipes[id] and matchesText(db.recipes[id].name) then n = n + 1 end
    end
  end
  return n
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

local function dayText(when)
  local day = date("%Y%m%d", when)
  if day == date("%Y%m%d") then return "hoy, " .. date("%H:%M", when) end
  if day == date("%Y%m%d", time() - 86400) then return "ayer, " .. date("%H:%M", when) end
  return date("%d/%m/%Y, %H:%M", when)
end

local function seenText(when)
  return "Visto: " .. dayText(when)
end

------------------------------------------------------------------------------------------
-- Tooltips: the game's own, plus who has the item, or a recipe's reagents and who has
-- them. Only for this window's buttons.
------------------------------------------------------------------------------------------

-- Who has an item in bags, bank or mail: { { key, count, places }, ... } in tab order, total.
local function ownersOf(db, id)
  local list, total = {}, 0
  for _, key in ipairs(order) do
    local c, count, places = db.chars[key], 0, {}
    for _, place in ipairs(PLACES) do
      local n = c and c[place.key] and c[place.key][id]
      if n then
        places[#places + 1] = place.short .. " " .. n
        count = count + n
      end
    end
    if count > 0 then
      list[#list + 1] = { key = key, count = count, places = table.concat(places, ", ") }
      total = total + count
    end
  end
  return list, total
end

local function addOwners(tooltip, db, id)
  local owners, total = ownersOf(db, id)
  if #owners == 0 then return end
  tooltip:AddLine(" ")
  for _, owner in ipairs(owners) do
    local color = classColor(db.chars[owner.key])
    tooltip:AddDoubleLine(shortName(owner.key), owner.places, color[1], color[2], color[3], 1, 1, 1)
  end
  tooltip:AddDoubleLine("Total", tostring(total), 1, 0.82, 0, 1, 0.82, 0)
end

local function addReagents(tooltip, db, recipe)
  if #recipe.reagents == 0 then return end
  local gold, muted = T.color.gold, T.color.textMuted
  tooltip:AddLine(" ")
  tooltip:AddDoubleLine("Materiales", "Entre todos", gold[1], gold[2], gold[3], gold[1], gold[2], gold[3])
  local times
  for _, reagent in ipairs(recipe.reagents) do
    local owners, total = ownersOf(db, reagent.id)
    local item = db.items[reagent.id]
    local color = total >= reagent.count and T.color.good or T.color.bad
    tooltip:AddDoubleLine(("%d x %s"):format(reagent.count, item and item.name or "objeto " .. reagent.id),
      tostring(total), 1, 1, 1, color[1], color[2], color[3])
    local who = {}
    for _, owner in ipairs(owners) do who[#who + 1] = shortName(owner.key) .. " " .. owner.count end
    if #who > 0 then
      tooltip:AddLine("   " .. table.concat(who, ", "), muted[1], muted[2], muted[3], true)
    end
    local enough = math.floor(total / reagent.count)
    times = times and math.min(times, enough) or enough
  end
  if times > 0 then
    tooltip:AddDoubleLine("Con todo se puede hacer", times == 1 and "1 vez" or times .. " veces",
      gold[1], gold[2], gold[3], gold[1], gold[2], gold[3])
  end
end

local function addExtra(tooltip, button)
  local db = ns.GetData()
  local recipe = button.recipeID and db.recipes[button.recipeID]
  if recipe then addReagents(tooltip, db, recipe) end
  if button.itemID then addOwners(tooltip, db, button.itemID) end
end

local processed = false
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
  processed = true
  -- Called again if the game rebuilds the tooltip once the item has loaded.
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
    if hovered and hovered.itemID and tooltip == GameTooltip and tooltip:GetOwner() == hovered then
      addExtra(tooltip, hovered)
    end
  end)
end

-- For item buttons (itemID) and recipe buttons (recipeID, and itemID when it makes one).
local function slotEnter(slot)
  hovered = slot
  GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
  if not slot.itemID then
    local recipe = ns.GetData().recipes[slot.recipeID]
    GameTooltip:SetText(recipe and recipe.name or "?", 1, 1, 1)
  elseif GameTooltip.SetItemByID then
    GameTooltip:SetItemByID(slot.itemID)
  else
    GameTooltip:SetHyperlink("item:" .. slot.itemID)
  end
  if not (processed and slot.itemID) then addExtra(GameTooltip, slot) end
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

local function hideFrom(pool, first)
  for i = first, #pool do pool[i]:Hide() end
end

local function drawItems(db, c, currentKey)
  local y, used = 0, 0
  for _, place in ipairs(PLACES) do
    local section = sections[place.key]
    section:Show()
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
  hideFrom(slots, used + 1)
  return y
end

local function getSkillHeader(index)
  local header = skillHeaders[index]
  if header then return header end
  header = CreateFrame("Button", nil, content.child)
  header:SetSize(INNER, SECTION_H)
  T.Gradient(T.Bordered(header, T.color.sectionBorder, 1), T.fill.section)
  header.sign = T.Text(header, T.size.title, T.color.gold, "numbers")
  header.sign:SetPoint("CENTER", header, "LEFT", 14, 0)
  header.title = T.Text(header, T.size.text + 1, T.color.gold)
  header.title:SetPoint("LEFT", 26, 0)
  header.bar = T.Bar(header)
  header.bar:SetSize(150, 18)
  header.bar:SetPoint("RIGHT", -4, 0)
  header.info = T.Text(header, T.size.small, T.color.textMuted)
  header.info:SetPoint("RIGHT", header.bar, "LEFT", -12, 0)
  header.note = T.Text(header, T.size.text, T.color.textMuted)
  header.note:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 10, -8)
  header:SetScript("OnClick", function(self)
    if not self.foldable then return end
    folded[self.name] = not folded[self.name] or nil
    ns.RefreshWindow()
  end)
  skillHeaders[index] = header
  return header
end

local function getRow(index)
  local row = rows[index]
  if row then return row end
  row = CreateFrame("Button", nil, content.child)
  row:SetSize(ROW_W, ROW_H)
  row.hover = row:CreateTexture(nil, "BACKGROUND")
  row.hover:SetAllPoints()
  row.hover:SetColorTexture(unpack(T.color.rowHover))
  row.hover:Hide()
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_ICON, ROW_ICON)
  row.icon:SetPoint("LEFT", 2, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.name = T.Text(row, T.size.text, T.color.text)
  row.name:SetPoint("LEFT", ROW_ICON + 10, 0)
  row.name:SetWidth(ROW_W - ROW_ICON - 14)
  row.name:SetJustifyH("LEFT")
  row:SetScript("OnEnter", function(self)
    self.hover:Show()
    slotEnter(self)
  end)
  row:SetScript("OnLeave", function(self)
    self.hover:Hide()
    slotLeave()
  end)
  rows[index] = row
  return row
end

-- The professions of a character, in the game's order, each with its recipes as last read
-- (nil if never). Recipes that match none of its professions go last on their own.
local function professionsOf(c)
  local list, placed = {}, {}
  for _, prof in ipairs(c.professions or {}) do
    local mine
    for skillLine, entry in pairs(c.recipes or {}) do
      if not placed[skillLine] and ns.ProfessionOf({ prof }, skillLine, entry.name) then
        placed[skillLine] = true
        mine = entry
        break
      end
    end
    list[#list + 1] = { name = prof.name, rank = prof.rank, max = prof.max, recipes = mine }
  end
  for skillLine, entry in pairs(c.recipes or {}) do
    if not placed[skillLine] then list[#list + 1] = { name = entry.name or "?", recipes = entry } end
  end
  return list
end

-- The matching recipes, by name.
local function sortedRecipes(db, known)
  local list = {}
  for _, id in ipairs(known) do
    if db.recipes[id] and matchesText(db.recipes[id].name) then list[#list + 1] = id end
  end
  table.sort(list, function(a, b)
    local x, y = plainText(db.recipes[a].name or ""), plainText(db.recipes[b].name or "")
    if x ~= y then return x < y end
    return a < b
  end)
  return list
end

local function recipeIcon(recipe)
  if recipe.item then return itemIcon(recipe.item) end
  return recipe.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function drawSkills(db, c)
  local y, used = 0, 0
  local list = professionsOf(c)
  for index, prof in ipairs(list) do
    local header, entry = getSkillHeader(index), prof.recipes
    local known = entry and entry.known or {}
    local shown = sortedRecipes(db, known)
    -- A search opens every profession.
    local open = needle ~= "" or not folded[prof.name]
    header.name = prof.name
    header.foldable = #known > 0
    header:SetPoint("TOPLEFT", 0, -y)
    header.sign:SetText(#known > 0 and (open and "-" or "+") or "")
    header.title:SetText(prof.name)
    header.bar:SetShown(prof.rank ~= nil)
    if prof.rank then
      header.bar:Set(("%d / %s"):format(prof.rank, tostring(prof.max or "?")),
        prof.max and prof.max > 0 and math.min(prof.rank / prof.max, 1) or 0)
    end
    header.info:SetText(#known > 0 and ("%d %s · %s"):format(#known, #known == 1 and "receta" or "recetas",
      seenText(entry.seen)) or "")
    header:Show()
    y = y + SECTION_H + 8

    local note
    if not entry then
      note = ("Para ver sus recetas, abre esta profesión una vez con %s."):format(firstName(selected))
    elseif #known == 0 then
      note = "Sin recetas."
    elseif open and #shown == 0 then
      note = "Ninguna receta coincide."
    end
    header.note:SetShown(note ~= nil)
    if note then
      header.note:SetText(note)
      y = y + 24
    end
    if open then
      local perColumn = math.ceil(#shown / 2)
      for i, id in ipairs(shown) do
        used = used + 1
        local row, recipe = getRow(used), db.recipes[id]
        local column = i > perColumn and 1 or 0
        local item = recipe.item and db.items[recipe.item]
        row.recipeID, row.itemID = id, recipe.item
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", column * (ROW_W + ROW_GAP), -(y + (i - 1 - column * perColumn) * ROW_H))
        row.icon:SetTexture(recipeIcon(recipe))
        row.name:SetText((recipe.name or "?") .. (recipe.makes and " x" .. recipe.makes or ""))
        T.SetColor(row.name, item and (item.quality or 1) > 1 and qualityColor(item.quality) or T.color.text)
        row:Show()
      end
      y = y + perColumn * ROW_H
    end
    y = y + 6
  end
  hideFrom(skillHeaders, #list + 1)
  hideFrom(rows, used + 1)
  emptyText:SetShown(#list == 0)
  emptyText:SetText("Este personaje no tiene profesiones.")
  return y
end

------------------------------------------------------------------------------------------
-- The plan view
------------------------------------------------------------------------------------------

local PLAN_ORDER = { "collect", "send", "sell", "quest", "note" }
local PLAN_TITLES = { collect = "Recoger el correo", sell = "Vender", quest = "Entregar misiones", note = "Notas" }
local QUEST_ICON = "Interface\\Icons\\INV_Misc_Note_01"

local function taskName(db, task)
  if task.kind == "note" then return task.text end
  if task.kind == "quest" then return task.name or "Misión " .. task.quest end
  local item = db.items[task.item]
  return item and item.name or C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(task.item)
    or "Objeto " .. task.item
end

-- How many tasks of a character match the search.
local function countTaskMatches(db, key)
  local plan, n = ns.GetPlan(), 0
  for _, task in ipairs(plan and plan.chars[key] or {}) do
    if matchesText(taskName(db, task)) then n = n + 1 end
  end
  return n
end

-- Where the character has an item: "Bolsas 4 · Banco 20", total.
local function whereText(c, id)
  local parts, have = {}, 0
  for _, place in ipairs(PLACES) do
    local n = c[place.key] and c[place.key][id]
    if n then
      parts[#parts + 1] = place.title .. " " .. n
      have = have + n
    end
  end
  return table.concat(parts, " · "), have
end

-- What the row says about a task, and its colour.
local function taskState(c, task, done)
  if done then
    if task.mark then return "Marcado a mano", T.color.good end
    if task.kind == "send" then return "Enviado " .. dayText(task.at), T.color.good end
    return task.kind == "quest" and "Entregada" or "Recogido", T.color.good
  end
  if task.kind == "quest" then
    local quest = c.quests and c.quests[task.quest]
    if not quest then return "No está en el registro", T.color.textMuted end
    return quest.complete and "Lista para entregar" or "En curso", T.color.textMuted
  elseif task.kind == "collect" then
    local n = c.mail and c.mail[task.item]
    return n and "En el buzón: " .. n or "Abre el buzón para comprobarlo", T.color.textMuted
  end
  local where, have = whereText(c, task.item)
  if task.kind == "sell" then
    return have > 0 and where or "Ya no lo tiene", T.color.textMuted
  end
  local left = task.count - task.sent
  if have == 0 then return "No lo tiene", T.color.bad end
  if have < left then return ("Solo tiene %d (%s)"):format(have, where), T.color.bad end
  return (task.sent > 0 and "Faltan " .. left .. " · " or "") .. where, T.color.textMuted
end

local function getPlanHeader(index)
  local header = planHeaders[index]
  if header then return header end
  header = CreateFrame("Frame", nil, content.child)
  header:SetSize(INNER, SECTION_H)
  T.Gradient(T.Bordered(header, T.color.sectionBorder, 1), T.fill.section)
  header.title = T.Text(header, T.size.text + 1, T.color.gold)
  header.title:SetPoint("LEFT", 10, 0)
  header.name = T.Text(header, T.size.text + 1, T.color.text)
  header.name:SetPoint("LEFT", header.title, "RIGHT", 5, 0)
  header.info = T.Text(header, T.size.small, T.color.textMuted)
  header.info:SetPoint("RIGHT", -10, 0)
  planHeaders[index] = header
  return header
end

local function getPlanRow(index)
  local row = planRows[index]
  if row then return row end
  row = CreateFrame("Button", nil, content.child)
  row.hover = row:CreateTexture(nil, "BACKGROUND")
  row.hover:SetAllPoints()
  row.hover:SetColorTexture(unpack(T.color.rowHover))
  row.hover:Hide()
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_ICON, ROW_ICON)
  row.icon:SetPoint("LEFT", 2, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.name = T.Text(row, T.size.text, T.color.text)
  row.name:SetPoint("LEFT", ROW_ICON + 10, 0)
  row.name:SetWidth(PLAN_NAME_W)
  row.name:SetJustifyH("LEFT")
  row.box = CreateFrame("Frame", nil, row)
  row.box:SetSize(16, 16)
  row.box:SetPoint("RIGHT", -8, 0)
  T.Well(row.box, T.color.field, T.color.fieldBorder)
  row.check = row.box:CreateTexture(nil, "OVERLAY")
  row.check:SetTexture(CHECK)
  row.check:SetSize(20, 20)
  row.check:SetPoint("CENTER")
  row.count = T.Text(row, T.size.numbers, T.color.text, "numbers")
  row.count:SetPoint("RIGHT", row.box, "LEFT", -10, 0)
  row.state = T.Text(row, T.size.small, T.color.textMuted)
  row.state:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
  row.state:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
  row.state:SetJustifyH("LEFT")
  row.note = T.Text(row, T.size.text, T.color.text)
  row.note:SetPoint("LEFT", 10, 0)
  row.note:SetWidth(INNER - 20)
  row.note:SetJustifyH("LEFT")
  row.note:SetWordWrap(true)
  row:SetScript("OnClick", function(self)
    if self.task.kind == "note" then return end
    local db = ns.GetData()
    ns.ToggleTask(db.chars[selected], self.task)
    ns.RefreshWindow()
  end)
  row:SetScript("OnEnter", function(self)
    if self.task.kind == "note" then return end
    self.hover:Show()
    if self.itemID then slotEnter(self) end
  end)
  row:SetScript("OnLeave", function(self)
    self.hover:Hide()
    if self.itemID then slotLeave() end
  end)
  planRows[index] = row
  return row
end

local function drawTask(db, c, row, task)
  local isNote = task.kind == "note"
  row.task, row.itemID = task, task.item
  row.icon:SetShown(not isNote)
  row.name:SetShown(not isNote)
  row.state:SetShown(not isNote)
  row.count:SetShown(not isNote)
  row.box:SetShown(not isNote)
  row.note:SetShown(isNote)
  if isNote then
    row.note:SetText(task.text)
    row:SetSize(INNER, math.max(ROW_H, math.ceil(row.note:GetStringHeight()) + 10))
    return
  end
  row:SetSize(INNER, ROW_H)
  local done = ns.IsTaskDone(c, task)
  local state, color = taskState(c, task, done)
  row.icon:SetTexture(task.item and itemIcon(task.item) or QUEST_ICON)
  row.name:SetText(taskName(db, task))
  row.state:SetText(state)
  T.SetColor(row.state, color)
  row.count:SetText(task.kind == "send" and task.sent .. " / " .. task.count or task.count or "")
  row.check:SetShown(done)
  local alpha = done and 0.45 or 1
  row.icon:SetAlpha(alpha)
  row.name:SetAlpha(alpha)
  row.count:SetAlpha(alpha)
end

local function drawPlan(db, c)
  local plan = ns.GetPlan()
  local tasks = plan and plan.chars[selected] or {}
  local y, headers, used = 0, 0, 0
  -- Sections in PLAN_ORDER, one per recipient in the plan's order.
  local sectionsOf = {}
  for _, kind in ipairs(PLAN_ORDER) do
    local byKey = {}
    for _, task in ipairs(tasks) do
      if task.kind == kind and matchesText(taskName(db, task)) then
        local section = byKey[task.to or ""]
        if not section then
          section = { kind = kind, to = task.to }
          byKey[task.to or ""] = section
          sectionsOf[#sectionsOf + 1] = section
        end
        section[#section + 1] = task
      end
    end
  end
  for _, section in ipairs(sectionsOf) do
    headers = headers + 1
    local header = getPlanHeader(headers)
    header:SetPoint("TOPLEFT", 0, -y)
    header.title:SetText(section.to and "Enviar a" or PLAN_TITLES[section.kind])
    header.name:SetText(section.to or "")
    T.SetColor(header.name, section.to and db.chars[section.to] and classColor(db.chars[section.to]) or T.color.text)
    local done, total = ns.CountTasks(c, section)
    header.info:SetText(total > 0 and (section.kind == "sell" and "Márcalo al venderlo · " or "")
      .. done .. " de " .. total or "")
    header:Show()
    y = y + SECTION_H + 4
    for _, task in ipairs(section) do
      used = used + 1
      local row = getPlanRow(used)
      row:SetPoint("TOPLEFT", 0, -y)
      drawTask(db, c, row, task)
      row:Show()
      y = y + row:GetHeight()
    end
    y = y + 8
  end
  hideFrom(planHeaders, headers + 1)
  hideFrom(planRows, used + 1)
  emptyText:SetShown(used == 0)
  emptyText:SetText(not plan and "No hay ningún reparto. Pulsa «Pegar reparto», arriba a la izquierda."
    or #tasks > 0 and "Nada del reparto coincide." or "Nada que hacer con este personaje.")
  return y
end

local function drawContent(db, currentKey)
  local c = db.chars[selected]
  T.SetColor(nameText, classColor(c))
  nameText:SetText(selected)
  classText:SetText(("%s, nivel %s"):format(c.className or c.class or "?", tostring(c.level or "?")))
  moneyText:SetText(c.money and GetMoneyString(c.money, true) or "")
  local view = currentView()
  moneyText:SetShown(view ~= "plan")
  bankText:SetShown(view == "plan")
  if view ~= "items" then
    hideFrom(slots, 1)
    for _, section in pairs(sections) do section:Hide() end
  end
  if view ~= "skills" then
    hideFrom(rows, 1)
    hideFrom(skillHeaders, 1)
  end
  if view ~= "plan" then
    hideFrom(planHeaders, 1)
    hideFrom(planRows, 1)
  end
  if view == "skills" then
    content:SetContentHeight(drawSkills(db, c))
  elseif view == "plan" then
    local when = lastSeen(c, "bank")
    bankText:SetText(when and "Banco visto: " .. dayText(when) or "Banco sin leer")
    content:SetContentHeight(drawPlan(db, c))
  else
    emptyText:Hide()
    content:SetContentHeight(drawItems(db, c, currentKey))
  end
end

local function paintView(button, over)
  local on = button.key == currentView()
  T.Gradient(button.bg, on and T.fill.tabSelected or over and T.fill.tabHover or T.fill.tab)
  button:SetEdge(on and T.color.frameLight or T.color.divider)
  T.SetColor(button.label, on and T.color.gold or T.color.textMuted)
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
  tab.check = tab:CreateTexture(nil, "OVERLAY")
  tab.check:SetTexture(CHECK)
  tab.check:SetSize(20, 20)
  tab.check:SetPoint("TOPRIGHT", -5, -4)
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
  local view, owners = currentView(), 0
  local skills, plan = view == "skills", view == "plan" and ns.GetPlan()
  local allDone, allTasks = 0, 0
  for _, key in ipairs(order) do
    local c, tab = db.chars[key], getTab(key)
    local hits = 0
    if needle ~= "" then
      hits = view == "plan" and countTaskMatches(db, key) or view ~= "plan" and (skills and countRecipes or countMatches)(db, c) or 0
    end
    local done, total = 0, 0
    if plan then done, total = ns.CountTasks(c, plan.chars[key]) end
    allDone, allTasks = allDone + done, allTasks + total
    if hits > 0 then owners = owners + 1 end
    T.SetColor(tab.name, classColor(c))
    tab.name:SetText(shortName(key))
    tab.info:SetText(("%s %s"):format(c.className or c.class or "?", tostring(c.level or "?")))
    -- Searching, how many match; if not, the tasks left in the plan.
    local number = needle ~= "" and hits or total - done
    tab.hits:SetText(number > 0 and tostring(number) or "")
    tab.check:SetShown(needle == "" and total > 0 and done == total)
    tab:SetAlpha((needle == "" or hits > 0 or key == selected) and 1 or 0.55)
    paintTab(tab)
    tab:Show()
  end
  for key, tab in pairs(tabs) do
    if not db.chars[key] then tab:Hide() end
  end
  placeTabs()
  if needle == "" and plan then
    summary:SetText(("Hecho %d de %d · pegado %s"):format(allDone, allTasks,
      time() - plan.pasted < 86400 and dayText(plan.pasted) or "el " .. date("%d/%m", plan.pasted)))
  elseif view == "plan" and needle ~= "" then
    summary:SetText(owners == 0 and "No sale en el reparto" or ("En el reparto de %d de %d personajes"):format(owners, #order))
  elseif needle == "" then
    summary:SetText("Arrastra las pestañas para ordenarlas")
  elseif owners == 0 then
    summary:SetText(skills and "No lo sabe hacer ningún personaje" or "No lo tiene ningún personaje")
  else
    summary:SetText((skills and "Lo saben hacer %d de %d personajes" or "Lo tienen %d de %d personajes"):format(owners, #order))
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
  for _, button in pairs(viewButtons) do paintView(button) end
  drawTabs(db)
  drawContent(db, currentKey)
  -- The item under the pointer may have changed place.
  if hovered then
    if (hovered.itemID or hovered.recipeID) and hovered:IsShown() and hovered:IsMouseOver() then slotEnter(hovered) else slotLeave() end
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

local function createViewButton(index, view)
  local button = CreateFrame("Button", nil, window)
  button.key = view.key
  button:SetSize(110, SEARCH_H)
  button:SetPoint("LEFT", search, "RIGHT", 12 + (index - 1) * 114, 0)
  T.Bordered(button, T.color.divider, 1)
  button.label = T.Text(button, T.size.text + 1, T.color.textMuted)
  button.label:SetPoint("CENTER")
  button.label:SetText(view.title)
  button:SetScript("OnClick", function()
    settings().view = view.key
    content:ScrollToTop()
    ns.RefreshWindow()
  end)
  button:SetScript("OnEnter", function() paintView(button, true) end)
  button:SetScript("OnLeave", function() paintView(button) end)
  viewButtons[view.key] = button
end

-- Copy: opens the export window (RosterReport.lua) with all the data selected, ready for
-- Ctrl+C. Paste: opens the window to paste a plan (PlanPaste.lua).
local function createBarButtons(bar)
  local copy = T.Button(bar, "Copiar reporte", function() ns.ShowExport() end)
  copy:SetSize(110, 22)
  copy:SetPoint("LEFT", 7, 0)
  local paste = T.Button(bar, "Pegar reparto", function() ns.ShowPlanPaste() end)
  paste:SetSize(110, 22)
  paste:SetPoint("LEFT", copy, "RIGHT", 6, 0)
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
  title:SetText("Tus personajes")
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() window:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    window:StopMovingOrSizing()
    local point, _, relPoint, x, y = window:GetPoint()
    settings().pos = { point = point, relPoint = relPoint, x = x, y = y }
  end)
  T.CloseButton(bar, function() window:Hide() end):SetPoint("RIGHT", -7, 0)
  createBarButtons(bar)

  createSearch(window)
  for i, view in ipairs(VIEWS) do createViewButton(i, view) end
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
  bankText = T.Text(well, T.size.small, T.color.textMuted)
  bankText:SetPoint("TOPRIGHT", -PAD, -PAD - 3)

  content = T.ScrollArea(well, 2 * (SLOT + SLOT_GAP))
  content:SetPoint("TOPLEFT", PAD, -42)
  content:SetSize(INNER, HEIGHT - top - PAD - 42 - PAD)
  content.child:SetWidth(INNER)
  for _, place in ipairs(PLACES) do createSection(place) end
  emptyText = T.Text(content.child, T.size.text, T.color.textMuted)
  emptyText:SetPoint("TOPLEFT", 10, -8)
  emptyText:Hide()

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

-- Opens the window on the plan (PlanPaste.lua, once a plan is pasted).
function ns.ShowPlanView()
  settings().view = "plan"
  if window and window:IsShown() then
    content:ScrollToTop()
    ns.RefreshWindow()
  else
    ns.ToggleWindow()
  end
end

-- Called by the key binding (Bindings.xml).
function RosterReport_ToggleWindow() ns.ToggleWindow() end
