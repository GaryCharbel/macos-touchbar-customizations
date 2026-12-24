//
//  BuiltInWidgets.swift
//  TouchbarCustomizations
//

import AppKit
import PockKit

/// Static registry of the widgets compiled into the app. Nothing is loaded from disk.
enum BuiltInWidgets {

	static let escIdentifier = "com.garycharbel.touchbar-customizations.esc"
	static let launcherIdentifier = "com.garycharbel.touchbar-customizations.launcher"
	static let clockIdentifier = "com.garycharbel.touchbar-customizations.clock"
	static let buddyIdentifier = "com.garycharbel.touchbar-customizations.buddy"
	static let nowPlayingIdentifier = identifier("now-playing")
	static let volumeIdentifier = identifier("volume")
	static let discordIdentifier = identifier("discord")
	static let batteryIdentifier = identifier("battery")

	static let identifierPrefix = "com.garycharbel.touchbar-customizations."

	/// The full identifier of a built-in widget from its short name (`esc`, `launcher`, ...).
	static func identifier(_ short: String) -> String {
		return identifierPrefix + short
	}

	static let all: [PKWidgetInfo] = [
		PKWidgetInfo(builtIn: EscWidget.self, identifier: escIdentifier, name: "Esc", version: "1.0", visibilityPriority: .high),
		PKWidgetInfo(builtIn: LauncherWidget.self, identifier: launcherIdentifier, name: "Launcher", version: "1.0", preferences: LauncherPreferencesViewController.self, visibilityPriority: .high),
		PKWidgetInfo(builtIn: PixelClockWidget.self, identifier: clockIdentifier, name: "Clock", version: "1.0", visibilityPriority: .normal),
		PKWidgetInfo(builtIn: BuddyWidget.self, identifier: buddyIdentifier, name: "Buddy", version: "1.0", visibilityPriority: .low),
		PKWidgetInfo(builtIn: NowPlayingWidget.self, identifier: nowPlayingIdentifier, name: "Now Playing", version: "1.0", preferences: NowPlayingPreferencesViewController.self, visibilityPriority: .low),
		PKWidgetInfo(builtIn: VolumeWidget.self, identifier: volumeIdentifier, name: "Volume", version: "1.0", visibilityPriority: .normal),
		PKWidgetInfo(builtIn: DiscordWidget.self, identifier: discordIdentifier, name: "Discord", version: "1.0", preferences: DiscordPreferencesViewController.self, visibilityPriority: .normal),
		PKWidgetInfo(builtIn: BatteryWidget.self, identifier: batteryIdentifier, name: "Battery", version: "1.0", visibilityPriority: .normal)
	]

	/// Default row order, by short name. `nil` is the flexible space. Discord is not in it:
	/// Gary adds it to his own row after Volume.
	private static let defaultOrder: [String?] = ["esc", "launcher", nil, "now-playing", "volume", "battery", "buddy", "clock"]

	/// The registered, enabled widgets in the default order. The flexible space is kept
	/// only when an item sits on both sides of it.
	static func defaultRow(registered: [String], disabled: Set<String>) -> [NSTouchBarItem.Identifier] {
		let enabled = Set(registered).subtracting(disabled)
		let row: [NSTouchBarItem.Identifier] = defaultOrder.compactMap { short in
			guard let short = short else { return .flexibleSpace }
			let full = identifier(short)
			return enabled.contains(full) ? NSTouchBarItem.Identifier(full) : nil
		}
		guard let space = row.firstIndex(of: .flexibleSpace),
			  row[..<space].isEmpty == false, row[(space + 1)...].isEmpty == false else {
			return row.filter { $0 != .flexibleSpace }
		}
		return row
	}

	static var defaultRow: [NSTouchBarItem.Identifier] {
		return defaultRow(registered: all.map(\.bundleIdentifier), disabled: Set(Preferences[.disabledWidgets] as [String]))
	}

}
