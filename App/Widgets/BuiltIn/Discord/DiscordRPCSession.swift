//
//  DiscordRPCSession.swift
//  Touchbar Customizations
//
//  Discord voice status over Discord's local RPC: handshake, then
//  AUTHENTICATE with the stored token, a refresh when it has expired or Discord rejects
//  it (at most once per expiry), or AUTHORIZE, only after the user pressed Connect. Once
//  signed in it reads the selected voice channel and subscribes to its voice and
//  speaking events. It sends only the read commands in `allowedCommands`: never
//  SET_VOICE_SETTINGS, SELECT_VOICE_CHANNEL or any other write. Main thread only.
//
//  Channel and member names pass through to the event observers and are not kept here. Tokens,
//  codes and verifiers are never printed or logged.
//

import Combine
import Foundation

/// The socket to Discord, or a fake in tests. Callbacks arrive on main.
protocol DiscordTransport: AnyObject {
	var onFrame: ((DiscordIPCFrame) -> Void)? { get set }
	/// The socket ended (Discord quit). Not called after `close()`.
	var onDisconnect: (() -> Void)? { get set }
	func open() -> Bool
	@discardableResult
	func send(_ frame: DiscordIPCFrame) -> Bool
	func close()
}

/// Trades a grant for tokens (`DiscordTokenExchange`, or a fake in tests).
protocol DiscordTokenExchanging: AnyObject {
	func exchange(_ grant: DiscordTokenGrant, clientID: String, redirectURI: String,
				  completion: @escaping (DiscordTokens?) -> Void)
	/// Ends every request on its way; their completions get nil.
	func cancel()
}

/// What the voice status needs to know. Names are Discord's, in memory only.
enum DiscordRPCEvent: Equatable {
	/// The user is in this voice channel; `members` maps user ids to display names.
	case channel(id: String, name: String, members: [String: String])
	/// The user is in no voice channel.
	case noChannel
	case speakingStarted(userID: String)
	case speakingStopped(userID: String)
	case memberUpdated(userID: String, name: String)
	case memberLeft(userID: String)
}

final class DiscordRPCSession: CustomStringConvertible, CustomReflectable {

	enum Failure: Equatable {
		/// Discord refused the client id (close code 4000), or it is not a Discord id.
		case invalidClientID
		/// Consent refused, or the token request failed: the pane says "Sign-in failed".
		case signInFailed
	}

	enum State: Equatable {
		/// The switch is off: no socket, no request, no token kept.
		case off
		/// Discord is not running, or its socket went away.
		case waitingForDiscord
		case handshaking
		/// No usable token: waits for the user to press Connect.
		case needsConnect
		/// AUTHORIZE sent: Discord shows its consent prompt.
		case authorizing
		/// A token request is on its way.
		case exchanging
		case authenticating
		case connected
		case failed(Failure)
	}

	static let allowedCommands: Set<String> = ["AUTHORIZE", "AUTHENTICATE", "GET_SELECTED_VOICE_CHANNEL", "SUBSCRIBE"]
	static let allowedEvents: Set<String> = ["VOICE_CHANNEL_SELECT", "SPEAKING_START", "SPEAKING_STOP",
											 "VOICE_STATE_CREATE", "VOICE_STATE_UPDATE", "VOICE_STATE_DELETE"]
	static let scopes = ["rpc", "rpc.voice.read"]
	/// Events subscribed per voice channel.
	static let channelEvents = ["SPEAKING_START", "SPEAKING_STOP", "VOICE_STATE_CREATE", "VOICE_STATE_UPDATE",
								"VOICE_STATE_DELETE"]
	/// RPC error codes meaning Discord did not accept the token.
	static let rejectedTokenCodes: Set<Int> = [4006, 4009]
	static let invalidClientIDCloseCode = 4000
	/// A token this close to its expiry is refreshed instead of used.
	static let expiryMargin: TimeInterval = 60

	/// The app's session. Under XCTest it is inert: no socket, no request, no Keychain.
	static let shared = DiscordRPCSession(
		makeTransport: { DiscordIPCClient() },
		exchange: DiscordTokenExchange.shared, tokenStore: DiscordTokenStore.shared,
		isEnabled: { Preferences[.discordVoiceStatusEnabled] },
		clientID: { Preferences[.discordClientID] }, redirectURI: { Preferences[.discordRedirectURI] },
		isInert: AppDelegate.isRunningTests)

	/// A Discord application id: a snowflake of 17 to 20 digits.
	static func isValidClientID(_ id: String) -> Bool {
		return (17...20).contains(id.count) && id.allSatisfy { $0.isASCII && $0.isNumber }
	}

