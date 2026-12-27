# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Unofficial native Mac app that controls a Universal Audio OX Stomp pedal over USB-C. The protocol is undocumented and was reverse engineered; `README.md` has the protocol tables. The app's interface is in English.

## Commands

```bash
swift build --disable-index-store          # debug build of everything
./build.sh                                 # release build, signed bundle in "dist/OX Stomp.app"
swift run oxcheck                          # offline checks, no pedal
swift run oxcheck --meters                 # prints the compressor's meter for a minute; only reads unless --on
swift run oxcheck --live                   # nudges a control on the pedal and restores it
```

There is no XCTest target and no linter. Checks live in three places:

- `OxClient.selfCheck()` / `retryCheck()`: framing, write policy and retries, run by `oxcheck`. All of them run together; there is no filter.
- `OxModel.selfTest()` (end of `Model.swift`): drives a real pedal through the model, including `saveTest` and `assignTest`, then restores it. Takes about 30 s per run.
- `demoChecks` in `App.swift`: posts real mouse events and saves pictures, with recorded data.

The app is driven by environment variables. A debug binary has no bundle, so it needs `OX_ART` to find the pictures:

```bash
B="$(swift build --show-bin-path)/OxStomp"
OX_ART=$PWD/art/images OX_SELFTEST=1 "$B"                                            # value = number of runs, or pans (the delay's pans and times) or depth (its rate and depth)
OX_ART=$PWD/art/images OX_DEMO=research/nodes.json OX_SNAPSHOT=/tmp/shots "$B"       # no pedal; the folder must exist
```

Demo mode takes over a minute; `OX_PART=pictures`, `clicks` and `units` (EQ graph, rack, large window) run its three parts, which can go at the same time. The README's screenshots (`docs/`) are its `tab<n>.png` files converted to JPEG.

Others: `OX_DEMO_USER` (demo with a user preset active), `OX_KEEP` (self-test leaves its preset behind), `OX_DEBUG` (protocol trace), `OX_ICON=<file.png>` (writes the icon and quits; used by `build.sh`).

`research/nodes.json` is git-ignored. Without it, demo mode has no data; generate it from a connected pedal with `cd research && python3 crawl.py .`

The version is set by hand in the Info.plist inside `build.sh` (both the short version and the build number).

## Working with the real pedal

- The serial port is opened exclusively. If the user has the app open, tests can't connect: ask them to quit it, don't kill it.
- The self-test shows three red warnings on purpose (taken name, factory preset, missing preset). Any other warning fails it. Tell the user before running it if they may be watching.
- Leave the pedal as it was found. Loading a preset discards unsaved edits, and `delay_a`/`delay_b` are linked: to restore different values, turn `link` off first.
- Clients must disconnect (gateway command 5), or the pedal keeps them subscribed.

## Architecture

`OxKit` (transport and safety) ← `OxStomp` (SwiftUI app) and `oxcheck` (command line checks).

**OxKit.** `SerialPort` → `Cobs` (COBS + CRC-7 frames) → `Message` (minimal Protobuf) → `OxClient`. The pedal exposes a JSON tree of paths on numbered services: 4715 panel, 4718 engine, 4740 internal mixer, 4792 system. A path is registered to get a numeric id, then used with get/set/post/subscribe. `OxClient` state is confined to its serial queue; replies are matched by message id.

`WritePolicy` in `OxClient.swift` is the allow-list for everything written to the pedal. Any new write needs an entry there **and** an expectation in `selfCheck()`. The pedal accepts invalid rig assignments without complaint, so values are validated here too. Preset writes go through dedicated methods that refuse factory presets. Firmware, registration, reboot, preset folders and import must stay unreachable.

`request` retries `device.database_error`, a passing pedal error, but only for commands that are safe to repeat: never `save_as`, `rename` or `delete`.

**OxStomp.** `OxModel` is the single `@MainActor` source of truth. Views only read it and call its methods.

