//
//  SpotifyAppleEventsTests.swift
//  AppTests
//
//  Reply parsing, the error map and the events built for Spotify. Every event goes to
//  a fake sender: nothing here reaches Spotify or raises the Automation prompt.
//

import XCTest
@testable import TouchbarCustomizations

/// Answers `getd` events from a table keyed by property code, and records everything.
private final class FakeAppleEventSender: AppleEventSending {
	var replies: [FourCharCode: NSAppleEventDescriptor] = [:]
	var errors: [FourCharCode: Int] = [:]
	var permissionStatus: OSStatus = 0
	private(set) var events: [NSAppleEventDescriptor] = []
	private(set) var timeouts: [TimeInterval] = []
	private(set) var permissionRequests: [pid_t] = []

	func send(_ event: NSAppleEventDescriptor, timeout: TimeInterval) throws -> NSAppleEventDescriptor {
		events.append(event)
		timeouts.append(timeout)
		let property = SpotifyAppleEventsTests.property(of: event)
		if let property, let code = errors[property] {
			throw NSError(domain: NSOSStatusErrorDomain, code: code)
		}
		return property.flatMap { replies[$0] } ?? .null()
	}

	func requestPermission(_ target: NSAppleEventDescriptor) -> OSStatus {
		permissionRequests.append(SpotifyAppleEventsTests.pid(of: target) ?? -1)
		return permissionStatus
	}
}

final class SpotifyAppleEventsTests: XCTestCase {

	typealias Codes = SpotifyAppleEvents.Codes

	static func pid(of descriptor: NSAppleEventDescriptor?) -> pid_t? {
		guard let descriptor, descriptor.descriptorType == typeKernelProcessID, descriptor.data.count == 4 else {
			return nil
		}
		var pid: pid_t = 0
		(descriptor.data as NSData).getBytes(&pid, length: 4)
		return pid
	}

	/// The property a `getd` event asks for.
	static func property(of event: NSAppleEventDescriptor) -> FourCharCode? {
		return event.paramDescriptor(forKeyword: keyDirectObject)?.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue
	}

	/// Whether a `getd` event asks for a property of the current track.
	static func isTrackProperty(_ event: NSAppleEventDescriptor) -> Bool {
		let from = event.paramDescriptor(forKeyword: keyDirectObject)?.forKeyword(AEKeyword(keyAEContainer))
		return from?.forKeyword(AEKeyword(keyAEKeyData))?.typeCodeValue == Codes.currentTrack
	}

	private func replies(state: FourCharCode = Codes.playing,
						 id: String = "spotify:track:6l8GvAyoUZwWDgF1e4822w",
						 title: String = "Bohemian Rhapsody - Remastered 2011",
						 artwork: NSAppleEventDescriptor? = NSAppleEventDescriptor(string: "https://i.scdn.co/image/ab67616d0000b273"),
						 duration: NSAppleEventDescriptor? = NSAppleEventDescriptor(int32: 354000),
						 position: NSAppleEventDescriptor? = NSAppleEventDescriptor(double: 259)) -> SpotifyAppleEvents.Replies {
		return SpotifyAppleEvents.Replies(state: NSAppleEventDescriptor(enumCode: state),
										  id: NSAppleEventDescriptor(string: id),
										  title: NSAppleEventDescriptor(string: title),
										  artist: NSAppleEventDescriptor(string: "Queen"),
										  album: NSAppleEventDescriptor(string: "A Night at the Opera"),
										  artwork: artwork,
										  duration: duration,
										  position: position)
	}

	private func loadedSender() -> FakeAppleEventSender {
		let sender = FakeAppleEventSender()
		let r = replies()
		sender.replies = [Codes.playerState: r.state!, Codes.trackID: r.id!, Codes.name: r.title!,
						  Codes.artist: r.artist!, Codes.album: r.album!, Codes.artworkURL: r.artwork!,
						  Codes.duration: r.duration!, Codes.playerPosition: r.position!]
		return sender
	}

	// MARK: Parsing

	func testParsesPlayingReplies() {
		let title = "Say \"Hi\", Then Go"
		let state = SpotifyAppleEvents.parse(replies(title: title))
		XCTAssertEqual(state, .playing(NowPlayingTrack(id: "spotify:track:6l8GvAyoUZwWDgF1e4822w",
													   title: title,
													   artist: "Queen",
													   album: "A Night at the Opera",
													   artworkURL: "https://i.scdn.co/image/ab67616d0000b273",
													   duration: 354,
													   position: 259)))
	}

	func testDurationMillisecondsBecomeSeconds() {
		let state = SpotifyAppleEvents.parse(replies(duration: NSAppleEventDescriptor(int32: 354000),
													 position: NSAppleEventDescriptor(int32: 259)))
		XCTAssertEqual(state.track?.duration, 354)
		XCTAssertEqual(state.track?.position, 259)
		let real = SpotifyAppleEvents.parse(replies(position: NSAppleEventDescriptor(double: 12.75)))
		XCTAssertEqual(real.track?.position, 12.75)
	}

