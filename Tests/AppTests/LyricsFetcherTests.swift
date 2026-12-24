//
//  LyricsFetcherTests.swift
//  AppTests
//
//  Every request goes to `StubURLProtocol` through the fetcher's own session
//  configuration: nothing reaches the real network. Lyrics here are made up.
//

import XCTest
@testable import TouchbarCustomizations

final class LyricsFetcherTests: XCTestCase {

	private var fetchers: [LyricsFetcher] = []
	private var enabled = true

	override func setUp() {
		super.setUp()
		enabled = true
		StubURLProtocol.reset()
	}

	override func tearDown() {
		fetchers.forEach { $0.invalidate() }
		fetchers = []
		StubURLProtocol.reset()
		super.tearDown()
	}

	private func makeFetcher() -> LyricsFetcher {
		let fetcher = LyricsFetcher(configuration: StubURLProtocol.configuration(),
									enabled: { [unowned self] in self.enabled },
									userAgent: "TouchbarCustomizations/9.9")
		fetchers.append(fetcher)
		return fetcher
	}

	private func track(_ id: String = "spotify:track:a", title: String = "Title", album: String = "Album") -> NowPlayingTrack {
		return NowPlayingTrack(id: id, title: title, artist: "Artist", album: album,
							   artworkURL: nil, duration: 215.4, position: 10)
	}

	private func urlString(_ track: NowPlayingTrack, album: Bool = true) -> String {
		return LyricsFetcher.request(for: track, includeAlbum: album)!.url!.absoluteString
	}

	private func json(_ text: String, status: Int = 200) -> StubURLProtocol.Stub {
		return StubURLProtocol.Stub(status: status, headers: ["Content-Type": "application/json"], body: Data(text.utf8))
	}

	/// Runs one lookup and returns what the completion got; asserts it came on main.
	private func fetch(_ fetcher: LyricsFetcher, _ track: NowPlayingTrack, timeout: TimeInterval = 8) -> Lyrics? {
		let done = expectation(description: "lyrics")
		var result: Lyrics?
		fetcher.lyrics(for: track) { lyrics in
			XCTAssertTrue(Thread.isMainThread)
			result = lyrics
			done.fulfill()
		}
		wait(for: [done], timeout: timeout)
		return result
	}

