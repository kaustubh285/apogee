# Notch

A personal launcher and smart notch for macOS. **⌥Space** opens a Spotlight-style launcher (apps, math, currency, time zones and snippets). The notch at the top of the screen is an always-there surface with tabs: **Orbit** (capture on top with a paste-from-clipboard button, today's quests below), **Notes**, **Audio** and **System**. evolve integration is parked for now.

Status: the launcher does app search and quick answers. In the notch, everything works except the Orbit tab, which is a placeholder until Orbit's endpoints are exposed.

## Run

Requires macOS 14+ and Swift 6 (Command Line Tools is enough, no Xcode needed).

```sh
scripts/run.sh          # debug build, bundle into build/Notch.app, relaunch
scripts/bundle.sh       # release build into build/Notch.app
scripts/test.sh         # unit tests (Swift Testing; works with Command Line Tools only)
```

Quit from the capsule icon in the menu bar.

## Interaction

| Action | Result |
|---|---|
| Hover the notch | The glance opens after ~120 ms: a header (mic and camera users, or the date, plus battery) and one row of CPU, memory and network |
| Click the notch or the glance | The full tabbed panel (Orbit, Notes, Audio, System) opens immediately. It goes away once those become launcher commands |
| Move the cursor away | Closes, unless opened by hotkey or you've clicked into a text field |
| ⌥Space | Toggles the launcher (see below) |
| Menu bar item, Open Notch | Opens the notch pinned, with the caret in the current tab's text input |
| Esc or click outside | Closes |

On a Mac without a notch (or on an external display), it draws a notch-sized pill at the top center.

## First run

On the first launch the notch pulses once and a small card appears: "Notch is running", with ⌥Space, Hover and Type. ↵, Esc or a click dismisses it. It shows once (a `welcomeShown` flag in the app's UserDefaults); the menu bar item **Show Welcome** reopens it. To see it again from scratch: `defaults delete dev.kd.notch welcomeShown`.

## Launcher

⌥Space opens a centered search panel on the screen the cursor is on. For now it launches apps: type a few letters, ↵ opens, ⌘↵ reveals in Finder, ↑↓ move, Esc (or a click elsewhere, or ⌥Space again) closes. The app list is rebuilt in the background each time the panel opens. Matching is prefix, then word starts (`vsc`), then subsequence, ranked by launch count. The empty query shows the 8 most-launched apps. Launch counts (not queries) are kept in `~/Library/Application Support/Notch/launch-counts.json`.

Snippets: `~/Library/Application Support/Notch/snippets.json` maps a trigger to text (created with two examples on first run, re-read each time the panel opens). Typing an exact trigger, such as `kdw`, shows the snippet: ↵ copies it, ⌥↵ pastes it into the app you came from. `{date}` and `{time}` expand when you use it. Manage them from the launcher: `snip add kdw https://your-link` adds one (or copy something, type `snip add kdw` and press ↵ to use the clipboard, which is read only at that moment), `snip remove kdw` removes one, `snip` lists them all, and `snip edit` opens the JSON file (the way to write multi-line snippets). Triggers match exactly and win over apps, so keep them short and unlike app names, or prefix them (`;kdw`). The first ⌥↵ asks for Accessibility permission (to send ⌘V), once; without it the text is still copied, so you can paste yourself. Nothing watches your keystrokes.

Commands (the Audio, System and Notes tabs, as typed commands; the tabs still exist in the notch for now):

| Type | You get |
|---|---|
| `vol`, `vol 40` | A volume slider row. ← → adjust by 5, drag it, or ↵ to set the typed number (plain `vol`: ↵ mutes) |
| `mute` | Mutes or unmutes the current output |
| `out`, `in` (also `mic`) | Output or input devices; ↵ switches. A name after it filters, e.g. `out airpods` |
| `bt` (also `headphones`, `airpods`) | Paired headphones with battery and a Connect or Disconnect button; ↵ toggles |
| `sys` (also `cpu`) | CPU, memory, network and battery readouts, plus the top 3 processes |
| `ports` | Listening TCP ports. ↵ opens `http://localhost:<port>`, ⌘↵ quits the process |
| `kill <name>` | Matching processes. ↵ arms (row turns red, "Press ↵ again to quit"), a second ↵ within 3 s sends SIGTERM. Only if the PID still belongs to the process that was listed |
| `note`, `note <text>` | `note` shows the scratch note and opens it in your text editor; `note <text>` appends a line |

`notes` and `system` are left alone on purpose, so they still launch the Notes and System Settings apps.

Quick answers show as a large card above the apps. ↵ copies the value, the chip flips to "✓ Copied" for about 0.6 s, then the panel closes. When nothing matches, the web search row (`webSearchURL` in settings) is offered instead. A footer shows the keys for the selected row.

Reopening the launcher within 90 seconds (`rememberQuerySeconds`, 0 turns it off) brings back the last query, selected so typing replaces it. It is kept after dismissing the panel or copying a quick answer, and dropped after launching an app or a web search. It lives in memory only and is never written to disk.

| Type | You get |
|---|---|
| `12*(3+4)`, `20% of 150`, `100 + 10%`, `2^10`, `sqrt(144)`, `1,000 * 2` | The result. Hand-written parser, no `NSExpression` |
| `100 usd to gbp`, `50 eur in inr`, `$20 to eur`, `100 usd` (to your home currency) | The converted amount, the rate and the rate date |
| `time tokyo`, `time in new york`, `time tokyo, sf`, `time` | Local time, day offset, gap from your home city |

Currency rates come from [ExchangeRate-API](https://www.exchangerate-api.com)'s free open endpoint (no key, one request per day at most, 3 second timeout, only when the panel opens). They are cached in `rates.json`, so conversions work offline and show the rate date.

`~/Library/Application Support/Notch/settings.json` is created on first run and re-read each time the panel opens:

```json
{ "homeCurrency": "GBP", "homeTimeZone": "Europe/London", "cityAliases": { "work": "Asia/Singapore" },
  "webSearchURL": "https://www.google.com/search?q=%s", "rememberQuerySeconds": 90 }
```

Search code lives in `Sources/NotchCore` and is unit tested with `scripts/test.sh`.

## Orbit tab

The capture field has a paste button next to it. The clipboard is read only when you click it, never in the background; a copied link wins over plain text.

## Audio tab

- Volume slider and mute for the current output (Core Audio virtual main volume, event-driven). Outputs without a mute control (many Bluetooth headsets) mute by dropping to 0 and restore the previous level on unmute.
- Output and input lists: click to switch the system default.
- Paired Bluetooth headphones with Connect / Disconnect (IOBluetooth `openConnection`, as `blueutil --connect` does) and battery where macOS reports it (`system_profiler -json SPBluetoothDataType`: AirPods left/right/case, or a single level). Headphones and battery refresh every 30 s, only while the tab is open.
- Not included: AirPods noise control, low-latency mode, heart rate and ear detection. They need Apple's private accessory protocol, which is fragile across macOS updates; noise control is in Control Center.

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
| `Launcher/` | `LauncherPanel` (centered, non-activating), `LauncherView` (SwiftUI) and `LauncherController` (keys, screen choice, dismissal) |
| `Sources/NotchCore/` | UI-free library: search providers, `SearchViewModel`, app index, fuzzy match, launch counts. Unit tested |
| `Services/` | `Services`, the shared monitors and stores used by both the launcher and the notch |
| `NotchGeometry.swift` | Measures the physical notch (`safeAreaInsets.top`, gap between `auxiliaryTopLeftArea`/`auxiliaryTopRightArea`) |
| `NotchPanel.swift` | Borderless, non-activating `NSPanel` above the menu bar, on all Spaces and over full-screen apps |
| `NotchController.swift` | Hover/click/hotkey/Esc logic; toggles click-through so the menu bar stays usable |
| `NotchView.swift`, `NotchShape.swift` | SwiftUI: a fixed-size canvas where only the notch shape animates |
| `Audio/` | `AudioController` (devices, volume, headphones, battery) and the tab UI |
| `System/` | Readers (CPU, memory, network, battery, processes, ports, Wi-Fi, Bluetooth, audio), the two-tier `SystemMonitor`, and the tab UI |
| `HotKey.swift` | Global hotkey via Carbon (needs no Accessibility permission) |

No private APIs are used. The geometry and "fixed canvas, animated shape" ideas come from [supreme-notch](https://github.com/max-hunts/supreme-notch) (MIT).

## Next

1. Orbit: `POST` a save from the Capture tab, with an offline queue.
2. Orbit: today's quests with tick-off.
3. evolve: a glance tile and one-tap logs.
4. Tokens per device stored in Keychain.
