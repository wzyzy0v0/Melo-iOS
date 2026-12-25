import SwiftUI
import FrontAMPlayer
import FrontAMPopup

extension EnvironmentValues {
    @Entry var makeSongCommentsSheet: (@MainActor () -> AnyView)? = nil
    @Entry var canOpenSongComments = false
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
    var initialPage: NowPlayingPage = .artwork
    var onDismiss: (() -> Void)? = nil
    var isActive = true
    var onPresentationColorSchemeChange: ((ColorScheme) -> Void)? = nil
    @State private var cache = PlayerPresentationCache()
    @State private var showsComments = false

    var body: some View {
        let services = cache.fullScreen(actions: actions, library: library, loadArtwork: loadArtwork)
        FullScreenPlayerView(player: player,
            services: services,
            initialPage: initialPage, isActive: isActive, onDismiss: onDismiss,
            onPresentationColorSchemeChange: onPresentationColorSchemeChange,
            artworkTransition: FrontAMPopupArtworkTransition())
            .overlay(alignment: .topTrailing) {
                if isActive, canOpenSongComments, makeSongCommentsSheet != nil {
                    Button {
                        showsComments = true
                    } label: {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay {
                                Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                            }
                    }
                    .padding(.top, 12)
                    .padding(.trailing, 20)
                    .accessibilityLabel("查看评论")
                }
            }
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
