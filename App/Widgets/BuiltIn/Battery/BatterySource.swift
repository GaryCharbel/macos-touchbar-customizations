//
//  BatterySource.swift
//  Touchbar Customizations
//
//  Reads the internal battery through IOKit power sources (local, public API)
//  and pushes changes through a run-loop source: no polling.
//

import Combine
import Foundation
import IOKit.ps

protocol BatteryReading: AnyObject {
	func read() -> BatteryState
	/// `handler` runs on the main thread on each power-source change. Cancelling stops it, on
	/// the main thread, and releases the handler. The handler must capture its owner weakly:
	/// the source keeps it until cancelled.
	func observe(_ handler: @escaping (BatteryState) -> Void) -> AnyCancellable
}

final class BatterySource: BatteryReading {

	static let shared = BatterySource()

	/// Pure parser over `IOPSGetPowerSourceDescription` dictionaries.
	/// Only the internal battery counts (a UPS does not). A state is never charging
	/// while off AC: if IOKit reports charging, the Mac is on AC.
	static func state(from descriptions: [[String: Any]], providingType: String?) -> BatteryState {
		guard let d = descriptions.first(where: { ($0[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType }) else {
			return .none
		}
		let current = d[kIOPSCurrentCapacityKey] as? Int ?? 0
		let maximum = d[kIOPSMaxCapacityKey] as? Int ?? 0
		let percent = maximum > 0 ? min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded()))) : 0
		let charging = d[kIOPSIsChargingKey] as? Bool ?? false
		let source = providingType ?? (d[kIOPSPowerSourceStateKey] as? String)
		let onAC = charging || source == kIOPSACPowerValue
		return BatteryState(hasBattery: true, percent: percent, isCharging: charging, isOnAC: onAC)
	}

	func read() -> BatteryState {
		guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
			  let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
			return .none
		}
		let descriptions: [[String: Any]] = list.compactMap {
			IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any]
		}
		let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
		return Self.state(from: descriptions, providingType: providing)
	}

	private final class Box {
		let source: BatterySource
		let handler: (BatteryState) -> Void
		init(_ source: BatterySource, _ handler: @escaping (BatteryState) -> Void) {
			self.source = source
			self.handler = handler
		}
	}

	func observe(_ handler: @escaping (BatteryState) -> Void) -> AnyCancellable {
		let retained = Unmanaged.passRetained(Box(self, handler))
		let callback: IOPowerSourceCallbackType = { context in
			guard let context else { return }
			let box = Unmanaged<Box>.fromOpaque(context).takeUnretainedValue()
			box.handler(box.source.read())
		}
		guard let runLoopSource = IOPSNotificationCreateRunLoopSource(callback, retained.toOpaque())?.takeRetainedValue() else {
			retained.release()
			return AnyCancellable {}
		}
		CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
		// The box is released exactly once, when the subscription is cancelled or dropped.
		return AnyCancellable {
			CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
			CFRunLoopSourceInvalidate(runLoopSource)
			retained.release()
		}
	}
}
