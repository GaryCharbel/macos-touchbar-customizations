//
//  StubURLProtocol.swift
//  AppTests
//
//  Stands in for the network in the cover-fetcher and Discord token tests. Installed only through a
//  session configuration's `protocolClasses`, never registered globally, so nothing
//  else in the process is affected. Records every request; a request with no stub
//  fails the test and is answered with an error. Nothing leaves the machine.
//
//  URL loading can start the protocol of a task that was already cancelled, after
//  its test has reset the stubs or once the next test has begun (seen on the slower
//  CI runner). Such a request is answered as cancelled, and neither recorded nor
//  failed, so it cannot leak into the test running then.
//

import XCTest

final class StubURLProtocol: URLProtocol {

	struct Stub {
		var status: Int = 200
		var headers: [String: String] = ["Content-Type": "image/png"]
		var body = Data()
		/// When set, the stub answers with a redirect to this URL instead of a body.
		var redirect: URL?
		/// When true, the stub records the request and never answers (until cancelled).
		var hold = false
	}

	private static let lock = NSLock()
	private static var _stubs: [String: Stub] = [:]
	private static var _requests: [URLRequest] = []
	private static var _bodies: [Data] = []

	/// Every request that reached the stub, in order.
	static var requests: [URLRequest] {
		lock.lock(); defer { lock.unlock() }
		return _requests
	}

	/// The body of every request, in order (empty when it had none). URL loading moves a
	/// request's body into a stream, so it is read here.
	static var bodies: [Data] {
		lock.lock(); defer { lock.unlock() }
		return _bodies
	}

	static func stub(_ url: String, _ stub: Stub) {
		lock.lock(); defer { lock.unlock() }
		_stubs[url] = stub
	}

	/// Clears the stubs and the recorded requests.
	static func reset() {
		lock.lock(); defer { lock.unlock() }
		_stubs = [:]
		_requests = []
		_bodies = []
	}

	/// An ephemeral configuration that sends every request to this stub only.
	static func configuration() -> URLSessionConfiguration {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.protocolClasses = [StubURLProtocol.self]
		return configuration
	}

	override class func canInit(with request: URLRequest) -> Bool {
		return true
	}

	override class func canonicalRequest(for request: URLRequest) -> URLRequest {
		return request
	}

	override func startLoading() {
		if let task, task.state != .running {
			// Cancelled before its protocol started: not a request any test is waiting on.
			client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
			return
		}
		let url = request.url?.absoluteString ?? ""
		let body = request.httpBody ?? Self.read(request.httpBodyStream)
		Self.lock.lock()
		Self._requests.append(request)
		Self._bodies.append(body)
		let stub = Self._stubs[url]
		Self.lock.unlock()
		guard let stub, let requestURL = request.url else {
			XCTFail("Unexpected request: \(url)")
			client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
			return
		}
		if stub.hold {
			return
		}
		if let target = stub.redirect {
			var headers = stub.headers
			headers["Location"] = target.absoluteString
			let response = HTTPURLResponse(url: requestURL, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: headers)!
			client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
			client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
			client?.urlProtocolDidFinishLoading(self)
			return
		}
		let response = HTTPURLResponse(url: requestURL, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
		client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
		if !stub.body.isEmpty {
			client?.urlProtocol(self, didLoad: stub.body)
		}
		client?.urlProtocolDidFinishLoading(self)
	}

	override func stopLoading() {}

	private static func read(_ stream: InputStream?) -> Data {
		guard let stream else {
			return Data()
		}
		stream.open()
		defer { stream.close() }
		var data = Data()
		var buffer = [UInt8](repeating: 0, count: 4096)
		while stream.hasBytesAvailable {
			let count = stream.read(&buffer, maxLength: buffer.count)
			guard count > 0 else {
				break
			}
			data.append(buffer, count: count)
		}
		return data
	}

}
