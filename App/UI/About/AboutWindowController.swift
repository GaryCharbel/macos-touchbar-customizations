//
//  AboutWindowController.swift
//  Touchbar Customizations
//
//  Our own About window in the pixel look: app icon, name, version, credits and copyright,
//  on the look's dark window with no boxes. Built in code; one window, reused.
//

import AppKit

/// The About window's class, so it can be told apart from other windows.
final class AboutWindow: NSWindow {}

final class AboutWindowController: NSWindowController {

	static let shared = AboutWindowController()

	private enum Layout {
		static let width: CGFloat = 440
		static let margin: CGFloat = 32
		static let icon: CGFloat = 128
		/// 17 whole lines of credits, so the bottom edge never cuts a line in half.
		static let credits: CGFloat = 17 * AboutWindowController.creditsLineHeight
		static let bottom: CGFloat = 24
		static let top: CGFloat = 16
		/// Bottom margin, copyright, credits, version, title, icon and the gaps between them.
		static let height: CGFloat = bottom + (16 + 16) + (credits + 16) + (16 + 8) + (24 + 16) + icon + top
	}

	let iconView = NSImageView()
	let titleLabel = NSTextField(labelWithString: "TOUCHBAR CUSTOMIZATIONS")
	let versionLabel = NSTextField(labelWithString: "")
	let creditsView = NSTextView()
	let copyrightLabel = NSTextField(labelWithString: "")
	private let creditsScroll = NSScrollView()
	/// The credits' line pitch (8 pt Silkscreen); the area and scrolling snap to it.
	static let creditsLineHeight: CGFloat = 10
	private var hasBeenShown = false
	/// Brings the app forward. Tests swap it to count calls.
	static var activateApp: () -> Void = { NSApp.activate(ignoringOtherApps: true) }

	/// `VERSION x.y.z (build)` from the bundle's Info.plist.
	static func versionString(bundle: Bundle = .main) -> String {
		let info = bundle.infoDictionary ?? [:]
		let short = info["CFBundleShortVersionString"] as? String ?? "?"
		let build = info["CFBundleVersion"] as? String ?? "?"
		return "VERSION \(short) (\(build))"
	}

	private init() {
		let window = AboutWindow(
			contentRect: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height),
			styleMask: [.titled, .closable],
			backing: .buffered,
			defer: true
		)
		window.title = "About Touchbar Customizations"
		window.titleVisibility = .hidden
		window.titlebarAppearsTransparent = true
		window.isReleasedWhenClosed = false
		LookStyle.window(window)
		super.init(window: window)
		buildContent(in: window)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	/// Shows the window in front, key, with the app active. Reuses the one window. Under
	/// XCTest the app is not activated: an active test host gets its own Touch Bar row.
	func present() {
		guard let window else { return }
		if !hasBeenShown {
			window.center()
			hasBeenShown = true
		}
		showWindow(nil)
		window.makeKeyAndOrderFront(nil)
		if !AppDelegate.isRunningTests {
			Self.activateApp()
		}
	}

	private func buildContent(in window: NSWindow) {
		let small = PixelFont.regular.nsFont(size: 8)

		// The asset catalog's icon; macOS's cached application icon can be an older one.
		iconView.image = NSImage(named: "AppIcon") ?? NSApp.applicationIconImage
		iconView.imageScaling = .scaleProportionallyUpOrDown
		iconView.setAccessibilityLabel("Touchbar Customizations icon")

		titleLabel.font = PixelFont.bold.nsFont(size: 16)
		titleLabel.textColor = Palette.lavender.nsColor

		versionLabel.stringValue = Self.versionString()
		versionLabel.font = small
		versionLabel.textColor = Palette.lavender.nsColor

		copyrightLabel.stringValue = Bundle.main.infoDictionary?["NSHumanReadableCopyright"] as? String ?? ""
		copyrightLabel.font = small
		copyrightLabel.textColor = Palette.faceShade.nsColor

		for label in [titleLabel, versionLabel, copyrightLabel] {
			label.alignment = .center
			label.drawsBackground = false
			label.isBezeled = false
		}

		creditsView.isEditable = false
		creditsView.isSelectable = true
		creditsView.isRichText = true
		creditsView.drawsBackground = false
		creditsView.textContainerInset = .zero
		creditsView.isVerticallyResizable = true
		creditsView.isHorizontallyResizable = false
		creditsView.autoresizingMask = [.width]
		creditsView.textContainer?.widthTracksTextView = true
		creditsView.textStorage?.setAttributedString(AboutCredits.attributed())

		creditsScroll.drawsBackground = false
		creditsScroll.borderType = .noBorder
		creditsScroll.hasVerticalScroller = true
		creditsScroll.autohidesScrollers = true
		creditsScroll.contentView = LineSnappingClipView(lineHeight: AboutWindowController.creditsLineHeight)
		creditsScroll.contentView.drawsBackground = false
		creditsScroll.documentView = creditsView

		// Laid out bottom-up (AppKit's origin is bottom-left), top to bottom on screen:
		// icon, name, version, credits, copyright.
		let inner = Layout.width - 2 * Layout.margin
		var y = Layout.bottom
		func place(_ view: NSView, height: CGFloat, width: CGFloat = inner, gapAbove: CGFloat) {
			view.frame = NSRect(x: (Layout.width - width) / 2, y: y, width: width, height: height)
			y += height + gapAbove
		}
		place(copyrightLabel, height: 16, gapAbove: 16)
		place(creditsScroll, height: Layout.credits, gapAbove: 16)
		place(versionLabel, height: 16, gapAbove: 8)
		place(titleLabel, height: 24, gapAbove: 16)
		place(iconView, height: Layout.icon, width: Layout.icon, gapAbove: Layout.top)

		creditsView.frame = NSRect(origin: .zero, size: creditsScroll.contentSize)

		assert(y == Layout.height, "About layout height out of step")
		let content = NSView(frame: NSRect(x: 0, y: 0, width: Layout.width, height: Layout.height))
		for view in [iconView, titleLabel, versionLabel, creditsScroll, copyrightLabel] as [NSView] {
			content.addSubview(view)
		}
		window.contentView = content
	}
}

/// A clip view that only stops on whole lines, so no line is shown cut in half.
final class LineSnappingClipView: NSClipView {

	let lineHeight: CGFloat

	init(lineHeight: CGFloat) {
		self.lineHeight = lineHeight
		super.init(frame: .zero)
	}

	required init?(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
		var rect = super.constrainBoundsRect(proposedBounds)
		guard lineHeight > 0 else {
			return rect
		}
		let maxY = max(0, (documentView?.frame.height ?? 0) - rect.height)
		rect.origin.y = min(maxY, max(0, (rect.origin.y / lineHeight).rounded() * lineHeight))
		return rect
	}

	/// Direct scrolls (keyboard, `scrollToEndOfDocument`) snap the same way.
	override func scroll(to newOrigin: NSPoint) {
		let snapped = constrainBoundsRect(NSRect(origin: newOrigin, size: bounds.size)).origin
		super.scroll(to: snapped)
	}
}
