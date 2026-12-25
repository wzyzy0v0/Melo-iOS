import ActivityKit
import SwiftUI
import WidgetKit

@main
struct MeloWidgetBundle: WidgetBundle {
    var body: some Widget {
        MeloNowPlayingWidget()
        MeloPlaybackLiveActivity()
    }
}

// MARK: - 2x2 Now Playing Widget (Full-Bleed Artwork + Atmospheric Placeholder)

struct MeloNowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: MeloWidgetSnapshot
}

struct MeloNowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeloNowPlayingEntry {
        MeloNowPlayingEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeloNowPlayingEntry) -> Void) {
        completion(MeloNowPlayingEntry(date: .now, snapshot: MeloWidgetStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeloNowPlayingEntry>) -> Void) {
        let entry = MeloNowPlayingEntry(date: .now, snapshot: MeloWidgetStore.load())
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now.addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct MeloNowPlayingWidget: Widget {
    static let kind = "MeloNowPlayingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: MeloNowPlayingProvider()) { entry in
            MeloNowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("正在播放")
        .description("展示当前播放曲目的全幅专辑封面，适配浅色、深色与染色主屏。")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

private struct MeloNowPlayingWidgetView: View {
    let entry: MeloNowPlayingEntry
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var isFullColor: Bool { renderingMode == .fullColor }

    var body: some View {
        let fileName = entry.snapshot.coverFileName
        let image = Self.loadImage(fileName: fileName)
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(.accentedDesaturated)
                        .scaledToFill()
                        .id(fileName ?? "cover")
                } else {
                    MeloVinylPlaceholderArtwork(
                        backdrop: entry.snapshot.backdrop,
                        isFullColor: isFullColor
                    )
                }
            }
            .clipped()
            .containerBackground(for: .widget) {
                if isFullColor {
                    MeloWidgetBackdropGradient(backdrop: entry.snapshot.backdrop)
                } else {
                    Color.clear
                }
            }
    }

    private static func loadImage(fileName: String?) -> UIImage? {
        guard let url = MeloWidgetStore.artworkFileURL(named: fileName),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data)
    }
}

private struct MeloWidgetBackdropGradient: View {
    let backdrop: MeloWidgetBackdrop?

    var body: some View {
        let palette = Self.palette(from: backdrop)
        ZStack {
            LinearGradient(
                colors: [palette.mid, palette.deep],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [palette.glow, .clear],
                center: UnitPoint(x: 0.18, y: 0.12),
                startRadius: 4,
                endRadius: 180
            )
            LinearGradient(
                colors: [.white.opacity(0.10), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
    }

    private struct Palette {
        let glow: Color
        let mid: Color
        let deep: Color
    }

    private static func palette(from backdrop: MeloWidgetBackdrop?) -> Palette {
        guard let backdrop else {
            return Palette(
                glow: Color(red: 0.0, green: 0.47, blue: 0.83).opacity(0.65),
                mid: Color(red: 0.12, green: 0.18, blue: 0.28),
                deep: Color(red: 0.07, green: 0.09, blue: 0.14)
            )
        }

        let uiColor = UIColor(
            red: min(max(backdrop.red, 0), 1),
            green: min(max(backdrop.green, 0), 1),
            blue: min(max(backdrop.blue, 0), 1),
            alpha: 1
        )
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 1
        uiColor.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)

        let isNearGray = sat < 0.08
        let effectiveSat: CGFloat = isNearGray ? sat * 0.6 : min(max(sat * 1.1, 0.42), 0.88)
        let glowBri: CGFloat = min(max(bri * 0.82, 0.34), 0.62)
        let midBri: CGFloat = min(max(bri * 0.54, 0.22), 0.42)
        let deepBri: CGFloat = min(max(bri * 0.30, 0.11), 0.24)

        return Palette(
            glow: Color(hue: Double(hue), saturation: Double(min(effectiveSat * 1.05, 0.92)), brightness: Double(glowBri)).opacity(0.88),
            mid: Color(hue: Double(hue), saturation: Double(effectiveSat), brightness: Double(midBri)),
            deep: Color(hue: Double(hue), saturation: Double(effectiveSat * 0.92), brightness: Double(deepBri))
        )
    }
}

private struct MeloVinylPlaceholderArtwork: View {
    let backdrop: MeloWidgetBackdrop?
    let isFullColor: Bool

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let ink: Color = isFullColor ? .white : .primary
            ZStack {
                if isFullColor {
                    MeloWidgetBackdropGradient(backdrop: backdrop)
                } else {
                    Color.primary.opacity(0.08)
                }
                Circle()
                    .strokeBorder(ink.opacity(0.24), lineWidth: max(1, side * 0.014))
                    .background(Circle().fill(ink.opacity(0.06)))
                    .frame(width: side * 0.68, height: side * 0.68)
                Circle()
                    .strokeBorder(ink.opacity(0.14), lineWidth: max(0.75, side * 0.009))
                    .frame(width: side * 0.46, height: side * 0.46)
                Image(systemName: "music.note")
                    .font(.system(size: max(14, side * 0.24), weight: .semibold))
                    .foregroundStyle(ink.opacity(0.86))
                    .widgetAccentable()
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

// MARK: - Lock Screen & Dynamic Island Live Activity

struct MeloPlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MeloPlaybackActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(red: 0, green: 120 / 255, blue: 212 / 255))
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text("\(context.attributes.artist) · \(context.attributes.sourceBadge)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(context.state.qualityBadge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.1), in: Capsule())
            }
            .padding(14)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note")
                        .font(.title3)
                        .foregroundStyle(Color(red: 0, green: 120 / 255, blue: 212 / 255))
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(context.attributes.artist)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.qualityBadge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    let ratio = context.state.duration > 0 ? min(max(context.state.progress / context.state.duration, 0), 1) : 0
                    ProgressView(value: ratio)
                        .tint(Color(red: 0, green: 120 / 255, blue: 212 / 255))
                }
            } compactLeading: {
                Image(systemName: context.state.isPlaying ? "waveform" : "music.note")
                    .foregroundStyle(Color(red: 0, green: 120 / 255, blue: 212 / 255))
            } compactTrailing: {
                Text(context.state.qualityBadge)
                    .font(.caption2.weight(.semibold))
            } minimal: {
                Image(systemName: "music.note")
                    .foregroundStyle(Color(red: 0, green: 120 / 255, blue: 212 / 255))
            }
        }
    }
}
