import FrontAMCore
import SwiftUI
import UIKit

public enum PlayerBackdropEffectMode: String, CaseIterable, Identifiable, Sendable {
    case appleMusic
    case fluid
    case aurora
    case soft
    case off

    public static let storageKey = "melo.player.backdropEffect.v2"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .appleMusic: "Apple Music 经典"
        case .fluid: "流光丝绸"
        case .aurora: "极光丝带"
        case .soft: "柔和流云"
        case .off: "关闭（静态渐变）"
        }
    }

    public var shaderMode: Float {
        switch self {
        case .appleMusic: 0
        case .fluid: 0
        case .aurora: 1
        case .soft: 2
        case .off: 0
        }
    }
}

struct NowPlayingArtworkBackdrop: View {
    let artworkURL: URL?
    var trackID: String? = nil
    let nextArtworkURL: URL?
    var isPlaying: Bool = true
    var isBehindLyrics: Bool = false
    var ignoresSafeArea = true
    var onFrameChange: ((CGRect) -> Void)? = nil
    var onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil

    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerServices.self) private var services: PlayerServices?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.playerVisualsActive) private var visualsActive
    @AppStorage(PlayerBackdropEffectMode.storageKey) private var effectModeRaw = PlayerBackdropEffectMode.appleMusic.rawValue
    @State private var palette: NowPlayingBackdropPalette?
    @State private var artworkImage: UIImage?
    @State private var renderedTrackID: String?
    @State private var hasDisplayedPalette = false

    private var effectMode: PlayerBackdropEffectMode {
        PlayerBackdropEffectMode(rawValue: effectModeRaw) ?? .appleMusic
    }

    init(
        artworkURL: URL?,
        trackID: String? = nil,
        nextArtworkURL: URL? = nil,
        isPlaying: Bool = true,
        isBehindLyrics: Bool = false,
        ignoresSafeArea: Bool = true,
        onFrameChange: ((CGRect) -> Void)? = nil,
        onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil
    ) {
        self.artworkURL = artworkURL
        self.trackID = trackID
        self.nextArtworkURL = nextArtworkURL
        self.isPlaying = isPlaying
        self.isBehindLyrics = isBehindLyrics
        _renderedTrackID = State(initialValue: trackID)
        self.ignoresSafeArea = ignoresSafeArea
        self.onFrameChange = onFrameChange
        self.onPaletteChange = onPaletteChange
        _palette = State(initialValue: artworkURL.flatMap {
            NowPlayingBackdropCache.shared.cached(for: $0)
        })
        if let artworkURL {
            let req = PlayerArtworkRequest(url: artworkURL, pixelWidth: 240, pixelHeight: 240)
            _artworkImage = State(initialValue: nil)
            _ = req
        }
    }

    private struct BackdropRequestID: Equatable {
        let url: URL?
        let trackID: String?
    }

    private var canPrepare: Bool {
        visualsActive && scenePhase != .background
    }

    private var animatesGradient: Bool {
        canPrepare && isPlaying && !accessibilityReduceMotion && effectMode != .off
    }

    private var crossfadesTracks: Bool {
        canPrepare && !accessibilityReduceMotion
    }

    private var displayedPalette: NowPlayingBackdropPalette? {
        if renderedTrackID != trackID {
            let cached = artworkURL.flatMap { NowPlayingBackdropCache.shared.cached(for: $0) }
            if cached != nil || artworkURL == nil { return cached }
        }
        return palette
    }

    var body: some View {
        let currentRequest = canPrepare ? BackdropRequestID(url: artworkURL, trackID: trackID) : nil
        let nextRequest = canPrepare && nextArtworkURL != artworkURL ? nextArtworkURL : nil
        let activePalette = displayedPalette ?? .fallback
        GeometryReader { proxy in
            ZStack {
                Color.black
                backdropView(for: activePalette, size: proxy.size)
                    .transition(.opacity)
            }
            .animation(crossfadesTracks && hasDisplayedPalette ? .easeInOut(duration: 0.6) : nil,
                       value: displayedPalette)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .background { if let geometry { PlayerMenuAnchor(location: geometry.backdropAnchor) } }
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .named(NowPlayingContentCoordinateSpace.name))
            } action: {
                onFrameChange?($0)
            }
        }
        .ignoresSafeArea(edges: ignoresSafeArea ? .all : [])
        .accessibilityHidden(true)
        .onChange(of: displayedPalette, initial: true) { _, newValue in
            if newValue != nil { hasDisplayedPalette = true }
            onPaletteChange?(newValue)
        }
        .task(id: currentRequest) {
            guard let currentRequest else { return }
            guard let artworkURL = currentRequest.url else {
                if currentRequest.trackID == nil || renderedTrackID != currentRequest.trackID {
                    palette = nil
                    artworkImage = nil
                }
                return
            }
            async let nextPalette = loadPalette(for: artworkURL)
            async let nextImage = loadArtworkImage(for: artworkURL)
            let (resolvedPalette, resolvedImage) = await (nextPalette, nextImage)
            guard !Task.isCancelled else { return }
            if resolvedPalette == nil, currentRequest.trackID != nil, renderedTrackID == currentRequest.trackID { return }
            renderedTrackID = currentRequest.trackID
            palette = resolvedPalette
            if let resolvedImage { artworkImage = resolvedImage }
        }
        .task(id: nextRequest) {
            if let nextRequest {
                _ = await loadPalette(for: nextRequest)
                _ = await loadArtworkImage(for: nextRequest)
            }
        }
    }

    @ViewBuilder
    private func backdropView(for palette: NowPlayingBackdropPalette, size: CGSize) -> some View {
        switch effectMode {
        case .appleMusic where !accessibilityReduceMotion:
            NowPlayingAppleMusicMetalBackdrop(
                artworkImage: artworkImage,
                palette: palette,
                size: size,
                animates: animatesGradient,
                isBehindLyrics: isBehindLyrics,
                reduceMotion: accessibilityReduceMotion
            )
        case .fluid, .aurora, .soft where !accessibilityReduceMotion:
            NowPlayingMetalFluidBackdrop(
                palette: palette,
                effectMode: effectMode,
                size: size,
                animates: animatesGradient
            )
        default:
            MeshGradient(
                width: NowPlayingBackdropPalette.columns,
                height: NowPlayingBackdropPalette.rows,
                points: Self.staticPoints,
                colors: palette.swatches.map(\.color)
            )
        }
    }

    private static let staticPoints: [SIMD2<Float>] = [
        SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
        SIMD2<Float>(0, 0.5), SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1, 0.5),
        SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1),
    ]

    private func loadPalette(for url: URL) async -> NowPlayingBackdropPalette? {
        let cache = NowPlayingBackdropCache.shared
        let artwork = services?.artwork
        let request = PlayerArtworkRequest(url: url, pixelWidth: 240, pixelHeight: 240)
        return await cache.prepare(for: url) {
            try? await artwork?.load(request)
        }
    }

    private func loadArtworkImage(for url: URL) async -> UIImage? {
        let request = PlayerArtworkRequest(url: url, pixelWidth: 240, pixelHeight: 240)
        if let cached = services?.artwork.cached(request) { return cached }
        return try? await services?.artwork.load(request)
    }
}

