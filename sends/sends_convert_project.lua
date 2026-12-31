-- @description Sends: move the send tracks into a Sends folder at the end
-- @noindex
-- Puts the tracks named in BUSES into a hidden folder at the end of the open project, so
-- that media tracks start at 1. Sends, effects and automation move with the tracks.
-- Run it in a project made from your template to get a new template.

local BUSES = { "Compression", "Reverb", "Delay", "Chorus" }
local FOLDER = "Sends"

local r = reaper

local function name_of(track)
  return select(2, r.GetSetMediaTrackInfo_String(track, "P_NAME", "", false))
end
local function get(track, key) return r.GetMediaTrackInfo_Value(track, key) end
local function set(track, key, value) r.SetMediaTrackInfo_Value(track, key, value) end
local function number(track) return get(track, "IP_TRACKNUMBER") end

-- The send tracks in track order, or nil and the reason why this project cannot be converted
local function find_buses()
  local wanted, found, list = {}, {}, {}
  for _, name in ipairs(BUSES) do wanted[name] = true end
  for i = 0, r.CountTracks(0) - 1 do
    local track = r.GetTrack(0, i)
    local name = name_of(track)
    if name == FOLDER and get(track, "I_FOLDERDEPTH") == 1 then
      return nil, ('This project already has a folder named "%s".'):format(FOLDER)
    elseif wanted[name] then
      if found[name] then return nil, ('Two tracks are named "%s".'):format(name) end
      if r.GetParentTrack(track) or get(track, "I_FOLDERDEPTH") ~= 0 then
        return nil, ('"%s" is part of a folder.'):format(name)
      end
      found[name] = true
      list[#list + 1] = track
    end
  end
  for _, name in ipairs(BUSES) do
    if not found[name] then return nil, ('There is no track named "%s".'):format(name) end
  end
  return list
end

-- The track after the last send track, if it is only a divider made of dashes
local function find_divider(buses)
  local track = r.GetTrack(0, number(buses[#buses])) -- track numbers start at 1, indexes at 0
  if track and name_of(track):match("^%-%-+$") and get(track, "I_FOLDERDEPTH") == 0
    and r.CountTrackMediaItems(track) + r.TrackFX_GetCount(track) + r.CountTrackEnvelopes(track)
      + r.GetTrackNumSends(track, 0) + r.GetTrackNumSends(track, 1) + r.GetTrackNumSends(track, -1) == 0 then
    return track
  end
end

-- Saves a copy next to the project. Returns its path, "" for an untitled project, nil on failure.
local function backup()
  local _, path = r.EnumProjects(-1, "")
  if path == "" then return "" end
  local base, copy, n = path:gsub("%.[Rr][Pp][Pp]$", "") .. "_before_sends_folder", nil, 1
  repeat
    copy = base .. (n > 1 and "_" .. n or "") .. ".rpp"
    n = n + 1
  until not r.file_exists(copy)
  r.Main_SaveProjectEx(0, copy, 0)
  return r.file_exists(copy) and copy or nil
end

local function selected_tracks()
  local list = {}
  for i = 0, r.CountSelectedTracks(0) - 1 do list[#list + 1] = r.GetSelectedTrack(0, i) end
  return list
end

local function add_first_track(buses)
  r.InsertTrackAtIndex(0, true)
  local track = r.GetTrack(0, 0)
  for _, key in ipairs({ "P_TCP_LAYOUT", "P_MCP_LAYOUT" }) do -- keep the strip size of the template
    local _, layout = r.GetSetMediaTrackInfo_String(buses[1], key, "", false)
    r.GetSetMediaTrackInfo_String(track, key, layout, true)
  end
  for _, bus in ipairs(buses) do
    r.SetTrackSendInfo_Value(track, 0, r.CreateTrackSend(track, bus), "D_VOL", 0)
  end
  return track
end

local function rebuild(buses)
  local divider, selected = find_divider(buses), selected_tracks()
  if divider then r.DeleteTrack(divider) end

  -- Close folders that are still open at the end. The Sends folder would land inside them.
  local open = 0
  for i = 0, r.CountTracks(0) - 1 do open = open + get(r.GetTrack(0, i), "I_FOLDERDEPTH") end
  if open > 0 then
    local last = r.GetTrack(0, r.CountTracks(0) - 1)
    set(last, "I_FOLDERDEPTH", get(last, "I_FOLDERDEPTH") - open)
  end

  local count = r.CountTracks(0)
  r.InsertTrackAtIndex(count, false)
  local folder = r.GetTrack(0, count)
  r.GetSetMediaTrackInfo_String(folder, "P_NAME", FOLDER, true)
  -- The sound of the send tracks must pass unchanged, whatever the defaults for new tracks are
  for key, value in pairs({ D_VOL = 1, D_PAN = 0, D_WIDTH = 1, D_PANLAW = 1, B_MUTE = 0, B_PHASE = 0, B_MAINSEND = 1 }) do
    set(folder, key, value)
  end
  for _, bus in ipairs(buses) do
    set(folder, "I_NCHAN", math.max(get(folder, "I_NCHAN"), get(bus, "I_NCHAN")))
    if get(bus, "B_SOLO_DEFEAT") == 1 then set(folder, "B_SOLO_DEFEAT", 1) end
  end

  r.SetOnlyTrackSelected(buses[1])
  for _, bus in ipairs(buses) do r.SetTrackSelected(bus, true) end
  r.ReorderSelectedTracks(r.CountTracks(0), 0)
  set(folder, "I_FOLDERDEPTH", 1)
  for i, bus in ipairs(buses) do set(bus, "I_FOLDERDEPTH", i == #buses and -1 or 0) end
  for _, track in ipairs({ folder, table.unpack(buses) }) do
    set(track, "B_SHOWINTCP", 0)
    set(track, "B_SHOWINMIXER", 0)
    set(track, "I_SPACER", 0)
  end

  r.Main_OnCommand(40297, 0) -- Track: Unselect (clear selection of) all tracks
  if number(folder) == 1 then
    r.SetOnlyTrackSelected(add_first_track(buses))
  else
    for _, track in ipairs(selected) do
      if r.ValidatePtr2(0, track, "MediaTrack*") then r.SetTrackSelected(track, true) end
    end
  end
end

-- Returns true or false, and a message for the user
local function convert()
  if r.GetPlayState() & 4 == 4 then return false, "Stop recording first." end
  local buses, problem = find_buses()
  if not buses then return false, problem .. "\n\nNothing was changed." end
  local copy = backup()
  if not copy then return false, "The backup copy could not be saved.\n\nNothing was changed." end
  r.Undo_BeginBlock()
  r.PreventUIRefresh(1)
  local ok, err = pcall(rebuild, buses)
  r.PreventUIRefresh(-1)
  r.TrackList_AdjustWindows(false)
  r.Undo_EndBlock("Move the send tracks into a folder", -1)
  if not ok then return false, "Undo this step, it did not finish:\n" .. err end
  if copy == "" then return true, "The send tracks are now at the end." end
  return true, "The send tracks are now at the end. Save the project to keep this.\n\nBackup:\n" .. copy
end

if SENDS_TEST then return convert end
r.ShowMessageBox(select(2, convert()), "Sends folder", 0)
