import Foundation
import FrontAMCore
import FrontAMPages
import Observation

@MainActor @Observable
public final class MeloPlaylistStore: FrontAMPlaylistSource {
    private struct PersistedState: Codable {
        var playlists: [PersistedPlaylist]
        var folders: [PlaylistFolderRecord]
        var placement: [String: String]
        var pinnedIDs: [String]
        var favoriteIDs: [String]
    }

    private struct PersistedPlaylist: Codable {
        var id: String
        var title: String
        var description: String
        var showsOnProfile: Bool
        var addedOrder: Int
        var songIDs: [String]
    }

    private struct PlaylistFolderRecord: Codable {
        var id: String
        var name: String
        var parentID: String?
        var addedOrder: Int
    }

    public private(set) var playlists: [LibraryPlaylistItem] = []
    public private(set) var folders: [PlaylistFolder] = []
    public private(set) var placement: [String: String] = [:]
    public private(set) var recentMove: FrontAMRecentPlaylistMove?

    public var pendingDeletion: LibraryPlaylistItem?
    public var pendingMove: LibraryPlaylistItem?
    public var pendingEdit: LibraryPlaylistItem?
    public var pendingAddition: FrontAMPendingPlaylistAddition?

    public private(set) var contents: [String: [LibrarySongItem]] = [:]
    private var rawSongIDs: [String: [String]] = [:]
    private var pinnedIDs: Set<String> = []
    private var favoriteIDs: Set<String> = []

    // Online playlist metadata hooks wired by MeloLibraryStore
    public var onlineHasMore: Set<String> = []
    public var onlineTrackCounts: [String: Int] = [:]
    public var onlineErrors: [String: String] = [:]
    public var onlineStatus: String?
    public var isRefreshingOnline = false
    public var loadOnlinePlaylist: (@MainActor (String) async -> Void)?
    public var loadMoreOnlinePlaylist: (@MainActor (String) async -> Void)?
    public var retryOnline: (@MainActor () async -> Void)?

    private var onlinePlaylists: [String: LibraryPlaylistItem] = [:]
    private let storageURL: URL

    public init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL.applicationSupportDirectory
        let dir = appSupport.appending(path: "Melo", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storageURL = dir.appending(path: "playlists.json")
        loadFromDisk()
    }

    public func syncOnlinePlaylists(_ summaries: [NeteasePlaylistSummary], artworkBuilder: (String?) -> Artwork) {
        var newOnline: [String: LibraryPlaylistItem] = [:]
        var counts: [String: Int] = [:]
        for (idx, summary) in summaries.enumerated() {
            let item = LibraryPlaylistItem(
                id: summary.id,
                title: summary.name,
                artwork: artworkBuilder(summary.coverUrl),
                description: summary.description ?? "",
                isFavorite: favoriteIDs.contains(summary.id),
                isPinned: pinnedIDs.contains(summary.id),
                addedOrder: 100_000 - idx
            )
            newOnline[summary.id] = item
            counts[summary.id] = summary.trackCount
        }
        onlinePlaylists = newOnline
        onlineTrackCounts = counts
    }

    public func setOnlineSongs(_ songs: [LibrarySongItem], for playlistID: String) {
        contents[playlistID] = songs
    }

    public func bindSongs(_ allSongsByID: [String: LibrarySongItem]) {
        for (id, songIDs) in rawSongIDs where !id.hasPrefix("ncm-pl:") {
            contents[id] = songIDs.compactMap { allSongsByID[$0] }
        }
    }

    public func allDisplayPlaylists() -> [LibraryPlaylistItem] {
        playlists + Array(onlinePlaylists.values).sorted { $0.addedOrder > $1.addedOrder }
    }

    // MARK: - FrontAMPlaylistSource

    public func isAwaitingInitialOnlineDetail(for item: LibraryPlaylistItem) -> Bool {
        item.id.hasPrefix("ncm-pl:") && (contents[item.id]?.isEmpty ?? true)
    }

    public func prepareCompleteCollection(_ id: String) async -> Bool {
        if id.hasPrefix("ncm-pl:"), let loader = loadOnlinePlaylist, (contents[id]?.isEmpty ?? true) {
            await loader(id)
        }
        return playlist(id) != nil
    }

    public func playlist(_ id: String) -> LibraryPlaylistItem? {
        playlists.first { $0.id == id } ?? onlinePlaylists[id]
    }

    public func songs(in id: String) -> [LibrarySongItem] {
        contents[id, default: []]
    }

