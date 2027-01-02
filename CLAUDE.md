# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Unofficial native Mac app that controls a Universal Audio OX Stomp pedal over USB-C. The protocol is undocumented and was reverse engineered; `README.md` has the protocol tables. The app's interface is in English.

## Commands

```bash
swift build --disable-index-store          # debug build of everything
./build.sh                                 # release build for this Mac, signed bundle in "dist/OX Stomp.app"
./build.sh x86_64                          # the same for Intel, in "dist/x86_64/OX Stomp.app"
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
OX_ART=$PWD/art/images OX_SELFTEST=1 "$B"                                            # value = number of runs, or pans (the delay's pans and times) or depth (its rate and depth) or typed (values typed for one control of each kind, in bypass)
OX_ART=$PWD/art/images OX_DEMO=research/nodes.json OX_SNAPSHOT=/tmp/shots "$B"       # no pedal; the folder must exist
```

Demo mode takes over a minute; `OX_PART=pictures`, `clicks` and `units` (EQ graph, rack, large window) run its three parts, which can go at the same time. The README's screenshots (`docs/`) are its `tab<n>.png` files converted to JPEG. In the delay's, the recorded delay was turned on, because its displays are dark while it's off.

Others: `OX_VERSION` (pretends to be that version when looking for a newer one; also makes the demo and a debug binary ask GitHub), `OX_DEMO_USER` (demo with a user preset active), `OX_KEEP` (self-test leaves its preset behind), `OX_DEBUG` (protocol trace).

`research/nodes.json` is git-ignored. Without it, demo mode has no data; generate it from a connected pedal with `cd research && python3 crawl.py .`

The Mac app is released as two files, `OX-Stomp-<version>-mac-arm64.zip` and `OX-Stomp-<version>-mac-intel.zip`, by the owner's choice. The Intel one runs on Apple silicon with Rosetta, but macOS 27 then warns that it won't open in macOS 28.

The version is set by hand in the Info.plist inside `build.sh` (both the short version and the build number), and in `desktop/package.json`. The three systems are released together, with the same number.

## Working with the real pedal

- The serial port is opened exclusively. If the user has the app open, tests can't connect: ask them to quit it, don't kill it.
- The self-test shows three red warnings on purpose (taken name, factory preset, missing preset). Any other warning fails it. Tell the user before running it if they may be watching.
- Leave the pedal as it was found. Loading a preset discards unsaved edits, and `delay_a`/`delay_b` are linked: to restore different values, turn `link` off first.
- Changing the footswitch mode from 0 to 3 (an A/B mode) makes the pedal load the rig it is on, over unsaved edits. The other modes weren't tried. The Mac app doesn't warn about it.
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
- Bypass works by muting outputs (`MASTER`, and what the input sends to the other channels, but not those channels' own mutes), and the mutes are saved with a preset. `withOutputOpen` therefore leaves bypass briefly while saving; saving any other way produces a preset that loads silent. Loading also un-mutes the output in bypass, which `load` corrects.
- Solo is made with mutes: the app mutes the channels that aren't in it (`setSolo`, `putMutes`) and keeps the user's own mutes apart (`ownMutes`), which is what the MUTE buttons show. `out/mute` is what the pedal has, and what the desk and the studio draw dark. A solo isn't an edit and is never saved: the user's mutes go back while saving, before loading or assigning, and when closing the app. If something else changes the preset or those mutes, the solo ends and what the pedal has stands. If the app is killed, the others stay muted, and their MUTE buttons show it.
- Don't use the pedal's own solo (`/buses/<id>/controls/solo`). Tried by ear on 2026-12-29: by itself it silences everything, the output (`MASTER`) included, and with `solo_safe` on for the input and `MASTER` it changes nothing.
- To check by ear what a control does, choose steps where a wrong guess sounds different from a right one, and wait for the answer to each. Two wrong versions of solo came from not doing it.
- The on/off of each channel in the official iPad app is `out/mute`, the other way round. The mic effects also have a `power`, which that app doesn't touch and this one doesn't show.
- The compressor has no power control. Its meter switch does that job, as on a real 1176: OFF is off, the other positions are on (`setCompressor`).
- With the delay's `pan_link` on, the pedal mirrors `pan_a` in `pan_b` and silently ignores writes to `pan_b`. `set` sends those to `pan_a` instead (`mirror(of:)`). With `link` on, the two times move together, keeping their proportion, and only `delay_a` is sent, as the official app only lets A be moved. The pedal doesn't announce such side effects to the client that wrote, so `followers` lists what to read back.
- With the delay's `rate` at OFF, `depth` can be written but reads "--" and has no effect.
- The delay's `recirc` and `mix` run from -100 % to +100 %, with zero at the centre.
- Typed values (`Typed.swift`, `desktop/src/app/typed.ts`) are turned into positions with formulas measured on the pedal on 2026-12-29, 77 positions of each control; `desktop/src/check/measured.json` has some of them, and both apps' checks use it. The delay's times and feedback read differently in Chorus (up to 125 ms) and Flanger (up to 45 ms), with the feedback in %: `scaleKey`/`Typed.key` pick the scale by its mode. Its other controls read the same in the five modes, and the reverb's decay in the three plates. With the delay's sync on, times and rate read as notes, and typing is refused. Don't write `string_value` instead, although the pedal takes it: the faders accept any number ("99" stores 99 dB), text without sense counts as 0 dB, `thermal` refuses everything and `reverb_time` picks another step.
- Preset files (`PresetFile.swift`, `desktop/src/app/file.ts`; the format is in the README) are written and read by the app, not by the pedal's own import and export, which stay out of reach. Change both, and `desktop/src/check/files.json`, which both apps' checks use; what one app writes must be the same text as the other's. An import is an unsaved edit: `putSound` mutes `MASTER`, writes the panel's cabinet and microphones and then every control with the delay's links off, reads them all back and repeats what didn't stay. `imported` has the file's name until it's saved or a preset is loaded. The pedal has 93 more controls that the app doesn't read (each channel's own folder and what the input sends): none changed between 29 presets on 2026-12-29, so they aren't in the file.
- New Preset (`NewPreset.swift`, `desktop/src/app/new.ts`; change both, and `neutral` in `files.json`) writes a neutral sound the same way as an import, through `bring`. It sets only the controls in its list: not the cabinet, the microphones, the speaker (`SLOT`), the room's two pans nor `gain_trim`. While `isNew`, the pedal is still on the last preset, so `userPreset` and `activePreset` are empty: Save asks for a name instead of replacing it.
- The notice of a new version (`Updates.swift`, `desktop/src/updates.ts` and `desktop/src/app/updates.ts`; change them together) reads the latest GitHub release at most once a day and only opens the download page, because the apps aren't signed. So a release's tag must be `v` and three numbers, and a draft or a pre-release isn't announced. It's no part of the model, which is only the pedal.
- `edited` is tracked by the app, because the pedal's own dirty flag is also set by bypass. `settledAt` suppresses changes caused by loading or saving.
- The pedal saves the values of a moment before, although reading already gives the new ones: saving right after a write stores the old value, and 100 ms later the new one. `withOutputOpen` waits 300 ms before saving, always.
- Stored preset names carry metadata: `000000_<title>_cab<n>_mic<a>_mic<b>`. Use `Preset.clean` and `Preset.stored`.

