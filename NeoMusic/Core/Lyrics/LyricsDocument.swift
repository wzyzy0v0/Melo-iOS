import Foundation

struct LyricsWord: Equatable, Sendable {
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String
}

struct LyricsLine: Identifiable, Equatable, Sendable {
    let id: Int
    let time: TimeInterval
    var endTime: TimeInterval? = nil
    let text: String
    var translation: String = ""
    var words: [LyricsWord] = []
}

struct LyricsDocument: Equatable, Sendable {
    var lines: [LyricsLine] = []
    var plainText = ""
    var source = ""
    var isEmpty: Bool {
        if lines.isEmpty { return plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return lines.allSatisfy {
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private struct ParsedEntry {
        let rawTime: TimeInterval
        let time: TimeInterval
        let text: String
    }

    private struct ParsedLineTokens {
        let times: [TimeInterval]
        let remainder: String
        let metadataOnly: Bool
        let offsetSeconds: Double?
    }

    private static let translationMatchToleranceMS = 50
    private typealias TimedText = (index: Int, ms: Int, text: String)

    static func parse(_ text: String) -> Self {
        let timeline = Timeline(text)
        return timeline.document(in: timeline.tokens.indices)
    }

    static let storedTranslationMarker = "[neomusic:translation]"

    static func storedText(original: String, translation: String) -> String {
        let translation = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translation.isEmpty else { return original }
        return original + "\n" + storedTranslationMarker + "\n" + translation
    }

    static func decodeStored(_ text: String) -> Self {
        decodeSingleStream(text, source: "")
    }

    static func merge(original: String, translation: String, source: String = "") -> Self {
        let cleanedOriginal = sanitizeJSONCreditLines(original)
        let cleanedTranslation = sanitizeJSONCreditLines(translation)
        if let enhanced = parseEnhancedLRC(cleanedOriginal, translation: cleanedTranslation, source: source),
           !enhanced.lines.isEmpty {
            return enhanced
        }
        let translated = parse(cleanedTranslation)
        let hasTranslatedLines = translated.lines.contains { !$0.text.isEmpty }
        guard hasTranslatedLines else {
            return decodeSingleStream(cleanedOriginal, source: source)
        }
        let base = parse(cleanedOriginal)
        guard !base.lines.isEmpty else { return base }
        let lines = attachTranslations(base.lines, from: translated.lines)
        return Self(lines: lines, plainText: lines.map(\.text).joined(separator: "\n"), source: source)
    }

    static func parseYRC(_ raw: String, translation: String = "", source: String = "") -> Self {
        let cleaned = sanitizeJSONCreditLines(raw)
        let linePattern = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
        let wordPattern = try? NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)([^\(]*)"#)
        var parsed: [LyricsLine] = []
        let rows = cleaned.split(whereSeparator: \.isNewline)
        for row in rows {
            let trimmed = String(row).trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  let lp = linePattern,
                  let lm = lp.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)),
                  lm.numberOfRanges >= 4 else { continue }
            let ns = trimmed as NSString
            let startMs = Double(ns.substring(with: lm.range(at: 1))) ?? 0
            let durMs = Double(ns.substring(with: lm.range(at: 2))) ?? 0
            let body = ns.substring(with: lm.range(at: 3))
            guard let wp = wordPattern else { continue }
            let bodyNS = body as NSString
            let matches = wp.matches(in: body, range: NSRange(location: 0, length: bodyNS.length))
            var words: [LyricsWord] = []
            var lineText = ""
            for wm in matches where wm.numberOfRanges >= 4 {
                let wStart = (Double(bodyNS.substring(with: wm.range(at: 1))) ?? startMs) / 1000.0
                let wDur = (Double(bodyNS.substring(with: wm.range(at: 2))) ?? 0) / 1000.0
                let wText = bodyNS.substring(with: wm.range(at: 3))
                if !wText.isEmpty {
                    words.append(LyricsWord(startTime: wStart, endTime: max(wStart, wStart + wDur), text: wText))
                    lineText.append(wText)
                }
            }
            guard !lineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let lineStart = startMs / 1000.0
            let lineEnd = max(lineStart, (startMs + durMs) / 1000.0)
            parsed.append(LyricsLine(id: parsed.count, time: lineStart, endTime: lineEnd, text: lineText, words: words))
        }
        guard !parsed.isEmpty else { return Self(source: source) }
        parsed.sort { $0.time < $1.time }
        let reindexed = parsed.enumerated().map { idx, line in
            LyricsLine(id: idx, time: line.time, endTime: line.endTime, text: line.text, translation: line.translation, words: line.words)
        }
        let cleanedTrans = sanitizeJSONCreditLines(translation)
        let transDoc = parse(cleanedTrans)
        let finalLines = transDoc.lines.contains(where: { !$0.text.isEmpty })
            ? attachTranslationsFlexible(reindexed, from: transDoc.lines, toleranceMS: 650)
            : reindexed
        return Self(lines: finalLines, plainText: finalLines.map(\.text).joined(separator: "\n"), source: source)
    }

    private static func parseEnhancedLRC(_ raw: String, translation: String, source: String) -> Self? {
        guard raw.contains("<") else { return nil }
        let linePattern = try? NSRegularExpression(pattern: #"^\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\](.*)$"#)
        let wordPattern = try? NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?>([^<]*)"#)
        var parsed: [LyricsLine] = []
        for row in raw.split(whereSeparator: \.isNewline) {
            let trimmed = String(row).trimmingCharacters(in: .whitespaces)
            guard let lp = linePattern,
                  let lm = lp.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)),
                  lm.numberOfRanges >= 5 else { continue }
            let ns = trimmed as NSString
            let rest = ns.substring(with: lm.range(at: 4))
            guard rest.contains("<"), let wp = wordPattern else { continue }
            let lineStart = parseSimpleTime(
                min: ns.substring(with: lm.range(at: 1)),
                sec: ns.substring(with: lm.range(at: 2)),
                frac: lm.range(at: 3).location != NSNotFound ? ns.substring(with: lm.range(at: 3)) : nil
            )
            let restNS = rest as NSString
            let wMatches = wp.matches(in: rest, range: NSRange(location: 0, length: restNS.length))
            var words: [LyricsWord] = []
            for wm in wMatches where wm.numberOfRanges >= 5 {
                let wt = parseSimpleTime(
                    min: restNS.substring(with: wm.range(at: 1)),
                    sec: restNS.substring(with: wm.range(at: 2)),
                    frac: wm.range(at: 3).location != NSNotFound ? restNS.substring(with: wm.range(at: 3)) : nil
                )
                let text = restNS.substring(with: wm.range(at: 4))
                if !text.isEmpty {
                    words.append(LyricsWord(startTime: wt, endTime: wt, text: text))
                }
            }
            guard !words.isEmpty else { continue }
            for i in words.indices {
                let end = i + 1 < words.count ? words[i + 1].startTime : words[i].startTime + 0.45
                words[i] = LyricsWord(startTime: words[i].startTime, endTime: max(words[i].startTime, end), text: words[i].text)
            }
            let joined = words.map(\.text).joined()
            parsed.append(LyricsLine(id: parsed.count, time: lineStart, endTime: words.last?.endTime, text: joined, words: words))
        }
        guard !parsed.isEmpty else { return nil }
        let transDoc = parse(translation)
        let finalLines = transDoc.lines.contains(where: { !$0.text.isEmpty })
            ? attachTranslationsFlexible(parsed, from: transDoc.lines, toleranceMS: 650)
            : parsed
        return Self(lines: finalLines, plainText: finalLines.map(\.text).joined(separator: "\n"), source: source)
    }

