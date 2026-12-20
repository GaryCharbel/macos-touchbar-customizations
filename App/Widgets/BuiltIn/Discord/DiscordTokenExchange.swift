//
//  DiscordTokenExchange.swift
//  Touchbar Customizations
//
//  The app's second network exception (approved by the maintainer on 2026-12-19): the
//  Discord voice-status sign-in. It sends an HTTPS POST to the one host and the one path
//  below, form-encoded, with PKCE and no client secret: once after the user presses Connect
//  and approves Discord's consent prompt, and when the stored token has expired, at most
//  once per expiry. Never on a timer, and never while Manage widgets… › Discord ›
//  "Show voice channel" is off. Redirects are refused, no cookies are sent or kept,
//  nothing is cached, and a reply must be HTTP 200 JSON of at most 64 KB.
//
//  scripts/check.sh allows network APIs in this file (and the Spotify cover fetcher)
//  only, allows no host but the one below, no path but the one below and no method but
//  POST. Keep other dotted or slash-led string literals out of this file. Tokens, codes
//  and verifiers are never printed or logged, and no description shows them.
//

import Foundation

/// The tokens Discord returns. Kept in the Keychain only (`DiscordTokenStore`).
struct DiscordTokens: Codable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
	let accessToken: String
	let refreshToken: String
	let expiresAt: Date

	var description: String { return "DiscordTokens(redacted, expiresAt: \(expiresAt))" }
	var debugDescription: String { return description }
	var customMirror: Mirror { return Mirror(self, children: ["expiresAt": expiresAt], displayStyle: .struct) }
}

/// What the app trades for tokens.
enum DiscordTokenGrant: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
	/// The code from Discord's consent prompt, and the PKCE verifier behind its challenge.
	case authorizationCode(code: String, verifier: String)
	case refreshToken(String)

	var description: String {
		switch self {
		case .authorizationCode:
			return "DiscordTokenGrant.authorizationCode(redacted)"
		case .refreshToken:
			return "DiscordTokenGrant.refreshToken(redacted)"
		}
	}
	var debugDescription: String { return description }
	var customMirror: Mirror { return Mirror(self, children: [], displayStyle: .enum) }
}

final class DiscordTokenExchange: DiscordTokenExchanging, CustomStringConvertible, CustomReflectable {

	static let allowedHost = "discord.com"
	static let tokenPath = "/api/oauth2/token"
	static let maxBytes = 65_536
	static let timeout: TimeInterval = 10

	/// The one URL this file may request, built from the constants above.
	static let endpoint: URL = {
		var components = URLComponents()
		components.scheme = "https"
		components.host = allowedHost
		components.path = tokenPath
		// The constants are fixed, valid parts, so this always builds.
		return components.url ?? URL(fileURLWithPath: tokenPath)
	}()

	/// The app's exchange. Under XCTest it is inert: it never creates a session or sends.
	static let shared = DiscordTokenExchange(isEnabled: { Preferences[.discordVoiceStatusEnabled] },
											 now: Date.init, isInert: AppDelegate.isRunningTests)

	/// HTTPS, the allowed host exactly (any case), port nil or 443, no user or password,
	/// the token path exactly, no query and no fragment.
	static func isAllowed(_ url: URL) -> Bool {
		guard url.scheme?.lowercased() == "https",
			  url.host?.lowercased() == allowedHost,
			  url.user == nil, url.password == nil,
			  url.port == nil || url.port == 443,
			  URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath == tokenPath,
			  url.query == nil, url.fragment == nil else {
			return false
		}
		return true
	}

	let isInert: Bool
	let sessionConfiguration: URLSessionConfiguration
	var hasSession: Bool { session != nil }

	private let isEnabled: () -> Bool
	private let now: () -> Date
	private let delegate = SessionDelegate()
	private var session: URLSession?
	/// Requests on their way, by task identifier. Main thread only.
	private var tasks: [Int: URLSessionDataTask] = [:]

