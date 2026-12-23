//
//  LyricsFetcher.swift
//  Touchbar Customizations
//
//  The app's third network exception: looks up the current track's synced lyrics, over
//  HTTPS, from lrclib.net only, and only while the "Show lyrics (looks them up online)"
//  switch is on. Requests go out on a track change, and once for the playing track each
//  time the switch is turned on; never when the view opens. At most two per track change:
//  the second only after a 404, and without the album. Each carries the title, artist,
//  album and duration. Redirects are
//  refused, no cookies are sent or kept, nothing is cached on disk, and a response of
//  more than 512 KB is dropped. Lyrics are kept in memory only.
//
//  scripts/check.sh allows network APIs in this file, SpotifyArtworkFetcher.swift and
//  DiscordTokenExchange.swift only, and allows no host but the one below here. Keep other
//  dotted string literals out of this file.
//

import Foundation

protocol LyricsFetching: AnyObject {
	/// Ask once per track change, never on a timer. Answers (lyrics, none, 404, 429, a refused
	/// redirect) are remembered per track until `clearCache()`; timeouts and transport errors
	/// are not, so only a new request for that track tries again.
	/// Calls `completion` on main with the lyrics, or nil when there are none or the lookup failed.
	func lyrics(for track: NowPlayingTrack, completion: @escaping (Lyrics?) -> Void)
	/// The outer nil means "not looked up yet"; `.some(nil)` means "looked up, none".
	func cachedLyrics(for track: NowPlayingTrack) -> Lyrics??
	func clearCache()
}

final class LyricsFetcher: LyricsFetching {

	static let allowedHost = "lrclib.net"
	static let path = "/api/get"
	static let timeout: TimeInterval = 5
	static let maxBytes = 512 * 1024
	static let cacheLimit = 32

	/// The app's fetcher. Under XCTest it never fetches.
	static let shared = LyricsFetcher(
		configuration: .ephemeral,
		enabled: { !AppDelegate.isRunningTests && Preferences[.nowPlayingLyricsEnabled] },
		userAgent: defaultUserAgent)

	static var defaultUserAgent: String {
		let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
		return "Touchbar Customizations/\(version) (github.com/GaryCharbel/macos-touchbar-customizations)"
	}

	/// HTTPS, the allowed host exactly (any case), port nil or 443, no user or password.
	static func isAllowed(_ url: URL) -> Bool {
		guard url.scheme?.lowercased() == "https",
			  url.host?.lowercased() == allowedHost,
			  url.user == nil, url.password == nil else {
			return false
		}
		return url.port == nil || url.port == 443
	}

	/// The lookup for `track`, or nil when its title or artist is empty.
	static func request(for track: NowPlayingTrack, includeAlbum: Bool,
						userAgent: String = LyricsFetcher.defaultUserAgent) -> URLRequest? {
		guard !track.title.isEmpty, !track.artist.isEmpty else {
			return nil
		}
		var items = [("track_name", track.title), ("artist_name", track.artist)]
		if includeAlbum {
			items.append(("album_name", track.album))
		}
		items.append(("duration", String(Int(max(0, track.duration).rounded()))))
		var components = URLComponents()
		components.scheme = "https"
		components.host = allowedHost
		components.path = path
		components.percentEncodedQuery = items
			.map { "\($0.0)=\(encode($0.1))" }
			.joined(separator: "&")
		guard let url = components.url, isAllowed(url) else {
			return nil
		}
		var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
		request.httpMethod = "GET"
		request.httpShouldHandleCookies = false
		request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
		return request
	}

	/// Everything but unreserved characters, so `&`, `+` and `=` in a title cannot leak into the query.
	private static func encode(_ text: String) -> String {
		var allowed = CharacterSet.alphanumerics
		allowed.insert(charactersIn: "-._~")
		return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
	}

	private struct Response: Decodable {
		let syncedLyrics: String?
		let instrumental: Bool?
	}

	private enum Outcome {
		case lyrics(Lyrics)
		/// An answer worth remembering: nothing synced exists for this track.
		case none
		/// 404: try again without the album.
		case notFound
		/// Timeout, server or transport error: nothing is remembered.
		case failed
	}

	let sessionConfiguration: URLSessionConfiguration
	/// Requests started (visible to tests).
	private(set) var requestCount = 0

	private let enabled: () -> Bool
	private let userAgent: String
	private let delegate = SessionDelegate()
	private var session: URLSession?
	private var cache: [String: Lyrics?] = [:]
	private var cacheOrder: [String] = []
	/// Completions waiting for a track's lyrics, by identity. Main thread only.
	private var waiting: [String: [(Lyrics?) -> Void]] = [:]
	private var tasks: [String: URLSessionDataTask] = [:]
	/// Bumped by `clearCache()`, so answers already on their way are dropped.
	private var generation = 0

	init(configuration: URLSessionConfiguration, enabled: @escaping () -> Bool, userAgent: String) {
		self.enabled = enabled
		self.userAgent = userAgent
		self.sessionConfiguration = LyricsFetcher.harden(configuration)
	}

	deinit {
		session?.invalidateAndCancel()
	}

	/// No cookies, no URL cache, a 5 s timeout.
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

	/// Ends the session (tests call this).
	func invalidate() {
		session?.invalidateAndCancel()
		session = nil
		tasks.removeAll()
	}

