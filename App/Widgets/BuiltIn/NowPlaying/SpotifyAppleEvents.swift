//
//  SpotifyAppleEvents.swift
//  Touchbar Customizations
//
//  Spotify's scripting interface through raw Apple events. Every event is
//  addressed to the running Spotify's process id, never to its name: an event to
//  a process that just quit fails with -600 and can never relaunch Spotify (a
//  `tell application "Spotify"` would). Codes come from `sdef /Applications/Spotify.app`.
//

import AppKit
import CoreServices

/// Sends a built Apple event and returns the reply's direct object.
protocol AppleEventSending: AnyObject {
	/// Throws an `NSError` (`NSOSStatusErrorDomain`) for a failed send and for an error the
	/// target put in its reply. A reply without a direct object gives a null descriptor.
	func send(_ event: NSAppleEventDescriptor, timeout: TimeInterval) throws -> NSAppleEventDescriptor
	/// Asks macOS whether this app may control `target`, showing the Automation prompt
	/// if the user has not decided yet. Blocks until answered.
	func requestPermission(_ target: NSAppleEventDescriptor) -> OSStatus
}

/// The real Apple Event Manager. Blocks the calling thread: never call it on main.
final class LiveAppleEventSender: AppleEventSending {

	private static let lock = NSLock()
	private static var sent = 0
	private static var requests = 0

	/// Events this process has sent (tests assert it stays 0).
	static var sentEventCount: Int {
		lock.lock()
		defer { lock.unlock() }
		return sent
	}

	/// Permission checks this process has made (tests assert it stays 0).
	static var permissionRequestCount: Int {
		lock.lock()
		defer { lock.unlock() }
		return requests
	}

	func send(_ event: NSAppleEventDescriptor, timeout: TimeInterval) throws -> NSAppleEventDescriptor {
		LiveAppleEventSender.count(&LiveAppleEventSender.sent)
		let reply = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: timeout)
		return try LiveAppleEventSender.directObject(of: reply)
	}

	func requestPermission(_ target: NSAppleEventDescriptor) -> OSStatus {
		LiveAppleEventSender.count(&LiveAppleEventSender.requests)
		guard let desc = target.aeDesc else {
			return OSStatus(procNotFound)
		}
		return AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, true)
	}

	/// `sendEvent` throws only when sending fails; an error the target reports (such as
	/// -1728, no such object) comes back as `errn` in the reply.
	static func directObject(of reply: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
		if let number = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, number != 0 {
			throw NSError(domain: NSOSStatusErrorDomain, code: Int(number))
		}
		return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
	}

	private static func count(_ counter: inout Int) {
		lock.lock()
		counter += 1
		lock.unlock()
	}

}

final class SpotifyAppleEvents: SpotifyScripting {

	static let bundleIdentifier = "com.spotify.client"
	/// Seconds to wait for each reply.
	static let timeout: TimeInterval = 2

	/// A four-character code from its text form.
	static func code(_ text: String) -> FourCharCode {
		return text.utf8.prefix(4).reduce(0) { ($0 << 8) | FourCharCode($1) }
	}

	/// Spotify's scripting dictionary (Spotify 1.2.99).
	enum Codes {
		static let suite = code("spfy")
		static let playPause = code("PlPs")
		static let next = code("Next")
		static let previous = code("Prev")
		static let playerState = code("pPlS")
		static let playerPosition = code("pPos")
		static let currentTrack = code("pTrk")
		static let trackID = code("ID  ")
		static let name = code("pnam")
		static let artist = code("pArt")
		static let album = code("pAlb")
		static let artworkURL = code("aUrl")
		/// Milliseconds, although the dictionary says seconds.
		static let duration = code("pDur")
		static let stopped = code("kPSS")
		static let playing = code("kPSP")
		static let paused = code("kPSp")
	}

