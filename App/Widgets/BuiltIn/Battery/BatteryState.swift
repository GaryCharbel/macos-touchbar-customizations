//
//  BatteryState.swift
//  Touchbar Customizations
//
//  What the battery is doing right now, as plain values.
//

import Foundation

struct BatteryState: Equatable {
	var hasBattery: Bool
	var percent: Int
	var isCharging: Bool
	var isOnAC: Bool

	/// A Mac with no battery (a desktop).
	static let none = BatteryState(hasBattery: false, percent: 0, isCharging: false, isOnAC: true)
}
