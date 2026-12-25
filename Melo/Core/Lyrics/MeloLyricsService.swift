import Foundation
import FrontAMPlayer

public struct MeloTimedWord: Equatable, Sendable {
    public let startTime: TimeInterval
    public let duration: TimeInterval
    public let text: String

    public init(startTime: TimeInterval, duration: TimeInterval, text: String) {
        self.startTime = startTime
        self.duration = duration
        self.text = text
    }
}

public struct MeloLyricLine: Equatable, Sendable {
    public let time: TimeInterval
    public let text: String
    public let translation: String
    public let words: [MeloTimedWord]

    public init(time: TimeInterval, text: String, translation: String = "", words: [MeloTimedWord] = []) {
        self.time = time
        self.text = text
        self.translation = translation
        self.words = words
    }
}

public struct MeloParsedLyrics: Equatable, Sendable {
    public let lines: [MeloLyricLine]
    public let plainText: String
    public let source: String

    public init(lines: [MeloLyricLine] = [], plainText: String = "", source: String = "") {
        self.lines = lines
        self.plainText = plainText
        self.source = source
    }

    public var isEmpty: Bool {
        lines.isEmpty && plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var hasWordTiming: Bool {
        lines.contains { !$0.words.isEmpty }
    }

    public func toPlayerLyrics(offsetSeconds: Double = 0) -> PlayerLyrics {
        let converted = lines.enumerated().map { index, line in
            PlayerLyricLine(
                id: index,
                time: max(0, line.time + offsetSeconds),
                text: line.text,
                translation: line.translation
            )
        }
        return PlayerLyrics(lines: converted, plainText: plainText, source: source)
    }
}

public enum MeloLyricsParser {
    /// Parses standard LRC text and merges optional translated LRC lines by nearest timestamp.
    public static func parseLRC(_ raw: String, translation: String? = nil, source: String = "LRC") -> MeloParsedLyrics {
        let primary = parseLRCLines(raw)
        guard !primary.isEmpty else {
            return MeloParsedLyrics(plainText: raw.trimmingCharacters(in: .whitespacesAndNewlines), source: source)
        }
        let translated = translation.map(parseLRCLines) ?? []
        var transByBucket: [Int: String] = [:]
        for item in translated where !item.text.isEmpty {
            transByBucket[Int((item.time * 10).rounded())] = item.text
        }
        let merged = primary.map { line -> MeloLyricLine in
            let bucket = Int((line.time * 10).rounded())
            let trans = transByBucket[bucket]
                ?? transByBucket[bucket - 1]
                ?? transByBucket[bucket + 1]
                ?? ""
            return MeloLyricLine(time: line.time, text: line.text, translation: trans)
        }
        return MeloParsedLyrics(lines: merged, source: source)
    }

    /// Parses Netease YRC word-by-word lyrics: `[lineStartMs,lineDurMs](wordStartMs,wordDurMs,0)word...`
    public static func parseYRC(_ raw: String, translation: String? = nil, source: String = "网易云逐字") -> MeloParsedLyrics {
        let translated = translation.map(parseLRCLines) ?? []
        var transByBucket: [Int: String] = [:]
        for item in translated where !item.text.isEmpty {
            transByBucket[Int((item.time * 10).rounded())] = item.text
        }

        let lineRegex = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
        let wordRegex = try? NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)([^(]*)"#)

        var parsed: [MeloLyricLine] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let lineRegex else { continue }
            let nsLine = trimmed as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = lineRegex.firstMatch(in: trimmed, options: [], range: range),
                  match.numberOfRanges >= 4 else { continue }

            let startMs = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
            let body = nsLine.substring(with: match.range(at: 3))
            let startSec = startMs / 1000.0

            var words: [MeloTimedWord] = []
            var fullText = ""
            if let wordRegex {
                let nsBody = body as NSString
                let matches = wordRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length))
                for m in matches where m.numberOfRanges >= 4 {
                    let ws = (Double(nsBody.substring(with: m.range(at: 1))) ?? startMs) / 1000.0
                    let wd = (Double(nsBody.substring(with: m.range(at: 2))) ?? 0) / 1000.0
                    let token = nsBody.substring(with: m.range(at: 3))
                    words.append(MeloTimedWord(startTime: ws, duration: wd, text: token))
                    fullText += token
                }
            }
            if fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fullText = body.replacingOccurrences(of: #"\(\d+,\d+,\d+\)"#, with: "", options: .regularExpression)
            }
            let bucket = Int((startSec * 10).rounded())
            let trans = transByBucket[bucket] ?? transByBucket[bucket - 1] ?? transByBucket[bucket + 1] ?? ""
            parsed.append(MeloLyricLine(
                time: startSec,
                text: fullText.trimmingCharacters(in: .whitespacesAndNewlines),
                translation: trans,
                words: words
            ))
        }

        parsed.sort { $0.time < $1.time }
        return MeloParsedLyrics(lines: parsed, source: source)
    }

    private static func parseLRCLines(_ raw: String) -> [(time: TimeInterval, text: String)] {
        guard let regex = try? NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]"#) else {
            return []
        }
        var results: [(time: TimeInterval, text: String)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty, let last = matches.last else { continue }
            let textStart = last.range.location + last.range.length
            let text = nsLine.substring(from: textStart).trimmingCharacters(in: .whitespacesAndNewlines)
            for match in matches {
                let min = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let sec = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fracString = nsLine.substring(with: match.range(at: 3))
                    let divisor = fracString.count == 3 ? 1000.0 : (fracString.count == 2 ? 100.0 : 10.0)
                    fraction = (Double(fracString) ?? 0) / divisor
                }
                results.append((time: min * 60.0 + sec + fraction, text: text))
            }
        }
        return results.sorted { $0.time < $1.time }
    }
}

