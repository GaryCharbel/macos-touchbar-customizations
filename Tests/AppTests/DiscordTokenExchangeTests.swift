//
//  DiscordTokenExchangeTests.swift
//  AppTests
//
//  The app's second network exception. Every request goes to
//  `StubURLProtocol` through the exchange's own session configuration: nothing reaches
//  the real network. The tokens here are made-up strings.
//

import XCTest
@testable import TouchbarCustomizations

final class DiscordTokenExchangeTests: XCTestCase {

	private let tokenURL = "https://discord.com/api/oauth2/token"
	private var enabled = true
	private var exchanges: [DiscordTokenExchange] = []
	private let now = Date(timeIntervalSince1970: 1_000_000)

	override func setUp() {
		super.setUp()
		enabled = true
		StubURLProtocol.reset()
	}

	override func tearDown() {
		exchanges.forEach { $0.invalidate() }
		exchanges = []
		StubURLProtocol.reset()
		super.tearDown()
	}

	private func makeExchange(configuration: URLSessionConfiguration = StubURLProtocol.configuration()) -> DiscordTokenExchange {
		let exchange = DiscordTokenExchange(configuration: configuration, isEnabled: { [unowned self] in self.enabled },
											now: { [now] in now })
		exchanges.append(exchange)
		return exchange
	}

	private static func json(_ object: [String: Any]) -> Data {
		return try! JSONSerialization.data(withJSONObject: object)
	}

	private static let goodReply = json([
		"access_token": "ACCESS-abc", "refresh_token": "REFRESH-def", "expires_in": 604800,
		"token_type": "Bearer", "scope": "rpc rpc.voice.read"
	])

	private func stubReply(_ body: Data = goodReply, status: Int = 200,
						   contentType: String = "application/json") {
		StubURLProtocol.stub(tokenURL, .init(status: status, headers: ["Content-Type": contentType], body: body))
	}

	private func run(_ exchange: DiscordTokenExchange, _ grant: DiscordTokenGrant,
					 clientID: String = "1234567890123456789", redirectURI: String = "",
					 file: StaticString = #filePath, line: UInt = #line) -> DiscordTokens? {
		let done = expectation(description: "completion")
		var result: DiscordTokens?
		exchange.exchange(grant, clientID: clientID, redirectURI: redirectURI) { tokens in
			XCTAssertTrue(Thread.isMainThread, file: file, line: line)
			result = tokens
			done.fulfill()
		}
		wait(for: [done], timeout: 5)
		return result
	}

	private static func form(_ data: Data) -> [String: String] {
		var components = URLComponents()
		components.percentEncodedQuery = String(decoding: data, as: UTF8.self)
		var form: [String: String] = [:]
		for item in components.queryItems ?? [] {
			form[item.name] = item.value ?? ""
		}
		return form
	}

	// MARK: Endpoint

	func testOnlyTokenEndpointIsAllowed() {
		XCTAssertEqual(DiscordTokenExchange.allowedHost, "discord.com")
		XCTAssertEqual(DiscordTokenExchange.tokenPath, "/api/oauth2/token")
		XCTAssertEqual(DiscordTokenExchange.endpoint.absoluteString, tokenURL)
		XCTAssertTrue(DiscordTokenExchange.isAllowed(DiscordTokenExchange.endpoint))
		XCTAssertTrue(DiscordTokenExchange.isAllowed(URL(string: "https://discord.com:443/api/oauth2/token")!))
		let bad = ["http://discord.com/api/oauth2/token", "https://discord.gg/api/oauth2/token",
				   "https://api.discord.gg/api/oauth2/token", "https://cdn.discordapp.com/api/oauth2/token",
				   "https://discord.com.evil.com/api/oauth2/token", "https://evil.com/api/oauth2/token",
				   "https://discord.com:8443/api/oauth2/token", "https://u:p@discord.com/api/oauth2/token",
				   "https://u@discord.com/api/oauth2/token", "https://discord.com/api/oauth2/authorize",
				   "https://discord.com/api/oauth2/token/x", "https://discord.com/api/oauth2/token/",
				   "https://discord.com/api/oauth2/../oauth2/token", "https://discord.com/api/oauth2/token?x=1",
				   "https://discord.com/api/oauth2/token#x", "https://discord.com/", "ftp://discord.com/api/oauth2/token",
				   "file:///api/oauth2/token"]
		let exchange = makeExchange()
		for text in bad {
			let url = URL(string: text)!
			XCTAssertFalse(DiscordTokenExchange.isAllowed(url), text)
			let done = expectation(description: text)
			exchange.post(Data("a=b".utf8), to: url) { data in
				XCTAssertNil(data, text)
				done.fulfill()
			}
			wait(for: [done], timeout: 5)
		}
		XCTAssertEqual(StubURLProtocol.requests.count, 0)
	}

