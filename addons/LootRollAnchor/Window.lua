-- LootRollAnchor roll window: one card per item being rolled on, with the time left, what
-- each member of the group chose (Need, Greed, Transmog, Pass, or still deciding), their
-- roll and the winner. Read only: it shows what the game's loot history gives
-- (C_LootHistory, the same data as the /loot window) and never rolls or clicks anything.
--
-- Cards stay KEEP_SECONDS after their roll ends; the window opens on a new roll (unless
-- turned off) and hides when no card is left. Nothing about other players is saved.
-- Values are only compared when they are not secret (issecretvalue); a secret value is
-- shown as it comes, through SetText, or as "?".

local _, ns = ...
local T = ns.Theme

local WIDTH = 300
local PAD = 8
local ROW_H = 16
local ICON = 30
local KEEP_SECONDS = 30
local MAX_FULL_ROWS = 8   -- with more players, passes and pending go on one line each
local TICK = 0.1

local STATE = (Enum and Enum.EncounterLootDropRollState) or
  { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 }

local CHOICE = {
  [STATE.NeedMainSpec] = { "Necesidad", "need" },
  [STATE.NeedOffSpec] = { "Necesidad (2.ª)", "need" },
  [STATE.Transmog] = { "Transfiguración", "transmog" },
  [STATE.Greed] = { "Codicia", "greed" },
  [STATE.NoRoll] = { "Eligiendo…", "pending" },
  [STATE.Pass] = { "Pasa", "pass" },
}

local drops = {}   -- key -> drop model (see readDrop)
local order = {}   -- keys in the order they appeared
local sampleOn = false
local hiddenByUser = false
local ticker

local function plain(v)
  if issecretvalue and issecretvalue(v) then return nil end
  return v
end

local function db() return ns.db end

------------------------------------------------------------------------------------------
-- Window frame
------------------------------------------------------------------------------------------

local window = CreateFrame("Frame", "LootRollAnchorWindow", UIParent, "BackdropTemplate")
window:SetSize(WIDTH, 60)
window:SetFrameStrata("MEDIUM")
window:SetClampedToScreen(true)
window:SetMovable(true)
window:EnableMouse(true)
window:RegisterForDrag("LeftButton")
if window.SetDontSavePosition then window:SetDontSavePosition(true) end
T.Panel(window)
window:Hide()

local header = window:CreateFontString(nil, "OVERLAY")
T.SetFont(header, "text", T.size.title)
T.SetColor(header, T.color.gold)
header:SetPoint("TOPLEFT", PAD + 2, -PAD - 1)
header:SetText("Votaciones de botín")

local close = T.CloseButton(window, function()
  if sampleOn then return end
  hiddenByUser = true
  window:Hide()
end)
close:SetPoint("TOPRIGHT", -6, -6)

local emptyText = window:CreateFontString(nil, "OVERLAY")
T.SetFont(emptyText, "text", T.size.text)
T.SetColor(emptyText, T.color.textMuted)
emptyText:SetPoint("TOPLEFT", PAD + 2, -34)
emptyText:SetText("No hay votaciones recientes.")

local function savePosition()
  local point, _, relPoint, x, y = window:GetPoint(1)
  if point and db() then db().windowPos = { point, relPoint, math.floor(x + 0.5), math.floor(y + 0.5) } end
end

local function applyPosition()
  window:ClearAllPoints()
  local pos = db() and db().windowPos
  if pos then
    window:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  else
    window:SetPoint("LEFT", UIParent, "CENTER", 200, 0)
  end
end

window:SetScript("OnDragStart", function(self) self:StartMoving() end)
window:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  if self.SetUserPlaced then self:SetUserPlaced(false) end
  savePosition()
end)
window:SetScript("OnMouseUp", function(_, button)
  if sampleOn and button == "RightButton" then ns.SetUnlocked(false) end
end)

------------------------------------------------------------------------------------------
-- Cards
------------------------------------------------------------------------------------------

local cards = {}

