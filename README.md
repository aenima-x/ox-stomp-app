<img src="docs/icon.png" alt="OX Stomp icon" width="128">

# OX Stomp for Mac, Windows and Linux

An unofficial app that controls a Universal Audio OX Stomp pedal over USB-C.

**[Download the latest release](https://github.com/aenima-x/ox-stomp-app/releases/latest)** for macOS, Windows or Linux

![The Cab & Mics page: a Fender Bassman cabinet in a studio with two microphones, above a mixer with a fader for each channel](docs/cab-and-mics.jpg)

The protocol isn't documented, so it was worked out by observing one pedal. It may stop working after a firmware
update. The app changes settings and presets on your pedal: **use it at your own risk.**

## What it does

- Cabinet, microphones, room, speaker, EQ, compressor, delay and reverb, following the pedal's own knobs as they move.
- A mixing console that stays in view on every page: faders for both microphones, the room and the output, with buttons
  that light up for each equalizer and effect that is on. Mute and solo for both microphones and the room.
- Equalizers you can shape on the graph: drag a point for frequency and gain, scroll over it for Q, and double-click it to
  turn the band on or off.
- Compressor, delay and reverb as units in a rack.
- Loads presets, and saves, renames and deletes your own. Factory presets can't be changed.
- Starts new presets from a neutral sound.
- Exports the sound you have to a file, and imports the ones other people send you.
- Assigns presets to the six positions of the RIG knob and to rigs A to D.
- Sets the footswitch mode.
- Tells you when there is a new version, and opens its download page.

It doesn't update firmware, register the pedal, or manage preset folders.

| | |
|---|---|
| ![Equalizer page: a curve with a point for each band](docs/eq.jpg) | ![Compressor page: a rack unit with four knobs and a meter](docs/compressor.jpg) |
| ![Delay page: a blue rack unit with a red display](docs/delay.jpg) | ![Reverb page: a grey rack unit with a meter](docs/reverb.jpg) |
| ![Assign page: RIG knob and footswitches](docs/assign.jpg) | |

## Requirements

- An OX Stomp and a USB-C cable that carries data.
- One of these:
  - **Mac:** Apple silicon or Intel, macOS 14 or later. So far it has only been run on macOS 27, with Apple silicon.
  - **Windows:** 64-bit (x64). So far it has only been run on Windows 10.
  - **Linux:** 64-bit (x86_64). So far it has only been run on Linux Mint 27.

## Download

Everything is in the [latest release](https://github.com/aenima-x/ox-stomp-app/releases/latest). The apps aren't signed,
so macOS and Windows warn about them the first time.

- **Mac** (`mac-arm64.zip` for Apple silicon, `mac-intel.zip` for Intel; the Apple menu → About This Mac says which one
  yours is): unzip it and move the app to Applications. macOS blocks it the first time: try to open it
  once, then go to System Settings → Privacy & Security and choose Open Anyway.
- **Windows** (`windows-setup.exe`): run it. If Windows says that it protected your PC, choose More info → Run anyway. It
  installs for your user only.
- **Debian, Ubuntu, Mint** (`.deb`): `sudo apt install ./OX-Stomp-*.deb`. It also gives you access to the pedal's port.
- **Other Linux** (`.AppImage`): make it executable and run it. Your user must be in the group of the pedal's port, usually
  `dialout`: `sudo usermod -aG dialout $USER`, and log in again.

Only one app can use the pedal at a time, so quit UA Connect first if it's connected to it.

## Build and run

The Mac app is written in Swift. Building it needs Apple's Command Line Tools (`xcode-select --install`), but not Xcode.

```bash
./build.sh
open "dist/OX Stomp.app"
```

The one for Windows and Linux is written in TypeScript, with Electron. It needs Node 22.18 or later.

```bash
cd desktop && npm install
npm start
npm run package   # the installers, in desktop/dist
```

## Good to know

- **Saving in bypass:** bypass works by muting the outputs, and the mutes are saved with the preset. The app switches the
  pedal on for a moment while saving, so that the preset doesn't load silent.
- **Solo:** the app mutes the other channels, and puts your own mutes back when the solo ends, when saving a preset and when
  you quit. If the app is closed by force, the others stay muted.
- **Compressor:** the pedal has no on/off control for it. The app uses its meter switch, which turns it off in the OFF
  position.
- **New versions:** when it opens, and at most once a day, the app asks GitHub for the number of the latest release. It sends
  nothing about you or your pedal, and it's the only thing it uses the internet for. To turn it off, use Check for Updates
  Automatically, in the app's menu on a Mac or in the ••• menu on Windows and Linux. It doesn't install anything by itself.
- **RIG knob:** assigning a preset to the position in use loads it at once. Rigs A to D change on the next press.
- **EQ curve:** it's calculated from the values shown. It isn't a measurement.
- **Errors:** the pedal sometimes answers `device.database_error`. The app tries again where that is safe. Every warning
  is written to a log: `~/Library/Logs/OX Stomp.log` on a Mac, `%APPDATA%\OX Stomp\logs` on Windows and
  `~/.config/OX Stomp/logs` on Linux.
- **Typing a value:** click the number under a knob or a fader, type and press Return; Escape cancels. It takes what the
  app shows, such as `-6`, `420 ms`, `3.5k`, `30 L` or `OFF`. Out of range, it goes to the nearest end.
  The delay's longest time depends on its mode: 3 s, or 125 ms in Chorus and 45 ms in Flanger, where the feedback is in %.
- **New preset:** “New Preset” is in the ••• menu next to Save As, and in the File menu on a Mac (Ctrl+N, or ⌘N). It puts
  the faders at 0 dB, centres the pans, and leaves the equalizers and effects flat and off. The cabinet, the microphones
  and the speaker stay as they are. Nothing is stored until you use Save As. The output is muted while it's written.
- **Preset files:** “Export to File…” and “Import from File…” are in the ••• menu next to Save As, and in the File menu on a
  Mac. A `.oxstomp` file has the sound you have at that moment, saved or not, and works on the three systems. Importing
  one doesn't touch your presets: listen to it, and use Save As to keep it. The output is muted while it's written.
- **Fine control:** hold Option while dragging on a Mac, or Shift on Windows and Linux.

## For developers

- `Sources/OxKit`: the protocol (COBS with CRC-7, Protobuf, JSON paths) and the serial port.
- `Sources/OxStomp`: the SwiftUI interface. It doesn't use `@State`, because that macro only comes with Xcode.
- `desktop`: the app for Windows and Linux. `src/kit` and `src/app` are the two above, translated to TypeScript.
- `research`: the Python client used to work out the protocol.

### Checks

```bash
swift run oxcheck          # no pedal needed
swift run oxcheck --live   # changes a few settings on the pedal and restores them
OX_SELFTEST=1 "dist/OX Stomp.app/Contents/MacOS/OxStomp"
```

In `desktop`, `npm run check`, `npm run check:model` and `npm run check:ui` need no pedal, and `npm run selftest` is the
one below. `check:ui` needs the recording described further down.

The self-test goes further: it creates and deletes a preset of its own and changes the rig assignments, then restores
them. It shows three red warnings on purpose, to check that forbidden actions are refused. Any unsaved sound is lost
if the test is interrupted.

`OX_DEMO=research/nodes.json` opens the app with recorded data instead of a pedal. The recording isn't included, because
it contains the pedal's identifier. To make one: `cd research && python3 crawl.py .`

### Safety limits

`WritePolicy` in `OxClient.swift` lists everything the app may write, and `desktop/src/kit/policy.ts` repeats it. Firmware, registration, reboot, preset folders and
the pedal's own preset import are out of reach. Importing a file only turns the same controls that the app shows.

### Preset files

`.oxstomp` is JSON: `format` (`oxstomp-preset`), `version` (1), `name`, `firmware`, `cabinet` and `mics` (positions in the
pedal's lists, from 0) and `controls`, by channel, slot and control, such as `"MASTER/effect_3/mix": [0.35, "4 %"]`. The
first value is the position, from 0 to 1, and is the one that counts; the text is for people. It has no identifiers of the
pedal, nor the bypass, a solo or the RIG knob. Files that aren't right are refused whole, before anything is written.

### Protocol notes

Presets are managed with POST commands on service 4718, under `/presets/devices/ox-stomp/`:

| Command | Body | Notes |
| --- | --- | --- |
| `load` | `session_uid`, `preset_uid` | Un-mutes the output, even in bypass |
| `save_as` | `session_uid`, `name`, `path` | `path` is `user_root`. If the name is taken, the pedal adds `_1` |
| `save` | `session_uid`, `preset_uid` | Replaces the preset |
| `rename` | `uid`, `name` | |
| `delete` | `uid` | |

Assignments are properties of `/panel/emperor_state` on service 4715:

| Property | Value |
| --- | --- |
| `rig_uid_1` to `rig_uid_6` | Preset id for each RIG knob position |
| `rig_A_index` to `rig_D_index` | Knob position, from 0 to 5 |
| `right_footswitch_mode` | 0 to 5: A \| B, Delay \| Reverb, A/B \| C/D, A/B \| Delay, A/B \| Reverb, A/B \| Effects |

- The pedal doesn't check rig assignments, so `WritePolicy.allowsValue` does.
- It announces changes to every client except the one that made them.
- A client that leaves without disconnecting (gateway command 5) stays subscribed.
