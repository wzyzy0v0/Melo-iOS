// Source: NeoDizzy / MeloX-derived song menu presentation (GPL-3.0).
import FrontAMCore
import SwiftUI
import UIKit

public struct PlayerAudioQuality: Equatable, Sendable {
    public enum Kind: Sendable {
        case standard, high, lossless, hiRes, localFile
    }

    public let title: String
    public var detail: String? = nil
    public var kind: Kind

    public init(title: String, detail: String? = nil, kind: Kind) {
        self.title = title; self.detail = detail; self.kind = kind
    }

    public var isLocalFormat: Bool { kind == .localFile }

}

@MainActor public struct PlayerMenuSubmenuItem: Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String?
    public let isSelected: Bool
    public let perform: @MainActor () -> Void

    public init(id: String, title: String, systemImage: String? = nil, isSelected: Bool = false, perform: @escaping @MainActor () -> Void) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.perform = perform
    }
}

@MainActor public struct PlayerMenuSubmenu: Identifiable {
    public let id: String
    public let title: String
    public let systemImage: String
    public let items: [PlayerMenuSubmenuItem]

    public init(id: String, title: String, systemImage: String, items: [PlayerMenuSubmenuItem]) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.items = items
    }
}

@MainActor struct SongMenuConfiguration {
    var primary: [SongRowAction]
    let secondary: [SongRowAction]
    var artistTitle: String
    var artists: [SongRowAction]
    var extras: [SongRowAction]
    var submenus: [PlayerMenuSubmenu] = []

    var nativeItems: [UIMenuElement] {
        func action(_ item: SongRowAction) -> UIAction {
            UIAction(title: item.title, image: UIImage(systemName: item.systemImage),
                     attributes: item.disabled ? [.disabled] : item.role == .destructive ? [.destructive] : []) { _ in item.perform() }
        }
        func submenuElement(_ menu: PlayerMenuSubmenu) -> UIMenu {
            let children = menu.items.map { item in
                UIAction(
                    title: item.title,
                    image: item.systemImage.flatMap { UIImage(systemName: $0) },
                    state: item.isSelected ? .on : .off
                ) { _ in item.perform() }
            }
            return UIMenu(title: menu.title, image: UIImage(systemName: menu.systemImage), children: children)
        }
        let quick = UIMenu(options: .displayInline, children: primary.map(action))
        quick.preferredElementSize = .medium
        var navigation: [UIMenuElement] = secondary.map(action)
        if artists.count == 1, let artist = artists.first {
            navigation.append(UIAction(title: artistTitle, image: UIImage(systemName: "music.microphone")) { _ in artist.perform() })
        } else if !artists.isEmpty {
            navigation.append(UIMenu(title: artistTitle, image: UIImage(systemName: "music.microphone"), children: artists.map(action)))
        }
        var result: [UIMenuElement] = [quick]
        if !navigation.isEmpty { result.append(UIMenu(options: .displayInline, children: navigation)) }
        if !submenus.isEmpty || !extras.isEmpty {
            var extraElements: [UIMenuElement] = submenus.map(submenuElement)
            extraElements.append(contentsOf: extras.map(action))
            result.append(UIMenu(options: .displayInline, children: extraElements))
        }
        return result
    }
}

struct ReferenceSongMenuContents: View {
    let configuration: SongMenuConfiguration
    var body: some View {
        ControlGroup {
            ForEach(configuration.primary) { item in action(item) }
        }
        Section {
            ForEach(configuration.secondary) { item in action(item) }
            if configuration.artists.count == 1, let artist = configuration.artists.first {
                Button(configuration.artistTitle, systemImage: "music.microphone", action: artist.perform)
            } else if !configuration.artists.isEmpty {
                Menu(configuration.artistTitle, systemImage: "music.microphone") {
                    ForEach(configuration.artists) { item in action(item) }
                }
            }
        }
        if !configuration.submenus.isEmpty || !configuration.extras.isEmpty {
            Section {
                ForEach(configuration.submenus) { submenu in
                    Menu(submenu.title, systemImage: submenu.systemImage) {
                        ForEach(submenu.items) { item in
                            Button {
                                item.perform()
                            } label: {
                                if item.isSelected {
                                    Label(item.title, systemImage: "checkmark")
                                } else {
                                    Text(item.title)
                                }
                            }
                        }
                    }
                }
                ForEach(configuration.extras) { item in action(item) }
            }
        }
    }
    private func action(_ item: SongRowAction) -> some View {
        Button(item.title, systemImage: item.systemImage, role: item.role, action: item.perform)
            .disabled(item.disabled)
    }
}

