//
//  BatteryLookTests.swift
//  Touchbar Customizations
//

import XCTest
@testable import TouchbarCustomizations

final class BatteryLookTests: XCTestCase {

	private func onBattery(_ percent: Int) -> BatteryState {
		BatteryState(hasBattery: true, percent: percent, isCharging: false, isOnAC: false)
	}

	func testThresholdsOnBattery() {
		XCTAssertEqual(BatteryLook.make(onBattery(21), reduceMotion: false).tone, .normal)
		XCTAssertEqual(BatteryLook.make(onBattery(20), reduceMotion: false).tone, .low)
		XCTAssertEqual(BatteryLook.make(onBattery(11), reduceMotion: false).tone, .low)
		let ten = BatteryLook.make(onBattery(10), reduceMotion: false)
		XCTAssertEqual(ten.tone, .critical)
		XCTAssertTrue(ten.blinks)
		XCTAssertEqual(BatteryLook.make(onBattery(0), reduceMotion: false).tone, .critical)
	}

	func testCriticalWithReduceMotionDoesNotBlink() {
		let look = BatteryLook.make(onBattery(7), reduceMotion: true)
		XCTAssertEqual(look.tone, .critical)
		XCTAssertFalse(look.blinks)
	}

	func testNoWarningOnAC() {
		let s = BatteryState(hasBattery: true, percent: 5, isCharging: true, isOnAC: true)
		let look = BatteryLook.make(s, reduceMotion: false)
		XCTAssertEqual(look.tone, .normal)
		XCTAssertEqual(look.bolt, .charging)
		XCTAssertFalse(look.blinks)
	}

	func testFullOnACNotChargingIsPlugged() {
		let s = BatteryState(hasBattery: true, percent: 100, isCharging: false, isOnAC: true)
		let look = BatteryLook.make(s, reduceMotion: false)
		XCTAssertEqual(look.tone, .normal)
		XCTAssertEqual(look.bolt, .plugged)
	}

	func testAccessibilityValue() {
		XCTAssertEqual(BatteryLook.accessibilityValue(onBattery(64)), "Battery 64 percent")
		let charging = BatteryState(hasBattery: true, percent: 64, isCharging: true, isOnAC: true)
		XCTAssertEqual(BatteryLook.accessibilityValue(charging), "Battery 64 percent, charging")
		XCTAssertEqual(BatteryLook.accessibilityValue(onBattery(15)), "Battery 15 percent, low")
		XCTAssertEqual(BatteryLook.accessibilityValue(.none), "No battery")
		XCTAssertEqual(BatteryLook.accessibilityValue(onBattery(10)), "Battery 10 percent, low")
		XCTAssertEqual(BatteryLook.make(onBattery(64), reduceMotion: false).bolt, .none)
	}
}
