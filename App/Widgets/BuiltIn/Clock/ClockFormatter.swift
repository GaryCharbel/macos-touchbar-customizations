//
//  ClockFormatter.swift
//  Touchbar Customizations
//
//  The clock's two strings, built by hand from date components: no formatter per tick.
//

import Foundation

enum ClockFormatter {

	/// `("20:28", ":02")`; in 12-hour time `("8:28", ":02")`, with no AM/PM.
	static func parts(for date: Date, calendar: Calendar, uses24Hour: Bool) -> (main: String, seconds: String) {
		let components = calendar.dateComponents([.hour, .minute, .second], from: date)
		let hour = components.hour ?? 0, minute = components.minute ?? 0, second = components.second ?? 0
		let hours: String
		if uses24Hour {
			hours = twoDigits(hour)
		} else {
			let h12 = hour % 12
			hours = String(h12 == 0 ? 12 : h12)
		}
		return (hours + ":" + twoDigits(minute), ":" + twoDigits(second))
	}

	/// True when a localised hour format uses a 24-hour field (`H` 0-23 or `k` 1-24).
	/// `a` is not a reliable test: some 12-hour formats spell the period differently.
	static func uses24Hour(dateFormat: String) -> Bool {
		return dateFormat.contains("H") || dateFormat.contains("k")
	}

	/// The system setting, read from the locale's preferred hour format.
	static func uses24Hour(locale: Locale = .autoupdatingCurrent) -> Bool {
		let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
		return uses24Hour(dateFormat: format)
	}

	private static func twoDigits(_ value: Int) -> String {
		return value < 10 ? "0" + String(value) : String(value)
	}

}
