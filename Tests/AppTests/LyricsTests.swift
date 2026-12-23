import XCTest
@testable import TouchbarCustomizations

final class LyricsTests: XCTestCase {
    func testParsesTimedLines() {
        let lyrics = LRC.parse("[00:17.12] hello\n[01:02.5] world")
        XCTAssertEqual(lyrics?.lines.map(\.time), [17.12, 62.5])
        XCTAssertEqual(lyrics?.lines.map(\.text), ["hello", "world"])
    }

    func testSortsAndKeepsEmptyGaps() {
        let lyrics = LRC.parse("[00:10.00] b\n[00:05.00] a\n[00:12.00] ")
        XCTAssertEqual(lyrics?.lines.map(\.text), ["a", "b", ""])
    }

    func testSkipsMalformedAndMetadataLines() {
        let lyrics = LRC.parse("[ar:Artist]\nnot timed\n[00:01.00] ok")
        XCTAssertEqual(lyrics?.lines.count, 1)
        XCTAssertEqual(lyrics?.lines.first?.text, "ok")
    }

    func testMultipleTimestampsOnOneLine() {
        let lyrics = LRC.parse("[00:01.00][00:05.00] chorus")
        XCTAssertEqual(lyrics?.lines.count, 2)
    }

    func testEmptyOrUntimedReturnsNil() {
        XCTAssertNil(LRC.parse(""))
        XCTAssertNil(LRC.parse("plain text only"))
    }

    private let sample = Lyrics(lines: [
        LyricLine(time: 5, text: "a"), LyricLine(time: 10, text: "b"), LyricLine(time: 20, text: "c")
    ])

    func testIndexAtPosition() {
        XCTAssertNil(sample.index(at: 4))
        XCTAssertEqual(sample.index(at: 5), 0)
        XCTAssertEqual(sample.index(at: 19.9), 1)
        XCTAssertEqual(sample.index(at: 500), 2)
    }

    func testNextTimeAfter() {
        XCTAssertEqual(sample.nextTime(after: 6), 10)
        XCTAssertNil(sample.nextTime(after: 20))
    }

    func testDirection() {
        XCTAssertEqual(TextDirection.of("hello"), .leftToRight)
        XCTAssertEqual(TextDirection.of("مرحبا"), .rightToLeft)
        XCTAssertEqual(TextDirection.of("123 مرحبا"), .rightToLeft)
        XCTAssertEqual(TextDirection.of("ok مرحبا"), .leftToRight)
    }

    func testHugeMinutesDoNotTrap() {
        XCTAssertEqual(LRC.parse("[99999999999999999999:00] x")?.lines.count, 1)
    }

    func testEmptyBracketsGiveNil() {
        XCTAssertNil(LRC.parse("[] x"))
    }

    func testArabicLineParsesEndToEnd() {
        let lyrics = LRC.parse("[00:02.00] مرحبا بك")
        XCTAssertEqual(lyrics?.lines.first?.text, "مرحبا بك")
        XCTAssertEqual(TextDirection.of(lyrics?.lines.first?.text ?? ""), .rightToLeft)
    }

    func testCRLFLineEndings() {
        let lyrics = LRC.parse("[00:01.00] a\r\n[00:02.00] b\r\n")
        XCTAssertEqual(lyrics?.lines.map(\.text), ["a", "b"])
    }

    func testEqualTimestampsKeepFileOrder() {
        let lyrics = LRC.parse("[00:01.00] first\n[00:01.00] second\n[00:01.00] third")
        XCTAssertEqual(lyrics?.lines.map(\.text), ["first", "second", "third"])
    }

    func testDigitsOnlyIsLeftToRight() {
        XCTAssertEqual(TextDirection.of("123"), .leftToRight)
    }

    func testArabicIndicDigitsAreWeak() {
        XCTAssertEqual(TextDirection.of("٣ hello"), .leftToRight)
        XCTAssertEqual(TextDirection.of("۳ مرحبا"), .rightToLeft)
    }

    func testMultiplicationSignIsWeak() {
        XCTAssertEqual(TextDirection.of("× مرحبا"), .rightToLeft)
    }
}
