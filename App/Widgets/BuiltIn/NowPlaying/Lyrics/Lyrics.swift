//
//  Lyrics.swift
//  Touchbar Customizations
//
//  Synced lyrics: the model, the LRC parser, picking the current line and
//  guessing text direction. Pure logic, no I/O.
//

import Foundation

struct LyricLine: Equatable {
    let time: TimeInterval
    let text: String
}

/// Lines sorted by time. An empty `text` marks an instrumental gap.
struct Lyrics: Equatable {
    let lines: [LyricLine]
}

enum LRC {
    private static let stamp = try? NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)

    /// Returns nil when the text has no timed lines.
    static func parse(_ synced: String) -> Lyrics? {
        guard let stamp else { return nil }
        var lines: [LyricLine] = []
        synced.enumerateLines { raw, _ in
            let line = raw as NSString
            let whole = NSRange(location: 0, length: line.length)
            var times: [TimeInterval] = []
            var end = 0
            for match in stamp.matches(in: raw, range: whole) {
                // Timestamps must form a prefix of the line.
                guard match.range.location == end else { break }
                end = match.range.location + match.range.length
                guard let minutes = Double(line.substring(with: match.range(at: 1))),
                      let seconds = Double(line.substring(with: match.range(at: 2))) else { continue }
                times.append(minutes * 60 + seconds)
            }
            guard !times.isEmpty else { return }
            let text = line.substring(from: end).trimmingCharacters(in: .whitespaces)
            lines.append(contentsOf: times.map { LyricLine(time: $0, text: text) })
        }
        guard !lines.isEmpty else { return nil }
        // Stable sort so equal times keep their file order.
        let sorted = lines.enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
        return Lyrics(lines: sorted)
    }
}

extension Lyrics {
    /// Index of the last line whose time is at or before `position`, or nil before the first line.
    func index(at position: TimeInterval) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let mid = (low + high) / 2
            if lines[mid].time <= position { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// Time of the first line strictly after `position`, or nil when none is left.
    func nextTime(after position: TimeInterval) -> TimeInterval? {
        lines.first { $0.time > position }?.time
    }
}

enum TextDirection {
    case leftToRight, rightToLeft

    /// Decided by the first strong character; digits, spaces and punctuation are weak and skipped.
    static func of(_ text: String) -> TextDirection {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0660...0x0669, 0x06F0...0x06F9:
                continue // Arabic-Indic digits are weak, like ASCII digits
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF:
                return .rightToLeft
            case 0xD7, 0xF7:
                continue // multiplication and division signs
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x024F:
                return .leftToRight
            default:
                continue
            }
        }
        return .leftToRight
    }
}