	/// The reply descriptors of one read. Any of them may be missing or null.
	struct Replies {
		var state: NSAppleEventDescriptor?
		var id: NSAppleEventDescriptor?
		var title: NSAppleEventDescriptor?
		var artist: NSAppleEventDescriptor?
		var album: NSAppleEventDescriptor?
		var artwork: NSAppleEventDescriptor?
		var duration: NSAppleEventDescriptor?
		var position: NSAppleEventDescriptor?

		init(state: NSAppleEventDescriptor?, id: NSAppleEventDescriptor? = nil, title: NSAppleEventDescriptor? = nil,
			 artist: NSAppleEventDescriptor? = nil, album: NSAppleEventDescriptor? = nil,
			 artwork: NSAppleEventDescriptor? = nil, duration: NSAppleEventDescriptor? = nil,
			 position: NSAppleEventDescriptor? = nil) {
			self.state = state
			self.id = id
			self.title = title
			self.artist = artist
			self.album = album
			self.artwork = artwork
			self.duration = duration
			self.position = position
		}
	}

	/// The app's Spotify: inert under XCTest, so a test run never sends an event.
	static func makeDefault() -> SpotifyScripting {
		return AppDelegate.isRunningTests ? InertSpotifyScripting() : SpotifyAppleEvents()
	}

	/// The process id of a running Spotify, if any. Never launches anything.
	static func runningSpotifyPid() -> pid_t? {
		let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
		return apps.first { !$0.isTerminated }?.processIdentifier
	}

	private let sender: AppleEventSending
	private let runningPid: () -> pid_t?
	/// The process whose permission was last checked; the check runs once per process.
	private var checkedPid: pid_t?

	init(sender: AppleEventSending = LiveAppleEventSender(),
		 runningPid: @escaping () -> pid_t? = SpotifyAppleEvents.runningSpotifyPid) {
		self.sender = sender
		self.runningPid = runningPid
	}

	// MARK: SpotifyScripting

	func isRunning() -> Bool {
		return runningPid() != nil
	}

	/// One `player state` read, then (unless stopped) the track properties and the position.
	func readState() throws -> NowPlayingState {
		guard let pid = runningPid() else {
			return .unavailable
		}
		try checkPermission(pid)
		let state = try get(Codes.playerState, ofCurrentTrack: false, pid: pid)
		var replies = Replies(state: state)
		guard state.enumCodeValue != Codes.stopped else {
			return SpotifyAppleEvents.parse(replies)
		}
		replies.id = try get(Codes.trackID, ofCurrentTrack: true, pid: pid)
		replies.title = try get(Codes.name, ofCurrentTrack: true, pid: pid)
		replies.artist = try get(Codes.artist, ofCurrentTrack: true, pid: pid)
		replies.album = try get(Codes.album, ofCurrentTrack: true, pid: pid)
		// Local files may have no artwork; that is not a failed read.
		replies.artwork = try? get(Codes.artworkURL, ofCurrentTrack: true, pid: pid)
		replies.duration = try get(Codes.duration, ofCurrentTrack: true, pid: pid)
		replies.position = try get(Codes.playerPosition, ofCurrentTrack: false, pid: pid)
		return SpotifyAppleEvents.parse(replies)
	}

	func send(_ command: SpotifyCommand) throws {
		guard let pid = runningPid() else {
			return
		}
		try checkPermission(pid)
		_ = try sender.send(SpotifyAppleEvents.commandEvent(command, pid: pid), timeout: SpotifyAppleEvents.timeout)
	}

	private func checkPermission(_ pid: pid_t) throws {
		guard pid != checkedPid else {
			return
		}
		let status = sender.requestPermission(NSAppleEventDescriptor(processIdentifier: pid))
		guard status == noErr else {
			// Checked again next time: a refusal may be lifted in System Settings.
			throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
		}
		checkedPid = pid
	}

	private func get(_ property: FourCharCode, ofCurrentTrack: Bool, pid: pid_t) throws -> NSAppleEventDescriptor {
		let event = SpotifyAppleEvents.getEvent(property, ofCurrentTrack: ofCurrentTrack, pid: pid)
		return try sender.send(event, timeout: SpotifyAppleEvents.timeout)
	}

