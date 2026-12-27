# OX Stomp for Mac

A native Mac app that controls a Universal Audio OX Stomp pedal over USB-C.

![The Cab & Mics page: a Fender Bassman cabinet in a studio with two microphones, above a mixer with a fader for each channel](docs/cab-and-mics.jpg)

> **This is an unofficial project.** It is not made, endorsed or supported by Universal Audio, and it has no
> affiliation with them. "Universal Audio", "UA" and "OX Stomp" are trademarks of their owner and are used here only to
> say which pedal the app works with. Please don't contact Universal Audio about problems with this app.
>
> Amplifier, speaker and microphone names (Fender, Marshall, Celestion, Shure and others) belong to their owners. They
> only tell which real equipment each of the pedal's models is understood to be based on.

The protocol isn't documented, so it was worked out by observing one pedal. It may stop working after a firmware
update. The app changes settings and presets on your pedal: **use it at your own risk.**

## What it does

- Cabinet, microphones, room, speaker, EQ, compressor, delay and reverb, following the pedal's own knobs as they move.
- A mixing console that stays in view on every page: faders for both microphones, the room and the output, with buttons
  that light up for each equalizer and effect that is on.
- Equalizers you can shape on the graph: drag a point for frequency and gain, scroll over it for Q, and double-click it to
  turn the band on or off.
- Compressor, delay and reverb as units in a rack.
- Loads presets, and saves, renames and deletes your own. Factory presets can't be changed.
- Assigns presets to the six positions of the RIG knob and to rigs A to D.
- Sets the footswitch mode.

It doesn't update firmware, register the pedal, or manage preset folders.

| | |
|---|---|
| ![Equalizer page: a curve with a point for each band](docs/eq.jpg) | ![Compressor page: a rack unit with four knobs and a meter](docs/compressor.jpg) |
| ![Delay page: a blue rack unit with a red display](docs/delay.jpg) | ![Reverb page: a grey rack unit with a meter](docs/reverb.jpg) |
| ![Assign page: RIG knob and footswitches](docs/assign.jpg) | |

## Requirements

- macOS 14 or later. So far it has only been run on an Apple silicon Mac with macOS 27.
- Apple's Command Line Tools (`xcode-select --install`). Xcode isn't needed.
- An OX Stomp and a USB-C cable that carries data.

There are no downloads: the app is built from source.

## Build and run

```bash
./build.sh
open "dist/OX Stomp.app"
```

Only one app can use the pedal at a time, so quit UA Connect first if it's connected to it.

## Good to know

- **Saving in bypass:** bypass works by muting the outputs, and the mutes are saved with the preset. The app switches the
  pedal on for a moment while saving, so that the preset doesn't load silent.
- **Compressor:** the pedal has no on/off control for it. The app uses its meter switch, which turns it off in the OFF
  position.
- **RIG knob:** assigning a preset to the position in use loads it at once. Rigs A to D change on the next press.
- **EQ curve:** it's calculated from the values shown. It isn't a measurement.
- **Errors:** the pedal sometimes answers `device.database_error`. The app tries again where that is safe. Every warning
  is written to `~/Library/Logs/OX Stomp.log`.


## For developers

- `Sources/OxKit`: the protocol (COBS with CRC-7, Protobuf, JSON paths) and the serial port.
- `Sources/OxStomp`: the SwiftUI interface. It doesn't use `@State`, because that macro only comes with Xcode.
- `research`: the Python client used to work out the protocol.

### Checks

```bash
swift run oxcheck          # no pedal needed
swift run oxcheck --live   # changes a few settings on the pedal and restores them
OX_SELFTEST=1 "dist/OX Stomp.app/Contents/MacOS/OxStomp"
```

The self-test goes further: it creates and deletes a preset of its own and changes the rig assignments, then restores
them. It shows three red warnings on purpose, to check that forbidden actions are refused. Any unsaved sound is lost
if the test is interrupted.

`OX_DEMO=research/nodes.json` opens the app with recorded data instead of a pedal. The recording isn't included, because
it contains the pedal's identifier. To make one: `cd research && python3 crawl.py .`

### Safety limits

`WritePolicy` in `OxClient.swift` lists everything the app may write. Firmware, registration, reboot, preset folders and
preset import are out of reach.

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
