//
//  AboutPanelTests.swift
//  AppTests
//
//  About is our own window in the pixel look (not the standard About panel): icon, name,
//  version, the credits and the copyright line. The credit line is visible exactly once.
//  Tests open the window but close it again in tearDown, so nothing stays on screen.
//

import XCTest
@testable import TouchbarCustomizations

final class AboutPanelTests: XCTestCase {

	private static let creditLine = "Based on Pock by Pierluigi Galdi (MIT)."

	override func tearDown() {
		for window in NSApp.windows where window is AboutWindow {
			window.close()
		}
		super.tearDown()
	}

	private func credits() throws -> NSAttributedString {
		PixelFont.registerForAppKit()
		let url = try XCTUnwrap(Bundle.main.url(forResource: "Credits", withExtension: "rtf"))
		return try NSAttributedString(url: url, options: [:], documentAttributes: nil)
	}

	private func openAbout() throws -> AboutWindow {
		let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
		delegate.openAboutPanel()
		let windows = NSApp.windows.compactMap { $0 as? AboutWindow }
		XCTAssertEqual(windows.count, 1)
		return try XCTUnwrap(windows.first)
	}

	private func allText(in window: NSWindow) -> String {
		guard let root = window.contentView else { return "" }
		return ([root] + root.recursiveSubviews).compactMap { view -> String? in
			if let text = view as? NSTextView { return text.string }
			if let field = view as? NSTextField { return field.stringValue }
			return nil
		}.joined(separator: "\n")
	}

	func testOpeningAboutShowsOurWindowWithoutBoxes() throws {
		let window = try openAbout()
		XCTAssertTrue(window.isVisible)
		XCTAssertNotNil(window.windowController as? AboutWindowController)
		let views = window.contentView.map { [$0] + $0.recursiveSubviews } ?? []
		XCTAssertFalse(views.contains { $0 is NSBox }, "no boxes in the About window")
		XCTAssertEqual(window.backgroundColor, Palette.outline.nsColor)
	}

	/// Activating the test host would give it its own Touch Bar row (with the bar awake),
	/// which later tests would find. Under XCTest, About never activates the app.
	func testPresentDoesNotActivateUnderTests() throws {
		let original = AboutWindowController.activateApp
		defer { AboutWindowController.activateApp = original }
		var activations = 0
		AboutWindowController.activateApp = { activations += 1 }
		_ = try openAbout()
		AboutWindowController.shared.present()
		XCTAssertTrue(AppDelegate.isRunningTests)
		XCTAssertEqual(activations, 0)
	}

	/// The icon comes from the bundled asset catalog, not from macOS's icon cache, which
	/// can hold an older icon.
	func testIconIsTheBundledAppIcon() throws {
		_ = try openAbout()
		XCTAssertEqual(AboutWindowController.shared.iconView.image?.name(), "AppIcon")
	}

	func testTitleIsSilkscreenLavender() throws {
		_ = try openAbout()
		let controller = AboutWindowController.shared
		XCTAssertEqual(controller.titleLabel.stringValue, "TOUCHBAR CUSTOMIZATIONS")
		XCTAssertEqual(controller.titleLabel.font?.familyName, "Silkscreen")
		XCTAssertEqual(controller.titleLabel.textColor, Palette.lavender.nsColor)
	}

	func testVersionMatchesTheBundle() throws {
		_ = try openAbout()
		let info = Bundle.main.infoDictionary ?? [:]
		let short = try XCTUnwrap(info["CFBundleShortVersionString"] as? String)
		let build = try XCTUnwrap(info["CFBundleVersion"] as? String)
		XCTAssertEqual(AboutWindowController.shared.versionLabel.stringValue, "VERSION \(short) (\(build))")
		XCTAssertEqual(AboutWindowController.shared.versionLabel.font?.familyName, "Silkscreen")
	}

