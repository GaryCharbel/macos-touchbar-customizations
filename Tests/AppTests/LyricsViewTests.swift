//
//  LyricsViewTests.swift
//  Touchbar Customizations
//

import AppKit
import XCTest
@testable import TouchbarCustomizations

final class LyricsViewTests: XCTestCase {

	// Made-up lines only.
	private let english = Lyrics(lines: [
		LyricLine(time: 5, text: "the kettle sings at dawn"),
		LyricLine(time: 10, text: "a paper boat sails by"),
		LyricLine(time: 20, text: ""),
		LyricLine(time: 30, text: String(repeating: "la di da ", count: 20))
	])
	private let arabic = Lyrics(lines: [
		LyricLine(time: 5, text: "مرحبا يا صديقي"),
		LyricLine(time: 10, text: "القمر فوق البحر")
	])

	/// For the previews: a longer made-up line.
	private let polishArabic = Lyrics(lines: [
		LyricLine(time: 5, text: "القمر فوق البحر"),
		LyricLine(time: 10, text: "مرحبا يا صديقي العزيز")
	])

	private var scheduler: FakeBuddyScheduler!
	private var activity: RowActivity!

	override func setUp() {
		super.setUp()
		scheduler = FakeBuddyScheduler()
		activity = RowActivity(notificationCenter: NotificationCenter())
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
	}

	private func makeView(_ lyrics: Lyrics, reduceMotion: Bool) -> LyricsView {
		let view = LyricsView(lyrics: lyrics, width: 1085, scheduler: scheduler, activity: activity, reduceMotion: reduceMotion)
		view.start()
		return view
	}