	func testMissingArtworkIsNil() {
		XCTAssertNil(SpotifyAppleEvents.parse(replies(artwork: .null())).track?.artworkURL)
		XCTAssertNil(SpotifyAppleEvents.parse(replies(artwork: nil)).track?.artworkURL)
		XCTAssertNil(SpotifyAppleEvents.parse(replies(artwork: NSAppleEventDescriptor(string: ""))).track?.artworkURL)
	}

	func testPausedAndStopped() {
		let paused = SpotifyAppleEvents.parse(replies(state: Codes.paused))
		guard case .paused(let track) = paused else {
			return XCTFail("expected paused, got \(paused)")
		}
		XCTAssertEqual(track.title, "Bohemian Rhapsody - Remastered 2011")
		let stopped = SpotifyAppleEvents.Replies(state: NSAppleEventDescriptor(enumCode: Codes.stopped))
		XCTAssertEqual(SpotifyAppleEvents.parse(stopped), .stopped)
	}

	/// Odd replies never trap: an unknown state is unavailable, a playing state with no
	/// title has no track, and negative or missing times become 0.
	func testMalformedRepliesNeverTrap() {
		XCTAssertEqual(SpotifyAppleEvents.parse(SpotifyAppleEvents.Replies(state: nil)), .unavailable)
		XCTAssertEqual(SpotifyAppleEvents.parse(SpotifyAppleEvents.Replies(state: NSAppleEventDescriptor(string: "playing"))), .unavailable)
		XCTAssertEqual(SpotifyAppleEvents.parse(SpotifyAppleEvents.Replies(state: NSAppleEventDescriptor(enumCode: Codes.playing))), .stopped)
		let odd = SpotifyAppleEvents.parse(replies(duration: NSAppleEventDescriptor(int32: -5), position: .null()))
		XCTAssertEqual(odd.track?.duration, 0)
		XCTAssertEqual(odd.track?.position, 0)
		let nan = SpotifyAppleEvents.parse(replies(position: NSAppleEventDescriptor(double: .nan)))
		XCTAssertEqual(nan.track?.position, 0)
	}

	// MARK: Errors

	private func error(_ code: Int) -> NSError {
		return NSError(domain: NSOSStatusErrorDomain, code: code)
	}

	func testErrorMapping() {
		XCTAssertEqual(SpotifyAppleEvents.resolve(error(-1743)), .notPermitted)
		XCTAssertEqual(SpotifyAppleEvents.resolve(error(-600)), .unavailable)
		XCTAssertNil(SpotifyAppleEvents.resolve(error(-1712)), "a timeout keeps the previous state")
		XCTAssertEqual(SpotifyAppleEvents.resolve(error(-1728)), .stopped)
		XCTAssertNil(SpotifyAppleEvents.resolve(error(-1)))
		XCTAssertNil(SpotifyAppleEvents.resolve(NSError(domain: "other", code: 1)))
	}

	/// `sendEvent` does not throw for an error the target puts in its reply.
	func testReplyErrorNumberThrows() throws {
		let reply = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEAnswer, targetDescriptor: nil,
										   returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
		reply.setParam(NSAppleEventDescriptor(int32: -1728), forKeyword: keyErrorNumber)
		XCTAssertThrowsError(try LiveAppleEventSender.directObject(of: reply)) { thrown in
			XCTAssertEqual((thrown as NSError).code, -1728)
			XCTAssertEqual((thrown as NSError).domain, NSOSStatusErrorDomain)
		}
		let good = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEAnswer, targetDescriptor: nil,
										  returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
		good.setParam(NSAppleEventDescriptor(string: "Spotify"), forKeyword: keyDirectObject)
		XCTAssertEqual(try LiveAppleEventSender.directObject(of: good).stringValue, "Spotify")
		let empty = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEAnswer, targetDescriptor: nil,
										   returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
		XCTAssertEqual(try LiveAppleEventSender.directObject(of: empty).descriptorType, typeNull)
	}

	// MARK: Events

