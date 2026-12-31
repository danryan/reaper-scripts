-- @description Sends: panel with the send tracks, and a script that moves them into a folder
-- @author danryan
-- @version 1.2
-- @changelog New tracks get silent sends to all tracks in the Sends folder
-- @provides [main] sends_convert_project.lua
-- @about
--   # Sends
--
--   - `sends_panel.lua`: a dockable panel with the tracks inside the folder named "Sends".
--   - `sends_convert_project.lua`: moves the send tracks of the open project into that folder.
--
--   Needs only Reaper.

-- The panel finds the folder by name in whichever project is in front.
-- Right-click it to dock or undock it. Drag its tab to move it to another docker.

local FOLDER = "Sends"    -- name of the folder that holds the send tracks
local SHOW_FOLDER = true  -- also show a strip for the folder itself

local r = reaper
local KEY = "send_panel"
local CAP = 26 -- height of the fader cap
local MIN_DB, STRIP_MIN, STRIP_MAX = -60, 62, 110

local function theme(name, fallback)
  local c = r.GetThemeColor(name, 0)
  if not c or c < 0 then return fallback end
  local red, green, blue = r.ColorFromNative(c)
  return { red / 255, green / 255, blue / 255 }
end

local function track_name(t) return select(2, r.GetTrackName(t)) end
local function db_of(vol) return vol > 0 and 20 * math.log(vol, 10) or -150 end
local function vol_of(db) return db <= -149 and 0 or 10 ^ (db / 20) end
local function db_text(db) return db <= -100 and "-inf" or ("%.1f"):format(db) end

