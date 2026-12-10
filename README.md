# Notch

A personal smart notch for macOS: an always-there surface at the top of the screen that will connect to Orbit (capture, today's quests) and evolve (quick logs, glanceable stats).

Status: the window, hover/expand, hotkey and the **System** tab work. The Orbit and evolve tabs are placeholders until their endpoints are exposed.

## Run

Requires macOS 14+ and Swift 6 (Command Line Tools is enough, no Xcode needed).

```sh
scripts/run.sh          # debug build, bundle into build/Notch.app, relaunch
scripts/bundle.sh       # release build into build/Notch.app
```

Quit from the capsule icon in the menu bar.

## Interaction

| Action | Result |
|---|---|
| Hover the notch | Opens after ~120 ms |
| Click the notch | Opens immediately |
| Move the cursor away | Closes, unless opened by hotkey or you've clicked into a text field |
| ⌃⌥Space | Toggles, and puts the caret in the current tab's text input (Capture or Notes) |
| Esc or click outside | Closes |

On a Mac without a notch (or on an external display), it draws a notch-sized pill at the top center.

## Notes tab

One rough note, saved as plain text to `~/Library/Application Support/Notch/note.md`. It saves 0.5 s after typing stops, when the notch closes, and on quit. The editor is a native `NSTextView` that fills the box, so a click anywhere places the caret. ⌘A/C/V/X/Z and ⇧⌘Z work even though the app has no menu bar (`NotchPanel.performKeyEquivalent`).

## System tab

Inspired by [Stats](https://github.com/exelban/stats) (MIT); no root or private APIs.

- CPU, memory (colored by memory pressure) and network sparklines, about 2 minutes of history
- Battery: percent, time left or to full, cycle count, health
- Top CPU processes and listening TCP ports, with a two-click kill (SIGTERM). Click a port to open `http://localhost:<port>`. Ports at 49152 and above and macOS daemons (AirPlay's ControlCenter on :5000/:7000, rapportd) are hidden. A globe icon marks ports open on all interfaces.
- Wi-Fi strength, the current audio output and connected Bluetooth devices. macOS asks for Bluetooth permission the first time. The Wi-Fi network name is hidden unless the app has Location permission, which it doesn't ask for.

Efficiency: CPU, memory and network are sampled every 2 s (a few syscalls). `ps`, `lsof`, Wi-Fi, Bluetooth, audio and battery are read every 3 s, and only while the System tab is open. Timers have 25% tolerance so macOS can coalesce wake-ups.

## Motion

Opening and closing use springs with a little bounce (`spring(duration: 0.5, bounce: 0.28)` to open, `0.4 / 0.12` to close). Springs keep their velocity when retargeted, so hovering in and out mid-animation never jumps. Content is clipped to the growing shape, fades in a beat later with a short unblur, and leaves almost instantly on close.

## Mic and camera glow

While the microphone or camera is in use, the closed notch widens slightly (a 22pt wing each side, since pixels behind the physical cutout don't exist) and shows tiny glowing dots in the right wing, where macOS puts its own indicator: amber for the mic, mint for the camera, both side by side when both are on. Otherwise it stays pure black. Open, a faint hue rises behind the content (camera wins when both are on, as in Apple's indicator), with a thin accent outline, and the header names the apps ("Mic · Zoom, Slack").

Colors are picked in OKLCH so mic and camera have the same perceived lightness, with low chroma for a black surface: accents `#F7AC54` / `#68D89C` (L 0.80, C 0.135) and the open-state hues `#723E14` / `#125C3A` (L 0.42, C 0.09). They live in `SensorPalette` in `SensorMonitor.swift`.

- Mic attribution uses Core Audio process objects (macOS 14.2+), with no private APIs. Helper processes are mapped to their parent app, and Siri's always-on listening is ignored.
- The camera shows "Camera in use" without an app name: macOS has no public API for that, and the app doesn't guess.
- It's event-driven through Core Audio and CoreMediaIO property listeners, so there's no polling. The glow is static (no endless pulse), so it costs nothing during long calls.

## Layout

| File | Role |
|---|---|
| `NotchGeometry.swift` | Measures the physical notch (`safeAreaInsets.top`, gap between `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`) |
| `NotchPanel.swift` | Borderless, non-activating `NSPanel` above the menu bar, on all Spaces and over full-screen apps |
| `NotchController.swift` | Hover/click/hotkey/Esc logic; toggles click-through so the menu bar stays usable |
| `NotchView.swift`, `NotchShape.swift` | SwiftUI: a fixed-size canvas where only the notch shape animates |
| `System/` | Readers (CPU, memory, network, battery, processes, ports, Wi-Fi, Bluetooth, audio), the two-tier `SystemMonitor`, and the tab UI |
| `HotKey.swift` | Global hotkey via Carbon (needs no Accessibility permission) |

No private APIs are used. The geometry and "fixed canvas, animated shape" ideas come from [supreme-notch](https://github.com/max-hunts/supreme-notch) (MIT).

## Next

1. Orbit: `POST` a save from the Capture tab, with an offline queue.
2. Orbit: today's quests with tick-off.
3. evolve: a glance tile and one-tap logs.
4. Tokens per device stored in Keychain.
