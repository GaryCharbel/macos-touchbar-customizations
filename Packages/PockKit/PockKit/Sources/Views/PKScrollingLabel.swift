//
//  PKScrollingLabel.swift
//  PockKit
//
//  A single-line label that scrolls when its text is wider than the view.
//

import AppKit

/// A single-line label.
///
/// - When the text fits, it is drawn static and centred.
/// - When it overflows and motion is allowed, it scrolls left, waits at the end, scrolls
///   back and waits at the start, driven by a 30 Hz `Timer`.
/// - When it overflows and Reduce Motion is on (or `speed` is `0`), it is drawn static and
///   truncated with `…`.
/// - With `isRightToLeft`, an overflowing line is read from its right end: it starts there,
///   scrolls right, and Reduce Motion keeps the right end in view.
///
/// Text is drawn without antialiasing or font smoothing, and the line is placed by its cap
/// box rather than its line height, so pixel fonts stay crisp and two lines fit in 30 pt.
public final class PKScrollingLabel: NSView {

    // MARK: Public properties

    /// The text to show. Ignored while `textImage` is set.
    public var text: String = "" { didSet { if text != oldValue { contentDidChange() } } }

    /// The font used to draw `text`.
    public var font: NSFont = NSFont.systemFont(ofSize: 9) { didSet { cachedCapHeight = nil; contentDidChange() } }

    /// The colour used to draw `text`.
    public var textColor: NSColor = .labelColor { didSet { needsDisplay = true } }

    /// A pre-rendered image of the text. When set, it is drawn instead of `text`.
    public var textImage: NSImage? { didSet { contentDidChange() } }

    /// Whether the line reads right to left (Arabic, Hebrew), so it starts at its right end.
    public var isRightToLeft = false { didSet { if isRightToLeft != oldValue { contentDidChange() } } }

    /// Scrolling speed in points per second. `0` turns scrolling off.
    public var speed: CGFloat = 20 { didSet { if speed != oldValue { refresh() } } }

    // MARK: Internal state (visible to tests)

    enum Phase { case forward, waitAtEnd(TimeInterval), backward, waitAtStart(TimeInterval) }

    static let tickInterval: TimeInterval = 1.0 / 30.0
    static let pauseDuration: TimeInterval = 1.5

    private(set) var scrollTimer: Timer?
    private(set) var textOffset: CGFloat = 0
    private(set) var displayedString: String = ""
    private var phase: Phase = .forward
    private var isPaused = false
    private let reduceMotion: () -> Bool
    private var observer: NSObjectProtocol?

    // MARK: Lifecycle