@MainActor @Observable
public final class MeloLyricsService {
    private static let offsetsDefaultsKey = "melo.lyrics.trackOffsets"

    public private(set) var offsets: [String: Double]
    public private(set) var revision = 0
    private var memoryCache: [String: MeloParsedLyrics] = [:]
    private let netease: NeteaseService

    public init(netease: NeteaseService) {
        self.netease = netease
        let stored = UserDefaults.standard.dictionary(forKey: Self.offsetsDefaultsKey) as? [String: Double]
        self.offsets = stored ?? [:]
    }

    public func offset(for trackID: String) -> Double {
        offsets[trackID] ?? 0
    }

    public func adjustOffset(for trackID: String, delta: Double) {
        let next = ((offset(for: trackID) + delta) * 10).rounded() / 10
        offsets[trackID] = min(max(next, -15), 15)
        UserDefaults.standard.set(offsets, forKey: Self.offsetsDefaultsKey)
        revision &+= 1
    }

    public func resetOffset(for trackID: String) {
        offsets.removeValue(forKey: trackID)
        UserDefaults.standard.set(offsets, forKey: Self.offsetsDefaultsKey)
        revision &+= 1
    }

    public func replaceOffsets(_ newOffsets: [String: Double]) {
        offsets = newOffsets
        UserDefaults.standard.set(offsets, forKey: Self.offsetsDefaultsKey)
        revision &+= 1
    }

    public func loadPlayerLyrics(for track: MeloTrack) async -> PlayerLyrics {
        if let cached = memoryCache[track.id] {
            return cached.toPlayerLyrics(offsetSeconds: offset(for: track.id))
        }

        // 1. Local sidecar .lrc next to audio file
        if track.source == .local, let localPath = track.localPath {
            let sidecar = URL(fileURLWithPath: localPath).deletingPathExtension().appendingPathExtension("lrc")
            if let text = try? String(contentsOf: sidecar, encoding: .utf8), !text.isEmpty {
                let parsed = MeloLyricsParser.parseLRC(text, source: "本地 LRC")
                if !parsed.isEmpty {
                    memoryCache[track.id] = parsed
                    return parsed.toPlayerLyrics(offsetSeconds: offset(for: track.id))
                }
            }
        }

        // 2. Netease YRC / LRC + translation
        if track.source == .netease, let rawId = track.rawId, let songID = Int64(rawId) {
            if let parsed = try? await netease.fetchLyrics(songID: songID), !parsed.isEmpty {
                memoryCache[track.id] = parsed
                return parsed.toPlayerLyrics(offsetSeconds: offset(for: track.id))
            }
        }

        // 3. LRCLIB open lyrics fallback
        if let fallback = await fetchFromLRCLIB(track: track), !fallback.isEmpty {
            memoryCache[track.id] = fallback
            return fallback.toPlayerLyrics(offsetSeconds: offset(for: track.id))
        }

        return PlayerLyrics()
    }

    public func importLyricFile(_ url: URL, for trackID: String) throws {
        let needsStop = url.startAccessingSecurityScopedResource()
        defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
        let raw = try String(contentsOf: url, encoding: .utf8)
        let parsed = MeloLyricsParser.parseLRC(raw, source: "手动导入")
        memoryCache[trackID] = parsed
        revision &+= 1
    }

    public func clearCache() {
        memoryCache.removeAll()
        revision &+= 1
    }

    private func fetchFromLRCLIB(track: MeloTrack) async -> MeloParsedLyrics? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        components?.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.resolvedArtistNames.first ?? track.artist),
            URLQueryItem(name: "album_name", value: track.album),
        ]
        if track.durationMs > 0 {
            components?.queryItems?.append(URLQueryItem(name: "duration", value: String(track.durationMs / 1000)))
        }
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Melo-iOS/0.1.0 (https://github.com/wzyzy0v0/Melo-iOS)", forHTTPHeaderField: "User-Agent")

        if let (data, response) = try? await URLSession.shared.data(for: request),
           let http = response as? HTTPURLResponse, http.statusCode == 200,
           let payload = try? JSONDecoder().decode(LRCLIBRecord.self, from: data) {
            if let synced = payload.syncedLyrics, !synced.isEmpty {
                return MeloLyricsParser.parseLRC(synced, source: "LRCLIB")
            }
            if let plain = payload.plainLyrics, !plain.isEmpty {
                return MeloParsedLyrics(plainText: plain, source: "LRCLIB")
            }
        }
        return nil
    }
}

private struct LRCLIBRecord: Decodable {
    let syncedLyrics: String?
    let plainLyrics: String?
}
