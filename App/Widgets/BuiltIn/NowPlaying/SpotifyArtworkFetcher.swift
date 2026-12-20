//
//  SpotifyArtworkFetcher.swift
//  Touchbar Customizations
//
//  The app's first network exception: downloads the current Spotify track's
//  album cover, over HTTPS, from Spotify's image host only, when the track changes and
//  only while the "Show Spotify album covers" switch is on. The URL is the one
//  Spotify itself reports; no URL is written in this file. Redirects are refused, no
//  cookies are sent or kept, nothing is cached on disk, and a response must be an image
//  of at most 2 MB. Covers are kept in memory only, already pixelated.
//
//  scripts/check.sh allows network APIs in this file and DiscordTokenExchange.swift only,
//  and allows no host but the one below here. Keep other dotted string literals out of this file.
//

import AppKit
import ImageIO

final class SpotifyArtworkFetcher: CoverFetching {

	static let allowedHost = "i.scdn.co"
	static let maxBytes = 2_000_000
	static let timeout: TimeInterval = 10
	static let cacheCountLimit = 16
	/// Covers are decoded no larger than this (pixels per side) before pixelating.
	static let decodeMaxPixels = 640
	/// Images wider or taller than this are refused before decoding.
	static let maxPixelsPerSide = 4096

	/// The app's fetcher. Under XCTest it is inert: it never creates a session or fetches.
	static let shared = SpotifyArtworkFetcher(
		isEnabled: { Preferences[.spotifyCoversEnabled] },
		isInert: AppDelegate.isRunningTests)

	/// HTTPS, the allowed host exactly (any case), port nil or 443, no user or password.
	static func isAllowed(_ url: URL) -> Bool {
		guard url.scheme?.lowercased() == "https",
			  url.host?.lowercased() == allowedHost,
			  url.user == nil, url.password == nil else {
			return false
		}
		return url.port == nil || url.port == 443
	}

	let isInert: Bool
	/// Requests started (visible to tests).
	private(set) var requestCount = 0
	var hasSession: Bool { session != nil }
	var cacheCountLimitInUse: Int { cache.countLimit }
	let sessionConfiguration: URLSessionConfiguration

	private let isEnabled: () -> Bool
	private let cache = NSCache<NSString, CGImage>()
	private let delegate = SessionDelegate()
	private var session: URLSession?
	/// Completions waiting for a cover, by cache key. Main thread only.
	private var waiting: [String: [(CGImage?) -> Void]] = [:]
	private var tasks: [String: URLSessionDataTask] = [:]
	/// Bumped by `clearCache()`, so answers already on their way are dropped.
	private var generation = 0

	convenience init(configuration: URLSessionConfiguration = .ephemeral, isEnabled: @escaping () -> Bool) {
		self.init(configuration: configuration, isEnabled: isEnabled, isInert: false)
	}

	private convenience init(isEnabled: @escaping () -> Bool, isInert: Bool) {
		self.init(configuration: .ephemeral, isEnabled: isEnabled, isInert: isInert)
	}

	private init(configuration: URLSessionConfiguration, isEnabled: @escaping () -> Bool, isInert: Bool) {
		self.isEnabled = isEnabled
		self.isInert = isInert
		self.sessionConfiguration = SpotifyArtworkFetcher.harden(configuration)
		cache.countLimit = SpotifyArtworkFetcher.cacheCountLimit
	}

	deinit {
		session?.invalidateAndCancel()
	}

	/// No cookies, no URL cache, a 10 s timeout.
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

	/// Ends the session (tests call this; the shared fetcher lives as long as the app).
	func invalidate() {
		session?.invalidateAndCancel()
		session = nil
		tasks.removeAll()
	}

	// MARK: Covers

	private static func key(for track: NowPlayingTrack) -> String {
		return TrackChangeDetector.identity(of: track)
	}

	/// The cover already in memory for `track`; never fetches.
	func cachedCover(for track: NowPlayingTrack) -> CGImage? {
		return cache.object(forKey: SpotifyArtworkFetcher.key(for: track) as NSString)
	}

