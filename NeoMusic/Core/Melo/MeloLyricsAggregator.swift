import Foundation
import Observation

public enum MeloLyricProviderID: String, CaseIterable, Sendable {
    case native
    case qq
    case kugou
    case lrclib

    public var displayName: String {
        switch self {
        case .native: "网易云音乐"
        case .qq: "QQ 音乐"
        case .kugou: "酷狗音乐"
        case .lrclib: "LRCLIB"
        }
    }
}

public struct MeloLyricCandidatePayload: Equatable, Sendable {
    public let provider: MeloLyricProviderID
    public let label: String
    public let original: String
    public let translation: String
    public let yrc: String
    public let yrcTranslation: String
    public let matchScore: Double
    public let qualityScore: Double
    public let isExactNative: Bool

    public var totalScore: Double {
        matchScore + qualityScore + (isExactNative ? 95 : 0)
    }

    public init(
        provider: MeloLyricProviderID,
        label: String,
        original: String,
        translation: String = "",
        yrc: String = "",
        yrcTranslation: String = "",
        matchScore: Double = 0,
        qualityScore: Double = 0,
        isExactNative: Bool = false
    ) {
        self.provider = provider
        self.label = label
        self.original = original
        self.translation = translation
        self.yrc = yrc
        self.yrcTranslation = yrcTranslation
        self.matchScore = matchScore
        self.qualityScore = qualityScore
        self.isExactNative = isExactNative
    }
}

@MainActor @Observable
public final class MeloBestLyricsCache {
    public static let shared = MeloBestLyricsCache()

    private var cache: [String: MeloLyricCandidatePayload] = [:]

    private init() {}

    public func best(for trackID: String) -> MeloLyricCandidatePayload? {
        cache[trackID]
    }

    public func update(_ candidate: MeloLyricCandidatePayload, for trackID: String) {
        if let existing = cache[trackID], existing.totalScore >= candidate.totalScore {
            return
        }
        cache[trackID] = candidate
    }

    public func clear(for trackID: String) {
        cache.removeValue(forKey: trackID)
    }
}

public enum MeloLyricsScoring {
    private static let creditNoise = try? NSRegularExpression(
        pattern: #"^(纯音乐|暂无歌词|作词|作曲|编曲|制作人|混音|母带)\s*[:：]?"#,
        options: .caseInsensitive
    )

    public static func normalize(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: #"[\s\-_()（）【】\[\].,·'"!?！？/\\]+"#, with: "", options: .regularExpression)
    }

    public static func metadataScore(
        candidateTitle: String,
        candidateArtist: String,
        candidateDurationSeconds: Int,
        targetTitle: String,
        targetArtist: String,
        targetDurationSeconds: Int
    ) -> Double {
        let nt = normalize(targetTitle)
        let ct = normalize(candidateTitle)
        let na = normalize(targetArtist)
        let ca = normalize(candidateArtist)
        var score: Double = 0
        if !nt.isEmpty {
            if ct == nt { score += 60 }
            else if ct.contains(nt) || nt.contains(ct) { score += 28 }
            else { score -= 45 }
        }
        if !na.isEmpty && !ca.isEmpty {
            if ca == na || ca.contains(na) || na.contains(ca) { score += 45 }
            else { score -= 30 }
        }
        if targetDurationSeconds > 10 && candidateDurationSeconds > 10 {
            let diff = abs(candidateDurationSeconds - targetDurationSeconds)
            if diff <= 3 { score += 50 }
            else if diff <= 6 { score += 20 }
            else if diff <= 12 { score -= 25 }
            else { score -= 90 }
        }
        return score
    }

