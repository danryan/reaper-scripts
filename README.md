# reaper-scripts

Scripts for Reaper. They need no extensions besides ReaPack, which installs them.

## Install

1. In Reaper, open `Extensions > ReaPack > Import repositories`.
2. Paste `https://github.com/danryan/reaper-scripts/raw/main/index.xml`.
3. Open `Extensions > ReaPack > Browse packages`, install `Sends`.

## Sends

![Sends panel docked on the right](images/sends_panel.png)

The send tracks sit in a hidden folder named `Sends` at the end of the project. Media tracks start at 1.

### `sends_panel.lua`

A panel with the tracks inside that folder. It finds the folder by name in whichever project is in front.

| Part of a strip | What it does |
|---|---|
| Name | selects the track |
| Gold bar | send level from the selected media track |
| M, S, FX | mute, solo, show the first effect |
| Fader and meter | level of the send track |

- Drag to change a level. Hold Ctrl, Cmd or Shift for fine moves. Double-click for 0 dB. The mouse wheel moves 1 dB.
- Right-click to dock the panel, close it, or open it whenever Reaper starts. Drag its tab to another docker to move it.
- While the panel is open, every new track gets a silent send to each track in the folder. For older tracks, select them and use `Add missing sends to selected tracks` in the right-click menu.
- While the panel is open, it also moves the hidden `Sends` folder back to the end when a track lands after it. A folder that is visible in the track list stays where it is.
- Run the action again to close the panel.
- "Open when Reaper starts" adds an entry to `Scripts/__startup.lua`. Clear the check mark to remove it.

### `sends_convert_project.lua`

Moves the tracks `Compression`, `Reverb`, `Delay` and `Chorus` into the `Sends` folder. Edit `BUSES` at the top of the script for other names.

- Saves a copy next to the project first, named `..._before_sends_folder.rpp`.
- Removes an empty `------` track after the send tracks.
- Changes nothing if a send track is missing, named twice or already in a folder.
- Undo takes back everything in one step.

To make a new default project: open a new project from your template, run the action, then save it as a template. It gets one empty track with silent sends.

## Test

```sh
test/run.sh /path/to/portable/REAPER
```

Linux only, needs `Xvfb` and a throwaway portable Reaper. It renders projects before and after converting and compares the sound.

## Release

1. Raise `@version` in the script and commit.
2. Add a `<version>` to `index.xml` whose links contain that commit's hash.
