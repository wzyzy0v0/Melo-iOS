import Foundation
import Observation

public enum MeloLXSearchPlatform: String, CaseIterable, Identifiable, Sendable {
    case tx
    case kw
    case wy

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tx: "QQ"
        case .kw: "酷我"
        case .wy: "网易云"
        }
    }

    public var searchSourceID: String { "lx:\(rawValue)" }

    public static func from(searchSourceID: String) -> Self? {
        guard searchSourceID.hasPrefix("lx:") else { return nil }
        return Self(rawValue: String(searchSourceID.dropFirst(3)))
    }
}

public struct MeloLXSearchTrack: Identifiable, Equatable, Sendable {
    public let id: String
    public let platform: MeloLXSearchPlatform
    public let rawID: String
    public let title: String
    public let artist: String
    public let album: String
    public let durationSeconds: Int
    public let artworkURL: URL?

    public init(
        platform: MeloLXSearchPlatform,
        rawID: String,
        title: String,
        artist: String,
        album: String,
        durationSeconds: Int,
        artworkURL: URL?
    ) {
        self.id = "lx:\(platform.rawValue):\(rawID)"
        self.platform = platform
        self.rawID = rawID
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.artworkURL = artworkURL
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
        platform: MeloLXSearchPlatform,
        limit: Int = 30
    ) async throws -> [MeloLXSearchTrack] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }
        switch platform {
        case .tx: return try await searchQQ(keyword: keyword, limit: limit)
        case .kw: return try await searchKuwo(keyword: keyword, limit: limit)
        case .wy: return [] // Reuses the online catalog search store in SearchMusicIntegration.
        }
    }

    private static func searchQQ(keyword: String, limit: Int) async throws -> [MeloLXSearchTrack] {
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
                platform: .tx,
                rawID: mid,
                title: name,
                artist: singers,
                album: albumName,
                durationSeconds: max(0, interval),
                artworkURL: coverURL
            )
        }
    }

    private static func searchKuwo(keyword: String, limit: Int) async throws -> [MeloLXSearchTrack] {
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
                platform: .kw,
                rawID: rid,
                title: name,
                artist: artist,
                album: album,
                durationSeconds: max(0, duration),
                artworkURL: coverURL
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
