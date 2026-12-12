-- LootRollAnchor theme: the look of the installer (tools/addon-updater/ui/theme.slint),
-- in one place. Other files read colours, fonts and textures only from here.
--
-- Fonts are OFL (licences next to them in media/); the panel texture is the installer's
-- own (generated, not taken from the game).

local _, ns = ...

local MEDIA = "Interface\\AddOns\\LootRollAnchor\\media\\"

local function hex(rgb, alpha)
  return {
    tonumber(rgb:sub(1, 2), 16) / 255,
    tonumber(rgb:sub(3, 4), 16) / 255,
    tonumber(rgb:sub(5, 6), 16) / 255,
    alpha or 1,
  }
end

local T = {
  font = MEDIA .. "Marcellus-Regular.ttf",       -- titles and labels
  fontNumbers = MEDIA .. "ArchivoNarrow.ttf",    -- timers and rolls
  panelTexture = MEDIA .. "panel.tga",
  white = "Interface\\Buttons\\WHITE8X8",

  color = {
    text = hex("ffffff"),
    textMuted = hex("b9b2a6"),
    textDisabled = hex("7d766c"),
    gold = hex("ffd100"),
    good = hex("3fd23f"),
    bad = hex("ff4a3d"),
    panel = hex("1c140e"),
    inset = hex("0e0a07", 0.8),
    insetBorder = hex("4a3a2a"),
    frameLight = hex("c9a15a"),
    frameMid = hex("6e5233"),
    sectionTop = hex("2c2118"),
    sectionBottom = hex("1d1510"),
    sectionBorder = hex("7a6040"),
    barTop = hex("d8b46c"),
    barBottom = hex("8a6436"),
    rowSelf = hex("ffffff", 0.08),
    rowWinner = hex("ffd100", 0.14),
    closeTop = hex("b0180f"),
    closeBottom = hex("6a0805"),
    ghost = hex("c9a15a", 0.35),
  },

  -- Text colour of each roll choice.
  choice = {
    need = hex("3fd23f"),
    greed = hex("ffd100"),
    transmog = hex("d38bff"),
    pass = hex("7d766c"),
    pending = hex("b9b2a6"),
  },

  size = { title = 15, text = 13, small = 11, numbers = 13 },
}

-- Sets one of the theme fonts, falling back to the game font if the file cannot be used.
function T.SetFont(fontString, which, size, flags)
  local path = which == "numbers" and T.fontNumbers or T.font
  local ok = fontString:SetFont(path, size, flags or "")
  if ok == false or not fontString:GetFont() then
    fontString:SetFont(STANDARD_TEXT_FONT, size, flags or "")
  end
end

function T.SetColor(fontString, c)
  fontString:SetTextColor(c[1], c[2], c[3], c[4] or 1)
end

local function gradient(texture, top, bottom)
  texture:SetTexture(T.white)
  if texture.SetGradient and CreateColor then
    texture:SetGradient("VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4]),
      CreateColor(top[1], top[2], top[3], top[4]))
  else
    texture:SetVertexColor(top[1], top[2], top[3], top[4])
  end
end
T.Gradient = gradient

-- Dark textured panel with a bronze edge (the installer's panels).
function T.Panel(frame)
  frame:SetBackdrop({
    bgFile = T.panelTexture, tile = true, tileSize = 128,
    edgeFile = T.white, edgeSize = 2,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
  })
  frame:SetBackdropColor(1, 1, 1, 0.95)
  local e = T.color.frameLight
  frame:SetBackdropBorderColor(e[1], e[2], e[3], 1)
end

-- Inset well (lists, bars) with a thin dark border.
function T.Inset(frame)
  frame:SetBackdrop({ bgFile = T.white, edgeFile = T.white, edgeSize = 1 })
  local b, e = T.color.inset, T.color.insetBorder
  frame:SetBackdropColor(b[1], b[2], b[3], b[4])
  frame:SetBackdropBorderColor(e[1], e[2], e[3], 1)
end

-- Section header bar (like the installer's "Profesiones" headers).
function T.Section(frame)
  frame:SetBackdrop({ bgFile = T.white, edgeFile = T.white, edgeSize = 1 })
  frame:SetBackdropColor(1, 1, 1, 1)
  local e = T.color.sectionBorder
  frame:SetBackdropBorderColor(e[1], e[2], e[3], 1)
  local bg = frame.sectionBg or frame:CreateTexture(nil, "BACKGROUND", nil, 1)
  frame.sectionBg = bg
  bg:SetPoint("TOPLEFT", 1, -1)
  bg:SetPoint("BOTTOMRIGHT", -1, 1)
  gradient(bg, T.color.sectionTop, T.color.sectionBottom)
end

-- Small red close button with a gold cross (the installer's close button).
function T.CloseButton(parent, onClick)
  local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
  button:SetSize(18, 18)
  button:SetBackdrop({ edgeFile = T.white, edgeSize = 1 })
  local e = T.color.frameLight
  button:SetBackdropBorderColor(e[1], e[2], e[3], 1)
  local bg = button:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", 1, -1)
  bg:SetPoint("BOTTOMRIGHT", -1, 1)
  gradient(bg, T.color.closeTop, T.color.closeBottom)
  local cross = button:CreateFontString(nil, "OVERLAY")
  T.SetFont(cross, "numbers", 13)
  T.SetColor(cross, T.color.gold)
  cross:SetPoint("CENTER", 0, 0)
  cross:SetText("x")
  button:SetScript("OnClick", onClick)
  button:SetScript("OnEnter", function() T.SetColor(cross, T.color.text) end)
  button:SetScript("OnLeave", function() T.SetColor(cross, T.color.gold) end)
  return button
end

ns.Theme = T