	convenience init(configuration: URLSessionConfiguration = .ephemeral, isEnabled: @escaping () -> Bool,
					 now: @escaping () -> Date = Date.init) {
		self.init(configuration: configuration, isEnabled: isEnabled, now: now, isInert: false)
	}

	private convenience init(isEnabled: @escaping () -> Bool, now: @escaping () -> Date, isInert: Bool) {
		self.init(configuration: .ephemeral, isEnabled: isEnabled, now: now, isInert: isInert)
	}

	private init(configuration: URLSessionConfiguration, isEnabled: @escaping () -> Bool,
				 now: @escaping () -> Date, isInert: Bool) {
		self.isEnabled = isEnabled
		self.now = now
		self.isInert = isInert
		self.sessionConfiguration = DiscordTokenExchange.harden(configuration)
	}

	deinit {
		session?.invalidateAndCancel()
	}

	/// No cookies, no URL cache, no stored credentials, a 10 s timeout.
	private static func harden(_ configuration: URLSessionConfiguration) -> URLSessionConfiguration {
		configuration.httpShouldSetCookies = false
		configuration.httpCookieAcceptPolicy = .never
		configuration.httpCookieStorage = nil
		configuration.urlCache = nil
		configuration.urlCredentialStorage = nil
		configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
		configuration.timeoutIntervalForRequest = timeout
		configuration.timeoutIntervalForResource = timeout
		return configuration
	}

	/// Ends the session (tests call this; the shared exchange lives as long as the app).
	func invalidate() {
		session?.invalidateAndCancel()
		session = nil
		tasks.removeAll()
	}

	/// Ends every request on its way (the switch went off); their completions get nil.
	func cancel() {
		let running = tasks.values
		tasks.removeAll()
		running.forEach { $0.cancel() }
	}

	// MARK: Exchange

	/// Trades `grant` for tokens. Calls `completion` on main with the tokens, or nil when
	/// the switch is off (now or when the answer arrives) or the request failed.
	func exchange(_ grant: DiscordTokenGrant, clientID: String, redirectURI: String,
				  completion: @escaping (DiscordTokens?) -> Void) {
		let body = DiscordTokenExchange.formBody(for: grant, clientID: clientID, redirectURI: redirectURI)
		post(body, to: DiscordTokenExchange.endpoint) { [weak self] data in
			guard let self, self.isEnabled(), let data else {
				return completion(nil)
			}
			completion(DiscordTokenExchange.parseTokens(data, now: self.now()))
		}
	}

