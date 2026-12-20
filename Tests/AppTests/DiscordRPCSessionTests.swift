//
//  DiscordRPCSessionTests.swift
//  AppTests
//
//  The local-RPC state machine over a fake transport and a fake token exchange: no
//  socket, no network, no Keychain. Tokens and codes here are made-up strings.
//

import XCTest
@testable import TouchbarCustomizations

/// Stands in for Discord's socket: records what the session sends, and lets a test play
/// Discord's side.
final class FakeDiscordTransport: DiscordTransport {
	var onFrame: ((DiscordIPCFrame) -> Void)?
	var onDisconnect: (() -> Void)?
	var opens = true
	private(set) var openCount = 0
	private(set) var closeCount = 0
	private(set) var isOpen = false
	private(set) var sent: [DiscordIPCFrame] = []

	func open() -> Bool {
		openCount += 1
		isOpen = opens
		return opens
	}

	func send(_ frame: DiscordIPCFrame) -> Bool {
		guard isOpen else {
			return false
		}
		sent.append(frame)
		return true
	}

	func close() {
		closeCount += 1
		isOpen = false
	}

	/// The JSON of every `.frame` sent, in order.
	var commands: [[String: Any]] {
		return sent.filter { $0.opcode == .frame }.compactMap {
			try? JSONSerialization.jsonObject(with: $0.payload) as? [String: Any]
		}
	}

	func last(_ cmd: String, evt: String? = nil) -> [String: Any]? {
		return commands.last { ($0["cmd"] as? String) == cmd && (evt == nil || ($0["evt"] as? String) == evt) }
	}

	func count(_ cmd: String) -> Int {
		return commands.filter { ($0["cmd"] as? String) == cmd }.count
	}

	/// Discord sends a frame.
	func receive(_ object: [String: Any], opcode: DiscordIPCOpcode = .frame) {
		let data = try! JSONSerialization.data(withJSONObject: object)
		onFrame?(DiscordIPCFrame(opcode: opcode, payload: data))
	}

	func ready() {
		receive(["cmd": "DISPATCH", "evt": "READY", "data": ["v": 1]])
	}

	/// Discord answers the last `cmd` the session sent.
	func reply(to cmd: String, data: [String: Any], evt: String? = nil) {
		guard let request = last(cmd) else {
			return XCTFail("\(cmd) was not sent")
		}
		var object: [String: Any] = ["cmd": cmd, "nonce": request["nonce"] ?? "", "data": data]
		if let evt {
			object["evt"] = evt
		}
		receive(object)
	}
}

/// Answers token requests when the test says so.
final class FakeTokenExchange: DiscordTokenExchanging {
	private(set) var grants: [DiscordTokenGrant] = []
	private(set) var clientIDs: [String] = []
	private(set) var redirectURIs: [String] = []
	private(set) var cancelCount = 0
	private var completions: [(DiscordTokens?) -> Void] = []

	func exchange(_ grant: DiscordTokenGrant, clientID: String, redirectURI: String,
				  completion: @escaping (DiscordTokens?) -> Void) {
		grants.append(grant)
		clientIDs.append(clientID)
		redirectURIs.append(redirectURI)
		completions.append(completion)
	}

	func cancel() {
		cancelCount += 1
	}

	func answer(_ tokens: DiscordTokens?) {
		guard !completions.isEmpty else {
			return XCTFail("no token request is waiting")
		}
		completions.removeFirst()(tokens)
	}
}

final class DiscordRPCSessionTests: XCTestCase {

	private let clientID = "1234567890123456789"
	private var now = Date(timeIntervalSince1970: 1_000_000)
	private var enabled = true
	private var socketExists = true
	private var transports: [FakeDiscordTransport] = []
	private var exchange: FakeTokenExchange!
	private var store: FakeTokenStore!
	private var events: [DiscordRPCEvent] = []
	/// Keeps the sessions a test made alive until it ends (their callbacks hold them weakly).
	private var sessions: [DiscordRPCSession] = []

	private var transport: FakeDiscordTransport {
		return transports.last!
	}

