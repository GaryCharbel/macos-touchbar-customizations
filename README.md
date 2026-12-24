# Touchbar Customizations

[![Latest release](https://img.shields.io/github/v/release/GaryCharbel/macos-touchbar-customizations?label=download&color=8F7BE0)](https://github.com/GaryCharbel/macos-touchbar-customizations/releases/latest)
[![CI](https://github.com/GaryCharbel/macos-touchbar-customizations/actions/workflows/ci.yml/badge.svg)](https://github.com/GaryCharbel/macos-touchbar-customizations/actions/workflows/ci.yml)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-2A1B4D)](#install)
[![License: MIT](https://img.shields.io/badge/license-MIT-BBAAF5)](LICENSE)

A pixel-type row for the MacBook Pro **Touch Bar** that stays on screen **in every app**: your own **app launcher**, **Spotify's track** with its cover, **play / pause / skip buttons** and opt-in synced **lyrics**, a **volume** bar, a **battery** gauge, **Discord** with its unread count and **mute / deafen** buttons during a call, **Esc**, a pixel **clock** with the date and red seconds, and a small **mascot** whose mood follows your Mac.

<p align="center">
  <img src="assets/row-hero.gif" alt="Touchbar Customizations running on a Touch Bar in the full-width layout: ESC, Launcher app icons with red dots under the running apps, the volume speaker and bar, Discord in a call (unread dot, mic muted, headphones, channel GENERAL), the buddy mascot and the pixel clock ticking its red seconds" width="100%">
</p>

<p align="center"><b><a href="https://github.com/GaryCharbel/macos-touchbar-customizations/releases/latest">⬇ Download the latest release</a></b> · unzip, move to Applications · <a href="#install">install guide</a></p>

The system Touch Bar changes with every app, and macOS has no setting to keep your own buttons on it. This app gives you one row that stays put, with a Control Strip button and a double press of Control to switch back to the system bar. The look comes from the mascot on the wallpaper behind [MascotClock](https://github.com/GaryCharbel/rainmeter-widget): Silkscreen pixel type, violet and lavender, red only for what is live. It is tested by hand on an Intel MacBook Pro with macOS 15, and builds for Intel and Apple Silicon.

<p align="center">
  <img src="assets/row-playing.png" alt="The row with Spotify playing an Arabic song: ESC, the Launcher with Discord's icon, the pixelated album cover, the Arabic title in the system font over the artist in pixel type with a red progress line, the larger previous / pause / next buttons, the buddy in its music mood, the volume bar, the battery and the clock with the date above its red seconds" width="100%">
</p>

## What's new

- **v0.3.0**: synced **lyrics** for Spotify, off by default: a lyrics button on Now Playing opens a full-bar view where the buddy sings each line in time with the song, with Arabic shown right to left (the third opt-in network exception, see [Privacy](#privacy)). Arabic and other non-Latin titles and artists are drawn in the system font instead of question marks. Larger previous / play-pause / next buttons, each with its own finger-sized touch area. A new **Battery** widget, and the **date** above the clock's seconds. Fixes for double-Control while the screen is locked or the bar is dimmed, the Control Strip after unlocking, and touch feedback on Launcher, Discord and Now Playing.
- **v0.2.1**: fixes. After the app is force-quit or crashes, your own Touch Bar setting and the Control Strip come back. The Discord widget no longer reads Discord's buttons while the row is hidden or the screen is locked, and a row saved completely empty gets the default widgets once.
- **v0.2.0**: the **Discord** widget. Discord's icon opens Discord and shows its unread dot or count; during a call, mic and headphones buttons mute and deafen through Discord's own Touch Bar buttons. Optional **voice status** on the full-width row: the channel name and who is speaking, through a Discord app you register yourself. This adds the second opt-in network exception, off by default (see [Privacy](#privacy)).
- **v0.1.0**: first public release. Six built-in widgets (Esc, Launcher, Now Playing for Spotify, Volume, the buddy, the clock), two layouts, opt-in Spotify covers, a universal build and SHA-256 checksums.

All versions: [Releases](https://github.com/GaryCharbel/macos-touchbar-customizations/releases).

## What it does

Default order, left to right: Esc, Launcher, (space), Now Playing, Volume, Battery, Buddy, Clock. Discord is not in the default row; drag it in with **Customize row…** (it fits best right after Volume). Nothing below runs while the row is hidden. Each widget can be switched off in Preferences › Widgets.

### Esc

<img src="assets/esc.png" alt="ESC in pixel type" height="30">

`ESC` in pixel type. A tap sends the Escape key to the frontmost app. Needs Accessibility (see [Permissions](#permissions)).

### Launcher

<img src="assets/launcher.png" alt="Launcher app icons, with a red dot under each running app" height="30">

Your own app shortcuts as 28 pt icons, with a **red dot under each running app**. Tap to open the app or bring it forward. Pick, order and remove apps in **Manage widgets… › Launcher**. Updates when an app opens or quits.

### Now Playing

<img src="assets/now-playing.png" alt="Now Playing: pixelated cover, an Arabic title in the system font over the artist in pixel type, red progress line, previous / pause / next" height="30">

**Spotify's** title over artist (long ones scroll), a thin red progress line and **previous / play-pause / next** buttons, 18 pt tall, each with its own touch area (40 pt wide in Full width) so one touch presses one button. Titles and artists with letters the pixel font doesn't have, such as Arabic or Hebrew, are drawn in the system font, right to left where the script needs it; Latin titles stay in pixel type. Covers are **opt-in**, drawn as 15 × 15 pixel art in the mascot's palette (see [Privacy](#privacy)). A lyrics button is opt-in too (see [Lyrics](#lyrics)). Hidden while nothing plays. Updates on Spotify's playback events; the progress line moves once a second.

**Spotify only.** Apple Music and browsers are not supported: macOS 15.4 and later stop third-party apps from reading the system's now-playing information.

### Lyrics

<img src="assets/lyrics.png" alt="The lyrics view across the whole bar: the close button, the buddy singing with red notes, the previous line fading in violet and the current line in white on the right (made-up lines)" width="100%">
<img src="assets/lyrics-arabic.png" alt="The lyrics view with Arabic lines in the system font, mirrored: the current line on the right, the previous one fading towards the buddy (made-up lines)" width="100%">

Synced lyrics for the Spotify song that is playing. **Off by default**: turn on **Manage widgets… › Now Playing › Show lyrics (looks them up online)**. While it is on, the app asks LRCLIB for the song's timed lyrics, sending only the title, artist, album and length to `lrclib.net`; the lyrics are kept in memory only (see [Privacy](#privacy)). When LRCLIB has timed lyrics, a lyrics button appears after Now Playing's next button; its spot is kept even while it is hidden, so nothing on the row moves. A tap takes over the whole bar: the buddy sings on the left, each line bounces in from the right in time with the song, and the previous line fades behind it. Arabic lines use the system's Arabic font and the motion is mirrored. The ✕, a double press of Control, a track change, quitting Spotify or turning the switch off goes back to the row. The images above use made-up lines.

### Volume

<img src="assets/volume.png" alt="Pixel speaker and 16-step volume bar" height="30">

A pixel speaker and a **16-step bar**. Tap the speaker to mute, slide the bar to set the level. The bar turns red while the volume changes. Next to the Control Strip it gets narrower, down to the speaker alone when the row is full. Reacts to CoreAudio events, no polling.

### Battery

<img src="assets/battery.png" alt="The pixel battery icon, full, without the percentage" height="30">

A pixel battery filled to the current level, with the percentage when the row has room. It turns **red at 20% or less** and **blinks slowly at 10% or less** while on battery power (steady red with Reduce Motion on); a small bolt shows while charging. When the percentage would take the room Volume's draggable bar needs, and always next to the Control Strip, it shows the icon alone. It listens for power changes instead of polling, and a Mac without a battery shows nothing.

### Discord

<img src="assets/discord-call.png" alt="Discord in a call on the full-width row: the icon with the unread dot, the mic muted (slashed), the headphones, and the voice channel GENERAL" height="30">

- **The icon** is Discord's own. Tap it to open Discord, or bring it to the front if it is running.
- **Unread badge** on the icon's corner, copied from Discord's Dock badge: a dot for unread messages, a number for mentions (`9+` above 9). Read every 5 s, only while the row is visible and Discord is running. Never red.
- **Mute and deafen** during a call: a mic and a headphones button appear next to the icon. A tap presses Discord's own **Mute** or **Deafen** button on the Touch Bar, through Accessibility. The change is real: others in the call hear it. The mic is red only while it is live (in a call and not muted); a slash shows muted or deafened. The glyph changes only after Discord confirms the new state.
- **Voice status** (optional, off by default, full-width layout only): after the headphones, the voice channel's name, or the name of whoever is speaking with a red dot. It needs a Discord application of your own, see [Discord voice status](#discord-voice-status). While it is on, Now Playing's text gets narrower (66 pt instead of 162) and its buttons a little narrower so the row still fits.

Widths: nothing if Discord is not installed, 28 pt out of a call, 84 pt in a call, 190 pt in a call with voice status. Needs Accessibility; without it, the icon still opens Discord but the badge and buttons are hidden. Discord's Touch Bar labels are matched in English only (`Mute`, `Deafen`, `Disconnect`); with Discord in another language the call buttons don't appear. A label the app doesn't recognise leaves that button dim, and a dim button does nothing.

### Buddy

<img src="assets/buddy.png" alt="The buddy mascot" height="30">

The pixel mascot, 60 × 30 pt, with **moods that follow the Mac**: idle, music, muted, asleep and happy (see [The buddy](#the-buddy-moods)).

### Clock

<img src="assets/clock.png" alt="Pixel clock 2:21 with WED 23 in lavender above the red seconds" height="30">

Hours:minutes in chunky pixel digits with the **seconds in red**. The **date** ("MON 21") sits in lavender above the seconds. Follows the system 12/24-hour setting. Ticks once a second.

### Controls

- **Double-press Control** to switch between the row and the system Touch Bar. Preferences › "Default Touch Bar shows:" picks what the system bar shows when you switch to it.
- **Two layouts**, in Preferences › Layout:
  - **With Control Strip**: the row takes 781 pt and the system Control Strip stays on the right.
  - **Full width**: the row takes the whole 1085 pt bar.
- **Customize the row**: switch widgets on or off in Preferences › Widgets; rearrange them with **Customize row…** in Preferences or **Customize Touch Bar…** in the menu-bar menu. When every widget is off, the row shows the buddy and a **Customize ›** button, unless Allow blank Touch Bar is on.
- **Manage widgets…** in the menu holds each widget's own settings: Launcher apps, the Now Playing cover and lyrics switches, and Discord's status and voice-status sign-in.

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
security delete-generic-password -s com.garycharbel.touchbar-customizations.discord -a voice-status
```

The last line removes the Discord voice-status sign-in from your login keychain, if you connected one (turning the switch off also deletes it). To revoke it on Discord's side too: Discord › User Settings › Authorized Apps › Deauthorize.

### Permissions

The app asks only when a feature needs one. Each is listed in System Settings › Privacy & Security.

| Permission | Used for | When macOS asks |
|---|---|---|
| **Accessibility** | Esc: posting the Escape key to the frontmost app. Discord: reading the labels of Discord's own Touch Bar buttons (Mute, Deafen) and its Dock badge, and pressing those two buttons when you tap them. | The first time you tap Esc. Discord doesn't ask: **Manage widgets… › Discord** shows **NEEDS ACCESSIBILITY** and a button that opens the settings page. |
| **Automation › Spotify** | Now Playing only: reading Spotify's track and sending play, pause and skip. | The first time Now Playing talks to Spotify. If you said no, the widget shows **ALLOW**; tap it to open the Automation settings. |
| **Administrator password** | **Relaunch Touch Bar…** in the menu's Row section, which restarts the system's `TouchBarServer`. | Each time you use that item. Nothing else asks for it. |

Each build is ad-hoc signed, so macOS sees an updated app as a new one. After an update, remove Touchbar Customizations from the Accessibility list (**−**) and add it again, or Esc and Discord stop working.

### Privacy

- **No network connections, with three exceptions you can turn off** (all are off on a fresh install):
  - when **Manage widgets… › Now Playing › Show Spotify album covers** is on, the app downloads the current track's cover from Spotify's image server `i.scdn.co` over HTTPS, only when the track changes. The request carries no cookies and no account data; the image is kept in memory only. Redirects are refused. Until a cover is ready, or if it can't be fetched, a violet `?` stands in.
  - when **Manage widgets… › Discord › Show voice channel** is on, the app signs in to your own Discord application: after you approve Discord's prompt, and again only when the sign-in expires, it sends one HTTPS request to `discord.com/api/oauth2/token` (PKCE, no client secret). The resulting token is kept in your login keychain, which does not sync to iCloud, and deleted when you turn the switch off.
  - when **Manage widgets… › Now Playing › Show lyrics (looks them up online)** is on, the app looks up the current song's timed lyrics on LRCLIB: an HTTPS `GET` to `lrclib.net/api/get` with the song's title, artist, album and length, when the track changes (and once for the song already playing when you turn the switch on). If LRCLIB has no match, one more request goes without the album. If LRCLIB says to slow down (429), that song gets no lyrics. The request carries no cookies and no account data; the lyrics are kept in memory only and gone when you quit. Redirects are refused, and like a 429 they leave that song without lyrics. Each request carries the User-Agent `Touchbar Customizations/<version> (github.com/GaryCharbel/macos-touchbar-customizations)`.

  With all three switches off, the app makes no network requests at all. There is no account, server, sync, updater or widget download.
- **Local socket.** Everything else the voice status shows (channel and speaker names) comes from the Discord app on your Mac over a local socket and is kept in memory only. It is a Unix-domain socket that Discord itself opens in your user's temporary folder; the app opens it only while the switch is on and the Discord widget is on the visible row.
- **Keychain.** The Discord token is one item in your login keychain (service `com.garycharbel.touchbar-customizations.discord`), readable on this Mac only, after first unlock. It is never written to preferences or logs. The app never reads Discord's own tokens, accounts or cookies.
- **Accessibility.** The app uses macOS Accessibility to post the Esc key and, for the Discord widget, to read the labels of Discord's own Touch Bar buttons (Mute, Deafen) and Discord's Dock badge, and to press those two buttons when you tap them. It reads nothing else from Discord and never reads its log, messages, accounts or tokens.
- **No telemetry**, analytics, crash reporting, account, updater or widget downloads.
- **Settings stay on your Mac**, in `~/Library/Preferences/com.garycharbel.touchbar-customizations.plist`.
- CI fails the build if network APIs appear anywhere except the cover-fetching file, the Discord sign-in file and the lyrics file, if any of them names a host but its own (`i.scdn.co`, `discord.com`, `lrclib.net`), or if a socket is opened anywhere but the Discord local-RPC file.

### Discord voice status

Optional. It shows your voice channel's name, or who is speaking, after Discord's mute and deafen buttons. It works only in the **Full width** layout. Discord currently allows the local voice API (RPC) only for an application's owner and the testers it lists, so you register your own application; the app ships no client ID. About 5 minutes:

1. Open the [Discord Developer Portal](https://discord.com/developers/applications), signed in as yourself, and choose **New Application**. Any name works.
2. On its **OAuth2** page, copy the **Client ID** (it is not a secret). Under **Redirects**, add `http://127.0.0.1` and save. Don't copy or reset the Client Secret; the app never uses one.
3. Turn on **Public Client** on the same page. The app signs in without a client secret, so Discord needs this setting.
4. In Touchbar Customizations, open **Manage widgets… › Discord**, turn on **Show voice channel**, paste the Client ID, and type `http://127.0.0.1` as the redirect URI.
5. Press **CONNECT**. Discord shows a prompt naming your application and its two permissions (`rpc`, `rpc.voice.read`). Press **Authorize**. The pane shows **CONNECTED**.
6. Join a voice channel: the row shows the channel's name, and the speaker's name with a red dot while someone talks.

Your Discord account must be the application's owner or one of its testers; anyone else gets **SIGN-IN FAILED**. To undo: turn the switch off (the token is deleted), then Discord › User Settings › Authorized Apps › **Deauthorize**.

## How it works

```mermaid
flowchart LR
    A[Menu-bar app<br/>AppDelegate, AppController] --> B[Row controller<br/>layout, Control Strip]
    B --> C[Built-in widget registry<br/>Esc, Launcher, Clock, Buddy,<br/>Now Playing, Volume, Battery, Discord]
    C --> D[PockKit<br/>widget base classes]
    B --> E[Private Touch Bar API<br/>DFRFoundation, system-modal row]
    E --> F[(TouchBarServer)]
    C -. Apple Events .-> G[Spotify]
    C -. CGEvent .-> H[Frontmost app: Escape key]
    C -. CoreAudio .-> I[Output volume]
    C -. Accessibility .-> J[Discord app<br/>Touch Bar buttons, Dock badge]
    C -. local socket, opt-in .-> J
    C -. HTTPS sign-in, opt-in .-> K[(discord.com)]
    C -. HTTPS covers, opt-in .-> L[(i.scdn.co)]
    C -. HTTPS lyrics, opt-in .-> M[(lrclib.net)]
```

The app is one menu-bar process. Its widgets are compiled in and listed in `App/Widgets/BuiltInWidgets.swift`; nothing is loaded from disk.

### The row: staying on screen in every app

macOS has no public API for a Touch Bar row that stays in every app. The app presents its row as a **system-modal Touch Bar** through DFRFoundation, the private framework behind the Touch Bar.

Details that matter:
- **All private calls live in `App/Private/`.** Everything else uses public API.
- **A missing Touch Bar is not an error.** With the lid closed, on an external display only, or while `TouchBarServer` restarts, the app skips presenting the row instead of crashing. If the row doesn't come back, use Relaunch Touch Bar… (see [Troubleshooting](#troubleshooting)).
- **Nothing runs off screen.** The clock, buddy, Now Playing, Volume, Battery and Discord start only while the row is visible and stop when it is hidden.
- Because it uses undocumented API, a macOS update can break it, and it can't be sold on the Mac App Store.

### Now Playing: talking to Spotify

The system now-playing API returns nothing to third-party apps on macOS 15.4 and later, so the widget asks **Spotify directly through Apple Events**. It refreshes when Spotify posts a playback change and when Spotify opens or quits; between events, only the progress line moves, once a second. The buttons send Spotify's own play-pause, next and previous commands.

With covers on, each cover is shrunk to **15 × 15 pixels** and mapped onto six colours of the mascot's palette, so it reads as pixel art on the bar.

### Discord: its own Touch Bar buttons

During a call, Discord puts its own **Mute** and **Deafen** buttons on the Touch Bar. The widget reads those buttons' labels through Accessibility, and a tap sends one press to the matching button, at most one every 300 ms. It matches buttons by their exact label, never by position, so it never presses Disconnect or anything it doesn't recognise. An Accessibility observer on Discord wakes the widget when the buttons change, with a 5 s re-read as a fallback while the row is visible. The unread badge is the label macOS shows on Discord's Dock icon.

Voice status uses Discord's local RPC instead: a Unix-domain socket Discord opens on your Mac. The app sends four commands only: `AUTHORIZE`, `AUTHENTICATE`, `GET_SELECTED_VOICE_CHANNEL` and `SUBSCRIBE` (to voice-channel and speaking events). None of them changes your Discord settings; mute and deafen stay on the Accessibility path. Speaking events redraw at most 10 times a second, and a name stays 1 s after its speaker stops, so the text doesn't flicker. With Reduce Motion on, long names are cut instead of scrolling.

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

- **The type comes from the art.** [Silkscreen](https://github.com/googlefonts/silkscreen), drawn on a 2 × 2 pixel grid so the edges stay crisp on the 2170 × 60 px bar. Letters Silkscreen doesn't have (Arabic, Hebrew and others) fall back to the system font rather than showing `?`.
- **One accent colour.** Everything is violet and lavender (`#5A3FB0`, `#B7A3FF`, `#BBAAF5`). Red (`#FF2E3A`) marks only what is live or changing: the clock's seconds, running-app dots, the progress line, the volume bar while it moves, Discord's mic while it is live, the speaking dot, and the buddy's eyes.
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
| Lyrics lookup (off by default) | Manage widgets… › Now Playing › Show lyrics | `nowPlayingLyricsEnabled` |
| Discord voice status (off by default) | Manage widgets… › Discord › Show voice channel | `discordVoiceStatusEnabled` |
| Discord client ID and redirect URI | Manage widgets… › Discord | `discordClientID`, `discordRedirectURI` (the sign-in token is in the keychain, not in defaults) |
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
| **No lyrics button** | Turn on Manage widgets… › Now Playing › Show lyrics. The button appears only when LRCLIB has timed lyrics for the song; a song without them, or a lookup LRCLIB refused, gets none. Its spot stays empty so the row doesn't move. |
| **Discord shows only its icon** | The mute and deafen buttons appear only during a call. If **Manage widgets… › Discord** says **NEEDS ACCESSIBILITY**, use its button to allow the app. Discord's interface must be in English. |
| **Discord's mic or headphones are dim** | The app couldn't read that button's label from Discord. A dim button does nothing; it comes back when Discord shows a label it knows. |
| **Discord isn't on the row** | It is not in the default row. Drag it in with **Customize row…**. If Discord is not installed, the widget takes no room and the pane says **DISCORD NOT FOUND**. |
| **No voice status** | It shows only in the Full width layout, in a call, with Show voice channel on and the pane saying **CONNECTED**. **WAITING FOR DISCORD** means Discord isn't running or hasn't answered yet. **SIGN-IN FAILED**: check the Client ID, the `http://127.0.0.1` redirect and that Public Client is on, check you are the application's owner or tester, then press **CONNECT** again. |
| **macOS says the app can't be opened** | See the first-launch table in [Install](#install). On macOS 15 and later, use Open Anyway or the `xattr` command. |
| **Launch at login doesn't stick** | Approve the app in System Settings › General › Login Items. |

## Project layout

```
App/                      the app: menu bar, preferences, row controller
├── Private/              the only place with private API (DFRFoundation, system-modal row)
├── Look/                 palette, pixel font, pixel text and controls
├── Widgets/              BuiltInWidgets registry; BuiltIn/ holds the eight widgets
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
