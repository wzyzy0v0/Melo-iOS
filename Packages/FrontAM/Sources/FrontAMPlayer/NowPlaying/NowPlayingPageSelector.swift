import SwiftUI

public struct PlayerCommentsAction {
    public let open: @MainActor () -> Void
    public init(_ open: @escaping @MainActor () -> Void) { self.open = open }
}

extension EnvironmentValues {
    @Entry public var playerCommentsAction: PlayerCommentsAction? = nil
    @Entry public var playerCommentsBadge: String? = nil
}

struct NowPlayingPageSelector: View {
    @Environment(\.accessibilityReduceMotion)
    private var accessibilityReduceMotion
    @Environment(PlayerState.self) private var player

    @Environment(\.nowPlayingLayout) private var layout
    @Environment(\.playerCommentsAction) private var commentsAction
    @Environment(\.playerCommentsBadge) private var commentsBadge
    @State private var showsAudioOutputName = false

    let page: NowPlayingPage
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool

    var body: some View {
        GeometryReader { proxy in
            if let commentsAction {
                let leftX = layout.hasSeparateControls ? 22 : layout.x(64)
                let midLeftX = layout.hasSeparateControls ? proxy.size.width * 0.36 : layout.x(155)
                let midRightX = layout.hasSeparateControls ? proxy.size.width * 0.64 : layout.x(247)
                let rightX = layout.hasSeparateControls ? proxy.size.width - 22 : layout.x(338)
                ZStack {
                    pageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                        .disabled(!hasLyrics && page != .lyrics)
                        .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                        .position(x: leftX, y: 25)
                    commentsButton(action: commentsAction, badge: commentsBadge, scale: 1)
                        .position(x: midLeftX, y: 25)
                    ReferenceAirPlayButton(opacity: NowPlayingVisualHierarchy.airPlayOpacity) {
                        showsAudioOutputName = $0
                    }
                        .frame(width: 44, height: 44)
                        .position(x: midRightX, y: 25)
                    pageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"),
                               badgeSystemImage: page == .queue ? nil : player.queueModeBadgeSystemImage)
                        .position(x: rightX, y: 25)
                }
            } else {
                ZStack {
                    pageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                        .disabled(!hasLyrics && page != .lyrics)
                        .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                        .position(x: layout.hasSeparateControls ? 22 : layout.x(87), y: 25)
                    ReferenceAirPlayButton(opacity: NowPlayingVisualHierarchy.airPlayOpacity) {
                        showsAudioOutputName = $0
                    }
                        .frame(width: 44, height: 44)
                        .position(x: proxy.size.width / 2, y: 25)
                    pageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"),
                               badgeSystemImage: page == .queue ? nil : player.queueModeBadgeSystemImage)
                        .position(x: layout.hasSeparateControls ? proxy.size.width - 22 : layout.x(315), y: 25)
                }
            }
        }
        .frame(height: 50)
        .padding(.bottom, layout.hasSeparateControls && showsAudioOutputName ? ReferenceAirPlayButton.outputLabelHeight : 0)
        .animation(accessibilityReduceMotion ? nil : .smooth(duration: 0.25), value: hasLyrics)
    }

    private func commentsButton(action: PlayerCommentsAction, badge: String?, scale: CGFloat) -> some View {
        Button { action.open() } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.medium)
                    .frame(width: 22 * scale, height: 19 * scale)
                    .frame(width: 44 * scale, height: 44 * scale)
                    .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)

                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: max(8, 9 * scale), weight: .bold))
                        .monospacedDigit()
                        .nowPlayingPlusLighter(0.92)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4.5 * scale)
                        .frame(minWidth: 17 * scale, height: 15 * scale)
                        .background {
                            Capsule()
                                .fill(.white.opacity(NowPlayingVisualHierarchy.repeatBadgeOpacity))
                                .blendMode(.plusLighter)
                        }
                        .offset(x: 4 * scale, y: 1 * scale)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 44 * scale, height: 44 * scale)
            .contentShape(.circle)
        }
        .buttonStyle(
            NowPlayingTransportButtonStyle(
                reducesMotion: accessibilityReduceMotion,
                springsBack: true,
                diameter: 44 * scale,
                showsHighlight: true
            )
        )
        .accessibilityLabel(badge.map { "评论，\($0) 条" } ?? "评论")
    }

    private func pageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String,
        badgeSystemImage: String? = nil
    ) -> some View {
        let isSelected = page == destination

        return Button {
            onPageTap(destination)
        } label: {
            ZStack(alignment: .topTrailing) {
                Group {
                    if isSelected {
                        ZStack {
                            Circle()
                                .fill(.white.opacity(NowPlayingVisualHierarchy.bottomButtonSelectedFillOpacity))
                                .frame(width: 38, height: 38)
                            Image(systemName: systemImage)
                                .resizable()
                                .symbolVariant(.fill)
                                .fontWeight(.medium)
                                .scaledToFit()
                                .frame(width: destination == .queue ? 20 : 21,
                                       height: destination == .queue ? 15 : 21.5)
                                .blendMode(.destinationOut)
                        }
                        .compositingGroup()
                        .blendMode(.plusLighter)
                        .frame(width: 44, height: 44)
                    } else {
                        Image(systemName: systemImage)
                            .resizable()
                            .symbolVariant(.none)
                            .fontWeight(.medium)
                            .scaledToFit()
                            .frame(width: destination == .queue ? 20 : 21,
                                   height: destination == .queue ? 15 : 21.5)
                            .frame(width: 44, height: 44)
                            .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)
                    }
                }
                .offset(y: isSelected && destination == .lyrics ? 1 : 0)

                if let badgeSystemImage {
                    Image(systemName: badgeSystemImage)
                        .font(.system(size: 9, weight: .bold))
                        .nowPlayingPlusLighter(0.85)
                        .frame(width: 17, height: 17)
                        .background {
                            Circle()
                                .fill(.white.opacity(NowPlayingVisualHierarchy.repeatBadgeOpacity))
                                .blendMode(.plusLighter)
                        }
                        .offset(x: 1, y: 1)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .animation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.1), value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct NowPlayingPadBottomBar: View {
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.nowPlayingControlScale) private var controlScale
    @Environment(\.playerCommentsAction) private var commentsAction
    @Environment(\.playerCommentsBadge) private var commentsBadge

    let page: NowPlayingPage
    let usesCornerLayout: Bool
    let columnWidth: CGFloat
    let splitTotalWidth: CGFloat
    let onPageTap: (NowPlayingPage) -> Void
    let hasLyrics: Bool
    var onOutputNameVisibilityChange: ((Bool) -> Void)? = nil

    var body: some View {
        let s = controlScale
        Group {
            if usesCornerLayout {
                HStack(spacing: 20 * s) {
                    ReferenceAirPlayButton(
                        opacity: NowPlayingVisualHierarchy.airPlayOpacity,
                        outputLabelAlignment: .leading,
                        onOutputNameVisibilityChange: onOutputNameVisibilityChange
                    )
                        .frame(width: 44 * s, height: 44 * s)
                        .padding(.leading, -10 * s)
                    Spacer(minLength: 24 * s)
                    HStack(spacing: 20 * s) {
                        if let commentsAction {
                            padCommentsButton(action: commentsAction, badge: commentsBadge)
                        }
                        padPageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                            .disabled(!hasLyrics && page != .lyrics)
                            .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                        padPageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"))
                    }
                    .padding(.trailing, -6 * s)
                }
                .frame(width: splitTotalWidth)
            } else {
                HStack {
                    padPageButton(page: .lyrics, systemImage: "quote.bubble", accessibilityLabel: playerText("歌词"))
                        .disabled(!hasLyrics && page != .lyrics)
                        .opacity(hasLyrics || page == .lyrics ? 1 : 0.32)
                    if let commentsAction {
                        Spacer()
                        padCommentsButton(action: commentsAction, badge: commentsBadge)
                    }
                    Spacer()
                    ReferenceAirPlayButton(
                        opacity: NowPlayingVisualHierarchy.airPlayOpacity,
                        onOutputNameVisibilityChange: onOutputNameVisibilityChange
                    )
                        .frame(width: 44 * s, height: 44 * s)
                    Spacer()
                    padPageButton(page: .queue, systemImage: "list.bullet", accessibilityLabel: playerText("继续播放"))
                }
                .frame(width: min(columnWidth, commentsAction == nil ? 240 * s : 290 * s))
            }
        }
        .frame(height: 48 * s)
        .animation(accessibilityReduceMotion ? nil : .smooth(duration: 0.25), value: hasLyrics)
    }

    private func padCommentsButton(action: PlayerCommentsAction, badge: String?) -> some View {
        let s = controlScale
        return Button { action.open() } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.medium)
                    .frame(width: 22 * s, height: 19 * s)
                    .frame(width: 44 * s, height: 44 * s)
                    .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)
                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: max(8, 9 * s), weight: .bold))
                        .monospacedDigit()
                        .nowPlayingPlusLighter(0.92)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 4.5 * s)
                        .frame(minWidth: 17 * s, height: 15 * s)
                        .background {
                            Capsule()
                                .fill(.white.opacity(NowPlayingVisualHierarchy.repeatBadgeOpacity))
                                .blendMode(.plusLighter)
                        }
                        .offset(x: 4 * s, y: 1 * s)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 44 * s, height: 44 * s)
            .contentShape(.circle)
        }
        .buttonStyle(
            NowPlayingTransportButtonStyle(
                reducesMotion: accessibilityReduceMotion,
                springsBack: true,
                diameter: 44 * s,
                showsHighlight: true
            )
        )
        .accessibilityLabel(badge.map { "评论，\($0) 条" } ?? "评论")
    }

    private func padPageButton(
        page destination: NowPlayingPage,
        systemImage: String,
        accessibilityLabel: String
    ) -> some View {
        let s = controlScale
        let isSelected = page == destination
        return Button {
            onPageTap(destination)
        } label: {
            Group {
                if isSelected {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(NowPlayingVisualHierarchy.bottomButtonSelectedFillOpacity))
                            .frame(width: 38 * s, height: 38 * s)
                        Image(systemName: systemImage)
                            .resizable()
                            .symbolVariant(.fill)
                            .fontWeight(.medium)
                            .scaledToFit()
                            .frame(width: (destination == .queue ? 20 : 21) * s,
                                   height: (destination == .queue ? 15 : 21.5) * s)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
                    .blendMode(.plusLighter)
                    .frame(width: 44 * s, height: 44 * s)
                } else {
                    Image(systemName: systemImage)
                        .resizable()
                        .symbolVariant(.none)
                        .fontWeight(.medium)
                        .scaledToFit()
                        .frame(width: (destination == .queue ? 20 : 21) * s,
                               height: (destination == .queue ? 15 : 21.5) * s)
                        .frame(width: 44 * s, height: 44 * s)
                        .nowPlayingPlusLighter(NowPlayingVisualHierarchy.bottomButtonUnselectedOpacity)
                }
            }
            .offset(y: isSelected && destination == .lyrics ? 1 * s : 0)
            .frame(width: 44 * s, height: 44 * s)
            .contentShape(.circle)
            .animation(accessibilityReduceMotion ? nil : .easeOut(duration: 0.1), value: isSelected)
        }
        .buttonStyle(
            NowPlayingTransportButtonStyle(
                reducesMotion: accessibilityReduceMotion,
                springsBack: true,
                diameter: 44 * s,
                showsHighlight: !isSelected
            )
        )
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
