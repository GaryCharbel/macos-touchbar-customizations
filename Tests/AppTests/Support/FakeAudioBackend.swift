//
//  FakeAudioBackend.swift
//  AppTests
//
//  Devices, their mute and volume properties and the listeners installed on them,
//  all in memory, so the output source never reaches the real audio system.
//  Writes arrive on the source's write queue; they are recorded under a lock.
//

import AudioToolbox
import CoreAudio
import Foundation
@testable import TouchbarCustomizations

enum FakeAudioWrite: Equatable {
	case volume(AudioObjectID, Float32)
	case mute(AudioObjectID, AudioObjectPropertyElement, UInt32)
}

final class FakeAudioBackend: AudioOutputBackend {

	var defaultDevice: AudioObjectID? = 10
	/// Device -> element -> mute value. A missing element has no mute property.
	var mutes: [AudioObjectID: [AudioObjectPropertyElement: UInt32]] = [:]
	/// Mute elements that exist but cannot be set.
	var unsettableMutes: [AudioObjectID: Set<AudioObjectPropertyElement>] = [:]
	/// Device -> virtual main volume. A missing device has no volume property.
	var volumes: [AudioObjectID: Float32] = [:]
	/// Devices whose volume exists but cannot be set.
	var unsettableVolumes: Set<AudioObjectID> = []
	/// The property exists but reading it fails.
	var failingReads = false
	/// Every property read (mute, volume or the default device).
	private(set) var readCount = 0

	/// Set to hold each write until the test signals it. Read on the write queue, so it
	/// is guarded by `lock`.
	var writeGate: DispatchSemaphore? {
		get { lock.lock(); defer { lock.unlock() }; return storedWriteGate }
		set { lock.lock(); storedWriteGate = newValue; lock.unlock() }
	}
	private var storedWriteGate: DispatchSemaphore?
	/// Signalled when a write starts (before it waits on the gate).
	let writeStarted = DispatchSemaphore(value: 0)

	private let lock = NSLock()
	private var recordedWrites: [FakeAudioWrite] = []
	var writes: [FakeAudioWrite] {
		lock.lock()
		defer { lock.unlock() }
		return recordedWrites
	}

	private(set) var muteListeners: [(token: AudioListenerToken, handler: () -> Void)] = []
	private(set) var deviceListeners: [(token: AudioListenerToken, handler: () -> Void)] = []
	private(set) var volumeListeners: [(token: AudioListenerToken, handler: () -> Void)] = []
	private(set) var removed: [AudioListenerToken] = []

	var listenerCount: Int { muteListeners.count + deviceListeners.count + volumeListeners.count }
	var mutedElementsListened: [AudioObjectPropertyElement] { muteListeners.map(\.token.element) }
	var devicesListened: [AudioObjectID] { muteListeners.map(\.token.object) }
	var volumeDevicesListened: [AudioObjectID] { volumeListeners.map(\.token.object) }

	func defaultOutputDevice() -> AudioObjectID? {
		readCount += 1
		return defaultDevice
	}

	func hasMute(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Bool {
		return mutes[device]?[element] != nil
	}

	func mute(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> UInt32? {
		readCount += 1
		return failingReads ? nil : mutes[device]?[element]
	}

	func isMuteSettable(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Bool {
		return hasMute(device, element: element) && unsettableMutes[device]?.contains(element) != true
	}

	func setMute(_ device: AudioObjectID, element: AudioObjectPropertyElement, _ value: UInt32) -> Bool {
		record(.mute(device, element, value))
		return true
	}

	func hasVolume(_ device: AudioObjectID) -> Bool {
		return volumes[device] != nil
	}

	func volume(_ device: AudioObjectID) -> Float32? {
		readCount += 1
		return failingReads ? nil : volumes[device]
	}

	func isVolumeSettable(_ device: AudioObjectID) -> Bool {
		return hasVolume(device) && !unsettableVolumes.contains(device)
	}

	func setVolume(_ device: AudioObjectID, _ value: Float32) -> Bool {
		record(.volume(device, value))
		return true
	}

	func addMuteListener(_ device: AudioObjectID, element: AudioObjectPropertyElement,
						 _ handler: @escaping () -> Void) -> AudioListenerToken? {
		let token = AudioListenerToken(object: device, selector: kAudioDevicePropertyMute, element: element)
		muteListeners.append((token, handler))
		return token
	}

	func addVolumeListener(_ device: AudioObjectID, _ handler: @escaping () -> Void) -> AudioListenerToken? {
		let token = AudioListenerToken(object: device, selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
									   element: kAudioObjectPropertyElementMain)
		volumeListeners.append((token, handler))
		return token
	}

	func addDefaultDeviceListener(_ handler: @escaping () -> Void) -> AudioListenerToken? {
		let token = AudioListenerToken(object: AudioObjectID(kAudioObjectSystemObject),
									   selector: kAudioHardwarePropertyDefaultOutputDevice,
									   element: kAudioObjectPropertyElementMain)
		deviceListeners.append((token, handler))
		return token
	}

	func remove(_ token: AudioListenerToken) {
		removed.append(token)
		muteListeners.removeAll { $0.token === token }
		deviceListeners.removeAll { $0.token === token }
		volumeListeners.removeAll { $0.token === token }
	}

	func fireMute() {
		muteListeners.forEach { $0.handler() }
	}

	func fireVolume() {
		volumeListeners.forEach { $0.handler() }
	}

	func fireDefaultDevice() {
		deviceListeners.forEach { $0.handler() }
	}

	private func record(_ write: FakeAudioWrite) {
		writeStarted.signal()
		writeGate?.wait()
		lock.lock()
		recordedWrites.append(write)
		lock.unlock()
	}
}
