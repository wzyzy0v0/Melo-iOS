import Foundation
import Observation

public enum MeloLXSearchPlatform: String, CaseIterable, Identifiable, Sendable {
    case tx
    case kw
    case kg
    case wy

    public var id: String { rawValue }

    public var displayName: String {
        MeloLXPlatformCatalog.displayName(for: rawValue)
    }

    public var searchSourceID: String { "lx:\(rawValue)" }

    public static func from(searchSourceID: String) -> Self? {
        guard searchSourceID.hasPrefix("lx:") else { return nil }
        return Self(rawValue: String(searchSourceID.dropFirst(3)))
    }
}

public struct MeloLXSearchTrack: Identifiable, Equatable, Sendable {
    public let id: String
    public let platformCode: String
    public let rawID: String
    public let title: String
    public let artist: String
    public let album: String
    public let durationSeconds: Int
    public let artworkURL: URL?
    public let preferredScriptID: String?

    public var platform: MeloLXSearchPlatform {
        MeloLXSearchPlatform(rawValue: platformCode.lowercased()) ?? .tx
    }

    public init(
        platform: MeloLXSearchPlatform,
        rawID: String,
        title: String,
        artist: String,
        album: String,
        durationSeconds: Int,
        artworkURL: URL?,
        preferredScriptID: String? = nil
    ) {
        self.init(
            platformCode: platform.rawValue,
            rawID: rawID,
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            artworkURL: artworkURL,
            preferredScriptID: preferredScriptID
        )
    }

    public init(
        platformCode: String,
        rawID: String,
        title: String,
        artist: String,
        album: String,
        durationSeconds: Int,
        artworkURL: URL?,
        preferredScriptID: String? = nil
    ) {
        let code = platformCode.lowercased()
        let scriptTag = preferredScriptID.map { ":\($0.prefix(8))" } ?? ""
        self.id = "lx:\(code)\(scriptTag):\(rawID)"
        self.platformCode = code
        self.rawID = rawID
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.artworkURL = artworkURL
        self.preferredScriptID = preferredScriptID
    }
}

@MainActor @Observable
public final class MeloLXTrackRegistry {
    public static let shared = MeloLXTrackRegistry()

    private var tracks: [String: MeloLXSearchTrack] = [:]

    private init() {}

    public func register(_ items: [MeloLXSearchTrack]) {
        for item in items {
            tracks[item.id] = item
        }
    }

    public func track(for id: String) -> MeloLXSearchTrack? {
        tracks[id]
    }
}

