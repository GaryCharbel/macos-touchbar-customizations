//
//  SpotifyArtworkFetcherTests.swift
//  AppTests
//
//  Every request goes to `StubURLProtocol` through the fetcher's own session
//  configuration: nothing reaches the real network. Preferences live in memory.
//

import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import TouchbarCustomizations

final class SpotifyArtworkFetcherTests: XCTestCase {

	private var store: InMemoryPreferences!
	private var fetchers: [SpotifyArtworkFetcher] = []

	override func setUp() {
		super.setUp()
		store = makeIsolatedDefaults(for: self)
		Preferences[.spotifyCoversEnabled] = true
		StubURLProtocol.reset()
	}

	override func tearDown() {
		fetchers.forEach { $0.invalidate() }
		fetchers = []
		StubURLProtocol.reset()
		super.tearDown()
	}

	private func makeFetcher() -> SpotifyArtworkFetcher {
		let fetcher = SpotifyArtworkFetcher(configuration: StubURLProtocol.configuration(),
											isEnabled: { Preferences[.spotifyCoversEnabled] })
		fetchers.append(fetcher)
		return fetcher
	}

	private func track(_ id: String = "spotify:track:a", artwork: String?) -> NowPlayingTrack {
		return NowPlayingTrack(id: id, title: "Title", artist: "Artist", album: "Album",
							   artworkURL: artwork, duration: 200, position: 10)
	}

	/// A small grey PNG, made here (not read from disk).
	static func pngData(side: Int = 8, grey: CGFloat = 0.5) -> Data {
		return pngData(width: side, height: side, grey: grey)
	}

	static func pngData(width: Int, height: Int, grey: CGFloat = 0.5) -> Data {
		let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
								space: CGColorSpace(name: CGColorSpace.sRGB)!,
								bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
		context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
		context.fill(CGRect(x: 0, y: 0, width: width, height: height))
		let data = NSMutableData()
		let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
		CGImageDestinationAddImage(destination, context.makeImage()!, nil)
		CGImageDestinationFinalize(destination)
		return data as Data
	}

	/// Asks for `track`'s cover and waits for the answer.
	private func fetch(_ fetcher: SpotifyArtworkFetcher, _ track: NowPlayingTrack,
					   file: StaticString = #filePath, line: UInt = #line) -> CGImage? {
		let done = expectation(description: "completion")
		var result: CGImage?
		fetcher.artwork(for: track) { image in
			XCTAssertTrue(Thread.isMainThread, file: file, line: line)
			result = image
			done.fulfill()
		}
		wait(for: [done], timeout: 5)
		return result
	}

	private let coverURL = "https://i.scdn.co/image/ab67616d0000b273aaaa"

	// MARK: URL policy

	func testIsAllowed() {
		XCTAssertTrue(SpotifyArtworkFetcher.isAllowed(URL(string: coverURL)!))
		XCTAssertTrue(SpotifyArtworkFetcher.isAllowed(URL(string: "https://I.SCDN.CO/image/x")!))
		XCTAssertTrue(SpotifyArtworkFetcher.isAllowed(URL(string: "https://i.scdn.co:443/image/x")!))
		XCTAssertEqual(SpotifyArtworkFetcher.allowedHost, "i.scdn.co")
		XCTAssertEqual(SpotifyArtworkFetcher.maxBytes, 2_000_000)
	}

	func testDisallowedURLsMakeNoRequest() {
		let fetcher = makeFetcher()
		let bad = ["http://i.scdn.co/x", "https://evil.com/x", "https://i.scdn.co.evil.com/x",
				   "https://i.scdn.co:8443/x", "https://u:p@i.scdn.co/x", "https://u@i.scdn.co/x",
				   "ftp://i.scdn.co/x", "file:///etc/hosts", "not a url", ""]
		for (index, url) in bad.enumerated() {
			XCTAssertNil(fetch(fetcher, track("spotify:track:\(index)", artwork: url)), url)
			if let parsed = URL(string: url) {
				XCTAssertFalse(SpotifyArtworkFetcher.isAllowed(parsed), url)
			}
		}
		XCTAssertNil(fetch(fetcher, track("spotify:track:none", artwork: nil)))
		XCTAssertEqual(StubURLProtocol.requests.count, 0)
	}