	override func setUp() {
		super.setUp()
		enabled = true
		socketExists = true
		transports = []
		events = []
		sessions = []
		exchange = FakeTokenExchange()
		store = FakeTokenStore()
	}

	private func fresh(_ access: String = "ACCESS-1") -> DiscordTokens {
		return DiscordTokens(accessToken: access, refreshToken: "REFRESH-1", expiresAt: now.addingTimeInterval(604800))
	}

	private func expired() -> DiscordTokens {
		return DiscordTokens(accessToken: "ACCESS-old", refreshToken: "REFRESH-old", expiresAt: now.addingTimeInterval(-10))
	}

	private func makeSession(clientID: String? = nil) -> DiscordRPCSession {
		let id = clientID ?? self.clientID
		let session = DiscordRPCSession(
			makeTransport: { [unowned self] in
				let transport = FakeDiscordTransport()
				transport.opens = self.socketExists
				self.transports.append(transport)
				return transport
			},
			exchange: exchange, tokenStore: store,
			isEnabled: { [unowned self] in self.enabled },
			clientID: { id }, redirectURI: { "x-redirect:local" },
			now: { [unowned self] in self.now })
		session.onEvent = { [unowned self] in self.events.append($0) }
		sessions.append(session)
		return session
	}

	/// Start, handshake and READY.
	private func startReady(_ session: DiscordRPCSession) {
		session.start()
		XCTAssertEqual(transport.sent.first?.opcode, .handshake)
		transport.ready()
	}

	/// From stored fresh tokens to a connected session.
	private func connected() -> DiscordRPCSession {
		store.tokens = fresh()
		let session = makeSession()
		startReady(session)
		transport.reply(to: "AUTHENTICATE", data: ["user": ["id": "1"]])
		XCTAssertEqual(session.state, .connected)
		return session
	}

	// MARK: Handshake

