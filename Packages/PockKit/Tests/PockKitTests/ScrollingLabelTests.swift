//
//  ScrollingLabelTests.swift
//  PockKitTests
//

import XCTest
import AppKit
import CoreText
@testable import PockKit

final class ScrollingLabelTests: XCTestCase {

    /// Silkscreen lives in the app's resources, not in PockKit: register the file from
    /// ThirdParty by path, for this process only.
    private func silkscreen(size: CGFloat) throws -> NSFont {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("ThirdParty/silkscreen/Silkscreen-Regular.ttf")
        // Already-registered is fine: the call then returns false with an error we ignore.
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]
        let name = descriptors?.first.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
        return try XCTUnwrap(name.flatMap { NSFont(name: $0, size: size) }, "Silkscreen not available at \(url.path)")
    }

    private func makeLabel(text: String, width: CGFloat, height: CGFloat = 30,
                           font: NSFont = .systemFont(ofSize: 9),
                           reduceMotion: @escaping () -> Bool = { false }) -> PKScrollingLabel {
        let label = PKScrollingLabel(reduceMotion: reduceMotion)
        label.font = font
        label.text = text
        label.frame = NSRect(x: 0, y: 0, width: width, height: height)
        return label
    }

    func testShortTextIsStatic() {
        let label = makeLabel(text: "Hi", width: 200)
        XCTAssertNil(label.scrollTimer)
        XCTAssertEqual(label.textOffset, 0)
    }

    func testLongTextScrolls() {
        let label = makeLabel(text: String(repeating: "Long title ", count: 10), width: 100)
        defer { label.pause() }
        XCTAssertNotNil(label.scrollTimer)
        label.tick()
        XCTAssertLessThan(label.textOffset, 0)
    }

    func testReduceMotionShowsStaticTruncatedText() {
        let label = makeLabel(text: String(repeating: "Long title ", count: 10), width: 100,
                              reduceMotion: { true })
        XCTAssertNil(label.scrollTimer)
        XCTAssertTrue(label.displayedString.hasSuffix("…"), label.displayedString)
        XCTAssertLessThanOrEqual((label.displayedString as NSString)
            .size(withAttributes: label.textFontAttributes).width, 100)
    }

    func testPauseStopsTimer() {
        let label = makeLabel(text: String(repeating: "Long title ", count: 10), width: 100)
        XCTAssertNotNil(label.scrollTimer)
        label.pause()
        XCTAssertNil(label.scrollTimer)
        label.resume()
        XCTAssertNotNil(label.scrollTimer)
        label.pause()
    }

    func testPausesAtBothEnds() {
        let label = makeLabel(text: String(repeating: "Long title ", count: 10), width: 100)
        defer { label.pause() }
        label.speed = 1_000_000 // reaches the end in one tick
        label.tick()
        let atEnd = label.textOffset
        for _ in 0..<44 { label.tick() } // 1.47 s: still waiting
        XCTAssertEqual(label.textOffset, atEnd)
        for _ in 0..<3 { label.tick() }   // wait over, now scrolling back
        XCTAssertGreaterThan(label.textOffset, atEnd)
    }

    private func render(_ label: PKScrollingLabel) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(label.bitmapImageRepForCachingDisplay(in: label.bounds))
        label.cacheDisplay(in: label.bounds, to: rep)
        return rep
    }

    func testDrawsWithoutAntialiasing() throws {
        let font = try silkscreen(size: 16)
        let label = makeLabel(text: "HELLO 123", width: 160, height: 30, font: font)
        label.textColor = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let rep = try render(label)
        var opaque = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let alpha = rep.colorAt(x: x, y: y)?.alphaComponent ?? 0
                XCTAssertTrue(alpha == 0 || alpha == 1, "soft pixel (\(x),\(y)) alpha \(alpha)")
                if alpha == 1 { opaque += 1 }
            }
        }
        XCTAssertGreaterThan(opaque, 0, "nothing was drawn")
    }

    func testTwoLinesFitIn30pt() throws {
        let font = try silkscreen(size: 16)
        let probe = makeLabel(text: "H", width: 40, height: 15, font: font)
        XCTAssertEqual(probe.capHeight, 10, accuracy: 0.5)
        // Two 15 pt lines stacked in a 30 pt frame.
        for (index, text) in ["HELLO", "WORLD"].enumerated() {
            let label = makeLabel(text: text, width: 120, height: 15, font: font)
            label.textColor = .red
            let box = label.capBox
            XCTAssertGreaterThanOrEqual(box.minY, 0, "line \(index)")
            XCTAssertLessThanOrEqual(box.maxY, 15, "line \(index)")
            // All ink stays inside the 15 pt line.
            let rep = try render(label)
            var inkRows = Set<Int>()
            for y in 0..<rep.pixelsHigh {
                for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                    inkRows.insert(y)
                }
            }
            XCTAssertFalse(inkRows.isEmpty)
            // The ink is the 10 pt cap box, centred in the 15 pt line.
            let scale = CGFloat(rep.pixelsHigh) / 15
            let inkHeight = CGFloat((inkRows.max() ?? 0) - (inkRows.min() ?? 0) + 1) / scale
            XCTAssertEqual(inkHeight, probe.capHeight, accuracy: 1, "line \(index)")
        }
        XCTAssertLessThanOrEqual(probe.capHeight * 2 + 2, 30)
    }
}

