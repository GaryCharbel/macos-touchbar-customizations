# Upstream sources

The Pock, PockKit and esc-widget sources were committed unedited on 2026-12-18, so that every later
change shows up as a diff; see "Changes after import" for what changed since. The Silkscreen files
are byte-identical copies. Magnet, Sauce and TinyConstraints are linked Swift packages, not copied;
only their licence files are kept here.
Pock, PockKit, esc-widget, Magnet, Sauce and TinyConstraints are MIT licensed; STPrivilegedTask (inside Pock's sources) is BSD 3-Clause and Silkscreen is SIL OFL 1.1.

| Repo | Commit | Licence | Source path | Destination | Imported |
|------|--------|---------|-------------|-------------|----------|
| https://github.com/pock/pock (Pock 0.9.0) | 127aac1986e2dc5a3d6995ddbd35e19bf2f0c85a | MIT, (c) 2017 Pierluigi Galdi | `Pock/` | `App/` | 2026-12-18 |
| https://github.com/pock/pock | 127aac1986e2dc5a3d6995ddbd35e19bf2f0c85a | MIT | `Relaunch/` | `Relaunch/` | 2026-12-18 |
| https://github.com/pock/pock | 127aac1986e2dc5a3d6995ddbd35e19bf2f0c85a | MIT | `LICENSE.md` | `ThirdParty/licenses/pock-LICENSE.md` | 2026-12-18 |
| https://github.com/pock/pockkit | 335bc4c0edb4c9ad1beabe294f70cd39300dc577 | MIT, (c) 2019 Pock | everything except `.git/` | `Packages/PockKit/` (LICENSE also copied to `ThirdParty/licenses/pockkit-LICENSE`) | 2026-12-18 |
| https://github.com/pock/esc-widget | 811ccdf3df56cc67fc94644727ebe2f74c3346c6 | MIT, (c) 2020 Pierluigi Galdi | `Esc/`, `LICENSE.md`, `Podfile`, `README.md` | `App/Widgets/BuiltIn/Esc/EscWidget.swift` (adapted; the rest of the folder was deleted, see below) | 2026-12-18 |
| https://github.com/sveinbjornt/STPrivilegedTask | version as vendored in Pock 0.9.0 (no commit recorded in the file headers; copyright 2009-2017) | BSD 3-Clause, (c) 2009-2017 Sveinbjorn Thordarson | `STPrivilegedTask.h`, `STPrivilegedTask.m`, unedited; they arrived inside `Pock/` and sit at `App/Utilities/STPrivilegedTask/`. Used by `App/Private/TouchBarHelper.swift` (via the bridging header) for Row > Relaunch Touch Bar | licence text in `ThirdParty/licenses/stprivilegedtask-LICENSE` and in `App/Bundle/Credits.rtf` | 2026-12-18 (noticed 2026-12-19) |
| https://github.com/google/fonts, path `ofl/silkscreen/` (font project https://github.com/googlefonts/silkscreen; Silkscreen Regular and Bold, font version 1.001) | 8b0a1d0f5983c89bc2b93f1b5fb55f9e252744b5 | SIL OFL 1.1, (c) 2001 The Silkscreen Project Authors | `ofl/silkscreen/Silkscreen-Regular.ttf` (SHA-256 `c845473330b94c2079ce9af01c51ac8ba2d99c24f4d14c039843bbb8e642ebd8`), `ofl/silkscreen/Silkscreen-Bold.ttf` (SHA-256 `768476aa712d4f5c3e18d3bce80f980a8bd3f72b7094d22ec5e768df3acfed61`), `ofl/silkscreen/OFL.txt` (SHA-256 `86c5e9c9382cdcc5948704fdfe60f2aa164a719746931219a42736ecd9cefbd3`); byte-identical to google/fonts@8b0a1d0 | `ThirdParty/silkscreen/`, bundled in the app under `Contents/Resources/Fonts` | 2026-12-19 |
| https://github.com/Clipy/Magnet | 3.5.0 (pinned in `project.yml`) | MIT, (c) 2015-2020 Clipy Project | none copied; linked as a Swift package | `ThirdParty/licenses/magnet-LICENSE` | 2026-12-19 |
| https://github.com/Clipy/Sauce | 2.5.2 (pinned in `project.yml`) | MIT, (c) 2015-2026 Clipy Project | none copied; linked as a Swift package (Magnet's dependency) | `ThirdParty/licenses/sauce-LICENSE` | 2026-12-19 |
| https://github.com/roberthein/TinyConstraints | 4.0.2 (pinned in `project.yml` and `Packages/PockKit/Package.swift`) | MIT, (c) 2017 Robert-Hein Hooijmans | none copied; linked as a Swift package | `ThirdParty/licenses/tinyconstraints-LICENSE` | 2026-12-19 |

## Not imported

From pock/pock: `QLPockWidget/`, `Pock.xcodeproj`, `Pock.xcworkspace`, `Podfile`, `.github/`, translated READMEs, and other repo-root files.
`.DS_Store` and `xcuserdata/` are excluded everywhere.

## Never copy

The pock widgets `dock-widget`, `control-center-widget`, `status-widget` and `weather-widget` have no licence. They must never be copied into this repository.

## Re-import note

`Packages/PockKit/PockKit/Resources/PockKit.docc/PockKit.md` is force-added (`git add -f`). Upstream's own `.gitignore` (line 28) ignores `PockKit/Resources/PockKit.docc/`, yet upstream tracks that file. A plain `git add` skips it silently, so re-imports need `-f`.

## Changes after import (build: XcodeGen, no CocoaPods)

- `Packages/PockKit/PockKit.podspec` deleted (no CocoaPods).
- `Packages/PockKit/README.md` replaced by a short note without links (CocoaPods install steps and badges removed).
- Source-header credit links removed (no URLs in sources).
- Launch at Login and the scrolling label are original code (2026-12-19).
- `PKScrollingLabel.isRightToLeft`: original code for right-to-left scrolling (2026-12-23).
- `PKTouchBarMouseController.makeDraggingInfoView(filepath:)` added, so the app can draw the dragged-file label in its own look (2026-12-19).
- `PKScrollingLabel` (original code, see above): a paused label that overflows keeps its scroll offset, the cap height is measured once per font, drawing is clipped to the label's bounds, and a read-only `isScrolling` was added (2026-12-19).
- `PKTouchBarMouseController` (`Packages/PockKit/PockKit/Sources/Controllers/`), 2026-12-19:
  - `parentView` is now `NSView?` instead of `NSView!`; every use is guarded, so a process with no Touch Bar view no longer traps (`cc82ad4`).
  - `present()` reads `isVisible` before calling `super.present()`, so `didLoad()` runs on the first present (`fa00195`).
  - `reloadScreenEdgeController()` tears the old edge controller down before building a new one, so only one is ever live. The new `makeScreenEdgeController(parentView:)` builds it and can be overridden; this is the seam the app and the tests use (`fa00195`).
- `PKTouchBarController.executeTouchBarHelperMethod` finds the app's helper class by the fixed Objective-C name `PKTouchBarHelper` (new `touchBarHelperClassName`) instead of building it from `CFBundleName`, and checks that it responds to the selector (`ca662bd`).
- `PKDetailView` and `PKDraggingInfoView` use `PKScrollingLabel` in place of the unlicensed `ScrollingTextView` (`d7241c1`). Default scroll speed 4 became 20 (points per second); `numberOfLoop` was dropped; `setup(string:)` became `text =`; `PKDetailView` reads widths from `stringSize`. The docc symbol list now names `PKScrollingLabel` instead of `ScrollingTextView`.
- The `PKScrollingLabel` fixes listed above landed in `05ee985` (paused offset, cap-height cache) and `c967f84` (clip to bounds).
- `PKScreenEdgeBaseController.swift` deleted (unused, 200 lines) and its entry removed from `PockKit.docc/PockKit.md` (`ee0e02b`).
- `PKWidgetPreference` (`Packages/PockKit/PockKit/Sources/Protocols/PKWidgetPreference.swift`) gains `@objc optional var hasResettableSettings: Bool { get }`, so a preference pane with nothing to reset can hide Manage widgets' reset button; panes that don't implement it keep the button (`28ce330`, 2026-12-20).
- `Packages/PockKit/Package.swift`: platform raised from `.macOS(.v10_14)` to `.macOS(.v13)` to match the app's deployment target, with `swift-tools-version` raised from 5.0 to 5.7 because `.v13` needs it (issue #12, 2026-12-21). No `#available` checks in the sources were affected.
- `Relaunch/main.swift`: the two `NSLog` strings changed from `[Pock][Relaunch]: Pock ...` to `[TBC][Relaunch]: Touchbar Customizations ...` (`ee0e02b`). Nothing else in `Relaunch/` changed.

## Esc widget moved into the app (Task 5)

The Esc widget (`App/Widgets/BuiltIn/Esc/EscWidget.swift`) is adapted from pock/esc-widget@811ccdf. Its key sender, derived from ESCapey by Brian Michel (MIT) through Pock's widget, was replaced on 2026-12-19 (`a38c7b9`) by `EscapeKeyPoster.swift`, original code that posts the key with `CGEventPost`. `KeySender.swift`, `KeySenderHelper.c` and `KeySenderHelper.h` were deleted, with the C helper's bridging import. `ThirdParty/esc-widget/` was deleted; its licence is kept as `ThirdParty/licenses/esc-widget.md`. Widgets are no longer loaded from `~/Library/Application Support/Pock/Widgets`; the registry is `App/Widgets/BuiltInWidgets.swift`.
