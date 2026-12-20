//
//  ClockFormatterTests.swift
//  AppTests
//

import XCTest
@testable import TouchbarCustomizations

final class ClockFormatterTests: XCTestCase {

	private var calendar: Calendar {
		var calendar = Calendar(identifier: .gregorian)
		calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
		calendar.locale = Locale(identifier: "en_US_POSIX")
		return calendar
	}

	private func date(_ hour: Int, _ minute: Int, _ second: Int) -> Date {
		let components = DateComponents(year: 2026, month: 12, day: 19, hour: hour, minute: minute, second: second)
		return calendar.date(from: components)!
	}

	private func parts(_ hour: Int, _ minute: Int, _ second: Int, uses24Hour: Bool) -> (main: String, seconds: String) {
		return ClockFormatter.parts(for: date(hour, minute, second), calendar: calendar, uses24Hour: uses24Hour)
	}

	func testTwentyFourHour() {
		let p = parts(20, 28, 2, uses24Hour: true)
		XCTAssertEqual(p.main, "20:28")
		XCTAssertEqual(p.seconds, ":02")
	}

	func testTwentyFourHourPadding() {
		XCTAssertEqual(parts(9, 5, 41, uses24Hour: true).main, "09:05")
		let midnight = parts(0, 0, 0, uses24Hour: true)
		XCTAssertEqual(midnight.main, "00:00")
		XCTAssertEqual(midnight.seconds, ":00")
	}

	func testTwelveHour() {
		let p = parts(20, 28, 2, uses24Hour: false)
		XCTAssertEqual(p.main, "8:28")
		XCTAssertEqual(p.seconds, ":02")
	}

	func testTwelveHourEdges() {
		XCTAssertEqual(parts(0, 5, 0, uses24Hour: false).main, "12:05")
		XCTAssertEqual(parts(12, 30, 0, uses24Hour: false).main, "12:30")
		XCTAssertEqual(parts(13, 0, 0, uses24Hour: false).main, "1:00")
		XCTAssertEqual(parts(13, 0, 59, uses24Hour: false).seconds, ":59")
	}

	func testUses24HourFromTemplate() {
		XCTAssertTrue(ClockFormatter.uses24Hour(dateFormat: "HH"))
		XCTAssertTrue(ClockFormatter.uses24Hour(dateFormat: "H時"))
		XCTAssertTrue(ClockFormatter.uses24Hour(dateFormat: "k"))
		XCTAssertTrue(ClockFormatter.uses24Hour(dateFormat: "HH 'Uhr'"))
		XCTAssertFalse(ClockFormatter.uses24Hour(dateFormat: "h a"))
		XCTAssertFalse(ClockFormatter.uses24Hour(dateFormat: "K a"))
		XCTAssertTrue(ClockFormatter.uses24Hour(locale: Locale(identifier: "en_GB")))
		XCTAssertFalse(ClockFormatter.uses24Hour(locale: Locale(identifier: "en_US")))
	}

}