	/// Sends `body` to `url` if `url` is the token endpoint and the switch is on; calls
	/// `completion` on main with the accepted reply, or nil.
	func post(_ body: Data, to url: URL, completion: @escaping (Data?) -> Void) {
		guard !isInert, isEnabled(), DiscordTokenExchange.isAllowed(url) else {
			DispatchQueue.main.async { completion(nil) }
			return
		}
		var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
								 timeoutInterval: DiscordTokenExchange.timeout)
		request.httpMethod = "POST"
		request.httpShouldHandleCookies = false
		request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
		request.setValue("application/json", forHTTPHeaderField: "Accept")
		request.httpBody = body
		let session = self.session ?? makeSession()
		let task = session.dataTask(with: request)
		let identifier = task.taskIdentifier
		delegate.register(task) { [weak self] data in
			DispatchQueue.main.async {
				self?.tasks[identifier] = nil
				completion(data)
			}
		}
		tasks[identifier] = task
		task.resume()
	}

	private func makeSession() -> URLSession {
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		let session = URLSession(configuration: sessionConfiguration, delegate: delegate, delegateQueue: queue)
		self.session = session
		return session
	}

	// MARK: Form and reply

	/// `application/x-www-form-urlencoded`. No client secret, ever. `redirect_uri` goes
	/// with a code grant only, and only when the user set one.
	static func formBody(for grant: DiscordTokenGrant, clientID: String, redirectURI: String) -> Data {
		var fields: [(String, String)] = []
		switch grant {
		case let .authorizationCode(code, verifier):
			fields = [("grant_type", "authorization_code"), ("client_id", clientID), ("code", code),
					  ("code_verifier", verifier)]
			if !redirectURI.isEmpty {
				fields.append(("redirect_uri", redirectURI))
			}
		case let .refreshToken(token):
			fields = [("grant_type", "refresh_token"), ("client_id", clientID), ("refresh_token", token)]
		}
		let text = fields.map { escape($0.0) + "=" + escape($0.1) }.joined(separator: "&")
		return Data(text.utf8)
	}

	/// Percent-encodes everything but the unreserved characters.
	private static func escape(_ value: String) -> String {
		var allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
		allowed.insert(charactersIn: "-_~")
		allowed.insert(".")
		return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
	}

	/// The tokens in a reply: a non-empty access token and refresh token, and a positive
	/// lifetime. Anything else is nil.
	static func parseTokens(_ data: Data, now: Date) -> DiscordTokens? {
		guard data.count <= maxBytes,
			  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
			  let access = object["access_token"] as? String, !access.isEmpty,
			  let refresh = object["refresh_token"] as? String, !refresh.isEmpty,
			  let lifetime = (object["expires_in"] as? NSNumber)?.doubleValue, lifetime > 0 else {
			return nil
		}
		return DiscordTokens(accessToken: access, refreshToken: refresh, expiresAt: now.addingTimeInterval(lifetime))
	}

	var description: String { return "DiscordTokenExchange(inert: \(isInert))" }
	var customMirror: Mirror { return Mirror(self, children: ["isInert": isInert], displayStyle: .class) }

	// MARK: Session delegate

	/// Refuses redirects and enforces the reply rules. Runs on the session's queue.
	final class SessionDelegate: NSObject, URLSessionDataDelegate {

		private struct Download {
			var data = Data()
			var accepted = false
			let done: (Data?) -> Void
		}

		private let lock = NSLock()
		private var downloads: [Int: Download] = [:]

		func register(_ task: URLSessionTask, done: @escaping (Data?) -> Void) {
			lock.lock(); defer { lock.unlock() }
			downloads[task.taskIdentifier] = Download(done: done)
		}

		func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
						newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
			completionHandler(nil)
		}

		/// HTTP 200, JSON, and no more than `maxBytes` announced.
		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
						completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
			let ok = SessionDelegate.acceptable(response)
			lock.lock()
			downloads[dataTask.taskIdentifier]?.accepted = ok
			lock.unlock()
			completionHandler(ok ? .allow : .cancel)
		}

		static func acceptable(_ response: URLResponse) -> Bool {
			guard let http = response as? HTTPURLResponse, http.statusCode == 200,
				  http.mimeType?.lowercased() == "application/json" else {
				return false
			}
			return http.expectedContentLength <= Int64(DiscordTokenExchange.maxBytes)
		}

		/// Stops as soon as more than `maxBytes` arrived.
		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
			lock.lock()
			var tooBig = false
			if var download = downloads[dataTask.taskIdentifier] {
				download.data.append(data)
				tooBig = download.data.count > DiscordTokenExchange.maxBytes
				if tooBig {
					download.accepted = false
					download.data = Data()
				}
				downloads[dataTask.taskIdentifier] = download
			}
			lock.unlock()
			if tooBig {
				dataTask.cancel()
			}
		}

		func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
			lock.lock()
			let download = downloads.removeValue(forKey: task.taskIdentifier)
			lock.unlock()
			guard let download else {
				return
			}
			let ok = error == nil && download.accepted && !download.data.isEmpty
				&& download.data.count <= DiscordTokenExchange.maxBytes
				&& task.response.map(SessionDelegate.acceptable) == true
			download.done(ok ? download.data : nil)
		}
	}

}