    private static func parseSimpleTime(min: String, sec: String, frac: String?) -> TimeInterval {
        let m = Double(min) ?? 0
        let s = Double(sec) ?? 0
        var ms: Double = 0
        if let frac, !frac.isEmpty {
            let padded = frac.count == 2 ? (frac + "0") : String(frac.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
            ms = Double(padded) ?? 0
        }
        return m * 60 + s + ms / 1000.0
    }

    private static let creditNoisePattern = try? NSRegularExpression(
        pattern: #"(营销运营|项目总监|项目协力|项目统筹|音乐发行|出品人|出品方|统筹|宣传|企划|视觉|平面|美术|文案|版权|OP\s*[:：]|SP\s*[:：]|ISRC|母带工程|录音室|混音室|艺人统筹|监制|发行方|制作公司|推广|合作)"#,
        options: .caseInsensitive
    )

    private static func sanitizeJSONCreditLines(_ raw: String) -> String {
        guard raw.contains("{\"") else { return raw }
        var output: [String] = []
        let prefixRegex = try? NSRegularExpression(pattern: #"^(\[\d{1,3}:\d{2}(?:\.\d{1,3})?\])\s*(\{.*\})$"#)
        for line in raw.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = String(line).trimmingCharacters(in: .whitespaces)
            var prefix: String?
            var candidate = trimmed
            if let pr = prefixRegex,
               let m = pr.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)),
               m.numberOfRanges >= 3 {
                let ns = trimmed as NSString
                prefix = ns.substring(with: m.range(at: 1))
                candidate = ns.substring(with: m.range(at: 2))
            }
            if candidate.hasPrefix("{"), candidate.hasSuffix("}"),
               (candidate.contains("\"c\"") || candidate.contains("\"tx\"")) {
                guard let data = candidate.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let parts = obj["c"] as? [[String: Any]] else {
                    continue
                }
                let text = parts.compactMap { $0["tx"] as? String }.joined()
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty || text.contains("http://") || text.contains("https://") { continue }
                if let noise = creditNoisePattern,
                   noise.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
                    continue
                }
                if let tVal = (obj["t"] as? NSNumber)?.intValue, tVal >= 0 {
                    let mm = tVal / 60000
                    let ss = (tVal % 60000) / 1000
                    let cs = (tVal % 1000) / 10
                    let tag = prefix ?? String(format: "[%02d:%02d.%02d]", mm, ss, cs)
                    output.append("\(tag)\(text)")
                }
                continue
            }
            output.append(String(line))
        }
        return output.joined(separator: "\n")
    }

    private static func attachTranslationsFlexible(_ baseLines: [LyricsLine], from translatedLines: [LyricsLine], toleranceMS: Int) -> [LyricsLine] {
        let nonEmptyTranslated = translatedLines.filter { !$0.text.isEmpty }
        return baseLines.map { line in
            let lineMS = Int((line.time * 1000).rounded())
            var bestText = ""
            var bestDiff = toleranceMS + 1
            for cand in nonEmptyTranslated {
                let diff = abs(Int((cand.time * 1000).rounded()) - lineMS)
                if diff < bestDiff {
                    bestDiff = diff
                    bestText = cand.text
                }
            }
            var copy = line
            copy.translation = bestText
            return copy
        }
    }

    private static func decodeSingleStream(_ text: String, source: String) -> Self {
        let normalized = text
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false)

        if let markerIndex = rawLines.firstIndex(where: {
            $0.trimmingCharacters(in: .whitespaces) == storedTranslationMarker
        }) {
            let original = rawLines[..<markerIndex].joined(separator: "\n")
            let translation = rawLines[(markerIndex + 1)...].joined(separator: "\n")
            return merge(original: original, translation: translation, source: source)
        }

        let timeline = Timeline(rawLines: rawLines)
        if let split = timeline.stackedSplit() {
            let base = timeline.document(in: 0..<split)
            let translation = timeline.document(in: split..<timeline.tokens.count)
            let lines = attachTranslations(base.lines, from: translation.lines)
            return Self(lines: lines, plainText: lines.map(\.text).joined(separator: "\n"), source: source)
        }

        let range = timeline.tokens.indices
        let entries = timeline.entries(in: range)
        if let folded = foldInterleavedTranslations(entries) {
            return Self(lines: folded, plainText: folded.map(\.text).joined(separator: "\n"), source: source)
        }
        return timeline.document(from: entries, rows: range, source: source)
    }

    private struct Timeline {
        struct IndexedEntry {
            let row: Int
            let time: TimeInterval
            let text: String
        }

        struct Segment {
            var offset: Double?
            var maximumTime: TimeInterval?
            var nonEmptyCount = 0

            mutating func include(_ token: ParsedLineTokens, latest: Bool) {
                if let offset = token.offsetSeconds, latest || self.offset == nil { self.offset = offset }
                if let time = token.times.max() {
                    maximumTime = max(maximumTime ?? time, time)
                    if !token.remainder.isEmpty { nonEmptyCount += token.times.count }
                }
            }

            var appliedOffset: Double {
                guard let offset, let maximumTime, milliseconds(max(0, maximumTime - offset)) != nil else { return 0 }
                return offset
            }
        }

        let tokens: [ParsedLineTokens]
        let indexed: [IndexedEntry]

        init(_ text: String) {
            let cleaned = text.contains("\u{FEFF}") ? text.replacingOccurrences(of: "\u{FEFF}", with: "") : text
            let lines = cleaned.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            self.init(rawLines: lines)
        }

        init(rawLines: [Substring]) {
            tokens = rawLines.map(parseLineTokens)
            var items: [IndexedEntry] = []
            items.reserveCapacity(tokens.count)
            for (row, token) in tokens.enumerated() {
                for time in token.times {
                    items.append(IndexedEntry(row: row, time: time, text: token.remainder))
                }
            }
            items.sort { $0.time < $1.time }
            indexed = items
        }

        func entries(in rows: Range<Int>) -> [ParsedEntry] {
            let segment = tokens[rows].reduce(into: Segment()) { $0.include($1, latest: true) }
            let offset = segment.appliedOffset
            return indexed.compactMap { entry in
                guard rows.contains(entry.row) else { return nil }
                return ParsedEntry(rawTime: entry.time, time: max(0, entry.time - offset), text: entry.text)
            }
        }

        func document(in rows: Range<Int>, source: String = "") -> LyricsDocument {
            document(from: entries(in: rows), rows: rows, source: source)
        }

        func document(from entries: [ParsedEntry], rows: Range<Int>, source: String = "") -> LyricsDocument {
            let lines = entries.enumerated().map { index, entry in
                LyricsLine(id: index, time: entry.time, text: entry.text)
            }
            let plain = lines.isEmpty ? tokens[rows].compactMap { token in
                token.times.isEmpty && !token.metadataOnly && !token.remainder.isEmpty ? token.remainder : nil
            } : lines.map(\.text)
            return LyricsDocument(lines: lines, plainText: plain.joined(separator: "\n"), source: source)
        }

        func stackedSplit() -> Int? {
            var maxSeenEarliest: TimeInterval?
            var splitStart = 0
            var splits: [Int] = []
            for (row, token) in tokens.enumerated() {
                if let earliest = token.times.min() {
                    if let previousMax = maxSeenEarliest, earliest < previousMax - 0.001, splits.last != splitStart {
                        splits.append(splitStart)
                    }
                    maxSeenEarliest = max(maxSeenEarliest ?? earliest, earliest)
                } else if token.metadataOnly || token.remainder.isEmpty {
                    continue
                }
                splitStart = row + 1
            }
            guard !splits.isEmpty else { return nil }

            var candidateSuffixes: [Int: Segment] = [:]
            var suffix = Segment()
            var nextSplit = splits.last
            var remainingSplits = splits.dropLast()
            for row in tokens.indices.reversed() {
                suffix.include(tokens[row], latest: false)
                if row == nextSplit {
                    candidateSuffixes[row] = suffix
                    nextSplit = remainingSplits.popLast()
                    if nextSplit == nil { break }
                }
            }

            let timedText = indexed.filter { !$0.text.isEmpty }
            var prefix = Segment()
            var prefixEnd = 0
            for split in splits {
                for row in prefixEnd..<split { prefix.include(tokens[row], latest: true) }
                prefixEnd = split
                guard prefix.nonEmptyCount > 0, let suffix = candidateSuffixes[split], suffix.nonEmptyCount > 0 else { continue }
                if qualifies(split: split, prefix: prefix, suffix: suffix, timedText: timedText) { return split }
            }
            return nil
        }

        private func qualifies(split: Int, prefix: Segment, suffix: Segment, timedText: [IndexedEntry]) -> Bool {
            let baseOffset = prefix.appliedOffset
            let translationOffset = suffix.appliedOffset
            let tolerance = translationMatchToleranceMS
            let maxMisses = suffix.nonEmptyCount / 4
            let requiredMatches = suffix.nonEmptyCount - maxMisses
            let count = timedText.count
            var matched = 0, missed = 0, nonzero = 0
            var lower = 0
            for translation in timedText where translation.row >= split {
                guard let target = milliseconds(max(0, translation.time - translationOffset)) else { continue }
                let earliest = target - tolerance
                while lower < count {
                    let ms = milliseconds(max(0, timedText[lower].time - baseOffset)) ?? Int.max
                    if ms < earliest { lower += 1 } else { break }
                }
                var hasMatch = false
                var scan = lower
                while scan < count {
                    let item = timedText[scan]
                    guard let ms = milliseconds(max(0, item.time - baseOffset)), ms - target <= tolerance else { break }
                    if item.row < split && item.text != translation.text {
                        hasMatch = true
                        break
                    }
                    scan += 1
                }
                if hasMatch {
                    matched += 1
                    if target > 0 { nonzero += 1 }
                } else {
                    missed += 1
                    if missed > maxMisses { return false }
                }
                if matched >= requiredMatches && nonzero >= 2 { return true }
            }
            guard matched >= requiredMatches, nonzero == 1, suffix.nonEmptyCount == 1,
                  let first = timedText.first(where: { $0.row < split }),
                  let last = timedText.last(where: { $0.row < split }) else { return false }
            return milliseconds(max(0, first.time - baseOffset)) == milliseconds(max(0, last.time - baseOffset))
        }
    }

    private static let metadataTagKeys: Set<String> = ["ar", "al", "ti", "by", "length"]

    private static func trimWhitespace(_ s: Substring) -> Substring {
        var start = s.startIndex
        var end = s.endIndex
        while start < end, s[start].isWhitespace { start = s.index(after: start) }
        while end > start {
            let prev = s.index(before: end)
            if s[prev].isWhitespace { end = prev } else { break }
        }
        return s[start..<end]
    }

    private static func parseLineTokens(_ raw: Substring) -> ParsedLineTokens {
        var remainder = trimWhitespace(raw)
        var times: [TimeInterval] = []
        var metadataOnly = false
        var offsetSeconds: Double?
        while remainder.first == "[", let end = remainder.firstIndex(of: "]") {
            let token = remainder[remainder.index(after: remainder.startIndex)..<end]
            guard let colon = token.firstIndex(of: ":") else { break }
            let key = token[..<colon]
            let val = token[token.index(after: colon)...]
            if key.caseInsensitiveCompare("offset") == .orderedSame {
                if let value = Double(trimWhitespace(val)),
                   Int(exactly: value.rounded()) != nil {
                    offsetSeconds = value / 1000
                }
                metadataOnly = true
            } else if let timestamp = parseTimestamp(minutesPart: key, secondsPart: val) {
                times.append(timestamp)
            } else if key.count <= 6, metadataTagKeys.contains(key.lowercased()) {
                metadataOnly = true
            } else { break }
            remainder = trimWhitespace(remainder[remainder.index(after: end)...])
        }
        return ParsedLineTokens(times: times, remainder: String(remainder), metadataOnly: metadataOnly, offsetSeconds: offsetSeconds)
    }

    private static func parseTimestamp(minutesPart: Substring, secondsPart: Substring) -> TimeInterval? {
        guard let minutes = Double(minutesPart), minutes >= 0, minutes.isFinite else { return nil }
        let seconds: Double
        if let value = Double(secondsPart) {
            seconds = value
        } else {
            let subparts = secondsPart.split(separator: ":", omittingEmptySubsequences: false)
            guard subparts.count == 2,
                  !subparts[0].isEmpty, !subparts[1].isEmpty, subparts[1].count <= 3,
                  subparts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
                  subparts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Double("\(subparts[0]).\(subparts[1])") else { return nil }
            seconds = value
        }
        guard seconds >= 0, seconds < 60 else { return nil }
        let time = minutes * 60 + seconds
        return milliseconds(time) == nil ? nil : time
    }

    private static func milliseconds(_ time: TimeInterval) -> Int? {
        Int(exactly: (time * 1000).rounded())
    }

    private static func timedText(_ lines: [LyricsLine]) -> [TimedText] {
        lines.enumerated().compactMap { index, line in
            guard !line.text.isEmpty, let ms = milliseconds(line.time) else { return nil }
            return (index, ms, line.text)
        }
    }

    private static func nearbyText(in lines: [TimedText], at ms: Int) -> ArraySlice<TimedText> {
        var lower = 0
        var upper = lines.count
        let earliest = ms - translationMatchToleranceMS
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if lines[middle].ms < earliest {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lines[lower...].prefix { $0.ms - ms <= translationMatchToleranceMS }
    }

    private static func deduplicated(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    private static func attachTranslations(_ baseLines: [LyricsLine], from translatedLines: [LyricsLine]) -> [LyricsLine] {
        let nonEmptyTranslated = timedText(translatedLines)
        let eligibleBase = timedText(baseLines)
        var matchedByBaseIndex: [String] = Array(repeating: "", count: baseLines.count)

        if !nonEmptyTranslated.isEmpty, !eligibleBase.isEmpty {
            struct CandidatePair {
                let baseIndex: Int
                let transPosition: Int
                let distance: Int
                let text: String
            }

            var candidates: [CandidatePair] = []
            candidates.reserveCapacity(nonEmptyTranslated.count * 2)
            for (transPos, item) in nonEmptyTranslated.enumerated() {
                for candidate in nearbyText(in: eligibleBase, at: item.ms) where candidate.text != item.text {
                    let distance = abs(candidate.ms - item.ms)
                    if distance <= translationMatchToleranceMS {
                        candidates.append(CandidatePair(
                            baseIndex: candidate.index,
                            transPosition: transPos,
                            distance: distance,
                            text: item.text
                        ))
                    }
                }
            }

            candidates.sort { lhs, rhs in
                if lhs.distance != rhs.distance { return lhs.distance < rhs.distance }
                if lhs.baseIndex != rhs.baseIndex { return lhs.baseIndex < rhs.baseIndex }
                return lhs.transPosition < rhs.transPosition
            }

            var usedBase = Set<Int>()
            var usedTrans = Set<Int>()
            for pair in candidates {
                guard !usedBase.contains(pair.baseIndex), !usedTrans.contains(pair.transPosition) else { continue }
                usedBase.insert(pair.baseIndex)
                usedTrans.insert(pair.transPosition)
                matchedByBaseIndex[pair.baseIndex] = pair.text
            }
        }

        return baseLines.enumerated().map { index, line in
            LyricsLine(
                id: line.id,
                time: line.time,
                text: line.text,
                translation: matchedByBaseIndex[index]
            )
        }
    }

    private static func foldInterleavedTranslations(_ entries: [ParsedEntry]) -> [LyricsLine]? {
        guard entries.count >= 2 else { return nil }
        struct Group {
            let rawMS: Int
            let time: TimeInterval
            var texts: [String]
        }
        var groups: [Group] = []
        groups.reserveCapacity(entries.count)
        for entry in entries {
            guard let rawMS = milliseconds(entry.rawTime) else { continue }
            if let lastIndex = groups.indices.last, groups[lastIndex].rawMS == rawMS {
                groups[lastIndex].texts.append(entry.text)
            } else {
                groups.append(Group(rawMS: rawMS, time: entry.time, texts: [entry.text]))
            }
        }

        var nonZeroNonEmptyGroups = 0
        var nonZeroPairedGroups = 0
        let distinctTextsPerGroup: [[String]] = groups.map { group in
            let distinct = deduplicated(group.texts.filter { !$0.isEmpty })
            if group.rawMS > 0, !distinct.isEmpty {
                nonZeroNonEmptyGroups += 1
                if distinct.count >= 2 { nonZeroPairedGroups += 1 }
            }
            return distinct
        }

        let qualifies = nonZeroPairedGroups >= 2
            || (nonZeroPairedGroups == 1 && nonZeroNonEmptyGroups == 1)
        guard qualifies else { return nil }

        return groups.enumerated().map { index, group in
            let distinct = distinctTextsPerGroup[index]
            let primary = distinct.first ?? ""
            let translation = distinct.dropFirst().joined(separator: "\n")
            return LyricsLine(id: index, time: group.time, text: primary, translation: translation)
        }
    }
}
