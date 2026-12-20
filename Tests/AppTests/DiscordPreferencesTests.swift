//
//  DiscordPreferencesTests.swift
//  AppTests
//
//  Manage widgets… › Discord: whether Discord is there and Accessibility is on, and
//  what the widget reads. Fakes only; nothing opens.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordPreferencesTests: XCTestCase {

	private var locator: FakeAppLocator!
	private var reader: FakeAXReader!
	private var opened: [URL] = []

	override func setUp() {
		super.setUp()
		locator = FakeAppLocator()
		reader = FakeAXReader()
		opened = []
	}

	private func makePane() -> DiscordPreferencesViewController {
		let pane = DiscordPreferencesViewController()
		pane.launcher = DiscordLauncher(locator: locator, running: FakeRunningApps())
		pane.reader = reader
		pane.openURL = { [unowned self] in self.opened.append($0) }
		pane.loadView()
		pane.refreshStatus()
		return pane
	}

	func testNotFound() {
		let pane = makePane()
		XCTAssertEqual(pane.statusLabel.stringValue, "DISCORD NOT FOUND")
		XCTAssertTrue(pane.settingsButton.isHidden)
	}

	func testNeedsAccessibilityOpensSettings() throws {
		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		reader.trusted = false
		let pane = makePane()
		XCTAssertEqual(pane.statusLabel.stringValue, "NEEDS ACCESSIBILITY")
		XCTAssertFalse(pane.settingsButton.isHidden)
		pane.openAccessibilitySettings()
		XCTAssertEqual(opened, [try XCTUnwrap(URL(string:
			"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"))])
	}

	func testReady() {
		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		let pane = makePane()
		XCTAssertEqual(pane.statusLabel.stringValue, "READY")
		XCTAssertTrue(pane.settingsButton.isHidden)
	}

	/// While the pane is on screen it re-checks the permission once a second; off screen,
	/// nothing runs.
	func testPaneNoticesAccessibilityChangesWhileVisible() {
		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		let scheduler = FakeBuddyScheduler()
		let pane = DiscordPreferencesViewController()
		pane.launcher = DiscordLauncher(locator: locator, running: FakeRunningApps())
		pane.reader = reader
		pane.scheduler = scheduler
		pane.loadView()
		XCTAssertEqual(pane.statusLabel.stringValue, "READY")
		XCTAssertEqual(scheduler.pendingCount, 0, "nothing runs off screen")

		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 120), styleMask: [.borderless],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		window.contentView?.addSubview(pane.view)
		reader.trusted = false
		scheduler.advance(by: DiscordPreferencesViewController.recheckMs)
		XCTAssertEqual(pane.statusLabel.stringValue, "NEEDS ACCESSIBILITY")
		reader.trusted = true
		scheduler.advance(by: DiscordPreferencesViewController.recheckMs)
		XCTAssertEqual(pane.statusLabel.stringValue, "READY")

		pane.view.removeFromSuperview()
		XCTAssertEqual(scheduler.pendingCount, 0)
		window.close()
	}

	/// The hidden settings button takes no room: the note sits 8 pt under the status,
	/// as in the Now Playing pane, and drops under the button only when it shows.
	func testHiddenSettingsButtonTakesNoRoom() {
		locator.urls[DiscordLauncher.bundleIdentifier] = URL(fileURLWithPath: "/Applications/Discord.app")
		reader.trusted = true
		let pane = makePane()
		XCTAssertEqual(gapUnderStatus(pane), 8, accuracy: 0.5)

		reader.trusted = false
		pane.refreshStatus()
		XCTAssertFalse(pane.settingsButton.isHidden)
		XCTAssertGreaterThan(gapUnderStatus(pane), 16)
	}

	private func gapUnderStatus(_ pane: DiscordPreferencesViewController) -> CGFloat {
		pane.view.setFrameSize(NSSize(width: 400, height: 200))
		pane.view.layoutSubtreeIfNeeded()
		let status = pane.statusLabel.convert(pane.statusLabel.bounds, to: pane.view)
		let note = pane.noteLabel.convert(pane.noteLabel.bounds, to: pane.view)
		return status.minY - note.maxY
	}

	func testNoteSaysWhatItReads() {
		let pane = makePane()
		XCTAssertEqual(pane.noteLabel.stringValue, "Reads Discord's Touch Bar buttons and Dock badge.")
		XCTAssertEqual(pane.voiceNoteLabel.stringValue,
					   "Signs in to your own Discord app at discord.com; names stay on this Mac.")
	}

	func testUsesThePixelLook() {
		let pane = makePane()
		XCTAssertEqual(pane.statusLabel.font?.familyName, "Silkscreen")
		XCTAssertEqual(pane.noteLabel.font?.familyName, "Silkscreen")
	}


	// MARK: Voice status

	private var transports: [FakeDiscordTransport] = []
	private var store = FakeTokenStore()
	private var center = NotificationCenter()

	private func makeVoicePane() -> (DiscordPreferencesViewController, DiscordRPCSession) {
		_ = makeIsolatedDefaults(for: self)
		let session = DiscordRPCSession(
			makeTransport: { [unowned self] in
				let transport = FakeDiscordTransport()
				self.transports.append(transport)
				return transport
			},
			exchange: FakeTokenExchange(), tokenStore: store,
			isEnabled: { Preferences[.discordVoiceStatusEnabled] },
			clientID: { Preferences[.discordClientID] }, redirectURI: { Preferences[.discordRedirectURI] },
			notificationCenter: center)
		let pane = DiscordPreferencesViewController()
		pane.launcher = DiscordLauncher(locator: locator, running: FakeRunningApps())
		pane.reader = reader
		pane.session = session
		pane.notificationCenter = center
		pane.loadView()
		return (pane, session)
	}

	func testVoiceSwitchIsOffAndSaves() {
		let (pane, session) = makeVoicePane()
		XCTAssertFalse(pane.voiceSwitch.isOn)
		XCTAssertEqual(pane.voiceTitleLabel.stringValue, "SHOW VOICE CHANNEL")
		XCTAssertEqual(pane.voiceStatusLabel.stringValue, "NOT CONNECTED")
		XCTAssertFalse(pane.connectButton.isEnabled, "nothing to connect while the switch is off")
		var posts = 0
		let token = center.addObserver(forName: .discordVoiceStatusDidChange, object: nil, queue: nil) { _ in posts += 1 }
		defer { center.removeObserver(token) }
		pane.setVoiceEnabled(true)
		XCTAssertTrue(Preferences[.discordVoiceStatusEnabled] as Bool)
		XCTAssertEqual(posts, 1)
		store.tokens = DiscordTokens(accessToken: "A", refreshToken: "R", expiresAt: .distantFuture)
		pane.setVoiceEnabled(false)
		XCTAssertFalse(Preferences[.discordVoiceStatusEnabled] as Bool)
		XCTAssertNil(store.tokens, "the switch off deletes the tokens")
		XCTAssertEqual(store.deleteCount, 1)
		XCTAssertEqual(session.state, .off)
		XCTAssertEqual(posts, 2)
	}

	func testConnectSavesFieldsAndAuthorizes() throws {
		let (pane, session) = makeVoicePane()
		pane.setVoiceEnabled(true)
		pane.clientIDField.stringValue = " 1234567890123456789 "
		pane.redirectField.stringValue = "x-redirect:local"
		pane.fieldsChanged()
		XCTAssertEqual(Preferences[.discordClientID] as String, "1234567890123456789")
		XCTAssertEqual(Preferences[.discordRedirectURI] as String, "x-redirect:local")
		XCTAssertTrue(pane.connectButton.isEnabled)
		XCTAssertEqual(pane.connectButton.title, "CONNECT")
		pane.connectPressed()
		let transport = try XCTUnwrap(transports.last)
		XCTAssertEqual(pane.voiceStatusLabel.stringValue, "WAITING FOR DISCORD")
		transport.ready()
		XCTAssertEqual(transport.count("AUTHORIZE"), 1)
		XCTAssertEqual(session.state, .authorizing)
		transport.reply(to: "AUTHORIZE", data: ["code": 5000], evt: "ERROR")
		XCTAssertEqual(pane.voiceStatusLabel.stringValue, "SIGN-IN FAILED")
	}

	/// Typing saves nothing and opens nothing; the fields are saved when editing ends.
	func testFieldsSaveWhenEditingEnds() {
		let (pane, _) = makeVoicePane()
		pane.setVoiceEnabled(true)
		pane.clientIDField.stringValue = "1234567890123456789"
		pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: pane.clientIDField))
		XCTAssertEqual(Preferences[.discordClientID] as String, "")
		XCTAssertTrue(transports.isEmpty, "no socket while typing")
		pane.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification,
												   object: pane.clientIDField))
		XCTAssertEqual(Preferences[.discordClientID] as String, "1234567890123456789")
		XCTAssertTrue(transports.isEmpty)
	}

	/// Tokens belong to the application that issued them: a new client id deletes them.
	func testChangedClientIDDeletesTokens() {
		_ = makeIsolatedDefaults(for: self)
		Preferences[.discordClientID] = "1234567890123456789"
		let (pane, _) = makeVoicePane()
		Preferences[.discordClientID] = "1234567890123456789"
		pane.clientIDField.stringValue = "1234567890123456789"
		pane.setVoiceEnabled(true)
		store.tokens = DiscordTokens(accessToken: "A", refreshToken: "R", expiresAt: .distantFuture)
		pane.fieldsChanged()
		XCTAssertNotNil(store.tokens, "the same id keeps them")
		pane.clientIDField.stringValue = "9876543210987654321"
		pane.fieldsChanged()
		XCTAssertNil(store.tokens)
		XCTAssertEqual(store.deleteCount, 1)
		XCTAssertTrue(Preferences[.discordVoiceStatusEnabled] as Bool)
	}

	/// CONNECT follows the text being typed, before anything is saved.
	func testConnectEnablesWhileTyping() {
		let (pane, _) = makeVoicePane()
		pane.setVoiceEnabled(true)
		XCTAssertFalse(pane.connectButton.isEnabled)
		pane.clientIDField.stringValue = " 1234567890123456789"
		pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: pane.clientIDField))
		XCTAssertTrue(pane.connectButton.isEnabled)
		XCTAssertEqual(Preferences[.discordClientID] as String, "", "typing saves nothing")
		pane.clientIDField.stringValue = "123"
		pane.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: pane.clientIDField))
		XCTAssertFalse(pane.connectButton.isEnabled)
	}

	/// A click on CONNECT does not end editing by itself: the pane ends it, so what was
	/// just typed is saved and used.
	func testConnectSavesWhatWasJustTyped() throws {
		let (pane, _) = makeVoicePane()
		pane.setVoiceEnabled(true)
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 400), styleMask: [.titled],
							  backing: .buffered, defer: true)
		window.isReleasedWhenClosed = false
		defer { window.close() }
		window.contentView?.addSubview(pane.view)
		XCTAssertTrue(window.makeFirstResponder(pane.redirectField))
		let redirectEditor = try XCTUnwrap(pane.redirectField.currentEditor() as? NSTextView)
		redirectEditor.string = "x-redirect:local"
		XCTAssertTrue(window.makeFirstResponder(pane.clientIDField))
		let editor = try XCTUnwrap(pane.clientIDField.currentEditor() as? NSTextView)
		editor.string = "1234567890123456789"
		XCTAssertEqual(Preferences[.discordClientID] as String, "")
		pane.connectPressed()
		XCTAssertEqual(Preferences[.discordClientID] as String, "1234567890123456789")
		XCTAssertEqual(Preferences[.discordRedirectURI] as String, "x-redirect:local")
		XCTAssertNil(pane.clientIDField.currentEditor(), "editing ended")
		XCTAssertEqual(transports.count, 1, "connected with the typed id")
	}

	func testDisconnectDeletesTokens() {
		let (pane, session) = makeVoicePane()
		Preferences[.discordClientID] = "1234567890123456789"
		pane.setVoiceEnabled(true)
		store.tokens = DiscordTokens(accessToken: "A", refreshToken: "R", expiresAt: .distantFuture)
		session.start()
		transports.last?.ready()
		transports.last?.reply(to: "AUTHENTICATE", data: ["user": ["id": "1"]])
		XCTAssertEqual(pane.voiceStatusLabel.stringValue, "CONNECTED")
		XCTAssertEqual(pane.connectButton.title, "DISCONNECT")
		pane.connectPressed()
		XCTAssertNil(store.tokens)
		XCTAssertEqual(pane.voiceStatusLabel.stringValue, "NOT CONNECTED")
		XCTAssertEqual(pane.connectButton.title, "CONNECT")
		XCTAssertTrue(Preferences[.discordVoiceStatusEnabled] as Bool, "the switch stays on")
	}

	func testStatusTexts() {
		let cases: [(DiscordRPCSession.State, String)] = [
			(.off, "NOT CONNECTED"), (.needsConnect, "NOT CONNECTED"),
			(.waitingForDiscord, "WAITING FOR DISCORD"), (.handshaking, "WAITING FOR DISCORD"),
			(.authorizing, "WAITING FOR DISCORD"), (.exchanging, "WAITING FOR DISCORD"),
			(.authenticating, "WAITING FOR DISCORD"), (.connected, "CONNECTED"),
			(.failed(.signInFailed), "SIGN-IN FAILED"), (.failed(.invalidClientID), "SIGN-IN FAILED")
		]
		for (state, text) in cases {
			XCTAssertEqual(DiscordPreferencesViewController.voiceStatusText(for: state), text, "\(state)")
		}
	}

	/// The pane shows no example URL and no client id of its own.
	func testFieldsStartEmptyWithoutExamples() {
		let (pane, _) = makeVoicePane()
		XCTAssertEqual(pane.clientIDField.stringValue, "")
		XCTAssertEqual(pane.redirectField.stringValue, "")
		for field in [pane.clientIDField, pane.redirectField] {
			XCTAssertFalse((field.placeholderString ?? "").lowercased().contains("http"))
			XCTAssertFalse(field.isBordered)
			XCTAssertFalse(field.drawsBackground)
		}
		XCTAssertEqual(pane.clientIDField.accessibilityLabel(), "Discord client ID")
		XCTAssertEqual(pane.redirectField.accessibilityLabel(), "Discord redirect URI")
	}

	func testResetTurnsVoiceStatusOff() {
		let (pane, _) = makeVoicePane()
		Preferences[.discordClientID] = "1234567890123456789"
		pane.setVoiceEnabled(true)
		XCTAssertTrue(pane.hasResettableSettings)
		pane.reset()
		XCTAssertFalse(Preferences[.discordVoiceStatusEnabled] as Bool)
		XCTAssertFalse(pane.voiceSwitch.isOn)
		XCTAssertEqual(Preferences[.discordClientID] as String, "")
		XCTAssertEqual(pane.clientIDField.stringValue, "")
	}

}
