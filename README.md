# Apogee

A personal launcher for macOS, with a small ambient notch. (It was called Notch until Dec 21, 2026; its data folder is moved over on first launch.) **⌥Space** opens a Spotlight-style launcher: apps, math, currency, time zones, snippets, and typed commands for audio and system info. The notch at the top of the screen stays on as a status strip: mic and camera dots, and a hover glance.

## Run

Requires macOS 14+ and Swift 6 (Command Line Tools is enough, no Xcode needed).

```sh
scripts/run.sh          # debug build, bundle into build/Apogee.app, relaunch
scripts/bundle.sh       # release build into build/Apogee.app
scripts/make-icon.swift # redraws Resources/AppIcon.icns (an orbit with a bright point at its highest spot)
scripts/test.sh         # unit tests (Swift Testing; works with Command Line Tools only)
```

```sh
scripts/make-signing-identity.sh   # once: a local certificate so Bluetooth and Accessibility grants survive rebuilds
scripts/install.sh                 # release build into ~/Applications/Apogee.app and launch it
```

`run.sh` and `bundle.sh` sign with that certificate when it exists (it lives in its own keychain, `notch-signing.keychain-db`, with an empty password; your login keychain is not touched) and fall back to an ad-hoc signature otherwise. Grant permissions once to the installed copy.

Menu bar icon: Open Launcher, Settings… (⌘,), Show Welcome, **Launch at Login** (checked when on; uses `SMAppService`, so it appears under System Settings, General, Login Items) and Quit. Launch at login points at the app's current path, so turn it on from `~/Applications/Apogee.app`, not the build folder.

## Interaction

| Action | Result |
|---|---|
| ⌥Space | Toggles the launcher |
| Hover the notch | The glance opens after ~120 ms: a header (mic and camera users, or the date, plus battery) and one row of CPU, memory and network |
| Click the notch or the glance | Opens the launcher |
| Move the cursor away, or click elsewhere | Closes the glance |

On a Mac without a notch (or on an external display), it draws a notch-sized pill at the top center. 

On the first launch the notch pulses once and a small card appears (⌥Space, Hover, Type). ↵, Esc or a click dismisses it. It shows once (a `welcomeShown` flag in UserDefaults); **Show Welcome** reopens it, and `defaults delete dev.kd.apogee welcomeShown` resets it.

## Launcher

⌥Space opens a centered panel on the screen the cursor is on. ↑↓ move, ↵ runs, ⌘↵ runs the secondary action (reveal in Finder), ⌥↵ the alternate (paste a snippet), Esc, a click elsewhere or ⌥Space again closes. A footer shows the keys for the selected row. Results are, in order: snippets, quicklinks, commands, math, units, dates, currency, time, apps, System Settings panes, notes, and a web search when nothing matched.

**Apps.** Type a few letters, ↵ opens. Matching is prefix, then word starts (`vsc`), then subsequence, ranked by launch count. The empty query shows the 8 most-launched apps. The app list is rebuilt in the background each time the panel opens. Launch counts (not queries) are kept in `~/Library/Application Support/Apogee/launch-counts.json`.

**Quick answers** show as a large card; ↵ copies the value, the chip flips to "✓ Copied" for about 0.6 s, then the panel closes.

| Type | You get |
|---|---|
| `12*(3+4)`, `20% of 150`, `100 + 10%`, `2^10`, `sqrt(144)`, `1,000 * 2` | The result. Hand-written parser, no `NSExpression` |
| `5 km in miles`, `72 f to c`, `10 lb to kg`, `1 gib to mb`, `5 km` | Unit conversions: length, mass, volume, speed, temperature, data, time. With no target, `5 km` goes to the matching US unit (and back). Time and data need a target (`90 min to h`) |
| `dec 25`, `jan 1 2026`, `in 3 weeks`, `2 months ago`, `10 days from now` | Date math. A bare date shows the days until it (or ago, if it is past); without a year it is the next one. Dates are `dec 25`, `25 dec`, `12/25/2026` (US order) or `2026-12-25`. A bare `12/25` stays a calculation. The offsets show the date they land on |
| `100 usd to gbp`, `50 eur in inr`, `$20 to eur`, `100 usd` (to your home currency) | The converted amount, the rate and the rate date |
| `time tokyo`, `time in new york`, `time tokyo, sf`, `time` | Local time, day offset, gap from your home city |