	var onStateChange: ((State) -> Void)?
	/// One more event listener, beside the observers. Tests use it.
	var onEvent: ((DiscordRPCEvent) -> Void)?
	private(set) var state: State = .off {
		didSet {
			if state != oldValue {
				onStateChange?(state)
				notificationCenter.post(name: .discordVoiceSessionDidChange, object: self)
			}
		}
	}
	let isInert: Bool
	/// A socket to Discord is open (or being opened).
	var isRunning: Bool { transport != nil }

	private let notificationCenter: NotificationCenter
	private let makeTransport: () -> DiscordTransport
	private let exchange: DiscordTokenExchanging
	private let tokenStore: TokenStoring
	private let isEnabled: () -> Bool
	private let clientID: () -> String
	private let redirectURI: () -> String
	private let makePKCE: () -> PKCE?
	private let now: () -> Date

	private var transport: DiscordTransport?
	/// The client id of the open connection.
	private var activeClientID = ""
	/// A client id Discord refused: not tried again until it changes.
	private var refusedClientID: String?
	private var isReady = false
	/// The user pressed Connect and no AUTHORIZE has been sent for it yet.
	private var wantsAuthorize = false
	private var pkce: PKCE?
	/// The expiry of the last token refreshed, so one token is refreshed at most once.
	private var refreshedExpiry: Date?
	/// The token being authenticated came from a refresh just now: a rejection is final.
	private var authenticatingFreshToken = false
	/// Commands waiting for an answer, by nonce.
	private var pending: [String: String] = [:]
	private var subscribedChannels: Set<String> = []
	/// Bumped whenever the connection ends, so late answers are dropped.
	private var generation = 0

	init(makeTransport: @escaping () -> DiscordTransport, exchange: DiscordTokenExchanging, tokenStore: TokenStoring,
		 isEnabled: @escaping () -> Bool, clientID: @escaping () -> String, redirectURI: @escaping () -> String,
		 makePKCE: @escaping () -> PKCE? = PKCE.make, now: @escaping () -> Date = Date.init, isInert: Bool = false,
		 notificationCenter: NotificationCenter = .default) {
		self.notificationCenter = notificationCenter
		self.makeTransport = makeTransport
		self.exchange = exchange
		self.tokenStore = tokenStore
		self.isEnabled = isEnabled
		self.clientID = clientID
		self.redirectURI = redirectURI
		self.makePKCE = makePKCE
		self.now = now
		self.isInert = isInert
	}

	// MARK: Owners

	private var eventObservers: [UUID: (DiscordRPCEvent) -> Void] = [:]
	/// The owners that want the session running now.
	private var wanters: Set<ObjectIdentifier> = []

	/// Calls `handler` with every event until the returned token is cancelled or released.
	func observeEvents(_ handler: @escaping (DiscordRPCEvent) -> Void) -> AnyCancellable {
		let key = UUID()
		eventObservers[key] = handler
		return AnyCancellable { [weak self] in
			self?.eventObservers[key] = nil
		}
	}

	/// Records whether `owner` wants the session running. It runs while at least one owner
	/// wants it and stops only when the last one lets go. Wanting again retries a start
	/// (Discord may have launched since).
	func setWants(_ wants: Bool, owner: AnyObject) {
		let id = ObjectIdentifier(owner)
		if wants {
			wanters.insert(id)
			start()
		} else if wanters.remove(id) != nil, wanters.isEmpty {
			stop()
		}
	}

	/// True while some owner wants the session running.
	var isWanted: Bool { !wanters.isEmpty }

	private func emit(_ event: DiscordRPCEvent) {
		onEvent?(event)
		for handler in eventObservers.values {
			handler(event)
		}
	}

	// MARK: Inputs

	/// Connects to Discord if the switch is on and nothing is open yet: Discord launched,
	/// the row became active, or the switch was turned on.
	func start() {
		guard !isInert, isEnabled(), transport == nil else {
			return
		}
		let id = clientID()
		guard DiscordRPCSession.isValidClientID(id), id != refusedClientID else {
			state = .failed(.invalidClientID)
			return
		}
		let transport = makeTransport()
		let generation = self.generation
		transport.onFrame = { [weak self] frame in
			guard let self, self.generation == generation else {
				return
			}
			self.handle(frame)
		}
		transport.onDisconnect = { [weak self] in
			guard let self, self.generation == generation else {
				return
			}
			self.endConnection(.waitingForDiscord)
		}
		guard transport.open() else {
			transport.onFrame = nil
			transport.onDisconnect = nil
			// A Connect press belongs to a connection; without one it is forgotten.
			wantsAuthorize = false
			state = .waitingForDiscord
			return
		}
		self.transport = transport
		activeClientID = id
		isReady = false
		state = .handshaking
		let handshake: [String: Any] = ["v": 1, "client_id": id]
		guard let payload = try? JSONSerialization.data(withJSONObject: handshake),
			  transport.send(DiscordIPCFrame(opcode: .handshake, payload: payload)) else {
			endConnection(.waitingForDiscord)
			return
		}
	}

