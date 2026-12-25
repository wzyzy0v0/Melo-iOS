import Foundation
import FrontAMCore
import FrontAMPages
import FrontAMPlayer
import Observation
import UIKit

@MainActor @Observable
public final class MeloLibraryStore {
    private static let favoritesDefaultsKey = "melo.library.favorites"
    private static let pinnedRoutesDefaultsKey = "melo.library.pinnedRoutes"

    public let playback = MeloPlaybackEngine()
    public let playlists = MeloPlaylistStore()
    public let netease = NeteaseService()
    public let lxEngine = LXScriptEngine()
    public let lyricsService: MeloLyricsService
    @ObservationIgnored public lazy var player = PlayerState(source: playback)

    public let home = HomeContentModel()
    public let search = SearchPageModel()
    public let toasts = LibraryToastCenter()

    public private(set) var localTracks: [MeloTrack] = []
    public private(set) var onlineTracksByID: [String: MeloTrack] = [:]
    public private(set) var isScanningLocal = false
    public private(set) var localStorageBytes: Int64 = 0
    public private(set) var lastBackupNotice: String?

    public var favorites: Set<String>
    private var favoriteCollections: Set<LibraryRoute> = []
    private var pinOrder: [LibraryRoute] = []
    private var backdropsByTrackID: [String: AlbumArtworkBackdrop] = [:]
    private var artworkMemoryCache = NSCache<NSURL, UIImage>()
    private var onlineSearchSongs: [MeloTrack] = []
    private var onlineSearchPlaylists: [NeteasePlaylistSummary] = []

    public init() {
        self.lyricsService = MeloLyricsService(netease: netease)
        let savedFavs = UserDefaults.standard.stringArray(forKey: Self.favoritesDefaultsKey) ?? []
        self.favorites = Set(savedFavs)

        wireCallbacks()
        configureSearch()
        rebuildHomeAndCatalog()
    }

    // MARK: - Startup & Wiring

    private func wireCallbacks() {
        playback.resolveStreamURL = { [weak self] track in
            guard let self else { throw LXScriptError.noEnabledSource }
            return try await self.resolvePlayableURL(for: track)
        }
        playback.loadArtworkData = { [weak self] track in
            guard let self else { return (nil, nil, nil) }
            guard let url = track.resolvedArtworkURL else { return (nil, nil, nil) }
            let image = try? await self.loadImage(from: url)
            let data = image?.jpegData(compressionQuality: 0.85)
            let backdrop = self.backdropsByTrackID[track.id].map {
                MeloWidgetBackdrop(red: $0.red, green: $0.green, blue: $0.blue)
            }
            return (image, data, backdrop)
        }
        playlists.loadOnlinePlaylist = { [weak self] playlistID in
            await self?.loadOnlinePlaylistTracks(playlistID: playlistID)
        }
        playlists.retryOnline = { [weak self] in
            await self?.refreshOnline()
        }
    }

    public func bootstrap() async {
        LocalMusicScanner.ensureDirectoriesExist()
        await scanLocalMusic()
        if netease.isSignedIn {
            await refreshOnline()
        }
    }

    // MARK: - Local Music & Online Refresh

    public func scanLocalMusic() async {
        guard !isScanningLocal else { return }
        isScanningLocal = true
        defer { isScanningLocal = false }
        let result = await LocalMusicScanner.scanLibrary()
        localTracks = result.tracks
        localStorageBytes = result.totalBytes
        for (id, backdrop) in result.backdrops {
            backdropsByTrackID[id] = backdrop
        }
        rebuildHomeAndCatalog()
    }

    public func refreshOnline() async {
        await netease.refreshAccountAndHome()
        for track in netease.dailySongs {
            onlineTracksByID[track.id] = track
        }
        playlists.syncOnlinePlaylists(netease.playlists) { [weak self] urlString in
            self?.artwork(for: urlString) ?? .playlist
        }
        rebuildHomeAndCatalog()
    }

