import FrontAMNavigation
import SwiftUI

enum MeloTab: Hashable {
    case home
    case library
    case favorites
    case playlists
    case albums
    case artists
    case songs
    case downloaded
    case search
    case playlist(String)

    var rawValue: String {
        switch self {
        case .home: "home"
        case .library: "library"
        case .favorites: "favorites"
        case .playlists: "playlists"
        case .albums: "albums"
        case .artists: "artists"
        case .songs: "songs"
        case .downloaded: "downloaded"
        case .search: "search"
        case .playlist(let id): "playlist:\(id)"
        }
    }

    init?(rawValue: String) {
        switch rawValue {
        case "home": self = .home
        case "library": self = .library
        case "favorites": self = .favorites
        case "playlists": self = .playlists
        case "albums": self = .albums
        case "artists": self = .artists
        case "songs": self = .songs
        case "downloaded": self = .downloaded
        case "search": self = .search
        default:
            guard rawValue.hasPrefix("playlist:") else { return nil }
            let id = String(rawValue.dropFirst("playlist:".count))
            guard !id.isEmpty, !id.contains(",") else { return nil }
            self = .playlist(id)
        }
    }

    var title: String {
        switch self {
        case .home: "主页"
        case .library: "资料库"
        case .favorites: "喜爱歌曲"
        case .playlists: "播放列表"
        case .albums: "专辑"
        case .artists: "艺人"
        case .songs: "歌曲"
        case .downloaded: "已下载"
        case .search: "搜索"
        case .playlist: "播放列表"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .library: "music.note.square.stack.fill"
        case .favorites: "star.fill"
        case .playlists, .playlist: "music.note.list"
        case .albums: "square.stack"
        case .artists: "music.microphone"
        case .songs: "music.note"
        case .downloaded: "arrow.down.circle"
        case .search: "magnifyingglass"
        }
    }

    static let reorderable: [MeloTab] = [
        .home, .library, .favorites, .playlists, .albums, .artists, .songs, .downloaded
    ]
}

enum MeloTabOrder {
    static let storageKey = MeloDefaultsKey.appTabOrder
    static let hiddenKey = MeloDefaultsKey.appTabHidden
    static let maxVisible = 4
    static let defaultHidden: Set<MeloTab> = [.favorites, .playlists, .albums, .artists, .songs, .downloaded]
    static var defaultRaw: String { raw([.home, .library]) }

    private static let policy = FrontAMTabOrder(
        fixed: [.search],
        reorderable: MeloTab.reorderable,
        fallback: .library,
        maxVisible: maxVisible,
        defaultHidden: defaultHidden,
        decode: MeloTab.init(rawValue:),
        encode: { $0.rawValue }
    )

    static func resolve(_ raw: String, playlists: [String] = []) -> [MeloTab] {
        let extra = playlists.filter { !$0.isEmpty && !$0.contains(",") }.map(MeloTab.playlist)
        return policy.resolve(raw, additional: extra)
    }

    static func visible(order: String, hidden: String?, playlists: [String] = []) -> [MeloTab] {
        let extra = playlists.filter { !$0.isEmpty && !$0.contains(",") }.map(MeloTab.playlist)
        return policy.visible(order: order, hidden: hidden, additional: extra)
    }

    static func displayed(order: String, hidden: String? = nil, playlists: [String] = []) -> [MeloTab] {
        let extra = playlists.filter { !$0.isEmpty && !$0.contains(",") }.map(MeloTab.playlist)
        return policy.displayed(order: order, hidden: hidden, additional: extra)
    }

    static func raw(_ tabs: some Sequence<MeloTab>) -> String {
        policy.raw(tabs)
    }
}