	// MARK: Fetching

	func testAllowedURLFetchesOnce() {
		StubURLProtocol.stub(coverURL, .init(body: Self.pngData()))
		let fetcher = makeFetcher()
		let first = fetch(fetcher, track(artwork: coverURL))
		let second = fetch(fetcher, track(artwork: coverURL))
		XCTAssertEqual(StubURLProtocol.requests.count, 1)
		XCTAssertEqual(first?.width, 15)
		XCTAssertEqual(first?.height, 15)
		XCTAssertNotNil(second)
		XCTAssertNotNil(fetcher.cachedCover(for: track(artwork: coverURL)))
		let request = StubURLProtocol.requests[0]
		XCTAssertEqual(request.httpMethod, "GET")
		XCTAssertEqual(request.timeoutInterval, 10)
	}

	/// Two asks before the first answer share one request.
	func testConcurrentAsksShareOneRequest() {
		StubURLProtocol.stub(coverURL, .init(body: Self.pngData()))
		let fetcher = makeFetcher()
		let done = expectation(description: "both")
		done.expectedFulfillmentCount = 2
		var results: [CGImage?] = []
		for _ in 0..<2 {
			fetcher.artwork(for: track(artwork: coverURL)) { results.append($0); done.fulfill() }
		}
		wait(for: [done], timeout: 5)
		XCTAssertEqual(StubURLProtocol.requests.count, 1)
		XCTAssertEqual(results.compactMap { $0 }.count, 2)
	}

