//
//  DiscordLauncher.swift
//  Touchbar Customizations
//
//  Opens Discord, or brings it to the front when it already runs.
//

import AppKit

/// Brings a running app to the front. `NSRunningApplication` in the app, a fake in tests.
protocol RunningAppFinding {
	/// Activates the running app with this bundle id. False when none runs.
	func activateRunningApplication(bundleIdentifier: String) -> Bool
}

final class WorkspaceRunningApps: RunningAppFinding {

	func activateRunningApplication(bundleIdentifier: String) -> Bool {
		guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
			.first(where: { !$0.isTerminated }) else {
			return false
		}
		if #available(macOS 14.0, *) {
			return app.activate()
		} else {
			return app.activate(options: [])
		}
	}

}

/// Under XCTest: no app is installed and nothing runs, opens or activates.
private final class InertAppLocator: AppLocating {
	func urlForApplication(withBundleIdentifier: String) -> URL? { nil }
	func icon(forFile path: String) -> NSImage { NSImage(size: .zero) }
	func isRunning(bundleIdentifier: String) -> Bool { false }
	func openApplication(at url: URL) {}
}

private final class InertRunningApps: RunningAppFinding {
	func activateRunningApplication(bundleIdentifier: String) -> Bool { false }
}

final class DiscordLauncher {

	static let bundleIdentifier = "com.hnc.Discord"

	let locator: AppLocating
	private let running: RunningAppFinding

	init(locator: AppLocating, running: RunningAppFinding) {
		self.locator = locator
		self.running = running
	}

	/// The app's one launcher (the widget, its pane and `RowBudget` share it).
	static let shared = makeDefault()

	/// The app's launcher; under XCTest an inert one, so tests never find or open Discord.
	static func makeDefault() -> DiscordLauncher {
		if AppDelegate.isRunningTests {
			return DiscordLauncher(locator: InertAppLocator(), running: InertRunningApps())
		}
		return DiscordLauncher(locator: NSWorkspace.shared, running: WorkspaceRunningApps())
	}

	var applicationURL: URL? {
		return locator.urlForApplication(withBundleIdentifier: Self.bundleIdentifier)
	}

	var isInstalled: Bool {
		return applicationURL != nil
	}

	/// Running: brought to the front. Otherwise opened, through the Launcher's
	/// `openApplication(at:)`. Not installed: nothing.
	func open() {
		if running.activateRunningApplication(bundleIdentifier: Self.bundleIdentifier) {
			return
		}
		guard let url = applicationURL else {
			return
		}
		locator.openApplication(at: url)
	}

}
