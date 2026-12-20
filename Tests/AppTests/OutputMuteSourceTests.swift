//
//  OutputMuteSourceTests.swift
//  AppTests
//
//  The mute source against a fake CoreAudio backend: nothing reaches the real
//  audio system.
//

import Combine
import CoreAudio
import XCTest
@testable import TouchbarCustomizations

final class OutputMuteSourceTests: XCTestCase {

	private let main = kAudioObjectPropertyElementMain
	private var backend: FakeAudioBackend!

	override func setUp() {
		super.setUp()
		backend = FakeAudioBackend()
		backend.mutes[10] = [main: 0]
	}

	private func makeSource() -> OutputVolumeSource {
		return OutputVolumeSource(backend: backend)
	}

	func testNothingStartsAtInit() {
		let source = makeSource()
		XCTAssertEqual(backend.listenerCount, 0)
		XCTAssertFalse(source.isRunning)
		XCTAssertFalse(source.isMuted)
	}

	func testFirstObserverReadsAndListens() {
		backend.mutes[10] = [main: 1]
		let source = makeSource()
		let token = source.observe { _ in }
		XCTAssertTrue(source.isMuted)
		XCTAssertTrue(source.isRunning)
		XCTAssertEqual(backend.deviceListeners.count, 1)
		XCTAssertEqual(backend.mutedElementsListened, [main])
		XCTAssertEqual(backend.devicesListened, [10])
		token.cancel()
	}

	func testMuteChangeNotifies() {
		let source = makeSource()
		var changes: [Bool] = []
		let token = source.observe { changes.append($0) }
		XCTAssertFalse(source.isMuted)
		backend.mutes[10] = [main: 1]
		backend.fireMute()
		XCTAssertTrue(source.isMuted)
		backend.fireMute()
		backend.mutes[10] = [main: 0]
		backend.fireMute()
		XCTAssertEqual(changes, [true, false], "only changes are reported")
		token.cancel()
	}

	func testTwoObserversAreBothNotified() {
		let source = makeSource()
		var first: [Bool] = []
		var second: [Bool] = []
		let a = source.observe { first.append($0) }
		let b = source.observe { second.append($0) }
		XCTAssertEqual(backend.listenerCount, 2, "listeners are installed once")
		backend.mutes[10] = [main: 1]
		backend.fireMute()
		XCTAssertEqual(first, [true])
		XCTAssertEqual(second, [true])
		a.cancel()
		b.cancel()
	}

	func testCancellingOneKeepsTheOther() {
		let source = makeSource()
		var first: [Bool] = []
		var second: [Bool] = []
		let a = source.observe { first.append($0) }
		let b = source.observe { second.append($0) }
		a.cancel()
		XCTAssertTrue(source.isRunning)
		XCTAssertEqual(backend.listenerCount, 2)
		backend.mutes[10] = [main: 1]
		backend.fireMute()
		XCTAssertEqual(first, [])
		XCTAssertEqual(second, [true])
		a.cancel()
		XCTAssertEqual(backend.listenerCount, 2, "a second cancel of the same token changes nothing")
		b.cancel()
	}

	func testLastCancelRemovesListeners() {
		let source = makeSource()
		let a = source.observe { _ in }
		let b = source.observe { _ in }
		a.cancel()
		b.cancel()
		XCTAssertEqual(backend.listenerCount, 0)
		XCTAssertFalse(source.isRunning)
		backend.fireMute()
		backend.fireDefaultDevice()
		let c = source.observe { _ in }
		XCTAssertEqual(backend.listenerCount, 2, "a new observer listens again")
		c.cancel()
		XCTAssertEqual(backend.listenerCount, 0)
	}

	func testDroppingTheTokenCancels() {
		let source = makeSource()
		autoreleasepool {
			_ = source.observe { _ in }
		}
		XCTAssertEqual(backend.listenerCount, 0)
	}

	func testCancellingDuringDeliveryIsSafe() {
		let source = makeSource()
		var tokens: [AnyCancellable] = []
		var calls: [String] = []
		tokens.append(source.observe { _ in
			calls.append("a")
			tokens.forEach { $0.cancel() }
		})
		tokens.append(source.observe { _ in calls.append("b") })
		backend.mutes[10] = [main: 1]
		backend.fireMute()
		XCTAssertEqual(calls, ["a"], "a handler cancelled mid-delivery is not called")
		XCTAssertEqual(backend.listenerCount, 0)
		XCTAssertTrue(source.isMuted)
	}

	func testNoMainElementUsesChannels() {
		backend.mutes[10] = [1: 1, 2: 0]
		let source = makeSource()
		let token = source.observe { _ in }
		XCTAssertFalse(source.isMuted, "one channel still plays")
		XCTAssertEqual(backend.mutedElementsListened, [1, 2])
		backend.mutes[10] = [1: 1, 2: 1]
		backend.fireMute()
		XCTAssertTrue(source.isMuted)

		backend.mutes[10] = [1: 1]
		backend.fireDefaultDevice()
		XCTAssertTrue(source.isMuted, "only the channels present count")
		XCTAssertEqual(backend.mutedElementsListened, [1])
		token.cancel()
	}

	func testNoMutePropertyIsNotMuted() {
		backend.mutes[10] = [:]
		let source = makeSource()
		let token = source.observe { _ in }
		XCTAssertFalse(source.isMuted)
		XCTAssertEqual(backend.mutedElementsListened, [])
		token.cancel()
	}

	func testDefaultDeviceChangeRelistens() {
		backend.mutes[20] = [main: 1]
		let source = makeSource()
		var changes: [Bool] = []
		let token = source.observe { changes.append($0) }
		let oldToken = backend.muteListeners.first?.token

		backend.defaultDevice = 20
		backend.fireDefaultDevice()
		XCTAssertTrue(backend.removed.contains { $0 === oldToken }, "the old device's listener is removed")
		XCTAssertEqual(backend.devicesListened, [20])
		XCTAssertEqual(backend.deviceListeners.count, 1)
		XCTAssertTrue(source.isMuted, "re-read on the new device")
		XCTAssertEqual(changes, [true])
		token.cancel()
	}

	/// No default device (CoreAudio failure) is not muted; there is no other fallback.
	func testMissingDeviceIsNotMuted() {
		backend.mutes[10] = [main: 1]
		let source = makeSource()
		let token = source.observe { _ in }
		XCTAssertTrue(source.isMuted)
		backend.defaultDevice = nil
		backend.fireDefaultDevice()
		XCTAssertFalse(source.isMuted)
		token.cancel()
	}

	func testReadFailureIsNotMuted() {
		backend.mutes[10] = [main: 1]
		backend.failingReads = true
		let source = makeSource()
		let token = source.observe { _ in }
		XCTAssertFalse(source.isMuted)
		token.cancel()
	}

	func testSharedSourceIsInertUnderTests() {
		XCTAssertTrue(AppDelegate.isRunningTests)
		let shared = OutputVolumeSource.default
		var calls = 0
		let token = shared.observe { _ in calls += 1 }
		XCTAssertFalse(shared.isRunning)
		XCTAssertEqual(CoreAudioOutputBackend.liveListenerCount, 0)
		token.cancel()
		XCTAssertEqual(calls, 0)
	}

}
