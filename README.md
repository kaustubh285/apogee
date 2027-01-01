<p align="center">
  <img src="docs/icon.png" width="128" alt="Apogee icon: a tilted orbit with a bright point at its highest spot">
</p>

<h1 align="center">Apogee</h1>

<p align="center">
  A fast, private launcher for macOS, with a small ambient notch.<br>
  Press <b>⌥Space</b>, type, press <b>↵</b>.
</p>

<p align="center">
  macOS 14+ · Swift 6 · No accounts, no telemetry · Plain files you own
</p>

---

Apogee is one text field that opens apps, does math, converts units, currency and time zones, finds your notes, runs system commands, keeps an eye on your Claude Code sessions, and can turn Caps Lock into a Hyper key. The notch at the top of the screen stays on as a quiet status strip: a dot when the mic or camera is live, a spark when Claude needs you.

It is a personal tool, built to replace Spotlight and Raycast for one person, so it leaves out window management and clipboard history on purpose.

<p align="center">
  <img src="docs/screenshots/apogee-search-sys.png" width="640" alt="The launcher after typing sys: CPU, memory, network and battery readouts, and the top processes">
  <br>
  <sub>Type <code>sys</code> for live CPU, memory, network, battery and the top processes.</sub>
</p>

## Contents

[Quick start](#quick-start) · [Try these](#try-these) · [Keys](#keys) · [Claude Code](#claude-code-sessions) · [Hyper key](#hyper-key) · [The notch](#the-notch) · [Notes](#notes) · [Settings](#settings) · [Privacy](#privacy-and-security) · [Development](#development)

## Quick start

You need macOS 14 or later and the Swift 6 command line tools. Xcode is not required.

```sh
git clone git@github.com:kaustubh285/apogee.git
cd apogee
scripts/make-signing-identity.sh   # once: a local certificate, so permissions survive rebuilds
scripts/install.sh                 # builds, installs to ~/Applications/Apogee.app, and launches
```

<p align="center">
  <img src="docs/screenshots/apogee-menu-bar.png" width="300" alt="The Apogee menu bar menu: Open Launcher, Settings, Show Welcome, Launch at Login, Quit">
</p>

Then press **⌥Space**. On the first launch the notch pulses once and a small card shows the three things to know. Turn on **Launch at Login** from the menu bar icon (do it from `~/Applications`, not the build folder).

## Try these

Type any of these into the launcher.

| You type | You get |
|---|---|
| `saf` or `vsc` | Safari, or Visual Studio Code. Matches prefixes, word starts and subsequences, ranked by how often you launch them |
| `12*(3+4)`, `20% of 150`, `sqrt(144)` | The answer, as a card. ↵ copies it |
| `5 km in miles`, `72 f to c`, `1500 ms to s` | Unit conversion, including time from nanoseconds to weeks |
| `dec 25`, `in 3 weeks`, `2 months ago` | How far away a date is, or the date an offset lands on |
| `100 usd to gbp`, `$20 to eur` | Currency, with the rate and its date. Works offline. Between GBP, INR, CAD and USD the rate is live (minutes old) |
| `time tokyo`, `time sf` | Local time there, and the gap from your home city |
| `vol 40`, `mute`, `out airpods`, `bt` | Volume slider, outputs and inputs, headphones with battery |
| `sys`, `ports`, `kill chrome` | CPU, memory and network, listening ports, and a careful process quitter |
| `wifi`, `dark mode`, `privacy`, `login items` | The matching System Settings pane |
| `n pick up the lab results Friday` | Saves a note. Any words from a note find it again |
| `snip add kdw https://your-link` | A text snippet you can paste anywhere |
| `link add docs developer.apple.com` | A quicklink. `yt lofi beats` searches YouTube |
| `claude` | Your Claude Code sessions |
| `prefs` | Opens Settings. Caps Lock as a Hyper key is in there too |

Anything that matches nothing falls back to a web search.

## Keys

| Key | Does |
|---|---|
| ⌥Space | Open or close the launcher (changeable in Settings) |
| ↑ ↓ | Move through results |
| ↵ | Run the selected row |
| ⌘↵ | The secondary action (reveal in Finder, dismiss a Claude row, save and pin a note) |
| ⌥↵ | The alternate action (paste a snippet or note into the app you came from) |
| Esc, or click elsewhere | Close |

A footer always shows the keys for the selected row. Reopening within 90 seconds brings back your last search, selected, so typing replaces it.

The empty launcher shows, from the top: your Claude sessions, your pinned notes, then your most-launched apps. The search field shows the date and battery, and the footer shows CPU and memory, sampled only while the panel is open.

## Claude Code sessions

Apogee can show your Claude Code sessions, so you know which one needs you without switching windows.

| Where | What you see |
|---|---|
| Launcher | A row per session, most urgent first: the task (from your latest prompt), what it wants or how long it has been running, and a tag (Needs you, Working, Done). ↵ brings forward the app it runs in. ⌘↵ dismisses the row |
| Notch | A clay spark in a wing on the left. It breathes twice, then holds still. Hover to read the one-line ask |
| Footer | The same signal, so the two surfaces tell one story |

<p align="center">
  <img src="docs/screenshots/notch-passive.png" width="420" alt="The closed notch with a clay Claude spark in its left wing">
  <br>
  <sub>The notch while a Claude session needs you or has just finished.</sub>
</p>

**To turn it on:** open Settings, find Claude Code, click **Install hooks**, then start a new Claude Code session (running sessions do not pick up new hooks).

<details>
<summary>How it works, and what it touches</summary>

- Claude Code runs `Apogee --claude-hook` on six events: SessionStart, UserPromptSubmit, Notification, PostToolUse, Stop and SessionEnd. That tiny process reads the event from stdin, updates one file per session in `~/Library/Application Support/Apogee/claude/sessions/` (mode `0600`), and exits in a few milliseconds. It prints nothing and always exits 0, so it can never block or break a session.
- Apogee watches that folder. There is no polling.
- PostToolUse only does anything while a session is waiting on you. It is how Apogee learns that you approved.
- Stored per session: the folder, the app it runs in, the state, the permission message, and your latest prompt cut to one line of 70 characters. Finished sessions disappear after 6 hours, anything untouched after a day, and SessionEnd removes the file.
- Install adds the six hooks to `~/.claude/settings.json` and keeps everything else. The first time, your original is copied to `settings.json.apogee-backup`. Remove hooks takes out only Apogee's entries. A file that is not valid JSON is never touched.
- Moving the app changes the hook path. Settings then shows "Reinstall hooks".
- Switch the source off in Settings and the hook stops writing entirely.
- By design, Apogee only shows sessions. It never answers a permission prompt for you.

</details>

## Hyper key

Turn Caps Lock into a Hyper key: hold it and press any key, and the app sees ⌘⌃⌥⇧ plus that key. That gives you a set of shortcuts no app already uses, to assign in any app that lets you record a shortcut. A quick tap on its own still works as Caps Lock. Switch it on in Settings (Hyper key). It is off by default.

| Setting | What it does |
|---|---|
| Caps Lock is the Hyper key | Turns the feature on. The first time, macOS asks for Accessibility permission, and Apogee carries on by itself once you allow it |
| Include Shift | On: Hyper is ⌘⌃⌥⇧. Off: the three-modifier "Super", ⌘⌃⌥ |
| Tap it on its own | Toggle Caps Lock (the default), send Escape, or do nothing. A tap is a release within 0.4 seconds with no other key pressed. Holding it longer on its own does nothing |

<details>
<summary>How it works, and what it touches</summary>

- **The remap:** `hidutil` (a system tool, run by absolute path) remaps Caps Lock to F18. That needs no permission and removes the Caps Lock delay and light. Remaps you already have are kept.
- **The modifiers:** an event tap watches key events. A key pressed while F18 is held gets ⌘⌃⌥(⇧) added, and F18 itself is swallowed. Everything else passes through untouched. It needs Accessibility, the same permission ⌥↵ paste uses, and not Input Monitoring.
- **What it sees:** the key code of every key you press, only to decide whether Hyper is held. Nothing is logged, stored or sent. This is the one place Apogee looks at keystrokes, and it does so only while the switch is on.
- **Safety:** the remap is made only after the tap is running, so Caps Lock is never left dead. Quitting Apogee or turning the switch off puts Caps Lock back, and a leftover remap from a crash is cleaned up on the next launch. If macOS switches the tap off (secure input, or a busy moment), Apogee turns it back on and drops any held state, so Hyper cannot get stuck.
- **If Caps Lock ever stays dead** (Apogee crashed and has not been reopened), run `hidutil property --set '{"UserKeyMapping":[]}'` or restart. The remap does not survive a restart.
- **Caps Lock toggle:** because the key is remapped, a tap sets the keyboard's Caps Lock state directly through IOKit (a public API, no extra permission), so the light and capitals work as usual.
- **Limits:** clicking the mouse while holding Hyper is not treated as using it, so a very quick Hyper+click can count as a tap. A secure password field sees the F18 key press, which does nothing.

</details>

## The notch

The notch is ambient. It never takes input, and clicking it opens the launcher. On a Mac without a notch, or on an external display, it draws a notch-sized pill at the top center.

| State | What it does |
|---|---|
| Closed | A black pill that matches the physical notch |
| Mic in use | An amber dot in the right wing, where macOS puts its own indicator |
| Camera in use | A mint dot beside it. macOS gives no public way to say which app, so it never guesses |
| Claude needs you | A clay spark in the left wing |
| Hover | After about 120 ms, a glance: who is using the mic or camera (otherwise the date), battery, and one row of CPU, memory and network |

<p align="center">
  <img src="docs/screenshots/notch-active.png" width="420" alt="The notch glance: the date, battery, CPU, memory and network">
  <br>
  <sub>Hover for the glance.</sub>
</p>

The menu bar icon mirrors the mic and camera dots. Mic attribution uses Core Audio process objects (macOS 14.2+), maps helper processes to their parent app, and ignores Siri's always-on listening.

Everything here is event-driven. Sensors use Core Audio and CoreMediaIO listeners, sessions use a folder watcher, and system readouts are sampled only while the glance or launcher is on screen. Every timer is off otherwise.

## Everything the launcher can do

<details>
<summary><b>Apps</b></summary>

Type a few letters and press ↵. Matching goes prefix, then word starts (`vsc`), then subsequence, ranked by launch count. The app list is rebuilt in the background each time the panel opens. Launch counts (never queries) are kept in `launch-counts.json`.

</details>

<details>
<summary><b>Quick answers: math, units, dates, currency, time</b></summary>

Answers show as a large card. ↵ copies the value, the chip flips to "✓ Copied" for about 0.6 seconds, and the panel closes.

| Type | Details |
|---|---|
| `12*(3+4)`, `100 + 10%`, `2^10`, `1,000 * 2` | A hand-written parser, no `NSExpression` |
| `5 km`, `72 f to c`, `1500 ms to s` | Length, mass, volume, speed, temperature, data and time (nanoseconds up to weeks: `ns`, `µs`, `ms`, `s`, `min`, `h`, `d`, `wk`). With no target, `5 km` goes to the matching US unit (and back), and time steps to the next unit: `500 ms` is 0.5 s, `90 s` is 1.5 min, `2 h` is 120 min. Data needs a target |
| `dec 25`, `jan 1 2026`, `10 days from now` | `dec 25`, `25 dec`, `12/25/2026` (US order) or `2026-12-25`. A bare date shows days until it (or ago); with no year it is the next one. A bare `12/25` stays a calculation |
| `100 usd to gbp`, `50 eur in inr`, `100 usd` | `100 usd` converts to your home currency |
| `time tokyo`, `time in new york`, `time tokyo, sf` | Local time, day offset and gap from home |

Rates come from [ExchangeRate-API](https://www.exchangerate-api.com)'s free open endpoint (no key, daily rates, 3 second timeout, fetched only when the panel opens). They refresh when over a day old, are cached in `rates.json`, and show their date. Each download is sanity-checked, so a rate that jumps more than 50% overnight keeps the saved value.

**Live rates for GBP, INR, CAD and USD.** Between those four (any pair, such as `100 usd to inr` or `10 gbp to cad`), the card uses a quote that is only minutes old and says so: "Live rate · 4 min ago". The quotes come from Yahoo Finance's public chart feed, which is unofficial and needs no key. They are fetched only when you convert between these currencies (never when the launcher just opens), at most every 5 minutes, and a failure waits 2 minutes before retrying. A quote that is off from the daily rate by more than 10% is ignored, and any failure quietly falls back to the daily rate. Each conversion shows the older of its two currencies' quotes (INR trades less often than GBP). Live quotes live in memory only. Everything else (EUR, JPY and the rest) uses the daily rates. Turn it off in Settings (Answers) to stay on the daily source.

</details>

<details>
<summary><b>Audio, Bluetooth and system commands</b></summary>

| Type | You get |
|---|---|
| `vol`, `vol 40` | A volume slider row. ← → adjust by 5, or drag it, or ↵ sets the typed number (plain `vol`: ↵ mutes) |
| `mute` | Mutes or unmutes the current output |
| `out`, `in` (also `mic`) | Output or input devices. ↵ switches, and a name filters (`out airpods`) |
| `bt` (also `headphones`, `airpods`) | Paired headphones with battery and a Connect or Disconnect button |
| `sys` (also `cpu`) | CPU, memory, network and battery, plus the top 3 processes |
| `ports` | Listening TCP ports. ↵ opens `http://localhost:<port>`, ⌘↵ quits the process |
| `kill <name>` | Matching processes. The first ↵ arms it (the row turns red), a second within 3 seconds sends SIGTERM, only if the PID still belongs to the process listed |

- Outputs with no mute control (many Bluetooth headsets) mute by dropping to 0 and restore the old level on unmute.
- Bluetooth connect and disconnect use IOBluetooth, as `blueutil` does. Battery comes from `system_profiler` and is read when you type `bt`. macOS asks for Bluetooth permission on first use. AirPods noise control needs Apple's private protocol, so it is left out.
- `ports` lists TCP listeners owned by you. Ports at 49152 and above and macOS daemons (AirPlay on :5000 and :7000, rapportd) are hidden. A globe marks ports open on all interfaces.
- Process and port lists come from `ps` and `lsof`, loaded in the background, so rows fill in a moment later.
- Core macOS processes (`launchd`, `WindowServer`, `loginwindow` and similar) are listed but cannot be quit from here.
- `notes` and `system` are deliberately not commands, so they still launch the Notes and System Settings apps.

</details>

<details>
<summary><b>System Settings panes</b></summary>

Type a pane's name or a word for it and press ↵ to open it directly: `wifi`, `bluetooth`, `sound`, `dock`, `battery`, `dark mode`, `login items`, `update`, `storage`, `keyboard`, and the privacy lists (`microphone`, `camera`, `accessibility`, `screen recording`, `full disk`).

Matching is on word starts only and needs two letters, so it stays out of the way of app names. Apps rank first. These use `x-apple.systempreferences:` links, which macOS can change between versions. A link it does not know just opens System Settings.

</details>

<details>
<summary><b>Snippets</b></summary>

`snippets.json` maps a trigger to text. Typing an exact trigger such as `kdw` shows the snippet: ↵ copies it, ⌥↵ pastes it into the app you came from. `{date}` and `{time}` expand when you use it. Triggers win over apps, so keep them short and unlike app names, or prefix them (`;kdw`).

- `snip add kdw https://your-link` adds one. Copy something and type `snip add kdw` to use the clipboard, which is read only when you press ↵.
- `snip remove kdw` removes one (nothing is deleted before you press ↵). `snip` lists them. `snip edit` opens the file, which is the way to write multi-line snippets.
- The first ⌥↵ asks for Accessibility permission, once, to send ⌘V. Without it the text is still copied. Nothing watches your keystrokes.

</details>

<details>
<summary><b>Quicklinks</b></summary>

`links.json` maps a trigger to a web address (seeded with `gh`, `cal` and `yt`). ↵ opens it, ⌘↵ copies the address. An address containing `%s` takes a search, so `yt lofi beats` opens YouTube results.

`link add docs developer.apple.com` adds one (a missing `https://` is filled in, and only web addresses are accepted). `link remove docs` removes one, `link` lists them, `link edit` opens the file. Nothing is fetched. Apogee only hands the address to your browser.

</details>

## Notes

There is no notes window and no editor. Notes are plain `.md` files you capture and find from the launcher.

| Do | How |
|---|---|
| Save | `n pick up the lab results Friday`, then ↵ (`note` works too). Similar saved notes show underneath, so repeats are easy to spot |
| Save and pin | ⌘↵ on that row |
| Find | Type any words from a note (3 letters or more). `lab res` finds "lab results". ↵ copies the note, ⌘↵ opens it, ⌥↵ pastes it |
| Recent | `n` alone lists your five latest notes |
| Pin or unpin | `n pin` or `n pin words`, then ↵. Pinned notes lead the empty launcher (up to three, so your apps stay in view) |

A note is named like `2026-12-24 0930 pick up the lab results Friday.md`. Apps always rank above notes, and the web search row steps aside when a note matches.

<details>
<summary>Speed, and where your files live</summary>

- Nothing reads your notes while you type. The text lives in an SQLite full-text index (the SQLite that ships with macOS) in `notes-index.sqlite`, brought up to date in the background each time the launcher opens. Only notes whose size or date changed are read again. A search takes well under a millisecond, and a new note is searchable at once. Notes over 5 MB are skipped, and it stops at 20,000 files. The index can be deleted at any time and is rebuilt.
- The default folder is `~/Library/Application Support/Apogee/Notes/`. Settings can point at any folder of `.md` and `.txt` files, such as an Obsidian vault (subfolders included, hidden files skipped). Apogee only adds new files there. It never edits or deletes yours, so `grep`, `rg` and any editor work on them.
- Pins are a list of file paths in `pinned-notes.json`. A pinned note that is deleted or moved just stops showing.

</details>

## Settings

Open them from the menu bar icon (⌘,) or type `prefs` in the launcher. Every change saves at once and takes effect immediately.

<p align="center">
  <img src="docs/screenshots/apogee-settings.png" width="460" alt="The Apogee Settings window: General, and a switch for each source the launcher searches">
</p>

| Section | What you can change |
|---|---|
| General | Launch at login, the shortcut (⌥Space, ⌃Space, ⌥⌘Space or ⌃⌥Space), and how long the last search is remembered. ⌘Space is Spotlight's, and you are told if another app already owns your pick |
| What the launcher searches | A switch per source. A switched-off source stays quiet and keeps its data |
| Answers | Home currency, home time zone, the daily rates download, live rates for GBP, INR, CAD and USD, and the web search engine (Google, DuckDuckGo, Bing, Brave, Kagi, or your own address with `%s`) |
| In the launcher | The date and battery in the field, CPU and memory in the footer |
| Notes | The folder, and how many notes are indexed |
| Claude Code | Install or remove the hooks |
| Hyper key | Caps Lock as Hyper, whether it includes Shift, and what a tap on its own does |
| Notch | Show it at all, glance on hover (off: no mouse tracking, only a click is noticed), and mic and camera watching (off: Apogee stops checking) |
| Your data | Open the data folder, edit snippets and quicklinks, and Restore default settings (asks first, and keeps your snippets, quicklinks and launch counts) |

<details>
<summary>settings.json, for editing by hand</summary>

Settings are one plain file, `~/Library/Application Support/Apogee/settings.json`. It is re-read each time the launcher opens. A shortcut changed by hand needs a relaunch.

```json
{ "homeCurrency": "USD", "homeTimeZone": "America/New_York", "cityAliases": { "work": "Asia/Singapore" },
  "webSearchURL": "https://duckduckgo.com/?q=%s", "rememberQuerySeconds": 90,
  "disabledFeatures": ["currency", "web"], "hotkey": "option-space",
  "showFieldStats": true, "showFooterStats": true, "showNotch": true, "glanceOnHover": true,
  "micCameraIndicators": true, "downloadRates": true, "liveRates": true, "notesFolder": "",
  "hyperKey": false, "hyperIncludesShift": true, "hyperTap": "capsLock" }
```

Names for `disabledFeatures`: `apps`, `claude`, `snippets`, `quicklinks`, `notes`, `audio`, `system`, `systemPanes`, `math`, `units`, `dates`, `currency`, `time`, `web`.

</details>

## Privacy and security

Apogee has no accounts, no analytics and no telemetry. It makes two kinds of network request, both over HTTPS and both switchable: the daily exchange-rate download, and, when you convert between GBP, INR, CAD and USD, three small quote requests to Yahoo Finance (see Live rates above). Neither sends anything about you; like any web request, they reveal your IP address to the server.

| Area | What Apogee does |
|---|---|
| APIs | Public APIs only. No keystroke monitoring, except the optional Hyper key (off by default), which reads key codes only to add modifiers. The launcher hotkey uses Carbon, which needs no permission |
| Permissions | Bluetooth (for `bt`, asked on first use) and Accessibility (only for ⌥↵ paste and the optional Hyper key, asked once). Never Screen Recording, Input Monitoring or Full Disk Access |
| Files | Plain files in `~/Library/Application Support/Apogee/`, readable only by you (folders `0700`, files `0600`, re-applied on every launch and write). They are not encrypted, so keep secrets out of snippets and notes. The notes index holds a copy of your note text under the same protection |
| Clipboard | Read only when you press ↵ on a snippet add. Snippet text is copied marked as concealed, so clipboard managers that honor the convention skip it. After ⌥↵ pastes, your previous clipboard comes back (unless you copied something else meanwhile) |
| What gets opened | Quicklinks and web search open only `http` and `https`, checked again each time you press ↵, so a hand-edited file cannot open local files or launch apps |
| Claude hooks | The hook makes no network requests and runs nothing else. It sees only the event fields listed above, never your code |
| Process | Hardened runtime with no entitlements. `ps` and `lsof` run by absolute path. `kill` needs a second ↵ and signals only the exact process listed |
| Signing | `scripts/make-signing-identity.sh` makes a local certificate with a non-exportable private key, so nothing else can sign as it. It proves nothing to other people. Sharing the app would need a Developer ID and notarization |

## Development

```sh
scripts/run.sh                # debug build into build/Apogee.app, then relaunch
scripts/bundle.sh             # release build into build/Apogee.app
scripts/install.sh            # release build installed to ~/Applications and launched
scripts/test.sh               # unit tests (Swift Testing, works with Command Line Tools only)
scripts/make-icon.swift       # redraws Resources/AppIcon.icns
scripts/make-signing-identity.sh   # once: the local signing certificate
```

`run.sh` and `bundle.sh` sign with that certificate when it exists (it lives in its own keychain, `notch-signing.keychain-db`, with an empty password, and your login keychain is not touched) and fall back to an ad-hoc signature otherwise. Pass `--settings` to the app to open the Settings window on launch.

Plain `swift test` fails on Command Line Tools because Testing.framework is not on the default paths, which is why `scripts/test.sh` exists.

| Path | Role |
|---|---|
| `Sources/ApogeeCore/` | UI-free library: every search provider, `SearchViewModel`, settings, live and daily currency rates, the Claude session model and hook installer, and the Hyper key logic. This is where the tests are |
| `Sources/Apogee/Launcher/` | The panel, its view, key handling, the welcome card and theme |
| `Sources/Apogee/Settings/` | `SettingsModel` and the Settings window |
| `Sources/Apogee/System/` | Readers (CPU, memory, network, battery, processes, ports), `SystemMonitor`, `SensorMonitor`, `ClaudeMonitor`, `ClaudeHookRunner` and `HyperKeyController` (the event tap) |
| `Sources/Apogee/Commands/`, `Audio/`, `Services/` | Adapters from the pure command providers, `AudioController`, and the shared monitors and stores |
| `Sources/Apogee/Notch*.swift` | The notch: geometry, non-activating panel, hover logic, SwiftUI |
| `Tests/ApogeeCoreTests/` | Unit tests for the library |

Providers are pure functions from a query to rows. The app wraps each in a gate tied to its Settings switch and runs them in this order: settings command, Claude sessions, pinned notes, snippets, quicklinks, audio, system, math, units, dates, currency, time, apps, System Settings panes, notes, web.

### Credits

The geometry and "fixed canvas, animated shape" ideas come from [supreme-notch](https://github.com/max-hunts/supreme-notch) (MIT). The system readouts were inspired by [Stats](https://github.com/exelban/stats) (MIT). The look follows a Claude Design export.

### Ideas

A recorder for a custom shortcut, a quicklink for files and folders, snippet folders, a way to reorder results.

Apogee was called Notch until Dec 21, 2026. Its data folder is moved over on first launch.
