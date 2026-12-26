// Ported from youshen2/MeloX (GPL-3.0), commit 1fe5fbab3f554e8529c4847fc54281a472b7b61a.
import SwiftUI

/// Renders timed lyric runs in the coordinates supplied by SwiftUI.
/// One shared horizontal progression gradient sweeps across each visual line
/// while individual syllables lift smoothly and long-held tones swell with a
/// dual-layer plusLighter bloom.
///
/// Includes a three-way fast path so glyphs completely behind or ahead of the
/// active reveal feather skip offscreen layer/mask allocation completely.
nonisolated struct LyricGlowTextRenderer: TextRenderer {
    struct Style: Equatable, Sendable {
        let glowRadius: CGFloat
        let glowOpacity: Double
        let glowsLongSyllablesOnly: Bool
        let longSyllableDetectionMode: LyricsLongSyllableDetectionMode
        let longSyllableDurationThreshold: TimeInterval
        let unplayedOpacity: Double
        let playedRise: CGFloat
        let maximumLongSyllableScale: CGFloat
        let longSyllableExpansionPadding: CGFloat
        let lineProgressionGradientFeather: CGFloat
        let lineFinishProgressAnimationDuration: TimeInterval?
        let liftMode: LyricsLiftMode

        fileprivate var drawsGlow: Bool {
            glowRadius > 0 && glowOpacity > 0
        }
    }

    static let glowTailDuration: TimeInterval = 0.55

    var playbackTime: TimeInterval
    let style: Style
    let appliesTimingEffects: Bool
    var timingEffectsStrength: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(playbackTime, timingEffectsStrength) }
        set {
            playbackTime = newValue.first
            timingEffectsStrength = newValue.second
        }
    }

    var displayPadding: EdgeInsets {
        let padding = style.glowRadius * Metrics.displayPaddingMultiplier
        let expansionPadding = max(style.longSyllableExpansionPadding, 0)
        return EdgeInsets(
            top: padding + max(style.playedRise, 0) + expansionPadding,
            leading: padding + expansionPadding,
            bottom: padding + expansionPadding,
            trailing: padding + expansionPadding
        )
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let effectsStrength = appliesTimingEffects ? unitProgress(timingEffectsStrength) : 0
        for line in layout {
            if effectsStrength > 0 {
                drawAppleMusicLine(line, effectsStrength: effectsStrength, in: &context)
            } else {
                for run in line {
                    context.draw(run)
                }
            }
        }
    }

    private func drawAppleMusicLine(
        _ line: Text.Layout.Line,
        effectsStrength: Double,
        in context: inout GraphicsContext
    ) {
        let revealMask = appleMusicLineRevealMask(for: line)
        for run in line {
            guard let timing = run[LyricTimingTextAttribute.self] else {
                context.draw(run)
                continue
            }

            let state = visualState(for: timing)
            let bounds = run.typographicBounds.rect
            var runContext = context
            applyLift(to: &runContext, progress: state.liftProgress, effectsStrength: effectsStrength)
            let expansionScale = 1 + (state.expansionScale - 1) * CGFloat(effectsStrength)
            let rawExpansionOffset = state.emphasis.expansionOffset(
                layoutDirection: run.layoutDirection,
                glyphBounds: bounds
            )
            let expansionOffset = CGSize(
                width: rawExpansionOffset.width * CGFloat(effectsStrength),
                height: rawExpansionOffset.height * CGFloat(effectsStrength)
            )
            if expansionScale != 1 || expansionOffset != .zero {
                applyExpansion(
                    to: &runContext,
                    scale: expansionScale,
                    anchor: CGPoint(x: bounds.midX, y: bounds.midY),
                    offset: expansionOffset
                )
            }

            let glowStrength = state.glowStrength * effectsStrength
            guard let revealMask else {
                drawUnplayed(run, effectsStrength: effectsStrength, in: &runContext)
                continue
            }

            // Three-way fast path: avoid offscreen layer + mask allocation for glyphs
            // that are completely outside the active reveal feather and not blooming.
            if glowStrength <= 0.001 {
                if revealMask.layoutDirection == .rightToLeft {
                    if bounds.maxX <= revealMask.frontX - revealMask.featherWidth {
                        runContext.draw(run)
                        continue
                    }
                    if bounds.minX >= revealMask.frontX {
                        drawUnplayed(run, effectsStrength: effectsStrength, in: &runContext)
                        continue
                    }
                } else {
                    if bounds.maxX <= revealMask.frontX {
                        runContext.draw(run)
                        continue
                    }
                    if bounds.minX >= revealMask.frontX + revealMask.featherWidth {
                        drawUnplayed(run, effectsStrength: effectsStrength, in: &runContext)
                        continue
                    }
                }
            }

            drawUnplayed(run, effectsStrength: effectsStrength, in: &runContext)
            drawPlayed(run, revealMask: revealMask, glowStrength: glowStrength, in: &runContext)
        }
    }

    private func appleMusicLineRevealMask(for line: Text.Layout.Line) -> RevealMask? {
        let timedRuns = line.compactMap { run -> (Text.Layout.Run, LyricTimingTextAttribute)? in
            guard let timing = run[LyricTimingTextAttribute.self], !timing.isWhitespace else { return nil }
            return (run, timing)
        }
        guard let first = timedRuns.first, playbackTime >= first.1.startTime else { return nil }

        let direction = first.0.layoutDirection
        var frontX = direction == .rightToLeft
            ? first.0.typographicBounds.rect.maxX
            : first.0.typographicBounds.rect.minX

        for (run, timing) in timedRuns {
            let bounds = run.typographicBounds.rect
            guard bounds.width.isFinite, bounds.width > 0 else { continue }
            if playbackTime < timing.startTime {
                break
            }
            if playbackTime >= timing.endTime {
                frontX = direction == .rightToLeft ? bounds.minX : bounds.maxX
                continue
            }

            let duration = timing.endTime - timing.startTime
            let progress = duration > 0 ? unitProgress((playbackTime - timing.startTime) / duration) : 1
            frontX = direction == .rightToLeft
                ? bounds.maxX - bounds.width * CGFloat(progress)
                : bounds.minX + bounds.width * CGFloat(progress)
            break
        }

        let featherWidth = max(style.lineProgressionGradientFeather, Metrics.minimumRevealFeatherWidth)
        return RevealMask(
            frontX: frontX,
            featherWidth: featherWidth,
            gradient: highlightGradient(layoutDirection: direction),
            layoutDirection: direction
        )
    }

    private func highlightGradient(layoutDirection: LayoutDirection) -> Gradient {
        let stopCount = Metrics.highlightGradientStopCount
        let stops = (0...stopCount).map { index in
            let location = Double(index) / Double(stopCount)
            let distanceFromFront = layoutDirection == .rightToLeft ? 1 - location : location
            let opacity = 1 - distanceFromFront
            return Gradient.Stop(color: .white.opacity(opacity), location: CGFloat(location))
        }
        return Gradient(stops: stops)
    }

    private func visualState(for timing: LyricTimingTextAttribute) -> RunVisualState {
        let rawProgress = playedProgress(for: timing)
        let emphasis = LyricLongToneEmphasis.state(
            playbackTime: playbackTime,
            timing: timing,
            detectionMode: style.longSyllableDetectionMode,
            durationThreshold: style.longSyllableDurationThreshold
        )
        let glowStrength: Double
        if style.drawsGlow, emphasis.isLongTone {
            glowStrength = emphasis.envelope * emphasis.glowAmount
        } else if style.drawsGlow, !style.glowsLongSyllablesOnly, rawProgress > 0 {
            glowStrength = ordinaryGlowStrength(for: timing, rawProgress: rawProgress)
        } else {
            glowStrength = 0
        }

        return RunVisualState(
            liftProgress: liftProgress(for: timing),
            expansionScale: 1 + (max(style.maximumLongSyllableScale, 1) - 1) * CGFloat(emphasis.envelope * emphasis.expansionAmount),
            emphasis: emphasis,
            glowStrength: glowStrength
        )
    }

    private func liftProgress(for timing: LyricTimingTextAttribute) -> Double {
        let liftStartTime = style.liftMode == .word ? timing.wordStartTime : timing.startTime
        let liftEndTime = style.liftMode == .word ? timing.wordEndTime : timing.endTime
        guard playbackTime > liftStartTime else { return 0 }

        let transitionEndTime = liftEndTime + Metrics.liftContinuationDuration
        let transitionDuration = transitionEndTime - liftStartTime
        guard transitionDuration > 0 else { return 1 }
        return smootherStep((playbackTime - liftStartTime) / transitionDuration)
    }

    private func drawUnplayed(
        _ run: Text.Layout.Run,
        effectsStrength: Double,
        in context: inout GraphicsContext
    ) {
        var unplayedContext = context
        let unplayedOpacity = min(max(style.unplayedOpacity, 0), 1)
        unplayedContext.opacity = 1 - (1 - unplayedOpacity) * effectsStrength
        unplayedContext.draw(run)
    }

    private func drawPlayed(
        _ run: Text.Layout.Run,
        revealMask: RevealMask,
        glowStrength: Double,
        in context: inout GraphicsContext
    ) {
        context.drawLayer { layer in
            if glowStrength > 0 {
                drawGlow(for: run, revealMask: revealMask, strength: glowStrength, in: &layer)
            }
            var textContext = layer
            drawRevealed(run, revealMask: revealMask, in: &textContext)
        }
    }

    private func applyLift(
        to context: inout GraphicsContext,
        progress: Double,
        effectsStrength: Double
    ) {
        let verticalOffset = -max(style.playedRise, 0) * CGFloat(unitProgress(progress)) * CGFloat(effectsStrength)
        guard verticalOffset != 0 else { return }
        context.addFilter(
            .projectionTransform(ProjectionTransform(CGAffineTransform(translationX: 0, y: verticalOffset)))
        )
    }

    private func applyExpansion(
        to context: inout GraphicsContext,
        scale: CGFloat,
        anchor: CGPoint,
        offset: CGSize
    ) {
        let scale = max(scale, 1)
        guard scale != 1 || offset != .zero else { return }
        context.addFilter(
            .projectionTransform(
                ProjectionTransform(
                    CGAffineTransform(
                        a: scale,
                        b: 0,
                        c: 0,
                        d: scale,
                        tx: anchor.x * (1 - scale) + offset.width,
                        ty: anchor.y * (1 - scale) + offset.height
                    )
                )
            )
        )
    }

    private func drawGlow(
        for run: Text.Layout.Run,
        revealMask: RevealMask,
        strength: Double,
        in context: inout GraphicsContext
    ) {
        let baseOpacity = style.glowOpacity * strength
        drawGlowLayer(
            for: run,
            revealMask: revealMask,
            radius: style.glowRadius * Metrics.outerGlowRadiusMultiplier,
            opacity: min(baseOpacity * Metrics.outerGlowOpacityMultiplier, 1),
            in: &context
        )
        drawGlowLayer(
            for: run,
            revealMask: revealMask,
            radius: style.glowRadius * Metrics.innerGlowRadiusMultiplier,
            opacity: min(baseOpacity, 1),
            in: &context
        )
    }

    private func drawGlowLayer(
        for run: Text.Layout.Run,
        revealMask: RevealMask,
        radius: CGFloat,
        opacity: Double,
        in context: inout GraphicsContext
    ) {
        guard radius > 0, opacity > 0 else { return }
        var glowContext = context
        glowContext.opacity = opacity
        glowContext.blendMode = .plusLighter
        glowContext.addFilter(.blur(radius: radius))
        glowContext.drawLayer { layer in
            drawRevealed(run, revealMask: revealMask, in: &layer)
        }
    }

    private func drawRevealed(
        _ run: Text.Layout.Run,
        revealMask: RevealMask,
        in context: inout GraphicsContext
    ) {
        let bounds = run.typographicBounds.rect
        guard bounds.width > 0, bounds.height > 0 else { return }

        let startPoint: CGPoint
        let endPoint: CGPoint
        if revealMask.layoutDirection == .rightToLeft {
            startPoint = CGPoint(x: revealMask.frontX - revealMask.featherWidth, y: bounds.midY)
            endPoint = CGPoint(x: revealMask.frontX, y: bounds.midY)
        } else {
            startPoint = CGPoint(x: revealMask.frontX, y: bounds.midY)
            endPoint = CGPoint(x: revealMask.frontX + revealMask.featherWidth, y: bounds.midY)
        }

        context.clipToLayer { maskContext in
            maskContext.fill(
                Path(bounds),
                with: .linearGradient(revealMask.gradient, startPoint: startPoint, endPoint: endPoint)
            )
        }
        context.draw(run)
    }

    private func playedProgress(for timing: LyricTimingTextAttribute) -> Double {
        guard playbackTime >= timing.startTime else { return 0 }
        guard playbackTime < timing.endTime else { return 1 }
        let duration = timing.endTime - timing.startTime
        guard duration > 0 else { return 1 }
        return unitProgress((playbackTime - timing.startTime) / duration)
    }

    private func ordinaryGlowStrength(for timing: LyricTimingTextAttribute, rawProgress: Double) -> Double {
        if playbackTime <= timing.endTime {
            let attack = smootherStep(rawProgress / Metrics.glowAttackProgress)
            let breath = Metrics.minimumGlowStrength + (1 - Metrics.minimumGlowStrength) * sin(.pi * rawProgress)
            return attack * breath * Metrics.ordinaryGlowStrengthMultiplier
        }
        let tailProgress = (playbackTime - timing.endTime) / Self.glowTailDuration
        guard tailProgress < 1 else { return 0 }
        return (1 - smootherStep(tailProgress)) * Metrics.minimumGlowStrength * Metrics.ordinaryGlowStrengthMultiplier
    }

    private func smootherStep(_ value: Double) -> Double {
        let progress = unitProgress(value)
        return progress * progress * progress * (progress * (progress * 6 - 15) + 10)
    }

    private func unitProgress(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

private extension LyricGlowTextRenderer {
    struct RevealMask {
        let frontX: CGFloat
        let featherWidth: CGFloat
        let gradient: Gradient
        let layoutDirection: LayoutDirection
    }

    struct RunVisualState {
        let liftProgress: Double
        let expansionScale: CGFloat
        let emphasis: LyricLongToneEmphasis.State
        let glowStrength: Double
    }

    enum Metrics {
        static let displayPaddingMultiplier: CGFloat = 6
        static let glowAttackProgress = 0.24
        static let minimumGlowStrength = 0.82
        static let ordinaryGlowStrengthMultiplier = 0.55
        static let liftContinuationDuration: TimeInterval = 0.32
        static let outerGlowRadiusMultiplier: CGFloat = 1
        static let outerGlowOpacityMultiplier = 0.55
        static let innerGlowRadiusMultiplier: CGFloat = 0.35
        static let highlightGradientStopCount = 8
        static let minimumRevealFeatherWidth: CGFloat = 2
    }
}
