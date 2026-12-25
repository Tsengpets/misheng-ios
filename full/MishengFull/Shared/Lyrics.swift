import Foundation

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

enum LyricsParser {
    private static let timeRegex = try! NSRegularExpression(
        pattern: "\\[(\\d{1,2}):(\\d{2})(?:[.:](\\d{1,3}))?\\]"
    )

    static func parse(_ raw: String) -> [LyricLine] {
        guard !raw.isEmpty else { return [] }
        var rows: [(Double, String)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let ns = line as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            let matches = timeRegex.matches(in: line, range: fullRange)
            if matches.isEmpty { continue }
            let content = timeRegex
                .stringByReplacingMatches(in: line, options: [], range: fullRange, withTemplate: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if content.isEmpty { continue }
            for m in matches {
                let minStr = ns.substring(with: m.range(at: 1))
                let secStr = ns.substring(with: m.range(at: 2))
                guard let minutes = Double(minStr), let seconds = Double(secStr) else { continue }
                var t = minutes * 60 + seconds
                if m.range(at: 3).location != NSNotFound {
                    let frac = ns.substring(with: m.range(at: 3))
                    if let v = Double("0." + frac) { t += v }
                }
                rows.append((t, content))
            }
        }
        rows.sort { $0.0 < $1.0 }
        return rows.enumerated().map { index, item in
            LyricLine(id: index, time: item.0, text: item.1)
        }
    }
}
