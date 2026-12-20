//
//  DiscordPreferencesViewController.swift
//  Touchbar Customizations
//
//  Manage widgets… › Discord: whether Discord is installed and Accessibility is on,
//  with a button to the right Settings page, and what the widget reads. Below, the
//  voice status: its switch (off by default), the client id and redirect URI of the
//  user's own Discord application, Connect / Disconnect and the sign-in state.
//

import AppKit
import Combine
import PockKit

final class DiscordPreferencesViewController: NSViewController, PKWidgetPreference, NSTextFieldDelegate {

	static var nibName: NSNib.Name {
		return "DiscordPreferences"
	}

	static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

	/// How often the pane re-checks the permission while it is on screen.
	static let recheckMs = 1000

	/// Set before the view loads to inject others.
	var scheduler: BuddyScheduling = TimerBuddyScheduler.makeDefault()
	var launcher: DiscordLauncher = DiscordLauncher.shared
	var reader: AXReading = LiveAXReader.makeDefault()
	var openURL: (URL) -> Void = { url in
		guard !AppDelegate.isRunningTests else {
			return
		}
		NSWorkspace.shared.open(url)
	}

	let statusLabel = NSTextField(labelWithString: "")
	let settingsButton = NSButton(title: "OPEN ACCESSIBILITY SETTINGS", target: nil, action: nil)
	let noteLabel = NSTextField(wrappingLabelWithString: "Reads Discord's Touch Bar buttons and Dock badge.")

	// Voice status.
	var session: DiscordRPCSession = DiscordRPCSession.shared
	var notificationCenter: NotificationCenter = .default
	let voiceSwitch = PixelSwitch()
	let voiceTitleLabel = NSTextField(labelWithString: "SHOW VOICE CHANNEL")
	let clientIDLabel = NSTextField(labelWithString: "CLIENT ID")
	let clientIDField = NSTextField(string: "")
	let redirectLabel = NSTextField(labelWithString: "REDIRECT URI")
	let redirectField = NSTextField(string: "")
	let connectButton = NSButton(title: "CONNECT", target: nil, action: nil)
	let voiceStatusLabel = NSTextField(labelWithString: "")
	let voiceNoteLabel = NSTextField(wrappingLabelWithString:
		"Signs in to your own Discord app at discord.com; names stay on this Mac.")
	private var sessionObserver: NSObjectProtocol?

	// MARK: View

