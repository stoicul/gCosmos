import Foundation

public enum DiffEngine {
    private static func parseRangeToken(_ token: String) -> (Int, Int)? {
        let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: "-+"))
        if let comma = trimmed.firstIndex(of: ",") {
            let s = String(trimmed[..<comma])
            let l = String(trimmed[trimmed.index(after: comma)...])
            guard let start = Int(s), let len = Int(l) else { return nil }
            return (start, len)
        }
        guard let start = Int(trimmed) else { return nil }
        return (start, 1)
    }

    private static func parseHunkHeader(_ line: String) -> (Int, Int, Int, Int)? {
        guard line.hasPrefix("@@ ") else { return nil }
        let rest = String(line.dropFirst(3))
        guard let endRange = rest.range(of: " @@") else { return nil }
        let coords = String(rest[..<endRange.lowerBound])
        let parts = coords.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count >= 2,
              let (oldStart, oldLines) = parseRangeToken(parts[0]),
              let (newStart, newLines) = parseRangeToken(parts[1]) else {
            return nil
        }
        return (oldStart, oldLines, newStart, newLines)
    }

    /// Computes intra-line character emphasis spans for a 1-to-1 removed/added line pair
    /// using UTF-16 character offsets safe for Swift `String` slicing / `NSString`.
    public static func computeWordSpans(oldLine: String, newLine: String) -> ([WordSpan], [WordSpan]) {
        if oldLine.count > 1000 || newLine.count > 1000 {
            return ([], [])
        }
        let oldClean = oldLine.hasSuffix("\r") ? String(oldLine.dropLast()) : oldLine
        let newClean = newLine.hasSuffix("\r") ? String(newLine.dropLast()) : newLine

        let oldChars = Array(oldClean)
        let newChars = Array(newClean)

        var prefixCount = 0
        while prefixCount < oldChars.count && prefixCount < newChars.count && oldChars[prefixCount] == newChars[prefixCount] {
            prefixCount += 1
        }

        var suffixCount = 0
        while suffixCount + prefixCount < oldChars.count
            && suffixCount + prefixCount < newChars.count
            && oldChars[oldChars.count - 1 - suffixCount] == newChars[newChars.count - 1 - suffixCount]
        {
            suffixCount += 1
        }

        func makeSpans(chars: [Character]) -> [WordSpan] {
            let count = chars.count
            guard count > 0 else { return [] }
            let pref = min(prefixCount, count)
            let suffStart = max(0, count - suffixCount)
            if pref >= suffStart {
                return [WordSpan(start: 0, end: count, emphasized: false)]
            }
            var spans: [WordSpan] = []
            if pref > 0 {
                spans.append(WordSpan(start: 0, end: pref, emphasized: false))
            }
            spans.append(WordSpan(start: pref, end: suffStart, emphasized: true))
            if suffStart < count {
                spans.append(WordSpan(start: suffStart, end: count, emphasized: false))
            }
            return spans
        }

        return (makeSpans(chars: oldChars), makeSpans(chars: newChars))
    }

    private static func annotateIntraLineSpans(_ lines: inout [DiffLine]) {
        var i = 0
        while i < lines.count {
            if lines[i].kind != .removed {
                i += 1
                continue
            }
            let remStart = i
            while i < lines.count && lines[i].kind == .removed {
                i += 1
            }
            let remEnd = i
            let addStart = i
            while i < lines.count && lines[i].kind == .added {
                i += 1
            }
            let addEnd = i

            let pairCount = min(remEnd - remStart, addEnd - addStart)
            if pairCount > 250 { continue }
            for offset in 0..<pairCount {
                let (oldSpans, newSpans) = computeWordSpans(
                    oldLine: lines[remStart + offset].content,
                    newLine: lines[addStart + offset].content
                )
                lines[remStart + offset] = DiffLine(
                    kind: lines[remStart + offset].kind,
                    oldLineNo: lines[remStart + offset].oldLineNo,
                    newLineNo: lines[remStart + offset].newLineNo,
                    content: lines[remStart + offset].content,
                    spans: oldSpans
                )
                lines[addStart + offset] = DiffLine(
                    kind: lines[addStart + offset].kind,
                    oldLineNo: lines[addStart + offset].oldLineNo,
                    newLineNo: lines[addStart + offset].newLineNo,
                    content: lines[addStart + offset].content,
                    spans: newSpans
                )
            }
        }
    }

    public static func parseUnifiedDiff(path: String, rawDiff: String, staged: Bool) -> FileDiff {
        var isBinary = false
        var oldPath: String?
        var additions = 0
        var deletions = 0
        var hunks: [DiffHunk] = []

        var curIndex = 0
        var curHeader = ""
        var curOldStart = 0
        var curOldLines = 0
        var curNewStart = 0
        var curNewLines = 0
        var curLines: [DiffLine] = []
        var hasCurrentHunk = false
        var oldCursor = 0
        var newCursor = 0
        var inHunk = false

        func flushHunk() {
            guard hasCurrentHunk else { return }
            annotateIntraLineSpans(&curLines)
            hunks.append(DiffHunk(
                index: curIndex,
                header: curHeader,
                oldStart: curOldStart,
                oldLines: curOldLines,
                newStart: curNewStart,
                newLines: curNewLines,
                lines: curLines
            ))
            hasCurrentHunk = false
            curLines = []
        }

        for rawLineSub in rawDiff.split(separator: "\n", omittingEmptySubsequences: false) {
            let rawLine = String(rawLineSub)
            let lineNoCr = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine

            if !inHunk {
                if lineNoCr.hasPrefix("Binary files ") || lineNoCr == "GIT binary patch" {
                    isBinary = true
                } else if lineNoCr.hasPrefix("rename from ") {
                    oldPath = String(lineNoCr.dropFirst("rename from ".count))
                }
            }

            if let (os, ol, ns, nl) = parseHunkHeader(lineNoCr) {
                flushHunk()
                inHunk = true
                hasCurrentHunk = true
                curIndex = hunks.count
                curHeader = lineNoCr
                curOldStart = os
                curOldLines = ol
                curNewStart = ns
                curNewLines = nl
                oldCursor = os
                newCursor = ns
                continue
            }

            guard hasCurrentHunk else { continue }
            if rawLine.hasPrefix("\\ No newline at end of file") {
                continue
            }

            if rawLine.hasPrefix("+") {
                additions += 1
                curLines.append(DiffLine(
                    kind: .added,
                    oldLineNo: nil,
                    newLineNo: newCursor,
                    content: String(rawLine.dropFirst())
                ))
                newCursor += 1
            } else if rawLine.hasPrefix("-") {
                deletions += 1
                curLines.append(DiffLine(
                    kind: .removed,
                    oldLineNo: oldCursor,
                    newLineNo: nil,
                    content: String(rawLine.dropFirst())
                ))
                oldCursor += 1
            } else if rawLine.hasPrefix(" ") {
                curLines.append(DiffLine(
                    kind: .context,
                    oldLineNo: oldCursor,
                    newLineNo: newCursor,
                    content: String(rawLine.dropFirst())
                ))
                oldCursor += 1
                newCursor += 1
            }
        }

        flushHunk()

        return FileDiff(
            path: path,
            oldPath: oldPath,
            isBinary: isBinary,
            staged: staged,
            additions: additions,
            deletions: deletions,
            hunks: hunks,
            rawPatch: rawDiff
        )
    }

    public static func synthesizeUntrackedFileDiff(path: String, data: Data) -> FileDiff {
        let isBinary = data.prefix(8192).contains(0)
        if isBinary {
            return FileDiff(
                path: path,
                oldPath: nil,
                isBinary: true,
                staged: false,
                additions: 0,
                deletions: 0,
                hunks: [],
                rawPatch: ""
            )
        }

        let text = String(decoding: data, as: UTF8.self)
        var rawLines = text.isEmpty ? [] : text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if text.hasSuffix("\n") && rawLines.last == "" {
            rawLines.removeLast()
        }

        let lines = rawLines.enumerated().map { idx, line in
            DiffLine(kind: .added, oldLineNo: nil, newLineNo: idx + 1, content: line)
        }
        let additions = lines.count
        let hunks: [DiffHunk] = additions > 0 ? [
            DiffHunk(
                index: 0,
                header: "@@ -0,0 +1,\(additions) @@",
                oldStart: 0,
                oldLines: 0,
                newStart: 1,
                newLines: additions,
                lines: lines
            )
        ] : []

        return FileDiff(
            path: path,
            oldPath: nil,
            isBinary: false,
            staged: false,
            additions: additions,
            deletions: 0,
            hunks: hunks,
            rawPatch: ""
        )
    }

    private static func patchFileHeaders(_ fileDiff: FileDiff, _ hunk: DiffHunk) -> (String, String) {
        let oldHdr = (hunk.oldStart == 0 && hunk.oldLines == 0)
            ? "--- /dev/null"
            : "--- a/\(fileDiff.oldPath ?? fileDiff.path)"
        let newHdr = (hunk.newStart == 0 && hunk.newLines == 0)
            ? "+++ /dev/null"
            : "+++ b/\(fileDiff.path)"
        return (oldHdr, newHdr)
    }

    public static func buildHunkPatch(fileDiff: FileDiff, hunkIndex: Int) -> String? {
        guard hunkIndex >= 0 && hunkIndex < fileDiff.hunks.count else { return nil }
        let hunk = fileDiff.hunks[hunkIndex]
        let (oldHdr, newHdr) = patchFileHeaders(fileDiff, hunk)
        var out = "\(oldHdr)\n\(newHdr)\n@@ -\(hunk.oldStart),\(hunk.oldLines) +\(hunk.newStart),\(hunk.newLines) @@\n"
        for line in hunk.lines {
            let prefix: String
            switch line.kind {
            case .context: prefix = " "
            case .added: prefix = "+"
            case .removed: prefix = "-"
            }
            out += prefix + line.content + "\n"
        }
        return out
    }

    public static func buildLineSelectionPatch(
        fileDiff: FileDiff,
        hunkIndex: Int,
        selectedIndices: [Int],
        reverse: Bool
    ) -> String? {
        guard hunkIndex >= 0 && hunkIndex < fileDiff.hunks.count else { return nil }
        let hunk = fileDiff.hunks[hunkIndex]
        let selected = Set(selectedIndices)
        guard !selected.isEmpty else { return nil }

        var bodyLines: [(Character, String)] = []
        var oldCount = 0
        var newCount = 0
        var hasChange = false

        for (idx, line) in hunk.lines.enumerated() {
            let isSelected = selected.contains(idx)
            switch line.kind {
            case .context:
                bodyLines.append((" ", line.content))
                oldCount += 1
                newCount += 1
            case .added:
                if isSelected {
                    bodyLines.append(("+", line.content))
                    newCount += 1
                    hasChange = true
                } else if reverse {
                    bodyLines.append((" ", line.content))
                    oldCount += 1
                    newCount += 1
                }
            case .removed:
                if isSelected {
                    bodyLines.append(("-", line.content))
                    oldCount += 1
                    hasChange = true
                } else if !reverse {
                    bodyLines.append((" ", line.content))
                    oldCount += 1
                    newCount += 1
                }
            }
        }

        guard hasChange else { return nil }
        let (oldHdr, newHdr) = patchFileHeaders(fileDiff, hunk)
        var out = "\(oldHdr)\n\(newHdr)\n@@ -\(hunk.oldStart),\(oldCount) +\(hunk.newStart),\(newCount) @@\n"
        for (prefix, content) in bodyLines {
            out.append(prefix)
            out += content
            out.append("\n")
        }
        return out
    }

    public static func extractFileDiffFromPatch(multiPatch: String, targetPath: String) -> String {
        let normTarget = targetPath.replacingOccurrences(of: "\\", with: "/")
        let bNeedle = " b/\(normTarget)"
        let aNeedle = " a/\(normTarget) "

        var current = ""
        var matched = false
        for rawLine in multiPatch.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.hasPrefix("diff --git ") {
                if matched && !current.isEmpty {
                    return current
                }
                current = ""
                let header = line.hasSuffix("\r") ? String(line.dropLast()) : line
                let tokens = header.split(whereSeparator: \.isWhitespace).map(String.init)
                matched = header.hasSuffix(bNeedle)
                    || header.contains(aNeedle)
                    || tokens.contains(where: { tok in
                        var clean = tok
                        if clean.hasPrefix("b/") || clean.hasPrefix("a/") {
                            clean = String(clean.dropFirst(2))
                        }
                        return clean == normTarget
                    })
            }
            if matched {
                current += line + "\n"
            }
        }
        return matched ? current : ""
    }
}