private func downsampledRenderSize(for size: CGSize, maxEdge: CGFloat) -> CGSize {
    let w = max(1, size.width)
    let h = max(1, size.height)
    let longest = max(w, h)
    guard longest > maxEdge else { return CGSize(width: w, height: h) }
    let scale = maxEdge / longest
    return CGSize(width: max(1, (w * scale).rounded(.toNearestOrAwayFromZero)),
                  height: max(1, (h * scale).rounded(.toNearestOrAwayFromZero)))
}

// Ported from youshen2/MeloX (GPL-3.0), commit 1fe5fbab3f554e8529c4847fc54281a472b7b61a.
private struct NowPlayingAppleMusicMetalBackdrop: View {
    let artworkImage: UIImage?
    let palette: NowPlayingBackdropPalette
    let size: CGSize
    let animates: Bool
    let isBehindLyrics: Bool
    let reduceMotion: Bool

    @Environment(\.colorScheme) private var colorScheme
    @State private var clock = PausableAnimationClock()
    @State private var meshIndex = Int.random(in: 0..<5)
    @State private var pinchMix: Float

    init(
        artworkImage: UIImage?,
        palette: NowPlayingBackdropPalette,
        size: CGSize,
        animates: Bool,
        isBehindLyrics: Bool,
        reduceMotion: Bool
    ) {
        self.artworkImage = artworkImage
        self.palette = palette
        self.size = size
        self.animates = animates
        self.isBehindLyrics = isBehindLyrics
        self.reduceMotion = reduceMotion
        _pinchMix = State(initialValue: isBehindLyrics ? 1 : 0)
    }

    var body: some View {
        let safeSize = CGSize(width: max(1, size.width), height: max(1, size.height))
        let renderSize = downsampledRenderSize(for: safeSize, maxEdge: 260)
        let scaleX = safeSize.width / renderSize.width
        let scaleY = safeSize.height / renderSize.height
        let blackScrim: Float = colorScheme == .dark ? 0.46 : 0.32

        ZStack {
            Color(red: 0.18, green: 0.18, blue: 0.18)

            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animates)) { tick in
                let elapsed = Float(clock.elapsed(at: tick.date))
                baseArtwork(in: renderSize)
                    .layerEffect(
                        ShaderLibrary.bundle(.module).appleMusicBackdropRotation(
                            .float2(renderSize),
                            .float(elapsed),
                            .float4(0, 0, 0, 0),
                            .float(1.28),
                            .float(blackScrim),
                            .float(1.0)
                        ),
                        maxSampleOffset: renderSize
                    )
                    .blur(radius: 34, opaque: true)
                    .layerEffect(
                        ShaderLibrary.bundle(.module).appleMusicBackdropPinch(
                            .float2(renderSize),
                            .float(elapsed),
                            .float(pinchMix),
                            .float(Float(meshIndex))
                        ),
                        maxSampleOffset: renderSize
                    )
                    .frame(width: renderSize.width, height: renderSize.height)
                    .clipped()
                    .scaleEffect(x: scaleX, y: scaleY, anchor: .center)
            }