    private func loadOnlinePlaylistTracks(playlistID: String) async {
        guard let fetched = try? await netease.fetchPlaylistTracks(playlistID: playlistID) else {
            return
        }
        for track in fetched {
            onlineTracksByID[track.id] = track
        }
        let items = fetched.map(librarySongItem)
        playlists.setOnlineSongs(items, for: playlistID)
    }

    // MARK: - Stream Resolution (Netease -> LX Fallback)

    public var currentQualityPreference: MeloAudioQualityPreference {
        let raw = UserDefaults.standard.string(forKey: MeloDefaultsKey.wifiQuality) ?? MeloAudioQualityPreference.lossless.rawValue
        return MeloAudioQualityPreference(rawValue: raw) ?? .lossless
    }

    public var isLXFallbackEnabled: Bool {
        UserDefaults.standard.object(forKey: MeloDefaultsKey.lxFallbackEnabled) as? Bool ?? true
    }

    private func resolvePlayableURL(for track: MeloTrack) async throws -> URL {
        let quality = currentQualityPreference
        switch track.source {
        case .local:
            guard let path = track.localPath else { throw LXScriptError.resolutionFailed("本地文件路径缺失") }
            return URL(fileURLWithPath: path)
        case .netease:
            if let rawId = track.rawId, let songID = Int64(rawId),
               let url = try? await netease.fetchPlayableURL(songID: songID, quality: quality) {
                return url
            }
            if isLXFallbackEnabled {
                let resolved = try await lxEngine.resolveURL(for: track, preferredQuality: quality)
                return resolved.url
            }
            throw NeteaseError.playableURLUnavailable
        case .lx:
            let resolved = try await lxEngine.resolveURL(for: track, preferredQuality: quality)
            return resolved.url
        }
    }

    // MARK: - Track & Catalog Projections

    public func track(forID id: String) -> MeloTrack? {
        localTracks.first { $0.id == id }
            ?? onlineTracksByID[id]
            ?? netease.dailySongs.first { $0.id == id }
            ?? onlineSearchSongs.first { $0.id == id }
    }

    public var allLocalSongItems: [LibrarySongItem] {
        localTracks.map(librarySongItem)
    }

    public var allKnownSongItems: [LibrarySongItem] {
        var map: [String: MeloTrack] = [:]
        for t in localTracks { map[t.id] = t }
        for t in netease.dailySongs { map[t.id] = t }
        for (_, t) in onlineTracksByID { map[t.id] = t }
        return map.values.sorted { $0.addedOrder > $1.addedOrder }.map(librarySongItem)
    }

    public func artwork(for url: URL?) -> Artwork {
        guard let url else { return .missing }
        return url.isFileURL ? .file(url) : .deferred(id: url.absoluteString, placeholder: .missing)
    }

    public func artwork(for urlString: String?) -> Artwork {
        guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else {
            return .missing
        }
        return artwork(for: url)
    }

    public var artworkLoadAction: ArtworkLoadAction {
        ArtworkLoadAction(resolve: { [weak self] id in
            await self?.resolveRemoteArtworkFile(for: id)
        })
    }

    private func resolveRemoteArtworkFile(for id: String) async -> URL? {
        guard let url = URL(string: id),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            return nil
        }
        LocalMusicScanner.ensureDirectoriesExist()
        let hash = id.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        let target = LocalMusicScanner.coversCacheDirectoryURL.appending(path: String(format: "remote-%016llx.jpg", hash))
        if FileManager.default.fileExists(atPath: target.path) {
            return target
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              !data.isEmpty else {
            return nil
        }
        do {
            try data.write(to: target, options: .atomic)
            if let image = UIImage(data: data) {
                artworkMemoryCache.setObject(image, forKey: target as NSURL)
            }
            return target
        } catch {
            return nil
        }
    }

    public func librarySongItem(_ track: MeloTrack) -> LibrarySongItem {
        let art = artwork(for: track.resolvedArtworkURL)
        return track.toLibrarySongItem(
            artwork: art,
            backdrop: backdropsByTrackID[track.id],
            isFavorite: favorites.contains(track.id)
        )
    }

