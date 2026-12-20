//
//  VolumeStepsTests.swift
//  AppTests
//
//  The Volume widget's 16 steps: level from a volume, volume from a level, the
//  speaker's wave count and the touch mapping (widget coordinates).
//

import XCTest
@testable import TouchbarCustomizations

final class VolumeStepsTests: XCTestCase {

	func testLevelForScalarRounds() {
		XCTAssertEqual(VolumeSteps.count, 16)
		XCTAssertEqual(VolumeSteps.level(for: 0.53), 8)
		XCTAssertEqual(VolumeSteps.level(for: 0.97), 16)
		XCTAssertEqual(VolumeSteps.level(for: 0.01), 0)
		XCTAssertEqual(VolumeSteps.level(for: 1.2), 16)
		XCTAssertEqual(VolumeSteps.level(for: -1), 0)
		XCTAssertEqual(VolumeSteps.level(for: .nan), 0)
	}

	func testScalarForLevel() {
		XCTAssertEqual(VolumeSteps.scalar(for: 8), 0.5)
		XCTAssertEqual(VolumeSteps.scalar(for: 16), 1)
		XCTAssertEqual(VolumeSteps.scalar(for: 0), 0)
	}

	func testWavesForLevel() {
		XCTAssertEqual(VolumeSteps.waves(for: 0), 0)
		XCTAssertEqual(VolumeSteps.waves(for: 1), 1)
		XCTAssertEqual(VolumeSteps.waves(for: 5), 1)
		XCTAssertEqual(VolumeSteps.waves(for: 6), 2)
		XCTAssertEqual(VolumeSteps.waves(for: 10), 2)
		XCTAssertEqual(VolumeSteps.waves(for: 11), 3)
		XCTAssertEqual(VolumeSteps.waves(for: 16), 3)
	}

	func testLevelAtXMapsEdges() {
		XCTAssertEqual(VolumeSteps.barStart, 30)
		XCTAssertEqual(VolumeSteps.level(atX: 20, barWidth: 94), 0)
		XCTAssertEqual(VolumeSteps.level(atX: 30, barWidth: 94), 0)
		XCTAssertEqual(VolumeSteps.level(atX: 77, barWidth: 94), 8)
		XCTAssertEqual(VolumeSteps.level(atX: 124, barWidth: 94), 16)
		XCTAssertEqual(VolumeSteps.level(atX: 200, barWidth: 94), 16)
	}

	func testStyleWidths() {
		XCTAssertEqual(VolumeStyle.wide.width, 124)
		XCTAssertEqual(VolumeStyle.wide.barWidth, 94)
		XCTAssertEqual(VolumeStyle.narrow.width, 92)
		XCTAssertEqual(VolumeStyle.narrow.barWidth, 62)
		XCTAssertEqual(VolumeStyle.glyphOnly.width, 22)
	}

	/// The art's bit arrays: 11 x 7, the speaker body equal to the muted glyph's.
	func testGlyphsMatchTheArt() {
		for rows in VolumeGlyphs.speakers {
			XCTAssertEqual(rows.count, 7)
			XCTAssertTrue(rows.allSatisfy { $0.count == 11 })
			for (row, mute) in zip(rows, NowPlayingGlyphs.mute) {
				XCTAssertEqual(row.prefix(4), mute.prefix(4))
			}
		}
		XCTAssertEqual(VolumeGlyphs.speakers.count, 4)
		XCTAssertEqual(VolumeGlyphs.speaker(waves: 3)[0], "...#.....#.")
	}

}