	/// The user pressed Connect: AUTHORIZE (Discord's consent prompt) as soon as Discord is ready.
	func connect() {
		guard !isInert, isEnabled() else {
			return
		}
		if transport == nil {
			wantsAuthorize = true
			start()
		} else if !isReady {
			wantsAuthorize = true
		} else if [.needsConnect, .failed(.signInFailed)].contains(state) {
			authorize()
		}
	}

	/// Closes the connection and keeps the tokens (Discord quit, the row went away).
	func stop() {
		endConnection(isEnabled() ? .waitingForDiscord : .off)
	}

	/// The switch went off: delete the tokens and close. Nothing runs until it is on again.
	func switchOff() {
		exchange.cancel()
		tokenStore.delete()
		refreshedExpiry = nil
		refusedClientID = nil
		endConnection(.off)
	}

	// MARK: Commands

	/// Sends `command` if it is one of the allowed read commands (and, for SUBSCRIBE, an
	/// allowed event). Returns false, sending nothing, otherwise.
	@discardableResult
	func send(command: String, args: [String: Any], event: String? = nil) -> Bool {
		guard DiscordRPCSession.allowedCommands.contains(command), let transport else {
			return false
		}
		if command == "SUBSCRIBE" {
			guard let event, DiscordRPCSession.allowedEvents.contains(event) else {
				return false
			}
		} else if event != nil {
			return false
		}
		let nonce = UUID().uuidString.lowercased()
		var object: [String: Any] = ["cmd": command, "nonce": nonce, "args": args]
		if let event {
			object["evt"] = event
		}
		guard let payload = try? JSONSerialization.data(withJSONObject: object) else {
			return false
		}
		pending[nonce] = command
		return transport.send(DiscordIPCFrame(opcode: .frame, payload: payload))
	}

	private func authorize() {
		guard let pkce = makePKCE() else {
			state = .failed(.signInFailed)
			return
		}
		wantsAuthorize = false
		self.pkce = pkce
		state = .authorizing
		send(command: "AUTHORIZE", args: [
			"client_id": activeClientID,
			"scopes": DiscordRPCSession.scopes,
			"code_challenge": pkce.challenge,
			"code_challenge_method": PKCE.method
		])
	}

	private func authenticate(_ tokens: DiscordTokens, fresh: Bool) {
		authenticatingFreshToken = fresh
		state = .authenticating
		send(command: "AUTHENTICATE", args: ["access_token": tokens.accessToken])
	}

	/// Uses the stored token, refreshes it once if it has expired, or waits for Connect.
	private func signIn() {
		guard let tokens = tokenStore.load() else {
			return needsConnect()
		}
		if tokens.expiresAt.timeIntervalSince(now()) > DiscordRPCSession.expiryMargin {
			authenticate(tokens, fresh: false)
		} else {
			refresh(tokens)
		}
	}

	private func refresh(_ tokens: DiscordTokens) {
		guard refreshedExpiry != tokens.expiresAt else {
			return needsConnect()
		}
		refreshedExpiry = tokens.expiresAt
		request(.refreshToken(tokens.refreshToken))
	}

	private func needsConnect() {
		if wantsAuthorize {
			authorize()
		} else {
			state = .needsConnect
		}
	}

	private func request(_ grant: DiscordTokenGrant) {
		state = .exchanging
		let generation = self.generation
		exchange.exchange(grant, clientID: activeClientID, redirectURI: redirectURI()) { [weak self] tokens in
			guard let self, self.generation == generation, self.isEnabled() else {
				return
			}
			guard let tokens, self.tokenStore.save(tokens) else {
				self.state = .failed(.signInFailed)
				return
			}
			self.authenticate(tokens, fresh: true)
		}
	}

	// MARK: Frames

	private func handle(_ frame: DiscordIPCFrame) {
		switch frame.opcode {
		case .ping:
			transport?.send(DiscordIPCFrame(opcode: .pong, payload: frame.payload))
		case .close:
			let object = try? JSONSerialization.jsonObject(with: frame.payload) as? [String: Any]
			if (object?["code"] as? NSNumber)?.intValue == DiscordRPCSession.invalidClientIDCloseCode {
				refusedClientID = activeClientID
				endConnection(.failed(.invalidClientID))
			} else {
				endConnection(.waitingForDiscord)
			}
		case .frame:
			guard let object = try? JSONSerialization.jsonObject(with: frame.payload) as? [String: Any] else {
				return
			}
			handle(object)
		case .handshake, .pong:
			break
		}
	}

