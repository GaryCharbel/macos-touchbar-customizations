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
	static let escWidth: CGFloat = 64
	static let buddyWidth: CGFloat = 60
	static let clockWidth: CGFloat = 131
	static let launcherIcon: CGFloat = 28
	static let launcherGap: CGFloat = 8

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
	/// identifiers on the row, nil for the default row (every enabled widget).
	static func widthWithoutVolume(layout: LayoutStyle, launcherApps: Int, coversOn: Bool, disabled: Set<String>,
								   onRow: Set<String>? = nil) -> CGFloat {
		let window = NowPlayingWidget.textWindow(layout: layout, launcherApps: launcherApps, coversOn: coversOn)
		let items: [(String, CGFloat)] = [
			(BuiltInWidgets.escIdentifier, escWidth),
			(BuiltInWidgets.launcherIdentifier, launcherWidth(apps: launcherApps)),
			(BuiltInWidgets.nowPlayingIdentifier, NowPlayingWidget.width(textWindow: window, coversOn: coversOn)),
			(BuiltInWidgets.buddyIdentifier, buddyWidth),
			(BuiltInWidgets.clockIdentifier, clockWidth)
		]
		let widths = items.filter { !disabled.contains($0.0) && onRow?.contains($0.0) != false && $0.1 > 0 }.map(\.1)
		guard !widths.isEmpty else {
			return 0
		}
		return widths.reduce(0, +) + CGFloat(widths.count - 1) * itemGap
	}

	/// The widest style with `widthWithoutVolume + 8 + width <= limit`: wide only in full
	/// width, then narrow, else the speaker alone (NSTouchBar then sheds `.low` items).
	static func volumeStyle(layout: LayoutStyle, widthWithoutVolume: CGFloat) -> VolumeStyle {
		let candidates: [VolumeStyle] = layout == .fullWidth ? [.wide, .narrow] : [.narrow]
		return candidates.first { widthWithoutVolume + itemGap + $0.width <= limit(layout) } ?? .glyphOnly
	}

}