    public var albums: [LibraryShelfItem] {
        let grouped = Dictionary(grouping: localTracks, by: \.resolvedAlbumID)
        return grouped.compactMap { albumID, items -> LibraryShelfItem? in
            guard let first = items.first else { return nil }
            let art = artwork(for: first.resolvedArtworkURL)
            let route = LibraryRoute.album(albumID)
            return LibraryShelfItem(
                id: albumID,
                title: first.album,
                subtitle: first.artist,
                artwork: art,
                route: route,
                isFavorite: favoriteCollections.contains(route),
                isPinned: pinOrder.contains(route),
                addedOrder: items.map(\.addedOrder).max() ?? 0,
                albumBackdrop: backdropsByTrackID[first.id]
            )
        }.sorted { $0.addedOrder > $1.addedOrder }
    }

    public var artists: [LibraryArtistEntry] {
        let grouped = Dictionary(grouping: localTracks) { $0.resolvedArtistNames.first ?? $0.artist }
        return grouped.compactMap { name, items -> LibraryArtistEntry? in
            guard let first = items.first else { return nil }
            let artistID = "artist:\(name)"
            let art = artwork(for: first.resolvedArtworkURL)
            let albumIDs = Set(items.map(\.resolvedAlbumID))
            let artistAlbums = albums.filter { albumIDs.contains($0.id) }
            return LibraryArtistEntry(
                id: .catalog(id: artistID, ownerID: nil),
                name: name,
                catalogRoute: .artist(artistID),
                portrait: art,
                isFavorite: favoriteCollections.contains(.artist(artistID)),
                isPinned: pinOrder.contains(.artist(artistID)),
                songs: items.map(librarySongItem),
                albums: artistAlbums
            )
        }.sorted { $0.name < $1.name }
    }

    public var recentlyAdded: [LibraryShelfItem] {
        let playlistShelf = playlists.allDisplayPlaylists().map(\.shelfItem)
        return (albums + playlistShelf).sorted { $0.addedOrder > $1.addedOrder }
    }

    public var pinned: [LibraryShelfItem] {
        pinOrder.compactMap(item(for:))
    }

    public func reorderPinned(_ routes: [LibraryRoute]) -> Bool {
        guard routes.count == pinned.count, Set(routes) == Set(pinned.compactMap(\.route)) else { return false }
        pinOrder = routes
        return true
    }

    public func item(for route: LibraryRoute) -> LibraryShelfItem? {
        switch route {
        case .album(let id), .libraryArtistAlbum(_, let id):
            return albums.first { $0.id == id }
        case .playlist(let id):
            return playlists.playlist(id)?.shelfItem
        case .artist(let id), .artistSection(let id, _):
            return artists.first { $0.catalogRoute == .artist(id) }.map {
                LibraryShelfItem(
                    id: id,
                    title: $0.name,
                    artwork: $0.portrait ?? .missing,
                    route: .artist(id),
                    isFavorite: $0.isFavorite,
                    isPinned: $0.isPinned
                )
            }
        case .libraryArtist(let id):
            return item(for: .artist(id.itemID))
        default:
            return nil
        }
    }

    public func preview(for route: LibraryRoute) -> LibraryNavigationPreview? {
        guard let item = item(for: route) else { return nil }
        return LibraryNavigationPreview(
            route: route,
            ownerID: nil,
            title: item.title,
            subtitle: item.subtitle,
            artwork: item.artwork,
            albumBackdrop: item.albumBackdrop
        )
    }

    public func tracks(in route: LibraryRoute) -> [LibrarySongItem] {
        switch route {
        case .album(let id), .libraryArtistAlbum(_, let id):
            return localTracks.filter { $0.resolvedAlbumID == id }.map(librarySongItem)
        case .playlist(let id):
            return playlists.songs(in: id)
        case .artist(let id), .artistSection(let id, _):
            let name = id.replacingOccurrences(of: "artist:", with: "")
            return localTracks.filter { $0.resolvedArtistNames.contains(name) }.map(librarySongItem)
        case .libraryArtist(let id):
            return tracks(in: .artist(id.itemID))
        default:
            return []
        }
    }

