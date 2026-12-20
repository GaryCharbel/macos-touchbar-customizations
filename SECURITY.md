# Security & privacy

## Data

- Touchbar Customizations makes **no network connections, with two exceptions
  you can turn off** (both are off on a fresh install):
  - when Manage widgets… › Now Playing › "Show Spotify album covers" is on,
    it downloads the current track's cover from Spotify's image server
    `i.scdn.co` over HTTPS, only when the track changes. The request carries
    no cookies and no account data; the image is kept in memory only.
  - when Manage widgets… › Discord › "Show voice channel" is on, it signs in
    to your own Discord application: after you approve Discord's prompt, and
    again only when the sign-in expires, it sends one HTTPS request to
    `discord.com/api/oauth2/token` (PKCE, no client secret). The resulting
    token is kept in your login keychain, which does not sync to iCloud, and
    deleted when you turn the switch off.
    Everything else (channel and speaker names) comes from the Discord app on
    your Mac over a local socket and is kept in memory only.

  With both switches off, the app makes no network requests at all. There is
  no account, server, sync, updater or widget download.
- **No telemetry.** Nothing is sent anywhere, and the app keeps no logs of what
  you do. `scripts/check.sh` fails if network APIs appear anywhere except the
  cover-fetching file and the Discord sign-in file, if either names any host
  but its own (`i.scdn.co`, `discord.com`), or if a socket is opened anywhere
  but the Discord local-RPC file.
- Settings (which widgets are on, their order, the Launcher's apps) are stored in
  the user's preferences for the bundle id `com.garycharbel.touchbar-customizations`
  and never leave the Mac.
- **Accessibility.** The app uses macOS Accessibility to post the Esc key
  and, for the Discord widget, to read the labels of Discord's own Touch Bar
  buttons (Mute, Deafen) and Discord's Dock badge, and to press those two
  buttons when you tap them. It reads nothing else from Discord and never
  reads its log, messages, accounts or tokens.

## Private API

Keeping a row on the Touch Bar in every app needs undocumented Apple interfaces
(DFRFoundation and system-modal `NSTouchBar` presentation), the same ones Pock
uses. They live only in `App/Private/`. A macOS update can change or remove them;
there is no public alternative. The app cannot be offered on the App Store.

## Signing

Releases are universal builds signed ad hoc, not notarized (that needs a paid
Apple developer account), so macOS Gatekeeper blocks the first launch:

- macOS 13 and 14: right-click the app, choose Open, and confirm.
- macOS 15 and later: open the app once, then go to System Settings › Privacy &
  Security and click Open Anyway (shown for about an hour after the blocked
  launch), then click Open Anyway in the dialog and authenticate. Or run
  `xattr -dr com.apple.quarantine "/Applications/Touchbar Customizations.app"`.

Each release publishes a `SHA256SUMS.txt`; check the download with
`shasum -a 256 -c SHA256SUMS.txt` before opening it.

## Repository

- `.gitignore` excludes logs, crash reports, `.env*`, certificates and key files.
- CI fails if a secrets file is tracked.
- Swift package dependencies are pinned to exact versions.
- Third-party code and fonts are listed with their licences in
  `ThirdParty/UPSTREAM.md` (MIT, BSD 3-Clause and SIL OFL 1.1).

## Reporting

Report anything security-relevant through GitHub private vulnerability reporting
(the repository's Security tab, "Report a vulnerability"), not in a public issue.