extension ScrollingLabelTests {

    /// A paused label that overflows stays where it stopped, flush with its scroll
    /// position, instead of jumping to a centred line clipped on both sides.
    func testPausedOverflowingTextKeepsItsOffset() {
        let label = makeLabel(text: String(repeating: "Long title ", count: 10), width: 100)
        label.pause()
        XCTAssertEqual(label.drawX, 0)
        label.tick()
        label.tick()
        XCTAssertLessThan(label.textOffset, 0)
        XCTAssertEqual(label.drawX, label.textOffset.rounded())
    }

    func testPausedOverflowingImageKeepsItsOffset() {
        let label = PKScrollingLabel(reduceMotion: { false })
        label.textImage = NSImage(size: NSSize(width: 300, height: 10))
        label.frame = NSRect(x: 0, y: 0, width: 100, height: 15)
        label.pause()
        label.tick()
        label.tick()
        XCTAssertLessThan(label.textOffset, 0)
        XCTAssertEqual(label.drawX, label.textOffset.rounded())
    }

    /// Right-to-left text reads from its right end: it starts there and scrolls the other way.
    func testRightToLeftOverflowStartsAtTheTrailingEndAndScrollsRight() {
        let label = PKScrollingLabel(reduceMotion: { false })
        label.isRightToLeft = true
        label.textImage = NSImage(size: NSSize(width: 300, height: 10))
        label.frame = NSRect(x: 0, y: 0, width: 100, height: 15)
        label.pause()
        XCTAssertEqual(label.drawX, -200, "the right end shows first")
        label.tick()
        label.tick()
        XCTAssertGreaterThan(label.drawX, -200, "then the text moves right")
        XCTAssertLessThanOrEqual(label.drawX, 0)
    }

    func testRightToLeftUnderReduceMotionShowsTheTrailingEnd() {
        let label = PKScrollingLabel(reduceMotion: { true })
        label.isRightToLeft = true
        label.textImage = NSImage(size: NSSize(width: 300, height: 10))
        label.frame = NSRect(x: 0, y: 0, width: 100, height: 15)
        XCTAssertNil(label.scrollTimer)
        XCTAssertEqual(label.drawX, -200)
    }

    func testRightToLeftTextThatFitsIsStillCentred() {
        let label = PKScrollingLabel(reduceMotion: { false })
        label.isRightToLeft = true
        label.textImage = NSImage(size: NSSize(width: 60, height: 10))
        label.frame = NSRect(x: 0, y: 0, width: 100, height: 15)
        XCTAssertEqual(label.drawX, 20)
    }

    func testFittingTextIsStillCentred() {
        let label = makeLabel(text: "Hi", width: 200)
        let width = ("Hi" as NSString).size(withAttributes: label.textFontAttributes).width
        XCTAssertEqual(label.drawX, ((200 - width) / 2).rounded())
    }

    /// The cap height is measured once per font, not on every draw.
    func testCapHeightIsMeasuredOncePerFont() throws {
        let label = makeLabel(text: "HELLO", width: 120, height: 15, font: try silkscreen(size: 16))
        let first = label.capHeightMeasurements
        for _ in 0..<5 {
            _ = label.capBox
            _ = try render(label)
        }
        XCTAssertLessThanOrEqual(label.capHeightMeasurements, first + 1)
        let settled = label.capHeightMeasurements
        _ = label.capBox
        XCTAssertEqual(label.capHeightMeasurements, settled)
        label.font = try silkscreen(size: 8)
        XCTAssertEqual(label.capHeight, 5, accuracy: 0.5)
        XCTAssertEqual(label.capHeightMeasurements, settled + 1)
    }
}

extension ScrollingLabelTests {

    /// Overflowing text never draws outside the label (views don't clip by default
    /// since macOS 14), so a scrolling title can't spill over its neighbours.
    func testOverflowingImageStaysInsideBounds() throws {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 15))
        let label = PKScrollingLabel(reduceMotion: { true })
        let image = NSImage(size: NSSize(width: 250, height: 10), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        label.textImage = image
        label.frame = NSRect(x: 0, y: 0, width: 100, height: 15)
        host.addSubview(label)
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = rep.pixelsWide / 300
        var inside = 0, outside = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                if x < 100 * scale { inside += 1 } else { outside += 1 }
            }
        }
        XCTAssertGreaterThan(inside, 0)
        XCTAssertEqual(outside, 0)
    }
}