    @discardableResult
    public func addSongs(_ songs: [LibrarySongItem], to id: String) -> Int {
        guard canDelete(id) else { return 0 }
        var known = Set(contents[id, default: []].map(\.id))
        let additions = songs.filter { known.insert($0.id).inserted }
        contents[id, default: []].append(contentsOf: additions)
        rawSongIDs[id] = contents[id, default: []].map(\.id)
        saveToDisk()
        return additions.count
    }

    public func displayArtwork(of playlist: LibraryPlaylistItem) -> Artwork {
        if case .playlist = playlist.artwork, let first = songs(in: playlist.id).first {
            return first.artwork
        }
        return playlist.artwork
    }

    public func removeSong(_ songID: String, from id: String) {
        contents[id]?.removeAll { $0.id == songID }
        rawSongIDs[id] = contents[id, default: []].map(\.id)
        saveToDisk()
    }

    public func removeSong(at index: Int, from id: String, expectedSongIDs: [String]) -> Bool {
        guard canDelete(id), var tracks = contents[id], tracks.indices.contains(index),
              tracks.map(\.id) == expectedSongIDs else { return false }
        tracks.remove(at: index)
        contents[id] = tracks
        rawSongIDs[id] = tracks.map(\.id)
        saveToDisk()
        return true
    }

    public func updateFavorite(_ favorite: Bool, songID: String) {
        for id in Array(contents.keys) {
            guard let index = contents[id]?.firstIndex(where: { $0.id == songID }) else { continue }
            contents[id]?[index].isFavorite = favorite
        }
    }

    public func savePlaylist(
        _ id: String,
        title: String,
        description: String,
        showsOnProfile: Bool,
        artwork: Artwork,
        songs: [LibrarySongItem]
    ) {
        guard let index = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[index].title = title
        playlists[index].description = description
        playlists[index].showsOnProfile = showsOnProfile
        playlists[index].artwork = artwork
        contents[id] = songs
        rawSongIDs[id] = songs.map(\.id)
        saveToDisk()
    }

    public func toggleFavorite(_ id: String) {
        if favoriteIDs.contains(id) { favoriteIDs.remove(id) } else { favoriteIDs.insert(id) }
        if let index = playlists.firstIndex(where: { $0.id == id }) {
            playlists[index].isFavorite = favoriteIDs.contains(id)
        }
        if var online = onlinePlaylists[id] {
            online.isFavorite = favoriteIDs.contains(id)
            onlinePlaylists[id] = online
        }
        saveToDisk()
    }

    public func togglePin(_ id: String) {
        if pinnedIDs.contains(id) { pinnedIDs.remove(id) } else { pinnedIDs.insert(id) }
        if let index = playlists.firstIndex(where: { $0.id == id }) {
            playlists[index].isPinned = pinnedIDs.contains(id)
        }
        if var online = onlinePlaylists[id] {
            online.isPinned = pinnedIDs.contains(id)
            onlinePlaylists[id] = online
        }
        saveToDisk()
    }

    public func folder(_ id: String) -> PlaylistFolder? {
        folders.first { $0.id == id }
    }

    public func folders(in parentID: String?) -> [PlaylistFolder] {
        folders.filter { $0.parentID == parentID }
    }

    public func playlists(in folderID: String?) -> [LibraryPlaylistItem] {
        let local = playlists.filter { placement[$0.id] == folderID }
        if folderID == nil {
            return local + Array(onlinePlaylists.values).sorted { $0.addedOrder > $1.addedOrder }
        }
        return local
    }

    public func folderID(of playlistID: String) -> String? {
        placement[playlistID]
    }