	func testHandshakeCarriesVersionAndClientID() throws {
		let session = makeSession()
		session.start()
		let frame = try XCTUnwrap(transport.sent.first)
		XCTAssertEqual(frame.opcode, .handshake)
		let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: frame.payload) as? [String: Any])
		XCTAssertEqual(object["v"] as? Int, 1)
		XCTAssertEqual(object["client_id"] as? String, clientID)
		XCTAssertEqual(session.state, .handshaking)
	}

	func testPingIsAnsweredWithPong() {
		let session = makeSession()
		session.start()
		transport.receive(["x": 1], opcode: .ping)
		XCTAssertEqual(transport.sent.last?.opcode, .pong)
		_ = session
	}

	// MARK: Authorization

	func testAuthorizeOnlyAfterConnect() throws {
		let session = makeSession()
		startReady(session)
		XCTAssertEqual(session.state, .needsConnect)
		XCTAssertEqual(transport.count("AUTHORIZE"), 0)
		XCTAssertTrue(exchange.grants.isEmpty)
		XCTAssertEqual(transport.commands.count, 0)

		session.connect()
		let authorize = try XCTUnwrap(transport.last("AUTHORIZE"))
		let args = try XCTUnwrap(authorize["args"] as? [String: Any])
		XCTAssertEqual(args["client_id"] as? String, clientID)
		XCTAssertEqual(args["scopes"] as? [String], ["rpc", "rpc.voice.read"])
		XCTAssertEqual(args["code_challenge_method"] as? String, "S256")
		let challenge = try XCTUnwrap(args["code_challenge"] as? String)
		XCTAssertEqual(session.state, .authorizing)

		transport.reply(to: "AUTHORIZE", data: ["code": "CODE-1"])
		XCTAssertEqual(session.state, .exchanging)
		guard case let .authorizationCode(code, verifier)? = exchange.grants.first else {
			return XCTFail("no code exchange")
		}
		XCTAssertEqual(code, "CODE-1")
		XCTAssertEqual(PKCE.challenge(for: verifier), challenge)
		XCTAssertEqual(exchange.clientIDs, [clientID])
		XCTAssertEqual(exchange.redirectURIs, ["x-redirect:local"])

		exchange.answer(fresh())
		XCTAssertEqual(store.tokens, fresh())
		let authenticate = try XCTUnwrap(transport.last("AUTHENTICATE"))
		XCTAssertEqual((authenticate["args"] as? [String: Any])?["access_token"] as? String, "ACCESS-1")
		XCTAssertEqual(session.state, .authenticating)
		transport.reply(to: "AUTHENTICATE", data: ["user": ["id": "1"]])
		XCTAssertEqual(session.state, .connected)
	}

	/// Connect pressed before Discord answered: AUTHORIZE goes out after READY.
	func testConnectBeforeReadyAuthorizesAfterReady() {
		let session = makeSession()
		session.connect()
		XCTAssertEqual(transports.count, 1)
		XCTAssertEqual(transport.count("AUTHORIZE"), 0)
		transport.ready()
		XCTAssertEqual(transport.count("AUTHORIZE"), 1)
	}

	/// Connect while signed in (or while a sign-in runs) sends no second AUTHORIZE.
	func testConnectWhileConnectedDoesNothing() {
		let session = connected()
		session.connect()
		XCTAssertEqual(transport.count("AUTHORIZE"), 0)
		XCTAssertEqual(session.state, .connected)
	}

	/// After a refused consent, Connect asks again (one AUTHORIZE per press).
	func testConnectAgainAfterFailure() {
		let session = makeSession()
		startReady(session)
		session.connect()
		transport.reply(to: "AUTHORIZE", data: ["code": 5000], evt: "ERROR")
		session.connect()
		session.connect()
		XCTAssertEqual(transport.count("AUTHORIZE"), 2)
	}

	func testRefusedConsentFailsWithoutRequest() {
		let session = makeSession()
		startReady(session)
		session.connect()
		transport.reply(to: "AUTHORIZE", data: ["code": 5000, "message": "OAuth2 Error"], evt: "ERROR")
		XCTAssertEqual(session.state, .failed(.signInFailed))
		XCTAssertTrue(exchange.grants.isEmpty)
		XCTAssertNil(store.tokens)
	}

	func testFailedExchangeStoresNothing() {
		let session = makeSession()
		startReady(session)
		session.connect()
		transport.reply(to: "AUTHORIZE", data: ["code": "CODE-1"])
		exchange.answer(nil)
		XCTAssertEqual(session.state, .failed(.signInFailed))
		XCTAssertNil(store.tokens)
		XCTAssertEqual(transport.count("AUTHENTICATE"), 0)
	}

	func testStoredTokenAuthenticatesWithoutAuthorize() {
		_ = connected()
		XCTAssertEqual(transport.count("AUTHORIZE"), 0)
		XCTAssertTrue(exchange.grants.isEmpty)
	}

	// MARK: Refresh

	func testRefreshOncePerExpiry() {
		store.tokens = expired()
		let session = makeSession()
		startReady(session)
		XCTAssertEqual(exchange.grants.count, 1)
		guard case let .refreshToken(refresh)? = exchange.grants.first else {
			return XCTFail("no refresh")
		}
		XCTAssertEqual(refresh, "REFRESH-old")
		XCTAssertEqual(transport.count("AUTHENTICATE"), 0)
		exchange.answer(nil)
		XCTAssertEqual(session.state, .failed(.signInFailed))

		// Discord restarts: the same expired token is not refreshed again.
		session.stop()
		startReady(session)
		XCTAssertEqual(exchange.grants.count, 1)
		XCTAssertEqual(session.state, .needsConnect)
	}

	func testRefreshSucceedsThenAuthenticates() throws {
		store.tokens = expired()
		let session = makeSession()
		startReady(session)
		exchange.answer(fresh("ACCESS-new"))
		XCTAssertEqual(store.tokens?.accessToken, "ACCESS-new")
		let authenticate = try XCTUnwrap(transport.last("AUTHENTICATE"))
		XCTAssertEqual((authenticate["args"] as? [String: Any])?["access_token"] as? String, "ACCESS-new")
	}

	/// Discord rejects a stored token (4006): one refresh; a rejected refreshed token
	/// is not refreshed again.
	func testRejectedTokenRefreshesOnce() {
		store.tokens = fresh()
		let session = makeSession()
		startReady(session)
		transport.reply(to: "AUTHENTICATE", data: ["code": 4006, "message": "Invalid token"], evt: "ERROR")
		XCTAssertEqual(exchange.grants.count, 1)
		exchange.answer(fresh("ACCESS-2"))
		transport.reply(to: "AUTHENTICATE", data: ["code": 4006, "message": "Invalid token"], evt: "ERROR")
		XCTAssertEqual(exchange.grants.count, 1)
		XCTAssertEqual(session.state, .failed(.signInFailed))
	}

	/// A refreshed token Discord also rejects is deleted: later starts wait for Connect
	/// and never refresh again.
	func testRejectedRefreshedTokenIsDeletedAcrossRestarts() {
		store.tokens = fresh()
		let session = makeSession()
		startReady(session)
		transport.reply(to: "AUTHENTICATE", data: ["code": 4006, "message": "Invalid token"], evt: "ERROR")
		exchange.answer(fresh("ACCESS-2"))
		transport.reply(to: "AUTHENTICATE", data: ["code": 4006, "message": "Invalid token"], evt: "ERROR")
		XCTAssertNil(store.tokens)
		session.stop()
		startReady(session)
		XCTAssertEqual(session.state, .needsConnect)
		XCTAssertEqual(transport.count("AUTHENTICATE"), 0)
		session.stop()
		startReady(session)
		XCTAssertEqual(exchange.grants.count, 1)
		XCTAssertEqual(session.state, .needsConnect)
	}

	// MARK: Commands

	func testOnlyAllowedCommandsAreSent() throws {
		let session = connected()
		transport.reply(to: "GET_SELECTED_VOICE_CHANNEL", data: [
			"id": "C1", "name": "General",
			"voice_states": [["nick": "Gee", "user": ["id": "U1", "username": "gary"]],
							 ["user": ["id": "U2", "username": "bob", "global_name": "Bob"]]]
		])
		transport.receive(["cmd": "DISPATCH", "evt": "VOICE_CHANNEL_SELECT", "data": ["channel_id": "C2"]])
		transport.reply(to: "GET_SELECTED_VOICE_CHANNEL", data: ["id": "C2", "name": "Other", "voice_states": []])
		transport.receive(["cmd": "DISPATCH", "evt": "SPEAKING_START", "data": ["user_id": "U1", "channel_id": "C2"]])

		XCTAssertFalse(session.send(command: "SET_VOICE_SETTINGS", args: ["mute": true]))
		XCTAssertFalse(session.send(command: "SELECT_VOICE_CHANNEL", args: ["channel_id": "C9"]))
		XCTAssertFalse(session.send(command: "SUBSCRIBE", args: [:], event: "MESSAGE_CREATE"))
		XCTAssertFalse(session.send(command: "GET_GUILDS", args: [:]))

		let allowed: Set<String> = ["AUTHORIZE", "AUTHENTICATE", "GET_SELECTED_VOICE_CHANNEL", "SUBSCRIBE"]
		let allowedEvents: Set<String> = ["VOICE_CHANNEL_SELECT", "SPEAKING_START", "SPEAKING_STOP",
										  "VOICE_STATE_CREATE", "VOICE_STATE_UPDATE", "VOICE_STATE_DELETE"]
		XCTAssertEqual(DiscordRPCSession.allowedCommands, allowed)
		XCTAssertEqual(DiscordRPCSession.allowedEvents, allowedEvents)
		for command in transport.commands {
			let cmd = try XCTUnwrap(command["cmd"] as? String)
			XCTAssertTrue(allowed.contains(cmd), cmd)
			if cmd == "SUBSCRIBE" {
				XCTAssertTrue(allowedEvents.contains(command["evt"] as? String ?? ""), "\(command)")
			}
		}
		let subscribed = transport.commands.filter { $0["cmd"] as? String == "SUBSCRIBE" }.map { command -> String in
			let channel = (command["args"] as? [String: Any])?["channel_id"] as? String ?? ""
			return (command["evt"] as? String ?? "") + ":" + channel
		}
		XCTAssertEqual(Set(subscribed), Set(["VOICE_CHANNEL_SELECT:"] + ["C1", "C2"].flatMap { channel in
			["SPEAKING_START", "SPEAKING_STOP", "VOICE_STATE_CREATE", "VOICE_STATE_UPDATE", "VOICE_STATE_DELETE"]
				.map { "\($0):\(channel)" }
		}))
		XCTAssertEqual(subscribed.count, 11)
	}

	func testVoiceEventsReachTheListener() {
		_ = connected()
		transport.reply(to: "GET_SELECTED_VOICE_CHANNEL", data: [
			"id": "C1", "name": "General",
			"voice_states": [["nick": "Gee", "user": ["id": "U1", "username": "gary"]],
							 ["user": ["id": "U2", "username": "bob", "global_name": "Bob"]]]
		])
		transport.receive(["cmd": "DISPATCH", "evt": "SPEAKING_START", "data": ["user_id": "U2", "channel_id": "C1"]])
		transport.receive(["cmd": "DISPATCH", "evt": "SPEAKING_STOP", "data": ["user_id": "U2", "channel_id": "C1"]])
		transport.receive(["cmd": "DISPATCH", "evt": "VOICE_STATE_CREATE",
						   "data": ["user": ["id": "U3", "username": "cat"]]])
		transport.receive(["cmd": "DISPATCH", "evt": "VOICE_STATE_DELETE",
						   "data": ["user": ["id": "U3", "username": "cat"]]])
		transport.receive(["cmd": "DISPATCH", "evt": "VOICE_CHANNEL_SELECT", "data": ["channel_id": NSNull()]])
		XCTAssertEqual(events, [
			.channel(id: "C1", name: "General", members: ["U1": "Gee", "U2": "Bob"]),
			.speakingStarted(userID: "U2"),
			.speakingStopped(userID: "U2"),
			.memberUpdated(userID: "U3", name: "cat"),
			.memberLeft(userID: "U3"),
			.noChannel
		])
	}

	func testNotInAChannel() {
		_ = connected()
		transport.reply(to: "GET_SELECTED_VOICE_CHANNEL", data: [:])
		XCTAssertEqual(events, [.noChannel])
		XCTAssertEqual(transport.commands.filter { $0["cmd"] as? String == "SUBSCRIBE" }.count, 1)
	}

	// MARK: Failures and the switch

	func testInvalidClientIdStopsWithoutRetryLoop() {
		let session = makeSession()
		session.start()
		transport.receive(["code": 4000, "message": "Invalid Client ID"], opcode: .close)
		XCTAssertEqual(session.state, .failed(.invalidClientID))
		XCTAssertEqual(transport.closeCount, 1)
		// Starting again with the same client id opens nothing.
		session.start()
		session.connect()
		XCTAssertEqual(transports.count, 1)
		XCTAssertEqual(session.state, .failed(.invalidClientID))
		XCTAssertTrue(exchange.grants.isEmpty)
	}

	func testMalformedClientIdNeverConnects() {
		for bad in ["", "abc", "12345", "1234567890123456789012345", "12345678901234567 8", "1234567890123456789\""] {
			let session = makeSession(clientID: bad)
			session.start()
			session.connect()
			XCTAssertEqual(session.state, .failed(.invalidClientID), bad)
		}
		XCTAssertTrue(transports.isEmpty)
	}

	func testSwitchOffDeletesTokensAndCloses() {
		let session = connected()
		enabled = false
		session.switchOff()
		XCTAssertNil(store.tokens)
		XCTAssertEqual(store.deleteCount, 1)
		XCTAssertFalse(transport.isOpen)
		XCTAssertEqual(session.state, .off)
		session.start()
		session.connect()
		XCTAssertEqual(transports.count, 1)
		XCTAssertTrue(exchange.grants.isEmpty)
	}

	/// The switch going off while a token request runs: its answer is not kept.
	func testAnswerAfterSwitchOffIsDropped() {
		let session = makeSession()
		startReady(session)
		session.connect()
		transport.reply(to: "AUTHORIZE", data: ["code": "CODE-1"])
		enabled = false
		session.switchOff()
		exchange.answer(fresh())
		XCTAssertNil(store.tokens)
		XCTAssertEqual(session.state, .off)
		XCTAssertEqual(transport.count("AUTHENTICATE"), 0)
	}

	/// The switch going off cancels a token request on its way.
	func testSwitchOffCancelsTokenRequest() {
		let session = makeSession()
		startReady(session)
		session.connect()
		transport.reply(to: "AUTHORIZE", data: ["code": "CODE-1"])
		XCTAssertEqual(exchange.cancelCount, 0)
		enabled = false
		session.switchOff()
		XCTAssertEqual(exchange.cancelCount, 1)
	}

	/// A Connect press waiting for READY is forgotten when Discord goes away: the next
	/// start shows no consent prompt without a new press.
	func testDisconnectForgetsPendingConnect() {
		let session = makeSession()
		session.start()
		session.connect()
		transport.onDisconnect?()
		session.start()
		transport.ready()
		XCTAssertEqual(transport.count("AUTHORIZE"), 0)
		XCTAssertEqual(session.state, .needsConnect)
	}

	func testSwitchOffMakesNoConnection() {
		enabled = false
		let session = makeSession()
		session.start()
		session.connect()
		XCTAssertTrue(transports.isEmpty)
		XCTAssertEqual(session.state, .off)
	}

	func testDiscordGoneWaits() {
		let session = connected()
		transport.onDisconnect?()
		XCTAssertEqual(session.state, .waitingForDiscord)
		XCTAssertEqual(transports.count, 1)
		XCTAssertNotNil(store.tokens)
	}

	/// Connect pressed while Discord is not running is forgotten: when Discord starts
	/// later, no consent prompt appears without a new press.
	func testConnectWithoutSocketIsForgotten() {
		socketExists = false
		let session = makeSession()
		session.connect()
		XCTAssertEqual(session.state, .waitingForDiscord)
		socketExists = true
		session.start()
		transport.ready()
		XCTAssertEqual(transport.count("AUTHORIZE"), 0)
		XCTAssertEqual(session.state, .needsConnect)
	}

	/// No Discord socket: the session waits and sends nothing.
	func testNoSocketWaits() {
		socketExists = false
		let session = makeSession()
		session.start()
		XCTAssertEqual(session.state, .waitingForDiscord)
		XCTAssertTrue(transport.sent.isEmpty)
	}

	/// Off on a fresh install; the app ships no client id and no redirect URI.
	func testPreferenceDefaults() {
		_ = makeIsolatedDefaults(for: self)
		XCTAssertFalse(Preferences[.discordVoiceStatusEnabled] as Bool)
		XCTAssertEqual(Preferences[.discordClientID] as String, "")
		XCTAssertEqual(Preferences[.discordRedirectURI] as String, "")
		Preferences[.discordVoiceStatusEnabled] = true
		Preferences[.discordClientID] = clientID
		XCTAssertTrue(Preferences[.discordVoiceStatusEnabled] as Bool)
		XCTAssertEqual(Preferences[.discordClientID] as String, clientID)
	}

	func testSharedSessionIsInertUnderTests() {
		let session = DiscordRPCSession.shared
		XCTAssertTrue(session.isInert)
		session.start()
		session.connect()
		XCTAssertEqual(session.state, .off)
	}

	func testStateNeverShowsTokens() {
		let session = connected()
		for text in [String(describing: session), dumped(session), String(describing: session.state)] {
			XCTAssertFalse(text.contains("ACCESS-1"), text)
			XCTAssertFalse(text.contains("REFRESH-1"), text)
		}
	}

}
