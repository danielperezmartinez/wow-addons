-- The player's own strip: the buffs they choose to keep in sight, in the order they chose them.
-- Besides the ones in Data.lua, any buff the player is wearing can be added; that reads the
-- player's auras once, on a click, and only while the game does not keep them secret.
--
-- Saved per character: charDB.strip = keys in order; charDB.custom = { { ids = {...} }, ... }.

local _, ns = ...
local Data = ns.Data

local Strip = {}
ns.Strip = Strip

local byKey, byId = {}, {}

local function index(entry)
  byKey[entry.key] = entry
  for _, id in ipairs(entry.ids) do byId[id] = entry end
end

for _, category in ipairs({ "heals", "group", "own", "track" }) do
  for _, entry in ipairs(Data[category]) do
    entry.category = category
    index(entry)
  end
end

local custom = {} -- entries of the buffs added by the player

local function customEntry(saved)
  local entry = { key = "id" .. saved.ids[1], icon = saved.ids[1], ids = saved.ids, category = "custom" }
  custom[#custom + 1] = entry
  index(entry)
end

local function position(key)
  for i, other in ipairs(ns.charDB.strip) do
    if other == key then return i end
  end
end

-- Once, with the saved options loaded. Forgets what no longer exists after an update.
function Strip.Load()
  local db = ns.charDB
  db.strip, db.custom = db.strip or {}, db.custom or {}
  for i = #db.custom, 1, -1 do
    local ids = db.custom[i].ids
    for j = #ids, 1, -1 do
      if byId[ids[j]] then table.remove(ids, j) end -- the addon knows it now
    end
    if #ids == 0 then table.remove(db.custom, i) end
  end
  for _, saved in ipairs(db.custom) do customEntry(saved) end
  for i = #db.strip, 1, -1 do
    if not byKey[db.strip[i]] then table.remove(db.strip, i) end
  end
end

function Strip.Has(entry) return position(entry.key) ~= nil end

function Strip.Set(entry, on)
  local at = position(entry.key)
  if on and not at then
    table.insert(ns.charDB.strip, entry.key)
  elseif at and not on then
    table.remove(ns.charDB.strip, at)
  end
end

function Strip.Entries()
  local list = {}
  for i, key in ipairs(ns.charDB.strip) do list[i] = byKey[key] end
  return list
end

function Strip.Custom() return custom end

function Strip.Forget(entry)
  Strip.Set(entry, false)
  ns.charDB.missing[entry.key], ns.charDB.always[entry.key] = nil, nil
  byKey[entry.key] = nil
  for _, id in ipairs(entry.ids) do byId[id] = nil end
  for i, other in ipairs(custom) do
    if other == entry then
      table.remove(custom, i)
      table.remove(ns.charDB.custom, i) -- same order in both lists
      return
    end
  end
end

-- Buffs on the player that are not in the strip yet, as { id =, name =, icon = }, or nil while
-- the game keeps them secret.
function Strip.Worn()
  if ns.Box.Locked() then return nil end
  local list, seen = {}, {}
  for i = 1, 80 do
    local aura = C_UnitAuras.GetBuffDataByIndex("player", i)
    if issecretvalue and issecretvalue(aura) then return nil end
    if not aura then break end
    local id, name = aura.spellId, aura.name
    if issecretvalue and (issecretvalue(id) or issecretvalue(name)) then return nil end
    local entry = byId[id]
    if id and name and not seen[name] and not (entry and Strip.Has(entry)) then
      seen[name] = true
      list[#list + 1] = { id = id, name = name, icon = aura.icon }
    end
  end
  return list
end

-- Adds a buff by its spell. A new rank of one already added joins it.
function Strip.Add(id)
  if not byId[id] then
    local name = C_Spell.GetSpellName(id)
    for _, entry in ipairs(custom) do
      if name and C_Spell.GetSpellName(entry.icon) == name then
        table.insert(entry.ids, id) -- the saved table itself
        byId[id] = entry
        break
      end
    end
  end
  if not byId[id] then
    local saved = { ids = { id } }
    table.insert(ns.charDB.custom, saved)
    customEntry(saved)
  end
  Strip.Set(byId[id], true)
end
