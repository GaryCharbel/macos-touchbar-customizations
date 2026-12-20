//
//  OutputVolumeSourceTests.swift
//  AppTests
//
//  The shared output source's volume side against a fake CoreAudio backend and a
//  serial write queue the test drains: nothing reaches the real audio system.
//

import Combine
import CoreAudio
import XCTest
@testable import TouchbarCustomizations

final class OutputVolumeSourceTests: XCTestCase {

	private let main = kAudioObjectPropertyElementMain
	private var backend: FakeAudioBackend!
	private var queue: DispatchQueue!

	override func setUp() {
		super.setUp()
		backend = FakeAudioBackend()
		backend.mutes[10] = [main: 0]
		backend.volumes[10] = 0.5
		queue = DispatchQueue(label: "OutputVolumeSourceTests.writes")
	}

	private func makeSource() -> OutputVolumeSource {
		return OutputVolumeSource(backend: backend, writeQueue: queue)
	}

	/// Waits for every write asked for so far.
	private func drain() {
		queue.sync {}
	}

	func testNothingStartsAtInit() {
		let source = makeSource()
		XCTAssertEqual(backend.listenerCount, 0)
		XCTAssertEqual(backend.readCount, 0)
		XCTAssertFalse(source.isRunning)
		XCTAssertFalse(source.state.hasDevice)
	}

	func testFirstVolumeObserverReadsAndListens() {
		let source = makeSource()
		let token = source.observeVolume { _ in }
		XCTAssertTrue(source.isRunning)
		XCTAssertEqual(backend.volumeDevicesListened, [10])
		XCTAssertEqual(source.state.volume, 0.5)
		XCTAssertTrue(source.state.canSetVolume)
		XCTAssertTrue(source.state.hasDevice)
		XCTAssertTrue(source.state.canMute)
		token.cancel()
	}

	func testMuteOnlyObserversInstallNoVolumeListener() {
		let source = makeSource()
		let token = source.observe { _ in }
		XCTAssertTrue(source.isRunning)
		XCTAssertEqual(backend.volumeListeners.count, 0)
		XCTAssertEqual(backend.muteListeners.count, 1)
		token.cancel()
	}

	func testVolumeChangeNotifiesVolumeObserversOnly() {
		let source = makeSource()
		var volumeCalls: [OutputVolumeState] = []
		var muteCalls: [Bool] = []
		let volume = source.observeVolume { volumeCalls.append($0) }
		let mute = source.observe { muteCalls.append($0) }
		volumeCalls = []
		backend.volumes[10] = 0.75
		backend.fireVolume()
		XCTAssertEqual(volumeCalls.map(\.volume), [0.75])
		XCTAssertEqual(muteCalls, [])
		volume.cancel()
		mute.cancel()
	}

	func testMuteChangeNotifiesBoth() {
		let source = makeSource()
		var volumeCalls: [OutputVolumeState] = []
		var muteCalls: [Bool] = []
		let volume = source.observeVolume { volumeCalls.append($0) }
		let mute = source.observe { muteCalls.append($0) }
		volumeCalls = []
		backend.mutes[10] = [main: 1]
		backend.fireMute()
		XCTAssertEqual(volumeCalls.map(\.isMuted), [true])
		XCTAssertEqual(muteCalls, [true])
		volume.cancel()
		mute.cancel()
	}

	func testSetVolumeClamps() {
		let source = makeSource()
		let token = source.observeVolume { _ in }
		source.setVolume(1.4)
		drain()
		source.setVolume(-0.2)
		drain()
		XCTAssertEqual(backend.writes, [.volume(10, 1.0), .volume(10, 0)])
		token.cancel()
	}

	func testSetVolumeCoalescesToLatest() {
		let source = makeSource()
		let token = source.observeVolume { _ in }
		let gate = DispatchSemaphore(value: 0)
		backend.writeGate = gate
		source.setVolume(0.1)
		XCTAssertEqual(backend.writeStarted.wait(timeout: .now() + 5), .success, "the first write is in flight")
		source.setVolume(0.2)
		source.setVolume(0.3)
		backend.writeGate = nil
		gate.signal()
		drain()
		XCTAssertEqual(backend.writes, [.volume(10, 0.1), .volume(10, 0.3)])
		token.cancel()
	}