    public static func lyricQualityScore(original: String, translation: String, yrc: String) -> (score: Double, hasWordSync: Bool) {
        let isYRC = !yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let text = isYRC ? yrc : original
        let rows = text.split(whereSeparator: \.isNewline)
        guard !rows.isEmpty else { return (0, false) }

        var validCount = 0
        var wordSyncLines = 0
        let hasInlineWordTags = original.contains("<") && original.contains(">")
        for row in rows {
            let s = String(row).trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            var body = s
            if let close = s.lastIndex(of: "]"), close < s.endIndex {
                body = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }
            if isYRC && body.contains("(") && body.contains(")") {
                wordSyncLines += 1
                body = body.replacingOccurrences(of: #"\(\d+,\d+,\d+\)"#, with: "", options: .regularExpression)
            } else if hasInlineWordTags && body.contains("<") {
                wordSyncLines += 1
                body = body.replacingOccurrences(of: #"<\d{1,3}:\d{2}(?:\.\d{1,3})?>"#, with: "", options: .regularExpression)
            }
            let cleaned = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty { continue }
            if let noise = creditNoise,
               noise.firstMatch(in: cleaned, range: NSRange(location: 0, length: (cleaned as NSString).length)) != nil {
                continue
            }
            validCount += 1
        }
        guard validCount > 0 else { return (0, false) }
        let hasWordSync = wordSyncLines >= min(3, Int(ceil(Double(validCount) * 0.35)))
        var score = min(45.0, Double(validCount) * 2.0)
        if validCount < 5 { score -= 25 }
        if hasWordSync { score += 120 }
        let transCount = translation.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        if transCount >= 3 { score += 25 }
        return (score, hasWordSync)
    }
}

public enum MeloExtraLyricsClient {
    public static func fetchKugou(title: String, artist: String, durationSeconds: Int) async -> MeloLyricCandidatePayload? {
        let keyword = "\(title) \(artist)".trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return nil }
        let durationMs = durationSeconds > 10 ? durationSeconds * 1000 : 0
        var comps = URLComponents(string: "https://lyrics.kugou.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "duration", value: durationMs > 0 ? String(durationMs) : ""),
            URLQueryItem(name: "hash", value: ""),
        ]
        guard let searchURL = comps?.url else { return nil }
        var req = URLRequest(url: searchURL, timeoutInterval: 3.0)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (sData, _) = try? await URLSession.shared.data(for: req),
              let sRoot = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
              let cands = sRoot["candidates"] as? [[String: Any]] else {
            return nil
        }

        var bestCand: [String: Any]?
        var bestScore: Double = -1e9
        for cand in cands {
            guard cand["id"] != nil, cand["accesskey"] != nil else { continue }
            let song = (cand["song"] as? String) ?? ""
            let singer = (cand["singer"] as? String) ?? ""
            let durSec = Int(((cand["duration"] as? NSNumber)?.doubleValue ?? 0) / 1000.0)
            let base = ((cand["score"] as? NSNumber)?.doubleValue ?? 0) * 0.4
            let meta = MeloLyricsScoring.metadataScore(
                candidateTitle: song,
                candidateArtist: singer,
                candidateDurationSeconds: durSec,
                targetTitle: title,
                targetArtist: artist,
                targetDurationSeconds: durationSeconds
            )
            if base + meta > bestScore {
                bestScore = base + meta
                bestCand = cand
            }
        }
        guard bestScore > -10, let best = bestCand,
              let cid = best["id"], let accessKey = best["accesskey"] else {
            return nil
        }

        var dlComps = URLComponents(string: "https://lyrics.kugou.com/download")
        dlComps?.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: "\(cid)"),
            URLQueryItem(name: "accesskey", value: "\(accessKey)"),
            URLQueryItem(name: "fmt", value: "lrc"),
            URLQueryItem(name: "charset", value: "utf8"),
        ]
        guard let dlURL = dlComps?.url else { return nil }
        var dlReq = URLRequest(url: dlURL, timeoutInterval: 3.0)
        dlReq.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (dlData, _) = try? await URLSession.shared.data(for: dlReq),
              let dlRoot = try? JSONSerialization.jsonObject(with: dlData) as? [String: Any],
              let contentB64 = dlRoot["content"] as? String,
              let decoded = Data(base64Encoded: contentB64),
              let lrc = String(data: decoded, encoding: .utf8),
              !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let q = MeloLyricsScoring.lyricQualityScore(original: lrc, translation: "", yrc: "")
        guard q.score > 0 else { return nil }
        return MeloLyricCandidatePayload(
            provider: .kugou,
            label: "酷狗音乐",
            original: lrc,
            matchScore: bestScore,
            qualityScore: q.score
        )
    }

    public static func fetchQQ(title: String, artist: String, durationSeconds: Int) async -> MeloLyricCandidatePayload? {
        let keyword = "\(title) \(artist)".trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return nil }
        let searchURL = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!
        let payload: [String: Any] = [
            "comm": ["ct": "19", "cv": "1859", "uin": "0"],
            "req": [
                "method": "DoSearchForQQMusicDesktop",
                "module": "music.search.SearchCgiService",
                "param": ["grp": 1, "num_per_page": 6, "page_num": 1, "query": keyword, "search_type": 0],
            ],
        ]
        var req = URLRequest(url: searchURL, timeoutInterval: 3.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        guard let (sData, _) = try? await URLSession.shared.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
              let rObj = root["req"] as? [String: Any],
              let dObj = rObj["data"] as? [String: Any],
              let bObj = dObj["body"] as? [String: Any],
              let songObj = bObj["song"] as? [String: Any],
              let list = songObj["list"] as? [[String: Any]] else {
            return nil
        }

        var bestMid: String?
        var bestScore: Double = -1e9
        for item in list {
            let mid = (item["mid"] as? String) ?? ""
            guard !mid.isEmpty else { continue }
            let name = (item["name"] as? String) ?? ""
            let singer = (item["singer"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: " / ") ?? ""
            let dur = (item["interval"] as? Int) ?? 0
            let sc = MeloLyricsScoring.metadataScore(
                candidateTitle: name,
                candidateArtist: singer,
                candidateDurationSeconds: dur,
                targetTitle: title,
                targetArtist: artist,
                targetDurationSeconds: durationSeconds
            )
            if sc > bestScore {
                bestScore = sc
                bestMid = mid
            }
        }
        guard bestScore > -10, let songMid = bestMid else { return nil }

        var lComps = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")
        lComps?.queryItems = [
            URLQueryItem(name: "songmid", value: songMid),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1"),
        ]
        guard let lURL = lComps?.url else { return nil }
        var lReq = URLRequest(url: lURL, timeoutInterval: 3.0)
        lReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        lReq.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        guard let (lData, _) = try? await URLSession.shared.data(for: lReq),
              let lRoot = try? JSONSerialization.jsonObject(with: lData) as? [String: Any] else {
            return nil
        }
        let lrc = decodeHTML(((lRoot["lyric"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        let trans = decodeHTML(((lRoot["trans"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        guard !lrc.isEmpty else { return nil }
        let q = MeloLyricsScoring.lyricQualityScore(original: lrc, translation: trans, yrc: "")
        guard q.score > 0 else { return nil }
        return MeloLyricCandidatePayload(
            provider: .qq,
            label: "QQ 音乐",
            original: lrc,
            translation: trans,
            matchScore: bestScore,
            qualityScore: q.score
        )
    }

    public static func fetchLRCLIB(title: String, artist: String, album: String, durationSeconds: Int) async -> MeloLyricCandidatePayload? {
        guard let lrc = await MeloLRCLIBClient.fetchFallbackLRC(
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds > 0 ? durationSeconds : nil
        ) else {
            return nil
        }
        let q = MeloLyricsScoring.lyricQualityScore(original: lrc, translation: "", yrc: "")
        guard q.score > 0 else { return nil }
        return MeloLyricCandidatePayload(
            provider: .lrclib,
            label: "LRCLIB",
            original: lrc,
            matchScore: 40,
            qualityScore: q.score
        )
    }

    private static func decodeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#58;", with: ":")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#32;", with: " ")
    }
}

public enum MeloLyricsRaceEngine {
    /// Returns the fastest valid lyric candidate immediately, then continues scoring remaining providers
    /// in the background and fires `onUpgrade` when a strictly higher-scoring candidate arrives.
    public static func resolveFastestThenUpgrade(
        trackID: String,
        title: String,
        artist: String,
        album: String,
        durationSeconds: Int,
        nativeFetcher: (@Sendable () async -> MeloLyricCandidatePayload?)?,
        onUpgrade: @escaping @MainActor @Sendable (String) -> Void
    ) async -> MeloLyricCandidatePayload? {
        if let cached = await MainActor.run(body: { MeloBestLyricsCache.shared.best(for: trackID) }) {
            return cached
        }

        let providers: [@Sendable () async -> MeloLyricCandidatePayload?] = [
            { await nativeFetcher?() },
            { await MeloExtraLyricsClient.fetchQQ(title: title, artist: artist, durationSeconds: durationSeconds) },
            { await MeloExtraLyricsClient.fetchKugou(title: title, artist: artist, durationSeconds: durationSeconds) },
            { await MeloExtraLyricsClient.fetchLRCLIB(title: title, artist: artist, album: album, durationSeconds: durationSeconds) },
        ]

        return await withCheckedContinuation { continuation in
            let state = RaceState(continuation: continuation)
            for fetcher in providers {
                Task.detached {
                    guard let candidate = await fetcher() else {
                        await state.markFinished(total: providers.count)
                        return
                    }
                    let didUpgrade = await state.submit(candidate, total: providers.count)
                    await MainActor.run {
                        MeloBestLyricsCache.shared.update(candidate, for: trackID)
                    }
                    if didUpgrade {
                        await onUpgrade(trackID)
                    }
                }
            }
        }
    }

    private actor RaceState {
        private var continuation: CheckedContinuation<MeloLyricCandidatePayload?, Never>?
        private var finishedCount = 0
        private var bestScore: Double = -1e9
        private var hasDeliveredFirst = false

        init(continuation: CheckedContinuation<MeloLyricCandidatePayload?, Never>) {
            self.continuation = continuation
        }

        func submit(_ candidate: MeloLyricCandidatePayload, total: Int) -> Bool {
            finishedCount += 1
            let isBetter = candidate.totalScore > bestScore
            if isBetter {
                bestScore = candidate.totalScore
            }
            if !hasDeliveredFirst {
                hasDeliveredFirst = true
                continuation?.resume(returning: candidate)
                continuation = nil
                return false
            }
            if finishedCount >= total, let cont = continuation {
                cont.resume(returning: nil)
                continuation = nil
            }
            return isBetter
        }

        func markFinished(total: Int) {
            finishedCount += 1
            if finishedCount >= total, let cont = continuation {
                cont.resume(returning: nil)
                continuation = nil
            }
        }
    }
}