	func testAddressesRunningPid() {
		let event = SpotifyAppleEvents.getEvent(Codes.playerState, ofCurrentTrack: false, pid: 4242)
		let address = event.attributeDescriptor(forKeyword: keyAddressAttr)
		XCTAssertEqual(address?.descriptorType, typeKernelProcessID)
		XCTAssertEqual(SpotifyAppleEventsTests.pid(of: address), 4242)
		XCTAssertEqual(event.eventClass, kAECoreSuite)
		XCTAssertEqual(event.eventID, kAEGetData)

		let sender = loadedSender()
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 4242 })
		_ = try? scripting.readState()
		try? scripting.send(.next)
		XCTAssertFalse(sender.events.isEmpty)
		for sent in sender.events {
			XCTAssertEqual(SpotifyAppleEventsTests.pid(of: sent.attributeDescriptor(forKeyword: keyAddressAttr)), 4242)
		}
		XCTAssertEqual(sender.permissionRequests, [4242])
	}

	func testReadStateReadsEveryProperty() throws {
		let sender = loadedSender()
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 7 })
		let state = try scripting.readState()
		XCTAssertEqual(state, SpotifyAppleEvents.parse(replies()))
		let asked = sender.events.compactMap { SpotifyAppleEventsTests.property(of: $0) }
		XCTAssertEqual(asked.first, Codes.playerState)
		XCTAssertEqual(Set(asked), [Codes.playerState, Codes.trackID, Codes.name, Codes.artist, Codes.album,
									Codes.artworkURL, Codes.duration, Codes.playerPosition])
		for event in sender.events {
			let property = SpotifyAppleEventsTests.property(of: event)
			let onTrack = property != Codes.playerState && property != Codes.playerPosition
			XCTAssertEqual(SpotifyAppleEventsTests.isTrackProperty(event), onTrack)
		}
	}

	func testStoppedReadsOnlyTheState() throws {
		let sender = loadedSender()
		sender.replies[Codes.playerState] = NSAppleEventDescriptor(enumCode: Codes.stopped)
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 7 })
		XCTAssertEqual(try scripting.readState(), .stopped)
		XCTAssertEqual(sender.events.count, 1)
	}

	func testArtworkErrorIsNotFatal() throws {
		let sender = loadedSender()
		sender.errors[Codes.artworkURL] = -1728
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 7 })
		let state = try scripting.readState()
		XCTAssertEqual(state.track?.title, "Bohemian Rhapsody - Remastered 2011")
		XCTAssertNil(state.track?.artworkURL)
	}

	func testMissingTrackThrowsNoSuchObject() {
		let sender = loadedSender()
		sender.errors[Codes.name] = -1728
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 7 })
		XCTAssertThrowsError(try scripting.readState()) { thrown in
			XCTAssertEqual(SpotifyAppleEvents.resolve(thrown), .stopped)
		}
	}

	func testNotRunningSendsNothing() throws {
		let sender = loadedSender()
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { nil })
		XCTAssertFalse(scripting.isRunning())
		XCTAssertEqual(try scripting.readState(), .unavailable)
		try scripting.send(.playPause)
		XCTAssertTrue(sender.events.isEmpty)
		XCTAssertTrue(sender.permissionRequests.isEmpty)
	}

	/// The permission check runs once per Spotify process; a refusal throws -1743.
	func testPermissionCheckedOncePerProcess() throws {
		let sender = loadedSender()
		var pid: pid_t = 10
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { pid })
		_ = try scripting.readState()
		_ = try scripting.readState()
		XCTAssertEqual(sender.permissionRequests, [10])
		pid = 11
		_ = try scripting.readState()
		XCTAssertEqual(sender.permissionRequests, [10, 11])

		let denied = loadedSender()
		denied.permissionStatus = -1743
		let refused = SpotifyAppleEvents(sender: denied, runningPid: { 12 })
		XCTAssertThrowsError(try refused.readState()) { thrown in
			XCTAssertEqual(SpotifyAppleEvents.resolve(thrown), .notPermitted)
		}
		XCTAssertTrue(denied.events.isEmpty)
	}

	func testScriptTimesOut() {
		let sender = loadedSender()
		sender.errors[Codes.playerState] = -1712
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 7 })
		XCTAssertThrowsError(try scripting.readState()) { thrown in
			XCTAssertNil(SpotifyAppleEvents.resolve(thrown))
		}
		XCTAssertEqual(sender.timeouts, [2])
		XCTAssertEqual(SpotifyAppleEvents.timeout, 2)
	}

	func testCommandsUseSpotifyCodes() throws {
		let sender = loadedSender()
		let scripting = SpotifyAppleEvents(sender: sender, runningPid: { 7 })
		try scripting.send(.playPause)
		try scripting.send(.next)
		try scripting.send(.previous)
		let ids = sender.events.map { ($0.eventClass, $0.eventID) }
		XCTAssertEqual(ids.map(\.0), [Codes.suite, Codes.suite, Codes.suite])
		XCTAssertEqual(ids.map(\.1), [Codes.playPause, Codes.next, Codes.previous])
	}

	func testCodesMatchSpotifyDictionary() {
		XCTAssertEqual(SpotifyAppleEvents.code("pPlS"), Codes.playerState)
		XCTAssertEqual(SpotifyAppleEvents.code("kPSP"), Codes.playing)
		XCTAssertEqual(SpotifyAppleEvents.code("kPSp"), Codes.paused)
		XCTAssertEqual(SpotifyAppleEvents.code("kPSS"), Codes.stopped)
		XCTAssertEqual(SpotifyAppleEvents.code("ID  "), Codes.trackID)
		XCTAssertEqual(SpotifyAppleEvents.code("pDur"), Codes.duration)
		XCTAssertEqual(SpotifyAppleEvents.code("spfy"), Codes.suite)
		XCTAssertEqual(SpotifyAppleEvents.code("PlPs"), Codes.playPause)
		XCTAssertEqual(SpotifyAppleEvents.bundleIdentifier, "com.spotify.client")
	}

}