## Windows and Linux (`desktop/`)

A second app in Electron and TypeScript, in progress; the Mac app stays as it is. It does everything the Mac app does; its self-test passes on the real pedal in Linux Mint 27 and Windows 10. Unplugging the cable on Windows hasn't been tried.

```bash
cd desktop && npm install
npm run typecheck
npm run check          # offline checks, against a simulated pedal (src/check/fakepedal.ts)
npm run check:model    # the model's self-test against a simulated pedal (src/check/simulated.ts)
npm run check:pedal    # reads a real pedal, writes nothing
npm run selftest       # drives a real pedal through the model and restores it; add parts (controls, delay, depth, typed, presets, files, rigs) or `read`
npm run check:ui       # uses the page with mouse events and recorded data (research/nodes.json); pictures in out/shots; add parts (console, eq, rack, presets, assign, sizes)
npm run package        # the installers, in desktop/dist; add linux or win for one
npm start              # the app; OX_DEMO=../research/nodes.json shows recorded data instead of a pedal
```

- `package.ts` makes the installers from any system (tried from macOS): AppImage and `.deb` for Linux, a per-user one for Windows, none of them signed. It lists what goes in and stops if anything else does, because `out/` also has pictures and a pedal's data. The version is the one in `package.json`.
- The `.deb` installs `linux/70-ox-stomp.rules`, which gives the port to whoever is at the computer, so it needs no group. The AppImage does need it. `icon.png` is `art/AppIcon.icns` without its margin.
- `src/kit` is OxKit translated: `cobs.ts`, `message.ts`, `policy.ts`, `client.ts`. `policy.ts` repeats `WritePolicy`: change both lists together, with an expectation in each app's checks.
- `src/app/model.ts` is OxModel translated, and `src/check/selftest.ts` its self-test. It runs outside the page and replaces `state` on every change; what belongs to the window (tab, questions, search) isn't in it. `src/app/controls.ts` has no imports from Node, so the page can use it.
- Unlike the Mac app, the model reads back every control it writes, so that its text is never stale.
- `src/page` is the interface, in Preact 10 (11 no longer adds `px` to numbers in styles). The model is in the main process: `src/bridge.ts` lists the only methods the page may call, and sends it only what changed. The page is served from `ox://app/`, because `file://` can't be used in CSS masks.
- `src/app/eq.ts` is `EQBand` and the graph's arithmetic; change it together with `EQGraph.swift`.
- Questions are asked by the page (`saving.tsx`) before it calls the model, which never asks. Unlike the Mac app, it also asks before changing the footswitch mode over unsaved edits. Return alone never replaces or deletes.
- The console is laid out at 942 x 337, and the rack at 828 x 368, and enlarged with CSS `zoom`, so their lengths need no scale factor; canvases get it from `Scale` to stay sharp. In a window smaller than `needed` (app.tsx) the whole page is made smaller, so that it fits in a 768-line screen.
- Fine steps use Shift, since many Linux desktops take Alt + drag to move the window.
- The pictures come from `art/images`; the build copies them. Fonts are bundled, in place of Apple's.
- On Linux, pictures of a hidden window are out of date, so `OX_SNAPSHOT` shows it. Without `OX_PART` it only takes a picture of each page and touches nothing.
- The self-test writes `out/before-selftest.json` first, and ignores Ctrl-C until the pedal is restored. The simulated pedal only does what the notes above say; it proves nothing about the real one.
- The port is read with the `serialport` module, outside the page. Don't go back to Web Serial: on macOS it lost bytes of long answers (about 1 in 15 reads of `/panel/emperor_state`) with every option tried, while the Mac app lost none in 300. In plain Node on macOS, though not inside Electron, the module needs a timer to notice new data (`NodePort.open`); `check:pedal` measures both ways. Linux doesn't need it (tested on Linux Mint 27, in Node and in Electron) nor does Windows 10.
- On Linux the module doesn't notice that the pedal was unplugged, so `NodePort` watches for the port's file to disappear. After plugging it back, the first handshake may go unanswered: try again.
- On Linux the user must be in the port's group (`dialout`), unless the `.deb` is installed. ModemManager leaves the pedal alone.
- Electron's installer needs a processor with AVX2; on an older one, unzip Electron from `~/.cache/electron` into `node_modules/electron/dist` and write `electron` in `node_modules/electron/path.txt`. Electron itself runs.
- Path numbers are `BigInt`, because the pedal chooses them and they are 64-bit.
- Node runs the TypeScript sources directly, so use only syntax that can be erased (no `enum`, no parameter properties) and import with the `.ts` extension.