	// MARK: Events

	/// `property of application`, or `property of current track`.
	private static func specifier(_ property: FourCharCode, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
		let empty = NSAppleEventDescriptor.record()
		let specifier = empty.coerce(toDescriptorType: typeObjectSpecifier) ?? empty
		specifier.setDescriptor(NSAppleEventDescriptor(typeCode: FourCharCode(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
		specifier.setDescriptor(NSAppleEventDescriptor(enumCode: FourCharCode(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
		specifier.setDescriptor(NSAppleEventDescriptor(typeCode: property), forKeyword: AEKeyword(keyAEKeyData))
		specifier.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
		return specifier
	}

	/// A `core/getd` event for one property, addressed to `pid`.
	static func getEvent(_ property: FourCharCode, ofCurrentTrack: Bool, pid: pid_t) -> NSAppleEventDescriptor {
		let application = NSAppleEventDescriptor.null()
		let container = ofCurrentTrack ? specifier(Codes.currentTrack, of: application) : application
		let event = NSAppleEventDescriptor(eventClass: kAECoreSuite, eventID: kAEGetData,
										   targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
										   returnID: AEReturnID(kAutoGenerateReturnID),
										   transactionID: AETransactionID(kAnyTransactionID))
		event.setParam(specifier(property, of: container), forKeyword: keyDirectObject)
		return event
	}

	static func commandEvent(_ command: SpotifyCommand, pid: pid_t) -> NSAppleEventDescriptor {
		let id: FourCharCode
		switch command {
		case .playPause: id = Codes.playPause
		case .next: id = Codes.next
		case .previous: id = Codes.previous
		}
		return NSAppleEventDescriptor(eventClass: Codes.suite, eventID: id,
									  targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
									  returnID: AEReturnID(kAutoGenerateReturnID),
									  transactionID: AETransactionID(kAnyTransactionID))
	}

	// MARK: Parsing

	/// Typed values only; text is never split. Anything odd degrades, nothing traps.
	static func parse(_ replies: Replies) -> NowPlayingState {
		guard let state = replies.state, state.descriptorType == typeEnumerated else {
			return .unavailable
		}
		let code = state.enumCodeValue
		guard code == Codes.playing || code == Codes.paused else {
			return code == Codes.stopped ? .stopped : .unavailable
		}
		guard let title = text(replies.title), !title.isEmpty else {
			return .stopped
		}
		let track = NowPlayingTrack(id: text(replies.id) ?? "",
									title: title,
									artist: text(replies.artist) ?? "",
									album: text(replies.album) ?? "",
									artworkURL: text(replies.artwork).flatMap { $0.isEmpty ? nil : $0 },
									duration: seconds(replies.duration) / 1000,
									position: seconds(replies.position))
		return code == Codes.playing ? .playing(track) : .paused(track)
	}

	private static func text(_ descriptor: NSAppleEventDescriptor?) -> String? {
		guard let descriptor, descriptor.descriptorType != typeNull else {
			return nil
		}
		return descriptor.stringValue
	}

	/// A real or an integer; null, missing, negative or not finite gives 0.
	private static func seconds(_ descriptor: NSAppleEventDescriptor?) -> TimeInterval {
		guard let descriptor, descriptor.descriptorType != typeNull else {
			return 0
		}
		let value = descriptor.doubleValue
		return value.isFinite && value > 0 ? value : 0
	}

	// MARK: Errors

	/// The state an error leaves, or nil to keep the previous one.
	static func resolve(_ error: Error) -> NowPlayingState? {
		let error = error as NSError
		guard error.domain == NSOSStatusErrorDomain else {
			return nil
		}
		switch error.code {
		case Int(errAEEventNotPermitted):
			return .notPermitted
		case Int(procNotFound), Int(connectionInvalid):
			return .unavailable
		case Int(errAENoSuchObject):
			return .stopped
		default:
			// -1712 (timeout, also a pending consent prompt) and anything unknown.
			return nil
		}
	}

}