@MainActor @Observable public final class PlayerActions {
    fileprivate let prepareFavoriteFeedback: @MainActor () -> Void
    private let feedbackAction: () -> Void
    private let favoriteLookup: (String) -> Bool
    private let favoriteAction: (String) -> Void
    private let favoriteCompletesSynchronously: ((String) -> Bool)?
    private let playlistAction: (String) -> Void
    private let albumAction: (String) -> Void
    private let artistAction: (String) -> Void
    private let artistLookup: ((String) -> [String])?
    private let namedArtistAction: ((String, String) -> Void)?
    private let notifyAction: (PlayerNotice) -> Void
    private let audioQualityLookup: ((String) -> PlayerAudioQuality?)?
    private let audioQualitySettingsAction: (() -> Void)?
    public var playSimilar: ((PlayerTrack) -> Void)? = nil
    public var canPlaySimilar: (PlayerTrack) -> Bool = { _ in false }
    public var extraSubmenus: (PlayerTrack) -> [PlayerMenuSubmenu] = { _ in [] }
    public init(isFavorite: @escaping (String) -> Bool, toggleFavorite: @escaping (String) -> Void,
         addToPlaylist: @escaping (String) -> Void, openAlbum: @escaping (String) -> Void,
         openArtist: @escaping (String) -> Void, artistNames: ((String) -> [String])? = nil,
         openNamedArtist: ((String, String) -> Void)? = nil,
         prepareFavoriteFeedback: @escaping @MainActor () -> Void = {},
         feedback: @escaping () -> Void = {},
         notify: @escaping (PlayerNotice) -> Void = { _ in },
         completesFavoriteSynchronously: ((String) -> Bool)? = nil,
         audioQuality: ((String) -> PlayerAudioQuality?)? = nil,
         openAudioQualitySettings: (() -> Void)? = nil,
         playSimilar: ((PlayerTrack) -> Void)? = nil,
         canPlaySimilar: @escaping (PlayerTrack) -> Bool = { _ in false },
         extraSubmenus: @escaping (PlayerTrack) -> [PlayerMenuSubmenu] = { _ in [] }) {
        artistLookup = artistNames; namedArtistAction = openNamedArtist
        favoriteLookup = isFavorite; favoriteAction = toggleFavorite; favoriteCompletesSynchronously = completesFavoriteSynchronously
        playlistAction = addToPlaylist; albumAction = openAlbum; artistAction = openArtist
        self.prepareFavoriteFeedback = prepareFavoriteFeedback
        feedbackAction = feedback
        notifyAction = notify
        audioQualityLookup = audioQuality
        audioQualitySettingsAction = openAudioQualitySettings
        self.playSimilar = playSimilar
        self.canPlaySimilar = canPlaySimilar
        self.extraSubmenus = extraSubmenus
    }
    public func isFavorite(_ track: PlayerTrack) -> Bool { favoriteLookup(track.id) }
    public func addToPlaylist(_ track: PlayerTrack) { playlistAction(track.id) }
    public func openAlbum(_ track: PlayerTrack) { albumAction(track.id) }
    public func audioQuality(for track: PlayerTrack) -> PlayerAudioQuality? { audioQualityLookup?(track.id) }
    public var canOpenAudioQualitySettings: Bool { audioQualitySettingsAction != nil }
    public func openAudioQualitySettings() { audioQualitySettingsAction?() }

    public func artistNames(for track: PlayerTrack) -> [String] {
        if let artistLookup { return artistLookup(track.id) }
        return track.artists.isEmpty ? [] : [track.artists]
    }
    public func openArtist(_ name: String, track: PlayerTrack) {
        if let namedArtistAction { namedArtistAction(track.id, name) } else { artistAction(track.id) }
    }
    public func notify(_ toast: PlayerNotice) { notifyAction(toast) }
    public func toggleFavorite(_ track: PlayerTrack) {
        let removing = isFavorite(track)
        let completesImmediately = favoriteCompletesSynchronously?(track.id) ?? true
        favoriteAction(track.id)
        if completesImmediately {
            feedbackAction()
            notify(removing ? .unfavorited : .favorited)
        }
    }
}

@MainActor struct SongRowAction: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    var role: ButtonRole?
    var disabled = false
    let perform: () -> Void
}

extension EnvironmentValues {
    @Entry var playerHistoryMenuEvent: UUID? = nil
}

public struct MiniPlayerTrackMenuButton: View {
    public let track: PlayerTrack?
    public var iconSize: CGFloat = 16
    public var buttonWidth: CGFloat = 36
    public var buttonHeight: CGFloat = 40
    @Environment(PlayerActions.self) private var actions: PlayerActions?

