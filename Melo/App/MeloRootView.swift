import FrontAM
import SwiftUI
import UIKit

struct MeloRootView: View {
    let library: MeloLibraryStore

    @State private var selectedTab: MeloTab = .home
    @State private var isPlayerPresented = false
    @State private var showsSettings = false
    @State private var showsQualitySettings = false
    @State private var showsLogin = false
    @State private var isSidebarVisible = false
    @State private var navigations = FrontAMTabNavigations<MeloTab, LibraryRoute, LibraryNavigationPreview>(
        initialTabs: MeloTab.reorderable + [.search],
        makeNavigation: { MeloRootView.makeNavigation() }
    )

    @AppStorage(MeloTabOrder.storageKey) private var storedTabOrder = MeloTabOrder.defaultRaw
    @AppStorage(MeloTabOrder.hiddenKey) private var storedTabHidden: String?
    @AppStorage(MeloDefaultsKey.immersiveModeEnabled) private var immersiveModeEnabled = false

    private var activePlaylistIDs: [String] {
        library.playlists.allDisplayPlaylists().compactMap { item in
            guard !item.id.isEmpty, !item.id.contains(",") else { return nil }
            return item.id
        }
    }

    private var displayedTabs: [MeloTab] {
        MeloTabOrder.displayed(order: storedTabOrder, hidden: storedTabHidden, playlists: activePlaylistIDs)
    }

