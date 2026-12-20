//
//  LauncherStore.swift
//  Touchbar Customizations
//
//  The Launcher's app list: bundle identifiers, in order, kept in `Preferences`.
//

import AppKit

extension NSNotification.Name {
	/// The Launcher's app list changed.
	static let launcherAppsDidChange = NSNotification.Name("launcherAppsDidChange")
	/// The Launcher opened an app; `object` is its bundle identifier.
	static let launcherDidOpenApp = NSNotification.Name("launcherDidOpenApp")
}

/// What the Launcher needs from the system. `NSWorkspace` in the app, a fake in tests.
protocol AppLocating {
	func urlForApplication(withBundleIdentifier: String) -> URL?
	func icon(forFile path: String) -> NSImage
	func isRunning(bundleIdentifier: String) -> Bool
	func openApplication(at url: URL)
}

extension NSWorkspace: AppLocating {

	func isRunning(bundleIdentifier: String) -> Bool {
		return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty == false
	}

	/// Opens the app, or brings it forward when it is already running.
	func openApplication(at url: URL) {
		openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
			if let error = error {
				Roger.error("[Launcher] Can't open \(url.lastPathComponent): \(error.localizedDescription)")
			}
		}
	}

}

struct LauncherApp: Equatable {
	let bundleIdentifier: String
	let name: String
	/// `nil` when the app isn't installed: it is skipped on the row but stays in the list.
	let url: URL?
}

final class LauncherStore {

	let locator: AppLocating
	private let notificationCenter: NotificationCenter

	init(locator: AppLocating = NSWorkspace.shared, notificationCenter: NotificationCenter = .default) {
		self.locator = locator
		self.notificationCenter = notificationCenter
	}

	var bundleIdentifiers: [String] {
		return Preferences[.launcherApps]
	}

	func add(_ bundleIdentifier: String) {
		var list = bundleIdentifiers
		guard bundleIdentifier.isEmpty == false, list.contains(bundleIdentifier) == false else {
			return
		}
		list.append(bundleIdentifier)
		save(list)
	}

	func remove(_ bundleIdentifier: String) {
		let list = bundleIdentifiers
		guard list.contains(bundleIdentifier) else {
			return
		}
		save(list.filter { $0 != bundleIdentifier })
	}

	/// Moves the app at `from` so it ends up at index `to`. Out-of-range indices change nothing.
	func move(from: Int, to: Int) {
		var list = bundleIdentifiers
		guard list.indices.contains(from), list.indices.contains(to), from != to else {
			return
		}
		let item = list.remove(at: from)
		list.insert(item, at: to)
		save(list)
	}

	/// Every app in the list, in order, with its location when it can be found.
	func apps() -> [LauncherApp] {
		return bundleIdentifiers.map { identifier in
			guard let url = locator.urlForApplication(withBundleIdentifier: identifier) else {
				return LauncherApp(bundleIdentifier: identifier, name: identifier, url: nil)
			}
			return LauncherApp(bundleIdentifier: identifier, name: url.deletingPathExtension().lastPathComponent, url: url)
		}
	}

	private func save(_ list: [String]) {
		Preferences[.launcherApps] = list
		notificationCenter.post(name: .launcherAppsDidChange, object: self)
		notificationCenter.post(name: .shouldReloadRow, object: nil)
	}

}
