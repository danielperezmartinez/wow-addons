-- Converts RosterReport's saved file (SavedVariables\RosterReport.lua, copied to results/) to JSON.
-- Usage: lua5.1 scripts/rosterreport-json.lua results/RosterReport.lua > rosterreport.json
--
-- The output mirrors RosterReportDB (see the format notes at the top of
-- addons/RosterReport/RosterReport.lua): item, currency, faction and quest IDs become
-- string keys, "professions", "objectives", "questsDone", "known" and "reagents" are always
-- arrays, and keys are sorted so that two exports can be compared line by line.
-- The addon's /roster export window shows this same JSON (same keys, order and values),
-- only without indentation, so text copied from the game parses the same. Keep both
-- encoders in step.
-- The saved file is only data: it is loaded as text (bytecode is refused) in an empty
-- environment, so it can't reach any library function.

local KNOWN_FORMAT = 5   -- v1 (no seen.mailSent), v2 (no currencies/reputations), v3 (no quests) and v4 (no recipes) files are read as well

local function fail(msg, code)
  io.stderr:write("rosterreport-json: ", msg, "\n")
  os.exit(code or 1)
end

local path = arg[1]
if not path then fail("usage: lua5.1 rosterreport-json.lua <RosterReport.lua>") end

local file, err = io.open(path, "rb")
if not file then fail(err) end
local source = file:read("*a")
file:close()
if source:byte(1) == 27 then fail("refusing a precompiled file") end

local chunk, loadErr = loadstring(source, "=" .. path)
if not chunk then fail(loadErr) end
local env = {}
setfenv(chunk, env)
local ok, runErr = pcall(chunk)
if not ok then fail(runErr) end

local db = env.RosterReportDB
if type(db) ~= "table" then fail("no RosterReportDB in " .. path) end
if type(db.v) ~= "number" or db.v < 1 or db.v > KNOWN_FORMAT then
  fail(("format v=%s, this converter knows v=%d: update the repo"):format(tostring(db.v), KNOWN_FORMAT), 2)
end

local ALWAYS_ARRAY = { professions = true, objectives = true, questsDone = true, known = true, reagents = true }

local function escape(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    local named = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
    return named[c] or ("\\u%04x"):format(c:byte())
  end) .. '"'
end

local function keyLess(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta == "number" end
  return a < b
end

-- Only the fields in ALWAYS_ARRAY (and their contents) are arrays: an item map whose
-- IDs happened to be 1..n must still come out as an object.
local encode
local function encodeTable(t, indent, asArray)
  local inner = indent .. "  "
  local parts = {}
  if asArray then
    for i = 1, #t do parts[#parts + 1] = inner .. encode(t[i], inner) end
    if #parts == 0 then return "[]" end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "]"
  end
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, keyLess)
  for _, k in ipairs(keys) do
    parts[#parts + 1] = inner .. escape(tostring(k)) .. ": " .. encode(t[k], inner, ALWAYS_ARRAY[k])
  end
  if #parts == 0 then return "{}" end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "}"
end

encode = function(v, indent, asArray)
  local kind = type(v)
  if kind == "table" then return encodeTable(v, indent, asArray) end
  if kind == "string" then return escape(v) end
  if kind == "number" then
    if v ~= v or v == math.huge or v == -math.huge then return "null" end
    if v == math.floor(v) then return ("%d"):format(v) end
    return ("%.14g"):format(v)
  end
  if kind == "boolean" then return tostring(v) end
  return "null"
end

io.write(encode(db, ""), "\n")