	private func animationKeys(in layer: CALayer) -> [String] {
		return (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap { animationKeys(in: $0) }
	}

	func testReduceMotionSwapsWithoutAnimation() throws {
		let view = makeView(english, reduceMotion: true)
		view.show(lineIndex: 0)
		view.show(lineIndex: 1)
		let root = try XCTUnwrap(view.layer)
		XCTAssertEqual(animationKeys(in: root), [])
		XCTAssertNotNil(view.currentLineLayer)
		XCTAssertNotNil(view.previousLineLayer)
		// The buddy stands still and there are no notes.
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertTrue(view.noteLayers.allSatisfy(\.isHidden))
	}

	func testMotionBouncesInFromTheRight() throws {
		let view = makeView(english, reduceMotion: false)
		view.show(lineIndex: 0)
		let line = try XCTUnwrap(view.currentLineLayer)
		let entry = try XCTUnwrap(line.animation(forKey: LyricsView.entryKey) as? CABasicAnimation)
		XCTAssertGreaterThan(try XCTUnwrap(entry.fromValue as? CGFloat), line.position.x)
		// The buddy bobs at 500 ms, and the notes rise.
		XCTAssertEqual(scheduler.pendingDelays, [LyricsView.bobMs])
		XCTAssertTrue(view.noteLayers.allSatisfy { !$0.isHidden && $0.animation(forKey: LyricsView.riseKey) != nil })
	}

	func testRTLMirrorsEntry() throws {
		let view = makeView(arabic, reduceMotion: false)
		view.show(lineIndex: 0)
		let line = try XCTUnwrap(view.currentLineLayer)
		let entry = try XCTUnwrap(line.animation(forKey: LyricsView.entryKey) as? CABasicAnimation)
		XCTAssertEqual(entry.keyPath, "position.x")
		XCTAssertLessThan(try XCTUnwrap(entry.fromValue as? CGFloat), line.position.x)
	}

	func testAccessibilityValueIsCurrentLine() {
		let view = makeView(english, reduceMotion: true)
		XCTAssertEqual(view.accessibilityLabel(), "Lyrics")
		view.show(lineIndex: 1)
		XCTAssertEqual(view.accessibilityValue() as? String, "a paper boat sails by")
		view.show(lineIndex: 2)
		XCTAssertNil(view.accessibilityValue())
		view.show(lineIndex: nil)
		XCTAssertNil(view.accessibilityValue())
		XCTAssertEqual(view.closeButton.accessibilityLabel(), "Close lyrics")
	}

	/// One rect (in view points) per opaque pixel of `image`, drawn into `frame`.
	private func opaquePixelRects(_ image: CGImage, in frame: CGRect) throws -> [CGRect] {
		let width = image.width, height = image.height
		var bytes = [UInt8](repeating: 0, count: width * height * 4)
		let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8,
			bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
			bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
		context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
		let sx = frame.width / CGFloat(width), sy = frame.height / CGFloat(height)
		var rects: [CGRect] = []
		// Row 0 of the buffer is the image's top row.
		for row in 0..<height {
			for column in 0..<width where bytes[(row * width + column) * 4 + 3] > 0 {
				rects.append(CGRect(x: frame.minX + CGFloat(column) * sx, y: frame.maxY - CGFloat(row + 1) * sy,
									width: sx, height: sy))
			}
		}
		return rects
	}

	func testLayoutMatchesTheMock() throws {
		let view = makeView(english, reduceMotion: true)
		XCTAssertEqual(view.frame.size, NSSize(width: 1085, height: 30))
		XCTAssertEqual(view.closeButton.frame, NSRect(x: 0, y: 0, width: 40, height: 30))
		XCTAssertEqual(view.buddyLayer.frame, NSRect(x: 48, y: 0, width: 60, height: 30))
		XCTAssertEqual(view.noteLayers.map(\.frame.origin), LyricsView.noteOrigins)
		// The notes are clear of the buddy: no note touches an opaque sprite pixel in any
		// `.music` frame (crown, head, or the sprite's own note).
		let art = try XCTUnwrap(BuddyArt.shared)
		var checked = 0
		for frame in 0..<(art.sheet.mood(.music)?.frames.count ?? 0) {
			for pixel in try opaquePixelRects(try XCTUnwrap(art.image(.music, frame)), in: view.buddyLayer.frame) {
				for note in view.noteLayers {
					XCTAssertFalse(note.frame.intersection(pixel).width > 0 && note.frame.intersection(pixel).height > 0,
								   "note at \(note.frame.origin) overlaps the buddy (frame \(frame), pixel \(pixel))")
				}
				checked += 1
			}
		}
		XCTAssertGreaterThan(checked, 100)
		// Inside the bar at rest (the rise is checked in `testNothingReachesTheBarEdges`).
		for note in view.noteLayers {
			XCTAssertGreaterThanOrEqual(note.frame.minY, 0)
			XCTAssertLessThanOrEqual(note.frame.maxY, 30)
			XCTAssertLessThan(note.frame.maxX + 8, LyricsView.lineStart + 0.5, "notes clear of the previous line")
		}
		view.show(lineIndex: 1)
		let current = try XCTUnwrap(view.currentLineLayer)
		let previous = try XCTUnwrap(view.previousLineLayer)
		XCTAssertEqual(current.frame.maxX, 1077)
		XCTAssertEqual(current.frame.midY, 15)
		XCTAssertEqual(previous.frame.minX, LyricsView.lineStart)
		XCTAssertLessThan(previous.frame.maxX + 16, current.frame.minX + 0.5)
	}

	/// The opaque rows of `image` drawn into `frame`, as (bottom, top) in view points; nil if empty.
	private func inkSpan(_ image: CGImage, in frame: CGRect) throws -> (bottom: CGFloat, top: CGFloat)? {
		let rects = try opaquePixelRects(image, in: frame)
		guard let bottom = rects.map(\.minY).min(), let top = rects.map(\.maxY).max() else {
			return nil
		}
		return (bottom, top)
	}

	/// Gary's glass test: the crown and the notes were cut off at the top. At every extreme of
	/// every animation (each bob frame where it sits, the reduce-motion frame, each note at
	/// rest and at the top of its rise) everything stays inside the bar, at least 1 pt clear
	/// of the top edge.
	func testNothingReachesTheBarEdges() throws {
		let art = try XCTUnwrap(BuddyArt.shared)
		let view = makeView(english, reduceMotion: false)
		var spans: [(String, CGFloat, CGFloat)] = []
		for step in 0..<4 {
			let image = try XCTUnwrap(art.image(.music, view.bobFrame))
			let span = try XCTUnwrap(try inkSpan(image, in: view.buddyLayer.frame))
			spans.append(("buddy frame \(view.bobFrame), step \(step)", span.bottom, span.top))
			scheduler.advance(by: LyricsView.bobMs)
		}
		for note in view.noteLayers {
			let rise = try XCTUnwrap(note.animation(forKey: LyricsView.riseKey) as? CAAnimationGroup)
			let move = try XCTUnwrap(rise.animations?.compactMap { $0 as? CABasicAnimation }
				.first { $0.keyPath == "position.y" })
			let from = try XCTUnwrap(move.fromValue as? CGFloat), to = try XCTUnwrap(move.toValue as? CGFloat)
			let half = note.frame.height / 2
			spans.append(("note at rest", from - half, from + half))
			spans.append(("note at the top of its rise", to - half, to + half))
		}
		let still = makeView(english, reduceMotion: true)
		let image = try XCTUnwrap(art.image(.music, still.bobFrame))
		let span = try XCTUnwrap(try inkSpan(image, in: still.buddyLayer.frame))
		spans.append(("buddy with Reduce Motion", span.bottom, span.top))
		for (name, bottom, top) in spans {
			XCTAssertGreaterThanOrEqual(bottom, 0, name)
			XCTAssertLessThanOrEqual(top, LyricsView.height - 1, name)
		}
	}

	func testArabicLineIsCentredVertically() throws {
		let view = makeView(arabic, reduceMotion: true)
		view.show(lineIndex: 0)
		let line = try XCTUnwrap(view.currentLineLayer)
		XCTAssertGreaterThan(line.frame.height, 15)
		XCTAssertEqual(line.frame.midY, 15, accuracy: 0.5)
		XCTAssertEqual(line.frame.maxX, 1077)
	}

	func testInstrumentalGapShowsNoLines() {
		let view = makeView(english, reduceMotion: true)
		view.show(lineIndex: 1)
		view.show(lineIndex: 2)
		XCTAssertNil(view.currentLineLayer)
		XCTAssertNil(view.previousLineLayer)
	}

	func testLongLineScrollsAndHidesPrevious() throws {
		let view = makeView(english, reduceMotion: false)
		view.show(lineIndex: 3)
		let line = try XCTUnwrap(view.currentLineLayer)
		XCTAssertNotNil(line.animation(forKey: LyricsView.scrollKey))
		XCTAssertNil(view.previousLineLayer)
		// Clipped to the space after the buddy.
		let clip = try XCTUnwrap(line.superlayer)
		XCTAssertTrue(clip.masksToBounds)
		XCTAssertEqual(clip.frame.minX, LyricsView.lineStart)
		XCTAssertEqual(clip.frame.maxX, 1077)
	}

	func testPauseFreezesEverything() throws {
		let view = makeView(english, reduceMotion: false)
		view.show(lineIndex: 0)
		view.setPaused(true)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertEqual(try XCTUnwrap(view.contentLayer.speed), 0)
		view.setPaused(false)
		XCTAssertEqual(view.contentLayer.speed, 1)
		XCTAssertEqual(scheduler.pendingDelays, [LyricsView.bobMs])
	}

	/// Frozen (paused music or an inactive row), a new line swaps in at once: animations
	/// added under a frozen layer never run, so the line would stay invisible.
	func testFrozenViewSwapsLinesWithoutAnimation() throws {
		let view = makeView(english, reduceMotion: false)
		view.show(lineIndex: 0)
		let old = try XCTUnwrap(view.currentLineLayer)
		view.setPaused(true)
		view.show(lineIndex: 1)
		let current = try XCTUnwrap(view.currentLineLayer)
		let previous = try XCTUnwrap(view.previousLineLayer)
		for layer in [current, previous] {
			XCTAssertEqual(layer.animationKeys() ?? [], [])
			XCTAssertEqual(layer.opacity, 1)
		}
		XCTAssertNil(old.superlayer, "the old line is removed, not left fading")
		XCTAssertEqual(current.frame.maxX, 1077)

		// Same on an inactive row.
		view.setPaused(false)
		activity.update(rowVisible: false, locked: false, screensAsleep: false, touchBarAvailable: true)
		let before = try XCTUnwrap(view.currentLineLayer)
		view.show(lineIndex: 0)
		XCTAssertNil(before.superlayer)
		XCTAssertEqual(view.currentLineLayer?.animationKeys() ?? [], [])
	}

	func testInactiveRowFreezesAndStopCancels() {
		let view = makeView(english, reduceMotion: false)
		XCTAssertEqual(scheduler.pendingCount, 1)
		activity.update(rowVisible: false, locked: false, screensAsleep: false, touchBarAvailable: true)
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertEqual(view.contentLayer.speed, 0)
		activity.update(rowVisible: true, locked: false, screensAsleep: false, touchBarAvailable: true)
		XCTAssertEqual(scheduler.pendingCount, 1)
		view.stop()
		XCTAssertEqual(scheduler.pendingCount, 0)
		XCTAssertTrue(view.noteLayers.allSatisfy { $0.animationKeys() == nil })
	}

	func testBobAlternatesMusicFrames() {
		let view = makeView(english, reduceMotion: false)
		let first = view.bobFrame
		scheduler.advance(by: LyricsView.bobMs)
		XCTAssertNotEqual(view.bobFrame, first)
		scheduler.advance(by: LyricsView.bobMs)
		XCTAssertEqual(view.bobFrame, first)
	}

	/// Renders the real view (still frames) at 2x, like the mock in `LyricsDrawingTests`.
	func testWritesViewPreviewsWhenAsked() throws {
		guard let dir = ProcessInfo.processInfo.environment["LYRICS_PREVIEW_DIR"] else {
			throw XCTSkip("Set TEST_RUNNER_LYRICS_PREVIEW_DIR to write previews")
		}
		try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
		for (name, lyrics, index) in [("lyrics-view-real-ltr", english, 1), ("lyrics-view-real-rtl", arabic, 1),
									  ("lyrics-view-real-long", english, 3), ("polish-lyrics-ar", polishArabic, 1),
									  ("polish-lyrics-en", english, 1)] {
			// Motion on, so the notes show; rendering draws the layers where they land.
			let view = makeView(lyrics, reduceMotion: false)
			view.show(lineIndex: index)
			let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2170, pixelsHigh: 60,
				bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB,
				bitmapFormat: [], bytesPerRow: 0, bitsPerPixel: 0))
			rep.size = NSSize(width: 1085, height: 30)
			let ctx = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
			// The context already maps the rep's 1085 x 30 pt size onto its 2x pixels.
			ctx.cgContext.setFillColor(NSColor.black.cgColor)
			ctx.cgContext.fill(CGRect(x: 0, y: 0, width: 1085, height: 30))
			ctx.cgContext.interpolationQuality = .none
			view.contentLayer.render(in: ctx.cgContext)
			// The cross button is a view, not a layer of the content: drawn where it sits.
			NSGraphicsContext.saveGraphicsState()
			NSGraphicsContext.current = ctx
			let cross = try XCTUnwrap(view.closeButton.image)
			cross.draw(in: NSRect(x: 20 - cross.size.width / 2, y: (30 - cross.size.height) / 2,
								  width: cross.size.width, height: cross.size.height))
			NSGraphicsContext.restoreGraphicsState()
			let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
			try png.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
		}
	}

	// MARK: Controller

	func testControllerEndsWhenSpotifyStops() throws {
		let source = LyricsFakeSource()
		let track = NowPlayingTrack(id: "spotify:track:a", title: "Song", artist: "Nobody", album: "Nowhere",
									artworkURL: nil, duration: 180, position: 12)
		source.state = .playing(track)
		source.readAt = Date()
		let controller = LyricsTouchBarController.make(lyrics: english, track: track, source: source,
														scheduler: scheduler, activity: activity, reduceMotion: { true }, width: 1085)
		controller.start()
		XCTAssertTrue(controller.isRunning)
		XCTAssertEqual(source.observerCount, 1)
		XCTAssertEqual(controller.lyricsView?.accessibilityValue() as? String, "a paper boat sails by")
		source.set(.stopped, readAt: Date())
		XCTAssertFalse(controller.isRunning)
		XCTAssertEqual(source.observerCount, 0)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	/// Opening while Spotify is paused shows the line straight away.
	func testControllerOpenedWhilePausedShowsTheLine() throws {
		let source = LyricsFakeSource()
		let track = NowPlayingTrack(id: "spotify:track:a", title: "Song", artist: "Nobody", album: "Nowhere",
									artworkURL: nil, duration: 180, position: 12)
		source.state = .paused(track)
		let controller = LyricsTouchBarController.make(lyrics: english, track: track, source: source,
														scheduler: scheduler, activity: activity, reduceMotion: { false }, width: 1085)
		controller.start()
		let view = try XCTUnwrap(controller.lyricsView)
		let line = try XCTUnwrap(view.currentLineLayer)
		XCTAssertEqual(line.animationKeys() ?? [], [])
		XCTAssertEqual(line.opacity, 1)
		XCTAssertEqual(line.frame.maxX, 1077)
		XCTAssertEqual(view.accessibilityValue() as? String, "a paper boat sails by")
		controller.dismiss()
	}

	func testControllerCloseButtonDismisses() throws {
		let source = LyricsFakeSource()
		let track = NowPlayingTrack(id: "", title: "Song", artist: "Nobody", album: "Nowhere",
									artworkURL: nil, duration: 180, position: 12)
		source.state = .playing(track)
		source.readAt = Date()
		let controller = LyricsTouchBarController.make(lyrics: english, track: track, source: source,
														scheduler: scheduler, activity: activity, reduceMotion: { true }, width: 1085)
		controller.start()
		try XCTUnwrap(controller.lyricsView).closeButton.performClick(nil)
		XCTAssertFalse(controller.isRunning)
		XCTAssertEqual(scheduler.pendingCount, 0)
	}

	/// A controller not built by `make` does nothing and never traps.
	func testBareControllerDoesNothing() {
		let controller = LyricsTouchBarController()
		controller.start()
		XCTAssertFalse(controller.isRunning)
		XCTAssertNil(controller.touchBar?.item(forIdentifier: LyricsTouchBarController.itemIdentifier))
		controller.lyricsDidResolve(nil, for: NowPlayingTrack(id: "", title: "", artist: "", album: "",
															   artworkURL: nil, duration: 0, position: 0))
		controller.dismiss()
	}

	func testPresentWithoutTouchBarPresentsNothing() {
		// Under XCTest there is no navigation controller: nothing is pushed or kept.
		let source = LyricsFakeSource()
		let track = NowPlayingTrack(id: "spotify:track:a", title: "Song", artist: "Nobody", album: "Nowhere",
									artworkURL: nil, duration: 180, position: 12)
		source.state = .playing(track)
		source.readAt = Date()
		LyricsTouchBarController.present(lyrics: english, track: track, source: source)
		XCTAssertNil(LyricsTouchBarController.current)
		XCTAssertEqual(source.observerCount, 0)
	}

}
