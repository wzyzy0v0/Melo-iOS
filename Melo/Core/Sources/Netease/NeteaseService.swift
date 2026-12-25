import Foundation

public struct NeteaseProfile: Codable, Equatable, Sendable {
    public let userId: Int64
    public let nickname: String
    public let avatarUrl: String?
    public let signature: String?

    public init(userId: Int64, nickname: String, avatarUrl: String? = nil, signature: String? = nil) {
        self.userId = userId
        self.nickname = nickname
        self.avatarUrl = avatarUrl
        self.signature = signature
    }
}

public struct NeteasePlaylistSummary: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let coverUrl: String?
    public let description: String?
    public let trackCount: Int
    public let creatorName: String?

    public init(
        id: String,
        name: String,
        coverUrl: String? = nil,
        description: String? = nil,
        trackCount: Int = 0,
        creatorName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.coverUrl = coverUrl
        self.description = description
        self.trackCount = trackCount
        self.creatorName = creatorName
    }
}

public struct NeteaseSearchResults: Sendable {
    public let songs: [MeloTrack]
    public let playlists: [NeteasePlaylistSummary]
}

public enum NeteaseError: LocalizedError, Sendable {
    case notSignedIn
    case badResponse
    case playableURLUnavailable

    public var errorDescription: String? {
        switch self {
        case .notSignedIn: "尚未登录网易云音乐账号"
        case .badResponse: "网易云接口响应异常"
        case .playableURLUnavailable: "网易云未返回可播放地址"
        }
    }
}

@MainActor @Observable
public final class NeteaseService {
    public private(set) var profile: NeteaseProfile?
    public private(set) var playlists: [NeteasePlaylistSummary] = []
    public private(set) var dailySongs: [MeloTrack] = []
    public private(set) var isRefreshing = false
    public private(set) var lastError: String?

    private var cookieHeader: String?

    public init() {
        self.cookieHeader = NeteaseKeychain.loadCookie()
    }

    public var isSignedIn: Bool {
        cookieHeader?.contains("MUSIC_U=") == true
    }

    public func updateCookie(_ cookie: String) async {
        NeteaseKeychain.saveCookie(cookie)
        cookieHeader = cookie
        await refreshAccountAndHome()
    }

    public func signOut() {
        NeteaseKeychain.clearCookie()
        cookieHeader = nil
        profile = nil
        playlists = []
        dailySongs = []
        lastError = nil
    }