    public func albums(for artistID: String) -> [LibraryShelfItem] {
        artists.first { $0.catalogRoute == .artist(artistID) }?.albums ?? []
    }

    // MARK: - Playback & Favorites

    public func playSong(_ song: LibrarySongItem) {
        if let melo = track(forID: song.id) {
            let albumMelo = localTracks.filter { $0.resolvedAlbumID == melo.resolvedAlbumID }
            if let idx = albumMelo.firstIndex(where: { $0.id == melo.id }), !albumMelo.isEmpty {
                playback.play(albumMelo, at: idx, source: melo.album)
            } else {
                playback.play([melo], source: melo.album)
            }
        }
    }

    public func play(_ songs: [LibrarySongItem], at index: Int = 0, source: String?, shuffled: Bool = false) {
        let resolved = songs.compactMap { track(forID: $0.id) }
        playback.play(resolved, at: index, source: source, shuffled: shuffled)
    }

    public func playCollection(_ route: LibraryRoute, shuffled: Bool) {
        play(tracks(in: route), source: item(for: route)?.title, shuffled: shuffled)
    }

    public func enqueue(_ route: LibraryRoute, next: Bool) {
        let items = tracks(in: route).compactMap { track(forID: $0.id) }
        let ordered = next && playback.hasCurrent ? Array(items.reversed()) : items
        for item in ordered { playback.enqueueMelo(item, next: next) }
    }

    public func isFavorite(_ id: String) -> Bool {
        favorites.contains(id)
    }

    public func toggleFavorite(_ id: String) {
        let liked = !favorites.contains(id)
        if liked { favorites.insert(id) } else { favorites.remove(id) }
        UserDefaults.standard.set(Array(favorites), forKey: Self.favoritesDefaultsKey)
        playlists.updateFavorite(liked, songID: id)
    }

    public func toggleCollectionFavorite(_ route: LibraryRoute) {
        if case .playlist(let id) = route { playlists.toggleFavorite(id) }
        else if favoriteCollections.contains(route) { favoriteCollections.remove(route) }
        else { favoriteCollections.insert(route) }
    }

    public func togglePin(_ route: LibraryRoute) {
        if case .playlist(let id) = route { playlists.togglePin(id) }
        if pinOrder.contains(route) { pinOrder.removeAll { $0 == route } }
        else { pinOrder.append(route) }
    }

    // MARK: - FrontAM Actions & Services

    public var collectionActions: CollectionMenuActions {
        CollectionMenuActions(
            play: playCollection,
            playNext: { self.enqueue($0, next: true) },
            playLater: { self.enqueue($0, next: false) },
            toggleFavorite: toggleCollectionFavorite,
            togglePin: togglePin,
            addToPlaylist: { self.playlists.pendingAddition = .init(songs: self.tracks(in: $0)) },
            playbackSource: { self.playback.playbackSourceTitle },
            requestMove: { self.playlists.pendingMove = self.playlists.playlist($0) },
            canDelete: { if case .playlist(let id) = $0 { self.playlists.canDelete(id) } else { false } },
            edit: { if case .playlist(let id) = $0 { self.playlists.pendingEdit = self.playlists.playlist(id) } },
            requestDelete: { if case .playlist(let id) = $0 { self.playlists.pendingDeletion = self.playlists.playlist(id) } },
            delete: { if case .playlist(let id) = $0 { self.playlists.deletePlaylist(id) } },
            notify: toasts.show
        )
    }

    public var songActions: SongMenuActions {
        SongMenuActions(
            play: { self.play($0, at: $1, source: $2) },
            playNext: { song in
                if let melo = self.track(forID: song.id) {
                    self.playback.enqueueMelo(melo, next: true)
                }
            },
            toggleFavorite: { self.toggleFavorite($0.id) },
            removeFromFavorites: { if self.isFavorite($0.id) { self.toggleFavorite($0.id) } },
            addToPlaylist: { self.playlists.pendingAddition = .init(songs: [$0]) },
            playLater: { song in
                if let melo = self.track(forID: song.id) {
                    self.playback.enqueueMelo(melo, next: false)
                }
            },
            playbackSource: { self.playback.playbackSourceTitle },
            albumPreview: { _, route in self.preview(for: route) },
            notify: toasts.show
        )
    }