    public init(reduceMotion: @escaping () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.reduceMotion = reduceMotion
        super.init(frame: .zero)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    public required init?(coder: NSCoder) {
        self.reduceMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        super.init(coder: coder)
    }

    deinit {
        scrollTimer?.invalidate()
        if let observer = observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: Public API

    /// Whether the scroll timer runs now.
    public var isScrolling: Bool { scrollTimer != nil }

    /// Stops scrolling (and the timer) until `resume()`.
    public func pause() {
        isPaused = true
        stopTimer()
    }

    /// Lets the label scroll again.
    public func resume() {
        isPaused = false
        refresh()
    }

    /// Attributes used to measure and draw `text`.
    public var textFontAttributes: [NSAttributedString.Key: Any] {
        return [.font: font, .foregroundColor: textColor]
    }

    /// The size of the whole text (or image), before any truncation.
    public var stringSize: NSSize {
        if let image = textImage { return image.size }
        return (text as NSString).size(withAttributes: textFontAttributes)
    }

    // MARK: Layout

    public override var intrinsicContentSize: NSSize {
        return NSSize(width: ceil(stringSize.width), height: ceil(lineHeight))
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refresh()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopTimer() } else { refresh() }
    }

    private var lineHeight: CGFloat {
        return textImage?.size.height ?? capHeight + 2
    }

    private func contentDidChange() {
        textOffset = 0
        phase = .forward
        invalidateIntrinsicContentSize()
        refresh()
    }

    /// Re-evaluates what to show and whether the timer should run.
    func refresh() {
        let width = bounds.width
        let full = stringSize.width
        if full <= width || width <= 0 {
            displayedString = text
            textOffset = 0
            stopTimer()
        } else if reduceMotion() || speed <= 0 {
            displayedString = truncated(text, to: width)
            textOffset = 0
            stopTimer()
        } else {
            displayedString = text
            if !isPaused { startTimer() }
        }
        needsDisplay = true
    }

    private func truncated(_ string: String, to width: CGFloat) -> String {
        guard textImage == nil else { return string }
        var chars = Array(string)
        while !chars.isEmpty {
            let candidate = String(chars) + "…"
            if (candidate as NSString).size(withAttributes: textFontAttributes).width <= width { return candidate }
            chars.removeLast()
        }
        return "…"
    }

    // MARK: Timer

    private func startTimer() {
        guard scrollTimer == nil else { return }
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        scrollTimer = timer
    }

    private func stopTimer() {
        scrollTimer?.invalidate()
        scrollTimer = nil
    }

    /// Advances the scroll by one timer interval.
    func tick() {
        let travel = max(0, stringSize.width - bounds.width)
        let step = speed * CGFloat(Self.tickInterval)
        let dt = Self.tickInterval
        switch phase {
        case .forward:
            textOffset = max(-travel, textOffset - step)
            if textOffset <= -travel { phase = .waitAtEnd(Self.pauseDuration) }
        case .waitAtEnd(let left):
            phase = left - dt > 0 ? .waitAtEnd(left - dt) : .backward
        case .backward:
            textOffset = min(0, textOffset + step)
            if textOffset >= 0 { phase = .waitAtStart(Self.pauseDuration) }
        case .waitAtStart(let left):
            phase = left - dt > 0 ? .waitAtStart(left - dt) : .forward
        }
        needsDisplay = true
    }

    // MARK: Drawing

    /// How many times the cap height has been measured (visible to tests).
    private(set) var capHeightMeasurements = 0
    private var cachedCapHeight: CGFloat?

    /// Height of a capital letter, measured from the glyph "H". The font's metadata value is
    /// not trusted: Silkscreen reports 11.2 pt at 16 pt while its capitals are 10 pt tall.
    /// Measured once per font.
    var capHeight: CGFloat {
        if let cachedCapHeight { return cachedCapHeight }
        let measured = measureCapHeight()
        cachedCapHeight = measured
        return measured
    }

    private func measureCapHeight() -> CGFloat {
        capHeightMeasurements += 1
        let ctFont = font as CTFont
        var glyph = CTFontGetGlyphWithName(ctFont, "H" as CFString)
        if glyph == 0 {
            var unichar: UniChar = 0x48
            CTFontGetGlyphsForCharacters(ctFont, &unichar, &glyph, 1)
        }
        guard glyph != 0 else { return font.capHeight }
        var rect = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(ctFont, .horizontal, &glyph, &rect, 1)
        return rect.height > 0 ? rect.height : font.capHeight
    }

    /// The rectangle the cap box of the line occupies, in view coordinates.
    var capBox: NSRect {
        if let image = textImage {
            return NSRect(x: 0, y: ((bounds.height - image.size.height) / 2).rounded(), width: image.size.width, height: image.size.height)
        }
        let cap = capHeight
        return NSRect(x: 0, y: ((bounds.height - cap) / 2).rounded(), width: stringSize.width, height: cap)
    }

    /// The text drawn now: the truncated string under Reduce Motion, the whole text otherwise.
    private var drawnString: String {
        return displayedString.isEmpty ? text : displayedString
    }

    /// Where the line starts, in whole points. Text that fits is centred; text that
    /// overflows starts at the scroll offset, also while paused, so it never jumps to a
    /// centred line clipped on both sides. Right-to-left text mirrors the offset, so it
    /// starts with its right end in view.
    var drawX: CGFloat {
        let drawWidth = textImage?.size.width
            ?? (drawnString as NSString).size(withAttributes: textFontAttributes).width
        guard drawWidth > bounds.width else { return ((bounds.width - drawWidth) / 2).rounded() }
        let x = isRightToLeft ? bounds.width - drawWidth - textOffset : textOffset
        return x.rounded()
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        defer { context.restoreGraphicsState() }
        let cg = context.cgContext
        cg.setShouldAntialias(false)
        cg.setAllowsAntialiasing(false)
        cg.setShouldSmoothFonts(false)
        cg.setAllowsFontSmoothing(false)
        context.imageInterpolation = .none
        // Views don't clip their drawing by default since macOS 14: keep the line inside.
        cg.clip(to: bounds)

        let box = capBox
        let x = drawX

        if let image = textImage {
            image.draw(at: NSPoint(x: x, y: box.minY), from: .zero, operation: .sourceOver, fraction: 1)
            return
        }

        let string = drawnString
        // Draw by cap box: the baseline sits at the bottom of the box.
        let origin = NSPoint(x: x, y: box.minY + font.descender)
        (string as NSString).draw(at: origin, withAttributes: textFontAttributes)
    }
}
