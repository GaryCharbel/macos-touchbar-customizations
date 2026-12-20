//
//  DiscordLauncherTests.swift
//  AppTests
//
//  Open Discord, or bring it to the front when it runs. Fakes only: nothing real opens.
//

import XCTest
@testable import TouchbarCustomizations

/// Stands in for the running apps: records which bundle ids were activated.
final class FakeRunningApps: RunningAppFinding {
	var running: Set<String> = []
	private(set) var activated: [String] = []

	func activateRunningApplication(bundleIdentifier: String) -> Bool {
		guard running.contains(bundleIdentifier) else {
			return false
		}
		activated.append(bundleIdentifier)
		return true
	}
}

final class DiscordLauncherTests: XCTestCase {

	private let discordURL = URL(fileURLWithPath: "/Applications/Discord.app")
	private var locator: FakeAppLocator!
	private var running: FakeRunningApps!

	override func setUp() {
		super.setUp()
		locator = FakeAppLocator()
		running = FakeRunningApps()
	}

	func testActivatesWhenRunning() {
		locator.urls[DiscordLauncher.bundleIdentifier] = discordURL
		running.running = [DiscordLauncher.bundleIdentifier]
		let launcher = DiscordLauncher(locator: locator, running: running)
		launcher.open()
		XCTAssertEqual(running.activated, ["com.hnc.Discord"])
		XCTAssertTrue(locator.opened.isEmpty)
	}

	func testOpensWhenNotRunning() {
		locator.urls[DiscordLauncher.bundleIdentifier] = discordURL
		let launcher = DiscordLauncher(locator: locator, running: running)
		XCTAssertTrue(launcher.isInstalled)
		launcher.open()
		XCTAssertEqual(locator.opened, [discordURL])
		XCTAssertTrue(running.activated.isEmpty)
	}

	func testNothingWhenNotInstalled() {
		let launcher = DiscordLauncher(locator: locator, running: running)
		XCTAssertFalse(launcher.isInstalled)
		XCTAssertNil(launcher.applicationURL)
		launcher.open()
		XCTAssertTrue(locator.opened.isEmpty)
		XCTAssertTrue(running.activated.isEmpty)
	}

	func testDefaultLauncherIsInertUnderTests() {
		let launcher = DiscordLauncher.makeDefault()
		XCTAssertFalse(launcher.isInstalled)
		launcher.open()
	}

}
