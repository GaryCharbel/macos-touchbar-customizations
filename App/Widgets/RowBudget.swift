//
//  RowBudget.swift
//  Touchbar Customizations
//
//  Row-width sums per layout, so the Volume widget picks the widest style that fits.
//  No state of its own: the sums are pure, and the saved row is read through a store
//  the caller passes in (`Preferences.store` in the app, in memory in tests).
//  Now Playing counts at its playing width (from its own
//  functions), so the volume style does not jump when Spotify starts or stops.
//  Only the items on the row count: the row AppKit saved after Customize, or the
//  default row when nothing was saved.
//

import AppKit

enum RowBudget {

	/// Between neighbouring items.
	static let itemGap: CGFloat = 8
	static let escWidth: CGFloat = 60
	static let buddyWidth: CGFloat = 60
	static let clockWidth: CGFloat = 135
	static let launcherIcon: CGFloat = 28
	static let launcherGap: CGFloat = 8
	/// Discord at its in-call width, so Volume's style doesn't jump when a call starts.
	static let discordWidth: CGFloat = 84
	/// In full width with voice status on: the in-call width plus the 6 pt gap and the
	/// 100 pt text window.
	static let discordVoiceStatusWidth: CGFloat = 190

	/// 1085 pt full width, 781 pt next to the Control Strip.
	static func limit(_ layout: LayoutStyle) -> CGFloat {
		switch layout {
		case .fullWidth: return 1085
		case .withControlStrip: return 781
		}
	}

	/// n x 28 + (n - 1) x 8 pt; 0 for no apps.
	static func launcherWidth(apps: Int) -> CGFloat {
		guard apps > 0 else {
			return 0
		}
		return CGFloat(apps) * launcherIcon + CGFloat(apps - 1) * launcherGap
	}

	/// Where AppKit saves the row after Customize, keyed by the row's customization identifier.
	static let savedRowKey = "NSTouchBarConfig: \(NSTouchBar.CustomizationIdentifier.row)"

	/// The item identifiers on the saved row, in order; nil when nothing (or nothing
	/// readable) was saved, so NSTouchBar shows the default row.
	static func savedRow(in store: PreferencesStoring) -> [String]? {
		guard let config = store.object(forKey: savedRowKey) as? [String: Any] else {
			return nil
		}
		return config["CurrentItems"] as? [String]
	}

	/// The enabled built-ins other than Volume that are on the row, plus 8 pt between
	/// neighbouring items. `disabled` holds full widget identifiers; `onRow` the item
	/// identifiers on the row, nil for the default row (every enabled widget). Discord is
	/// not in the default row: it counts (at its in-call width) only when `onRow` holds it
	/// and `discordInstalled` (called only then) says Discord is there. With Discord's voice
	/// status on, in full width, Discord counts 190 pt and Now Playing's window is 152 pt.
	static func widthWithoutVolume(layout: LayoutStyle, launcherApps: Int, coversOn: Bool, disabled: Set<String>,
								   onRow: Set<String>? = nil, discordInstalled: () -> Bool = { false },
								   voiceStatusOn: Bool = false) -> CGFloat {
		let window = NowPlayingWidget.textWindow(layout: layout, launcherApps: launcherApps, coversOn: coversOn,
												 voiceStatusOn: voiceStatusOn)
		let discord = voiceStatusOn && layout == .fullWidth ? discordVoiceStatusWidth : discordWidth
		let items: [(String, CGFloat)] = [
			(BuiltInWidgets.escIdentifier, escWidth),
			(BuiltInWidgets.launcherIdentifier, launcherWidth(apps: launcherApps)),
			(BuiltInWidgets.nowPlayingIdentifier, NowPlayingWidget.width(textWindow: window, coversOn: coversOn)),
			(BuiltInWidgets.buddyIdentifier, buddyWidth),
			(BuiltInWidgets.clockIdentifier, clockWidth),
			(BuiltInWidgets.discordIdentifier, discordCounts(onRow: onRow, installed: discordInstalled) ? discord : 0)
		]
		let widths = items.filter { !disabled.contains($0.0) && onRow?.contains($0.0) != false && $0.1 > 0 }.map(\.1)
		guard !widths.isEmpty else {
			return 0
		}
		return widths.reduce(0, +) + CGFloat(widths.count - 1) * itemGap
	}

	private static func discordCounts(onRow: Set<String>?, installed: () -> Bool) -> Bool {
		guard let onRow, onRow.contains(BuiltInWidgets.discordIdentifier) else {
			return false
		}
		return installed()
	}

	/// The widest style with `widthWithoutVolume + 8 + width <= limit`: wide only in full
	/// width, then narrow, else the speaker alone (NSTouchBar then sheds `.low` items).
	static func volumeStyle(layout: LayoutStyle, widthWithoutVolume: CGFloat) -> VolumeStyle {
		let candidates: [VolumeStyle] = layout == .fullWidth ? [.wide, .narrow] : [.narrow]
		return candidates.first { widthWithoutVolume + itemGap + $0.width <= limit(layout) } ?? .glyphOnly
	}

}
