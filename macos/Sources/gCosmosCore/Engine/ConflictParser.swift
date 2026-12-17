import Foundation

public enum ConflictParser {
    private static func normalizeWhitespaceForCompare(_ s: String) -> String {
        s.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func containsConflictMarkers(_ text: String) -> Bool {
        text.split(separator: "\n", omittingEmptySubsequences: false).contains { raw in
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : String(raw)
            return line.hasPrefix("<<<<<<<")
                || line == "======="
                || line.hasPrefix(">>>>>>>")
                || line.hasPrefix("|||||||")
        }
    }

    public static func parseConflictSegments(_ text: String) -> [ConflictSegment] {
        enum State {
            case clean
            case ours(startLine: Int, oursLabel: String, ours: [String])
            case base(startLine: Int, oursLabel: String, ours: [String], base: [String])
            case theirs(startLine: Int, oursLabel: String, ours: [String], base: [String]?, theirs: [String])
        }

        var segments: [ConflictSegment] = []
        var cleanBuf: [String] = []
        var state = State.clean
        var conflictIdx = 0
        var cleanIdx = 0

        func flushClean() {
            if !cleanBuf.isEmpty {
                cleanIdx += 1
                segments.append(.clean(id: "clean-\(cleanIdx)", text: cleanBuf.joined(separator: "\n")))
                cleanBuf.removeAll()
            }
        }

        for (lineIdx, rawSub) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let raw = String(rawSub)
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw

            switch state {
            case .clean:
                if line.hasPrefix("<<<<<<<") {
                    flushClean()
                    let label = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                    state = .ours(startLine: lineIdx + 1, oursLabel: label, ours: [])
                } else {
                    cleanBuf.append(line)
                }

            case .ours(let startLine, let oursLabel, var ours):
                if line.hasPrefix("|||||||") {
                    state = .base(startLine: startLine, oursLabel: oursLabel, ours: ours, base: [])
                } else if line == "=======" {
                    state = .theirs(startLine: startLine, oursLabel: oursLabel, ours: ours, base: nil, theirs: [])
                } else {
                    ours.append(line)
                    state = .ours(startLine: startLine, oursLabel: oursLabel, ours: ours)
                }

            case .base(let startLine, let oursLabel, let ours, var base):
                if line == "=======" {
                    state = .theirs(startLine: startLine, oursLabel: oursLabel, ours: ours, base: base, theirs: [])
                } else {
                    base.append(line)
                    state = .base(startLine: startLine, oursLabel: oursLabel, ours: ours, base: base)
                }

            case .theirs(let startLine, let oursLabel, let ours, let base, var theirs):
                if line.hasPrefix(">>>>>>>") {
                    let theirsLabel = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces)
                    let oursText = ours.joined(separator: "\n")
                    let theirsText = theirs.joined(separator: "\n")
                    let baseText = base?.joined(separator: "\n")
                    let trivial: String? =
                        normalizeWhitespaceForCompare(oursText) == normalizeWhitespaceForCompare(theirsText)
                        ? oursText
                        : nil
                    conflictIdx += 1
                    segments.append(.conflict(
                        id: "conflict-\(conflictIdx)",
                        startLine: startLine,
                        oursLabel: oursLabel,
                        theirsLabel: theirsLabel,
                        oursLines: oursText,
                        baseLines: baseText,
                        theirsLines: theirsText,
                        trivialSuggestion: trivial
                    ))
                    state = .clean
                } else {
                    theirs.append(line)
                    state = .theirs(startLine: startLine, oursLabel: oursLabel, ours: ours, base: base, theirs: theirs)
                }
            }
        }

        flushClean()
        return segments
    }
}