local function newText(parent, which, size, color)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  T.SetFont(fs, which, size)
  T.SetColor(fs, color)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function newRow(card)
  local row = CreateFrame("Frame", nil, card)
  row:SetHeight(ROW_H)
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.bg:SetTexture(T.white)
  row.name = newText(row, "text", T.size.text, T.color.text)
  row.name:SetPoint("LEFT", 4, 0)
  row.name:SetWidth(120)
  row.choice = newText(row, "text", T.size.text, T.color.textMuted)
  row.choice:SetPoint("LEFT", 128, 0)
  row.choice:SetWidth(110)
  row.roll = newText(row, "numbers", T.size.numbers, T.color.text)
  row.roll:SetPoint("RIGHT", -4, 0)
  row.roll:SetJustifyH("RIGHT")
  return row
end

local function newCard()
  local card = CreateFrame("Frame", nil, window, "BackdropTemplate")
  T.Inset(card)
  card:SetWidth(WIDTH - PAD * 2)

  local top = CreateFrame("Frame", nil, card, "BackdropTemplate")
  T.Section(top)
  top:SetPoint("TOPLEFT", 1, -1)
  top:SetPoint("TOPRIGHT", -1, -1)
  top:SetHeight(ICON + 8)
  card.top = top

  local item = CreateFrame("Button", nil, top)
  item:SetSize(ICON, ICON)
  item:SetPoint("LEFT", 4, 0)
  item.icon = item:CreateTexture(nil, "ARTWORK")
  item.icon:SetAllPoints()
  item:SetScript("OnEnter", function(self)
    local link = self.link
    if link and plain(link) then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(link)
      GameTooltip:Show()
    end
  end)
  item:SetScript("OnLeave", function() GameTooltip:Hide() end)
  card.item = item

  card.itemName = newText(top, "text", T.size.text, T.color.text)
  card.itemName:SetPoint("TOPLEFT", item, "TOPRIGHT", 6, -1)
  card.itemName:SetPoint("RIGHT", top, "RIGHT", -6, 0)
  card.status = newText(top, "text", T.size.small, T.color.textMuted)
  card.status:SetPoint("BOTTOMLEFT", item, "BOTTOMRIGHT", 6, 1)
  card.status:SetPoint("RIGHT", top, "RIGHT", -44, 0)
  card.time = newText(top, "numbers", T.size.numbers, T.color.gold)
  card.time:SetPoint("BOTTOMRIGHT", top, "BOTTOMRIGHT", -6, 4)
  card.time:SetJustifyH("RIGHT")

  local bar = CreateFrame("StatusBar", nil, card)
  bar:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -1)
  bar:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT", 0, -1)
  bar:SetHeight(4)
  bar:SetStatusBarTexture(T.white)
  local fill = bar:GetStatusBarTexture()
  T.Gradient(fill, T.color.barTop, T.color.barBottom)
  bar:SetMinMaxValues(0, 1)
  card.bar = bar

  card.rows = {}
  card.lines = {}
  return card
end