    var body: some View {
        let currentNavigation = navigations.navigation(for: selectedTab)

        FrontAMShell(
            isPlayerPresented: $isPlayerPresented,
            currentRoute: { currentNavigation.topRoute },
            openInCurrentTab: { currentNavigation.open($0, preview: $1) }
        ) { open, popupClosed in
            let services = library.playerServices(
                open: { route in open(route, library.preview(for: route)) },
                openAudioQualitySettings: { showsQualitySettings = true }
            )
            FrontAMTabs(
                selection: $selectedTab,
                colorScheme: currentNavigation.colorScheme,
                orderStore: FrontAMTabStorage(orderKey: MeloTabOrder.storageKey, hiddenKey: MeloTabOrder.hiddenKey),
                customizationIdentifier: "com.wzyzy0v0.melo.tabs",
                order: { displayedTabs },
                sidebarGroups: { sidebarGroups(excluding: Set(displayedTabs)) },
                retainsHiddenTab: { tab in
                    if case .playlist(let id) = tab {
                        return library.playlists.playlist(id) != nil
                    }
                    return true
                },
                onSidebarVisibilityChange: { isSidebarVisible = $0 },
                items: { environment in tabItems(environment: environment) }
            )
            .ignoresSafeArea()
            .environment(services.actions)
            .modifier(
                FrontAMPlayerPopup(
                    isPresented: $isPlayerPresented,
                    artwork: services.artwork,
                    barColorScheme: currentNavigation.colorScheme,
                    onClose: popupClosed,
                    missingArtwork: {
                        ArtworkView(artwork: .missing, cornerRadius: 3)
                            .environment(\.nativeArtworkSurfaceEnabled, false)
                    }
                ) { active, dismiss in
                    FullScreenPlayerView(
                        player: library.player,
                        services: services,
                        isActive: active,
                        onDismiss: dismiss,
                        artworkTransition: FrontAMPopupArtworkTransition()
                    )
                    .environment(\.immersiveCollectionDetailEnabled, immersiveModeEnabled)
                }
            )
        }
        .environment(\.musicAppName, "Melo")
        .environment(\.immersiveCollectionDetailEnabled, immersiveModeEnabled)
        .environment(\.frontAMSidebarVisible, isSidebarVisible)
        .environment(library.player)
        .environment(\.songRowPlayback, library.playback)
        .environment(\.songMenuActions, library.songActions)
        .environment(\.collectionMenuActions, library.collectionActions)
        .environment(\.libraryToastCenter, library.toasts)
        .environment(\.artworkLoadAction, library.artworkLoadAction)
        .environment(\.frontAMPageToolbarAccessory, .init { accountToolbarButton })
        .addToPlaylistSheet(library.playlists, toasts: library.toasts)
        .moveToFolderSheet(library.playlists)
        .playlistEditSheet(library.playlists, songs: { library.allKnownSongItems })
        .libraryToastFeedback(library.toasts)
        .onChange(of: library.playlists.pendingAddition != nil) { _, pending in
            if pending { isPlayerPresented = false }
        }
        .onChange(of: library.playback.errorMessage != nil) { _, hasError in
            if hasError { LibraryHaptics.error() }
        }
        .onChange(of: activePlaylistIDs) { _, ids in
            let live = Set(ids)
            navigations.removeTabs {
                guard case .playlist(let id) = $0 else { return false }
                return !live.contains(id)
            }
        }
        .onAppear {
            library.home.login = { showsLogin = true }
        }
        .sheet(isPresented: $showsSettings) {
            MeloSettingsView(library: library)
        }
        .sheet(isPresented: $showsLogin) {
            NavigationStack {
                NeteaseWebLoginView(netease: library.netease) {
                    showsLogin = false
                    Task { await library.refreshOnline() }
                }
            }
        }
        .sheet(isPresented: $showsQualitySettings) {
            NavigationStack {
                MeloQualitySettingsView(library: library)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("关闭", systemImage: "xmark", role: .close) {
                                showsQualitySettings = false
                            }
                        }
                    }
            }
        }
        .nativeAlert(
            "无法播放",
            message: library.playback.errorMessage,
            isPresented: Binding(
                get: { library.playback.errorMessage != nil },
                set: { if !$0 { library.playback.errorMessage = nil } }
            ),
            colorScheme: currentNavigation.colorScheme,
            actions: [
                NativeAlertAction("重试", style: .default) {
                    library.playback.retryCurrentPlayback()
                },
                NativeAlertAction("好", style: .cancel),
            ]
        )
    }

    private var accountToolbarButton: some View {
        Button {
            showsSettings = true
        } label: {
            MeloAccountAvatar(profile: library.netease.profile, size: 30)
        }
        .accessibilityLabel("账户与设置")
    }

    private func sidebarGroups(excluding topLevel: Set<MeloTab>) -> [FrontAMTabGroup<MeloTab>] {
        let libraryChildren: [MeloTab] = [.library, .artists, .albums, .songs, .favorites, .downloaded]
            .filter { $0 == .library || !topLevel.contains($0) }
        var groups: [FrontAMTabGroup<MeloTab>] = [
            FrontAMTabGroup(
                identifier: "sidebar.library",
                title: "资料库",
                image: UIImage(systemName: "music.note.square.stack.fill"),
                replacesTopTab: topLevel.contains(.library) ? .library : nil,
                children: libraryChildren,
                sidebarOnly: !topLevel.contains(.library)
            )
        ]
        let playlistChildren = activePlaylistIDs
            .map(MeloTab.playlist)
            .filter { !topLevel.contains($0) }
        if !playlistChildren.isEmpty {
            groups.append(
                FrontAMTabGroup(
                    identifier: "sidebar.playlists",
                    title: "播放列表",
                    image: UIImage(systemName: "music.note.list"),
                    replacesTopTab: topLevel.contains(.playlists) ? .playlists : nil,
                    children: playlistChildren,
                    sidebarOnly: true
                )
            )
        }
        return groups
    }

    private func tabItems(environment: EnvironmentValues) -> [FrontAMTabItem<MeloTab>] {
        let allIDs = Array(Set(displayedTabs + sidebarGroups(excluding: Set(displayedTabs)).flatMap(\.children)))
        let ordered = allIDs.sorted { lhs, rhs in
            if lhs == .search { return false }
            if rhs == .search { return true }
            return lhs.rawValue < rhs.rawValue
        }
        return ordered.map { tab in
            let navigation = navigations.navigation(for: tab)
            navigation.configure(environment: environment) { route in
                AnyView(MeloRouteDestination(route: route, library: library).libraryToasts(library.toasts))
            }
            let title: String = {
                if case .playlist(let id) = tab {
                    return library.playlists.playlist(id)?.title ?? tab.title
                }
                return tab.title
            }()
            return FrontAMTabItem(
                id: tab,
                identifier: tab.rawValue,
                title: title,
                image: UIImage(systemName: tab.systemImage),
                isSearch: tab == .search,
                makeController: {
                    navigation.makeNavigationController(
                        root: AnyView(tabRootView(tab).libraryToasts(library.toasts)),
                        rootTitle: title
                    )
                },
                updateNavigationAppearance: { style in
                    navigation.navigationController?.navigationBar.overrideUserInterfaceStyle =
                        navigation.navigationBarColorScheme.map { $0 == .dark ? .dark : .light } ?? style
                }
            )
        }
    }

    @ViewBuilder
    private func tabRootView(_ tab: MeloTab) -> some View {
        switch tab {
        case .home:
            HomeFeedView(model: library.home)
        case .library:
            LibraryHomeView(
                pinned: library.pinned,
                recentlyAdded: library.recentlyAdded,
                playlistLibrary: library.playlists,
                reorderPinned: library.reorderPinned,
                playSong: { id in
                    if let track = library.track(forID: id) {
                        library.playSong(library.librarySongItem(track))
                    }
                },
                songForMenu: { id in
                    library.track(forID: id).map(library.librarySongItem)
                }
            )
        case .favorites:
            let favSongs = library.allKnownSongItems.filter { library.isFavorite($0.id) }
            SongsListView(songs: favSongs) { tracks, shuffled in
                library.play(tracks, source: "喜爱歌曲", shuffled: shuffled)
            }
        case .playlists:
            PlaylistsListView(library: library.playlists)
        case .albums:
            AlbumsGridView(albums: library.albums) { ids, shuffled in
                let tracks = ids.flatMap { library.tracks(in: .album($0)) }
                library.play(tracks, source: "专辑", shuffled: shuffled)
            }
        case .artists:
            ArtistsListView(artists: library.artists)
        case .songs:
            SongsListView(songs: library.allLocalSongItems) { tracks, shuffled in
                library.play(tracks, source: "本地歌曲", shuffled: shuffled)
            }
        case .downloaded:
            DownloadedLibraryView(albums: library.albums)
        case .search:
            SearchPageView(model: library.search)
        case .playlist(let id):
            PlaylistDetailView(
                playlistID: id,
                library: library.playlists,
                songs: library.playlists.songs(in: id),
                availableSongs: { library.allKnownSongItems }
            )
        }
    }

    private static func makeNavigation() -> FrontAMNavigationStack<LibraryRoute, LibraryNavigationPreview> {
        FrontAMNavigationStack(
            previewRoute: \.route,
            initialChrome: { route in
                if case .artist = route { return ("", .never, .dark) }
                return ("", .never, nil)
            },
            preparePage: { page, preview, _ in
                if let backdrop = preview?.albumBackdrop {
                    page.chrome.setBackdrop(color: backdrop.uiColor, colorScheme: backdrop.colorScheme)
                }
            },
            decoratePage: { content, environment, navigation, page, preview in
                let open = OpenLibraryRouteAction(
                    handler: { [weak navigation] in navigation?.open($0) },
                    previewHandler: { [weak navigation] in navigation?.open($0, preview: $1) },
                    sourceHandler: { [weak navigation] in navigation?.open($0, source: $1) },
                    sourceProviderHandler: { [weak navigation] in navigation?.open($0, sourceProvider: $1) },
                    previewSourceHandler: { [weak navigation] in navigation?.open($0, sourceProvider: $2, preview: $1) }
                )
                return AnyView(
                    content
                        .environment(\.frontAMPageToolbarAccessory, environment.frontAMPageToolbarAccessory)
                        .environment(\.collectionMenuActions, environment.collectionMenuActions)
                        .environment(\.songMenuActions, environment.songMenuActions)
                        .environment(\.songRowPlayback, environment.songRowPlayback)
                        .environment(\.libraryToastCenter, environment.libraryToastCenter)
                        .environment(\.artworkLoadAction, environment.artworkLoadAction)
                        .environment(\.colorScheme, environment.colorScheme)
                        .environment(\.dynamicTypeSize, environment.dynamicTypeSize)
                        .environment(\.immersiveCollectionDetailEnabled, environment.immersiveCollectionDetailEnabled)
                        .environment(\.nativeArtworkSurfaceEnabled, true)
                        .environment(\.libraryRouteDestination, .init(makePage: navigation.destination))
                        .environment(\.libraryNavigationPreview, preview)
                        .environment(\.openLibraryRoute, open)
                        .environment(\.closeLibraryDetail, .init { [weak page] in
                            guard let page, let controller = page.navigationController, controller.topViewController === page else { return }
                            controller.popViewController(animated: true)
                        })
                )
            },
            zoomAlignment: { route in
                switch route {
                case .album, .playlist, .libraryArtistAlbum:
                    return { $0.libraryArtworkAlignmentRect() }
                case .artist, .libraryArtist:
                    return { $0.bounds }
                default:
                    return nil
                }
            }
        )
    }
}