- Controls are keyed `"<channel>/<effect_n or out>/<control>"`, e.g. `"MASTER/effect_3/mix"`, not by pedal path. Linked controls are written together by passing several keys.
- Pedal → app: a notification only marks things dirty; `refresh()` then re-reads them in a loop until nothing is dirty. The pedal announces changes to every client **except the one that wrote**, so the app must update its own state after writing.
- App → pedal: `set` coalesces values in `outbox`, keeping only the latest per control. `editing` stops incoming values from fighting a knob being dragged.
- `write(…)` wraps preset and rig operations: it waits for pending knob writes, then reloads. `attempt` turns errors into the red `notice` and re-reads the pedal.
- Bypass works by muting outputs, and the mutes are saved with a preset. `withOutputOpen` therefore leaves bypass briefly while saving; saving any other way produces a preset that loads silent. Loading also un-mutes the output in bypass, which `load` corrects.
- The compressor has no power control. Its meter switch does that job, as on a real 1176: OFF is off, the other positions are on (`setCompressor`).
- With the delay's `pan_link` on, the pedal mirrors `pan_a` in `pan_b` and silently ignores writes to `pan_b`. `set` sends those to `pan_a` instead (`mirror(of:)`). With `link` on, the two times move together, keeping their proportion, and only `delay_a` is sent, as the official app only lets A be moved. The pedal doesn't announce such side effects to the client that wrote, so `followers` lists what to read back.
- With the delay's `rate` at OFF, `depth` can be written but reads "--" and has no effect.
- The delay's `recirc` and `mix` run from -100 % to +100 %, with zero at the centre.
- `edited` is tracked by the app, because the pedal's own dirty flag is also set by bypass. `settledAt` suppresses changes caused by loading or saving.
- Stored preset names carry metadata: `000000_<title>_cab<n>_mic<a>_mic<b>`. Use `Preset.clean` and `Preset.stored`.

## Constraints

- Builds with the Command Line Tools only. Don't use `@State`: that macro ships only with Xcode. Use `ObservableObject` with `@Published`/`@StateObject`.
- `Desk.swift` is the mixer console (Mic 1, Mic 2, Room, Master) and stays under every page. Pages share the space above it, about 380 points at the smallest window, so they must fit there instead of scrolling.
- The desk and the rack units (`Rack.swift`: compressor, delay, reverb) are laid out at one design size and multiplied by a scale `k`, so they keep their proportions at any window size. Multiply every length and font size in them by `k`. `demoChecks` finds the desk's controls from the same design positions, but the rack's by fixed points: update both when a layout moves.
- `EQBand` in `EQGraph.swift` holds the frequency, gain and Q ranges, deduced from recorded values. The graph works from the controls' positions and not from the pedal's text, so that it follows the mouse at once. The low and high cuts' ranges are unknown, which is why they have no point on the graph.
- The compressor's VU needle is decoration, by the owner's choice: only its light follows the compressor. The pedal's meters (service 4718 and its internal mixer, 4740, read-only here) all read 0 with a signal going through, and the needle doesn't move in the official app either. `oxcheck --meters --on` repeats the test.
- Knob and fader dragging uses a native `NSView` (`DragSurface` in `Knob.swift`), because SwiftUI's `DragGesture` was unreliable here.
- The window has a hidden title bar that still takes clicks along the top, so interactive controls must sit below it.
- Ids in the preset list must be unique across banks, since the same preset appears in several.

## Artwork

Cabinets and microphones are the project's own 3D models: `art/scene.metal` (path tracer) and `art/render.swift` (scene parameters), rendered to HEIC in `art/images`, with `layout.json` placing the mics. Don't add Universal Audio artwork or brand logos to these renders. Rendering everything takes several minutes of GPU; the last argument renders only matching names:

```bash
swiftc -O "$PWD/art/render.swift" -o /tmp/render     # absolute path: it finds scene.metal next to its source
/tmp/render art/images 350                           # everything
/tmp/render /tmp/draft 40 1 cab_4x12                 # quick draft: samples, scale, name filter
```

`art/import-gear.sh <folder>` copies the owner's own set of pictures into `art/images/gear`. They are in the repository only because it is private: most look like Universal Audio material, so before making it public again take them out of the history too, not just of the last commit. When present, `CabinetScene` and `MicPortrait` use it; otherwise they fall back to the renders above. All its layers share one camera and are stacked without any placement data. `rug.png` goes under the gear while the room's Damp is on. `logo.png`, a mask taken from a photo of the pedal, is printed on the desk's master strip and shown on the starting screen; it is Universal Audio's trademark. The screenshots in `docs/` show it, so retake them without it before making the repository public.

`art/images/desk` has the console's fader and buttons, designed by the owner and part of the repository. Each button picture holds both states, off above and on below. The metal and wood in `Materials.swift` are computed.

`Gear.swift` maps the pedal's cabinet and mic ids to the real equipment names shown in the app. It is display only: what is sent to the pedal is still the option's position.

## Repository

The GitHub repository is private since December 2026; it was public before, and may be again. Data read from the pedal contains its identifier, so `research/nodes.json`, `research/panel.json` and `backup/` are ignored, and scripts must look the device id up instead of hard-coding it.