public enum MeloLXSearchClient {
    public static func search(
        query: String,
        platformCode: String,
        preferredScriptID: String? = nil,
        limit: Int = 30
    ) async throws -> [MeloLXSearchTrack] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }
        let code = platformCode.lowercased()
        switch code {
        case "tx":
            return try await searchQQ(keyword: keyword, preferredScriptID: preferredScriptID, limit: limit)
        case "kw":
            return try await searchKuwo(keyword: keyword, preferredScriptID: preferredScriptID, limit: limit)
        case "kg":
            return try await searchKugou(keyword: keyword, preferredScriptID: preferredScriptID, limit: limit)
        case "wy":
            return [] // Reuses the online catalog search store in SearchMusicIntegration.
        default:
            // For custom platforms declared by LX scripts (e.g. qishui/qs/mg), fetch metadata from QQ/Kuwo
            // and tag tracks with the target platform code & script ID so the script resolves playback directly.
            let base: [MeloLXSearchTrack]
            if let qq = try? await searchQQ(keyword: keyword, preferredScriptID: preferredScriptID, limit: limit), !qq.isEmpty {
                base = qq
            } else if let kw = try? await searchKuwo(keyword: keyword, preferredScriptID: preferredScriptID, limit: limit) {
                base = kw
            } else {
                base = []
            }
            return base.map { item in
                MeloLXSearchTrack(
                    platformCode: code,
                    rawID: item.rawID,
                    title: item.title,
                    artist: item.artist,
                    album: item.album,
                    durationSeconds: item.durationSeconds,
                    artworkURL: item.artworkURL,
                    preferredScriptID: preferredScriptID
                )
            }
        }
    }

    private static func searchQQ(keyword: String, preferredScriptID: String?, limit: Int) async throws -> [MeloLXSearchTrack] {
        let endpoint = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!
        let payload: [String: Any] = [
            "comm": ["ct": "19", "cv": "1859", "uin": "0"],
            "req": [
                "method": "DoSearchForQQMusicDesktop",
                "module": "music.search.SearchCgiService",
                "param": [
                    "grp": 1,
                    "num_per_page": min(max(limit, 1), 40),
                    "page_num": 1,
                    "query": keyword,
                    "search_type": 0,
                ],
            ],
        ]
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let req = root["req"] as? [String: Any],
              let body = req["data"] as? [String: Any],
              let inner = body["body"] as? [String: Any],
              let song = inner["song"] as? [String: Any],
              let list = song["list"] as? [[String: Any]] else {
            return []
        }

        return list.compactMap { item in
            let mid = (item["mid"] as? String) ?? ""
            guard !mid.isEmpty else { return nil }
            let name = (item["name"] as? String) ?? (item["title"] as? String) ?? ""
            guard !name.isEmpty else { return nil }
            let singers = (item["singer"] as? [[String: Any]])?
                .compactMap { $0["name"] as? String }
                .joined(separator: " / ") ?? "未知艺人"
            let albumObj = item["album"] as? [String: Any]
            let albumName = (albumObj?["name"] as? String) ?? ""
            let albumMid = (albumObj?["mid"] as? String) ?? ""
            let interval = (item["interval"] as? Int) ?? 0
            let coverURL = albumMid.isEmpty
                ? nil
                : URL(string: "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(albumMid).jpg")
            return MeloLXSearchTrack(
                platformCode: "tx",
                rawID: mid,
                title: name,
                artist: singers,
                album: albumName,
                durationSeconds: max(0, interval),
                artworkURL: coverURL,
                preferredScriptID: preferredScriptID
            )
        }
    }

    private static func searchKuwo(keyword: String, preferredScriptID: String?, limit: Int) async throws -> [MeloLXSearchTrack] {
        var components = URLComponents(string: "https://search.kuwo.cn/r.s")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "kt"),
            URLQueryItem(name: "all", value: keyword),
            URLQueryItem(name: "pn", value: "0"),
            URLQueryItem(name: "rn", value: String(min(max(limit, 1), 40))),
            URLQueryItem(name: "vipver", value: "1"),
            URLQueryItem(name: "ft", value: "music"),
            URLQueryItem(name: "encoding", value: "utf8"),
            URLQueryItem(name: "rformat", value: "json"),
            URLQueryItem(name: "mobi", value: "1"),
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let rawText = String(data: data, encoding: .utf8) else { return [] }
        let normalized = rawText.replacingOccurrences(of: "'", with: "\"")
        let jsonData = Data(normalized.utf8)
        guard let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
            ?? (try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]),
              let list = root["abslist"] as? [[String: Any]] else {
            return []
        }

        return list.compactMap { item in
            let ridRaw = (item["MUSICRID"] as? String) ?? ""
            let rid = ridRaw.replacingOccurrences(of: "MUSIC_", with: "")
            guard !rid.isEmpty else { return nil }
            let name = decodeHTMLEntities((item["SONGNAME"] as? String) ?? (item["NAME"] as? String) ?? "")
            guard !name.isEmpty else { return nil }
            let artist = decodeHTMLEntities((item["ARTIST"] as? String) ?? "未知艺人")
            let album = decodeHTMLEntities((item["ALBUM"] as? String) ?? "")
            let duration = Int((item["DURATION"] as? String) ?? "") ?? (item["DURATION"] as? Int) ?? 0
            let picPath = (item["web_albumpic_short"] as? String) ?? ""
            let coverURL: URL? = picPath.isEmpty
                ? nil
                : URL(string: "https://img4.kuwo.cn/star/albumcover/\(picPath.replacingOccurrences(of: "120/", with: "500/"))")
            return MeloLXSearchTrack(
                platformCode: "kw",
                rawID: rid,
                title: name,
                artist: artist,
                album: album,
                durationSeconds: max(0, duration),
                artworkURL: coverURL,
                preferredScriptID: preferredScriptID
            )
        }
    }

    private static func searchKugou(keyword: String, preferredScriptID: String?, limit: Int) async throws -> [MeloLXSearchTrack] {
        var components = URLComponents(string: "https://mobilecdn.kugou.com/api/v3/search/song")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "keyword", value: keyword),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: String(min(max(limit, 1), 40))),
            URLQueryItem(name: "showtype", value: "1"),
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataObj = root["data"] as? [String: Any],
              let list = dataObj["info"] as? [[String: Any]] else {
            return []
        }

        return list.compactMap { item in
            let hash = (item["hash"] as? String) ?? ""
            guard !hash.isEmpty else { return nil }
            let name = (item["songname"] as? String) ?? ""
            guard !name.isEmpty else { return nil }
            let artist = (item["singername"] as? String) ?? "未知艺人"
            let album = (item["album_name"] as? String) ?? ""
            let duration = (item["duration"] as? Int) ?? 0
            return MeloLXSearchTrack(
                platformCode: "kg",
                rawID: hash,
                title: name,
                artist: artist,
                album: album,
                durationSeconds: max(0, duration),
                artworkURL: nil,
                preferredScriptID: preferredScriptID
            )
        }
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }
}