	func testCreditsViewShowsPaletteColoursWithoutBackground() throws {
		_ = try openAbout()
		let textView = AboutWindowController.shared.creditsView
		XCTAssertFalse(textView.isEditable)
		XCTAssertTrue(textView.isSelectable)
		XCTAssertFalse(textView.drawsBackground)
		XCTAssertEqual(textView.enclosingScrollView?.drawsBackground, false)
		let storage = try XCTUnwrap(textView.textStorage)
		XCTAssertEqual(storage.string, AboutCredits.attributed().string)
		let allowed = AboutCredits.allowedColours.map(\.nsColor)
		var seen = 0
		storage.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
			seen += range.length
			guard let colour = value as? NSColor else { return XCTFail("text without a foreground colour at \(range)") }
			XCTAssertTrue(allowed.contains(colour), "not a palette colour: \(colour)")
		}
		XCTAssertEqual(seen, storage.length)
	}

	/// No line of the credits is cut in half: the area is a whole number of lines tall,
	/// scrolling stops on line boundaries, and the last line scrolls fully into view.
	func testCreditsShowWholeLines() throws {
		let window = try openAbout()
		window.layoutIfNeeded()
		let textView = AboutWindowController.shared.creditsView
		let layout = try XCTUnwrap(textView.layoutManager)
		let container = try XCTUnwrap(textView.textContainer)
		layout.ensureLayout(for: container)
		let line = AboutWindowController.creditsLineHeight
		var index = 0
		while index < layout.numberOfGlyphs {
			var range = NSRange()
			let fragment = layout.lineFragmentRect(forGlyphAt: index, effectiveRange: &range)
			XCTAssertEqual(fragment.minY.truncatingRemainder(dividingBy: line), 0, "line at \(fragment.minY)")
			XCTAssertEqual(fragment.height.truncatingRemainder(dividingBy: line), 0, "line at \(fragment.minY)")
			index = NSMaxRange(range)
		}
		let scroll = try XCTUnwrap(textView.enclosingScrollView)
		XCTAssertEqual(scroll.frame.height.truncatingRemainder(dividingBy: line), 0, "a whole number of lines")
		for offset: CGFloat in [0, 7, 37, 123.5] {
			scroll.contentView.scroll(to: NSPoint(x: 0, y: offset))
			XCTAssertEqual(scroll.contentView.bounds.minY.truncatingRemainder(dividingBy: line), 0, "scrolled to \(offset)")
		}
		textView.scrollToEndOfDocument(nil)
		let used = layout.usedRect(for: container).height
		XCTAssertEqual(scroll.contentView.documentVisibleRect.maxY, textView.frame.height)
		XCTAssertGreaterThanOrEqual(textView.frame.height, used, "every line can be reached")
	}

	func testCopyrightComesFromTheBundle() throws {
		_ = try openAbout()
		let copyright = Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String
		XCTAssertEqual(copyright, "Copyright © 2026 Gary Charbel.")
		XCTAssertEqual(AboutWindowController.shared.copyrightLabel.stringValue, copyright)
	}

	func testCreditAppearsOnceInTheWindow() throws {
		let window = try openAbout()
		let shown = allText(in: window)
		XCTAssertEqual(shown.components(separatedBy: Self.creditLine).count - 1, 1, shown)
	}

	func testOpeningTwiceReusesOneWindow() throws {
		let first = try openAbout()
		let second = try openAbout()
		XCTAssertTrue(first === second)
		XCTAssertEqual(NSApp.windows.filter { $0 is AboutWindow }.count, 1)
	}

	func testCreditsUseTheLookAndDoNotRepeatTheName() throws {
		let text = try credits()
		XCTAssertFalse(text.string.contains("Touchbar Customizations"), "the window already shows the app name")
		let heading = text.attributes(at: 0, effectiveRange: nil)
		XCTAssertEqual((heading[.font] as? NSFont)?.familyName, "Silkscreen")
		var colours = Set<NSColor>()
		text.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: text.length)) { value, _, _ in
			if let colour = value as? NSColor { colours.insert(colour.usingColorSpace(.sRGB) ?? colour) }
		}
		// The RTF's expanded colour table is sRGB, so the colours are the palette's.
		func near(_ a: NSColor, _ b: NSColor) -> Bool {
			abs(a.redComponent - b.redComponent) < 0.005 && abs(a.greenComponent - b.greenComponent) < 0.005
				&& abs(a.blueComponent - b.blueComponent) < 0.005
		}
		XCTAssertTrue(colours.contains { near($0, Palette.lavender.nsColor) }, "\(colours)")
		XCTAssertTrue(colours.contains { near($0, Palette.faceShade.nsColor) }, "\(colours)")
		for colour in colours {
			XCTAssertGreaterThan(colour.brightnessComponent, 0.5, "credits stay readable on the dark window")
		}
	}

	func testPassedCreditsUseOnlyPaletteColours() {
		let text = AboutCredits.attributed()
		XCTAssertGreaterThan(text.length, 0)
		let allowed = AboutCredits.allowedColours.map(\.nsColor)
		var seen = 0
		text.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: text.length)) { value, range, _ in
			seen += range.length
			guard let colour = value as? NSColor else { return XCTFail("text without a foreground colour at \(range)") }
			XCTAssertTrue(allowed.contains(colour), "not a palette colour: \(colour)")
		}
		XCTAssertEqual(seen, text.length)
		XCTAssertEqual(text.string.components(separatedBy: Self.creditLine).count - 1, 1)
	}
}
