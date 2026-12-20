# Touchbar Customizations

[![Latest release](https://img.shields.io/github/v/release/GaryCharbel/macos-touchbar-customizations?label=download&color=8F7BE0)](https://github.com/GaryCharbel/macos-touchbar-customizations/releases/latest)
[![CI](https://github.com/GaryCharbel/macos-touchbar-customizations/actions/workflows/ci.yml/badge.svg)](https://github.com/GaryCharbel/macos-touchbar-customizations/actions/workflows/ci.yml)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-2A1B4D)](#install)
[![License: MIT](https://img.shields.io/badge/license-MIT-BBAAF5)](LICENSE)

A pixel-type row for the MacBook Pro **Touch Bar** that stays on screen **in every app**: your own **app launcher**, **Spotify's track** with its cover and **play / pause / skip buttons**, a **volume** bar, **Esc**, a pixel **clock** with red seconds, and a small **mascot** whose mood follows your Mac.

<p align="center">
  <img src="assets/row-hero.gif" alt="Touchbar Customizations running on a Touch Bar in the full-width layout: ESC, Launcher app icons with red dots under the running apps, the volume speaker and bar, the buddy mascot and the pixel clock ticking its red seconds" width="100%">
</p>

<p align="center"><b><a href="https://github.com/GaryCharbel/macos-touchbar-customizations/releases/latest">⬇ Download the latest release</a></b> · unzip, move to Applications · <a href="#install">install guide</a></p>

The system Touch Bar changes with every app, and macOS has no setting to keep your own buttons on it. This app gives you one row that stays put, with a Control Strip button and a double press of Control to switch back to the system bar. The look comes from the mascot on the wallpaper behind [MascotClock](https://github.com/GaryCharbel/rainmeter-widget): Silkscreen pixel type, violet and lavender, red only for what is live. It is tested by hand on an Intel MacBook Pro with macOS 15, and builds for Intel and Apple Silicon.

<p align="center">
  <img src="assets/row-playing.png" alt="The row with Spotify playing: ESC, the Launcher, the pixelated album cover, the track title over the artist with a red progress line, previous / pause / next, the volume bar, the buddy in its music mood and the clock with red seconds" width="100%">
</p>

## What's new

- **v0.1.0**: first public release. Six built-in widgets (Esc, Launcher, Now Playing for Spotify, Volume, the buddy, the clock), two layouts, opt-in Spotify covers, a universal build and SHA-256 checksums.

All versions: [Releases](https://github.com/GaryCharbel/macos-touchbar-customizations/releases).

## What it does

Default order, left to right: Esc, Launcher, (space), Now Playing, Volume, Buddy, Clock. Nothing below runs while the row is hidden. Each widget can be switched off in Preferences › Widgets.

### Esc

<img src="assets/esc.png" alt="ESC in pixel type" height="30">

`ESC` in pixel type. A tap sends the Escape key to the frontmost app. Needs Accessibility (see [Permissions](#permissions)).

### Launcher

<img src="assets/launcher.png" alt="Launcher app icons, with a red dot under each running app" height="30">

Your own app shortcuts as 28 pt icons, with a **red dot under each running app**. Tap to open the app or bring it forward. Pick, order and remove apps in **Manage widgets… › Launcher**. Updates when an app opens or quits.

### Now Playing

<img src="assets/now-playing.png" alt="Now Playing: pixelated cover, title over artist, red progress line, previous / pause / next" height="30">

**Spotify's** title over artist (long ones scroll), a thin red progress line and **previous / play-pause / next** buttons. Covers are **opt-in**, drawn as 15 × 15 pixel art in the mascot's palette (see [Privacy](#privacy)). Hidden while nothing plays. Updates on Spotify's playback events; the progress line moves once a second.

**Spotify only.** Apple Music and browsers are not supported: macOS 15.4 and later stop third-party apps from reading the system's now-playing information.

### Volume

<img src="assets/volume.png" alt="Pixel speaker and 16-step volume bar" height="30">

A pixel speaker and a **16-step bar**. Tap the speaker to mute, slide the bar to set the level. The bar turns red while the volume changes. Next to the Control Strip it gets narrower, down to the speaker alone when the row is full. Reacts to CoreAudio events, no polling.

### Buddy

<img src="assets/buddy.png" alt="The buddy mascot" height="30">

The pixel mascot, 60 × 30 pt, with **moods that follow the Mac**: idle, music, muted, asleep and happy (see [The buddy](#the-buddy-moods)).

### Clock

<img src="assets/clock.png" alt="Pixel clock with red seconds" height="30">

Hours:minutes in chunky pixel digits with the **seconds in red**. Follows the system 12/24-hour setting. Ticks once a second.

### Controls

- **Double-press Control** to switch between the row and the system Touch Bar. Preferences › "Default Touch Bar shows:" picks what the system bar shows when you switch to it.
- **Two layouts**, in Preferences › Layout:
  - **With Control Strip**: the row takes 781 pt and the system Control Strip stays on the right.
  - **Full width**: the row takes the whole 1085 pt bar.
- **Customize the row**: switch widgets on or off in Preferences › Widgets; rearrange them with **Customize row…** in Preferences or **Customize Touch Bar…** in the menu-bar menu. When every widget is off, the row shows the buddy and a **Customize ›** button, unless Allow blank Touch Bar is on.
- **Manage widgets…** in the menu holds each widget's own settings: Launcher apps and the Now Playing cover switch.

## Install

You need a MacBook Pro with a Touch Bar and macOS 13 Ventura or later. The app is universal (`x86_64` and `arm64`).

1. From the [latest release](https://github.com/GaryCharbel/macos-touchbar-customizations/releases/latest), download `TouchbarCustomizations-<version>.zip` and `SHA256SUMS.txt` into the same folder.
2. Check the download in Terminal, in that folder:

   ```bash
   shasum -a 256 -c SHA256SUMS.txt
   ```

   It should print `TouchbarCustomizations-<version>.zip: OK`. If not, delete the zip and download it again.
3. Unzip it and move **Touchbar Customizations.app** to `/Applications`.
4. Open it once, as below.

The app is **ad-hoc signed and not notarized** (no paid Apple developer account). The first time, Gatekeeper says it could not verify the app:

| macOS | First launch |
|---|---|
| **13 Ventura, 14 Sonoma** | In Finder, right-click (or Control-click) the app › **Open**, then **Open** again in the dialog. |
| **15 Sequoia and later** | Double-click the app once and close the warning. Open **System Settings › Privacy & Security**, scroll to the message about Touchbar Customizations, click **Open Anyway** and enter your password. |

On any version you can instead remove the quarantine flag your browser added. Only do this for a copy whose checksum passed:

```bash
xattr -dr com.apple.quarantine "/Applications/Touchbar Customizations.app"
```

The app has no Dock icon and no window at launch. Look for the mascot icon in the menu bar: it holds Preferences, Manage widgets…, Customize, the Row tools and Quit. To start it with your Mac, turn on **Launch at login** in Preferences › General; if macOS asks for approval, Preferences shows a note that opens System Settings › General › Login Items.

**Uninstall:** turn off Launch at login, quit from the menu-bar icon, and delete the app from `/Applications`. To also remove its settings and permissions:

```bash
defaults delete com.garycharbel.touchbar-customizations
tccutil reset Accessibility com.garycharbel.touchbar-customizations
tccutil reset PostEvent com.garycharbel.touchbar-customizations
tccutil reset AppleEvents com.garycharbel.touchbar-customizations
```

### Permissions

The app asks only when a feature needs one. Each is listed in System Settings › Privacy & Security.

| Permission | Used for | When macOS asks |
|---|---|---|
| **Accessibility** | Esc only: posting the Escape key to the frontmost app. | The first time you tap Esc. It is checked on every tap, so it works as soon as you allow it. |
| **Automation › Spotify** | Now Playing only: reading Spotify's track and sending play, pause and skip. | The first time Now Playing talks to Spotify. If you said no, the widget shows **ALLOW**; tap it to open the Automation settings. |
| **Administrator password** | **Relaunch Touch Bar…** in the menu's Row section, which restarts the system's `TouchBarServer`. | Each time you use that item. Nothing else asks for it. |

Each build is ad-hoc signed, so macOS sees an updated app as a new one. After an update, remove Touchbar Customizations from the Accessibility list (**−**) and add it again, or Esc stops working.

### Privacy

- **No network access**, with one opt-in exception: Spotify album covers. They are **off by default** (**Manage widgets… › Now Playing › Show Spotify album covers**). When on, the app downloads the cover over HTTPS from Spotify's image server `i.scdn.co`, only when the track changes, refuses redirects, and keeps covers in memory only. Until a cover is ready, or if it can't be fetched, a violet `?` stands in.
- **No telemetry**, analytics, crash reporting, account, updater or widget downloads.
- **Settings stay on your Mac**, in `~/Library/Preferences/com.garycharbel.touchbar-customizations.plist`.
- CI fails the build if network APIs or URLs appear in the app sources outside the one cover file.

## How it works

```mermaid
flowchart LR
    A[Menu-bar app<br/>AppDelegate, AppController] --> B[Row controller<br/>layout, Control Strip]
    B --> C[Built-in widget registry<br/>Esc, Launcher, Clock, Buddy,<br/>Now Playing, Volume]
    C --> D[PockKit<br/>widget base classes]
    B --> E[Private Touch Bar API<br/>DFRFoundation, system-modal row]
    E --> F[(TouchBarServer)]
    C -. Apple Events .-> G[Spotify]
    C -. CGEvent .-> H[Frontmost app: Escape key]
    C -. CoreAudio .-> I[Output volume]
```

The app is one menu-bar process. Its widgets are compiled in and listed in `App/Widgets/BuiltInWidgets.swift`; nothing is loaded from disk.

### The row: staying on screen in every app

macOS has no public API for a Touch Bar row that stays in every app. The app presents its row as a **system-modal Touch Bar** through DFRFoundation, the private framework behind the Touch Bar.

Details that matter:
- **All private calls live in `App/Private/`.** Everything else uses public API.
- **A missing Touch Bar is not an error.** With the lid closed, on an external display only, or while `TouchBarServer` restarts, the app skips presenting the row instead of crashing. If the row doesn't come back, use Relaunch Touch Bar… (see [Troubleshooting](#troubleshooting)).
- **Nothing runs off screen.** The clock, buddy, Now Playing and Volume start only while the row is visible and stop when it is hidden.
- Because it uses undocumented API, a macOS update can break it, and it can't be sold on the Mac App Store.

### Now Playing: talking to Spotify

The system now-playing API returns nothing to third-party apps on macOS 15.4 and later, so the widget asks **Spotify directly through Apple Events**. It refreshes when Spotify posts a playback change and when Spotify opens or quits; between events, only the progress line moves, once a second. The buttons send Spotify's own play-pause, next and previous commands.

With covers on, each cover is shrunk to **15 × 15 pixels** and mapped onto six colours of the mascot's palette, so it reads as pixel art on the bar.

### The buddy: moods

The buddy is drawn from a sprite sheet on the same 2 × 2 pixel grid as the type, at the full 30 pt height of the bar.

| Mood | When |
|---|---|
| **Idle** | Default. Blinks every 4 to 7 seconds. |
| **Music** | While Spotify plays. **Hops once on a track change** (changes within 1 s count as one). |
| **Muted** | While the output is muted. |
| **Asleep** | After 5 minutes without keyboard or mouse input. |
| **Happy** | One hop when you open an app from the Launcher, then back to the mood before. |

Asleep wins over muted, and muted over music. The eyes stay red in every awake mood. With **Reduce Motion** on, the track-change hop is skipped and the happy hop is shown as a still frame.

### Design decisions

- **The type comes from the art.** [Silkscreen](https://github.com/googlefonts/silkscreen), drawn on a 2 × 2 pixel grid so the edges stay crisp on the 2170 × 60 px bar.
- **One accent colour.** Everything is violet and lavender (`#5A3FB0`, `#B7A3FF`, `#BBAAF5`). Red (`#FF2E3A`) marks only what is live or changing: the clock's seconds, running-app dots, the progress line, the volume bar while it moves, and the buddy's eyes.
- **No boxes.** No bezels, borders or filled panels around widgets; the glyphs sit on the black bar.
- **Every icon-only control has a name**, shown in the Touch Bar customization palette and read by VoiceOver.
- **Cheap animation.** The row is always on screen, so nothing redraws faster than it needs to, and Reduce Motion is respected.

## Configure

| Setting | Where | Stored as (`defaults read com.garycharbel.touchbar-customizations`) |
|---|---|---|
| Layout: With Control Strip / Full width | Preferences › Layout | `layoutStyle` |
| What the system Touch Bar shows after double Control | Preferences › Default Touch Bar shows | `userDefinedPresentationMode` |
| Widgets on or off | Preferences › Widgets | `disabledWidgets` |
| Launcher apps and their order | Manage widgets… › Launcher | `launcherApps` |
| Spotify album covers (off by default) | Manage widgets… › Now Playing | `spotifyCoversEnabled` |
| Allow blank Touch Bar | Preferences › General | `allowBlankTouchBar` |
| Launch at login | Preferences › General | macOS login items (not in defaults) |
| Cursor support, tracking area | Preferences › Cursor | `mouseSupportEnabled`, `showTrackingArea` |

## Troubleshooting

| Problem | Fix |
|---|---|
| **The row is missing** | It may be hidden: press Control twice. Check the mascot icon is in the menu bar; if not, open the app again from `/Applications`. If every widget is off, the row shows only the buddy and **Customize ›** (or nothing, with Allow blank Touch Bar on); turn widgets back on in Preferences › Widgets. |
| **The Touch Bar is frozen or blank** (often after sleep or closing the lid) | Menu-bar icon › Row › **Relaunch Touch Bar…** (asks for an administrator password). **Reload Control Strip…** in the same menu restarts only the Control Strip and needs no password. |
| **Esc does nothing** | Allow the app in System Settings › Privacy & Security › Accessibility. After an update, remove it from that list and add it again. |
| **Now Playing is blank** | It shows only Spotify, and only while a track is playing or paused. If it shows **ALLOW**, tap it and turn on Spotify for Touchbar Customizations in Privacy & Security › Automation. |
| **Now Playing shows `?` instead of a cover** | Covers are on, but the cover isn't ready yet or couldn't be fetched (no internet, or a firewall blocking `i.scdn.co`). |
| **macOS says the app can't be opened** | See the first-launch table in [Install](#install). On macOS 15 and later, use Open Anyway or the `xattr` command. |
| **Launch at login doesn't stick** | Approve the app in System Settings › General › Login Items. |

## Project layout

```
App/                      the app: menu bar, preferences, row controller
├── Private/              the only place with private API (DFRFoundation, system-modal row)
├── Look/                 palette, pixel font, pixel text and controls
├── Widgets/              BuiltInWidgets registry; BuiltIn/ holds the six widgets
├── UI/                   preferences, menus, Touch Bar controllers, English strings
└── Bundle/               Info.plist, entitlements, assets, Credits.rtf
Relaunch/                 helper that relaunches the app
Packages/PockKit/         vendored PockKit (MIT), a local Swift package
ThirdParty/               third-party licences, UPSTREAM.md, the Silkscreen font (OFL)
Tools/Art/                Swift scripts that draw the pixel art (not shipped)
Tests/AppTests/           XCTest unit tests hosted by the app
project.yml               XcodeGen project definition
scripts/                  check.sh, build-release.sh, git hooks installer, gate tests
release-please-config.json  release-please settings (+ .release-please-manifest.json)
.github/workflows/        ci (pull requests), release-please (main)
.github/ISSUE_TEMPLATE/   bug report form
assets/                   README images
```

## Build & release

Developed with Xcode 26.1 (Swift 6.2, Swift language mode 5). Older Xcode versions have not been tested.

```bash
brew install xcodegen
xcodegen generate                       # creates TouchbarCustomizations.xcodeproj from project.yml
xcodebuild -scheme TouchbarCustomizations -configuration Debug build
xcodebuild -scheme AppTests test -destination 'platform=macOS'
swift test --package-path Packages/PockKit
scripts/check.sh                        # all CI gates: network, licences, secrets, attribution, tests, universal Release build
scripts/check.sh --fast                 # the same without the Xcode tests and Release build
```

The `.xcodeproj` is generated and not committed. CI runs `scripts/check.sh` on GitHub Actions. It has no Touch Bar, so Touch Bar behaviour is tested by hand on a Touch Bar Mac.

`scripts/build-release.sh` builds the universal Release app, ad-hoc signs and verifies it, and writes `TouchbarCustomizations-<version>.zip` and `SHA256SUMS.txt`.

**Versions come from [release-please](https://github.com/googleapis/release-please):**

1. Every merge to `main` updates a standing release pull request with the next version, worked out from the commit messages: `fix:` → patch, `feat:` → minor, `feat!:` or `BREAKING CHANGE` → major.
2. Merging that pull request tags `v<version>` and creates the GitHub release.
3. The zip and `SHA256SUMS.txt` from `scripts/build-release.sh` are then attached to that release by hand.

## Roadmap & feedback

- **Found a bug?** Open an issue with the [bug report](https://github.com/GaryCharbel/macos-touchbar-customizations/issues/new?template=bug.yml) form.
- **Security problem?** Report it privately through the repository's **Security** tab › **Report a vulnerability**, not in a public issue.

## Contributing

`main` is protected: no direct pushes, and changes land only through pull requests that pass the required `CI passed` check. Before opening a PR, run the same checks CI runs:

```bash
scripts/check.sh
```

## License

MIT, see [LICENSE](LICENSE).

Based on Pock by Pierluigi Galdi (MIT).

Third-party code and assets, with their licences in [`ThirdParty/licenses/`](ThirdParty/licenses) and their sources and commits in [`ThirdParty/UPSTREAM.md`](ThirdParty/UPSTREAM.md):

- [PockKit](https://github.com/pock/pockkit) (MIT), vendored in `Packages/PockKit/`.
- [Esc widget](https://github.com/pock/esc-widget) (MIT), adapted for the Esc widget.
- [STPrivilegedTask](https://github.com/sveinbjornt/STPrivilegedTask) (BSD 3-Clause), used by Relaunch Touch Bar….
- [Magnet](https://github.com/Clipy/Magnet), [Sauce](https://github.com/Clipy/Sauce) and [TinyConstraints](https://github.com/roberthein/TinyConstraints) (MIT), linked as Swift packages.
- [Silkscreen](https://github.com/googlefonts/silkscreen) (SIL Open Font License 1.1, The Silkscreen Project Authors), bundled with its licence in `ThirdParty/silkscreen/OFL.txt`.
