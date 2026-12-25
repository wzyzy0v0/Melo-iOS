import SwiftUI
import UniformTypeIdentifiers

struct MeloSettingsView: View {
    let library: MeloLibraryStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MeloDefaultsKey.immersiveModeEnabled) private var immersiveModeEnabled = false
    @AppStorage(MeloTabOrder.storageKey) private var storedTabOrder = MeloTabOrder.defaultRaw
    @AppStorage(MeloTabOrder.hiddenKey) private var storedTabHidden: String?

    @State private var showsAudioImporter = false
    @State private var showsBackupImporter = false
    @State private var showsBackupExporter = false
    @State private var backupDocument: MeloBackupDocument?
    @State private var statusAlert: String?

    var body: some View {
        NavigationStack {
            List {
                // Apple Music / NeoMusic style top account card
                Section {
                    NavigationLink {
                        if library.netease.isSignedIn {
                            NeteaseAccountDetailView(library: library)
                        } else {
                            NeteaseWebLoginView(netease: library.netease) {
                                Task { await library.refreshOnline() }
                            }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            MeloAccountAvatar(profile: library.netease.profile, size: 56)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(library.netease.profile?.nickname ?? "登录网易云音乐")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(library.netease.isSignedIn ? "已连接 · 同步歌单与每日推荐" : "未登录 · 本地无损曲库仍可完整使用")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }

                // Multi-source section
                Section("音源与曲库") {
                    Button {
                        Task {
                            await library.scanLocalMusic()
                            statusAlert = "已扫描本地曲库，共 \(library.localTracks.count) 首歌曲。"
                        }
                    } label: {
                        rowLabel(
                            title: "扫描本地曲库",
                            systemImage: "arrow.triangle.2.circlepath",
                            detail: library.isScanningLocal ? "扫描中…" : "\(library.localTracks.count) 首"
                        )
                    }
                    .disabled(library.isScanningLocal)

                    Button {
                        showsAudioImporter = true
                    } label: {
                        rowLabel(title: "从「文件」导入无损音频", systemImage: "folder.badge.plus")
                    }

                    NavigationLink {
                        MeloLXSourcesView(engine: library.lxEngine)
                    } label: {
                        let enabledCount = library.lxEngine.sources.filter(\.isEnabled).count
                        rowLabel(
                            title: "LX 自定义音源脚本",
                            systemImage: "terminal",
                            detail: enabledCount > 0 ? "已启用 \(enabledCount) 个" : "未添加"
                        )
                    }
                }

                // Playback & Audio
                Section("播放与音频") {
                    NavigationLink {
                        MeloQualitySettingsView(library: library)
                    } label: {
                        rowLabel(
                            title: "音质与音效",
                            systemImage: "waveform",
                            detail: library.currentQualityPreference.shortBadge
                        )
                    }

                    NavigationLink {
                        MeloCacheSettingsView(library: library)
                    } label: {
                        rowLabel(
                            title: "存储与缓存",
                            systemImage: "internaldrive",
                            detail: ByteCountFormatter.string(fromByteCount: library.localStorageBytes, countStyle: .file)
                        )
                    }
                }

                // Appearance & Navigation
                Section {
                    NavigationLink {
                        MeloTabOrderView(playlistIDs: library.playlists.allDisplayPlaylists().map(\.id))
                    } label: {
                        let count = MeloTabOrder.visible(order: storedTabOrder, hidden: storedTabHidden).count + 1
                        rowLabel(title: "标签页", systemImage: "square.grid.2x2", detail: "\(count) 个标签")
                    }

                    Toggle(isOn: $immersiveModeEnabled) {
                        rowLabel(title: "沉浸模式", systemImage: "sparkles")
                    }
                } header: {
                    Text("外观与导航")
                } footer: {
                    Text("开启沉浸模式后，专辑、歌单与全屏播放器将展示铺满顶部的沉浸封面。")
                }

                // Desktop Melo Backup Interop
                Section {
                    Button {
                        do {
                            let data = try library.exportBackupData()
                            backupDocument = MeloBackupDocument(data: data)
                            showsBackupExporter = true
                        } catch {
                            statusAlert = "导出失败：\(error.localizedDescription)"
                        }
                    } label: {
                        rowLabel(title: "导出 Melo JSON 备份", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showsBackupImporter = true
                    } label: {
                        rowLabel(title: "导入桌面端 JSON 备份", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("跨端互通（兼容桌面端 Melo）")
                } footer: {
                    if let notice = library.lastBackupNotice {
                        Text(notice)
                    } else {
                        Text("支持与 Windows 桌面端 Melo-Music 互导歌单、喜爱列表、歌词偏移与过渡设置。")
                    }
                }

                Section("关于") {
                    rowLabel(title: "版本", systemImage: "info.circle", detail: "v0.1.0")
                    rowLabel(title: "UI 架构", systemImage: "square.on.square", detail: "FrontAM · Swift 6")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭", systemImage: "xmark", role: .close) { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showsAudioImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    do {
                        let count = try LocalMusicScanner.importAudioFiles(urls)
                        statusAlert = "已导入 \(count) 个音频文件，正在重新扫描…"
                        Task { await library.scanLocalMusic() }
                    } catch {
                        statusAlert = "导入失败：\(error.localizedDescription)"
                    }
                }
            }
            .fileImporter(
                isPresented: $showsBackupImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    do {
                        let summary = try library.importBackupData(from: url)
                        statusAlert = "导入完成：\(summary.playlists) 个歌单、\(summary.likes) 首喜爱、\(summary.lyricOffsets) 条歌词偏移。"
                    } catch {
                        statusAlert = "备份解析失败：\(error.localizedDescription)"
                    }
                }
            }
            .fileExporter(
                isPresented: $showsBackupExporter,
                document: backupDocument,
                contentType: .json,
                defaultFilename: "melo-backup.json"
            ) { result in
                if case .success = result {
                    statusAlert = "已成功导出 melo-backup.json。"
                }
            }
            .alert("提示", isPresented: Binding(get: { statusAlert != nil }, set: { if !$0 { statusAlert = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(statusAlert ?? "")
            }
        }
    }

    private func rowLabel(title: String, systemImage: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17))
                .foregroundStyle(.primary)
                .frame(width: 24, alignment: .center)
            Text(title)
                .foregroundStyle(.primary)
            if let detail {
                Spacer(minLength: 8)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct NeteaseAccountDetailView: View {
    let library: MeloLibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let profile = library.netease.profile {
                Section {
                    HStack(spacing: 14) {
                        MeloAccountAvatar(profile: profile, size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.nickname).font(.headline)
                            Text("UID: \(profile.userId)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                Button("刷新歌单与每日推荐") {
                    Task { await library.refreshOnline() }
                }
                Button("退出网易云账号", role: .destructive) {
                    library.netease.signOut()
                    library.rebuildHomeAndCatalog()
                    dismiss()
                }
            }
        }
        .navigationTitle("网易云账号")
    }
}

private struct MeloBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
