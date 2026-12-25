import SwiftUI

struct MusicQualitySettingsPage: View {
    @Bindable var music: NeteaseMusicStore
    var downloads: NeteaseDownloadStore? = nil
    @Environment(\.songRowPlayback) private var playback
    @State private var showsComments = false

    var body: some View {
        Form {
            Section("流播放音质") {
                qualityPicker("Wi-Fi 播放", selection: $music.wifiQuality)
                    .accessibilityIdentifier("quality.wifi")
                qualityPicker("蜂窝网络播放", selection: $music.cellularQuality)
                    .accessibilityIdentifier("quality.cellular")
            }
            if let model = playback as? NowPlayingModel {
                @Bindable var model = model
                Section {
                    Toggle("AutoMix 智能衔接", isOn: $model.isAutoMixEnabled)
                        .accessibilityIdentifier("playback.autoMix")
                    if model.isAutoMixEnabled {
                        Picker("对拍门槛", selection: $model.autoMixThreshold) {
                            Text("标准（0.42）").tag(AutoMixThreshold.standard)
                            Text("宽松（0.20）").tag(AutoMixThreshold.relaxed)
                        }
                        .accessibilityIdentifier("playback.autoMixThreshold")
                    }
                } footer: {
                    Text(model.autoMixStatus ?? "适用于本地、已下载和在线歌曲。在线歌曲需要提前补取音频，可能使用蜂窝流量。宽松档会尝试更多组合，节拍不清晰时可能出现错拍。")
                }
            }
            if let downloads { DownloadQualitySection(downloads: downloads) }
            Section {
                LabeledContent("当前音质", value: actualQuality)
                    .accessibilityIdentifier("quality.actual")
            }
            if let model = playback as? NowPlayingModel, model.hasCurrent {
                let trackID = model.current.id
                let currentOffset = MeloLyricOffsetStore.shared.offset(for: trackID)
                Section {
                    HStack {
                        Text("歌词时间轴偏移")
                        Spacer()
                        Text(String(format: "%+.1f 秒", currentOffset))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        ForEach([-0.5, -0.1, 0.1, 0.5], id: \.self) { delta in
                            Button(String(format: "%+.1fs", delta)) {
                                MeloLyricOffsetStore.shared.adjust(for: trackID, delta: delta)
                            }
                            .buttonStyle(.bordered)
                        }
                        Spacer()
                        Button("重置") {
                            MeloLyricOffsetStore.shared.reset(for: trackID)
                        }
                        .buttonStyle(.bordered)
                    }
                } header: {
                    Text("歌词微调")
                } footer: {
                    Text("正值让歌词提前显示，负值让歌词延后显示，按歌曲独立记忆。")
                }
                if OnlineSongIdentity.parse(trackID) != nil {
                    Section {
                        Button {
                            showsComments = true
                        } label: {
                            Label("查看当前歌曲评论", systemImage: "bubble.left.and.bubble.right")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showsComments) {
            if let model = playback as? NowPlayingModel,
               let parsed = OnlineSongIdentity.parse(model.current.id) {
                MeloSongCommentsView(
                    songID: parsed.song,
                    songTitle: model.current.title,
                    artistName: model.current.artist,
                    music: music
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .navigationTitle("音质与音效")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("quality.page")
    }

    private var actualQuality: String {
        Self.actualQuality(for: playback as? NowPlayingModel)
    }

    static func actualQuality(for model: NowPlayingModel?) -> String {
        guard let model, model.hasCurrent else { return "未在播放在线歌曲" }
        if model.displaysDownloadedQuality() {
            if let value = model.actualQuality {
                let title = NeteaseMusicQuality(rawValue: value)?.title ?? value
                return "已下载（\(title)）"
            }
            if let format = model.loadedAudioFileFormat {
                return "已下载（\(format)）"
            }
            return "已下载"
        }
        guard model.current.isOnline, let value = model.actualQuality else { return "未在播放在线歌曲" }
        return NeteaseMusicQuality(rawValue: value)?.title ?? value
    }

    private func qualityPicker(_ title: String, selection: Binding<NeteaseMusicQuality>) -> some View {
        Picker(selection: selection) {
            ForEach(NeteaseMusicQuality.allCases, id: \.self) { quality in
                Text(quality.title).tag(quality)
            }
        } label: { Text(title) }
        .pickerStyle(.navigationLink)
    }
}

struct MusicQualityFeedback: ViewModifier {
    var isVisible = true
    @Environment(\.libraryToastCenter) private var toasts

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if isVisible, let toasts, let presentation = toasts.current, case .error = presentation.toast {
                LibraryToastView(toast: presentation.toast, dismiss: { toasts.dismiss(presentation) }, openRoute: { _ in })
                    .padding(presentation.toast.insets)
            }
        }
    }
}

private struct DownloadQualitySection: View {
    @Bindable var downloads: NeteaseDownloadStore
    var body: some View {
        Section("下载") {
            Picker(selection: $downloads.quality) {
                ForEach(NeteaseMusicQuality.allCases, id: \.self) { Text($0.title).tag($0) }
            } label: { Text("下载音质") }
            .pickerStyle(.navigationLink)
            .accessibilityIdentifier("quality.download")
            Toggle("允许蜂窝网络下载", isOn: $downloads.allowsCellular)
                .accessibilityIdentifier("quality.download.cellular")
        }
    }
}