    public func playerServices(
        open: @escaping (LibraryRoute) -> Void,
        openAudioQualitySettings: @escaping () -> Void
    ) -> PlayerServices {
        let actions = PlayerActions(
            isFavorite: isFavorite,
            toggleFavorite: toggleFavorite,
            addToPlaylist: { id in
                if let melo = self.track(forID: id) {
                    self.playlists.pendingAddition = .init(songs: [self.librarySongItem(melo)])
                }
            },
            openAlbum: { id in
                if let melo = self.track(forID: id) {
                    open(.album(melo.resolvedAlbumID))
                }
            },
            openArtist: { id in
                if let melo = self.track(forID: id), let first = melo.resolvedArtistNames.first {
                    open(.artist("artist:\(first)"))
                }
            },
            artistNames: { id in
                self.track(forID: id)?.resolvedArtistNames ?? []
            },
            openNamedArtist: { name, _ in
                open(.artist("artist:\(name)"))
            },
            notify: { notice in
                let toast: LibraryToast = switch notice {
                case .favorited: .favorited
                case .unfavorited: .unfavorited
                case .playingNext: .playingNext
                case .addedToQueue: .addedToQueue
                }
                self.toasts.show(toast)
            },
            audioQuality: { id in
                self.track(forID: id)?.toPlayerAudioQuality(fallbackPreference: self.currentQualityPreference)
            },
            openAudioQualitySettings: openAudioQualitySettings
        )

        let lyricsSource = PlayerLyricsSource(
            revision: { self.lyricsService.revision },
            load: { trackID in
                guard let melo = self.track(forID: trackID) else { return PlayerLyrics() }
                return await self.lyricsService.loadPlayerLyrics(for: melo)
            },
            importFile: { url, trackID in
                try self.lyricsService.importLyricFile(url, for: trackID)
            }
        )

        let artworkProvider = PlayerArtworkProvider(
            cached: { self.cachedImage(at: $0.url) },
            load: { try await self.loadImage(from: $0.url) }
        )

        return PlayerServices(actions: actions, lyrics: lyricsSource, artwork: artworkProvider)
    }

    // MARK: - Artwork Cache

    private func cachedImage(at url: URL) -> UIImage? {
        artworkMemoryCache.object(forKey: url as NSURL)
    }

    private func loadImage(from url: URL) async throws -> UIImage {
        if let cached = artworkMemoryCache.object(forKey: url as NSURL) {
            return cached
        }
        let data: Data
        if url.isFileURL {
            data = try Data(contentsOf: url)
        } else {
            let (remoteData, _) = try await URLSession.shared.data(from: url)
            data = remoteData
        }
        guard let image = UIImage(data: data) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        artworkMemoryCache.setObject(image, forKey: url as NSURL)
        return image
    }

    // MARK: - Home & Search (NeoMusic Layout Hierarchy)