	func testRequestShape() throws {
		let request = try XCTUnwrap(LyricsFetcher.request(for: track(), includeAlbum: true))
		let url = try XCTUnwrap(request.url)
		XCTAssertEqual(url.host, "lrclib.net")
		XCTAssertEqual(url.scheme, "https")
		XCTAssertEqual(url.path, "/api/get")
		let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
		XCTAssertEqual(items.map(\.name), ["track_name", "artist_name", "album_name", "duration"])
		XCTAssertEqual(items.last?.value, "215")
		XCTAssertEqual(items.map { $0.value ?? "" }.prefix(3), ["Title", "Artist", "Album"])
		XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), LyricsFetcher.defaultUserAgent)
		XCTAssertEqual(request.httpMethod, "GET")
		let bare = try XCTUnwrap(LyricsFetcher.request(for: track(), includeAlbum: false))
		XCTAssertEqual(URLComponents(url: bare.url!, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name),
					   ["track_name", "artist_name", "duration"])
		XCTAssertNil(LyricsFetcher.request(for: track(title: ""), includeAlbum: true))
	}

	func testDefaultUserAgentCarriesAppNameAndVersion() {
		let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
		XCTAssertEqual(LyricsFetcher.defaultUserAgent,
					   "Touchbar Customizations/\(version) (github.com/GaryCharbel/macos-touchbar-customizations)")
	}

	func testArabicIsPercentEncodedUTF8() throws {
		let title = "أغنية"
		let url = try XCTUnwrap(LyricsFetcher.request(for: track(title: title), includeAlbum: true)?.url)
		XCTAssertTrue(url.absoluteString.contains("%D8%A3"))
		let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
		XCTAssertEqual(items?.first?.value, title)
	}

	func testReservedCharactersCannotSplitTheQuery() throws {
		let url = try XCTUnwrap(LyricsFetcher.request(for: track(title: "a&b=c+d"), includeAlbum: true)?.url)
		let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
		XCTAssertEqual(items?.count, 4)
		XCTAssertEqual(items?.first?.value, "a&b=c+d")
	}

	func testSyncedLyricsParsed() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json(#"{"syncedLyrics":"[00:01.00] hi","instrumental":false}"#))
		let lyrics = fetch(makeFetcher(), t)
		XCTAssertEqual(lyrics?.lines.count, 1)
		XCTAssertEqual(lyrics?.lines.first?.text, "hi")
	}

	func testPlainOnlyIsNone() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json(#"{"plainLyrics":"just words","syncedLyrics":null}"#))
		XCTAssertNil(fetch(makeFetcher(), t))
	}

	func testInstrumentalIsNone() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json(#"{"syncedLyrics":"[00:01.00] hi","instrumental":true}"#))
		XCTAssertNil(fetch(makeFetcher(), t))
	}

	func testJunkIsNone() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json("<html>not json</html>"))
		XCTAssertNil(fetch(makeFetcher(), t))
	}

	func test429SkipsTheTrackUntilCacheIsCleared() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json("{}", status: 429))
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, t))
		XCTAssertEqual(StubURLProtocol.requests.count, 1)
		let cached = fetcher.cachedLyrics(for: t)
		XCTAssertNotNil(cached)
		XCTAssertNil(cached!)
		XCTAssertNil(fetch(fetcher, t))
		XCTAssertEqual(StubURLProtocol.requests.count, 1, "a skipped track makes no new request")
		fetcher.clearCache()
		XCTAssertNil(fetcher.cachedLyrics(for: t))
	}

	func testTimeoutIsNotRemembered() {
		let t = track()
		var stub = json("{}")
		stub.hold = true
		StubURLProtocol.stub(urlString(t), stub)
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, t, timeout: 12))
		XCTAssertNil(fetcher.cachedLyrics(for: t))
	}

	func test404FallsBackWithoutAlbumOnce() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json("{}", status: 404))
		StubURLProtocol.stub(urlString(t, album: false), json(#"{"syncedLyrics":"[00:02.00] yo"}"#))
		let lyrics = fetch(makeFetcher(), t)
		XCTAssertEqual(lyrics?.lines.first?.text, "yo")
		let urls = StubURLProtocol.requests.compactMap { $0.url }
		XCTAssertEqual(urls.count, 2)
		XCTAssertTrue(urls[0].absoluteString.contains("album_name"))
		XCTAssertFalse(urls[1].absoluteString.contains("album_name"))
	}

	func test404TwiceIsNoneAndRemembered() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json("{}", status: 404))
		StubURLProtocol.stub(urlString(t, album: false), json("{}", status: 404))
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, t))
		XCTAssertEqual(StubURLProtocol.requests.count, 2)
		let cached = fetcher.cachedLyrics(for: t)
		XCTAssertNotNil(cached)
		XCTAssertNil(cached!)
	}

	func testRedirectRefused() {
		let t = track()
		var stub = json("{}", status: 302)
		stub.redirect = URL(string: "https://example.invalid/elsewhere")
		StubURLProtocol.stub(urlString(t), stub)
		let fetcher = makeFetcher()
		XCTAssertNil(fetch(fetcher, t))
		XCTAssertEqual(StubURLProtocol.requests.count, 1)
		XCTAssertNotNil(fetcher.cachedLyrics(for: t), "a refused redirect is remembered as none")
		XCTAssertTrue(StubURLProtocol.requests.allSatisfy { $0.url?.host == "lrclib.net" })
	}

	func testDisabledMakesNoRequest() {
		enabled = false
		let t = track()
		XCTAssertNil(fetch(makeFetcher(), t))
		XCTAssertEqual(StubURLProtocol.requests.count, 0)
	}

	func testCachedPerTrackIdentity() {
		let t = track()
		StubURLProtocol.stub(urlString(t), json(#"{"syncedLyrics":"[00:01.00] hi"}"#))
		let fetcher = makeFetcher()
		XCTAssertNil(fetcher.cachedLyrics(for: t))
		XCTAssertNotNil(fetch(fetcher, t))
		XCTAssertNotNil(fetch(fetcher, t))
		XCTAssertEqual(StubURLProtocol.requests.count, 1)
		XCTAssertEqual(fetcher.cachedLyrics(for: t)??.lines.count, 1)
	}

	func testClearCacheDuringFlightDiscardsTheResult() {
		let t = track()
		var stub = json(#"{"syncedLyrics":"[00:01.00] hi"}"#)
		stub.hold = true
		StubURLProtocol.stub(urlString(t), stub)
		let fetcher = makeFetcher()
		let done = expectation(description: "lyrics")
		var got: Lyrics? = Lyrics(lines: [])
		fetcher.lyrics(for: t) { got = $0; done.fulfill() }
		fetcher.clearCache()
		wait(for: [done], timeout: 2)
		XCTAssertNil(got)
		XCTAssertNil(fetcher.cachedLyrics(for: t))
	}

	func testCompletionCarriesTheTrackAskedAbout() {
		let a = track("spotify:track:a", title: "A")
		let b = track("spotify:track:b", title: "B")
		StubURLProtocol.stub(urlString(a), json(#"{"syncedLyrics":"[00:01.00] from a"}"#))
		StubURLProtocol.stub(urlString(b), json(#"{"syncedLyrics":"[00:01.00] from b"}"#))
		let fetcher = makeFetcher()
		XCTAssertEqual(fetch(fetcher, a)?.lines.first?.text, "from a")
		XCTAssertEqual(fetch(fetcher, b)?.lines.first?.text, "from b")
	}

	func testOversizedBodyIsNone() {
		let t = track()
		let filler = String(repeating: "x", count: LyricsFetcher.maxBytes + 10)
		StubURLProtocol.stub(urlString(t), json(#"{"syncedLyrics":"[00:01.00] hi","pad":""# + filler + #""}"#))
		XCTAssertNil(fetch(makeFetcher(), t))
	}
}
