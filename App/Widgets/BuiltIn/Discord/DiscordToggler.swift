//
//  DiscordToggler.swift
//  Touchbar Customizations
//
//  Mutes, unmutes, deafens and undeafens Discord by one AXPress on Discord's own
//  Touch Bar button, the method the spike proved (2026-12-19: about 110 ms with
//  Discord in the background, and Discord stays there). One tap, one press; no
//  restore, no keystrokes, no Shortcuts. The toggle is real: others hear it.
//

import Foundation

protocol DiscordToggling {
	func toggle(_ kind: DiscordButtonKind)
}

/// Main thread only; the press itself runs on `pressQueue`.
final class DiscordToggler: DiscordToggling {

	enum Method {
		/// AXPress on the button Discord shows on the Touch Bar.
		case axPress
	}

	/// At most one press per kind in this many seconds.
	static let debounceInterval: TimeInterval = 0.3

	private let row: DiscordFunctionRow
	private let reader: AXReading
	private let method: Method
	private let clock: () -> TimeInterval
	private let pressQueue: DispatchQueue?
	private var lastPress: [DiscordButtonKind: TimeInterval] = [:]

	/// `pressQueue` nil presses synchronously (tests); otherwise the press runs there, so
	/// a slow Discord never stalls the main thread (the AX call times out on its own).
	init(row: DiscordFunctionRow, reader: AXReading, method: Method, clock: @escaping () -> TimeInterval,
		 pressQueue: DispatchQueue? = DispatchQueue(label: "com.garycharbel.touchbar-customizations.discord-press",
													qos: .userInitiated)) {
		self.row = row
		self.reader = reader
		self.method = method
		self.clock = clock
		self.pressQueue = pressQueue
	}

	/// Presses `kind`'s button once, and only when Discord is in a call, that button's
	/// state is known, exactly one button carries one of its two labels, and no press of
	/// the same kind ran in the last 300 ms. Never changes `row.state`: the next re-read
	/// confirms the flip.
	func toggle(_ kind: DiscordButtonKind) {
		let state = row.state
		guard state.inCall, isKnown(kind, in: state),
			  let button = row.button(kind), kind.labels.contains(button.description) else {
			return
		}
		let now = clock()
		if let last = lastPress[kind], now - last < Self.debounceInterval {
			return
		}
		lastPress[kind] = now
		switch method {
		case .axPress:
			let reader = self.reader
			guard let pressQueue else {
				_ = reader.press(button)
				return
			}
			pressQueue.async {
				_ = reader.press(button)
			}
		}
	}

	private func isKnown(_ kind: DiscordButtonKind, in state: DiscordVoiceState) -> Bool {
		switch kind {
		case .mute:
			return state.mic != .unknown
		case .deafen:
			return state.sound != .unknown
		}
	}

}
