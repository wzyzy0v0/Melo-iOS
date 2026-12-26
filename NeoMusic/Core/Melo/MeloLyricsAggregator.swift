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

    public static func cleanTitle(_ text: String) -> String {
        var result = text
        let patterns = [
            #"\s*[\(（\[【][^\)）\]】]*(?:feat\.?|ft\.?|live|remix|version|ver\.?|伴奏|纯音乐|翻唱|dj|explicit|remaster|radio|acoustic|instrumental)[^\)）\]】]*[\)）\]】]"#,
            #"\s*[\(（\[【][^\(\)（）\[\]【】]*[\)）\]】]$"#,
            #"\s*[-–—]\s*(?:live|remaster|remix|acoustic|instrumental|radio edit).*$"#,
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
    }

    private static func artistTokens(_ text: String) -> Set<String> {
        let separators = CharacterSet(charactersIn: "/、,&，；;")
        let parts = text.components(separatedBy: separators).map(normalize).filter { !$0.isEmpty }
        return Set(parts)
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
        let nct = normalize(cleanTitle(targetTitle))
        let ct = normalize(candidateTitle)
        let cct = normalize(cleanTitle(candidateTitle))
        let targetArtists = artistTokens(targetArtist)
        let candidateArtists = artistTokens(candidateArtist)
        let na = normalize(targetArtist)
        let ca = normalize(candidateArtist)
        var score: Double = 0
        if !nt.isEmpty {
            if ct == nt || (!nct.isEmpty && cct == nct) { score += 60 }
            else if ct.contains(nt) || nt.contains(ct) || (!nct.isEmpty && (ct.contains(nct) || nct.contains(cct))) { score += 32 }
            else { score -= 40 }
        }
        if !na.isEmpty && !ca.isEmpty {
            if ca == na || ca.contains(na) || na.contains(ca) {
                score += 45
            } else if !targetArtists.isEmpty && !candidateArtists.isEmpty && !targetArtists.isDisjoint(with: candidateArtists) {
                score += 40
            } else if targetArtists.contains(where: { t in candidateArtists.contains(where: { $0.contains(t) || t.contains($0) }) }) {
                score += 30
            } else {
                score -= 25
            }
        }
        if targetDurationSeconds > 10 && candidateDurationSeconds > 10 {
            let diff = abs(candidateDurationSeconds - targetDurationSeconds)
            if diff <= 3 { score += 50 }
            else if diff <= 6 { score += 20 }
            else if diff <= 15 { score -= 15 }
            else { score -= 75 }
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
    private static let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15"

    public static func fetchKugou(title: String, artist: String, durationSeconds: Int) async -> MeloLyricCandidatePayload? {
        let clean = MeloLyricsScoring.cleanTitle(title)
        let fullKeyword = "\(title) \(artist)".trimmingCharacters(in: .whitespaces)
        guard !fullKeyword.isEmpty else { return nil }
        let durationMs = durationSeconds > 10 ? durationSeconds * 1000 : 0

        if let hit = await searchAndDownloadKugou(
            keyword: fullKeyword,
            durationMs: durationMs,
            targetTitle: title,
            targetArtist: artist,
            targetDurationSeconds: durationSeconds
        ) {
            return hit
        }
        if !clean.isEmpty {
            return await searchAndDownloadKugou(
                keyword: clean,
                durationMs: 0,
                targetTitle: title,
                targetArtist: artist,
                targetDurationSeconds: durationSeconds
            )
        }
        return nil
    }

    private static func searchAndDownloadKugou(
        keyword: String,
        durationMs: Int,
        targetTitle: String,
        targetArtist: String,
        targetDurationSeconds: Int
    ) async -> MeloLyricCandidatePayload? {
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
        var req = URLRequest(url: searchURL, timeoutInterval: 8.0)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        guard let (sData, _) = try? await URLSession.shared.data(for: req),
              let sRoot = try? JSONSerialization.jsonObject(with: sData) as? [String: Any],
              let cands = sRoot["candidates"] as? [[String: Any]],
              !cands.isEmpty else {
            return nil
        }

        var bestCand: [String: Any]?
        var bestScore: Double = -1e9
        var bestTitleMatch = false
        let normTarget = MeloLyricsScoring.normalize(MeloLyricsScoring.cleanTitle(targetTitle))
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
                targetTitle: targetTitle,
                targetArtist: targetArtist,
                targetDurationSeconds: targetDurationSeconds
            )
            let total = base + meta
            if total > bestScore {
                bestScore = total
                bestCand = cand
                let ns = MeloLyricsScoring.normalize(MeloLyricsScoring.cleanTitle(song))
                bestTitleMatch = !normTarget.isEmpty && (ns.contains(normTarget) || normTarget.contains(ns))
            }
        }
        guard let best = bestCand, bestScore > -35 || bestTitleMatch,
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
        var dlReq = URLRequest(url: dlURL, timeoutInterval: 8.0)
        dlReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        guard let (dlData, _) = try? await URLSession.shared.data(for: dlReq),
              let dlRoot = try? JSONSerialization.jsonObject(with: dlData) as? [String: Any],
              let contentB64 = dlRoot["content"] as? String,
              let decoded = Data(base64Encoded: contentB64, options: .ignoreUnknownCharacters),
              var lrc = String(data: decoded, encoding: .utf8) else {
            return nil
        }
        if lrc.hasPrefix("\u{FEFF}") {
            lrc.removeFirst()
        }
        guard !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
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
        let clean = MeloLyricsScoring.cleanTitle(title)
        let fullKeyword = "\(title) \(artist)".trimmingCharacters(in: .whitespaces)
        guard !fullKeyword.isEmpty else { return nil }

        if let hit = await searchAndDownloadQQ(
            keyword: fullKeyword,
            targetTitle: title,
            targetArtist: artist,
            targetDurationSeconds: durationSeconds
        ) {
            return hit
        }
        if !clean.isEmpty && clean != fullKeyword {
            return await searchAndDownloadQQ(
                keyword: clean,
                targetTitle: title,
                targetArtist: artist,
                targetDurationSeconds: durationSeconds
            )
        }
        return nil
    }

    private static func searchAndDownloadQQ(
        keyword: String,
        targetTitle: String,
        targetArtist: String,
        targetDurationSeconds: Int
    ) async -> MeloLyricCandidatePayload? {
        let searchURL = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!
        let payload: [String: Any] = [
            "comm": ["ct": "19", "cv": "1859", "uin": "0"],
            "req": [
                "method": "DoSearchForQQMusicDesktop",
                "module": "music.search.SearchCgiService",
                "param": ["grp": 1, "num_per_page": 10, "page_num": 1, "query": keyword, "search_type": 0],
            ],
        ]
        var req = URLRequest(url: searchURL, timeoutInterval: 8.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        guard let (sData, _) = try? await URLSession.shared.data(for: req),
              let root = parseJSONObject(from: sData),
              let rObj = root["req"] as? [String: Any],
              let dObj = rObj["data"] as? [String: Any],
              let bObj = dObj["body"] as? [String: Any],
              let songObj = bObj["song"] as? [String: Any],
              let list = songObj["list"] as? [[String: Any]],
              !list.isEmpty else {
            return nil
        }

        var bestItem: [String: Any]?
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
                targetTitle: targetTitle,
                targetArtist: targetArtist,
                targetDurationSeconds: targetDurationSeconds
            )
            if sc > bestScore {
                bestScore = sc
                bestItem = item
            }
        }
        guard bestScore > -35, let chosen = bestItem, let songMid = chosen["mid"] as? String else {
            return nil
        }

        if let pair = await fetchQQLyricLegacy(songMid: songMid) {
            let q = MeloLyricsScoring.lyricQualityScore(original: pair.lyric, translation: pair.trans, yrc: "")
            if q.score > 0 {
                return MeloLyricCandidatePayload(
                    provider: .qq,
                    label: "QQ 音乐",
                    original: pair.lyric,
                    translation: pair.trans,
                    matchScore: bestScore,
                    qualityScore: q.score
                )
            }
        }

        let songID = (chosen["id"] as? Int) ?? Int((chosen["id"] as? String) ?? "") ?? 0
        if songID > 0 {
            let albumName = ((chosen["album"] as? [String: Any])?["name"] as? String) ?? ""
            let songName = (chosen["name"] as? String) ?? targetTitle
            let singerName = (chosen["singer"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ",") ?? targetArtist
            let dur = (chosen["interval"] as? Int) ?? targetDurationSeconds
            if let pair = await fetchQQLyricMusicU(songID: songID, songName: songName, singerName: singerName, albumName: albumName, durationSeconds: dur) {
                let q = MeloLyricsScoring.lyricQualityScore(original: pair.lyric, translation: pair.trans, yrc: "")
                if q.score > 0 {
                    return MeloLyricCandidatePayload(
                        provider: .qq,
                        label: "QQ 音乐",
                        original: pair.lyric,
                        translation: pair.trans,
                        matchScore: bestScore,
                        qualityScore: q.score
                    )
                }
            }
        }
        return nil
    }

    private static func fetchQQLyricLegacy(songMid: String) async -> (lyric: String, trans: String)? {
        var lComps = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")
        lComps?.queryItems = [
            URLQueryItem(name: "songmid", value: songMid),
            URLQueryItem(name: "g_tk", value: "5381"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1"),
        ]
        guard let lURL = lComps?.url else { return nil }
        var lReq = URLRequest(url: lURL, timeoutInterval: 8.0)
        lReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        lReq.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        lReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        guard let (lData, _) = try? await URLSession.shared.data(for: lReq),
              let lRoot = parseJSONObject(from: lData) else {
            return nil
        }
        let lrc = decodeHTML(decodeMaybeBase64((lRoot["lyric"] as? String) ?? ""))
        let trans = decodeHTML(decodeMaybeBase64((lRoot["trans"] as? String) ?? ""))
        guard !lrc.isEmpty else { return nil }
        return (lrc, trans)
    }

    private static func fetchQQLyricMusicU(
        songID: Int,
        songName: String,
        singerName: String,
        albumName: String,
        durationSeconds: Int
    ) async -> (lyric: String, trans: String)? {
        let encode: (String) -> String = { Data($0.utf8).base64EncodedString() }
        let body: [String: Any] = [
            "comm": [
                "ct": 11,
                "cv": "1003006",
                "tmeAppID": "qqmusiclight",
                "uin": "",
            ],
            "req": [
                "method": "GetPlayLyricInfo",
                "module": "music.musichallSong.PlayLyricInfo",
                "param": [
                    "albumName": encode(albumName),
                    "crypt": 0,
                    "ct": 19,
                    "cv": 2111,
                    "interval": durationSeconds,
                    "lrc_t": 0,
                    "qrc": 0,
                    "qrc_t": 0,
                    "roma": 1,
                    "roma_t": 0,
                    "singerName": encode(singerName),
                    "songID": songID,
                    "songName": encode(songName),
                    "trans": 1,
                    "trans_t": 0,
                    "type": 0,
                ],
            ],
        ]
        var req = URLRequest(url: URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!, timeoutInterval: 8.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let root = parseJSONObject(from: data),
              let rObj = root["req"] as? [String: Any],
              let dObj = rObj["data"] as? [String: Any] else {
            return nil
        }
        let lrc = decodeHTML(decodeMaybeBase64((dObj["lyric"] as? String) ?? ""))
        let trans = decodeHTML(decodeMaybeBase64((dObj["trans"] as? String) ?? ""))
        guard !lrc.isEmpty else { return nil }
        return (lrc, trans)
    }

    private static func parseJSONObject(from data: Data) -> [String: Any]? {
        if let direct = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return direct
        }
        guard let raw = String(data: data, encoding: .utf8),
              let start = raw.firstIndex(of: "{"),
              let end = raw.lastIndex(of: "}"),
              start < end,
              let sliced = raw[start...end].data(using: .utf8) else {
            return nil
        }
        return try? JSONSerialization.jsonObject(with: sliced) as? [String: Any]
    }

    private static func decodeMaybeBase64(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("[") && trimmed.contains("]") {
            return trimmed
        }
        if let data = Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters),
           let decoded = String(data: data, encoding: .utf8),
           !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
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
