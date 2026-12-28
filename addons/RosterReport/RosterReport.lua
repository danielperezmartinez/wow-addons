-- RosterReport: records, for each character of the account, what it keeps in its bags, bank,
-- mailbox and equipped gear, plus its class, level, gold, professions, recipes, currencies and
-- reputations, quest log and completed quests. The data is saved in RosterReportDB (account-wide SavedVariables) to be read
-- outside the game. The /roster export window shows all of it as JSON, ready to copy, so
-- the file does not have to be fetched; scripts/rosterreport-json.lua in the repo makes
-- the same JSON from the saved file. Window.lua shows bags, bank, mail and recipes in the game,
-- one tab per character (its settings are saved apart, in RosterReportUI), and Plan.lua keeps
-- the plan of what to do with them (RosterReportPlan).
--
-- Read only: it never moves items, takes mail or acts for the player. It only reads
-- what the game shows the player, out of combat (scans asked for in combat wait for
-- PLAYER_REGEN_ENABLED), driven by events (no OnUpdate). Secret values are never stored.
--
-- What is read and when:
--   * bags (backpack, bags 1-4, reagent bag, keyring): at login and when they change;
--   * bank (character bank tabs): only while the bank is open; when it is closed the
--     saved copy is kept as it was, since closed bank tabs can read as empty;
--   * mail (attachments in the inbox): while the mailbox is open. Items this character
--     mails to another of the account's characters are added to that character's mail
--     right away (only own characters; other recipients are ignored, nothing is kept);
--   * equipped gear: at login and when it changes;
--   * class, level, faction, gold and professions: at login and when they change;
--   * currencies (the currency tab), reputations (the reputation tab) and the quest log
--     (with each objective's progress): at login and when they change. Only the rows the game lists are read; the addon never expands or
--     collapses the player's headers, so rows under a header the player collapsed are left
--     out until it is expanded again (/roster debug counts them);
--   * recipes the character knows, with their reagents: only while the window of that
--     profession is open (the character's own, not a linked or guild one);
--   * completed quests (IDs only, no names): at login and when a quest is turned in.
-- Only totals per item and place are kept (no slots). Item names come from the item
-- link (or GetInboxItem), so they are in the client's language, as are currency,
-- faction and rank names.
--
-- Data format (bump FORMAT on any change; readers check RosterReportDB.v):
--   RosterReportDB = { v = 5,
--     chars = { ["First Surname"] = { class, className, level, faction, money,
--       professions = { { name, rank, max, id }, ... },   -- v5: id, the skill line
--       seen = { bags = epoch, bank = epoch, mail = epoch, equip = epoch,
--                mailSent = epoch,     -- v2: last time an own character mailed it items
--                currencies = epoch, reputations = epoch,     -- v3
--                quests = epoch, questsDone = epoch },        -- v4
--       bags = { [itemID] = count }, bank = {...}, mail = {...}, equip = {...},
--       -- v3; max only when the currency has a cap, accountWide only when true:
--       currencies = { [currencyID] = { name, quantity, max, accountWide } },
--       -- v3; rank is the standing number (1 Hated .. 4 Neutral .. 8 Exalted), value and
--       -- max the progress inside that rank (max absent when the rank has no range),
--       -- standing the raw total, header the group it is listed under:
--       reputations = { [factionID] = { name, rank, rankName, value, max, standing,
--                                       header, atWar, accountWide } },
--       -- v4; the quest log. complete/failed/daily/weekly only when true; objectives in the
--       -- quest's order, have/need absent when the game gives no count:
--       quests = { [questID] = { title, level, header, complete, failed, daily, weekly,
--                                objectives = { { text, type, have, need, done }, ... } } },
--       -- v4; IDs of every quest turned in, sorted (the game gives no names for them):
--       questsDone = { questID, ... },
--       -- v5; recipes the character knows, by profession (skill line ID), each as last read:
--       recipes = { [skillLine] = { name, seen = epoch, known = { recipeID, ... } } } } },
--     items = { [itemID] = { name, quality, classID, subclassID } },
--     -- v5; every recipe some character knows. item and makes (how many, when not 1) are
--     -- absent when it makes no item (enchantments), which have an icon instead:
--     recipes = { [recipeID] = { name, item, makes, icon, reagents = { { id, count }, ... } } } }

local ADDON_NAME, ns = ...
local FORMAT = 5
-- Currencies read by ID as well, in case their row is hidden under a collapsed header:
-- Merchant's Favor (WoW Forever, Durotar Supply and Logistics / Azeroth Commerce Authority).
local WATCHED_CURRENCIES = { 3402 }
local PLACES = { "bags", "bank", "mail", "equip" }
local NAME_TRIES = 10       -- seconds to wait for the surname after login
local FLUSH_DELAY = 0.5     -- seconds to group bursts of events into one scan

local db, char, charKey
local bankOpen, mailOpen = false, false
local inboxReady = false    -- the inbox arrived since the mailbox was opened
local dirty, flushPending = {}, false
local request               -- request(kind): asks for a scan; defined below

-- For Window.lua: the saved data (nil until loaded) and the current character's key.
function ns.GetData() return db, charKey end

local function p(msg) print("|cff66ccffRosterReport|r " .. tostring(msg)) end

local function isSecret(v)
  return type(issecretvalue) == "function" and issecretvalue(v) == true
end

-- A value that can be stored: never a secret.
local function plain(v)
  if isSecret(v) then return nil end
  return v
end

local function plainNumber(v)
  v = plain(v)
  if type(v) == "number" then return v end
end

-- An item ID: a positive number. Some empty equipment slots report 0 instead of nil.
local function itemID(v)
  v = plainNumber(v)
  if v and v > 0 then return v end
end

local function plainString(v)
  v = plain(v)
  if type(v) == "string" and v ~= "" then return v end
end

------------------------------------------------------------------------------------------
-- Containers
------------------------------------------------------------------------------------------

local Container = C_Container
local BagIndex = Enum and Enum.BagIndex or {}

local function listBags(names, fallback)
  local list = {}
  for _, name in ipairs(names) do
    if BagIndex[name] then list[#list + 1] = BagIndex[name] end
  end
  if #list == 0 and fallback then
    for _, bag in ipairs(fallback) do list[#list + 1] = bag end
  end
  return list
end

local CARRIED = listBags({ "Backpack", "Bag_1", "Bag_2", "Bag_3", "Bag_4", "ReagentBag", "Keyring" },
  { 0, 1, 2, 3, 4 })

local BANK = {}
for i = 1, 9 do
  local bag = BagIndex["CharacterBankTab_" .. i]
  if bag then BANK[#BANK + 1] = bag end
end
if #BANK == 0 then
  -- Older bank layout: the bank container plus its bag slots.
  BANK = listBags({ "Bank", "BankBag_1", "BankBag_2", "BankBag_3", "BankBag_4", "BankBag_5",
    "BankBag_6", "BankBag_7" })
end

local function numSlots(bag)
  if not (Container and Container.GetContainerNumSlots) then return 0 end
  local ok, n = pcall(Container.GetContainerNumSlots, bag)
  n = ok and plainNumber(n) or nil
  return n or 0
end

local function slotItem(bag, slot)
  local ok, info = pcall(Container.GetContainerItemInfo, bag, slot)
  if not ok or type(info) ~= "table" then return end
  local id = itemID(info.itemID)
  if not id then return end
  return id, plainNumber(info.stackCount) or 1, plainString(info.hyperlink), plainNumber(info.quality)
end

------------------------------------------------------------------------------------------
-- Item dictionary
------------------------------------------------------------------------------------------

local waitingNames = {}     -- itemID -> true while the game loads its name

local function noteItem(id, link, name, quality)
  local item = db.items[id]
  if not item then
    item = {}
    db.items[id] = item
  end
  if not name and link then name = link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]") end
  if name and name ~= "" then
    item.name = name
    waitingNames[id] = nil
  elseif not item.name and C_Item and C_Item.GetItemNameByID then
    local known = plainString(C_Item.GetItemNameByID(id))
    if known then
      item.name = known
    else
      waitingNames[id] = true
      -- Asks the game to load it (an item never seen, such as a reagent); it answers
      -- with GET_ITEM_INFO_RECEIVED.
      if C_Item.GetItemInfo then pcall(C_Item.GetItemInfo, id) end
    end
  end
  if not quality and not item.quality and C_Item and C_Item.GetItemQualityByID then
    quality = plainNumber(C_Item.GetItemQualityByID(id))
  end
  if quality then item.quality = quality end
  if not item.classID and C_Item and C_Item.GetItemInfoInstant then
    local ok, _, _, _, _, _, classID, subclassID = pcall(C_Item.GetItemInfoInstant, id)
    if ok then
      item.classID = plainNumber(classID)
      item.subclassID = plainNumber(subclassID)
    end
  end
end

local function nameLoaded(id)
  if not (waitingNames[id] and db.items[id] and C_Item and C_Item.GetItemNameByID) then return end
  local name = plainString(C_Item.GetItemNameByID(id))
  if name then
    waitingNames[id] = nil
    noteItem(id, nil, name)
    return true
  end
end

------------------------------------------------------------------------------------------
-- Scans (each one only runs out of combat, see flush)
------------------------------------------------------------------------------------------

-- Reads the given containers into totals. Returns nil when no slot could be read at
-- all (container not ready), so the saved copy is not replaced by an empty one.
local function readContainers(bags)
  if not (Container and Container.GetContainerItemInfo) then return end
  local totals, slots = {}, 0
  for _, bag in ipairs(bags) do
    local n = numSlots(bag)
    slots = slots + n
    for slot = 1, n do
      local id, count, link, quality = slotItem(bag, slot)
      if id then
        totals[id] = (totals[id] or 0) + count
        noteItem(id, link, nil, quality)
      end
    end
  end
  if slots > 0 then return totals end
end

local function scanBags()
  local totals = readContainers(CARRIED)
  if totals then
    char.bags = totals
    char.seen.bags = time()
  end
end

local function scanBank()
  if not bankOpen then return end
  local totals = readContainers(BANK)
  if totals then
    char.bank = totals
    char.seen.bank = time()
  end
end

local function scanMail()
  if not (mailOpen and GetInboxNumItems and GetInboxHeaderInfo and GetInboxItem) then return end
  local totals = {}
  local most = ATTACHMENTS_MAX_RECEIVE or 16
  local shown, total = GetInboxNumItems()
  local n = plainNumber(shown) or 0
  for i = 1, n do
    local attached = plainNumber((select(8, GetInboxHeaderInfo(i))))
    if attached and attached > 0 then
      for a = 1, most do
        local name, id, _, count, quality = GetInboxItem(i, a)
        id = itemID(id)
        if id then
          totals[id] = (totals[id] or 0) + (plainNumber(count) or 1)
          noteItem(id, nil, plainString(name), plainNumber(quality))
        end
      end
    end
  end
  char.mail = totals
  char.seen.mail = time()
  -- The game lists only part of a very full inbox.
  ns.PlanInboxRead(charKey, totals, inboxReady and (plainNumber(total) or n) <= n)
end

-- Mail sent to another of the account's characters. The recipient is matched against the
-- saved characters only: by full name, or by first name when exactly one matches. Mail to
-- anyone else is ignored and nothing about it is kept.
local function ownRecipient(recipient)
  recipient = plainString(recipient)
  if not recipient then return end
  recipient = recipient:gsub("%-.*$", ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  local byFirst
  for key in pairs(db.chars) do
    if key ~= charKey then
      local lower = key:lower()
      if lower == recipient then return key end
      if lower:match("^(%S+)") == recipient then
        if byFirst then byFirst = false else byFirst = key end
      end
    end
  end
  return byFirst or nil
end

local pendingMail       -- { to = key, items = { [itemID] = count } } between SendMail and its result

local function mailSending(recipient)
  pendingMail = nil
  local to = ownRecipient(recipient)
  if not (to and GetSendMailItem) then return end
  local items, any = {}, false
  for i = 1, ATTACHMENTS_MAX_SEND or 12 do
    local name, id, _, count, quality = GetSendMailItem(i)
    id = itemID(id)
    if id then
      items[id] = (items[id] or 0) + (plainNumber(count) or 1)
      noteItem(id, nil, plainString(name), plainNumber(quality))
      any = true
    end
  end
  if any then pendingMail = { to = to, items = items } end
end

local function mailSent()
  local sent = pendingMail
  pendingMail = nil
  local c = sent and db.chars[sent.to]
  if type(c) ~= "table" then return end
  if type(c.mail) ~= "table" then c.mail = {} end
  if type(c.seen) ~= "table" then c.seen = {} end
  local kinds = 0
  for id, count in pairs(sent.items) do
    c.mail[id] = (c.mail[id] or 0) + count
    kinds = kinds + 1
  end
  c.seen.mailSent = time()
  ns.PlanMailSent(charKey, sent.to, sent.items)
  request("bags")     -- so that seen.bags is never earlier than a mail already out of the bags
  p(("noted %d item(s) in %s's mail."):format(kinds, sent.to))
  ns.RefreshWindow()
end

local function scanEquip()
  local totals = {}
  -- Slots 1-19 only. The ammo slot (0 on clients that have it) is left out: it just points
  -- at ammo kept in the bags, already counted there, and reads 0 when none is left.
  for slot = INVSLOT_FIRST_EQUIPPED or 1, INVSLOT_LAST_EQUIPPED or 19 do
    local id = itemID(GetInventoryItemID("player", slot))
    if id and slot ~= INVSLOT_AMMO then
      totals[id] = (totals[id] or 0) + 1
      noteItem(id, plainString(GetInventoryItemLink("player", slot)), nil,
        plainNumber(GetInventoryItemQuality("player", slot)))
    end
  end
  char.equip = totals
  char.seen.equip = time()
end

-- Professions with their skill. GetProfessions on modern clients; on clients without it,
-- the skill lines under the "trade skills" and "secondary skills" headers.
local function readProfessions()
  local list = {}
  if GetProfessions and GetProfessionInfo then
    local indexes = { GetProfessions() }
    for i = 1, 5 do
      local index = plainNumber(indexes[i])
      if index then
        local name, _, rank, max, _, _, skillLine = GetProfessionInfo(index)
        name = plainString(name)
        if name then
          list[#list + 1] = { name = name, rank = plainNumber(rank), max = plainNumber(max),
            id = plainNumber(skillLine) }
        end
      end
    end
    return list, "GetProfessions"
  end
  if GetNumSkillLines and GetSkillLineInfo then
    local wanted, inside = { [TRADE_SKILLS or ""] = true, [SECONDARY_SKILLS or ""] = true }, false
    for i = 1, plainNumber(GetNumSkillLines()) or 0 do
      local name, isHeader, _, rank, _, _, max = GetSkillLineInfo(i)
      name = plainString(name)
      if isHeader then
        inside = name ~= nil and wanted[name] == true
      elseif inside and name then
        list[#list + 1] = { name = name, rank = plainNumber(rank), max = plainNumber(max) }
      end
    end
    return list, "GetSkillLineInfo"
  end
  return list, "none"
end

-- The profession of a list that a skill line belongs to, by ID or, without it, by name.
local function professionOf(list, skillLine, name)
  for _, prof in ipairs(list or {}) do
    if prof.id == skillLine or prof.name == name then return prof end
  end
end
ns.ProfessionOf = professionOf

-- Drops the recipes of a profession the character has unlearned. Only those that were
-- matched to a profession when they were read (entry.name is then that profession's), and
-- never on an empty list, which may just not be ready.
local function dropUnlearned()
  if #char.professions == 0 then return end
  for skillLine, entry in pairs(char.recipes) do
    if not entry.unlisted and not professionOf(char.professions, skillLine, entry.name) then
      char.recipes[skillLine] = nil
    end
  end
end

local function scanInfo()
  local className, classFile = UnitClass("player")
  char.class = plainString(classFile) or char.class
  char.className = plainString(className) or char.className
  char.level = plainNumber(UnitLevel("player")) or char.level
  char.faction = plainString((UnitFactionGroup("player"))) or char.faction
  char.money = plainNumber(GetMoney()) or char.money
  char.professions = (readProfessions())
  dropUnlearned()
end

local TradeSkill = C_TradeSkillUI
local BASIC_REAGENT = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1

local function tradeCall(name, ...)
  local f = TradeSkill and TradeSkill[name]
  if not f then return end
  local ok, value = pcall(f, ...)
  if ok then return plain(value) end
end

-- The profession whose window is open: skill line and name. Nil when none is, or when it
-- shows someone else's recipes (a chat link, the guild's, a crafting NPC).
local function openProfession()
  if tradeCall("IsTradeSkillLinked") or tradeCall("IsTradeSkillGuild") or tradeCall("IsNPCCrafting") then return end
  local info = tradeCall("GetBaseProfessionInfo")
  if type(info) ~= "table" then return end
  local skillLine = plainNumber(info.professionID)
  if skillLine and skillLine > 0 then return skillLine, plainString(info.professionName) end
end

local recipeRead = {}       -- recipeID -> true once its reagents were read in this session

-- Notes what a recipe makes and needs in the shared dictionary. Reagents that are not
-- items (currencies) and optional ones are left out.
local function noteRecipe(id, info)
  if recipeRead[id] and db.recipes[id] then return end
  local recipe = { name = plainString(info.name), reagents = {} }
  local schematic = tradeCall("GetRecipeSchematic", id, false)
  if type(schematic) == "table" then
    recipe.name = recipe.name or plainString(schematic.name)
    recipe.item = itemID(schematic.outputItemID)
    local makes = plainNumber(schematic.quantityMin)
    if recipe.item and makes and makes > 1 then recipe.makes = makes end
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
      local reagent = plainNumber(slot.reagentType) == BASIC_REAGENT and slot.reagents and slot.reagents[1]
      local item = reagent and itemID(reagent.itemID)
      if item then
        recipe.reagents[#recipe.reagents + 1] = { id = item, count = plainNumber(slot.quantityRequired) or 1 }
        noteItem(item)
      end
    end
    recipeRead[id] = true
  end
  if recipe.item then
    noteItem(recipe.item)
  else
    recipe.icon = plainNumber(info.icon)
  end
  db.recipes[id] = recipe
end

local function scanRecipes()
  local skillLine, name = openProfession()
  local ids = skillLine and tradeCall("GetAllRecipeIDs")
  if type(ids) ~= "table" or #ids == 0 then return end    -- closed, or not loaded yet
  local known = {}
  for _, id in ipairs(ids) do
    id = plainNumber(id)
    local info = id and tradeCall("GetRecipeInfo", id)
    if type(info) == "table" and plain(info.learned) == true then
      known[#known + 1] = id
      noteRecipe(id, info)
    end
  end
  local old = char.recipes[skillLine]
  if #known == 0 and old and #old.known > 0 then return end
  table.sort(known)
  local prof = professionOf(char.professions, skillLine, name)
  char.recipes[skillLine] = { name = prof and prof.name or name, seen = time(), known = known,
    unlisted = not prof or nil }
end

-- Rows hidden under headers the player collapsed, from the last scan (for /roster).
local collapsedRows = { currencies = 0, reputations = 0 }

local CurrencyInfo = C_CurrencyInfo

-- The ID of a currency tab row: its currencyID field (11.0.0 and later) or its link.
local function currencyRowID(index, info)
  local id = plainNumber(info.currencyID)
  if id then return id end
  if CurrencyInfo.GetCurrencyListLink then
    local ok, link = pcall(CurrencyInfo.GetCurrencyListLink, index)
    link = ok and plainString(link) or nil
    return link and tonumber(link:match("currency:(%d+)"))
  end
end

local function currencyEntry(info)
  local quantity = plainNumber(info.quantity)
  if not quantity then return end
  local max = plainNumber(info.maxQuantity)
  return { name = plainString(info.name), quantity = quantity, max = (max and max > 0) and max or nil,
    accountWide = plain(info.isAccountWide) == true or nil }
end

-- The currency tab's rows plus WATCHED_CURRENCIES. Returns nil without the API.
local function readCurrencies()
  if not (CurrencyInfo and CurrencyInfo.GetCurrencyListSize and CurrencyInfo.GetCurrencyListInfo) then return end
  local list, collapsed = {}, 0
  local ok, size = pcall(CurrencyInfo.GetCurrencyListSize)
  size = ok and plainNumber(size) or 0
  for i = 1, size do
    local okInfo, info = pcall(CurrencyInfo.GetCurrencyListInfo, i)
    if okInfo and type(info) == "table" then
      if plain(info.isHeader) == true then
        if plain(info.isHeaderExpanded) == false then collapsed = collapsed + 1 end
      else
        local id, entry = currencyRowID(i, info), currencyEntry(info)
        if id and id > 0 and entry then list[id] = entry end
      end
    end
  end
  if CurrencyInfo.GetCurrencyInfo then
    for _, id in ipairs(WATCHED_CURRENCIES) do
      if not list[id] then
        local okInfo, info = pcall(CurrencyInfo.GetCurrencyInfo, id)
        if okInfo and type(info) == "table"
          and (plain(info.discovered) == true or (plainNumber(info.quantity) or 0) > 0) then
          list[id] = currencyEntry(info)
        end
      end
    end
  end
  return list, collapsed
end

local Reputation = C_Reputation

-- A reputation tab row as C_Reputation's FactionData, or built from GetFactionInfo on
-- clients without it.
local function factionRow(index)
  if Reputation and Reputation.GetFactionDataByIndex then
    local ok, data = pcall(Reputation.GetFactionDataByIndex, index)
    if ok and type(data) == "table" then return data end
    return
  end
  if not GetFactionInfo then return end
  local ok, name, _, standingID, barMin, barMax, barValue, atWarWith, _, isHeader, isCollapsed, hasRep, _,
    isChild, factionID = pcall(GetFactionInfo, index)
  if not ok then return end
  return { name = name, reaction = standingID, currentReactionThreshold = barMin,
    nextReactionThreshold = barMax, currentStanding = barValue, atWarWith = atWarWith, isHeader = isHeader,
    isCollapsed = isCollapsed, isHeaderWithRep = hasRep, isChild = isChild, factionID = factionID }
end

local function numFactions()
  local count = Reputation and Reputation.GetNumFactions or GetNumFactions
  if not count then return 0 end
  local ok, n = pcall(count)
  return ok and plainNumber(n) or 0
end

-- "Exalted" and so on, in the client's language and the character's gender.
local function rankName(rank)
  local label = "FACTION_STANDING_LABEL" .. rank
  if GetText then
    local ok, text = pcall(GetText, label, plainNumber(UnitSex("player")))
    text = ok and plainString(text) or nil
    if text then return text end
  end
  return plainString(_G[label])
end

-- The reputation tab's factions (headers only when they have a reputation of their own).
-- Returns the list, the collapsed headers and the number of rows.
local function readReputations()
  local list, collapsed, header = {}, 0, nil
  local rows = numFactions()
  for i = 1, rows do
    local data = factionRow(i)
    if data then
      local name = plainString(data.name)
      local isHeader = plain(data.isHeader) == true
      if isHeader then
        if plain(data.isCollapsed) == true then collapsed = collapsed + 1 end
        if plain(data.isChild) ~= true then header = name end
      end
      local id = plainNumber(data.factionID)
      if id and id > 0 and name and (not isHeader or plain(data.isHeaderWithRep) == true) then
        local rank = plainNumber(data.reaction)
        local low, high = plainNumber(data.currentReactionThreshold), plainNumber(data.nextReactionThreshold)
        local standing = plainNumber(data.currentStanding)
        local entry = { name = name, rank = rank, rankName = rank and rankName(rank) or nil, standing = standing,
          header = header ~= name and header or nil, atWar = plain(data.atWarWith) == true or nil,
          accountWide = plain(data.isAccountWide) == true or nil }
        if low and standing then entry.value = standing - low end
        if low and high and high > low then entry.max = high - low end
        list[id] = entry
      end
    end
  end
  return list, collapsed, rows
end

local function scanCurrencies()
  local list, collapsed = readCurrencies()
  if not list then return end
  collapsedRows.currencies = collapsed
  -- An empty list while some were saved: the tab is not ready yet, keep the saved copy.
  if next(list) == nil and next(char.currencies) ~= nil then return end
  char.currencies = list
  char.seen.currencies = time()
end

local function scanReputations()
  local list, collapsed, rows = readReputations()
  if rows == 0 then return end      -- no API, or the tab is not ready yet
  collapsedRows.reputations = collapsed
  char.reputations = list
  char.seen.reputations = time()
end

local QuestLog = C_QuestLog
-- Until the game has sent QUEST_LOG_UPDATE once, an empty quest log may just be not ready.
local questLogReady = false

local function questCall(name, ...)
  local fn = QuestLog and QuestLog[name]
  if not fn then return end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function numQuestLogEntries()
  local n = questCall("GetNumQuestLogEntries")
  if n == nil and GetNumQuestLogEntries then
    local ok, m = pcall(GetNumQuestLogEntries)
    n = ok and m or nil
  end
  return plainNumber(n) or 0
end

-- A quest log row as C_QuestLog's QuestInfo, or built from GetQuestLogTitle on clients
-- without it. complete is true when ready to turn in, failed when failed.
local function questRow(index)
  if QuestLog and QuestLog.GetInfo then
    local info = questCall("GetInfo", index)
    if type(info) ~= "table" then return end
    local id = plainNumber(info.questID)
    local row = { title = info.title, level = info.level, isHeader = info.isHeader,
      isCollapsed = info.isCollapsed, isHidden = info.isHidden, frequency = info.frequency, questID = id }
    if id and plain(info.isHeader) ~= true then
      row.complete = plain(questCall("IsComplete", id)) == true
      row.failed = plain(questCall("IsFailed", id)) == true
    end
    return row
  end
  if not GetQuestLogTitle then return end
  local ok, title, level, _, isHeader, isCollapsed, isComplete, frequency, questID = pcall(GetQuestLogTitle, index)
  if not ok then return end
  isComplete = plainNumber(isComplete)
  return { title = title, level = level, isHeader = isHeader, isCollapsed = isCollapsed, frequency = frequency,
    questID = plainNumber(questID), complete = isComplete == 1, failed = isComplete == -1 }
end

-- The quest's objectives: { text, type, have, need, done }. C_QuestLog.GetQuestObjectives,
-- or the quest log leader boards (have/need taken from the "4/10" in the text).
local function questObjectives(questID, index)
  local list = {}
  local objectives = questCall("GetQuestObjectives", questID)
  if type(objectives) == "table" then
    for _, o in ipairs(objectives) do
      if type(o) == "table" then
        list[#list + 1] = { text = plainString(o.text), type = plainString(o.type),
          have = plainNumber(o.numFulfilled), need = plainNumber(o.numRequired), done = plain(o.finished) == true }
      end
    end
    return list
  end
  if not (GetNumQuestLeaderBoards and GetQuestLogLeaderBoard) then return list end
  local okN, n = pcall(GetNumQuestLeaderBoards, index)
  for i = 1, okN and plainNumber(n) or 0 do
    local ok, text, kind, done = pcall(GetQuestLogLeaderBoard, i, index)
    text = ok and plainString(text) or nil
    if text then
      local have, need = text:match("(%d+)%s*/%s*(%d+)")
      list[#list + 1] = { text = text, type = plainString(kind), have = tonumber(have), need = tonumber(need),
        done = plain(done) == true or plain(done) == 1 }
    end
  end
  return list
end

-- The quests in the quest log, by ID. Returns the list, the headers and the rows.
-- C_QuestLog lists every quest, also those under a header the player collapsed (tested in
-- Forever: all 14 headers collapsed, all 24 quests read), so nothing is left out.
local function readQuests()
  local list, headers, header = {}, 0, nil
  local rows = numQuestLogEntries()
  for i = 1, rows do
    local row = questRow(i)
    if row then
      local title = plainString(row.title)
      if plain(row.isHeader) == true then
        header = title
        headers = headers + 1
      elseif row.questID and row.questID > 0 and title and plain(row.isHidden) ~= true then
        local frequency = plainNumber(row.frequency)
        list[row.questID] = { title = title, level = plainNumber(row.level), header = header,
          complete = row.complete or nil, failed = row.failed or nil,
          daily = frequency == 1 or nil, weekly = frequency == 2 or nil,
          objectives = questObjectives(row.questID, i) }
      end
    end
  end
  return list, headers, rows
end

-- Every quest this character has turned in, as a sorted list of IDs (no names: the game only
-- knows the names of quests it has loaded). Returns nil without the API.
local function readQuestsDone()
  local ids, via = questCall("GetAllCompletedQuestIDs"), "C_QuestLog"
  local list = {}
  if type(ids) == "table" then
    for _, id in ipairs(ids) do
      id = plainNumber(id)
      if id and id > 0 then list[#list + 1] = id end
    end
  elseif GetQuestsCompleted then
    via = "GetQuestsCompleted"
    local ok, set = pcall(GetQuestsCompleted)
    if not (ok and type(set) == "table") then return end
    for id, done in pairs(set) do
      id = plainNumber(id)
      if id and id > 0 and done then list[#list + 1] = id end
    end
  else
    return
  end
  table.sort(list)
  return list, via
end

local function scanQuests()
  local list, _, rows = readQuests()
  -- An empty log before the game said it is ready, while some were saved: keep the saved copy.
  if rows == 0 and not questLogReady and next(char.quests) ~= nil then return end
  char.quests = list
  char.seen.quests = time()
end

local turnedIn = {}   -- quests turned in this session: kept even if the list lags behind

local function scanQuestsDone()
  local list = readQuestsDone()
  if not list then return end
  if #list == 0 and #char.questsDone > 0 then return end   -- not loaded yet
  local have = {}
  for _, id in ipairs(list) do have[id] = true end
  for id in pairs(turnedIn) do
    if not have[id] then list[#list + 1] = id end
  end
  table.sort(list)
  char.questsDone = list
  char.seen.questsDone = time()
end

-- QUEST_TURNED_IN: the quest is noted at once, in case the full list is not updated yet.
local function questTurnedIn(id)
  id = plainNumber(id)
  if not (char and id and id > 0) then return end
  turnedIn[id] = true
  for _, done in ipairs(char.questsDone) do
    if done == id then return end
  end
  table.insert(char.questsDone, id)
  table.sort(char.questsDone)
  char.seen.questsDone = time()
end

local SCANS = { info = scanInfo, bags = scanBags, bank = scanBank, mail = scanMail, equip = scanEquip,
  currencies = scanCurrencies, reputations = scanReputations, quests = scanQuests, questsDone = scanQuestsDone,
  recipes = scanRecipes }
local ORDER = { "info", "bags", "bank", "mail", "equip", "currencies", "reputations", "quests", "questsDone",
  "recipes" }

local function flush()
  flushPending = false
  if not char then return end
  if InCombatLockdown() then return end   -- PLAYER_REGEN_ENABLED calls flush again
  for _, kind in ipairs(ORDER) do
    if dirty[kind] then
      dirty[kind] = nil
      SCANS[kind]()
    end
  end
  ns.RefreshWindow()
end

local function redrawSoon()
  if not flushPending then
    flushPending = true
    C_Timer.After(FLUSH_DELAY, flush)
  end
end

function request(kind)
  dirty[kind] = true
  redrawSoon()
end

------------------------------------------------------------------------------------------
-- Saved data
------------------------------------------------------------------------------------------

local function initDB()
  if type(RosterReportDB) ~= "table" then RosterReportDB = {} end
  db = RosterReportDB
  if type(db.chars) ~= "table" then db.chars = {} end
  if type(db.items) ~= "table" then db.items = {} end
  if type(db.recipes) ~= "table" then db.recipes = {} end
  db.v = FORMAT
  -- Earlier versions could store item ID 0 (an empty equipment slot, 0.1.0) or a count
  -- of 0 (the ammo slot, up to 0.2.0): drop both.
  for _, c in pairs(db.chars) do
    for _, place in ipairs(PLACES) do
      local items = type(c) == "table" and c[place]
      if type(items) == "table" then
        for id, count in pairs(items) do
          if type(id) ~= "number" or id <= 0 or type(count) ~= "number" or count <= 0 then items[id] = nil end
        end
      end
    end
  end
  db.items[0] = nil
  ns.InitPlan()
end

-- Drops items no character holds (nor needs for a recipe or the plan) and recipes none knows any more, to keep the file small.
local function pruneItems()
  local used, known = {}, {}
  for _, c in pairs(db.chars) do
    for _, entry in pairs(c.recipes or {}) do
      for _, id in ipairs(entry.known) do known[id] = true end
    end
    for _, place in ipairs(PLACES) do
      if type(c[place]) == "table" then
        for id in pairs(c[place]) do used[id] = true end
      end
    end
  end
  for id, recipe in pairs(db.recipes) do
    if known[id] then
      if recipe.item then used[recipe.item] = true end
      for _, reagent in ipairs(recipe.reagents) do used[reagent.id] = true end
    else
      db.recipes[id] = nil
      recipeRead[id] = nil
    end
  end
  ns.AddPlanItems(used)
  for id in pairs(db.items) do
    if not used[id] then db.items[id] = nil end
  end
end

-- The character's full name. Forever gives the surname as UnitName's second value, but
-- right after login it may give only the first name: returns nil, first until then.
local function fullName()
  local first, surname = UnitName("player")
  first, surname = plainString(first), plainString(surname)
  if not first or first == UNKNOWNOBJECT then return end
  if surname then return first .. " " .. surname, first end
  return nil, first
end

local frame = CreateFrame("Frame")

local function start(key, firstOnly)
  charKey = key
  local c = db.chars[key]
  if type(c) ~= "table" then c = {} end
  if type(c.seen) ~= "table" then c.seen = {} end
  for _, place in ipairs(PLACES) do
    if type(c[place]) ~= "table" then c[place] = {} end
  end
  if type(c.currencies) ~= "table" then c.currencies = {} end
  if type(c.reputations) ~= "table" then c.reputations = {} end
  if type(c.quests) ~= "table" then c.quests = {} end
  if type(c.questsDone) ~= "table" then c.questsDone = {} end
  if type(c.recipes) ~= "table" then c.recipes = {} end
  db.chars[key] = c
  char = c
  -- A copy of this character saved under its first name only (surname not ready in an
  -- earlier session): same first name and class.
  local old = firstOnly and db.chars[firstOnly]
  if firstOnly ~= key and type(old) == "table" and old.class == plainString(select(2, UnitClass("player"))) then
    db.chars[firstOnly] = nil
  end

  for _, event in ipairs({ "BAG_UPDATE", "BAG_UPDATE_DELAYED", "BAG_CONTAINER_UPDATE",
    "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BANK_TABS_CHANGED",
    "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
    "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_LEVEL_UP", "PLAYER_MONEY", "SKILL_LINES_CHANGED", "PLAYER_REGEN_ENABLED",
    "CURRENCY_DISPLAY_UPDATE", "UPDATE_FACTION", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "GET_ITEM_INFO_RECEIVED", "PLAYER_LOGOUT" }) do
    pcall(frame.RegisterEvent, frame, event)
  end
  if SendMail then hooksecurefunc("SendMail", mailSending) end
  request("info")
  request("bags")
  request("equip")
  request("currencies")
  request("reputations")
  request("quests")
  request("questsDone")
end

local nameTries = 0
local function waitForName()
  local key, first = fullName()
  nameTries = nameTries + 1
  if key then
    start(key, first)
  elseif nameTries >= NAME_TRIES and first then
    start(first)                 -- no surname after waiting: keep the first name
  else
    C_Timer.After(1, waitForName)
  end
end

------------------------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------------------------

local BANKER = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Banker
local bankSet = {}
for _, bag in ipairs(BANK) do bankSet[bag] = true end

local function openBank()
  bankOpen = true
  request("bank")
end

frame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON_NAME then return end
    frame:UnregisterEvent("ADDON_LOADED")
    initDB()
    if IsLoggedIn() then waitForName() else frame:RegisterEvent("PLAYER_LOGIN") end
  elseif event == "PLAYER_LOGIN" then
    frame:UnregisterEvent("PLAYER_LOGIN")
    waitForName()
  elseif event == "BAG_UPDATE" then
    if bankOpen and bankSet[arg1] then request("bank") else request("bags") end
  elseif event == "BAG_UPDATE_DELAYED" or event == "BAG_CONTAINER_UPDATE" then
    request("bags")
    if bankOpen then request("bank") end
  elseif event == "PLAYERBANKSLOTS_CHANGED" or event == "BANK_TABS_CHANGED" then
    if bankOpen then request("bank") end
  elseif event == "BANKFRAME_OPENED" then
    openBank()
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen = false
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
    if BANKER and arg1 == BANKER then openBank() end
  elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    if BANKER and arg1 == BANKER then bankOpen = false end
  elseif event == "MAIL_SHOW" then
    mailOpen, inboxReady = true, false
    ns.PlanMailOpened()
    request("mail")
  elseif event == "MAIL_INBOX_UPDATE" then
    if mailOpen then
      inboxReady = true
      request("mail")
    end
  elseif event == "MAIL_CLOSED" then
    mailOpen = false
    pendingMail = nil
  elseif event == "MAIL_SEND_SUCCESS" then
    mailSent()
  elseif event == "MAIL_FAILED" then
    pendingMail = nil
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    request("equip")
  elseif event == "PLAYER_LEVEL_UP" or event == "PLAYER_MONEY" or event == "SKILL_LINES_CHANGED" then
    request("info")
  elseif event == "CURRENCY_DISPLAY_UPDATE" then
    request("currencies")
  elseif event == "UPDATE_FACTION" then
    request("reputations")
  elseif event == "QUEST_LOG_UPDATE" then
    questLogReady = true
    request("quests")
  elseif event == "QUEST_TURNED_IN" then
    questTurnedIn(arg1)
    request("quests")
    request("questsDone")
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE"
    or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    request("recipes")
  elseif event == "PLAYER_REGEN_ENABLED" then
    if next(dirty) then flush() end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    local id = plainNumber(arg1)
    if id and nameLoaded(id) then redrawSoon() end
  elseif event == "PLAYER_LOGOUT" then
    pruneItems()
  end
end)
frame:RegisterEvent("ADDON_LOADED")

------------------------------------------------------------------------------------------
-- Export window: the whole of RosterReportDB, the same data as the saved file, as JSON,
-- selected, ready for Ctrl+C. It is how the data leaves the game without looking for the
-- file under WTF. The JSON is the one scripts/rosterreport-json.lua makes from the saved
-- file (same keys, order and values), only without indentation: one value per line and
-- no leading spaces, so that pasting it somewhere that trims spaces does not change it.
-- Keep both encoders in step.
------------------------------------------------------------------------------------------

local function sortedKeys(t, less)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, less)
  return keys
end

local ALWAYS_ARRAY = { professions = true, objectives = true, questsDone = true, known = true, reagents = true }
local JSON_ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function jsonString(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return JSON_ESCAPES[c] or ("\\u%04x"):format(c:byte())
  end) .. '"'
end

local function keyLess(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta == "number" end
  return a < b
end

-- Appends v to out. Only the fields in ALWAYS_ARRAY are arrays: an item map whose IDs
-- happened to be 1..n must still come out as an object.
local function jsonValue(v, out, asArray)
  local kind = type(v)
  if kind == "table" then
    local open, close, list = "{", "}", nil
    if asArray then
      open, close, list = "[", "]", {}
      for i = 1, #v do list[i] = i end
    else
      list = sortedKeys(v, keyLess)
    end
    if #list == 0 then out[#out + 1] = open .. close; return end
    out[#out + 1] = open .. "\n"
    for i, k in ipairs(list) do
      if i > 1 then out[#out + 1] = ",\n" end
      if not asArray then out[#out + 1] = jsonString(tostring(k)) .. ": " end
      jsonValue(v[k], out, not asArray and ALWAYS_ARRAY[k])
    end
    out[#out + 1] = "\n" .. close
  elseif kind == "string" then
    out[#out + 1] = jsonString(v)
  elseif kind == "number" then
    if v ~= v or v == math.huge or v == -math.huge then
      out[#out + 1] = "null"
    elseif v == math.floor(v) then
      out[#out + 1] = ("%d"):format(v)
    else
      out[#out + 1] = ("%.14g"):format(v)
    end
  elseif kind == "boolean" then
    out[#out + 1] = tostring(v)
  else
    out[#out + 1] = "null"
  end
end

local function exportText()
  pruneItems()        -- as in the saved file, which is written after pruning at logout
  local out = {}
  jsonValue(db, out)
  return table.concat(out)
end

local exportFrame
local function showExport()
  if not exportFrame then
    local f = CreateFrame("Frame", "RosterReportExportFrame", UIParent)
    f:SetSize(640, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -10)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -32)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetMaxLetters(0)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(580)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    scroll:SetScrollChild(edit)
    f.edit = edit
    tinsert(UISpecialFrames, "RosterReportExportFrame")
    exportFrame = f
  end
  local text = exportText()
  exportFrame.title:SetText(("RosterReport: all data (JSON, %d KB). Ctrl+C to copy, Esc to close.")
    :format(math.ceil(#text / 1024)))
  exportFrame:Show()
  exportFrame.edit:SetText(text)
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end
ns.ShowExport = showExport      -- for the button in Window.lua

local function toggleExport()
  if exportFrame and exportFrame:IsShown() then exportFrame:Hide() else showExport() end
end

------------------------------------------------------------------------------------------
-- Slash command
------------------------------------------------------------------------------------------

local function countItems(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end

local function printStatus()
  if not next(db.chars) then
    p("no characters recorded yet.")
    return
  end
  for _, key in ipairs(sortedKeys(db.chars)) do
    local c = db.chars[key]
    local parts = {}
    for _, place in ipairs(PLACES) do
      local seen = c.seen and c.seen[place]
      if place == "mail" and c.seen and c.seen.mailSent and c.seen.mailSent > (seen or 0) then
        seen = c.seen.mailSent
      end
      parts[#parts + 1] = seen and ("%s %d (%s)"):format(place, countItems(c[place]), date("%d/%m %H:%M", seen))
        or (place .. " never")
    end
    for _, kind in ipairs({ "currencies", "reputations", "quests", "questsDone" }) do
      local seen = c.seen and c.seen[kind]
      local hidden = key == charKey and (collapsedRows[kind] or 0) > 0
        and (" +%d collapsed header(s)"):format(collapsedRows[kind]) or ""
      parts[#parts + 1] = seen and ("%s %d%s"):format(kind, countItems(c[kind]), hidden) or (kind .. " never")
    end
    local recipes, opened = 0, 0
    for _, entry in pairs(c.recipes or {}) do
      recipes, opened = recipes + #entry.known, opened + 1
    end
    parts[#parts + 1] = opened > 0 and ("recipes %d (%d profession(s))"):format(recipes, opened) or "recipes never"
    p(("%s%s, %s %s: %s"):format(key, key == charKey and " (you)" or "", tostring(c.level or "?"),
      c.className or c.class or "?", table.concat(parts, ", ")))
  end
end

local function printDebug()
  p(("client %s, interface %s, in combat: %s"):format(tostring((GetBuildInfo())),
    tostring(select(4, GetBuildInfo())), tostring(InCombatLockdown())))
  local first, second = UnitName("player")
  p(("UnitName: %s | %s -> key %s"):format(tostring(first), tostring(second), tostring(charKey)))
  p("C_Container: " .. tostring(Container ~= nil) .. ", Enum.BagIndex: " .. tostring(next(BagIndex) ~= nil))
  local bags = {}
  for _, bag in ipairs(CARRIED) do bags[#bags + 1] = ("%s=%d"):format(tostring(bag), numSlots(bag)) end
  p("carried bags (index=slots): " .. table.concat(bags, " "))
  local bank = {}
  for _, bag in ipairs(BANK) do bank[#bank + 1] = ("%s=%d"):format(tostring(bag), numSlots(bag)) end
  p(("bank tabs (open: %s): %s"):format(tostring(bankOpen), table.concat(bank, " ")))
  if GetInboxNumItems then
    local shown, total = GetInboxNumItems()
    p(("mail (open: %s): %s shown, %s total"):format(tostring(mailOpen), tostring(shown), tostring(total)))
  end
  local profs, via = readProfessions()
  local names = {}
  for _, prof in ipairs(profs) do
    names[#names + 1] = ("%s %s/%s"):format(prof.name, tostring(prof.rank), tostring(prof.max))
  end
  p(("professions via %s: %s"):format(via, #names > 0 and table.concat(names, ", ") or "none"))
  local trade = {}
  for _, name in ipairs({ "GetBaseProfessionInfo", "GetAllRecipeIDs", "GetRecipeInfo", "GetRecipeSchematic" }) do
    if TradeSkill and TradeSkill[name] then trade[#trade + 1] = name end
  end
  local skillLine, skillName = openProfession()
  local ids = tradeCall("GetAllRecipeIDs")
  p(("recipe API: %s; open: %s %s, %s recipe IDs, %d recipes noted"):format(
    #trade > 0 and table.concat(trade, ", ") or "none", tostring(skillLine), tostring(skillName),
    type(ids) == "table" and #ids or "no", countItems(db.recipes)))
  p(("items known: %d, names still loading: %d"):format(countItems(db.items), countItems(waitingNames)))
  if CurrencyInfo then
    local ok, size = pcall(CurrencyInfo.GetCurrencyListSize or function() end)
    local list, collapsed = readCurrencies()
    p(("C_CurrencyInfo: list size %s, read %d, collapsed headers %s"):format(tostring(ok and size),
      countItems(list), tostring(collapsed)))
    for _, id in ipairs(WATCHED_CURRENCIES) do
      local info = CurrencyInfo.GetCurrencyInfo and select(2, pcall(CurrencyInfo.GetCurrencyInfo, id))
      if type(info) == "table" then
        p(("  currency %d: %s, quantity %s, max %s, discovered %s, account %s"):format(id, tostring(info.name),
          tostring(info.quantity), tostring(info.maxQuantity), tostring(info.discovered), tostring(info.isAccountWide)))
      else
        p(("  currency %d: %s"):format(id, tostring(info)))
      end
    end
  else
    p("C_CurrencyInfo: missing")
  end
  local reps, collapsed, rows = readReputations()
  p(("reputation via %s: %d rows, %d factions read, collapsed headers %d"):format(
    Reputation and Reputation.GetFactionDataByIndex and "C_Reputation" or (GetFactionInfo and "GetFactionInfo" or "none"),
    rows, countItems(reps), collapsed))
  local shown = 0
  for _, id in ipairs(sortedKeys(reps)) do
    local r = reps[id]
    if shown < 3 or (r.name or ""):find("Durotar") or (r.name or ""):find("Azeroth") then
      shown = shown + 1
      p(("  faction %d: %s, %s (%s), %s/%s, header %s"):format(id, r.name, tostring(r.rankName), tostring(r.rank),
        tostring(r.value), tostring(r.max), tostring(r.header)))
    end
  end
  local apis = {}
  for _, name in ipairs({ "GetNumQuestLogEntries", "GetInfo", "IsComplete", "IsFailed", "GetQuestObjectives",
    "GetAllCompletedQuestIDs" }) do
    if QuestLog and QuestLog[name] then apis[#apis + 1] = name end
  end
  for _, name in ipairs({ "GetQuestLogTitle", "GetQuestLogLeaderBoard", "GetQuestsCompleted" }) do
    if _G[name] then apis[#apis + 1] = name end
  end
  p("quest API: " .. (#apis > 0 and table.concat(apis, ", ") or "none"))
  local quests, questHeaders, questRows = readQuests()
  p(("quest log: %d rows, %d quests read, %d headers, log ready %s"):format(questRows,
    countItems(quests), questHeaders, tostring(questLogReady)))
  shown = 0
  for _, id in ipairs(sortedKeys(quests)) do
    if shown >= 3 then break end
    shown = shown + 1
    local q = quests[id]
    local goals = {}
    for _, o in ipairs(q.objectives) do
      goals[#goals + 1] = ("%s [%s %s/%s%s]"):format(tostring(o.text), tostring(o.type), tostring(o.have),
        tostring(o.need), o.done and " done" or "")
    end
    p(("  quest %d: %s (%s), header %s%s%s: %s"):format(id, q.title, tostring(q.level), tostring(q.header),
      q.complete and ", complete" or "", q.failed and ", failed" or "",
      #goals > 0 and table.concat(goals, "; ") or "no objectives"))
  end
  local done, via = readQuestsDone()
  p(("completed quests via %s: %s"):format(tostring(via or "none"), done and #done or "-"))
end

SLASH_ROSTERREPORT1 = "/roster"
SLASH_ROSTERREPORT2 = "/rosterreport"
SlashCmdList.ROSTERREPORT = function(msg)
  msg = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if not db then
    p("not loaded yet.")
  elseif cmd == "" or cmd == "status" then
    printStatus()
  elseif cmd == "window" then
    ns.ToggleWindow()
  elseif cmd == "export" then
    toggleExport()
  elseif cmd == "plan" then
    ns.ShowPlanPaste()
  elseif cmd == "debug" then
    printDebug()
  elseif cmd == "forget" and rest ~= "" then
    if rest == charKey then
      p("can't forget the character you are playing.")
    elseif db.chars[rest] then
      db.chars[rest] = nil
      ns.ForgetInPlan(rest)
      pruneItems()
      ns.RefreshWindow()
      p("forgot " .. rest .. ".")
    else
      p("no character named " .. rest .. " (use the full name, as /roster shows it).")
    end
  else
    p("/roster: status | window: inventories | export: copy window | plan: paste a plan | forget <Name Surname> | debug")
  end
end

------------------------------------------------------------------------------------------
-- Command menu: the addon's entry in the game's addon menu by the minimap
-- (## AddonCompartmentFunc in the .toc) opens a menu with every /roster command, grouped
-- in sections. Menu texts are in Spanish (read by the user). Each item calls the same
-- handler as its slash command; forgetting a character asks for confirmation first.
------------------------------------------------------------------------------------------
local function run(cmd) SlashCmdList.ROSTERREPORT(cmd) end

StaticPopupDialogs.ROSTERREPORT_FORGET = {
  text = "¿Olvidar a %s?\nSe borra todo lo apuntado de ese personaje.",
  button1 = YES or "Sí",
  button2 = NO or "No",
  OnAccept = function(_, name) run("forget " .. name) end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

-- A menu button with a tooltip saying what it does and its command.
local function commandItem(parent, text, cmd, hint, onClick)
  local button = parent:CreateButton(text, onClick or (cmd and function() run(cmd) end) or nil)
  if button.SetTooltip then
    button:SetTooltip(function(tooltip)
      tooltip:SetText(text)
      tooltip:AddLine(hint, 1, 1, 1, true)
      if cmd then tooltip:AddLine("/roster" .. (cmd ~= "" and (" " .. cmd) or ""), 0.4, 0.8, 1) end
    end)
  end
  return button
end

local function buildMenu(_, root)
  root:CreateTitle("RosterReport")
  root:CreateTitle("Datos")
  commandItem(root, "Inventario de los personajes", "window",
    "Abre o cierra la ventana con las bolsas, el banco, el correo, las profesiones y las recetas de cada personaje. Puedes ponerle una tecla en Opciones > Atajos de teclado.")
  commandItem(root, "Ventana de exportar", "export",
    "Abre o cierra la ventana con todos los datos, lo mismo que el archivo guardado, para copiarlos con Ctrl+C.")
  commandItem(root, "Pegar reparto", "plan",
    "Abre la ventana para pegar un reparto de materiales y verlo en la ventana de personajes.")
  commandItem(root, "Estado de los personajes", "",
    "Escribe en el chat qué hay apuntado de cada personaje y cuándo se vio.")
  local forget = commandItem(root, "Olvidar personaje", nil,
    "Borra lo apuntado de otro personaje (pide confirmación). El actual no se puede olvidar.")
  local others = 0
  for _, key in ipairs(sortedKeys(db and db.chars or {})) do
    if key ~= charKey then
      others = others + 1
      commandItem(forget, key, nil, "Pide confirmación antes de borrar.", function()
        StaticPopup_Show("ROSTERREPORT_FORGET", key, nil, key)
      end)
    end
  end
  if others == 0 then
    local none = forget:CreateButton("(no hay otros personajes)")
    if none.SetEnabled then none:SetEnabled(false) end
  end
  root:CreateDivider()
  root:CreateTitle("Diagnóstico")
  commandItem(root, "Información técnica", "debug",
    "Escribe en el chat datos de la API para revisar fallos (bolsas, banco, correo, profesiones, monedas, reputaciones, misiones).")
end

function RosterReport_OnAddonCompartmentClick()
  if not db then return end
  if not (MenuUtil and MenuUtil.CreateContextMenu) then toggleExport(); return end
  -- Next frame, so the addon menu closing after this click does not close ours too.
  C_Timer.After(0, function() MenuUtil.CreateContextMenu(UIParent, buildMenu) end)
end

function RosterReport_OnAddonCompartmentEnter(_, button)
  GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText("RosterReport")
  GameTooltip:AddLine("Clic: menú de comandos (inventario, exportar, estado, diagnóstico).", 1, 1, 1)
  GameTooltip:Show()
end

function RosterReport_OnAddonCompartmentLeave()
  GameTooltip:Hide()
end