	// MARK: Lyrics

	func cachedLyrics(for track: NowPlayingTrack) -> Lyrics?? {
		return cache[TrackChangeDetector.identity(of: track)]
	}

	/// Main thread.
	func lyrics(for track: NowPlayingTrack, completion: @escaping (Lyrics?) -> Void) {
		dispatchPrecondition(condition: .onQueue(.main))
		let key = TrackChangeDetector.identity(of: track)
		if let known = cache[key] {
			completion(known)
			return
		}
		guard enabled(), LyricsFetcher.request(for: track, includeAlbum: true) != nil else {
			completion(nil)
			return
		}
		if waiting[key] != nil {
			waiting[key]?.append(completion)
			return
		}
		waiting[key] = [completion]
		start(key, track: track, includeAlbum: !track.album.isEmpty, generation: generation)
	}

	/// Forgets every lookup and drops requests in flight (their completions get nil).
	func clearCache() {
		generation += 1
		cache.removeAll()
		cacheOrder.removeAll()
		tasks.values.forEach { $0.cancel() }
		tasks.removeAll()
		let pending = waiting
		waiting.removeAll()
		pending.values.joined().forEach { $0(nil) }
	}

	private func start(_ key: String, track: NowPlayingTrack, includeAlbum: Bool, generation: Int) {
		guard let request = LyricsFetcher.request(for: track, includeAlbum: includeAlbum, userAgent: userAgent),
			  let url = request.url, LyricsFetcher.isAllowed(url) else {
			finish(key, outcome: .failed, generation: generation)
			return
		}
		let session = self.session ?? makeSession()
		let task = session.dataTask(with: request)
		delegate.register(task) { [weak self] status, data in
			let outcome = LyricsFetcher.outcome(status: status, data: data)
			DispatchQueue.main.async {
				guard let self, generation == self.generation else {
					return
				}
				if case .notFound = outcome, includeAlbum {
					self.start(key, track: track, includeAlbum: false, generation: generation)
				} else {
					self.finish(key, outcome: outcome, generation: generation)
				}
			}
		}
		tasks[key] = task
		requestCount += 1
		task.resume()
	}

	private static func outcome(status: Int?, data: Data?) -> Outcome {
		switch status {
		case 200:
			guard let data, let response = try? JSONDecoder().decode(Response.self, from: data) else {
				return .none
			}
			if response.instrumental == true {
				return .none
			}
			guard let synced = response.syncedLyrics, let lyrics = LRC.parse(synced) else {
				return .none
			}
			return .lyrics(lyrics)
		case 404:
			return .notFound
		case 429?, (300...399)?:
			// Rate limited or redirected (refused): skip this track, never retry it.
			return .none
		default:
			return .failed
		}
	}

	private func makeSession() -> URLSession {
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		let session = URLSession(configuration: sessionConfiguration, delegate: delegate, delegateQueue: queue)
		self.session = session
		return session
	}

	private func finish(_ key: String, outcome: Outcome, generation: Int) {
		guard generation == self.generation else {
			return
		}
		tasks[key] = nil
		let completions = waiting.removeValue(forKey: key) ?? []
		// The switch may have gone off while the request ran.
		var result: Lyrics?
		if enabled() {
			switch outcome {
			case .lyrics(let lyrics):
				result = lyrics
				remember(key, lyrics)
			case .none, .notFound:
				remember(key, nil)
			case .failed:
				break
			}
		}
		completions.forEach { $0(result) }
	}

	private func remember(_ key: String, _ lyrics: Lyrics?) {
		if cache[key] == nil {
			cacheOrder.append(key)
		}
		cache[key] = .some(lyrics)
		while cacheOrder.count > LyricsFetcher.cacheLimit {
			cache[cacheOrder.removeFirst()] = nil
		}
	}

	// MARK: Session delegate

	/// Refuses redirects and caps the body. Runs on the session's queue.
	final class SessionDelegate: NSObject, URLSessionDataDelegate {

		private struct Download {
			var data = Data()
			var status: Int?
			var tooBig = false
			let done: (Int?, Data?) -> Void
		}

		private let lock = NSLock()
		private var downloads: [Int: Download] = [:]

		func register(_ task: URLSessionTask, done: @escaping (Int?, Data?) -> Void) {
			lock.lock(); defer { lock.unlock() }
			downloads[task.taskIdentifier] = Download(done: done)
		}

		func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
						newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
			completionHandler(nil)
		}

		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
						completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
			let http = response as? HTTPURLResponse
			let tooBig = response.expectedContentLength > Int64(LyricsFetcher.maxBytes)
			lock.lock()
			downloads[dataTask.taskIdentifier]?.status = http?.statusCode
			downloads[dataTask.taskIdentifier]?.tooBig = tooBig
			lock.unlock()
			completionHandler(http == nil || tooBig ? .cancel : .allow)
		}

		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
			lock.lock()
			var tooBig = false
			if var download = downloads[dataTask.taskIdentifier] {
				download.data.append(data)
				tooBig = download.data.count > LyricsFetcher.maxBytes
				if tooBig {
					download.tooBig = true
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
			// Over the cap, or a transport error: no status, no body.
			let ok = error == nil && !download.tooBig
			download.done(ok ? download.status : nil, ok ? download.data : nil)
		}
	}

}
