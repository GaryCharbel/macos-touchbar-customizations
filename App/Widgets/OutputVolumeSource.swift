//
//  OutputVolumeSource.swift
//  Touchbar Customizations
//
//  The default output device's mute and volume, kept up to date by CoreAudio
//  property listeners. One shared source for the buddy, the Now Playing glyph and
//  the Volume widget: one default-device listener, one device-change path. Public
//  API, no permission prompt.
//

import AudioToolbox
import Combine
import CoreAudio
import Foundation

protocol OutputMuting: AnyObject {
	/// The last value read (false until someone observes).
	var isMuted: Bool { get }
	/// Calls `handler` on the main thread each time `isMuted` changes, until the token is
	/// cancelled or released. The first observer starts listening and reads the value.
	func observe(_ handler: @escaping (Bool) -> Void) -> AnyCancellable
}

/// What the default output device offers, as last read.
struct OutputVolumeState: Equatable {
	var hasDevice: Bool
	var isMuted: Bool
	var canMute: Bool
	/// 0...1; nil when the device has no readable volume.
	var volume: Float?
	var canSetVolume: Bool
	/// The device read, so a switch of output can be told apart from a volume change.
	var device: AudioObjectID? = nil

	static let noDevice = OutputVolumeState(hasDevice: false, isMuted: false, canMute: false, volume: nil, canSetVolume: false)
}

protocol OutputVolumeControlling: OutputMuting {
	/// The last state read (no device until someone observes).
	var state: OutputVolumeState { get }
	/// Calls `handler` on the main thread each time the state changes (volume, mute or
	/// device), until the token is cancelled or released.
	func observeVolume(_ handler: @escaping (OutputVolumeState) -> Void) -> AnyCancellable
	/// Clamped to 0...1; ignored when the volume can't be set. Never blocks the caller.
	func setVolume(_ scalar: Float)
	/// Ignored when the device can't be muted. Never blocks the caller.
	func setMuted(_ muted: Bool)
}

/// A listener installed on an audio object; hand it back to `remove(_:)`.
final class AudioListenerToken {
	let object: AudioObjectID
	let selector: AudioObjectPropertySelector
	let scope: AudioObjectPropertyScope
	let element: AudioObjectPropertyElement
	/// The block CoreAudio holds; removal needs the same one.
	let block: AudioObjectPropertyListenerBlock?

	init(object: AudioObjectID, selector: AudioObjectPropertySelector,
		 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
		 element: AudioObjectPropertyElement, block: AudioObjectPropertyListenerBlock? = nil) {
		self.object = object
		self.selector = selector
		self.scope = scope
		self.element = element
		self.block = block
	}
}