    public func rebuildHomeAndCatalog() {
        let allByID = Dictionary(allKnownSongItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        playlists.bindSongs(allByID)

        home.isGuest = !netease.isSignedIn
        var quick: [HomeQuickActionItem] = []
        if let firstDaily = netease.dailySongs.first {
            quick.append(HomeQuickActionItem(
                action: .dailySongs,
                artwork: artwork(for: firstDaily.coverUrl),
                subtitle: "根据你的听歌口味更新"
            ))
        }
        if let firstLocal = localTracks.first {
            quick.append(HomeQuickActionItem(
                action: .privateRoaming,
                artwork: artwork(for: firstLocal.resolvedArtworkURL),
                subtitle: "随机漫游本地无损曲库"
            ))
        }
        quick.append(HomeQuickActionItem(
            action: .similarSongs,
            artwork: nil,
            subtitle: "从当前歌曲继续探索"
        ))
        home.quickActions = quick

        var sections: [HomeContentSection] = []
        if !albums.isEmpty {
            let coverItems = albums.prefix(12).compactMap { album -> HomeContentItem? in
                guard let route = album.route else { return nil }
                return HomeContentItem(
                    id: album.id,
                    title: album.title,
                    subtitle: album.subtitle ?? "",
                    artwork: album.artwork,
                    action: .navigate(route)
                )
            }
            sections.append(HomeContentSection(id: "local-albums", title: "本地专辑", kind: .covers, items: coverItems))
        }

        if !netease.playlists.isEmpty {
            let ncmItems = netease.playlists.prefix(12).map { pl in
                HomeContentItem(
                    id: pl.id,
                    title: pl.name,
                    subtitle: pl.creatorName ?? "\(pl.trackCount) 首歌曲",
                    artwork: artwork(for: pl.coverUrl),
                    action: .navigate(.playlist(pl.id))
                )
            }
            sections.append(HomeContentSection(id: "ncm-playlists", title: "网易云歌单", kind: .covers, items: ncmItems))
        }

        let songSource = netease.dailySongs.isEmpty ? Array(localTracks.prefix(12)) : Array(netease.dailySongs.prefix(12))
        if !songSource.isEmpty {
            sections.append(HomeContentSection(
                id: "recommended-songs",
                title: netease.dailySongs.isEmpty ? "最近添加的歌曲" : "每日推荐歌曲",
                kind: .songs,
                items: songSource.map { track in
                    let songItem = librarySongItem(track)
                    return HomeContentItem(
                        id: track.id,
                        title: track.title,
                        subtitle: track.artist,
                        artwork: songItem.artwork,
                        playbackSongID: track.id,
                        action: .playSong
                    )
                }
            ))
        }
        home.sections = sections
        home.play = { [weak self] _, songID in
            guard let self, let track = self.track(forID: songID) else { return }
            self.playSong(self.librarySongItem(track))
        }
        home.performQuickAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .dailySongs:
                if !self.netease.dailySongs.isEmpty {
                    self.playback.play(self.netease.dailySongs, source: "每日推荐")
                }
            case .privateRoaming, .similarSongs:
                let pool = self.localTracks + self.netease.dailySongs
                if !pool.isEmpty {
                    self.playback.play(pool, source: "漫游", shuffled: true)
                }
            default:
                break
            }
        }
        home.refresh = { [weak self] in
            guard let self else { return }
            await self.scanLocalMusic()
            if self.netease.isSignedIn {
                await self.refreshOnline()
            }
        }
    }

    private func configureSearch() {
        search.categories = [
            MusicSearchCategory(id: "lossless", title: "无损本地", colorIndex: 5, isHot: true),
            MusicSearchCategory(id: "netease", title: "网易云精选", colorIndex: 1, isHot: true),
            MusicSearchCategory(id: "recent", title: "最近添加", colorIndex: 4),
            MusicSearchCategory(id: "favorites", title: "喜爱歌曲", colorIndex: 2),
        ]
        search.keywords = ["FLAC", "纯音乐", "夜晚", "周杰伦"]
        search.onQuery = { [weak self] in self?.updateLocalSearch() }
        search.onKind = { [weak self] in self?.updateLocalSearch() }
        search.onSubmit = { [weak self] in
            guard let self else { return }
            let q = self.search.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return }
            self.search.history.removeAll { $0 == q }
            self.search.history.insert(q, at: 0)
            self.updateLocalSearch()
            Task { await self.performOnlineSearch(query: q) }
        }
        search.onRemoveHistory = { [weak self] term in
            if let term { self?.search.history.removeAll { $0 == term } }
            else { self?.search.history.removeAll() }
        }
        search.onOpen = { [weak self] item in
            if let song = item.song { self?.playSong(song) }
        }
    }

    private func updateLocalSearch() {
        let q = search.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            search.suggestions = []
            search.groups = []
            search.cachedGroups = [:]
            return
        }
        let localMatches = allLocalSongItems.filter {
            $0.title.localizedStandardContains(q) ||
            $0.artist.localizedStandardContains(q) ||
            $0.album.localizedStandardContains(q)
        }.map {
            MusicSearchItem(id: $0.id, kind: .song, title: $0.title, subtitle: $0.artist, artwork: $0.artwork, song: $0)
        }
        let onlineMatches = onlineSearchSongs.map { track in
            let item = librarySongItem(track)
            return MusicSearchItem(id: item.id, kind: .song, title: item.title, subtitle: "\(item.artist) · 网易云", artwork: item.artwork, song: item)
        }
        let playlistMatches = onlineSearchPlaylists.map { pl in
            MusicSearchItem(id: pl.id, kind: .playlist, title: pl.name, subtitle: pl.creatorName ?? "", artwork: artwork(for: pl.coverUrl), route: .playlist(pl.id))
        }

        let allSongs = localMatches + onlineMatches
        search.suggestions = Array(allSongs.prefix(6))
        var groups: [MusicSearchGroup] = []
        if !allSongs.isEmpty { groups.append(MusicSearchGroup(kind: .song, items: allSongs)) }
        if !playlistMatches.isEmpty { groups.append(MusicSearchGroup(kind: .playlist, items: playlistMatches)) }
        search.cachedGroups[.combined] = groups
        search.cachedGroups[.song] = allSongs.isEmpty ? [] : [MusicSearchGroup(kind: .song, items: allSongs)]
        search.cachedGroups[.playlist] = playlistMatches.isEmpty ? [] : [MusicSearchGroup(kind: .playlist, items: playlistMatches)]
        search.groups = search.cachedGroups[search.kind] ?? []
    }

    private func performOnlineSearch(query: String) async {
        guard let results = try? await netease.search(keyword: query) else { return }
        onlineSearchSongs = results.songs
        onlineSearchPlaylists = results.playlists
        for t in results.songs { onlineTracksByID[t.id] = t }
        updateLocalSearch()
    }

    // MARK: - Backup Export / Import (Desktop Melo-Music Compatible)

    public func exportBackupData() throws -> Data {
        let data = MeloBackupData(
            localPlaylists: playlists.exportBackupPlaylists(),
            likedTrackIds: Array(favorites).sorted(),
            trackLyricOffsets: lyricsService.offsets,
            transitionMode: playback.isCrossfadeEnabled ? "crossfade" : "off",
            crossfadeSeconds: playback.crossfadeSeconds,
            loudnessNormalization: playback.loudnessNormalization,
            audioCacheEnabled: true
        )
        return try MeloBackupService.encode(data)
    }

    public func importBackupData(from url: URL) throws -> MeloBackupImportSummary {
        let needsStop = url.startAccessingSecurityScopedResource()
        defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
        let raw = try Data(contentsOf: url)
        let decoded = try MeloBackupService.decode(raw)

        var playlistCount = 0
        if let pls = decoded.localPlaylists {
            playlistCount = playlists.mergeBackupPlaylists(pls)
        }
        var likeCount = 0
        if let likes = decoded.likedTrackIds {
            let before = favorites.count
            favorites.formUnion(likes)
            likeCount = max(0, favorites.count - before)
            UserDefaults.standard.set(Array(favorites), forKey: Self.favoritesDefaultsKey)
        }
        var offsetCount = 0
        if let offsets = decoded.trackLyricOffsets {
            lyricsService.replaceOffsets(offsets)
            offsetCount = offsets.count
        }
        if let fade = decoded.crossfadeSeconds, fade > 0 {
            playback.crossfadeSeconds = min(max(fade, 1.5), 10.0)
        }
        if let mode = decoded.transitionMode {
            playback.isCrossfadeEnabled = (mode != "off")
        }
        if let norm = decoded.loudnessNormalization {
            playback.loudnessNormalization = norm
        }

        rebuildHomeAndCatalog()
        let summary = MeloBackupImportSummary(playlists: playlistCount, likes: likeCount, lyricOffsets: offsetCount)
        lastBackupNotice = "已导入 \(playlistCount) 个歌单、\(likeCount) 首喜爱、\(offsetCount) 条歌词偏移"
        return summary
    }
}
