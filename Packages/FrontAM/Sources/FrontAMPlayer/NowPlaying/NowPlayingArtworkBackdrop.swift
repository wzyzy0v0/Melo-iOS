import FrontAMCore
import SwiftUI
import UIKit

struct NowPlayingArtworkBackdrop: View {
    let artworkURL: URL?
    var trackID: String? = nil
    let nextArtworkURL: URL?
    var isPlaying: Bool = true
    var ignoresSafeArea = true
    var onFrameChange: ((CGRect) -> Void)? = nil
    var onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil

    @Environment(NowPlayingGeometry.self) private var geometry: NowPlayingGeometry?
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(PlayerServices.self) private var services: PlayerServices?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.playerVisualsActive) private var visualsActive
    @State private var palette: NowPlayingBackdropPalette?
    @State private var haloImage: UIImage?
    @State private var renderedTrackID: String?
    @State private var hasDisplayedPalette = false

    init(
        artworkURL: URL?,
        trackID: String? = nil,
        nextArtworkURL: URL? = nil,
        isPlaying: Bool = true,
        ignoresSafeArea: Bool = true,
        onFrameChange: ((CGRect) -> Void)? = nil,
        onPaletteChange: ((NowPlayingBackdropPalette?) -> Void)? = nil
    ) {
        self.artworkURL = artworkURL
        self.trackID = trackID
        self.nextArtworkURL = nextArtworkURL
        self.isPlaying = isPlaying
        _renderedTrackID = State(initialValue: trackID)
        self.ignoresSafeArea = ignoresSafeArea
        self.onFrameChange = onFrameChange
        self.onPaletteChange = onPaletteChange
        _palette = State(initialValue: artworkURL.flatMap {
            NowPlayingBackdropCache.shared.cached(for: $0)
        })
    }

    private struct BackdropRequestID: Equatable {
        let url: URL?
        let trackID: String?
    }

    private var canPrepare: Bool {
        visualsActive && scenePhase != .background
    }

    private var animatesGradient: Bool {
        canPrepare && isPlaying && !accessibilityReduceMotion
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
        GeometryReader { proxy in
            ZStack {
                Color.black

                if let displayedPalette {
                    mesh(for: displayedPalette)
                        .transition(.opacity)
                }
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
                    haloImage = nil
                }
                return
            }
            async let nextPalette = loadPalette(for: artworkURL)
            async let nextHalo = loadHaloImage(for: artworkURL)
            let (resolvedPalette, resolvedHalo) = await (nextPalette, nextHalo)
            guard !Task.isCancelled else { return }
            if resolvedPalette == nil, currentRequest.trackID != nil, renderedTrackID == currentRequest.trackID { return }
            renderedTrackID = currentRequest.trackID
            palette = resolvedPalette
            if let resolvedHalo { haloImage = resolvedHalo }
        }
        .task(id: nextRequest) {
            if let nextRequest {
                _ = await loadPalette(for: nextRequest)
            }
        }
    }

    private func mesh(for palette: NowPlayingBackdropPalette) -> some View {
        NowPlayingMeshBackdrop(
            palette: palette,
            haloImage: haloImage,
            animates: animatesGradient,
            reduceMotion: accessibilityReduceMotion
        )
    }

    private func loadPalette(for url: URL) async -> NowPlayingBackdropPalette? {
        let cache = NowPlayingBackdropCache.shared
        let artwork = services?.artwork
        let request = PlayerArtworkRequest(url: url, pixelWidth: 240, pixelHeight: 240)
        return await cache.prepare(for: url) {
            try? await artwork?.load(request)
        }
    }

    private func loadHaloImage(for url: URL) async -> UIImage? {
        let request = PlayerArtworkRequest(url: url, pixelWidth: 160, pixelHeight: 160)
        if let cached = services?.artwork.cached(request) { return cached }
        return try? await services?.artwork.load(request)
    }
}

private struct NowPlayingMeshBackdrop: View {
    let palette: NowPlayingBackdropPalette
    let haloImage: UIImage?
    let animates: Bool
    let reduceMotion: Bool

    @State private var clock = PausableAnimationClock()

    private var runs: Bool { animates && !reduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !runs)) { tick in
            let elapsed = reduceMotion ? 0.0 : clock.elapsed(at: tick.date)
            let waveA = Float(sin(elapsed * (2.0 * .pi / 15.0)))
            let waveB = Float(cos(elapsed * (2.0 * .pi / 22.0)))
            ZStack {
                MeshGradient(
                    width: NowPlayingBackdropPalette.columns,
                    height: NowPlayingBackdropPalette.rows,
                    points: points(waveA: waveA, waveB: waveB),
                    colors: palette.swatches.map(\.color)
                )

                if let haloImage {
                    GeometryReader { proxy in
                        let side = max(proxy.size.width, proxy.size.height) * 1.45
                        Image(uiImage: haloImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: side, height: side)
                            .saturation(1.35)
                            .blur(radius: 68)
                            .rotationEffect(.degrees(elapsed * 4.5))
                            .offset(
                                x: CGFloat(waveA) * proxy.size.width * 0.14,
                                y: CGFloat(waveB) * proxy.size.height * 0.09
                            )
                            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                            .opacity(0.34)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .compositingGroup()
        }
        .onAppear { clock.setActive(runs) }
        .onChange(of: runs) { _, active in clock.setActive(active) }
        .onDisappear { clock.setActive(false) }
    }

    private func points(waveA: Float, waveB: Float) -> [SIMD2<Float>] {
        let seed = palette.seed
        func direction(_ bit: UInt64) -> Float { (seed >> bit) & 1 == 0 ? -1 : 1 }

        let topX = 0.5 + 0.20 * waveA * direction(1)
        let leftY = 0.5 + 0.18 * waveB * direction(3)
        let centerX = 0.5 + 0.22 * waveB * direction(5)
        let centerY = 0.5 + 0.20 * waveA * direction(7)
        let rightY = 0.5 + 0.18 * waveA * direction(9)
        let bottomX = 0.5 + 0.20 * waveB * direction(11)

        return [
            SIMD2<Float>(0, 0), SIMD2<Float>(topX, 0), SIMD2<Float>(1, 0),
            SIMD2<Float>(0, leftY), SIMD2<Float>(centerX, centerY), SIMD2<Float>(1, rightY),
            SIMD2<Float>(0, 1), SIMD2<Float>(bottomX, 1), SIMD2<Float>(1, 1),
        ]
    }
}
