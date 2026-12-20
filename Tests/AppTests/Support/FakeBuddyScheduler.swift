//
//  FakeBuddyScheduler.swift
//  AppTests
//
//  Virtual time for the buddy: blocks run only when a test advances the clock,
//  so nothing waits for real milliseconds.
//

import Combine
import Foundation
@testable import TouchbarCustomizations

final class FakeBuddyScheduler: BuddyScheduling {

	private struct Item {
		let id: Int
		let fireAt: Int
		let block: () -> Void
	}

	/// Virtual time in milliseconds.
	private(set) var nowMs = 0
	/// What `random(in:)` returns, clamped to the range asked for.
	var randomValue = 5000
	private(set) var randomRanges: [ClosedRange<Int>] = []
	/// Every delay ever asked for, in order.
	private(set) var requestedDelays: [Int] = []

	private var items: [Item] = []
	private var nextID = 0

	/// Blocks scheduled and not yet run or cancelled.
	var pendingCount: Int { items.count }
	var pendingDelays: [Int] { items.map { $0.fireAt - nowMs } }

	func after(_ ms: Int, _ block: @escaping () -> Void) -> Cancellable {
		let id = nextID
		nextID += 1
		requestedDelays.append(ms)
		items.append(Item(id: id, fireAt: nowMs + ms, block: block))
		return AnyCancellable { [weak self] in
			self?.items.removeAll { $0.id == id }
		}
	}

	func now() -> TimeInterval {
		return TimeInterval(nowMs) / 1000
	}

	func random(in range: ClosedRange<Int>) -> Int {
		randomRanges.append(range)
		return min(max(randomValue, range.lowerBound), range.upperBound)
	}

	func advance(by ms: Int) {
		advance(to: nowMs + ms)
	}

	/// Runs every block due by `time`, earliest first (ties in scheduling order).
	func advance(to time: Int) {
		while let next = items.filter({ $0.fireAt <= time })
			.min(by: { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }) {
			items.removeAll { $0.id == next.id }
			nowMs = next.fireAt
			next.block()
		}
		nowMs = time
	}

}
