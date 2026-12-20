//
//  VolumeChangeHighlight.swift
//  Touchbar Customizations
//
//  Red only while the volume changes: from the start of a drag until 1 s after it
//  ends, and for 1 s after a change from elsewhere. Each change restarts the tail.
//  One one-shot timer, only during the tail; nothing runs while idle.
//

import Combine
import Foundation

final class VolumeChangeHighlight {

	private(set) var isRed = false {
		didSet {
			if isRed != oldValue {
				onChange?(isRed)
			}
		}
	}
	var onChange: ((Bool) -> Void)?

	private let scheduler: BuddyScheduling
	private let tailMs: Int
	private var isDragging = false
	private var tail: Cancellable?

	init(scheduler: BuddyScheduling, tailMs: Int = 1000) {
		self.scheduler = scheduler
		self.tailMs = tailMs
	}

	deinit {
		tail?.cancel()
	}

	func dragBegan() {
		isDragging = true
		tail?.cancel()
		tail = nil
		isRed = true
	}

	func dragEnded() {
		guard isDragging else {
			return
		}
		isDragging = false
		startTail()
	}

	/// A change from elsewhere; during a drag the finger's red already shows.
	func valueChanged() {
		guard !isDragging else {
			return
		}
		isRed = true
		startTail()
	}

	func cancel() {
		isDragging = false
		tail?.cancel()
		tail = nil
		isRed = false
	}

	private func startTail() {
		tail?.cancel()
		tail = scheduler.after(tailMs) { [weak self] in
			self?.tail = nil
			self?.isRed = false
		}
	}

}
