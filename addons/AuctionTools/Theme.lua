-- AuctionTools theme: the look of the installer (tools/addon-updater/ui/theme.slint) and
-- of LootRollAnchor, in one place. Other files read colours, fonts and textures only from
-- here. Each addon carries its own copy, so that none depends on another.
--
-- Backgrounds and borders are plain textures, not BackdropTemplate, because these frames
-- are anchored to the game's own window (see docs/notas-api-midnight.md).
-- Fonts are OFL (licences next to them in media/); the panel texture is the installer's
-- own (generated, not taken from the game).

local _, ns = ...

local MEDIA = "Interface\\AddOns\\AuctionTools\\media\\"

local function hex(rgb, alpha)
  return {
    tonumber(rgb:sub(1, 2), 16) / 255,
    tonumber(rgb:sub(3, 4), 16) / 255,
    tonumber(rgb:sub(5, 6), 16) / 255,
    alpha or 1,
  }
end

local T = {
  font = MEDIA .. "Marcellus-Regular.ttf",    -- titles and labels
  fontNumbers = MEDIA .. "ArchivoNarrow.ttf", -- versions, counters, status
  panelTexture = MEDIA .. "panel.tga",
  white = "Interface\\Buttons\\WHITE8X8",

  color = {
    text = hex("ffffff"),
    textMuted = hex("b9b2a6"),
    gold = hex("ffd100"),
    frameLight = hex("c9a15a"),
    frameMid = hex("6e5233"),
    header = hex("120d09", 0.85),
    divider = hex("5a4630"),
    inset = hex("0e0a07", 0.8),
    sectionBorder = hex("7a6040"),
    field = hex("0b0806"),
    fieldBorder = hex("8a7a66"),
    slot = hex("120c08"),
    rowHover = hex("ffffff", 0.08),
    barTrack = hex("0b0806"),
    barBorder = hex("9a9188"),
    buttonText = hex("ffd100"),
    buttonTextHover = hex("ffffff"),
  },

  -- { top, bottom }
  fill = {
    progress = { hex("2a62d8"), hex("0d3aa0") },
    good = { hex("2fae2f"), hex("136613") },
    warn = { hex("c8a81a"), hex("7d6608") },
    button = { hex("9a1a12"), hex("4a0605") },
    buttonHover = { hex("b8261b"), hex("5a0806") },
    tab = { hex("2c2118"), hex("1d1510") },
    tabHover = { hex("3a2a1c"), hex("241a12") },
    tabSelected = { hex("4a3622"), hex("17100b") },
    close = { hex("b0180f"), hex("6a0805") },
  },

  size = { title = 16, text = 13, small = 12, numbers = 13 },
}

-- Sets one of the theme fonts, falling back to the game font if the file cannot be used.
function T.SetFont(fontString, which, size)
  local ok = fontString:SetFont(which == "numbers" and T.fontNumbers or T.font, size, "")
  if ok == false or not fontString:GetFont() then
    fontString:SetFont(STANDARD_TEXT_FONT, size, "")
  end
end

function T.SetColor(fontString, c)
  fontString:SetTextColor(c[1], c[2], c[3], c[4])
end

function T.Gradient(texture, fill)
  local top, bottom = fill[1], fill[2]
  texture:SetGradient("VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4]),
    CreateColor(top[1], top[2], top[3], top[4]))
end

-- A solid border of the given thickness: a coloured layer with the background on top.
-- Returns the background texture.
local function bordered(frame, color, thickness)
  local border = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
  border:SetAllPoints()
  border:SetColorTexture(color[1], color[2], color[3], color[4])
  local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
  bg:SetPoint("TOPLEFT", thickness, -thickness)
  bg:SetPoint("BOTTOMRIGHT", -thickness, thickness)
  return bg
end