private struct MeloRouteDestination: View {
    let route: LibraryRoute
    let library: MeloLibraryStore

    var body: some View {
        switch route {
        case .category(.songs):
            SongsListView(songs: library.allLocalSongItems) { tracks, shuffled in
                library.play(tracks, source: "歌曲", shuffled: shuffled)
            }
        case .category(.albums):
            AlbumsGridView(albums: library.albums) { ids, shuffled in
                let tracks = ids.flatMap { library.tracks(in: .album($0)) }
                library.play(tracks, source: "专辑", shuffled: shuffled)
            }
        case .category(.artists):
            ArtistsListView(artists: library.artists)
        case .category(.playlists):
            PlaylistsListView(library: library.playlists)
        case .category(.downloaded):
            DownloadedLibraryView(albums: library.albums)
        case .downloadedCategory, .downloadedAlbum, .downloadedPlaylist, .downloadedArtist:
            DownloadedLibraryView(albums: library.albums)
        case .album, .libraryArtistAlbum:
            if let item = library.item(for: route) {
                CollectionDetailView(
                    detail: .init(
                        kind: .album,
                        title: item.title,
                        subtitle: item.subtitle,
                        artwork: item.artwork,
                        tint: Color(red: 0, green: 120 / 255, blue: 212 / 255),
                        albumBackdrop: item.albumBackdrop,
                        isFavorite: item.isFavorite,
                        isPinned: item.isPinned,
                        songs: library.tracks(in: route),
                        route: route
                    )
                )
            }
        case .playlist(let id):
            PlaylistDetailView(
                playlistID: id,
                library: library.playlists,
                songs: library.playlists.songs(in: id),
                availableSongs: { library.allKnownSongItems }
            )
            .task(id: id) {
                if id.hasPrefix("ncm-pl:") {
                    _ = await library.playlists.prepareCompleteCollection(id)
                }
            }
        case .playlistFolder(let id):
            PlaylistsListView(library: library.playlists, folderID: id)
        case .artist(let id):
            if let item = library.item(for: route) {
                ArtistDetailView(
                    detail: .init(
                        name: item.title,
                        artwork: item.artwork,
                        isFavorite: item.isFavorite,
                        albums: library.albums(for: id),
                        id: id,
                        biography: "来自你的多源音乐资料库。",
                        songs: library.tracks(in: route)
                    ),
                    playSong: library.playSong,
                    toggleFavorite: { library.toggleCollectionFavorite(route) }
                )
            }
        case .libraryArtist(let id):
            if let artist = library.artists.first(where: { $0.id == id }) {
                LibraryArtistDetailView(
                    artist: artist,
                    play: { library.playCollection(route, shuffled: $0) }
                )
            }
        case .artistSection(let id, let section):
            if section == .albums {
                AlbumsGridView(albums: library.albums(for: id)) { ids, shuffled in
                    library.play(ids.flatMap { library.tracks(in: .album($0)) }, source: "专辑", shuffled: shuffled)
                }
            } else {
                SongsListView(songs: library.tracks(in: route)) { tracks, shuffled in
                    library.play(tracks, source: "歌曲", shuffled: shuffled)
                }
            }
        case .searchCategory(let id):
            SearchCategoryPage(model: library.search, category: id)
        }
    }
}