-- The folder and its direct and nested children, in track order
local function find_tracks(with_folder)
  local list, depth = {}, nil
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    local change = r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH")
    if depth then
      list[#list + 1] = t
      depth = depth + change
      if depth <= 0 then break end
    elseif change == 1 and track_name(t) == FOLDER then
      depth = 1
      if SHOW_FOLDER or with_folder then list[1] = t end
    end
  end
  return list, depth ~= nil
end

-- Index of the send from a track to a bus, as the UI functions count it
local function send_index(from, to)
  if not from or from == to then return end
  for i = 0, r.GetTrackNumSends(from, 0) - 1 do
    if r.GetTrackSendInfo_Value(from, 0, i, "P_DESTTRACK") == to then
      return i + r.GetTrackNumSends(from, 1)
    end
  end
end

-- Moves the hidden folder back to the end when a track lands after it, for example after a
-- double-click below the tracks. Leaves a visible folder where it is.
local function is_last(group)
  return r.GetMediaTrackInfo_Value(group[#group], "IP_TRACKNUMBER") == r.CountTracks(0)
end
local function must_move(group)
  return r.GetMediaTrackInfo_Value(group[1], "B_SHOWINTCP") == 0
    and not (is_last(group) and not r.GetParentTrack(group[1]))
end
local function move_last(group)
  local folder = group[1]
  local function depth(t) return r.GetMediaTrackInfo_Value(t, "I_FOLDERDEPTH") end
  local function set_depth(t, value) r.SetMediaTrackInfo_Value(t, "I_FOLDERDEPTH", value) end
  local first = r.GetMediaTrackInfo_Value(folder, "IP_TRACKNUMBER") - 1 -- index
  r.PreventUIRefresh(1)
  -- Close the folder exactly after its last track
  local inside = 0
  for i = 1, #group - 1 do inside = inside + depth(group[i]) end
  local extra = depth(group[#group]) + inside -- levels of outer folders that it also closed
  set_depth(group[#group], -inside)
  if first > 0 and extra ~= 0 then
    local before = r.GetTrack(0, first - 1)
    set_depth(before, depth(before) + extra)
  end
  if not is_last(group) then
    local selected = {}
    for i = 0, r.CountSelectedTracks(0) - 1 do selected[i + 1] = r.GetSelectedTrack(0, i) end
    r.SetOnlyTrackSelected(folder)
    for _, t in ipairs(group) do r.SetTrackSelected(t, true) end
    r.ReorderSelectedTracks(r.CountTracks(0), 0)
    for _, t in ipairs(group) do r.SetTrackSelected(t, false) end
    for _, t in ipairs(selected) do r.SetTrackSelected(t, true) end
  end
  -- Close folders that are still open before it
  local index, open = r.GetMediaTrackInfo_Value(folder, "IP_TRACKNUMBER") - 1, 0
  for i = 0, index - 1 do open = open + depth(r.GetTrack(0, i)) end
  if open > 0 then
    local before = r.GetTrack(0, index - 1)
    set_depth(before, depth(before) - open)
  end
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
end

-- Tracks that appeared since the last call while the project stayed open. Tracks of a project
-- that was just opened are not new, and neither is a track that undo or redo brings back.
local seen = {}
local function new_tracks()
  local project, file = r.EnumProjects(-1, "")
  local changes = r.GetProjectStateChangeCount(0)
  local same = project == seen.project and file == seen.file and changes >= seen.changes
  seen = { project = project, file = file, changes = changes, known = same and seen.known or {} }
  local list = {}
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    local id = r.GetTrackGUID(t)
    if same and not seen.known[id] then list[#list + 1] = t end
    seen.known[id] = true
  end
  return list
end

-- Adds the missing sends to all send tracks, silent. Skips the folder and the send tracks.
local function add_sends(tracks)
  local group, is_bus = find_tracks(true), {}
  for _, t in ipairs(group) do is_bus[t] = true end
  for _, t in ipairs(tracks) do
    for i = 2, is_bus[t] and 0 or #group do
      if not send_index(t, group[i]) then
        r.SetTrackSendInfo_Value(t, 0, r.CreateTrackSend(t, group[i]), "D_VOL", 0)
      end
    end
  end
end

local function add_to_selected()
  local list = {}
  for i = 0, r.CountSelectedTracks(0) - 1 do list[i + 1] = r.GetSelectedTrack(0, i) end
  r.Undo_BeginBlock()
  add_sends(list)
  r.Undo_EndBlock("Add missing sends to selected tracks", -1)
end

local function track_order()
  local ids = {}
  for i = 0, r.CountTracks(0) - 1 do ids[i + 1] = r.GetTrackGUID(r.GetTrack(0, i)) end
  return table.concat(ids)
end

-- Call this after every change of the project. Undo and redo stop between the new track and
-- the changes made here. Go one step further in the same direction there, so that one undo
-- takes back both. Repeating the changes would make undo impossible.
local STEP = "Set up new tracks" -- name of the undo step
local before_step = {} -- track order after a step -> track order before it
local last_order
local function update()
  if r.GetPlayState() & 4 == 4 then return end -- recording
  local new = new_tracks()
  if r.Undo_CanRedo2(0) == STEP then
    local undone = last_order and before_step[last_order] == track_order()
    if undone then r.Undo_DoUndo2(0) else r.Undo_DoRedo2(0) end
  else
    local group = find_tracks(true)
    if #group > 1 and (#new > 0 or must_move(group)) then
      local before = track_order()
      r.Undo_BeginBlock()
      add_sends(new)
      if must_move(group) then move_last(group) end
      r.Undo_EndBlock(STEP, -1)
      before_step[track_order()] = before
    end
  end
  last_order = track_order()
end

----------------------------------------------------------------- drawing

local S = 1 -- 2 on a retina screen
local function color(c, a) gfx.set(c[1], c[2], c[3], a or 1) end
local function box(x, y, w, h, c, a) color(c, a) gfx.rect(x, y, w, h, 1) end
local function font(size, bold) gfx.setfont(1, "Arial", math.floor(size * S), bold and 98 or 0) end
local function text(s, x, y, w, h, c, align)
  color(c)
  gfx.x, gfx.y = x, y
  gfx.drawstr(s, (align or 1) | 4 | 256, x + w, y + h)
end

local WHITE, DIM, DARK = { .88, .88, .88 }, { .55, .55, .55 }, { .11, .11, .11 }
local RED, YELLOW, GREEN = { .80, .25, .25 }, { .85, .75, .20 }, { .20, .70, .50 }

----------------------------------------------------------------- mouse

local mouse = { was = 0, right = 0 }
local drag, last_click
local function over(x, y, w, h)
  return gfx.mouse_x >= x and gfx.mouse_x < x + w and gfx.mouse_y >= y and gfx.mouse_y < y + h
end
local function clicked(x, y, w, h) return mouse.down and over(x, y, w, h) end
local function double(id)
  local now = r.time_precise()
  local yes = last_click and last_click.id == id and now - last_click.time < 0.35
  last_click = not yes and { id = id, time = now } or nil
  return yes
end

-- A vertical or horizontal control. set(db, done) receives the new level.
local function control(id, x, y, w, h, db, vertical, set, reset_db)
  local function pos(v) return r.DB2SLIDER(math.max(v, -150)) / 1000 end
  if clicked(x, y, w, h) then
    if double(id) then set(reset_db, true) else drag = { id = id, at = pos(db), set = set, db = db } end
  end
  if drag and drag.id == id then
    local moved = vertical and mouse.y - gfx.mouse_y or gfx.mouse_x - mouse.x
    if moved ~= 0 then
      local fine = gfx.mouse_cap & 12 ~= 0 and 0.1 or 1 -- Ctrl/Cmd or Shift
      drag.at = math.max(0, math.min(1, drag.at + fine * moved / (vertical and h - CAP * S or w)))
      drag.db = r.SLIDER2DB(drag.at * 1000)
      set(drag.db, false)
    end
  end
  if mouse.wheel ~= 0 and over(x, y, w, h) then
    set(math.min(12, math.max(db, MIN_DB) + (mouse.wheel > 0 and 1 or -1)), true)
  end
  return pos(db)
end

----------------------------------------------------------------- strips

local peaks = {}
local function meter(t, x, y, w, h)
  local id = r.GetTrackGUID(t)
  local held = peaks[id] or { -150, -150 }
  peaks[id] = held
  for ch = 0, 1 do
    held[ch + 1] = math.max(db_of(r.Track_GetPeakInfo(t, ch)), held[ch + 1] - 1.2)
    local part = math.max(0, math.min(1, (held[ch + 1] - MIN_DB) / (6 - MIN_DB)))
    local mx, mw = x + ch * (w / 2 + 0.5 * S), w / 2 - 0.5 * S
    box(mx, y, mw, h, DARK)
    box(mx, y + h * (1 - part), mw, h * part, held[ch + 1] > 0 and RED or GREEN)
  end
end

local function button(label, x, y, w, h, on, on_color)
  box(x, y, w, h, on and on_color or { .28, .28, .28 })
  text(label, x, y, w, h, on and DARK or WHITE)
  return clicked(x, y, w, h)
end

local function strip(t, x, w, height, from)
  local pad, id = 5 * S, r.GetTrackGUID(t)
  local ix, iw = x + pad, w - 2 * pad
  local native = r.GetTrackColor(t)
  local tint = { .35, .35, .35 }
  if native ~= 0 then
    local a, b, c = r.ColorFromNative(native)
    tint = { a / 255, b / 255, c / 255 }
  end
  box(x, 0, w - S, height, { .17, .17, .17 })
  box(x, 0, w - S, 22 * S, tint, .8)
  font(12, true)
  text(track_name(t), x + 2 * S, 0, w - 4 * S, 22 * S, WHITE)
  if clicked(x, 0, w, 22 * S) then r.SetOnlyTrackSelected(t) end

  -- Send from the selected track
  local y = 26 * S
  font(10)
  local index = send_index(from, t)
  if index then
    local _, vol = r.GetTrackSendUIVolPan(from, index)
    local db = db_of(vol)
    local p = control("send" .. id, ix, y, iw, 16 * S, db, false, function(v, done)
      r.SetTrackSendUIVol(from, index, vol_of(v), done and -1 or 0)
    end, 0)
    box(ix, y, iw, 16 * S, DARK)
    box(ix, y, iw * p, 16 * S, { .55, .47, .10 })
    text(db_text(db), ix, y, iw, 16 * S, WHITE)
  else
    text("-", ix, y, iw, 16 * S, DIM)
  end

  -- Mute, solo, effects
  y = 48 * S
  local bw = (iw - 4 * S) / 3
  font(11, true)
  local muted = r.GetMediaTrackInfo_Value(t, "B_MUTE") == 1
  local solo = r.GetMediaTrackInfo_Value(t, "I_SOLO") > 0
  if button("M", ix, y, bw, 18 * S, muted, RED) then
    r.SetTrackUIMute(t, muted and 0 or 1, 2)
    r.Undo_OnStateChangeEx2(0, "Change track mute", 1, -1)
  end
  if button("S", ix + bw + 2 * S, y, bw, 18 * S, solo, YELLOW) then
    r.SetTrackUISolo(t, solo and 0 or 1, 2)
    r.Undo_OnStateChangeEx2(0, "Change track solo", 1, -1)
  end
  if button("FX", ix + 2 * (bw + 2 * S), y, bw, 18 * S, r.TrackFX_GetCount(t) > 0, GREEN) then
    if r.TrackFX_GetCount(t) > 0 then
      local open = r.TrackFX_GetOpen(t, 0)
      r.TrackFX_Show(t, 0, open and 2 or 3)
    else
      r.TrackFX_Show(t, 0, 1)
    end
  end

  -- Fader and meter
  y = 72 * S
  local h = height - y - 24 * S
  if h > 40 * S then
    local _, vol = r.GetTrackUIVolPan(t)
    local db = db_of(vol)
    local cap = CAP * S
    local fw = iw - 16 * S
    local p = control("vol" .. id, ix, y, fw, h, db, true, function(v, done)
      r.SetTrackUIVolume(t, vol_of(v), false, done, 2)
    end, 0)
    box(ix + fw / 2 - S, y + cap / 2, 2 * S, h - cap, DARK)
    font(9)
    for _, mark in ipairs({ 6, 0, -6, -12, -24, -48 }) do
      local my = y + cap / 2 + (h - cap) * (1 - r.DB2SLIDER(mark) / 1000)
      box(ix, my, fw, S, DIM, mark == 0 and .8 or .25)
    end
    local cy = y + (h - cap) * (1 - p)
    local cw = math.min(fw, 26 * S)
    box(ix + (fw - cw) / 2, cy, cw, cap, { .78, .78, .78 })
    box(ix + (fw - cw) / 2, cy + cap / 2 - S, cw, 2 * S, DARK)
    meter(t, ix + iw - 12 * S, y, 12 * S, h)
    font(11)
    text(db_text(db), x, height - 21 * S, w, 18 * S, WHITE)
  end
end

----------------------------------------------------------------- main loop

local function save_place()
  local dock, x, y, w, h = gfx.dock(-1, 0, 0, 0, 0)
  r.SetExtState(KEY, "place", ("%d %d %d %d %d"):format(dock, x, y, w, h), true)
end

-- First start: a docker on the right side, if there is one. Later: where you left it.
local function right_docker()
  for i = 0, 15 do
    if r.DockGetPosition(i) == 3 then return i * 256 + 1 end
  end
  return 1
end

-- An entry in Scripts/__startup.lua, which Reaper runs when it starts. Other entries stay.
local BEGIN, END = "-- reaper-scripts sends panel: begin\n", "-- reaper-scripts sends panel: end\n"
local STARTUP = r.GetResourcePath() .. "/Scripts/__startup.lua"

local function read_file(path)
  local file = io.open(path, "r")
  local content = file and file:read("a") or ""
  if file then file:close() end
  return content
end

local function has_startup(path) return read_file(path):find(BEGIN, 1, true) ~= nil end

local function set_startup(path, command, on)
  local content = read_file(path)
  local a = content:find(BEGIN, 1, true)
  local _, b = content:find(END, 1, true)
  if a and b then content = content:sub(1, a - 1) .. content:sub(b + 1) end
  if on then
    if content ~= "" and content:sub(-1) ~= "\n" then content = content .. "\n" end
    content = content .. BEGIN .. ([[
if reaper.NamedCommandLookup("%s") ~= 0 then
  reaper.Main_OnCommand(reaper.NamedCommandLookup("%s"), 0)
end
]]):format(command, command) .. END
  end
  local file = io.open(path, "w")
  if not file then return r.ShowMessageBox("Could not write " .. path, "Sends", 0) end
  file:write(content)
  file:close()
end

if SENDS_TEST then
  return { set_startup = set_startup, has_startup = has_startup, find_tracks = find_tracks, update = update,
    add_to_selected = add_to_selected }
end

local _, _, _, command_id = r.get_action_context()
local command = "_" .. (r.ReverseNamedCommandLookup(command_id) or "")

local saved_dock, seen_project, seen_changes
local last_docker -- docker to return to after undocking
local function menu()
  local docked = gfx.dock(-1)
  if docked & 1 == 1 then last_docker = docked end
  gfx.x, gfx.y = gfx.mouse_x, gfx.mouse_y
  local choice = gfx.showmenu((docked & 1 == 1 and "!" or "") .. "Dock Sends in Docker|"
    .. (has_startup(STARTUP) and "!" or "") .. "Open when Reaper starts||"
    .. "Add missing sends to selected tracks||Close")
  if choice == 1 then
    gfx.dock(docked & 1 == 1 and 0 or last_docker or right_docker())
    save_place()
  elseif choice == 2 then
    set_startup(STARTUP, command, not has_startup(STARTUP))
  elseif choice == 3 then
    add_to_selected()
  end
  return choice == 4
end

local function loop()
  local char = gfx.getchar()
  if char < 0 then return end
  if char == 32 then r.Main_OnCommand(40044, 0) end -- space still plays and stops
  if gfx.ext_retina > 1 then S = gfx.ext_retina end
  local right = gfx.mouse_cap & 2
  local open_menu = right == 2 and mouse.right == 0
  mouse.right = right
  if open_menu and not drag and menu() then return end
  local dock = gfx.dock(-1)
  if dock ~= saved_dock then save_place() saved_dock = dock end -- its tab was dragged
  local down = gfx.mouse_cap & 1
  mouse.down = down == 1 and mouse.was == 0
  mouse.wheel, gfx.mouse_wheel = gfx.mouse_wheel, 0
  if mouse.down then mouse.x, mouse.y = gfx.mouse_x, gfx.mouse_y end
  if down == 0 and drag then
    local finished = drag
    drag = nil
    finished.set(finished.db, true) -- one undo step for the whole move
  end

  box(0, 0, gfx.w, gfx.h, theme("col_mixerbg", { .2, .2, .2 }))
  local project, changes = r.EnumProjects(-1), r.GetProjectStateChangeCount(0)
  if project ~= seen_project or changes ~= seen_changes then
    seen_project, seen_changes = project, changes
    update()
  end
  local tracks, found = find_tracks()
  if #tracks > 0 then
    local from = r.GetSelectedTrack(0, 0)
    local w = math.max(STRIP_MIN * S, math.min(STRIP_MAX * S, gfx.w / #tracks))
    for i, t in ipairs(tracks) do strip(t, (i - 1) * w, w, gfx.h, from) end
  else
    font(13)
    text(found and "The folder is empty" or ('No folder named "%s"'):format(FOLDER), 0, 0, gfx.w, gfx.h, DIM)
  end

  if drag then mouse.x, mouse.y = gfx.mouse_x, gfx.mouse_y end
  mouse.was = down
  gfx.update()
  r.defer(loop)
end

r.set_action_options(1 | 4) -- running it again closes the panel; button lit
r.atexit(function()
  save_place()
  r.set_action_options(8)
end)

gfx.ext_retina = 1
local place = {}
for n in r.GetExtState(KEY, "place"):gmatch("%-?%d+") do place[#place + 1] = tonumber(n) end
gfx.init("Sends", place[4] or 420, place[5] or 380, place[1] or right_docker(), place[2] or 200, place[3] or 200)
loop()