	// MARK: Requests

	func testPostsFormWithVerifierAndNoSecret() throws {
		stubReply()
		let exchange = makeExchange()
		let tokens = try XCTUnwrap(run(exchange, .authorizationCode(code: "CODE-1", verifier: "VERIFIER-2"),
									   redirectURI: "x-redirect:local"))
		XCTAssertEqual(tokens.accessToken, "ACCESS-abc")
		XCTAssertEqual(tokens.refreshToken, "REFRESH-def")
		XCTAssertEqual(tokens.expiresAt, now.addingTimeInterval(604800))
		XCTAssertEqual(StubURLProtocol.requests.count, 1)
		let request = StubURLProtocol.requests[0]
		XCTAssertEqual(request.url?.absoluteString, tokenURL)
		XCTAssertEqual(request.httpMethod, "POST")
		XCTAssertEqual(request.timeoutInterval, 10)
		XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
		XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
		let form = Self.form(StubURLProtocol.bodies[0])
		XCTAssertEqual(form, ["grant_type": "authorization_code", "client_id": "1234567890123456789",
							  "code": "CODE-1", "code_verifier": "VERIFIER-2", "redirect_uri": "x-redirect:local"])
		XCTAssertNil(form["client_secret"])
	}

	func testRefreshPostsRefreshTokenOnly() throws {
		stubReply()
		let exchange = makeExchange()
		XCTAssertNotNil(run(exchange, .refreshToken("REFRESH-old"), redirectURI: "x-redirect:local"))
		let form = Self.form(try XCTUnwrap(StubURLProtocol.bodies.first))
		XCTAssertEqual(form, ["grant_type": "refresh_token", "client_id": "1234567890123456789",
							  "refresh_token": "REFRESH-old"])
	}

	/// Reserved characters in a value are percent-encoded, so they cannot add fields.
	func testFormValuesAreEscaped() {
		let body = DiscordTokenExchange.formBody(for: .authorizationCode(code: "a&b=c+d", verifier: "v"),
												 clientID: "1", redirectURI: "")
		XCTAssertEqual(Self.form(body)["code"], "a&b=c+d")
		XCTAssertNil(Self.form(body)["b"])
		XCTAssertNil(Self.form(body)["redirect_uri"])
	}

	func testRedirectIsRefused() {
		StubURLProtocol.stub(tokenURL, .init(status: 302, headers: ["Content-Type": "application/json"],
											 redirect: URL(string: "https://evil.com/steal")!))
		let exchange = makeExchange()
		XCTAssertNil(run(exchange, .refreshToken("REFRESH-old")))
		XCTAssertEqual(StubURLProtocol.requests.map { $0.url?.host }, ["discord.com"])
	}

	func testOversizedOrNonJSONIsDropped() {
		let exchange = makeExchange()
		var big = Self.goodReply
		big.append(Data(repeating: 0x20, count: 65_536))
		let cases: [(Data, Int, String)] = [
			(big, 200, "application/json"),
			(Self.goodReply, 200, "text/html"),
			(Data("<html>".utf8), 200, "application/json"),
			(Self.goodReply, 400, "application/json"),
			(Self.goodReply, 201, "application/json"),
			(Self.json(["refresh_token": "R", "expires_in": 10]), 200, "application/json"),
			(Self.json(["access_token": "A", "expires_in": 10]), 200, "application/json"),
			(Self.json(["access_token": "A", "refresh_token": "R"]), 200, "application/json"),
			(Self.json(["access_token": "", "refresh_token": "R", "expires_in": 10]), 200, "application/json"),
			(Data(), 200, "application/json")
		]
		for (index, (body, status, type)) in cases.enumerated() {
			StubURLProtocol.reset()
			stubReply(body, status: status, contentType: type)
			XCTAssertNil(run(exchange, .refreshToken("REFRESH-old")), "case \(index)")
		}
		XCTAssertEqual(DiscordTokenExchange.maxBytes, 65_536)
	}

