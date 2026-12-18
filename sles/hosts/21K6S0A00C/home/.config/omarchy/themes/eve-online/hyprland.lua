-- EVE Online — Hyprland look
-- Photon UI: thin cyan-teal borders, angular panels, translucent windows with
-- a frosted backdrop so the galaxy wallpapers breathe through like EVE's UI.

local activeBorderColor = {
  colors = { "rgba(4c98b4ee)", "rgba(58a8c0cc)" },
  angle = 45,
}
local inactiveBorderColor = "rgba(2e343999)"
local shadowColor = "rgba(0a0d11aa)"

hl.config({
  general = {
    col = {
      active_border = activeBorderColor,
      inactive_border = inactiveBorderColor,
    },
    border_size = 2,
    gaps_in = 6,
    gaps_out = 12,
  },
  group = {
    col = {
      border_active = activeBorderColor,
      border_inactive = inactiveBorderColor,
    },
  },
  decoration = {
    active_opacity = 0.92,
    inactive_opacity = 0.88,
    rounding = 4,
    blur = {
      enabled = true,
      size = 6,
      passes = 3,
      new_optimizations = true,
      xray = false,
      noise = 0.02,
      contrast = 0.90,
      brightness = 0.45,
      vibrancy = 0.05,
      vibrancy_darkness = 0.70,
      ignore_opacity = true,
      popups = true,
    },
    shadow = {
      enabled = true,
      range = 18,
      render_power = 3,
      color = shadowColor,
      color_inactive = shadowColor,
      offset = "0 2",
    },
  },
})
