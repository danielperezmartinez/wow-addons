-- Who could give each buff right now: class, level and connection of the group members,
-- and the spells the player knows. Nothing here reads auras.

local _, ns = ...

-- "Any blessing": a paladin keeps one blessing on each player, so this entry asks for as many
-- blessings as paladins there are. It is not a spell, so it lives here and not in Data.lua.
ns.ANY_BLESSING = {
  key = "anyblessing", class = "PALADIN", level = 4, icon = 19740, blessings = true,
  label = "Bendición (una por paladín)", ids = {},
}
for _, entry in ipairs(ns.Data.group) do
  if entry.blessing then
    for _, id in ipairs(entry.ids) do table.insert(ns.ANY_BLESSING.ids, id) end
  end
end

local Roster = {}
ns.Roster = Roster

local members = {} -- { class =, level =, party = same subgroup }, the player not included

local function secret(value)
  return issecretvalue ~= nil and issecretvalue(value)
end

local function readMember(unit, party, list)
  local exists = UnitExists(unit)
  if secret(exists) then return false end
  if not exists then return true end
  local isPlayer, connected = UnitIsUnit(unit, "player"), UnitIsConnected(unit)
  local _, class = UnitClass(unit)
  local level = UnitLevel(unit)
  if secret(isPlayer) or secret(connected) or secret(class) or secret(level) then return false end
  if class and connected and not isPlayer then
    list[#list + 1] = { class = class, level = level or 0, party = party }
  end
  return true
end

-- Reads the group again. If the game hides who somebody is, the last known group is kept.
function Roster.Update()
  local list = {}
  -- Inside a raid the party units are the player's own subgroup.
  for i = 1, 4 do
    if not readMember("party" .. i, true, list) then return end
  end
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do
      -- The own subgroup is in the raid list too; entries that reach the whole raid only
      -- count these, entries for the party only count the ones above.
      if not readMember("raid" .. i, false, list) then return end
    end
  end
  members = list
end

function Roster.Size() return #members end

local function knows(id)
  local book = C_SpellBook
  if book and book.IsSpellKnownOrInSpellBook then return book.IsSpellKnownOrInSpellBook(id) end
  if book and book.IsSpellKnown then return book.IsSpellKnown(id) end
  return IsPlayerSpell ~= nil and IsPlayerSpell(id)
end

local function playerCan(entry)
  local _, class = UnitClass("player")
  if class ~= entry.class then return false end
  if entry.spell then return knows(entry.spell) end
  if entry.aura then return UnitLevel("player") >= entry.level end
  for _, id in ipairs(entry.ids) do
    if knows(id) then return true end
  end
  return false
end

-- How many people could give this buff to the player. Own buffs only count the player. For a
-- buff the player added by hand nobody knows, so it counts as obtainable.
function Roster.Casters(entry, ownOnly)
  if entry.category == "custom" then return 1 end
  local count = playerCan(entry) and 1 or 0
  if ownOnly then return count end
  local wantParty = entry.party or not IsInRaid()
  for _, member in ipairs(members) do
    if member.party == (wantParty and true or false) and member.class == entry.class
      and (member.level <= 0 or member.level >= entry.level) then
      count = count + 1
    end
  end
  return count
end
