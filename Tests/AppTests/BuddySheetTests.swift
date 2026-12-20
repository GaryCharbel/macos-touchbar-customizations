//
//  BuddySheetTests.swift
//  AppTests
//
//  The sprite sheet JSON and atlas bundled in the app (the test host).
//

import XCTest
@testable import TouchbarCustomizations

final class BuddySheetTests: XCTestCase {

	private var bundle: Bundle { Bundle(for: BuddyWidget.self) }

	func testLoadsSixMoods() throws {
		let sheet = try BuddySheet.load(from: bundle)
		XCTAssertEqual(sheet.moods.map(\.name), ["idle", "blink", "music", "muted", "sleep", "happy"])
		XCTAssertEqual(sheet.moods.map(\.name), BuddyMood.allCases.map(\.rawValue))
		XCTAssertEqual(sheet.frameSize.w, 30)
		XCTAssertEqual(sheet.frameSize.h, 15)
		for mood in sheet.moods {
			XCTAssertFalse(mood.frames.isEmpty, mood.name)
			for frame in mood.frames {
				XCTAssertEqual(frame.rect.w, 30, mood.name)
				XCTAssertEqual(frame.rect.h, 15, mood.name)
				XCTAssertGreaterThanOrEqual(frame.rect.x, 0)
				XCTAssertGreaterThanOrEqual(frame.rect.y, 0)
				XCTAssertLessThanOrEqual(frame.rect.x + frame.rect.w, 120, mood.name)
				XCTAssertLessThanOrEqual(frame.rect.y + frame.rect.h, 90, mood.name)
			}
		}
	}

	func testExtraKeysDoNotBreakDecoding() throws {
		let json = """
		{"version": 3, "note": "x", "palette": [{"hex": "#ffffff", "key": "T"}], "image": "a.png",
		 "drawSizePt": {"w": 60, "h": 30}, "interpolation": "none", "units": "px",
		 "frameSize": {"w": 30, "h": 15},
		 "moods": [{"name": "idle", "note": "n", "loop": true,
		            "reduceMotion": {"mood": "idle", "frame": 0},
		            "frames": [{"index": 0, "durationMs": 1200, "rect": {"x": 0, "y": 0, "w": 30, "h": 15}}]}]}
		"""
		let sheet = try JSONDecoder().decode(BuddySheet.self, from: Data(json.utf8))
		XCTAssertEqual(sheet.moods.first?.name, "idle")
		XCTAssertNil(sheet.moods.first?.restFrame)
		XCTAssertNil(sheet.moods.first?.trigger)
	}

	func testMusicIsOneShotWithRestFrame() throws {
		let sheet = try BuddySheet.load(from: bundle)
		let music = try XCTUnwrap(sheet.mood(.music))
		XCTAssertFalse(music.loop)
		XCTAssertEqual(music.restFrame, 3)
		XCTAssertEqual(music.trigger, "trackChange")
		XCTAssertEqual(music.frames.map(\.durationMs), [120, 160, 120, 0])
		XCTAssertEqual(music.reduceMotion.mood, "music")
		XCTAssertEqual(music.reduceMotion.frame, 1)
	}

	func testHappyHasNoTrigger() throws {
		let sheet = try BuddySheet.load(from: bundle)
		let happy = try XCTUnwrap(sheet.mood(.happy))
		XCTAssertNil(happy.trigger)
		XCTAssertNil(happy.restFrame)
		XCTAssertFalse(happy.loop)
	}

	/// Every frame is cropped once into its own 30 x 15 image.
	func testArtCropsEveryFrame() throws {
		let art = try BuddyArt.load(from: bundle)
		for mood in BuddyMood.allCases {
			let spec = try XCTUnwrap(art.sheet.mood(mood))
			for index in spec.frames.indices {
				let image = try XCTUnwrap(art.image(mood, index), "\(mood) \(index)")
				XCTAssertEqual(image.width, 30)
				XCTAssertEqual(image.height, 15)
			}
			XCTAssertNil(art.image(mood, spec.frames.count))
		}
	}

}