	/// Calls `completion` on main with `track`'s pixelated cover, or `nil` when there is
	/// none, the switch is off, the URL isn't allowed, or the download failed. Main thread.
	func artwork(for track: NowPlayingTrack, completion: @escaping (CGImage?) -> Void) {
		let key = SpotifyArtworkFetcher.key(for: track)
		if let cover = cache.object(forKey: key as NSString) {
			completion(cover)
			return
		}
		guard !isInert, isEnabled(),
			  let text = track.artworkURL, let url = URL(string: text),
			  SpotifyArtworkFetcher.isAllowed(url) else {
			completion(nil)
			return
		}
		if waiting[key] != nil {
			waiting[key]?.append(completion)
			return
		}
		waiting[key] = [completion]
		var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
								 timeoutInterval: SpotifyArtworkFetcher.timeout)
		request.httpMethod = "GET"
		request.httpShouldHandleCookies = false
		let session = self.session ?? makeSession()
		let task = session.dataTask(with: request)
		let generation = self.generation
		delegate.register(task) { [weak self] data in
			let cover = data.flatMap(SpotifyArtworkFetcher.decode)
			DispatchQueue.main.async {
				self?.finish(key, cover: cover, generation: generation)
			}
		}
		tasks[key] = task
		requestCount += 1
		task.resume()
	}

	/// Forgets every cover and drops downloads in flight (their completions get `nil`).
	func clearCache() {
		generation += 1
		cache.removeAllObjects()
		tasks.values.forEach { $0.cancel() }
		tasks.removeAll()
		let pending = waiting
		waiting.removeAll()
		pending.values.joined().forEach { $0(nil) }
	}

	private func makeSession() -> URLSession {
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		let session = URLSession(configuration: sessionConfiguration, delegate: delegate, delegateQueue: queue)
		self.session = session
		return session
	}

	private func finish(_ key: String, cover: CGImage?, generation: Int) {
		guard generation == self.generation else {
			return
		}
		tasks[key] = nil
		let completions = waiting.removeValue(forKey: key) ?? []
		// The switch may have gone off while the download ran.
		let kept = isEnabled() ? cover : nil
		if let kept {
			cache.setObject(kept, forKey: key as NSString)
		}
		completions.forEach { $0(kept) }
	}

	/// Refuses images over `maxPixelsPerSide` (read from the header, before any decoding),
	/// then decodes at most `decodeMaxPixels` per side and pixelates.
	static func decode(_ data: Data) -> CGImage? {
		guard let source = CGImageSourceCreateWithData(data as CFData, nil),
			  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
			  let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
			  let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
			  width > 0, height > 0, width <= maxPixelsPerSide, height <= maxPixelsPerSide else {
			return nil
		}
		let options: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true,
			kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceThumbnailMaxPixelSize: decodeMaxPixels,
			kCGImageSourceShouldCacheImmediately: true
		]
		guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
			return nil
		}
		return CoverPixelator.pixelate(image)
	}

	// MARK: Session delegate

	/// Refuses redirects and enforces the response rules. Runs on the session's queue.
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

		/// HTTP 200, an image type, and no more than `maxBytes` announced.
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
				  http.mimeType?.lowercased().hasPrefix("image/") == true else {
				return false
			}
			return http.expectedContentLength <= Int64(SpotifyArtworkFetcher.maxBytes)
		}

		/// Stops as soon as more than `maxBytes` arrived.
		func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
			lock.lock()
			var tooBig = false
			if var download = downloads[dataTask.taskIdentifier] {
				download.data.append(data)
				tooBig = download.data.count > SpotifyArtworkFetcher.maxBytes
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
				&& download.data.count <= SpotifyArtworkFetcher.maxBytes
				&& task.response.map(SessionDelegate.acceptable) == true
			download.done(ok ? download.data : nil)
		}
	}

}