-- Dark textured panel with a bronze edge (the installer's panels).
function T.Panel(parent, name)
  local frame = CreateFrame("Frame", name, parent)
  local bg = bordered(frame, T.color.frameLight, 2)
  bg:SetTexture(T.panelTexture, "REPEAT", "REPEAT")
  bg:SetHorizTile(true)
  bg:SetVertTile(true)
  return frame
end

-- Bar with centred text (the installer's GameBar). bar:SetFill(name) changes its colour.
function T.Bar(parent)
  local frame = CreateFrame("Frame", nil, parent)
  local track = bordered(frame, T.color.barBorder, 1)
  track:SetColorTexture(unpack(T.color.barTrack))
  local bar = CreateFrame("StatusBar", nil, frame)
  bar:SetPoint("TOPLEFT", 2, -2)
  bar:SetPoint("BOTTOMRIGHT", -2, 2)
  bar:SetStatusBarTexture(T.white)
  bar:SetMinMaxValues(0, 1)
  local text = bar:CreateFontString(nil, "OVERLAY")
  text:SetPoint("LEFT", 4, 0)
  text:SetPoint("RIGHT", -4, 0)
  text:SetWordWrap(false)
  T.SetFont(text, "numbers", T.size.numbers)
  T.SetColor(text, T.color.text)
  function frame:Set(message, value, fill)
    text:SetText(message)
    bar:SetValue(value)
    T.Gradient(bar:GetStatusBarTexture(), T.fill[fill])
  end
  return frame
end

-- Red button with a gold border and gold text (the installer's GameButton).
function T.Button(parent, onClick)
  local button = CreateFrame("Button", nil, parent)
  local bg = bordered(button, T.color.frameLight, 1)
  bg:SetTexture(T.white)
  T.Gradient(bg, T.fill.button)
  local label = button:CreateFontString(nil, "OVERLAY")
  label:SetPoint("CENTER")
  T.SetFont(label, "text", T.size.text)
  T.SetColor(label, T.color.buttonText)
  button:SetScript("OnClick", onClick)
  button:SetScript("OnEnter", function()
    T.Gradient(bg, T.fill.buttonHover)
    T.SetColor(label, T.color.buttonTextHover)
  end)
  button:SetScript("OnLeave", function()
    T.Gradient(bg, T.fill.button)
    T.SetColor(label, T.color.buttonText)
  end)
  function button:SetLabel(text) label:SetText(text) end
  return button
end

-- A line of text in the theme font.
function T.Text(parent, size, color, which)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  T.SetFont(fs, which or "text", size)
  T.SetColor(fs, color)
  fs:SetWordWrap(false)
  return fs
end

-- A flat well with a thin border.
function T.Well(frame, color, edge)
  bordered(frame, edge, 1):SetColorTexture(color[1], color[2], color[3], color[4])
end

-- Small red close button with a gold cross (the installer's close button).
function T.CloseButton(parent, onClick)
  local button = CreateFrame("Button", nil, parent)
  button:SetSize(20, 20)
  local bg = bordered(button, T.color.frameLight, 1)
  bg:SetTexture(T.white)
  T.Gradient(bg, T.fill.close)
  local cross = T.Text(button, 14, T.color.gold, "numbers")
  cross:SetPoint("CENTER")
  cross:SetText("x")
  button:SetScript("OnClick", onClick)
  button:SetScript("OnEnter", function() T.SetColor(cross, T.color.text) end)
  button:SetScript("OnLeave", function() T.SetColor(cross, T.color.gold) end)
  return button
end

-- One of a group of buttons of which one is selected. button:SetSelected(bool).
function T.Tab(parent, text, onClick)
  local button = CreateFrame("Button", nil, parent)
  local bg = bordered(button, T.color.sectionBorder, 1)
  bg:SetTexture(T.white)
  local label = T.Text(button, T.size.text, T.color.textMuted)
  label:SetPoint("CENTER")
  label:SetText(text)
  local selected = false
  local function paint(over)
    T.Gradient(bg, selected and T.fill.tabSelected or over and T.fill.tabHover or T.fill.tab)
    T.SetColor(label, selected and T.color.gold or over and T.color.text or T.color.textMuted)
  end
  function button:SetSelected(value) selected = value; paint(false) end
  button:SetScript("OnClick", onClick)
  button:SetScript("OnEnter", function() paint(true) end)
  button:SetScript("OnLeave", function() paint(false) end)
  paint(false)
  return button
end

-- A vertical scroll area with a thin bronze bar, shown only when it is needed.
-- area.child holds the content; area:SetContentHeight(h) after laying it out.
function T.ScrollArea(parent, step)
  local area = CreateFrame("ScrollFrame", nil, parent)
  local child = CreateFrame("Frame", nil, area)
  child:SetSize(1, 1)
  area:SetScrollChild(child)
  area.child = child

  local bar = CreateFrame("Slider", nil, area)
  bar:SetOrientation("VERTICAL")
  bar:SetWidth(6)
  bar:SetPoint("TOPLEFT", area, "TOPRIGHT", 4, 0)
  bar:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", 4, 0)
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetAllPoints()
  track:SetColorTexture(unpack(T.color.field))
  local thumb = bar:CreateTexture(nil, "ARTWORK")
  thumb:SetColorTexture(unpack(T.color.frameMid))
  thumb:SetSize(6, 40)
  bar:SetThumbTexture(thumb)
  bar:SetMinMaxValues(0, 0)
  bar:SetValue(0)
  bar:SetScript("OnValueChanged", function(_, value) area:SetVerticalScroll(value) end)
  bar:Hide()

  area:EnableMouseWheel(true)
  area:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(bar:GetValue() - delta * step) end)
  function area:SetContentHeight(height)
    child:SetHeight(math.max(height, 1))
    local range = math.max(0, height - area:GetHeight())
    bar:SetMinMaxValues(0, range)
    if bar:GetValue() > range then bar:SetValue(range) end
    bar:SetShown(range > 0)
  end
  function area:ScrollToTop() bar:SetValue(0) end
  return area
end

ns.Theme = T