	func testDisabledMakesNoRequest() {
		stubReply()
		enabled = false
		let exchange = makeExchange()
		XCTAssertNil(run(exchange, .authorizationCode(code: "CODE-1", verifier: "VERIFIER-2")))
		XCTAssertNil(run(exchange, .refreshToken("REFRESH-old")))
		XCTAssertEqual(StubURLProtocol.requests.count, 0)
	}

	/// The switch going off while the request runs drops the answer.
	func testSwitchOffDuringRequestDropsTokens() {
		stubReply()
		let exchange = makeExchange()
		let done = expectation(description: "completion")
		exchange.exchange(.refreshToken("R"), clientID: "1", redirectURI: "") { tokens in
			XCTAssertNil(tokens)
			done.fulfill()
		}
		enabled = false
		wait(for: [done], timeout: 5)
	}

	/// `cancel()` ends a request on its way; its completion gets nil.
	func testCancelEndsRequestInFlight() {
		StubURLProtocol.stub(tokenURL, .init(headers: ["Content-Type": "application/json"], hold: true))
		let exchange = makeExchange()
		let done = expectation(description: "completion")
		exchange.exchange(.refreshToken("R"), clientID: "1", redirectURI: "") { tokens in
			XCTAssertNil(tokens)
			done.fulfill()
		}
		let started = expectation(description: "request reached the stub")
		DispatchQueue.global().async {
			while StubURLProtocol.requests.isEmpty { usleep(1000) }
			started.fulfill()
		}
		wait(for: [started], timeout: 5)
		exchange.cancel()
		wait(for: [done], timeout: 5)
	}

	func testNoCookiesSent() throws {
		let configuration = StubURLProtocol.configuration()
		configuration.httpShouldSetCookies = true
		configuration.httpCookieAcceptPolicy = .always
		stubReply()
		let exchange = makeExchange(configuration: configuration)
		XCTAssertFalse(exchange.sessionConfiguration.httpShouldSetCookies)
		XCTAssertNil(exchange.sessionConfiguration.httpCookieStorage)
		XCTAssertEqual(exchange.sessionConfiguration.httpCookieAcceptPolicy, .never)
		XCTAssertNil(exchange.sessionConfiguration.urlCache)
		XCTAssertNil(exchange.sessionConfiguration.urlCredentialStorage)
		XCTAssertEqual(exchange.sessionConfiguration.timeoutIntervalForRequest, 10)
		XCTAssertNotNil(run(exchange, .refreshToken("REFRESH-old")))
		let request = try XCTUnwrap(StubURLProtocol.requests.first)
		XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
		XCTAssertFalse(request.httpShouldHandleCookies)
	}

	func testInertExchangeMakesNoRequest() {
		stubReply()
		let exchange = DiscordTokenExchange.shared
		let done = expectation(description: "completion")
		exchange.exchange(.refreshToken("R"), clientID: "1", redirectURI: "") { tokens in
			XCTAssertNil(tokens)
			done.fulfill()
		}
		wait(for: [done], timeout: 5)
		XCTAssertTrue(exchange.isInert)
		XCTAssertFalse(exchange.hasSession)
	}

	// MARK: Secrets

	func testTokenNeverAppearsInDescription() {
		let tokens = DiscordTokens(accessToken: "ACCESS-abc", refreshToken: "REFRESH-def", expiresAt: now)
		let grants: [DiscordTokenGrant] = [.authorizationCode(code: "CODE-1", verifier: "VERIFIER-2"),
										   .refreshToken("REFRESH-def")]
		var texts = [String(describing: tokens), String(reflecting: tokens), tokens.debugDescription, dumped(tokens),
					 dumped([tokens]), String(describing: Optional(tokens))]
		for grant in grants {
			texts += [String(describing: grant), String(reflecting: grant), grant.debugDescription, dumped(grant)]
		}
		let exchange = makeExchange()
		texts += [String(describing: exchange), dumped(exchange)]
		for text in texts {
			for secret in ["ACCESS-abc", "REFRESH-def", "CODE-1", "VERIFIER-2"] {
				XCTAssertFalse(text.contains(secret), text)
			}
		}
	}

}