local function colorFor(class)
  class = plain(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return { c.r, c.g, c.b, 1 } end
  return T.color.text
end

-- One full row per player.
local function fillRow(row, r, isWinner)
  row.name:SetText(r.name or "?")
  T.SetColor(row.name, colorFor(r.class))
  local choice = CHOICE[plain(r.state) or -1]
  row.choice:SetText(choice and choice[1] or "?")
  T.SetColor(row.choice, choice and T.choice[choice[2]] or T.color.textMuted)
  if r.roll ~= nil then row.roll:SetText(r.roll) else row.roll:SetText("") end
  if isWinner then
    local c = T.color.rowWinner
    row.bg:SetVertexColor(c[1], c[2], c[3], c[4])
  elseif plain(r.isSelf) then
    local c = T.color.rowSelf
    row.bg:SetVertexColor(c[1], c[2], c[3], c[4])
  else
    row.bg:SetVertexColor(0, 0, 0, 0)
  end
end

-- "Pasan (3): A, B, C" for big groups. Names are only joined when none is secret.
local function groupLine(label, list)
  local names = {}
  for _, r in ipairs(list) do
    local n = plain(r.name)
    if not n then return ("%s (%d)"):format(label, #list) end
    names[#names + 1] = n
  end
  return ("%s (%d): %s"):format(label, #list, table.concat(names, ", "))
end

local function timeLeft(d)
  if not d.endsAt then return nil end
  return math.max(0, d.endsAt - GetTime())
end

local function updateTimer(card, d)
  local left = timeLeft(d)
  if d.finished or not left then
    card.bar:Hide()
    card.time:SetText("")
  else
    card.bar:Show()
    card.bar:SetValue(d.duration and d.duration > 0 and left / d.duration or 0)
    card.time:SetText(("%d s"):format(math.ceil(left)))
  end
end

local function statusText(d)
  if d.allPassed then
    return "Todos han pasado", T.color.textDisabled
  elseif d.winner then
    return "Gana " .. (plain(d.winner.name) or "?") ..
      (plain(d.winner.roll) and (" (" .. d.winner.roll .. ")") or ""), T.color.gold
  elseif d.leader then
    return (d.isTied and "Empate a " or "Va ganando " .. (plain(d.leader.name) or "?") .. " con ") ..
      (plain(d.leader.roll) or "?"), T.color.textMuted
  elseif d.finished then
    return "Terminada", T.color.textDisabled
  end
  local waiting = 0
  for _, r in ipairs(d.rolls) do if plain(r.state) == STATE.NoRoll then waiting = waiting + 1 end end
  return waiting > 0 and ("Faltan por elegir: %d"):format(waiting) or "Tirando dados…", T.color.textMuted
end

-- Lays out one card for drop d; returns its height.
local function fillCard(card, d)
  card.item.link = d.link
  card.item.icon:SetTexture(d.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  card.itemName:SetText(d.link or d.name or "?")
  local text, color = statusText(d)
  card.status:SetText(text)
  T.SetColor(card.status, color)
  updateTimer(card, d)

  local y = -(ICON + 8 + 6)
  local winnerName = d.winner and plain(d.winner.name)
  local full, passes, pending = {}, {}, {}
  local compact = #d.rolls > MAX_FULL_ROWS
  for _, r in ipairs(d.rolls) do
    local state = plain(r.state)
    if compact and state == STATE.Pass then
      passes[#passes + 1] = r
    elseif compact and state == STATE.NoRoll then
      pending[#pending + 1] = r
    else
      full[#full + 1] = r
    end
  end

  for i, r in ipairs(full) do
    local row = card.rows[i] or newRow(card)
    card.rows[i] = row
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 4, y)
    row:SetPoint("TOPRIGHT", -4, y)
    fillRow(row, r, plain(r.isWinner) or (winnerName and plain(r.name) == winnerName))
    row:Show()
    y = y - ROW_H
  end
  for i = #full + 1, #card.rows do card.rows[i]:Hide() end

  local lineTexts = {}
  if #pending > 0 then lineTexts[#lineTexts + 1] = { groupLine("Eligiendo", pending), T.choice.pending } end
  if #passes > 0 then lineTexts[#lineTexts + 1] = { groupLine("Pasan", passes), T.choice.pass } end
  for i, lt in ipairs(lineTexts) do
    local line = card.lines[i]
    if not line then
      line = card:CreateFontString(nil, "OVERLAY")
      T.SetFont(line, "text", T.size.small)
      line:SetJustifyH("LEFT")
      line:SetWordWrap(true)
      card.lines[i] = line
    end
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", 8, y - 2)
    line:SetWidth(WIDTH - PAD * 2 - 16)
    line:SetText(lt[1])
    T.SetColor(line, lt[2])
    line:Show()
    y = y - (line:GetStringHeight() or ROW_H) - 4
  end
  for i = #lineTexts + 1, #card.lines do card.lines[i]:Hide() end

  if #d.rolls == 0 then y = y - 2 end
  local height = -y + 6
  card:SetHeight(height)
  return height
end

------------------------------------------------------------------------------------------
-- Data
------------------------------------------------------------------------------------------

local function copyRoll(r)
  if not r then return nil end
  return { name = r.playerName, class = r.playerClass, isSelf = r.isSelf, state = r.state,
           roll = r.roll, isWinner = r.isWinner }
end

-- Loot history times: seconds, or milliseconds on some clients (a roll lasts minutes,
-- so a duration over 1000 can only be milliseconds).
local function toSeconds(v, duration)
  if not v then return nil end
  if duration and duration > 1000 then return v / 1000 end
  return v
end

local function itemIcon(link)
  if not plain(link) then return nil end
  if C_Item and C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, link)
    if ok and icon then return icon end
  end
  if GetItemIcon then
    local ok, icon = pcall(GetItemIcon, link)
    if ok then return icon end
  end
end

-- Reads one drop of the loot history into a model the cards understand.
-- live: it comes from an update while playing (not from opening the history after a
-- reload), so an already finished drop is still shown.
local function readDrop(encounterID, info, live)
  local lootListKey = plain(info and info.lootListKey)
  if not (lootListKey and plain(encounterID)) then return false end
  local key = encounterID .. ":" .. lootListKey
  local d = drops[key]
  local isNew = not d
  d = d or { key = key }

  d.link = info.itemHyperlink
  d.icon = d.icon or itemIcon(d.link)
  d.allPassed = plain(info.allPassed) and true or false
  d.isTied = plain(info.isTied) and true or false
  d.winner = copyRoll(info.winner)
  d.leader = copyRoll(info.currentLeader)
  d.rolls = {}
  for i, r in ipairs(info.rollInfos or {}) do d.rolls[i] = copyRoll(r) end

  local start, duration = plain(info.startTime), plain(info.duration)
  local now = C_LootHistory.GetLootHistoryTime and plain(C_LootHistory.GetLootHistoryTime())
  if start and duration and now and duration > 0 then
    local left = toSeconds(start + duration - now, duration)
    d.duration = toSeconds(duration, duration)
    d.endsAt = GetTime() + left
  end

  local finished = d.winner ~= nil or d.allPassed or (d.endsAt ~= nil and d.endsAt <= GetTime())
  if isNew and finished and not live then return false end
  if finished and not d.finishedAt then d.finishedAt = GetTime() end
  d.finished = finished

  if isNew then
    drops[key] = d
    order[#order + 1] = key
  end
  return isNew
end

local sampleDrops

local function visibleDrops()
  if sampleOn then return sampleDrops() end
  local list = {}
  for _, key in ipairs(order) do list[#list + 1] = drops[key] end
  return list
end

------------------------------------------------------------------------------------------
-- Layout and ticking
------------------------------------------------------------------------------------------

local function layout()
  local list = visibleDrops()
  local y = -32
  for i, d in ipairs(list) do
    local card = cards[i] or newCard()
    cards[i] = card
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", PAD, y)
    y = y - fillCard(card, d) - 6
    card:Show()
  end
  for i = #list + 1, #cards do cards[i]:Hide() end
  emptyText:SetShown(#list == 0)
  if #list == 0 then y = y - 24 end
  window:SetHeight(-y + PAD - 4)
end

local function expire()
  local now = GetTime()
  local changed = false
  for i = #order, 1, -1 do
    local d = drops[order[i]]
    if d and not d.finished and d.endsAt and d.endsAt <= now then
      d.finished = true
      d.finishedAt = now
      changed = true
    end
    if d and d.finishedAt and now - d.finishedAt > KEEP_SECONDS then
      drops[order[i]] = nil
      table.remove(order, i)
      changed = true
    end
  end
  return changed
end

local function stopTicker()
  if ticker then ticker:Cancel(); ticker = nil end
end

local function tick()
  if expire() then layout() end
  local list = visibleDrops()
  for i, d in ipairs(list) do
    if cards[i] then updateTimer(cards[i], d) end
  end
  if #list == 0 and not sampleOn then
    stopTicker()
    if window:IsShown() and not window.manual then window:Hide() end
  end
end

local function startTicker()
  if not ticker then ticker = C_Timer.NewTicker(TICK, tick) end
end

local function refresh(newDrop)
  layout()
  if #order > 0 or sampleOn then startTicker() end
  if newDrop and db() and db().window ~= false and not hiddenByUser then
    window.manual = false
    window:Show()
  end
end

------------------------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, encounterID, lootListKey)
  if not (C_LootHistory and db()) then return end
  if event == "LOOT_HISTORY_UPDATE_DROP" then
    local info = C_LootHistory.GetSortedInfoForDrop(encounterID, lootListKey)
    if info then
      local isNew = readDrop(encounterID, info, true)
      if isNew then hiddenByUser = false end
      refresh(isNew)
    end
  elseif event == "LOOT_HISTORY_UPDATE_ENCOUNTER" then
    local list = C_LootHistory.GetSortedDropsForEncounter(encounterID) or {}
    local anyNew = false
    for _, info in ipairs(list) do
      if readDrop(encounterID, info, false) then anyNew = true end
    end
    if anyNew then hiddenByUser = false end
    refresh(anyNew)
  elseif event == "LOOT_HISTORY_CLEAR_HISTORY" then
    wipe(drops)
    wipe(order)
    refresh(false)
  end
end)

function ns.Window_Init()
  applyPosition()
  if C_LootHistory then
    events:RegisterEvent("LOOT_HISTORY_UPDATE_DROP")
    events:RegisterEvent("LOOT_HISTORY_UPDATE_ENCOUNTER")
    events:RegisterEvent("LOOT_HISTORY_CLEAR_HISTORY")
  end
end

------------------------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------------------------

function ns.Window_Toggle()
  if window:IsShown() and not sampleOn then
    hiddenByUser = true
    window:Hide()
  else
    hiddenByUser = false
    window.manual = true
    layout()
    window:Show()
    if #order > 0 then startTicker() end
  end
end

function ns.Window_SetAuto(on)
  db().window = on and true or false
  ns.p(on and "the roll window opens by itself on new rolls." or "the roll window only opens with /lootmove window.")
end

-- Placing mode: the window shows sample cards and can be dragged like the anchor.
function ns.Window_SetSample(on)
  sampleOn = on and true or false
  if sampleOn then
    window:Show()
    layout()
    startTicker()
  else
    savePosition()
    layout()
    if #order == 0 then
      stopTicker()
      window:Hide()
    end
  end
end

function ns.Window_Debug()
  local p = ns.p
  if not C_LootHistory then p("C_LootHistory: missing"); return end
  local encounters = C_LootHistory.GetAllEncounterInfos and C_LootHistory.GetAllEncounterInfos() or {}
  local now = C_LootHistory.GetLootHistoryTime and C_LootHistory.GetLootHistoryTime()
  p(("loot history: %d encounters · history time %s · drops in window %d"):format(
    #encounters, tostring(now), #order))
  local last = encounters[#encounters]
  if not last then return end
  p(("encounter %s: start %s, duration %s"):format(tostring(last.encounterID),
    tostring(last.startTime), tostring(last.duration)))
  local list = C_LootHistory.GetSortedDropsForEncounter(last.encounterID) or {}
  for i, info in ipairs(list) do
    if i > 3 then break end
    p(("  drop %s %s: start %s, duration %s, winner %s, allPassed %s, rolls %d, secret %s"):format(
      tostring(info.lootListKey), tostring(info.itemHyperlink), tostring(info.startTime),
      tostring(info.duration), info.winner and "yes" or "no", tostring(info.allPassed),
      #(info.rollInfos or {}),
      tostring(issecretvalue and info.rollInfos and info.rollInfos[1] and
        issecretvalue(info.rollInfos[1].playerName) or false)))
    for j, r in ipairs(info.rollInfos or {}) do
      if j > 5 then break end
      p(("    %s (%s): state %s, roll %s"):format(tostring(r.playerName), tostring(r.playerClass),
        tostring(r.state), tostring(r.roll)))
    end
  end
end

------------------------------------------------------------------------------------------
-- Sample data for placing
------------------------------------------------------------------------------------------

local sampleStart = 0

function sampleDrops()
  if GetTime() - sampleStart > 60 then sampleStart = GetTime() end
  local _, myClass = UnitClass("player")
  local me = UnitName("player") or "Tú"
  return {
    {
      name = "|cffa335ee[Espada de ejemplo]|r", icon = "Interface\\Icons\\INV_Sword_04",
      duration = 60, endsAt = sampleStart + 60, rolls = {
        { name = "Aldric", class = "WARRIOR", state = STATE.NeedMainSpec },
        { name = me, class = myClass, isSelf = true, state = STATE.Greed },
        { name = "Brisa", class = "MAGE", state = STATE.Pass },
        { name = "Corvo", class = "HUNTER", state = STATE.NoRoll },
        { name = "Dalia", class = "PRIEST", state = STATE.NoRoll },
      },
    },
    {
      name = "|cff0070dd[Pergamino de ejemplo]|r", icon = "Interface\\Icons\\INV_Misc_Note_05", finished = true,
      winner = { name = "Brisa", roll = 87 }, rolls = {
        { name = "Brisa", class = "MAGE", state = STATE.Greed, roll = 87, isWinner = true },
        { name = me, class = myClass, isSelf = true, state = STATE.Greed, roll = 42 },
        { name = "Aldric", class = "WARRIOR", state = STATE.Pass },
        { name = "Corvo", class = "HUNTER", state = STATE.Pass },
        { name = "Dalia", class = "PRIEST", state = STATE.Pass },
      },
    },
  }
end