    public func refreshAccountAndHome() async {
        guard let cookieHeader, !cookieHeader.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let fetched = try await fetchProfile(cookie: cookieHeader)
            profile = fetched
            lastError = nil
            async let lists = fetchUserPlaylists(userId: fetched.userId)
            async let daily = fetchDailyRecommendations()
            playlists = (try? await lists) ?? []
            dailySongs = (try? await daily) ?? []
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func makeRequest(path: String, queryItems: [URLQueryItem] = []) throws -> URLRequest {
        var comps = URLComponents(string: "https://music.163.com\(path)")
        if !queryItems.isEmpty { comps?.queryItems = queryItems }
        guard let url = comps?.url else { throw NeteaseError.badResponse }
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        if let cookieHeader, !cookieHeader.isEmpty {
            req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }
        return req
    }

    private func fetchProfile(cookie: String) async throws -> NeteaseProfile {
        var req = try makeRequest(path: "/api/nuser/account/get")
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profileDict = json["profile"] as? [String: Any],
              let uid = (profileDict["userId"] as? NSNumber)?.int64Value,
              let nickname = profileDict["nickname"] as? String else {
            throw NeteaseError.badResponse
        }
        return NeteaseProfile(
            userId: uid,
            nickname: nickname,
            avatarUrl: profileDict["avatarUrl"] as? String,
            signature: profileDict["signature"] as? String
        )
    }

    public func fetchUserPlaylists(userId: Int64) async throws -> [NeteasePlaylistSummary] {
        let req = try makeRequest(path: "/api/user/playlist", queryItems: [
            URLQueryItem(name: "uid", value: String(userId)),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "offset", value: "0"),
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["playlist"] as? [[String: Any]] else {
            throw NeteaseError.badResponse
        }
        return items.compactMap { dict in
            guard let id = (dict["id"] as? NSNumber)?.int64Value,
                  let name = dict["name"] as? String else { return nil }
            let creator = (dict["creator"] as? [String: Any])?["nickname"] as? String
            return NeteasePlaylistSummary(
                id: "ncm-pl:\(id)",
                name: name,
                coverUrl: dict["coverImgUrl"] as? String,
                description: dict["description"] as? String,
                trackCount: (dict["trackCount"] as? NSNumber)?.intValue ?? 0,
                creatorName: creator
            )
        }
    }

    public func fetchPlaylistTracks(playlistID: String) async throws -> [MeloTrack] {
        let rawID = playlistID.replacingOccurrences(of: "ncm-pl:", with: "")
        let req = try makeRequest(path: "/api/v6/playlist/detail", queryItems: [
            URLQueryItem(name: "id", value: rawID),
            URLQueryItem(name: "n", value: "100"),
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let playlist = json["playlist"] as? [String: Any],
              let tracks = playlist["tracks"] as? [[String: Any]] else {
            throw NeteaseError.badResponse
        }
        return tracks.enumerated().compactMap { index, dict in
            Self.parseTrack(dict, order: index)
        }
    }

    public func fetchDailyRecommendations() async throws -> [MeloTrack] {
        let req = try makeRequest(path: "/api/v3/discovery/recommend/songs")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dataDict = json["data"] as? [String: Any],
              let list = dataDict["dailySongs"] as? [[String: Any]] else {
            throw NeteaseError.badResponse
        }
        return list.enumerated().compactMap { index, dict in
            Self.parseTrack(dict, order: index)
        }
    }

    public func search(keyword: String) async throws -> NeteaseSearchResults {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return NeteaseSearchResults(songs: [], playlists: [])
        }
        let songReq = try makeRequest(path: "/api/cloudsearch/pc", queryItems: [
            URLQueryItem(name: "s", value: trimmed),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "25"),
        ])
        let (songData, _) = try await URLSession.shared.data(for: songReq)
        var songs: [MeloTrack] = []
        if let json = try? JSONSerialization.jsonObject(with: songData) as? [String: Any],
           let result = json["result"] as? [String: Any],
           let list = result["songs"] as? [[String: Any]] {
            songs = list.enumerated().compactMap { Self.parseTrack($0.element, order: $0.offset) }
        }

        let plReq = try makeRequest(path: "/api/cloudsearch/pc", queryItems: [
            URLQueryItem(name: "s", value: trimmed),
            URLQueryItem(name: "type", value: "1000"),
            URLQueryItem(name: "limit", value: "12"),
        ])
        var playlists: [NeteasePlaylistSummary] = []
        if let (plData, _) = try? await URLSession.shared.data(for: plReq),
           let json = try? JSONSerialization.jsonObject(with: plData) as? [String: Any],
           let result = json["result"] as? [String: Any],
           let list = result["playlists"] as? [[String: Any]] {
            playlists = list.compactMap { dict in
                guard let id = (dict["id"] as? NSNumber)?.int64Value,
                      let name = dict["name"] as? String else { return nil }
                return NeteasePlaylistSummary(
                    id: "ncm-pl:\(id)",
                    name: name,
                    coverUrl: dict["coverImgUrl"] as? String,
                    description: dict["description"] as? String,
                    trackCount: (dict["trackCount"] as? NSNumber)?.intValue ?? 0,
                    creatorName: (dict["creator"] as? [String: Any])?["nickname"] as? String
                )
            }
        }
        return NeteaseSearchResults(songs: songs, playlists: playlists)
    }

    public func fetchPlayableURL(songID: Int64, quality: MeloAudioQualityPreference) async throws -> URL {
        let req = try makeRequest(path: "/api/song/enhance/player/url/v1", queryItems: [
            URLQueryItem(name: "ids", value: "[\(songID)]"),
            URLQueryItem(name: "level", value: quality.neteaseLevel),
            URLQueryItem(name: "encodeType", value: "flac"),
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]],
              let first = list.first,
              let urlString = first["url"] as? String,
              let url = URL(string: urlString), !urlString.isEmpty else {
            throw NeteaseError.playableURLUnavailable
        }
        return url
    }

    public func fetchLyrics(songID: Int64) async throws -> MeloParsedLyrics {
        let req = try makeRequest(path: "/api/song/lyric", queryItems: [
            URLQueryItem(name: "id", value: String(songID)),
            URLQueryItem(name: "lv", value: "-1"),
            URLQueryItem(name: "tv", value: "-1"),
            URLQueryItem(name: "yv", value: "-1"),
        ])
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NeteaseError.badResponse
        }
        let trans = (json["tlyric"] as? [String: Any])?["lyric"] as? String
        if let yrc = (json["yrc"] as? [String: Any])?["lyric"] as? String,
           !yrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = MeloLyricsParser.parseYRC(yrc, translation: trans, source: "网易云逐字")
            if !parsed.isEmpty { return parsed }
        }
        if let lrc = (json["lrc"] as? [String: Any])?["lyric"] as? String,
           !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return MeloLyricsParser.parseLRC(lrc, translation: trans, source: "网易云")
        }
        return MeloParsedLyrics()
    }

    private static func parseTrack(_ dict: [String: Any], order: Int) -> MeloTrack? {
        guard let id = (dict["id"] as? NSNumber)?.int64Value,
              let title = dict["name"] as? String else { return nil }
        let artistsArray = (dict["ar"] as? [[String: Any]]) ?? (dict["artists"] as? [[String: Any]]) ?? []
        let artistName = artistsArray.compactMap { $0["name"] as? String }.joined(separator: " / ")
        let albumDict = (dict["al"] as? [String: Any]) ?? (dict["album"] as? [String: Any])
        let albumName = (albumDict?["name"] as? String) ?? "未知专辑"
        let albumId = (albumDict?["id"] as? NSNumber)?.int64Value.map { "ncm-alb:\($0)" }
        let coverUrl = (albumDict?["picUrl"] as? String)
        let durationMs = (dict["dt"] as? NSNumber)?.intValue ?? (dict["duration"] as? NSNumber)?.intValue ?? 0
        return MeloTrack(
            id: "ncm:\(id)",
            rawId: String(id),
            source: .netease,
            title: title,
            artist: artistName.isEmpty ? "未知艺人" : artistName,
            album: albumName,
            albumId: albumId,
            durationMs: durationMs,
            coverUrl: coverUrl,
            lossless: true,
            lxPlatform: "wy",
            addedOrder: order
        )
    }
}