    public func createPlaylist(named name: String, artwork: Artwork, in folderID: String?) -> LibraryPlaylistItem? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let id = "local-pl:\(UUID().uuidString)"
        let item = LibraryPlaylistItem(
            id: id,
            title: trimmed,
            artwork: artwork,
            addedOrder: Int(Date().timeIntervalSince1970)
        )
        playlists.insert(item, at: 0)
        placement[id] = folderID
        rawSongIDs[id] = []
        contents[id] = []
        saveToDisk()
        return item
    }

    @discardableResult
    public func createFolder(named name: String, in parentID: String?) -> PlaylistFolder {
        let item = PlaylistFolder(id: UUID().uuidString, name: name, parentID: parentID, addedOrder: folders.count)
        folders.append(item)
        saveToDisk()
        return item
    }

    public func move(playlistID: String, to folderID: String?) {
        guard canDelete(playlistID),
              folderID == nil || folders.contains(where: { $0.id == folderID }) else { return }
        placement[playlistID] = folderID
        recentMove = folderID.map(FrontAMRecentPlaylistMove.init)
        saveToDisk()
    }

    public func move(folderID: String, to parentID: String?) {
        guard let index = folders.firstIndex(where: { $0.id == folderID }),
              parentID != folderID,
              parentID.map({ !isDescendant($0, of: folderID) }) ?? true else { return }
        folders[index].parentID = parentID
        saveToDisk()
    }

    public func consumeRecentMove(_ move: FrontAMRecentPlaylistMove) -> PlaylistFolder? {
        guard recentMove == move else { return nil }
        recentMove = nil
        return folder(move.folderID)
    }

    public func canDelete(_ playlistID: String) -> Bool {
        !playlistID.hasPrefix("ncm-pl:") && playlists.contains { $0.id == playlistID }
    }

    public func canCollectPreview(_ item: LibraryPlaylistItem) -> Bool { false }
    public func canUnsubscribe(_ playlistID: String) -> Bool { false }

    public func deletePlaylist(_ id: String) {
        playlists.removeAll { $0.id == id }
        placement[id] = nil
        contents[id] = nil
        rawSongIDs[id] = nil
        pinnedIDs.remove(id)
        favoriteIDs.remove(id)
        saveToDisk()
    }

    public func deleteFolder(_ id: String) {
        guard let item = folder(id) else { return }
        for playlist in playlists(in: id) where canDelete(playlist.id) {
            placement[playlist.id] = item.parentID
        }
        for index in folders.indices where folders[index].parentID == id {
            folders[index].parentID = item.parentID
        }
        folders.removeAll { $0.id == id }
        saveToDisk()
    }

    public func renameFolder(_ id: String, to name: String) {
        if let index = folders.firstIndex(where: { $0.id == id }) {
            folders[index].name = name
            saveToDisk()
        }
    }

    public func isDescendant(_ id: String, of ancestorID: String) -> Bool {
        var parent = folder(id)?.parentID
        while let current = parent {
            if current == ancestorID { return true }
            parent = folder(current)?.parentID
        }
        return false
    }

    // MARK: - Backup Interop

    public func exportBackupPlaylists() -> [MeloBackupPlaylist] {
        playlists.map { pl in
            let tracks = contents[pl.id, default: []].map { song in
                MeloBackupTrack(
                    id: song.id,
                    rawId: nil,
                    source: song.id.hasPrefix("local:") ? "local" : "netease",
                    title: song.title,
                    artist: song.artist,
                    album: song.album,
                    durationMs: song.duration * 1000,
                    coverUrl: song.artworkURL?.absoluteString
                )
            }
            return MeloBackupPlaylist(id: pl.id, name: pl.title, tracks: tracks, description: pl.description)
        }
    }

    public func mergeBackupPlaylists(_ imported: [MeloBackupPlaylist]) -> Int {
        var added = 0
        for item in imported {
            if playlists.contains(where: { $0.id == item.id }) { continue }
            let pl = LibraryPlaylistItem(
                id: item.id,
                title: item.name,
                artwork: .playlist,
                description: item.description ?? "",
                addedOrder: Int(Date().timeIntervalSince1970) + added
            )
            playlists.append(pl)
            rawSongIDs[item.id] = item.tracks?.map(\.id) ?? []
            added += 1
        }
        if added > 0 { saveToDisk() }
        return added
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: storageURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        pinnedIDs = Set(state.pinnedIDs)
        favoriteIDs = Set(state.favoriteIDs)
        placement = state.placement
        folders = state.folders.map {
            PlaylistFolder(id: $0.id, name: $0.name, parentID: $0.parentID, addedOrder: $0.addedOrder)
        }
        playlists = state.playlists.map {
            LibraryPlaylistItem(
                id: $0.id,
                title: $0.title,
                artwork: .playlist,
                description: $0.description,
                showsOnProfile: $0.showsOnProfile,
                isFavorite: favoriteIDs.contains($0.id),
                isPinned: pinnedIDs.contains($0.id),
                addedOrder: $0.addedOrder
            )
        }
        for pl in state.playlists {
            rawSongIDs[pl.id] = pl.songIDs
        }
    }

    private func saveToDisk() {
        let state = PersistedState(
            playlists: playlists.map {
                PersistedPlaylist(
                    id: $0.id,
                    title: $0.title,
                    description: $0.description,
                    showsOnProfile: $0.showsOnProfile,
                    addedOrder: $0.addedOrder,
                    songIDs: rawSongIDs[$0.id] ?? contents[$0.id]?.map(\.id) ?? []
                )
            },
            folders: folders.map {
                PlaylistFolderRecord(id: $0.id, name: $0.name, parentID: $0.parentID, addedOrder: $0.addedOrder)
            },
            placement: placement,
            pinnedIDs: Array(pinnedIDs),
            favoriteIDs: Array(favoriteIDs)
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