            Color.white.opacity(0.08)

            LinearGradient(
                colors: [.black.opacity(0), .black],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(0.4)
        }
        .frame(width: safeSize.width, height: safeSize.height)
        .clipped()
        .onAppear { clock.setActive(animates) }
        .onChange(of: animates) { _, active in clock.setActive(active) }
        .onChange(of: isBehindLyrics) { _, newValue in
            withAnimation(
                reduceMotion
                    ? nil
                    : .timingCurve(0.42, 0, 0.58, 1, duration: 0.4)
            ) {
                pinchMix = newValue ? 1 : 0
            }
        }
        .onDisappear { clock.setActive(false) }
    }

    @ViewBuilder
    private func baseArtwork(in renderSize: CGSize) -> some View {
        Group {
            if let artworkImage {
                Image(uiImage: artworkImage)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                MeshGradient(
                    width: NowPlayingBackdropPalette.columns,
                    height: NowPlayingBackdropPalette.rows,
                    points: [
                        SIMD2<Float>(0, 0), SIMD2<Float>(0.5, 0), SIMD2<Float>(1, 0),
                        SIMD2<Float>(0, 0.5), SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1, 0.5),
                        SIMD2<Float>(0, 1), SIMD2<Float>(0.5, 1), SIMD2<Float>(1, 1),
                    ],
                    colors: palette.swatches.map(\.color)
                )
            }
        }
        .frame(width: renderSize.width, height: renderSize.height)
        .clipped()
    }
}

private struct NowPlayingMetalFluidBackdrop: View {
    let palette: NowPlayingBackdropPalette
    let effectMode: PlayerBackdropEffectMode
    let size: CGSize
    let animates: Bool

    @State private var clock = PausableAnimationClock()

    var body: some View {
        let safeSize = CGSize(width: max(1, size.width), height: max(1, size.height))
        let renderSize = downsampledRenderSize(for: safeSize, maxEdge: 360)
        let scaleX = safeSize.width / renderSize.width
        let scaleY = safeSize.height / renderSize.height
        let colors = Self.extractFiveColors(from: palette)

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animates)) { tick in
            let elapsed = clock.elapsed(at: tick.date)
            let shader = ShaderLibrary.bundle(.module).meloFluidBackdrop(
                .float2(Float(renderSize.width), Float(renderSize.height)),
                .float(Float(elapsed * 0.75)),
                .float(effectMode.shaderMode),
                .color(colors.base),
                .color(colors.c0),
                .color(colors.c1),
                .color(colors.c2),
                .color(colors.c3)
            )
            Rectangle()
                .fill(.black)
                .colorEffect(shader)
                .frame(width: renderSize.width, height: renderSize.height)
                .scaleEffect(x: scaleX, y: scaleY, anchor: .center)
        }
        .frame(width: safeSize.width, height: safeSize.height)
        .clipped()
        .onAppear { clock.setActive(animates) }
        .onChange(of: animates) { _, active in clock.setActive(active) }
        .onDisappear { clock.setActive(false) }
    }

    private static func extractFiveColors(
        from palette: NowPlayingBackdropPalette
    ) -> (base: Color, c0: Color, c1: Color, c2: Color, c3: Color) {
        let swatches = palette.swatches
        func boosted(_ idx: Int, lift: Float, satBoost: Float) -> Color {
            let s = swatches.indices.contains(idx) ? swatches[idx] : NowPlayingBackdropPalette.Swatch(red: 0.2, green: 0.24, blue: 0.34)
            let r = s.red, g = s.green, b = s.blue
            let luma = r * 0.299 + g * 0.587 + b * 0.114
            let rr = min(max((luma + (r - luma) * satBoost) * lift, 0), 1)
            let gg = min(max((luma + (g - luma) * satBoost) * lift, 0), 1)
            let bb = min(max((luma + (b - luma) * satBoost) * lift, 0), 1)
            return Color(.sRGB, red: Double(rr), green: Double(gg), blue: Double(bb), opacity: 1)
        }
        return (
            base: boosted(7, lift: 0.62, satBoost: 1.15),
            c0: boosted(0, lift: 1.18, satBoost: 1.40),
            c1: boosted(4, lift: 1.06, satBoost: 1.35),
            c2: boosted(2, lift: 1.24, satBoost: 1.45),
            c3: boosted(6, lift: 1.10, satBoost: 1.30)
        )
    }
}
