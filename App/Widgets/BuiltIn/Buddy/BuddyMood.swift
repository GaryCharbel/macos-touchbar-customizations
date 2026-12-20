//
//  BuddyMood.swift
//  Touchbar Customizations
//
//  The buddy's moods, in the sprite sheet's row order.
//

import Foundation

enum BuddyMood: String, CaseIterable {
	case idle, blink, music, muted, sleep, happy

	/// The name used in the accessibility label. Blink is an overlay on idle, never a mood of its own.
	var spokenName: String {
		return self == .blink ? BuddyMood.idle.rawValue : rawValue
	}
}