/// The CoreAudio calls the output source makes, so tests can stand in for the audio system.
/// Reads and listeners run on main; `setMute` and `setVolume` run on the write queue.
protocol AudioOutputBackend: AnyObject {
	func defaultOutputDevice() -> AudioObjectID?
	func hasMute(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Bool
	func mute(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> UInt32?
	func isMuteSettable(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Bool
	func setMute(_ device: AudioObjectID, element: AudioObjectPropertyElement, _ value: UInt32) -> Bool
	func hasVolume(_ device: AudioObjectID) -> Bool
	func volume(_ device: AudioObjectID) -> Float32?
	func isVolumeSettable(_ device: AudioObjectID) -> Bool
	func setVolume(_ device: AudioObjectID, _ value: Float32) -> Bool
	/// `handler` runs on the main queue.
	func addMuteListener(_ device: AudioObjectID, element: AudioObjectPropertyElement,
						 _ handler: @escaping () -> Void) -> AudioListenerToken?
	/// `handler` runs on the main queue.
	func addVolumeListener(_ device: AudioObjectID, _ handler: @escaping () -> Void) -> AudioListenerToken?
	/// `handler` runs on the main queue.
	func addDefaultDeviceListener(_ handler: @escaping () -> Void) -> AudioListenerToken?
	func remove(_ token: AudioListenerToken)
}

final class OutputVolumeSource: OutputVolumeControlling {

	/// The one shared source. Inert under XCTest: it never installs a listener or writes.
	static let `default` = OutputVolumeSource(backend: AppDelegate.isRunningTests ? nil : CoreAudioOutputBackend())

	/// Channels checked when a device has no main mute (HDMI, some USB, aggregates).
	static let channelElements: [AudioObjectPropertyElement] = [1, 2]

	private(set) var state = OutputVolumeState.noDevice
	var isMuted: Bool { state.isMuted }
	/// Listeners are installed while anyone observes.
	var isRunning: Bool { deviceToken != nil }

	private let backend: AudioOutputBackend?
	private let writeQueue: DispatchQueue
	private var muteHandlers: [Int: (Bool) -> Void] = [:]
	private var volumeHandlers: [Int: (OutputVolumeState) -> Void] = [:]
	private var nextHandlerID = 0
	private var device: AudioObjectID?
	private var elements: [AudioObjectPropertyElement] = []
	private var deviceToken: AudioListenerToken?
	private var muteTokens: [AudioListenerToken] = []
	private var volumeToken: AudioListenerToken?

	// Writes, guarded by `writeLock`: only the latest value of each kind waits while a
	// write is in flight, and a write asked for before a device change is dropped.
	private struct PendingVolume { let device: AudioObjectID; let generation: Int; let value: Float32 }
	private struct PendingMute { let device: AudioObjectID; let generation: Int; let elements: [AudioObjectPropertyElement]; let value: UInt32 }
	private let writeLock = NSLock()
	private var pendingVolume: PendingVolume?
	private var pendingMute: PendingMute?
	private var isDraining = false
	private var deviceGeneration = 0

	/// `backend` nil makes an inert source: observing returns a token and nothing else, and
	/// writes do nothing. Writes run on `writeQueue`, so a slow device never blocks a touch.
	init(backend: AudioOutputBackend?,
		 writeQueue: DispatchQueue = DispatchQueue(label: "TouchbarCustomizations.OutputVolumeSource.writes", qos: .utility)) {
		self.backend = backend
		self.writeQueue = writeQueue
	}

	deinit {
		removeListeners()
	}

	// MARK: Observing

	func observe(_ handler: @escaping (Bool) -> Void) -> AnyCancellable {
		guard backend != nil else {
			return AnyCancellable {}
		}
		let id = nextHandlerID
		nextHandlerID += 1
		muteHandlers[id] = handler
		startIfNeeded()
		return AnyCancellable { [weak self] in
			self?.cancelMute(id)
		}
	}

	func observeVolume(_ handler: @escaping (OutputVolumeState) -> Void) -> AnyCancellable {
		guard backend != nil else {
			return AnyCancellable {}
		}
		let id = nextHandlerID
		nextHandlerID += 1
		volumeHandlers[id] = handler
		if isRunning {
			if volumeToken == nil {
				addVolumeListener()
				refresh()
			}
		} else {
			startIfNeeded()
		}
		return AnyCancellable { [weak self] in
			self?.cancelVolume(id)
		}
	}

	private func startIfNeeded() {
		guard let backend, deviceToken == nil else {
			return
		}
		deviceToken = backend.addDefaultDeviceListener { [weak self] in
			self?.defaultDeviceDidChange()
		}
		listenToDefaultDevice()
	}

	private func cancelMute(_ id: Int) {
		guard muteHandlers.removeValue(forKey: id) != nil else {
			return
		}
		stopIfUnobserved()
	}

	/// The last volume observer removes the volume listener; the mute side keeps running.
	private func cancelVolume(_ id: Int) {
		guard volumeHandlers.removeValue(forKey: id) != nil else {
			return
		}
		if volumeHandlers.isEmpty {
			removeVolumeListener()
		}
		stopIfUnobserved()
	}

	/// The last observer of either kind to go removes every listener.
	private func stopIfUnobserved() {
		if muteHandlers.isEmpty && volumeHandlers.isEmpty {
			removeListeners()
		}
	}

	// MARK: Writing

	func setVolume(_ scalar: Float) {
		guard backend != nil, state.canSetVolume, let device, scalar.isFinite else {
			return
		}
		let value = Float32(min(1, max(0, scalar)))
		writeLock.lock()
		pendingVolume = PendingVolume(device: device, generation: deviceGeneration, value: value)
		scheduleDrainLocked()
		writeLock.unlock()
	}

	func setMuted(_ muted: Bool) {
		guard let backend, state.canMute, let device else {
			return
		}
		let targets = muteWriteElements(of: device, backend: backend)
		guard !targets.isEmpty else {
			return
		}
		writeLock.lock()
		pendingMute = PendingMute(device: device, generation: deviceGeneration, elements: targets, value: muted ? 1 : 0)
		scheduleDrainLocked()
		writeLock.unlock()
	}

	/// Call with `writeLock` held.
	private func scheduleDrainLocked() {
		guard !isDraining else {
			return
		}
		isDraining = true
		writeQueue.async { [self] in
			drainWrites()
		}
	}

	/// On the write queue: mute before volume (so a slide while muted unmutes first),
	/// until nothing waits.
	private func drainWrites() {
		guard let backend else {
			return
		}
		while true {
			writeLock.lock()
			let mute = pendingMute
			let volume = mute == nil ? pendingVolume : nil
			if mute != nil {
				pendingMute = nil
			} else {
				pendingVolume = nil
			}
			let generation = deviceGeneration
			if mute == nil && volume == nil {
				isDraining = false
				writeLock.unlock()
				return
			}
			writeLock.unlock()
			// A device change between this check and the write itself can still let one write
			// reach the old device; harmless (it is the device the user was just changing).
			if let mute, mute.generation == generation {
				mute.elements.forEach { _ = backend.setMute(mute.device, element: $0, mute.value) }
			}
			if let volume, volume.generation == generation {
				_ = backend.setVolume(volume.device, volume.value)
			}
		}
	}

	/// The main mute when it can be set, else every present channel mute when all can be.
	private func muteWriteElements(of device: AudioObjectID, backend: AudioOutputBackend) -> [AudioObjectPropertyElement] {
		if backend.isMuteSettable(device, element: kAudioObjectPropertyElementMain) {
			return [kAudioObjectPropertyElementMain]
		}
		let channels = OutputVolumeSource.channelElements.filter { backend.hasMute(device, element: $0) }
		guard !channels.isEmpty, channels.allSatisfy({ backend.isMuteSettable(device, element: $0) }) else {
			return []
		}
		return channels
	}

	// MARK: Listening

	private func defaultDeviceDidChange() {
		guard isRunning else {
			return
		}
		writeLock.lock()
		deviceGeneration += 1
		pendingVolume = nil
		pendingMute = nil
		writeLock.unlock()
		listenToDefaultDevice()
	}

	private func listenToDefaultDevice() {
		removeMuteListeners()
		removeVolumeListener()
		guard let backend else {
			return
		}
		device = backend.defaultOutputDevice()
		if let device {
			elements = muteElements(of: device)
			muteTokens = elements.compactMap { element in
				backend.addMuteListener(device, element: element) { [weak self] in
					self?.refresh()
				}
			}
		} else {
			elements = []
		}
		if !volumeHandlers.isEmpty {
			addVolumeListener()
		}
		refresh()
	}

	private func addVolumeListener() {
		guard let backend, let device, volumeToken == nil, backend.hasVolume(device) else {
			return
		}
		volumeToken = backend.addVolumeListener(device) { [weak self] in
			self?.refresh()
		}
	}

	private func muteElements(of device: AudioObjectID) -> [AudioObjectPropertyElement] {
		guard let backend else {
			return []
		}
		if backend.hasMute(device, element: kAudioObjectPropertyElementMain) {
			return [kAudioObjectPropertyElementMain]
		}
		return OutputVolumeSource.channelElements.filter { backend.hasMute(device, element: $0) }
	}

	private func refresh() {
		guard isRunning else {
			return
		}
		let next = readState()
		guard next != state else {
			return
		}
		let mutedChanged = next.isMuted != state.isMuted
		state = next
		notify(next, muted: mutedChanged)
	}

	/// Delivers to a snapshot of the observers, skipping any cancelled during delivery.
	/// Mute observers hear only a change of `isMuted`.
	private func notify(_ next: OutputVolumeState, muted mutedChanged: Bool) {
		let deliver = { [weak self] in
			guard let self else {
				return
			}
			for id in self.volumeHandlers.keys.sorted() {
				self.volumeHandlers[id]?(next)
			}
			guard mutedChanged else {
				return
			}
			for id in self.muteHandlers.keys.sorted() {
				self.muteHandlers[id]?(next.isMuted)
			}
		}
		if Thread.isMainThread {
			deliver()
		} else {
			DispatchQueue.main.async(execute: deliver)
		}
	}

	/// Muted only if every mute element present reads 1. No device, no mute property or a
	/// failed read is not muted. A failed volume read is no volume.
	private func readState() -> OutputVolumeState {
		guard let backend, let device else {
			return .noDevice
		}
		let muted = !elements.isEmpty && elements.allSatisfy { backend.mute(device, element: $0) == 1 }
		let canMute = !muteWriteElements(of: device, backend: backend).isEmpty
		let volume = backend.hasVolume(device) ? backend.volume(device).flatMap { raw -> Float? in
			let value = Float(raw)
			return value.isFinite ? min(1, max(0, value)) : nil
		} : nil
		let canSetVolume = volume != nil && backend.isVolumeSettable(device)
		return OutputVolumeState(hasDevice: true, isMuted: muted, canMute: canMute, volume: volume,
								 canSetVolume: canSetVolume, device: device)
	}

	private func removeMuteListeners() {
		muteTokens.forEach { backend?.remove($0) }
		muteTokens = []
	}

	private func removeVolumeListener() {
		if let volumeToken {
			backend?.remove(volumeToken)
		}
		volumeToken = nil
	}

	private func removeListeners() {
		removeMuteListeners()
		removeVolumeListener()
		if let deviceToken {
			backend?.remove(deviceToken)
		}
		deviceToken = nil
		device = nil
		elements = []
	}

}

/// The real audio system. Listener blocks are delivered on the main queue.
final class CoreAudioOutputBackend: AudioOutputBackend {

	/// CoreAudio listeners this process has installed and not removed (main thread only).
	private(set) static var liveListenerCount = 0
	/// Every `AudioObjectSetPropertyData` call (counted on main).
	private(set) static var writeCount = 0

	private static func muteAddress(_ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
		return AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
										  mScope: kAudioDevicePropertyScopeOutput,
										  mElement: element)
	}

	private static let volumeAddress = AudioObjectPropertyAddress(
		mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
		mScope: kAudioDevicePropertyScopeOutput,
		mElement: kAudioObjectPropertyElementMain)

	private static let defaultDeviceAddress = AudioObjectPropertyAddress(
		mSelector: kAudioHardwarePropertyDefaultOutputDevice,
		mScope: kAudioObjectPropertyScopeGlobal,
		mElement: kAudioObjectPropertyElementMain)

	func defaultOutputDevice() -> AudioObjectID? {
		var address = CoreAudioOutputBackend.defaultDeviceAddress
		let system = AudioObjectID(kAudioObjectSystemObject)
		guard AudioObjectHasProperty(system, &address) else {
			return nil
		}
		var device = AudioObjectID(kAudioObjectUnknown)
		var size = UInt32(MemoryLayout<AudioObjectID>.size)
		let status = AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device)
		guard status == noErr, device != kAudioObjectUnknown else {
			return nil
		}
		return device
	}

	func hasMute(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Bool {
		var address = CoreAudioOutputBackend.muteAddress(element)
		return AudioObjectHasProperty(device, &address)
	}

	func mute(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> UInt32? {
		var address = CoreAudioOutputBackend.muteAddress(element)
		guard AudioObjectHasProperty(device, &address) else {
			return nil
		}
		var value: UInt32 = 0
		var size = UInt32(MemoryLayout<UInt32>.size)
		let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
		return status == noErr ? value : nil
	}

	func isMuteSettable(_ device: AudioObjectID, element: AudioObjectPropertyElement) -> Bool {
		return isSettable(device, CoreAudioOutputBackend.muteAddress(element))
	}

	func setMute(_ device: AudioObjectID, element: AudioObjectPropertyElement, _ value: UInt32) -> Bool {
		var address = CoreAudioOutputBackend.muteAddress(element)
		var value = value
		let status = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
		CoreAudioOutputBackend.countWrite()
		return status == noErr
	}

	func hasVolume(_ device: AudioObjectID) -> Bool {
		var address = CoreAudioOutputBackend.volumeAddress
		return AudioObjectHasProperty(device, &address)
	}

	func volume(_ device: AudioObjectID) -> Float32? {
		var address = CoreAudioOutputBackend.volumeAddress
		guard AudioObjectHasProperty(device, &address) else {
			return nil
		}
		var value: Float32 = 0
		var size = UInt32(MemoryLayout<Float32>.size)
		let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
		return status == noErr ? value : nil
	}

	func isVolumeSettable(_ device: AudioObjectID) -> Bool {
		return isSettable(device, CoreAudioOutputBackend.volumeAddress)
	}

	func setVolume(_ device: AudioObjectID, _ value: Float32) -> Bool {
		var address = CoreAudioOutputBackend.volumeAddress
		var value = value
		let status = AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
		CoreAudioOutputBackend.countWrite()
		return status == noErr
	}

	func addMuteListener(_ device: AudioObjectID, element: AudioObjectPropertyElement,
						 _ handler: @escaping () -> Void) -> AudioListenerToken? {
		return add(device, CoreAudioOutputBackend.muteAddress(element), handler)
	}

	func addVolumeListener(_ device: AudioObjectID, _ handler: @escaping () -> Void) -> AudioListenerToken? {
		return add(device, CoreAudioOutputBackend.volumeAddress, handler)
	}

	func addDefaultDeviceListener(_ handler: @escaping () -> Void) -> AudioListenerToken? {
		return add(AudioObjectID(kAudioObjectSystemObject), CoreAudioOutputBackend.defaultDeviceAddress, handler)
	}

	func remove(_ token: AudioListenerToken) {
		guard let block = token.block else {
			return
		}
		var address = AudioObjectPropertyAddress(mSelector: token.selector, mScope: token.scope, mElement: token.element)
		// A device that went away may refuse the removal; the listener is gone either way.
		_ = AudioObjectRemovePropertyListenerBlock(token.object, &address, DispatchQueue.main, block)
		CoreAudioOutputBackend.liveListenerCount -= 1
	}

	private func isSettable(_ device: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
		var address = address
		guard AudioObjectHasProperty(device, &address) else {
			return false
		}
		var settable: DarwinBoolean = false
		let status = AudioObjectIsPropertySettable(device, &address, &settable)
		return status == noErr && settable.boolValue
	}

	private static func countWrite() {
		if Thread.isMainThread {
			writeCount += 1
		} else {
			DispatchQueue.main.async { writeCount += 1 }
		}
	}

	private func add(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress,
					 _ handler: @escaping () -> Void) -> AudioListenerToken? {
		var address = address
		let block: AudioObjectPropertyListenerBlock = { _, _ in
			handler()
		}
		let status = AudioObjectAddPropertyListenerBlock(object, &address, DispatchQueue.main, block)
		guard status == noErr else {
			return nil
		}
		CoreAudioOutputBackend.liveListenerCount += 1
		return AudioListenerToken(object: object, selector: address.mSelector, scope: address.mScope,
								  element: address.mElement, block: block)
	}

}
