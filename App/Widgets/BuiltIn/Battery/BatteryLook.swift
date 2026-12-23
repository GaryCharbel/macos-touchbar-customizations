//
//  BatteryLook.swift
//  Touchbar Customizations
//
//  How a battery state looks: the tone (red only when low or critical, and only
//  off the charger), the bolt, and whether the cell blinks.
//

import Foundation

enum BatteryTone: Equatable { case normal, low, critical }
enum BatteryBolt: Equatable { case none, charging, plugged }

struct BatteryLook: Equatable {
	let tone: BatteryTone
	let bolt: BatteryBolt
	let blinks: Bool

	static func make(_ s: BatteryState, reduceMotion: Bool) -> BatteryLook {
		let tone: BatteryTone
		if s.isOnAC {
			tone = .normal
		} else if s.percent <= 10 {
			tone = .critical
		} else if s.percent <= 20 {
			tone = .low
		} else {
			tone = .normal
		}
		let bolt: BatteryBolt = s.isCharging ? .charging : (s.isOnAC ? .plugged : .none)
		return BatteryLook(tone: tone, bolt: bolt, blinks: tone == .critical && !reduceMotion)
	}

	static func accessibilityValue(_ s: BatteryState) -> String {
		guard s.hasBattery else { return "No battery" }
		var text = "Battery \(s.percent) percent"
		if s.isCharging {
			text += ", charging"
		} else if make(s, reduceMotion: true).tone != .normal {
			text += ", low"
		}
		return text
	}
}
