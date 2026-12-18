-- Rex + Omarchy: repaint existing and newly created terminal blocks with the
-- palette cached by ~/.local/bin/rex-omarchy-theme.
--
-- Run (e.g. from a user systemd unit):
--   rex do ~/.config/rex/omarchy-theme-watch.lua --all

local home = os.getenv("HOME")
local helper = home .. "/.local/bin/rex-omarchy-theme"
local cache = (os.getenv("XDG_CACHE_HOME") or (home .. "/.cache")) .. "/rex/omarchy-theme.json"

local function read_theme()
  local f = io.open(cache, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  if not text or text == "" then return nil end
  local theme, err = rex.json.decode(text)
  if not theme then
    rex.log("warn", "omarchy-theme: " .. tostring(err))
    return nil
  end
  return theme
end

local function paint(session_id, block_id)
  local theme = read_theme()
  if not theme then return end
  local _, err = rex.call("block.method", {
    session_id = session_id,
    block_id = block_id,
    method = "set_theme",
    args = theme,
  })
  if err and not tostring(err):find("method_not_found", 1, true) then
    -- Blocks other than terminals have no set_theme; ignore just those.
    rex.log("warn", "omarchy-theme: " .. tostring(err))
  end
end

local function repaint_all()
  rex.exec { helper }
end

-- Apply to everything that exists now.
repaint_all()

-- Terminals opened later in an existing session.
rex.on("block_created", function(_, ev)
  paint(ev.session_id, ev.block_id)
end)

-- A new session's first block does not emit block_created, so resweep.
rex.on("session_created", function()
  rex.after(1, function() repaint_all() end)
end)
