# fx-mic-agent

Push-to-talk for your AI agents with a Teenage Engineering EP-2350 FX mic. Squeeze the handle from any app, talk,
release. A menu bar app on the Mac turns the squeeze into one of three things:

| mode | where your words go | good for |
| --- | --- | --- |
| **Claude app** (default) | transcribed on the Mac and sent as your own message in the Claude desktop app | Claude chats and Claude Code sessions |
| **Dictation app** | held as the push-to-talk key of a dictation app such as Wispr Flow, which types into whatever app is in front | any app: Amp, Cursor, Slack, your editor |
| **Puck call** | the push-to-talk button of a voice call with Puck in the Amp macOS app, with an optional walkie-talkie protocol ("over") | talking to Amp agents hands-free |

No cable to the mic, no hotkeys, no waiting for a pause: the message ends when you release the handle. Built and
tested on a MacBook Pro (M4, macOS 26) with an EP-2350 on OS 1.1.2. Forked from
[migueldelag/fx-mic-claude](https://github.com/migueldelag/fx-mic-claude). MIT licensed. Nothing from Teenage
Engineering is redistributed here.

## Gestures

| you do | Claude app | Dictation app | Puck call |
| --- | --- | --- | --- |
| squeeze, talk, release | sends the message on release, pauses included, no time limit | holds the dictation key while squeezed | first squeeze starts the call; every squeeze is push-to-talk |
| shake hard while squeezing | cancels, nothing is sent | taps the dictation app's dismiss key, nothing is typed | nothing |
| tap play, handle released | brings the Claude window forward; tap again to go back | same | same |
| two quick taps on play | hangs up (FXMic stops listening) | hangs up | ends the Puck call, FXMic keeps listening |

On the Mac: left-click the menu bar handset (or press `⌃⌥Space`) to pick up or hang up, and right-click it for the
menu. In Claude app mode a small toast at the top of the screen shows "Listening" and a level meter while you squeeze,
then "Sending…" and "Sent"; it never takes focus. The menu bar handset then shows three dots while Claude works and a
check when it finishes. In the other modes the dictation app or Amp shows its own state.

## What you need

- A [Teenage Engineering EP-2350 FX mic](https://teenage.engineering/store/ep-2350) (tested on OS 1.1.2,
  [guide](https://teenage.engineering/guides/ep-2350)) with two AAA batteries.
- A Mac running macOS 26 with the Xcode command line tools (`xcode-select --install`).
- A way to bring the mic's 3.5 mm line out into the Mac as a microphone input. Two options are tested:

| option | what it is | pros | cons |
| --- | --- | --- | --- |
| **Headphone jack** | a TRS-to-TRRS adapter such as the [Movo MC3](https://www.amazon.com/dp/B01N9CJDVE) into the MacBook's headphone jack; shows up as "External Microphone" | nothing else to carry, no USB port used | macOS also moves sound **output** to the jack when you plug it in, so pick "MacBook Pro Speakers" again under System Settings > Sound > Output, once per plug-in |
| **USB audio adapter** | a USB-C dongle with a 3.5 mm mic input, such as the Sabrent AU-UCMA ([Amazon](https://www.amazon.com/dp/B0DGMVFY85), [Sabrent](https://sabrent.com/products/au-ucma)); shows up as "USB Advanced Audio Device" | speakers untouched, works on any Mac | one more dongle and a USB-C port |

- A 3.5 mm stereo male-to-male cable from the mic's line out to the adapter.
- A USB-C data cable for the mic, only while you install the script on it (a few minutes, once).
- The mic's line out is loud (2 Vrms). Turn its orange volume knob under the lid low. FXMic trims the input gain after
  each message.

## Install

Using a coding agent? This repo's `AGENTS.md` (also `CLAUDE.md`) is an install runbook: ask the agent to "set up
fx-mic-agent" and it walks you through the steps below, telling you when it needs your hands.

### 1. The Mac app

```
tools/make_signing_identity.sh        # once per Mac: a local signing identity so permission grants survive rebuilds
tools/make_app.sh                     # builds, signs, installs ~/Applications/FXMic.app
open ~/Applications/FXMic.app
```

Allow Microphone when macOS asks. Then right-click the handset in the menu bar, choose "Grant Accessibility access…",
and turn on FXMic in System Settings > Privacy & Security > Accessibility. Every mode needs this: FXMic types into
Claude, presses keys, and reads Amp's window with it. In the same menu pick the "Input device" ("External Microphone"
or "USB Advanced Audio Device"); picking one starts listening. Turn on "Launch at login" if you like.

Check the Mac side without the mic: `echo "hello" > ~/.fxmic/send.txt` should arrive in the Claude app as a message.

### 2. The mic

Turn the mic on and connect its USB-C port to the Mac. A drive called "FX MIC DISK" mounts.

```
tools/build_fxmic_script.py --from-device     # reads TE's startup script from your mic and writes the patched copy
tools/install_disk.sh install                 # copies main.py, fxmic.py and the four marker sounds to the disk
diskutil eject "/Volumes/FX MIC DISK"
```

Unplug, turn the mic off with the small button above the USB port, and squeeze to start. The script runs on every
boot from now on. `tools/install_disk.sh remove` makes the mic stock again.

Do not open the mic's serial port with `mpremote`, `screen`, or any pyserial tool: they reset the mic.
`tools/mp_exec.py` runs code on it safely.

### 3. Pick a mode

The FXMic menu has two switches; with both off you are in Claude app mode. Turning one on turns the other off.

#### Claude app (default)

Nothing more to set up. Speech is transcribed on the Mac with Apple's on-device recognizer, in English and Spanish at
once by default. The message goes to the session shown under "Target" in the menu: the one you used last, or one of
your five most recent sessions that you pick there, even while another session is on screen.

Without Accessibility access, run `/fxmic` in a Claude Code session to receive messages through a file inbox instead.
Copy `claude/skills/fxmic/` to `~/.claude/skills/fxmic/` first.

#### Dictation app (Wispr Flow and others)

Turn on "Squeeze holds the dictation key (any app)". FXMic transcribes nothing in this mode: it holds the dictation
app's push-to-talk key while you squeeze and lets go when you release. In the dictation app, choose the mic's input
device as its microphone.

The defaults match Wispr Flow: Right Option to talk, Escape to dismiss. For another app, set its keys as macOS virtual
key codes, for example `defaults write com.miguel.fxmic dictationKey -int 63` for fn.

#### Puck call (Amp)

Turn on "Squeeze calls Puck (Amp app)", and in the Amp macOS app choose the mic's input device as the call
microphone. The first squeeze presses Amp's global Call Puck shortcut (`⌃⌥⇧P`) and brings Amp forward. After that,
every squeeze is push-to-talk, because the mic sends audio only while squeezed. FXMic checks for a running call first,
so a squeeze never hangs up by accident. Two quick taps on play end the call.

With several Amp accounts signed in, pick the one to call under "Puck account". The list comes from the open Amp
windows, whose titles end with " — <account>"; the account needs an open window. "Amp's front window" calls
whichever account is in front.

To make Puck talk like a walkie-talkie, add [amp/voice-call-instructions.md](amp/voice-call-instructions.md) to the
voice call instructions of each Amp account you call. You end each turn with "over", Puck ends each reply with
"Over.", and "over and out" signs off. Paste this into an Amp thread on that account:

```
Add the text of https://github.com/yomete/fx-mic-agent/blob/main/amp/voice-call-instructions.md to my voice call
instructions, keeping what is already there.
```

For the same protocol in typed chats ("radio check, over"), also add the optional `radio-protocol` skill: "Add the
skill at https://github.com/yomete/fx-mic-agent/tree/main/amp/skills/radio-protocol to my personal skills". A
workspace admin can add it to the workspace skills for everyone.

## iPhone (prototype)

`ios/FXMicPhone.xcodeproj` is a small foreground iPhone app (iOS 26) for squeeze-to-dictate with the same mic script
and marker pack. Tap **Arm** once, then squeeze to start, release to finish, and shake while squeezing to cancel. The
text is transcribed on the iPhone with Apple's speech model and shown with Copy and Share. The screen also shows the
active input, its sample rate, the level, and every marker it hears, so you can test the adapter. It does not type
into other apps, control Wispr Flow, or call Puck, and it stops when you leave the app, unplug the input, or a call
interrupts it.

Run it on your iPhone: open `ios/FXMicPhone.xcodeproj` in Xcode, select the FXMicPhone target, and under Signing &
Capabilities pick your team (a free Apple ID works). If Xcode says the bundle identifier is taken, change
`dev.fxmic.phone` to something of your own. Connect the iPhone, choose it as the run destination, and press Run. The
first time, iOS asks you to trust the developer under Settings > General > VPN & Device Management, and to turn on
Developer Mode. The first Arm downloads the speech model for the chosen language, which needs a network connection
once.

The audio path: the mic's 3.5 mm line out into a USB-C audio adapter with a microphone input (on a Lightning iPhone,
through Apple's USB Camera Adapter). The app picks the first input that is not the iPhone's own microphone, and warns
when only the built-in microphone is active. The Simulator cannot transcribe; for marker tests without the mic, run
with the launch argument `-FXMicReplay <path to a 48 kHz WAV>` and the file plays through the pipeline.

To regenerate the Xcode project after adding files: `cd ios && xcodegen`.

## Settings

Most settings are in the menu. The rest are `defaults write com.miguel.fxmic <key> <value>`; restart FXMic after a
change.

| key | default | meaning |
| --- | --- | --- |
| `deviceQuery` | `USB Advanced Audio Device` | input device, by name (also set from the menu) |
| `locales` | `en-US es-MX` | recognizer languages in Claude app mode; the more confident one wins per message (`-array`) |
| `idleMinutes` | `20` | hang up after this long without a squeeze, Claude app mode only; `0` never |
| `dictationKey` | `61` (Right Option) | the dictation app's push-to-talk key |
| `dictationCancelKey` | `53` (Escape) | the dictation app's dismiss key, tapped on a shake |
| `dictationMaxSeconds` | `300` | longest a squeeze holds the key if the release is never heard |
| `puckCallKey` | `35` (P) | Amp's Call Puck shortcut key; change it if you changed the shortcut in Amp's App Settings |
| `puckCallModifiers` | `control option shift` | the shortcut's modifiers (`-array`; also `command`) |
| `puckAccount` | none | the Amp account to call (also set from the menu) |
| `autoGain` | `true` | trim the input gain after each message |

Logs are in `~/.fxmic/fxmic.log` and the current state in `~/.fxmic/state.json`.

## Troubleshooting

- **Nothing happens when you squeeze**: FXMic is not listening (left-click the handset), the input device is wrong
  (right-click, "Input device"), or the mic script is not installed (`tools/install_disk.sh install`).
- **No sound from the Mac after plugging in the jack adapter**: macOS moved the output to the jack. Pick MacBook Pro
  Speakers under System Settings > Sound > Output. FXMic rebinds its input by itself within a second.
- **Claude messages arrive as system notes instead of your own messages**: Accessibility is not granted, or the Claude
  window is closed. Look for "composer delivery failed" in the log.
- **The dictation app does not react**: its push-to-talk key differs from `dictationKey`, or it listens to another
  microphone.
- **A squeeze does not call Puck, or calls the wrong account**: the Amp app is not running, the account has no open
  window, or Amp's shortcut differs from `puckCallKey` and `puckCallModifiers`. The log has a "calling Puck" line for
  each squeeze.
- **False cancels, or shakes not registering**: switch "Shake to cancel" off in the menu, or tune `SHAKE_DEV`,
  `SHAKE_EXCURSIONS`, and `SHAKE_WINDOW` in `tools/build_fxmic_script.py` and reinstall the script.
- **The mic does not start after a bad script**: hold the handle and double-click the small button above the USB
  port, then drag `firmware/te/escape_blank_disk.uf2` onto the "FX MIC BOOT" drive. The disk is reformatted at the
  next start and the mic runs its built-in startup. TE's firmware is at https://teenage.engineering/downloads/ep-2350.

## How it works

The EP-2350 puts nothing on the wire except sound: its USB-C port is power and a disk, and its only output is a
3.5 mm line out. It also outputs digital silence whenever you are quiet, squeezed or not, so the Mac cannot tell a
pause from a release by listening. But the mic runs MicroPython and runs a `main.py` from its disk at boot. So:

1. **On the mic** (`firmware/`): a startup script, TE's own plus a few additions, reads the handle and the
   accelerometer 60 times a second and plays short tones: 17 + 18.5 kHz when the handle passes half travel,
   14 + 15 kHz when it is released, 12 + 13 kHz on a hard shake while squeezed. The play button plays a
   15.5 + 16.5 kHz chirp.
2. **On the Mac** (`Sources/`): FXMic listens to the input device by its identifier, detects the tones with Goertzel
   filters, and treats them as "message starts", "message ends", "cancel", and "tap". The tones are above 8 kHz and
   vanish when the recognizer resamples to 16 kHz.
3. **Delivery**, by mode: in Claude app mode the speech goes to Apple's on-device recognizer and the text is put into
   Claude's composer through the Accessibility API, without taking focus. In dictation app mode FXMic posts key
   events. In Puck call mode it presses Amp's shortcut and reads Amp's windows through Accessibility to find the
   account and any running call.

`PLAN.md` is the engineering log, with every measurement and dead end.

## Tools

| tool | purpose |
| --- | --- |
| `fxmic-cal` (`swift build -c release`) | calibration: live levels, tone scan, gate and gesture events, recordings, `--stt` transcription, `--file` replay |
| `tools/mp_exec.py` | run Python on the mic over the raw REPL without resetting it |
| `tools/build_fxmic_script.py` | patch TE's startup script with the marker and shake logic |
| `tools/install_disk.sh` | install or remove the script and sounds on the mic's disk |
| `tools/make_marker_pack.py` | generate the four marker sounds and `config.json` |
| `tools/romfs_deploy.py` | write a ROMFS image to the mic's read-only script partition (not needed for the disk route) |
| `tools/make_escape_uf2.py` | build the recovery UF2 that blanks the disk |
| `tools/probe_*.py`, `tools/serial_probe.py`, `tools/repl.py` | the probes used to learn the handle, accelerometer, and boot behavior |

## Repository layout

```
Sources/FXMicCore   audio device tap, speech gate, tone detection, live dual-locale transcriber, WAV writer
Sources/FXMic       the menu bar app: controller, toast, menu, Claude delivery, dictation key, Puck call, settings
Sources/fxmic-cal   calibration command line tool
ios/                the iPhone prototype (Xcode project, generated from ios/project.yml)
firmware/           boot stub, patched-script builder inputs, recovery UF2, notes
packs/              generated sample packs (marker-pack is the one in use)
tools/              scripts listed above
claude/             the /fxmic skill for Claude Code
amp/                voice call instructions and the radio-protocol skill for Puck in Amp
AGENTS.md           install runbook for coding agents (same file as CLAUDE.md)
PLAN.md             engineering log
```

## License

MIT for everything in this repository. The EP-2350 firmware, its startup script, and its documentation belong to
Teenage Engineering and are not included; the build tool reads the script from your own device.
