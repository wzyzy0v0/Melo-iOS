import SwiftUI
import FrontAMPlayer
import FrontAMPopup

extension EnvironmentValues {
    @Entry var makeSongCommentsSheet: (@MainActor () -> AnyView)? = nil
    @Entry var canOpenSongComments = false
    @Entry var songCommentsBadge: String? = nil
}

// A view owns the cache. Providers capture only the relay, so they can use the
// current environment action without retaining their own cache.
@MainActor final class PlayerPresentationCache {
    private final class Relay {
        var action = ArtworkLoadAction()
    }
    private let relay = Relay()
    private var services: PlayerServices?
    private lazy var miniArtwork = NeoMusicPlayerServices.artwork(
        usesTargetBounds: true, prepare: { [relay] id in relay.action(id) }
    )

    func popupArtwork(_ action: ArtworkLoadAction) -> PlayerArtworkProvider {
        relay.action = action
        return miniArtwork
    }

    func fullScreen(actions: PlayerActions, library: PlayerLyricsController,
                    loadArtwork: ArtworkLoadAction) -> PlayerServices {
        relay.action = loadArtwork
        if let services, services.actions === actions, services.lyrics === library.source {
            return services
        }
        let updated = NeoMusicPlayerServices.make(
            actions: actions, library: library,
            prepareArtwork: { [relay] id in relay.action(id) },
            prepareQueueArtwork: { [relay] id, foreground in
                if let handler = relay.action.queueHandler { return handler(id, foreground) }
                if foreground { relay.action(id) }
                return nil
            }
        )
        services = updated
        return updated
    }
}

struct PlayerNowPlayingHostView: View {
    @Environment(PlayerState.self) private var player
    @Environment(PlayerActions.self) private var actions
    @Environment(PlayerLyricsController.self) private var library
    @Environment(\.artworkLoadAction) private var loadArtwork
    @Environment(\.makeSongCommentsSheet) private var makeSongCommentsSheet
    @Environment(\.canOpenSongComments) private var canOpenSongComments
    @Environment(\.songCommentsBadge) private var songCommentsBadge
    var initialPage: NowPlayingPage = .artwork
    var onDismiss: (() -> Void)? = nil
    var isActive = true
    var onPresentationColorSchemeChange: ((ColorScheme) -> Void)? = nil
    @State private var cache = PlayerPresentationCache()
    @State private var showsComments = false

    private var commentsAction: PlayerCommentsAction? {
        guard isActive, canOpenSongComments, makeSongCommentsSheet != nil else { return nil }
        return PlayerCommentsAction { showsComments = true }
    }

    var body: some View {
        let services = cache.fullScreen(actions: actions, library: library, loadArtwork: loadArtwork)
        FullScreenPlayerView(player: player,
            services: services,
            initialPage: initialPage, isActive: isActive, onDismiss: onDismiss,
            onPresentationColorSchemeChange: onPresentationColorSchemeChange,
            artworkTransition: FrontAMPopupArtworkTransition())
            .environment(\.playerCommentsAction, commentsAction)
            .environment(\.playerCommentsBadge, songCommentsBadge)
            .sheet(isPresented: $showsComments) {
                if let makeSongCommentsSheet {
                    makeSongCommentsSheet()
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
            }
    }
}

typealias ReferenceNowPlayingView = PlayerNowPlayingHostView
