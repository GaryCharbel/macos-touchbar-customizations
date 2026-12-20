//
//  VolumeGlyphs.swift
//  Touchbar Customizations
//
//  The speaker with 0 to 3 sound waves, 11 x 7 font pixels at 2 pt per pixel
//  (22 x 14 pt), so the cell never changes width. The bit arrays are the approved
//  art, copied as drawn. The speaker body is the same set of bits as
//  `NowPlayingGlyphs.mute`, which is the muted glyph here too (reused, not copied).
//

import AppKit

enum VolumeGlyphs {

	/// The glyph cell: 22 x 14 pt.
	static let cellWidth: CGFloat = 22
	static let cellHeight: CGFloat = 14

	static let spk0 = [
		"...#.......",
		"..##.......",
		"###........",
		"###........",
		"###........",
		"..##.......",
		"...#......."
	]
	static let spk1 = [
		"...#.......",
		"..##.......",
		"###..#.....",
		"###..#.....",
		"###..#.....",
		"..##.......",
		"...#......."
	]
	static let spk2 = [
		"...#.......",
		"..##...#...",
		"###..#..#..",
		"###..#..#..",
		"###..#..#..",
		"..##...#...",
		"...#......."
	]
	static let spk3 = [
		"...#.....#.",
		"..##...#..#",
		"###..#..#.#",
		"###..#..#.#",
		"###..#..#.#",
		"..##...#..#",
		"...#.....#."
	]

	/// `SPK0` ... `SPK3`, by wave count.
	static let speakers = [spk0, spk1, spk2, spk3]

	/// The speaker for 0...3 waves (clamped).
	static func speaker(waves: Int) -> [String] {
		return speakers[min(3, max(0, waves))]
	}

}
