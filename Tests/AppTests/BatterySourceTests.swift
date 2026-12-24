//
//  BatterySourceTests.swift
//  Touchbar Customizations
//

import IOKit.ps
import XCTest
@testable import TouchbarCustomizations

final class BatterySourceTests: XCTestCase {

	private func description(type: String = kIOPSInternalBatteryType, current: Int?, max: Int?,
							 charging: Bool, state: String) -> [String: Any] {
		var d: [String: Any] = [
			kIOPSTypeKey: type,
			kIOPSIsChargingKey: charging,
			kIOPSPowerSourceStateKey: state
		]
		if let current { d[kIOPSCurrentCapacityKey] = current }
		if let max { d[kIOPSMaxCapacityKey] = max }
		return d
	}

	func testInternalBatteryOnBattery() {
		let d = description(current: 64, max: 100, charging: false, state: kIOPSBatteryPowerValue)
		XCTAssertEqual(BatterySource.state(from: [d], providingType: kIOPSBatteryPowerValue),
					   BatteryState(hasBattery: true, percent: 64, isCharging: false, isOnAC: false))
	}

	func testChargingOnAC() {
		let d = description(current: 40, max: 100, charging: true, state: kIOPSACPowerValue)
		XCTAssertEqual(BatterySource.state(from: [d], providingType: kIOPSACPowerValue),
					   BatteryState(hasBattery: true, percent: 40, isCharging: true, isOnAC: true))
	}

	func testMaxCapacityNotHundred() {
		let d = description(current: 30, max: 60, charging: false, state: kIOPSBatteryPowerValue)
		XCTAssertEqual(BatterySource.state(from: [d], providingType: kIOPSBatteryPowerValue).percent, 50)
	}

	func testClampsAndBadMax() {
		let over = description(current: 120, max: 100, charging: false, state: kIOPSACPowerValue)
		XCTAssertEqual(BatterySource.state(from: [over], providingType: kIOPSACPowerValue).percent, 100)
		for max in [0, nil] as [Int?] {
			let d = description(current: 50, max: max, charging: false, state: kIOPSBatteryPowerValue)
			let s = BatterySource.state(from: [d], providingType: kIOPSBatteryPowerValue)
			XCTAssertEqual(s.percent, 0)
			XCTAssertTrue(s.hasBattery)
		}
	}

	func testNoInternalBattery() {
		XCTAssertEqual(BatterySource.state(from: [], providingType: kIOPSACPowerValue), .none)
		let ups = description(type: "UPS", current: 90, max: 100, charging: false, state: kIOPSACPowerValue)
		XCTAssertEqual(BatterySource.state(from: [ups], providingType: kIOPSACPowerValue), .none)
	}

	func testChargingImpliesOnAC() {
		let d = description(current: 40, max: 100, charging: true, state: kIOPSBatteryPowerValue)
		let s = BatterySource.state(from: [d], providingType: kIOPSBatteryPowerValue)
		XCTAssertTrue(s.isCharging)
		XCTAssertTrue(s.isOnAC)
	}

	func testReadDoesNotTrap() {
		_ = BatterySource.shared.read()
	}

	func testObserveCancelIsClean() {
		let token = BatterySource.shared.observe { _ in }
		token.cancel()
		token.cancel()
	}
}
