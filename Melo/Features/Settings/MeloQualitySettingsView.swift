import SwiftUI

struct MeloQualitySettingsView: View {
    let library: MeloLibraryStore

    @AppStorage(MeloDefaultsKey.wifiQuality) private var wifiQuality = MeloAudioQualityPreference.lossless.rawValue
    @AppStorage(MeloDefaultsKey.cellularQuality) private var cellularQuality = MeloAudioQualityPreference.high.rawValue
    @AppStorage(MeloDefaultsKey.lxFallbackEnabled) private var lxFallbackEnabled = true

    var body: some View {
        Form {
            Section("在线流媒体音质") {
                Picker("Wi-Fi 下", selection: $wifiQuality) {
                    ForEach(MeloAudioQualityPreference.allCases) { q in
                        Text(q.title).tag(q.rawValue)
                    }
                }
                Picker("蜂窝网络下", selection: $cellularQuality) {
                    ForEach(MeloAudioQualityPreference.allCases) { q in
                        Text(q.title).tag(q.rawValue)
                    }
                }
                Toggle("网易云无版权时自动回落 LX 音源", isOn: $lxFallbackEnabled)
            }

            Section("过渡与响度") {
                Toggle("交叉淡入淡出 (Crossfade)", isOn: Bindable(library.playback).isCrossfadeEnabled)
                if library.playback.isCrossfadeEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("过渡时长")
                            Spacer()
                            Text(String(format: "%.1f 秒", library.playback.crossfadeSeconds))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: Bindable(library.playback).crossfadeSeconds, in: 1.5...10.0, step: 0.5)
                    }
                }
                Toggle("自动响度均衡", isOn: Bindable(library.playback).loudnessNormalization)
            }

            if let track = library.playback.currentMeloTrack {
                let currentOffset = library.lyricsService.offset(for: track.id)
                Section {
                    HStack {
                        Text("当前歌曲")
                        Spacer()
                        Text(track.title)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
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
                                library.lyricsService.adjustOffset(for: track.id, delta: delta)
                            }
                            .buttonStyle(.bordered)
                        }
                        Spacer()
                        Button("重置") {
                            library.lyricsService.resetOffset(for: track.id)
                        }
                        .buttonStyle(.bordered)
                    }
                } header: {
                    Text("歌词微调")
                } footer: {
                    Text("正值让歌词提前显示，负值让歌词延后显示，按歌曲独立记忆。")
                }
            }
        }
        .navigationTitle("音质与音效")
    }
}