	private func handle(_ object: [String: Any]) {
		let command = object["cmd"] as? String
		let event = object["evt"] as? String
		let data = object["data"] as? [String: Any] ?? [:]
		if command == "DISPATCH" {
			return dispatch(event, data)
		}
		guard let nonce = object["nonce"] as? String, let sent = pending.removeValue(forKey: nonce), sent == command else {
			return
		}
		let errorCode = event == "ERROR" ? (data["code"] as? NSNumber)?.intValue ?? 0 : nil
		switch sent {
		case "AUTHORIZE":
			let verifier = pkce?.verifier
			pkce = nil
			guard errorCode == nil, let code = data["code"] as? String, !code.isEmpty, let verifier else {
				state = .failed(.signInFailed)
				return
			}
			request(.authorizationCode(code: code, verifier: verifier))
		case "AUTHENTICATE":
			if let errorCode {
				authenticationRejected(code: errorCode)
			} else {
				authenticatingFreshToken = false
				wantsAuthorize = false
				state = .connected
				send(command: "SUBSCRIBE", args: [:], event: "VOICE_CHANNEL_SELECT")
				send(command: "GET_SELECTED_VOICE_CHANNEL", args: [:])
			}
		case "GET_SELECTED_VOICE_CHANNEL":
			guard errorCode == nil else {
				return
			}
			selectedChannel(data)
		default:
			break
		}
	}

	private func authenticationRejected(code: Int) {
		if authenticatingFreshToken {
			// Discord rejects even a token refreshed just now: drop it, so no later start
			// refreshes again. Only Connect signs in from here.
			tokenStore.delete()
		}
		guard !authenticatingFreshToken, DiscordRPCSession.rejectedTokenCodes.contains(code),
			  let tokens = tokenStore.load() else {
			authenticatingFreshToken = false
			state = .failed(.signInFailed)
			return
		}
		guard refreshedExpiry != tokens.expiresAt else {
			state = .failed(.signInFailed)
			return
		}
		refresh(tokens)
	}

	private func dispatch(_ event: String?, _ data: [String: Any]) {
		switch event {
		case "READY":
			guard !isReady else {
				return
			}
			isReady = true
			signIn()
		case "VOICE_CHANNEL_SELECT":
			guard state == .connected else {
				return
			}
			if data["channel_id"] as? String == nil {
				emit(.noChannel)
			} else {
				send(command: "GET_SELECTED_VOICE_CHANNEL", args: [:])
			}
		case "SPEAKING_START", "SPEAKING_STOP":
			guard let user = data["user_id"] as? String else {
				return
			}
			emit(event == "SPEAKING_START" ? .speakingStarted(userID: user) : .speakingStopped(userID: user))
		case "VOICE_STATE_CREATE", "VOICE_STATE_UPDATE":
			guard let (user, name) = DiscordRPCSession.member(data) else {
				return
			}
			emit(.memberUpdated(userID: user, name: name))
		case "VOICE_STATE_DELETE":
			guard let (user, _) = DiscordRPCSession.member(data) else {
				return
			}
			emit(.memberLeft(userID: user))
		default:
			break
		}
	}

	private func selectedChannel(_ data: [String: Any]) {
		guard let id = data["id"] as? String, !id.isEmpty else {
			emit(.noChannel)
			return
		}
		var members: [String: String] = [:]
		for voiceState in data["voice_states"] as? [[String: Any]] ?? [] {
			if let (user, name) = DiscordRPCSession.member(voiceState) {
				members[user] = name
			}
		}
		if !subscribedChannels.contains(id) {
			subscribedChannels.insert(id)
			for event in DiscordRPCSession.channelEvents {
				send(command: "SUBSCRIBE", args: ["channel_id": id], event: event)
			}
		}
		emit(.channel(id: id, name: data["name"] as? String ?? "", members: members))
	}

	/// A voice state's user id and the name Discord shows: nick, else global name, else username.
	private static func member(_ voiceState: [String: Any]) -> (String, String)? {
		guard let user = voiceState["user"] as? [String: Any], let id = user["id"] as? String else {
			return nil
		}
		let names = [voiceState["nick"], user["global_name"], user["username"]].compactMap { $0 as? String }
		return (id, names.first { !$0.isEmpty } ?? "")
	}

	// MARK: Ending

	private func endConnection(_ next: State) {
		generation += 1
		if let transport {
			transport.onFrame = nil
			transport.onDisconnect = nil
			transport.close()
		}
		transport = nil
		isReady = false
		pkce = nil
		pending.removeAll()
		subscribedChannels.removeAll()
		authenticatingFreshToken = false
		// A Connect press belongs to the connection it was made on.
		wantsAuthorize = false
		state = next
	}

	var description: String { return "DiscordRPCSession(\(state))" }
	var customMirror: Mirror { return Mirror(self, children: ["state": state], displayStyle: .class) }

}
