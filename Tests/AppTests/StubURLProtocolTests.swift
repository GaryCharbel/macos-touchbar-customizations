//
//  StubURLProtocolTests.swift
//  AppTests
//
//  URL loading can still start the protocol of a task that was already cancelled,
//  after its test has reset the stubs (or once the next test has begun). Such a
//  request is not the test's: it must be answered as cancelled, neither recorded
//  nor failing whichever test is running then.
//

import XCTest

final class StubURLProtocolTests: XCTestCase {

	private let url = URL(string: "https://lrclib.net/api/get?late=1")!
	private var session: URLSession!

	override func setUp() {
		super.setUp()
		StubURLProtocol.reset()
		session = URLSession(configuration: StubURLProtocol.configuration())
	}

	override func tearDown() {
		session.invalidateAndCancel()
		session = nil
		StubURLProtocol.reset()
		super.tearDown()
	}

	/// What the stub told URL loading.
	private final class RecordingClient: NSObject, URLProtocolClient {
		var error: Error?
		var finished = false
		func urlProtocol(_ protocol: URLProtocol, wasRedirectedTo request: URLRequest, redirectResponse: URLResponse) {}
		func urlProtocol(_ protocol: URLProtocol, cachedResponseIsValid cachedResponse: CachedURLResponse) {}
		func urlProtocol(_ protocol: URLProtocol, didReceive response: URLResponse,
						 cacheStoragePolicy policy: URLCache.StoragePolicy) {}
		func urlProtocol(_ protocol: URLProtocol, didLoad data: Data) {}
		func urlProtocolDidFinishLoading(_ protocol: URLProtocol) { finished = true }
		func urlProtocol(_ protocol: URLProtocol, didFailWithError error: Error) { self.error = error }
		func urlProtocol(_ protocol: URLProtocol, didReceive challenge: URLAuthenticationChallenge) {}
		func urlProtocol(_ protocol: URLProtocol, didCancel challenge: URLAuthenticationChallenge) {}
	}

	func testCancelledTaskStartingLateIsIgnored() {
		let task = session.dataTask(with: url)
		task.cancel()
		let client = RecordingClient()
		StubURLProtocol(task: task, cachedResponse: nil, client: client).startLoading()
		XCTAssertEqual((client.error as? URLError)?.code, .cancelled)
		XCTAssertFalse(client.finished)
		XCTAssertTrue(StubURLProtocol.requests.isEmpty)
	}

	func testRunningTaskIsStillAnswered() {
		StubURLProtocol.stub(url.absoluteString, .init(status: 200, headers: [:], body: Data("ok".utf8)))
		let done = expectation(description: "load")
		var body: Data?
		session.dataTask(with: url) { data, _, error in
			XCTAssertNil(error)
			body = data
			done.fulfill()
		}.resume()
		wait(for: [done], timeout: 5)
		XCTAssertEqual(body, Data("ok".utf8))
		XCTAssertEqual(StubURLProtocol.requests.map { $0.url }, [url])
	}
}