	override func loadView() {
		LookStyle.body(statusLabel)
		statusLabel.textColor = Palette.nearWhite.nsColor
		settingsButton.target = self
		settingsButton.action = #selector(settingsClicked)
		LookStyle.textButton(settingsButton)
		settingsButton.setAccessibilityLabel("Open Accessibility settings")
		LookStyle.small(noteLabel)
		noteLabel.textColor = Palette.faceShade.nsColor

		let root = WindowReportingView()
		root.windowDidChange = { [weak self] in
			self?.placementChanged()
		}
		// A stack, so the settings button takes no room while it is hidden.
		let stack = NSStackView(views: [statusLabel, settingsButton, noteLabel])
		stack.orientation = .vertical
		stack.alignment = .leading
		stack.spacing = 8
		stack.detachesHiddenViews = true
		stack.translatesAutoresizingMaskIntoConstraints = false
		root.addSubview(stack)
		NSLayoutConstraint.activate([
			root.widthAnchor.constraint(greaterThanOrEqualToConstant: 360),
			root.heightAnchor.constraint(greaterThanOrEqualToConstant: 96),
			stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -12),
			stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
			stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
			stack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -8)
		])
		buildVoiceSection(in: stack)
		view = root
		refreshStatus()
		refreshVoice()
		sessionObserver = notificationCenter.addObserver(forName: .discordVoiceSessionDidChange,
														 object: session, queue: nil) { [weak self] _ in
			self?.refreshVoice()
		}
	}

	private func buildVoiceSection(in stack: NSStackView) {
		voiceSwitch.target = self
		voiceSwitch.action = #selector(voiceSwitchChanged)
		voiceSwitch.setAccessibilityLabel("Show voice channel")
		voiceSwitch.isOn = Preferences[.discordVoiceStatusEnabled]
		voiceSwitch.translatesAutoresizingMaskIntoConstraints = false
		NSLayoutConstraint.activate([
			voiceSwitch.widthAnchor.constraint(equalToConstant: voiceSwitch.intrinsicContentSize.width),
			voiceSwitch.heightAnchor.constraint(equalToConstant: voiceSwitch.intrinsicContentSize.height)
		])
		for label in [voiceTitleLabel, voiceStatusLabel] {
			LookStyle.body(label)
			label.textColor = Palette.nearWhite.nsColor
		}
		voiceTitleLabel.setAccessibilityElement(false)
		for label in [clientIDLabel, redirectLabel] {
			LookStyle.small(label)
			label.textColor = Palette.lavender.nsColor
			label.setAccessibilityElement(false)
		}
		clientIDField.stringValue = Preferences[.discordClientID]
		redirectField.stringValue = Preferences[.discordRedirectURI]
		let fields: [(NSTextField, String, String)] = [
			(clientIDField, "Discord client ID", "YOUR APPLICATION'S ID"),
			(redirectField, "Discord redirect URI", "A REDIRECT FROM ITS OAUTH2 PAGE")
		]
		for (field, label, hint) in fields {
			LookStyle.body(field)
			field.textColor = Palette.nearWhite.nsColor
			field.isEditable = true
			field.isSelectable = true
			field.isBordered = false
			field.drawsBackground = false
			field.focusRingType = .none
			field.usesSingleLineMode = true
			field.cell?.isScrollable = true
			field.delegate = self
			field.placeholderAttributedString = NSAttributedString(
				string: hint, attributes: [.font: field.font as Any, .foregroundColor: Palette.faceShade.nsColor])
			field.setAccessibilityLabel(label)
			field.translatesAutoresizingMaskIntoConstraints = false
			field.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
		}
		connectButton.target = self
		connectButton.action = #selector(connectClicked)
		LookStyle.textButton(connectButton)
		LookStyle.small(voiceNoteLabel)
		voiceNoteLabel.textColor = Palette.faceShade.nsColor

		let switchRow = NSStackView(views: [voiceSwitch, voiceTitleLabel])
		switchRow.spacing = 12
		let connectRow = NSStackView(views: [connectButton, voiceStatusLabel])
		connectRow.spacing = 12
		let views: [NSView] = [switchRow, clientIDLabel, clientIDField, redirectLabel, redirectField, connectRow,
							   voiceNoteLabel]
		for view in views {
			stack.addArrangedSubview(view)
		}
		stack.setCustomSpacing(20, after: noteLabel)
		stack.setCustomSpacing(4, after: clientIDLabel)
		stack.setCustomSpacing(4, after: redirectLabel)
	}

	override func viewWillAppear() {
		super.viewWillAppear()
		refreshStatus()
	}

	deinit {
		recheck?.cancel()
		if let sessionObserver {
			notificationCenter.removeObserver(sessionObserver)
		}
	}

	// MARK: Re-checking

	private var recheck: Cancellable?

	/// The permission can change in System Settings while the pane is open: re-check it
	/// once a second, only while the pane is on screen.
	private func placementChanged() {
		recheck?.cancel()
		recheck = nil
		guard view.window != nil else {
			return
		}
		refreshStatus()
		scheduleRecheck()
	}

	private func scheduleRecheck() {
		recheck = scheduler.after(Self.recheckMs) { [weak self] in
			guard let self, self.view.window != nil else {
				return
			}
			self.refreshStatus()
			self.scheduleRecheck()
		}
	}

	// MARK: Model

	/// Not installed, then Accessibility off, then ready.
	func refreshStatus() {
		let status: String
		if !launcher.isInstalled {
			status = "DISCORD NOT FOUND"
		} else if !reader.isTrusted() {
			status = "NEEDS ACCESSIBILITY"
		} else {
			status = "READY"
		}
		statusLabel.stringValue = status
		statusLabel.setAccessibilityLabel(status.capitalized)
		settingsButton.isHidden = status != "NEEDS ACCESSIBILITY"
	}

	func openAccessibilitySettings() {
		guard let url = Self.accessibilitySettingsURL else {
			return
		}
		openURL(url)
	}

	// MARK: Voice status

	/// What the pane says for a session state.
	static func voiceStatusText(for state: DiscordRPCSession.State) -> String {
		switch state {
		case .off, .needsConnect:
			return "NOT CONNECTED"
		case .waitingForDiscord, .handshaking, .authorizing, .exchanging, .authenticating:
			return "WAITING FOR DISCORD"
		case .connected:
			return "CONNECTED"
		case .failed:
			return "SIGN-IN FAILED"
		}
	}

	/// Saves the switch. Off cancels any sign-in, deletes the tokens and closes the
	/// socket. The widget, Now Playing and Volume hear about it.
	func setVoiceEnabled(_ on: Bool) {
		Preferences[.discordVoiceStatusEnabled] = on
		if voiceSwitch.isOn != on {
			voiceSwitch.isOn = on
		}
		if !on {
			session.switchOff()
		}
		refreshVoice()
		notificationCenter.post(name: .discordVoiceStatusDidChange, object: nil)
	}

	/// Saves both fields, trimmed, when editing ends. A changed client id deletes the
	/// tokens (they belong to the old application) and closes the connection; the row
	/// then reconnects with the new id.
	func fieldsChanged() {
		let id = clientIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		let redirect = redirectField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		let idChanged = id != Preferences[.discordClientID] as String
		Preferences[.discordClientID] = id
		Preferences[.discordRedirectURI] = redirect
		if idChanged {
			session.switchOff()
			notificationCenter.post(name: .discordVoiceStatusDidChange, object: nil)
		}
		refreshVoice()
	}

	/// Connect asks Discord for consent (AUTHORIZE); Disconnect deletes the tokens and
	/// keeps the switch on.
	func connectPressed() {
		if session.state == .connected {
			session.switchOff()
		} else {
			// A click on the button does not end editing: end it here, so what was just
			// typed is saved and used.
			view.window?.makeFirstResponder(nil)
			fieldsChanged()
			session.connect()
		}
		refreshVoice()
	}

	func refreshVoice() {
		let on: Bool = Preferences[.discordVoiceStatusEnabled]
		let state = session.state
		let text = Self.voiceStatusText(for: state)
		voiceStatusLabel.stringValue = text
		voiceStatusLabel.setAccessibilityLabel(text.capitalized)
		LookStyle.setTitle(state == .connected ? "DISCONNECT" : "CONNECT", on: connectButton)
		connectButton.setAccessibilityLabel(state == .connected ? "Disconnect from Discord" : "Connect to Discord")
		// The text as typed, saved or not, so CONNECT is ready before editing ends.
		let typedID = clientIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
		let idValid = DiscordRPCSession.isValidClientID(typedID)
		connectButton.isEnabled = on && (state == .connected || idValid)
		for field in [clientIDField, redirectField] {
			field.isEnabled = on
		}
	}

	var hasResettableSettings: Bool {
		return Preferences[.discordVoiceStatusEnabled] || !(Preferences[.discordClientID] as String).isEmpty
			|| !(Preferences[.discordRedirectURI] as String).isEmpty
	}

	/// Turns the voice status off (deleting its tokens) and forgets the application.
	func reset() {
		clientIDField.stringValue = ""
		redirectField.stringValue = ""
		Preferences[.discordClientID] = ""
		Preferences[.discordRedirectURI] = ""
		setVoiceEnabled(false)
	}

	/// Typing saves nothing (no socket, no handshake per keystroke); ending the edit does.
	/// CONNECT follows the text as it is typed.
	func controlTextDidChange(_ notification: Notification) {
		refreshVoice()
	}

	func controlTextDidEndEditing(_ notification: Notification) {
		fieldsChanged()
	}

	@objc private func voiceSwitchChanged() {
		setVoiceEnabled(voiceSwitch.isOn)
	}

	@objc private func connectClicked() {
		connectPressed()
	}

	@objc private func settingsClicked() {
		openAccessibilitySettings()
	}

}