Currency rates come from [ExchangeRate-API](https://www.exchangerate-api.com)'s free open endpoint (no key, daily rates, 3 second timeout, only when the panel opens). They refresh when over a day old or when the provider has published new ones, are cached in `rates.json`, and show the rate date. Conversions work offline.

**Commands.**

| Type | You get |
|---|---|
| `vol`, `vol 40` | A volume slider row. ← → adjust by 5, drag it, or ↵ to set the typed number (plain `vol`: ↵ mutes) |
| `mute` | Mutes or unmutes the current output |
| `out`, `in` (also `mic`) | Output or input devices; ↵ switches. A name after it filters, e.g. `out airpods` |
| `bt` (also `headphones`, `airpods`) | Paired headphones with battery and a Connect or Disconnect button; ↵ toggles |
| `sys` (also `cpu`) | CPU, memory, network and battery readouts, plus the top 3 processes |
| `ports` | Listening TCP ports. ↵ opens `http://localhost:<port>`, ⌘↵ quits the process |
| `kill <name>` | Matching processes. ↵ arms (row turns red, "Press ↵ again to quit"), a second ↵ within 3 s sends SIGTERM, only if the PID still belongs to the process that was listed |

- Outputs without a mute control (many Bluetooth headsets) mute by dropping to 0 and restore the previous level on unmute.
- Bluetooth: connect and disconnect use IOBluetooth (as `blueutil` does); battery comes from `system_profiler -json SPBluetoothDataType` (AirPods left/right/case, or a single level) and is read when `bt` is typed. macOS asks for Bluetooth permission the first time. AirPods noise control and similar need Apple's private accessory protocol, so they are not included.
- `ports` lists TCP listeners owned by the current user. Ports at 49152 and above and macOS daemons (AirPlay's ControlCenter on :5000/:7000, rapportd) are hidden. A globe icon marks ports open on all interfaces.
- The process and port lists come from `ps` and `lsof`, loaded in the background when you type the command, so rows fill in a moment later.
- `notes` and `system` are deliberately not commands, so they still launch the Notes and System Settings apps.

**System Settings.** Type the name of a pane, or a word for it, and ↵ opens it directly: `wifi`, `bluetooth`, `sound`, `dock`, `battery`, `dark mode`, `login items`, `update`, `storage`, `keyboard`, and the privacy lists (`microphone`, `camera`, `accessibility`, `screen recording`, `full disk`). Matching is on word starts only, and at least two letters, so it stays out of the way of app names. Apps rank first. These use `x-apple.systempreferences:` links, which macOS can change between versions; a link it does not know just opens System Settings. `system settings` itself still launches the app.

**Notes.** There is no notes window and no editor. Notes are plain `.md` files you capture and find from the launcher.

- **Save:** `n pick up the lab results Friday` and ↵ saves a new note (`note` works too) and closes the panel. Any similar notes already saved show underneath, so a repeat is easy to spot. A note is named like `2026-12-24 0930 pick up the lab results Friday.md` and holds the text you typed.
- **Find:** type any words from a note (three letters or more) and it shows as a row: the first line as the title, an excerpt around your words, and the date. Every word is matched as a word start, so `lab res` finds "lab results". ↵ copies the whole note, ⌘↵ opens it in your editor, ⌥↵ pastes it into the app you came from. Apps always rank above notes, and the web search row steps aside when a note matches.
- **Recent:** `n` alone lists your five latest notes.
- **Pinned:** pinned notes lead the empty launcher, above your most-launched apps (up to three, so the apps stay in view). `n pin` lists recent notes and `n pin words` matching ones: ↵ pins or unpins. ⌘↵ on a new note (`n …`) saves and pins it in one go. Pinned notes show a filled pin icon wherever they appear. Pins are a list of file paths in `pinned-notes.json`; a pinned note that is deleted or moved just stops showing.
- **Fast on any size:** nothing reads your notes while you type. The text lives in an SQLite full-text index (the SQLite that ships with macOS) in the data folder, `notes-index.sqlite`, which is brought up to date in the background each time the launcher opens: only notes whose size or date changed are read again. A search takes well under a millisecond, and a new note is searchable at once. Notes over 5 MB are skipped, and it stops at 20,000 files. The index can be deleted at any time; it is rebuilt.
- **Your files stay yours:** the default folder is `~/Library/Application Support/Apogee/Notes/`, but Settings can point at any folder of `.md` and `.txt` files, such as an Obsidian vault (subfolders included, hidden files skipped). Apogee only adds new files there, never edits or deletes yours. They are ordinary files, so `grep`, `rg` and any editor work on them.

**Snippets.** `~/Library/Application Support/Apogee/snippets.json` maps a trigger to text (created with two examples on first run, re-read each time the panel opens). Typing an exact trigger, such as `kdw`, shows the snippet: ↵ copies it, ⌥↵ pastes it into the app you came from. `{date}` and `{time}` expand when you use it. Triggers match exactly and win over apps, so keep them short and unlike app names, or prefix them (`;kdw`).

- `snip add kdw https://your-link` adds one. Copy something and type `snip add kdw` to use the clipboard, which is read only when you press ↵.
- `snip remove kdw` removes one (↵ on the row; nothing is deleted before that), `snip` lists them all, and `snip edit` opens the JSON file (the way to write multi-line snippets).
- The first ⌥↵ asks for Accessibility permission, once, to send ⌘V. Without it the text is still copied, so you can paste yourself. Nothing watches your keystrokes.

**Quicklinks.** `~/Library/Application Support/Apogee/links.json` maps a trigger to a web address (seeded with `gh`, `cal` and `yt`). An exact trigger shows the link: ↵ opens it, ⌘↵ copies the address. A URL containing `%s` takes a search, so `yt lofi beats` opens YouTube results for it. `link add docs developer.apple.com` adds one (a missing `https://` is filled in, and only web addresses are accepted), `link remove docs` removes one, `link` lists them, `link edit` opens the file. Nothing is fetched; Apogee only hands the URL to your browser.

**Claude Code sessions.** With the hooks installed (Settings, Claude Code, Install hooks), your sessions appear above everything else in the empty launcher, ordered by who needs you first: a clay spark tile, the task (from your latest prompt), what it wants or how long it has been running, and a tag (Needs you, Working, Done). ↵ brings forward the app the session runs in (Terminal, iTerm, VS Code), ⌘↵ dismisses the row. `claude` lists them all (or says how to install the hooks), and a project or task name finds one. The notch grows a wing with a clay spark when a session needs you or has finished, breathing twice and then holding still. Hovering shows the one-line ask, and the launcher footer shows the same signal. The spark clears when the session moves on, or (for a finished one) once you open the launcher.

- **How it works:** Claude Code runs `Apogee --claude-hook` on six events (SessionStart, UserPromptSubmit, Notification, PostToolUse, Stop, SessionEnd). That tiny process reads the event from stdin, updates one file per session in `~/Library/Application Support/Apogee/claude/sessions/` (`0600`), and exits in a few milliseconds without printing anything, so it can never block or break a session. Apogee watches that folder, so there is no polling. `PostToolUse` only does anything while a session is waiting on you (it is how Apogee learns you approved).
- **What is stored:** the folder, the app it runs in, the state, the permission message, and your latest prompt cut to one line of 70 characters. Finished sessions disappear after 6 hours, anything untouched after a day, and `SessionEnd` removes the file. Switch the source off in Settings and the hook stops writing at all.
- **Your Claude settings:** Install adds the six hooks to `~/.claude/settings.json` and keeps everything else in it. The first time, the original is copied to `settings.json.apogee-backup`. Remove hooks takes only Apogee's entries out. A file that is not valid JSON is never touched. Moving or reinstalling the app changes its path, and Settings then shows "Reinstall hooks".
- **Not yet:** the design's Allow and Deny card (answering a permission prompt from the notch). That needs a blocking permission hook, which is a bigger step.

**At a glance.** The empty field shows the date and battery on its right, and the footer shows CPU and memory on the right, sampled only while the panel is open.

**Query memory.** Reopening the launcher within 90 seconds brings back the last query, selected so typing replaces it. It is kept after dismissing the panel or copying a quick answer, and dropped after launching an app or a web search. It lives in memory only.

## Settings

Open them from the menu bar icon (Settings…, ⌘,) or by typing `prefs` (or `apogee`) in the launcher. Every change is saved the moment you make it and takes effect at once.

- **General:** launch at login, the shortcut (⌥Space, ⌃Space, ⌥⌘Space or ⌃⌥Space; ⌘Space is Spotlight's, and you are told if another app already owns your pick), and how long the last search is remembered (off, 30 s, 90 s, 5 min).
- **What the launcher searches:** a switch for each source: apps, snippets, quicklinks, audio and Bluetooth, system info and ports, System Settings panes, calculator, units, dates, currency, time zones and web search. A switched-off source stays quiet; its data is kept.
- **Answers:** home currency, home time zone, whether to download exchange rates, and the web search engine (Google, DuckDuckGo, Bing, Brave, Kagi or your own address with `%s`).
- **In the launcher:** the date and battery in the empty field, and CPU and memory in the footer.
- **Notes:** the folder (Apogee's own, or any folder you choose), and how many notes are indexed.
- **Claude Code:** install or remove the hooks, and whether sessions show at all (the Claude Code sessions source above).
- **Notch:** show the notch at all, glance on hover (off: no mouse tracking at all, only a click on the notch is noticed), and whether to watch for the mic and camera (off: Apogee stops checking, and the dots, menu bar icon and footer signal go quiet).
- **Your data:** buttons to open the data folder and to edit snippets and quicklinks, and Restore default settings (asks first; snippets, quicklinks and launch counts are kept).

It is all one plain file, `~/Library/Application Support/Apogee/settings.json`, which you can also edit by hand (it is re-read each time the launcher opens, and the Settings window when it opens). A shortcut changed by hand needs a relaunch.

```json
{ "homeCurrency": "USD", "homeTimeZone": "America/New_York", "cityAliases": { "work": "Asia/Singapore" },
  "webSearchURL": "https://duckduckgo.com/?q=%s", "rememberQuerySeconds": 90,
  "disabledFeatures": ["currency", "web"], "hotkey": "option-space",
  "showFieldStats": true, "showFooterStats": true, "showNotch": true, "glanceOnHover": true,
  "micCameraIndicators": true, "downloadRates": true, "notesFolder": "" }
```

Feature names for `disabledFeatures`: `apps`, `snippets`, `quicklinks`, `notes`, `audio`, `system`, `systemPanes`, `math`, `units`, `dates`, `currency`, `time`, `web`.

## The notch

- **Claude spark:** when a Claude Code session needs you or has just finished, the notch grows a wing with a clay spark (`#E8896A`) on the left, so hardware is a dot and Claude is a spark. See Claude Code sessions above.
- **Closed:** a black pill matching the physical notch. While the microphone or camera is in use it widens slightly (a 22 pt wing each side, since pixels behind the physical cutout don't exist) and shows tiny glowing dots in the right wing, where macOS puts its own indicator: amber for the mic, mint for the camera. The menu bar icon mirrors them.
- **Glance (hover):** one header line (who is using the mic or camera, otherwise the date; battery on the right) and one row of CPU, memory and network. While live, a faint wash of the signal color fades down from the top. It springs open and closed.
- The signal colors are the design's: amber `#F2B24A` for the mic, mint `#5FE0B5` for the camera (`SensorPalette` in `SensorMonitor.swift`).
- Mic attribution uses Core Audio process objects (macOS 14.2+). Helper processes are mapped to their parent app, and Siri's always-on listening is ignored. The camera shows "Camera in use" without an app name: macOS has no public API for that, and the app doesn't guess.
- The sensor glow is event-driven through Core Audio and CoreMediaIO property listeners, with no polling. System readouts are sampled only while the glance or the launcher is on screen, and every timer is off otherwise.

## Privacy and security

No private APIs, no global keystroke monitoring (the hotkey uses Carbon, which needs no Accessibility permission), no accounts, analytics or telemetry. The only network request is the daily exchange-rate download over HTTPS, which you can switch off in Settings. Downloaded rates are sanity-checked: non-positive values are dropped, and a rate that jumped more than 50% overnight keeps the saved value.

- **Clipboard:** read only when you press ↵ on a snippet add. Snippet text is copied marked as concealed, so clipboard managers that honor the convention skip it, and after ⌥↵ pastes it your previous clipboard comes back (unless you copied something else meanwhile).
- **Claude hooks:** Apogee only reads its own session files. The hook process makes no network requests and runs nothing else. It never sees your code, only the event fields listed above.
- **Files:** everything is plain files in `~/Library/Application Support/Apogee/`, readable only by you (folder `0700`, files `0600`, re-applied on every launch and write). Keep secrets out of snippets and notes: the files are not encrypted. The notes index holds a copy of your note text, with the same protection (`0600`), and is only ever read by Apogee. In a folder you choose, your own files keep their permissions.
- **What gets opened:** quicklinks and the web search address open only `http` and `https` addresses, checked again each time you press ↵, so a hand-edited file cannot open local files or launch other apps.
- **Permissions:** Bluetooth (for `bt`, asked on first use) and Accessibility (only for ⌥↵ paste, asked once; without it the text is just copied). Nothing else: no Screen Recording, Input Monitoring or Full Disk Access.
- **Process:** hardened runtime with no entitlements, so other processes cannot inject code into it. `ps` and `lsof` run by absolute path. `kill` asks for a second ↵ and only signals the exact process that was listed. Core macOS processes (`launchd`, `WindowServer`, `loginwindow` and similar) are listed but cannot be quit from here.
- **Signing:** `scripts/make-signing-identity.sh` makes a local certificate whose private key is non-exportable, so nothing else can sign as it. It proves nothing to other people. Sharing the app would need a Developer ID and notarization.

## Layout

| Path | Role |
|---|---|
| `Sources/ApogeeCore/` | UI-free library: search providers (apps, math, currency, time, snippets, notes, commands, web), `SearchViewModel`, settings. Unit tested |
| `Sources/Apogee/Settings/` | `SettingsModel` (saves and publishes every change), the Settings window, hotkey choices |
| `Sources/Apogee/Launcher/` | `LauncherPanel`, `LauncherView`, `LauncherController` (keys, screen choice, dismissal), the welcome card, theme |
| `Sources/Apogee/Commands/` | Adapters from the pure command providers to `AudioController`, `SystemMonitor` and the process readers |
| `Sources/Apogee/Services/` | `Services`, the shared monitors and stores |
| `Sources/Apogee/Audio/` | `AudioController`: devices, volume, headphones, battery |
| `Sources/Apogee/System/` | Readers (CPU, memory, network, battery, processes, ports), `SystemMonitor`, `SensorMonitor` |
| `NotchGeometry`, `NotchPanel`, `NotchController`, `NotchView`, `NotchShape` | The ambient notch: geometry, non-activating panel, hover logic, SwiftUI |
| `Sources/ApogeeCore/Claude/` | Session model and state machine, the session file store, the settings.json hook installer, the session rows. The hook process (`ClaudeHookRunner`) and the folder watcher (`ClaudeMonitor`) live in `Sources/Apogee/System/` |
| `HotKey.swift`, `Paster.swift`, `MenuBarIcon.swift` | Carbon hotkey, snippet paste, menu bar icon |

The geometry and "fixed canvas, animated shape" ideas come from [supreme-notch](https://github.com/max-hunts/supreme-notch) (MIT). The System readouts were inspired by [Stats](https://github.com/exelban/stats) (MIT).

## Next

Nothing queued. Ideas: a recorder for a custom shortcut, a quicklink for files and folders, snippet folders, a way to reorder results.