	func testDisabledMakesNoRequest() {
		StubURLProtocol.stub(coverURL, .init(body: Self.pngData()))
		Preferences[.spotifyCoversEnabled] = false
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, track(artwork: coverURL)))
		XCTAssertEqual(StubURLProtocol.requests.count, 0)
		XCTAssertFalse(fetcher.hasSession, "no session is even created while off")
	}

	func testRedirectIsRefused() {
		StubURLProtocol.stub(coverURL, .init(status: 302, headers: [:], redirect: URL(string: "https://evil.com/x")!))
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, track(artwork: coverURL)))
		XCTAssertEqual(StubURLProtocol.requests.map { $0.url?.absoluteString }, [coverURL])
	}

	/// The session delegate itself answers every redirect with `nil`.
	func testRedirectDelegateCompletesWithNil() throws {
		let delegate = SpotifyArtworkFetcher.SessionDelegate()
		let session = URLSession(configuration: StubURLProtocol.configuration())
		defer { session.invalidateAndCancel() }
		let task = session.dataTask(with: URL(string: coverURL)!)
		let response = try XCTUnwrap(HTTPURLResponse(url: URL(string: coverURL)!, statusCode: 302, httpVersion: nil,
													 headerFields: ["Location": "https://i.scdn.co/other"]))
		var answer: URLRequest? = URLRequest(url: URL(string: "https://placeholder.invalid")!)
		var called = false
		delegate.urlSession(session, task: task, willPerformHTTPRedirection: response,
							newRequest: URLRequest(url: URL(string: "https://i.scdn.co/other")!)) {
			answer = $0
			called = true
		}
		XCTAssertTrue(called)
		XCTAssertNil(answer)
	}

	func testNonImageResponseIsDropped() {
		StubURLProtocol.stub(coverURL, .init(headers: ["Content-Type": "text/html"], body: Self.pngData()))
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, track(artwork: coverURL)))
		// Claims to be an image but isn't one.
		let other = coverURL + "b"
		StubURLProtocol.stub(other, .init(body: Data("<html></html>".utf8)))
		XCTAssertNil(fetch(fetcher, track("spotify:track:b", artwork: other)))
		// Not a 200.
		let missing = coverURL + "c"
		StubURLProtocol.stub(missing, .init(status: 404, body: Self.pngData()))
		XCTAssertNil(fetch(fetcher, track("spotify:track:c", artwork: missing)))
		XCTAssertNil(fetcher.cachedCover(for: track(artwork: coverURL)))
	}

	func testOversizedResponseIsDropped() {
		// Announced too large.
		StubURLProtocol.stub(coverURL, .init(headers: ["Content-Type": "image/png", "Content-Length": "2000001"],
											 body: Self.pngData()))
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, track(artwork: coverURL)))
		// Not announced, but more data arrives than allowed.
		let big = coverURL + "big"
		var body = Self.pngData()
		body.append(Data(count: SpotifyArtworkFetcher.maxBytes))
		StubURLProtocol.stub(big, .init(headers: ["Content-Type": "image/png"], body: body))
		XCTAssertNil(fetch(fetcher, track("spotify:track:big", artwork: big)))
		XCTAssertEqual(StubURLProtocol.requests.count, 2)
	}

	/// Images larger than 4096 px on a side are refused before they are decoded.
	func testHugeImageIsRejectedBeforeDecoding() {
		XCTAssertEqual(SpotifyArtworkFetcher.maxPixelsPerSide, 4096)
		let wide = coverURL + "wide"
		StubURLProtocol.stub(wide, .init(body: Self.pngData(width: 4097, height: 1)))
		let tall = coverURL + "tall"
		StubURLProtocol.stub(tall, .init(body: Self.pngData(width: 1, height: 4097)))
		let edge = coverURL + "edge"
		StubURLProtocol.stub(edge, .init(body: Self.pngData(width: 4096, height: 2)))
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, track("spotify:track:wide", artwork: wide)))
		XCTAssertNil(fetch(fetcher, track("spotify:track:tall", artwork: tall)))
		XCTAssertNotNil(fetch(fetcher, track("spotify:track:edge", artwork: edge)), "4096 px is allowed")
		XCTAssertNil(SpotifyArtworkFetcher.decode(Self.pngData(width: 4097, height: 1)))
		XCTAssertNil(SpotifyArtworkFetcher.decode(Data("not an image".utf8)))
	}

	func testNoCookiesSent() {
		StubURLProtocol.stub(coverURL, .init(headers: ["Content-Type": "image/png", "Set-Cookie": "sid=1; Path=/"],
											 body: Self.pngData()))
		let second = coverURL + "2"
		StubURLProtocol.stub(second, .init(body: Self.pngData()))
		let fetcher = makeFetcher()
		XCTAssertNotNil(fetch(fetcher, track(artwork: coverURL)))
		XCTAssertNotNil(fetch(fetcher, track("spotify:track:2", artwork: second)))
		XCTAssertEqual(StubURLProtocol.requests.count, 2)
		for request in StubURLProtocol.requests {
			XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
			XCTAssertFalse(request.httpShouldHandleCookies)
		}
		let configuration = fetcher.sessionConfiguration
		XCTAssertNil(configuration.httpCookieStorage)
		XCTAssertFalse(configuration.httpShouldSetCookies)
		XCTAssertNil(configuration.urlCache, "no disk (or memory) URL cache")
		XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
	}

	func testClearCacheRefetches() {
		StubURLProtocol.stub(coverURL, .init(body: Self.pngData()))
		let fetcher = makeFetcher()
		XCTAssertNotNil(fetch(fetcher, track(artwork: coverURL)))
		fetcher.clearCache()
		XCTAssertNil(fetcher.cachedCover(for: track(artwork: coverURL)))
		XCTAssertNotNil(fetch(fetcher, track(artwork: coverURL)))
		XCTAssertEqual(StubURLProtocol.requests.count, 2)
	}

	/// A cover that arrives after the switch went off is dropped, not cached.
	func testAnswerAfterSwitchOffIsDropped() {
		StubURLProtocol.stub(coverURL, .init(hold: true))
		let fetcher = makeFetcher()
		var result: CGImage? = CoverPixelator.placeholder
		var answered = false
		fetcher.artwork(for: track(artwork: coverURL)) { result = $0; answered = true }
		let reached = expectation(for: NSPredicate { _, _ in StubURLProtocol.requests.count == 1 }, evaluatedWith: nil)
		wait(for: [reached], timeout: 5)
		Preferences[.spotifyCoversEnabled] = false
		fetcher.clearCache()
		XCTAssertTrue(answered, "clearing answers the waiting ask at once")
		XCTAssertNil(result)
		XCTAssertNil(fetcher.cachedCover(for: track(artwork: coverURL)))
	}

	func testCacheHoldsSixteen() {
		XCTAssertEqual(SpotifyArtworkFetcher.cacheCountLimit, 16)
		XCTAssertEqual(makeFetcher().cacheCountLimitInUse, 16)
	}

}