    public init(track: PlayerTrack?, iconSize: CGFloat = 16, buttonWidth: CGFloat = 36, buttonHeight: CGFloat = 40) {
        self.track = track
        self.iconSize = iconSize
        self.buttonWidth = buttonWidth
        self.buttonHeight = buttonHeight
    }

    public var body: some View {
        if let track, actions != nil {
            SongMenuHost(track: track) { configuration in
                Menu {
                    ReferenceSongMenuContents(configuration: configuration)
                } label: {
                    menuIcon
                }
                .tint(.primary)
                .foregroundStyle(.primary)
                .accessibilityLabel(playerText("更多"))
                .accessibilityIdentifier("mini.more")
            }
        } else {
            menuIcon
                .opacity(0.3)
                .accessibilityHidden(true)
        }
    }

    private var menuIcon: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: buttonWidth, height: buttonHeight)
            .contentShape(.rect)
    }
}

struct SongMenuHost<Content: View>: View {
    let track: PlayerTrack
    var play: (() -> Void)? = nil
    var extras: [SongRowAction] = []
    @ViewBuilder let content: (SongMenuConfiguration) -> Content
    @Environment(PlayerActions.self) private var actions
    @Environment(PlayerState.self) private var player
    @Environment(\.playerHistoryMenuEvent) private var historyEvent
    var body: some View { content(configuration) }
    private func enqueue(next: Bool) {
        if let historyEvent {
            guard player.enqueueHistoryEvent(historyEvent, next: next) else { return }
        } else {
            player.enqueue(track, next: next)
        }
        actions.notify(next ? .playingNext : .addedToQueue)
    }

    private var configuration: SongMenuConfiguration {
        let liked = actions.isFavorite(track)
        var primary: [SongRowAction] = []
        if let play {
            // Queue and history rows supply the action for this particular occurrence.
            primary.append(.init(id: "play", title: "播放", systemImage: "play.fill", perform: play))
        }
        primary.append(.init(id: "favorite", title: liked ? "取消喜欢" : "喜欢", systemImage: "star.fill") { actions.toggleFavorite(track) })
        primary.append(.init(id: "playlist", title: "加入", systemImage: "text.badge.plus") { actions.addToPlaylist(track) })
        var secondary: [SongRowAction] = [
            .init(id: "playNext", title: "下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward") {
                enqueue(next: true)
            },
            .init(id: "playLast", title: "最后播放", systemImage: "text.line.last.and.arrowtriangle.forward") {
                enqueue(next: false)
            },
        ]
        if let playSimilar = actions.playSimilar, actions.canPlaySimilar(track) {
            secondary.append(.init(id: "playSimilar", title: "播放相似歌曲", systemImage: "dot.radiowaves.left.and.right") {
                playSimilar(track)
            })
        }
        secondary.append(.init(id: "album", title: "查看专辑", systemImage: "music.note.square.stack") { actions.openAlbum(track) })
        let artists = actions.artistNames(for: track).enumerated().map { index, name in
            SongRowAction(id: "artist/\(index)", title: name, systemImage: "music.microphone") { actions.openArtist(name, track: track) }
        }
        return .init(primary: primary, secondary: secondary, artistTitle: "查看艺人", artists: artists, extras: extras, submenus: actions.extraSubmenus(track))
    }
}

struct FavoriteButton: View {
    let track: PlayerTrack
    var playerStyle = false
    @Environment(PlayerActions.self) private var actions
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.nowPlayingControlScale) private var controlScale
    private var liked: Bool { actions.isFavorite(track) }
    var body: some View {
        if playerStyle {
            Button { actions.toggleFavorite(track) } label: {
                Image(systemName: liked ? "star.fill" : "star")
                    .resizable().scaledToFit()
                    .fontWeight(.medium)
                    .frame(width: 22.5 * controlScale, height: 22.5 * controlScale)
                    .offset(x: -0.333 * controlScale, y: -1 * controlScale)
                    .nowPlayingPrimary()
                    .contentTransition(.identity)
            }
            .buttonStyle(NowPlayingTransportButtonStyle(
                reducesMotion: reducesMotion,
                diameter: 44 * controlScale,
                showsHighlight: false
            ).preparingFeedback(actions.prepareFavoriteFeedback))
            .accessibilityLabel(liked ? "取消喜欢" : "喜欢")
        } else {
            Button { actions.toggleFavorite(track) } label: {
                Label(liked ? "取消喜欢" : "喜欢", systemImage: "star.fill")
            }
            .accessibilityLabel(liked ? "取消喜欢" : "喜欢")
        }
    }
}