	func testUnsettableVolumeIsNotWritten() {
		backend.unsettableVolumes = [10]
		let source = makeSource()
		let token = source.observeVolume { _ in }
		XCTAssertEqual(source.state.volume, 0.5)
		XCTAssertFalse(source.state.canSetVolume)
		source.setVolume(0.8)
		drain()
		XCTAssertEqual(backend.writes, [])
		token.cancel()
	}

	func testNoVolumePropertyGivesNilVolume() {
		backend.volumes = [:]
		let source = makeSource()
		let token = source.observeVolume { _ in }
		XCTAssertNil(source.state.volume)
		XCTAssertFalse(source.state.canSetVolume)
		XCTAssertEqual(backend.volumeListeners.count, 0)
		source.setVolume(0.8)
		drain()
		XCTAssertEqual(backend.writes, [])
		token.cancel()
	}

	func testSetMutedWritesMainElement() {
		let source = makeSource()
		let token = source.observeVolume { _ in }
		source.setMuted(true)
		drain()
		XCTAssertEqual(backend.writes, [.mute(10, main, 1)])
		token.cancel()
	}

	func testSetMutedWritesEveryChannelWithoutMain() {
		backend.mutes[10] = [1: 1, 2: 1]
		let source = makeSource()
		let token = source.observeVolume { _ in }
		XCTAssertTrue(source.state.canMute)
		source.setMuted(false)
		drain()
		XCTAssertEqual(backend.writes, [.mute(10, 1, 0), .mute(10, 2, 0)])
		token.cancel()
	}

	func testUnsettableMuteIsNotWritten() {
		backend.unsettableMutes[10] = [main]
		let source = makeSource()
		let token = source.observeVolume { _ in }
		XCTAssertFalse(source.state.canMute)
		source.setMuted(true)
		drain()
		XCTAssertEqual(backend.writes, [])
		token.cancel()
	}

	func testDefaultDeviceChangeMovesVolumeListener() {
		backend.mutes[20] = [main: 0]
		backend.volumes[20] = 0.25
		let source = makeSource()
		var calls: [OutputVolumeState] = []
		let token = source.observeVolume { calls.append($0) }
		let oldToken = backend.volumeListeners.first?.token
		backend.defaultDevice = 20
		backend.fireDefaultDevice()
		XCTAssertTrue(backend.removed.contains { $0 === oldToken }, "the old device's volume listener is removed")
		XCTAssertEqual(backend.volumeDevicesListened, [20])
		XCTAssertEqual(source.state.volume, 0.25)
		XCTAssertEqual(calls.last?.volume, 0.25)
		token.cancel()
	}

	func testWriteDroppedAfterDeviceChange() {
		backend.mutes[20] = [main: 0]
		backend.volumes[20] = 0.25
		let source = makeSource()
		let token = source.observeVolume { _ in }
		let gate = DispatchSemaphore(value: 0)
		backend.writeGate = gate
		source.setVolume(0.1)
		XCTAssertEqual(backend.writeStarted.wait(timeout: .now() + 5), .success)
		source.setVolume(0.9)
		backend.defaultDevice = 20
		backend.fireDefaultDevice()
		backend.writeGate = nil
		gate.signal()
		drain()
		XCTAssertEqual(backend.writes, [.volume(10, 0.1)], "the write asked for on device 10 is not sent after the switch")
		token.cancel()
	}

	func testLastVolumeCancelRemovesVolumeListenerOnly() {
		let source = makeSource()
		let mute = source.observe { _ in }
		let volume = source.observeVolume { _ in }
		XCTAssertEqual(backend.volumeListeners.count, 1)
		volume.cancel()
		XCTAssertEqual(backend.volumeListeners.count, 0)
		XCTAssertEqual(backend.muteListeners.count, 1)
		XCTAssertEqual(backend.deviceListeners.count, 1)
		XCTAssertTrue(source.isRunning)
		mute.cancel()
		XCTAssertEqual(backend.listenerCount, 0)
		XCTAssertFalse(source.isRunning)
	}

	func testNoDeviceIsInertNotTrapping() {
		backend.defaultDevice = nil
		let source = makeSource()
		let token = source.observeVolume { _ in }
		XCTAssertFalse(source.state.hasDevice)
		XCTAssertNil(source.state.volume)
		XCTAssertFalse(source.state.canMute)
		source.setVolume(0.4)
		source.setMuted(true)
		drain()
		XCTAssertEqual(backend.writes, [])
		token.cancel()
	}

}