## Constraints

- Builds with the Command Line Tools only. Don't use `@State`: that macro ships only with Xcode. Use `ObservableObject` with `@Published`/`@StateObject`.
- `Desk.swift` is the mixer console (Mic 1, Mic 2, Room, Master) and stays under every page. Pages share the space above it, about 380 points at the smallest window, so they must fit there instead of scrolling.
- The desk and the rack units (`Rack.swift`: compressor, delay, reverb) are laid out at one design size and multiplied by a scale `k`, so they keep their proportions at any window size. Multiply every length and font size in them by `k`. `demoChecks` finds the desk's controls from the same design positions, but the rack's by fixed points: update both when a layout moves.
- `EQBand` in `EQGraph.swift` holds the frequency, gain and Q ranges, deduced from recorded values and confirmed by measuring. The graph works from the controls' positions and not from the pedal's text, so that it follows the mouse at once. The low cut goes from 20 Hz to 5 kHz and the high cut from 20 Hz to 20 kHz (measured later, in `Typed.swift`); they have no point on the graph.
- The compressor's VU needle is decoration, by the owner's choice: only its light follows the compressor. The compressor's, input 1's and master's meters read 0 with a signal going through, and the needle doesn't move in the official app either. `oxcheck --meters --on` repeats that test.
- The desk has no level indicators because the pedal gives no levels. On 2026-12-26 every meter in its tree (22 on the internal mixer, 4740, and 21 on 4718; the AUX buses included) read exactly 0.0 for 45 s, without even a noise floor. Their `enabled` is already true and read-only. The paths LUNA uses for metering (`/MeterPulse`, `/engine/meters`, `meter_values`) don't exist on the pedal, and its USB has only serial and MIDI, no audio. LUNA's engine, which looks like the same one, has a start-up option `meter_support`; it's probably off in the pedal's firmware, but that's a guess. After a firmware update, read the meters again before trying anything else. Measuring the output through an audio interface was turned down by the owner.
- Knob and fader dragging uses a native `NSView` (`DragSurface` in `Knob.swift`), because SwiftUI's `DragGesture` was unreliable here.
- The window has a hidden title bar that still takes clicks along the top, so interactive controls must sit below it.
- Ids in the preset list must be unique across banks, since the same preset appears in several.
