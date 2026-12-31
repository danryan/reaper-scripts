-- Started by run.sh. Builds projects, converts them and compares tracks and rendered sound.
local r = reaper
local out = io.open(WORK .. "/results", "w")
local failed = 0
local function check(name, ok, info)
  if not ok then failed = failed + 1 end
  out:write(ok and "PASS " or "FAIL ", name, ok and "" or "  got: " .. tostring(info), "\n")
  out:flush()
end

SENDS_TEST = true
local convert = dofile(REPO .. "/sends/sends_convert_project.lua")
SENDS_TEST = nil

local function name_of(t) return select(2, r.GetSetMediaTrackInfo_String(t, "P_NAME", "", false)) end
local function val(t, k) return r.GetMediaTrackInfo_Value(t, k) end
local function names()
  local list = {}
  for i = 0, r.CountTracks(0) - 1 do list[#list + 1] = name_of(r.GetTrack(0, i)) end
  return table.concat(list, ",")
end
local function find(name)
  for i = 0, r.CountTracks(0) - 1 do
    if name_of(r.GetTrack(0, i)) == name then return r.GetTrack(0, i) end
  end
end
local function state()
  local list = {}
  for i = 0, r.CountTracks(0) - 1 do list[#list + 1] = select(2, r.GetTrackStateChunk(r.GetTrack(0, i), "", false)) end
  return table.concat(list)
end

local function write_wav(path)
  local rate, n = 44100, 44100
  local data = {}
  for i = 0, n - 1 do
    data[#data + 1] = string.pack("<i2i2", math.floor(9000 * math.sin(i * .05)), math.floor(5000 * math.sin(i * .031)))
  end
  data = table.concat(data)
  local f = io.open(path, "wb")
  f:write("RIFF", string.pack("<I4", 36 + #data), "WAVEfmt ", string.pack("<I4I2I2I4I4I2I2", 16, 1, 2, rate, rate * 4, 4, 16),
    "data", string.pack("<I4", #data), data)
  f:close()
end

-- "bus" is a send track, "media" gets an item and sends, others are plain tracks
local function build(list)
  r.Main_OnCommand(40859, 0) -- new project tab
  for i, name in ipairs(list) do
    r.InsertTrackAtIndex(i - 1, false)
    r.GetSetMediaTrackInfo_String(r.GetTrack(0, i - 1), "P_NAME", name, true)
  end
  local gain = 0
  for _, name in ipairs({ "Compression", "Reverb", "Delay", "Chorus" }) do
    local bus = find(name)
    if bus then
      gain = gain + 1
      local fx = r.TrackFX_AddByName(bus, "JS:test_effect", false, -1)
      r.TrackFX_SetParam(bus, fx, 0, gain * .2)
      r.TrackFX_SetParam(bus, fx, 1, gain * 700)
      r.SetMediaTrackInfo_Value(bus, "D_PAN", gain * .1)
      for i = 0, r.CountTracks(0) - 1 do
        local track = r.GetTrack(0, i)
        if name_of(track):match("^media") then
          r.SetTrackSendInfo_Value(track, 0, r.CreateTrackSend(track, bus), "D_VOL", .3 + i * .1)
        end
      end
    end
  end
  for i = 0, r.CountTracks(0) - 1 do
    local track = r.GetTrack(0, i)
    if name_of(track):match("^media") then
      r.SetOnlyTrackSelected(track)
      r.SetEditCurPos(i * .1, false, false)
      r.InsertMedia(WORK .. "/tone.wav", 0)
    end
  end
end

local function render(name)
  os.remove(WORK .. "/" .. name .. ".wav") -- an existing file opens a dialog
  r.GetSetProjectInfo_String(0, "RENDER_FILE", WORK, true)
  r.GetSetProjectInfo_String(0, "RENDER_PATTERN", name, true)
  r.GetSetProjectInfo_String(0, "RENDER_FORMAT", "ZXZhdxgAAA==", true) -- WAV 24 bit
  r.GetSetProjectInfo(0, "RENDER_SRATE", 44100, true)
  r.GetSetProjectInfo(0, "RENDER_CHANNELS", 2, true)
  r.GetSetProjectInfo(0, "RENDER_BOUNDSFLAG", 1, true)
  r.GetSetProjectInfo(0, "RENDER_SETTINGS", 0, true)
  r.GetSetProjectInfo(0, "RENDER_DITHER", 0, true)
  r.Main_OnCommand(42230, 0) -- render with the last settings, close the dialog
  local f = io.open(WORK .. "/" .. name .. ".wav", "rb")
  if not f then return {} end
  local s = f:read("a")
  f:close()
  local at = s:find("data", 1, true) + 8
  local list = {}
  for i = at, #s - 2, 3 do list[#list + 1] = string.unpack("<i3", s, i) end
  return list
end

local function difference(a, b)
  if #a == 0 or #a ~= #b then return ("lengths %d and %d"):format(#a, #b) end
  local max, loudest = 0, 0
  for i = 1, #a do
    max = math.max(max, math.abs(a[i] - b[i]))
    loudest = math.max(loudest, math.abs(a[i]))
  end
  if loudest < 100000 then return "silent" end
  return max -- in 24-bit steps
end
local function same_sound(a, b)
  local d = difference(a, b)
  return type(d) == "number" and d <= 2, d
end

local USUAL = { "Compression", "Reverb", "Delay", "Chorus", "------", "media 1", "media 2", "media 3" }

local function run()
  write_wav(WORK .. "/tone.wav")

  -- A usual project
  build(USUAL)
  local bus = find("Reverb")
  r.SetOnlyTrackSelected(bus)
  r.Main_OnCommand(40406, 0) -- show the volume envelope
  local env = r.GetTrackEnvelopeByName(bus, "Volume")
  if env then
    r.InsertEnvelopePoint(env, .2, r.ScaleToEnvelopeMode(r.GetEnvelopeScalingMode(env), .2), 0, 0, false, true)
    r.Envelope_SortPoints(env)
  end
  local path = WORK .. "/song.rpp"
  r.Main_SaveProjectEx(0, path, 8)
  r.Undo_OnStateChangeEx2(0, "Prepare the test", -1, -1)
  local before = render("before")
  r.SetOnlyTrackSelected(find("media 2"))
  local ok, message = convert()
  check("converts", ok, message)
  check("order", names() == "media 1,media 2,media 3,Sends,Compression,Reverb,Delay,Chorus", names())
  check("same sound", same_sound(before, render("after")))
  check("test setting: new tracks start at -6 dB", math.abs(val(find("media 1"), "D_VOL") - .5) < .001, val(find("media 1"), "D_VOL"))
  check("folder at 0 dB", val(find("Sends"), "D_VOL") == 1, val(find("Sends"), "D_VOL"))
  check("automation moved", env and r.CountEnvelopePoints(r.GetTrackEnvelopeByName(find("Reverb"), "Volume")) >= 2, env)
  local parents, shown = 0, 0
  for _, n in ipairs({ "Sends", "Compression", "Reverb", "Delay", "Chorus" }) do
    local t = find(n)
    if r.GetParentTrack(t) == find("Sends") then parents = parents + 1 end
    shown = shown + val(t, "B_SHOWINTCP") + val(t, "B_SHOWINMIXER")
  end
  check("four tracks in the folder", parents == 4, parents)
  check("folder hidden", shown == 0, shown)
  check("selection kept", r.CountSelectedTracks(0) == 1 and r.GetSelectedTrack(0, 0) == find("media 2"))
  local _, now = r.EnumProjects(-1, "")
  check("project keeps its name", now == path, now)
  local copy = io.open(WORK .. "/song_before_sends_folder.rpp")
  local text = copy and copy:read("a") or ""
  if copy then copy:close() end
  check("backup has the old layout", text:find("------", 1, true) and not text:find('NAME Sends', 1, true), #text)
  local ok2, message2 = convert()
  check("refuses a second time", not ok2 and message2:find("already has"), message2)
  check("no backup when refusing", not r.file_exists(WORK .. "/song_before_sends_folder_2.rpp"))
  r.Main_OnCommand(40029, 0) -- undo
  check("one undo restores the tracks", names() == table.concat(USUAL, ","), names())
  check("one undo restores the sound", same_sound(before, render("undone")))
  convert()
  check("keeps the first backup", r.file_exists(WORK .. "/song_before_sends_folder_2.rpp"))

  -- A pan law that lowers the center
  build(USUAL)
  r.Main_SaveProjectEx(0, WORK .. "/panlaw.rpp", 8)
  local f = io.open(WORK .. "/panlaw.rpp") text = f:read("a") f:close()
  local changed, count = text:gsub("\n  PANLAW [^\n]*", "\n  PANLAW 0.5")
  f = io.open(WORK .. "/panlaw.rpp", "w") f:write(changed) f:close()
  r.Main_openProject("noprompt:" .. WORK .. "/panlaw.rpp")
  before = render("before")
  convert()
  local same, info = same_sound(before, render("after"))
  check("same sound with a -6 dB pan law", count == 1 and same, count .. " " .. tostring(info))

  -- Buses apart, in another order, and an unclosed folder at the end
  build({ "media 1", "Chorus", "Delay", "media 2", "Compression", "Reverb", "group", "media 3" })
  r.SetMediaTrackInfo_Value(find("group"), "I_FOLDERDEPTH", 1)
  before = render("before")
  ok, message = convert()
  check("converts scattered buses", ok, message)
  check("their order is kept", names() == "media 1,media 2,group,media 3,Sends,Chorus,Delay,Compression,Reverb", names())
  check("Sends is not inside the open folder", r.GetParentTrack(find("Sends")) == nil and r.GetParentTrack(find("media 3")) == find("group"))
  check("same sound with an open folder", same_sound(before, render("after")))

  -- A divider with content
  build(USUAL)
  r.TrackFX_AddByName(find("------"), "JS:test_effect", false, -1)
  convert()
  check("divider with an effect stays", find("------") ~= nil, names())

  -- Projects that cannot be converted
  build({ "Compression", "Reverb", "Delay", "media 1" })
  local s = state()
  ok, message = convert()
  check("refuses a missing bus", not ok and message:find('no track named "Chorus"', 1, true) and state() == s, message)
  build({ "Compression", "Reverb", "Delay", "Chorus", "Delay" })
  ok, message = convert()
  check("refuses a double name", not ok and message:find("Two tracks", 1, true), message)
  build({ "group", "Compression", "Reverb", "Delay", "Chorus" })
  r.SetMediaTrackInfo_Value(find("group"), "I_FOLDERDEPTH", 1)
  ok, message = convert()
  check("refuses buses in a folder", not ok and message:find("part of a folder", 1, true), message)

  -- The template: only buses and the divider
  build({ "Compression", "Reverb", "Delay", "Chorus", "------" })
  ok, message = convert()
  check("template order", ok and names() == ",Sends,Compression,Reverb,Delay,Chorus", names())
  local first, silent = r.GetTrack(0, 0), 0
  for i = 0, r.GetTrackNumSends(first, 0) - 1 do
    if r.GetTrackSendInfo_Value(first, 0, i, "D_VOL") == 0 then silent = silent + 1 end
  end
  check("first track visible, selected, four silent sends", silent == 4 and val(first, "B_SHOWINTCP") == 1
    and r.GetSelectedTrack(0, 0) == first, silent)
end

-- The panel adds itself to __startup.lua, next to what is already there
local function test_startup()
  SENDS_TEST = true
  local panel = dofile(REPO .. "/sends/sends_panel.lua")
  SENDS_TEST = nil
  local path = WORK .. "/startup.lua"
  local function read() local f = io.open(path) local s = f and f:read("a") if f then f:close() end return s end
  local function write(s) local f = io.open(path, "w") f:write(s) f:close() end
  local ran = 'reaper.Main_OnCommand(reaper.NamedCommandLookup("_RSabc"), 0)'
  panel.set_startup(path, "_RSabc", true)
  check("startup: creates the file", read():find(ran, 1, true) and load(read()) and panel.has_startup(path), read())
  write("-- other script\nlocal x = 1") -- no line break at the end
  panel.set_startup(path, "_RSabc", true)
  panel.set_startup(path, "_RSabc", true)
  local _, count = read():gsub("_RSabc", "")
  check("startup: keeps other scripts, adds one entry", read():find("^%-%- other script\nlocal x = 1\n") and count == 2 and load(read()), read())
  panel.set_startup(path, "_RSabc", false)
  check("startup: removes only its entry", read() == "-- other script\nlocal x = 1\n" and not panel.has_startup(path), read())

  build({ "media 1", "Sends", "Compression", "Reverb", "media 2" })
  check("panel: a plain track named Sends is no folder", #panel.find_tracks() == 0)
  r.SetMediaTrackInfo_Value(find("Sends"), "I_FOLDERDEPTH", 1)
  r.SetMediaTrackInfo_Value(find("Reverb"), "I_FOLDERDEPTH", -1)
  local list = panel.find_tracks()
  check("panel: folder and its tracks only", #list == 3 and list[1] == find("Sends") and list[3] == find("Reverb"), #list)

  -- The folder stays last
  local SENDS = "Sends,Compression,Reverb,Delay,Chorus"
  local function template()
    build({ "Compression", "Reverb", "Delay", "Chorus", "------", "media 1", "media 2" })
    convert()
    r.Undo_OnStateChangeEx2(0, "Prepare the test", -1, -1)
  end
  local function level(t) return val(find(t), "I_FOLDERDEPTH") end
  local function intact()
    return r.GetParentTrack(find("Sends")) == nil and level("Sends") == 1 and level("Chorus") == -1
      and r.GetParentTrack(find("Compression")) == find("Sends") and r.GetParentTrack(find("Chorus")) == find("Sends")
  end
  template()
  before = render("before")
  r.Main_OnCommand(40702, 0) -- Track: Insert new track at end of track list
  local new = r.GetSelectedTrack(0, 0)
  check("new track at the end lands after the folder", val(new, "IP_TRACKNUMBER") == 8, val(new, "IP_TRACKNUMBER"))
  panel.update()
  check("then the folder moves behind it", names() == "media 1,media 2,," .. SENDS and intact(), names())
  check("new track stays selected", r.CountSelectedTracks(0) == 1 and r.GetSelectedTrack(0, 0) == new)
  check("same sound after the move", same_sound(before, render("after")))
  r.Main_OnCommand(40029, 0) panel.update() -- undo
  check("one undo removes the new track", names() == "media 1,media 2," .. SENDS and intact(), names())
  r.Main_OnCommand(40030, 0) panel.update() -- redo
  check("redo brings it back before the folder", names() == "media 1,media 2,," .. SENDS and intact(), names())

  template()
  r.SetMediaTrackInfo_Value(find("media 1"), "I_FOLDERDEPTH", 1) -- a folder that nobody closed takes everything after it
  check("open folder takes Sends in", r.GetParentTrack(find("Sends")) == find("media 1"))
  panel.update()
  check("Sends leaves the open folder", intact() and r.GetParentTrack(find("media 2")) == find("media 1"), names())

  template()
  r.InsertTrackAtIndex(7, false)
  r.InsertTrackAtIndex(8, false)
  r.SetMediaTrackInfo_Value(r.GetTrack(0, 7), "I_FOLDERDEPTH", 1)
  r.SetMediaTrackInfo_Value(r.GetTrack(0, 8), "I_FOLDERDEPTH", -1)
  panel.update()
  check("a folder after Sends keeps its tracks", names() == "media 1,media 2,,," .. SENDS and intact()
    and r.GetParentTrack(r.GetTrack(0, 3)) == r.GetTrack(0, 2), names())

  template()
  r.SetMediaTrackInfo_Value(find("Sends"), "B_SHOWINTCP", 1)
  r.InsertTrackAtIndex(7, false)
  panel.update()
  check("a visible folder is left where it is", names() == "media 1,media 2," .. SENDS .. ",", names())

  -- New tracks get silent sends
  local function sends(t)
    local list = {}
    for i = 0, r.GetTrackNumSends(t, 0) - 1 do
      local dest = r.GetTrackSendInfo_Value(t, 0, i, "P_DESTTRACK")
      list[#list + 1] = name_of(dest) .. (r.GetTrackSendInfo_Value(t, 0, i, "D_VOL") == 0 and "" or "!")
    end
    return table.concat(list, ",")
  end
  local ALL = "Compression,Reverb,Delay,Chorus"
  template()
  r.InsertTrackAtIndex(2, true)
  r.Undo_OnStateChangeEx2(0, "Prepare the test", -1, -1)
  panel.update() -- first look at this project: nothing is new
  check("tracks of an opened project are left alone", sends(r.GetTrack(0, 2)) == "", sends(r.GetTrack(0, 2)))
  r.SetOnlyTrackSelected(find("media 1"))
  r.Main_OnCommand(40001, 0) -- Track: Insert new track
  panel.update()
  new = r.GetSelectedTrack(0, 0)
  check("new track gets four silent sends", new ~= find("media 1") and sends(new) == ALL, sends(new))
  r.Main_OnCommand(40702, 0) -- at the end
  panel.update()
  check("new track at the end gets them too", sends(r.GetTrack(0, 4)) == ALL and intact() and val(find("Sends"), "IP_TRACKNUMBER") == 6, names())
  check("send tracks and the folder get none", sends(find("Sends")) .. sends(find("Reverb")) == "")
  r.Main_OnCommand(40029, 0) panel.update() -- undo
  check("one undo removes track, sends and move", r.CountTracks(0) == 9 and intact(), names())
  r.Main_OnCommand(40030, 0) panel.update() -- redo
  check("redo brings back track and sends", r.CountTracks(0) == 10 and sends(r.GetTrack(0, 4)) == ALL and intact(), names())
  r.SetOnlyTrackSelected(find("media 1"))
  r.Main_OnCommand(40062, 0) -- Track: Duplicate tracks
  panel.update()
  local copies = 0
  for i = 0, r.CountTracks(0) - 1 do
    local t = r.GetTrack(0, i)
    if name_of(t) == "media 1" and r.GetTrackNumSends(t, 0) == 4 then copies = copies + 1 end
  end
  check("a duplicate has each send once", copies == 2, copies)
  r.RemoveTrackSend(new, 0, 1)
  r.Undo_OnStateChangeEx2(0, "Remove a send", -1, -1)
  panel.update()
  check("a send that was removed stays removed", sends(new) == "Compression,Delay,Chorus", sends(new))
  r.SetOnlyTrackSelected(new)
  r.SetTrackSelected(find("Reverb"), true)
  panel.add_to_selected()
  check("menu adds missing sends to selected tracks only", sends(new) == ALL and sends(find("Reverb")) == "", sends(new))
end

local function start()
  local ok, err = xpcall(function() run() test_startup() end, debug.traceback)
  if not ok then check("no script error", false, err) end
  out:write("DONE ", failed, " failed\n")
  out:close()
end
local wait = 0
local function later() wait = wait + 1 if wait > 60 then start() else r.defer(later) end end
later()
