import SwiftUI
import UniformTypeIdentifiers

struct MeloLXSourcesPage: View {
    @Bindable var engine = MeloLXScriptEngine.shared

    @State private var showsFileImporter = false
    @State private var showsPasteSheet = false
    @State private var showsURLAlert = false
    @State private var urlText = ""
    @State private var pasteText = ""
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Toggle("无版权 / 试听截断时自动补位", isOn: $engine.isFallbackEnabled)
                Toggle("优先使用 LX 补充音源解析", isOn: $engine.preferLXSource)
            } header: {
                Text("调度策略")
            } footer: {
                Text("开启自动补位后，网易云官方无版权或仅返回 30 秒试听片段时，会自动调用下方已启用的 LX 脚本获取可播放音频，并在播放器音质徽章标注 LX 来源。")
            }

            Section {
                Button {
                    showsFileImporter = true
                } label: {
                    Label("导入本地 .js 脚本", systemImage: "doc.badge.plus")
                }
                Button {
                    urlText = ""
                    showsURLAlert = true
                } label: {
                    Label("从在线 URL 导入", systemImage: "link.badge.plus")
                }
                Button {
                    pasteText = ""
                    showsPasteSheet = true
                } label: {
                    Label("粘贴脚本内容", systemImage: "doc.on.clipboard")
                }
            } header: {
                Text("添加音源")
            }

            Section("已安装音源（\(engine.sources.count)）") {
                if !engine.sources.isEmpty {
                    Button {
                        Task { await engine.checkAllSourcesHealth() }
                    } label: {
                        HStack {
                            Label(
                                engine.isCheckingAllHealth ? "正在检测可用性…" : "检测全部音源可用性",
                                systemImage: "stethoscope"
                            )
                            Spacer()
                            if engine.isCheckingAllHealth {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(engine.isCheckingAllHealth)
                }
                if engine.sources.isEmpty {
                    ContentUnavailableView(
                        "暂无 LX 脚本音源",
                        systemImage: "terminal",
                        description: Text("导入兼容 lx-music-desktop v2 协议的 .js 脚本后即可自动补位。")
                    )
                } else {
                    ForEach(engine.sources) { source in
                        let health = engine.health(for: source.id)
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(healthColor(health))
                                        .frame(width: 8, height: 8)
                                        .accessibilityHidden(true)
                                    Text(source.name)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                }
                                Text("\(source.author) · v\(source.version) · \(health.shortLabel)")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                if !source.supportedSources.isEmpty {
                                    let ordered = MeloLXPlatformCatalog.orderedCodes(Array(source.supportedSources.keys))
                                    let labels = ordered.map { MeloLXPlatformCatalog.displayName(for: $0) }
                                    Text("支持平台：\(labels.joined(separator: "、"))")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer(minLength: 4)
                            Button {
                                Task { _ = await engine.checkHealth(id: source.id) }
                            } label: {
                                Group {
                                    if case .checking = health {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("重新检测 \(source.name)")
                            Toggle("", isOn: Binding(
                                get: { source.isEnabled },
                                set: { _ in engine.toggleSource(id: source.id) }
                            ))
                            .labelsHidden()
                            .accessibilityLabel("启用 \(source.name)")
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            engine.removeSource(id: engine.sources[index].id)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("补充音源")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showsFileImporter,
            allowedContentTypes: [UTType.javaScript, UTType.sourceCode, UTType.plainText, UTType.text, UTType.data, UTType.item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                do {
                    let meta = try engine.importScriptFile(at: url)
                    message = "已导入「\(meta.name)」。"
                } catch {
                    message = error.localizedDescription
                }
            }
        }
        .alert("从 URL 导入脚本", isPresented: $showsURLAlert) {
            TextField("https://example.com/source.js", text: $urlText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("取消", role: .cancel) {}
            Button("下载并导入") {
                Task {
                    do {
                        let meta = try await engine.importScriptFromURL(urlText)
                        message = "已导入「\(meta.name)」。"
                    } catch {
                        message = error.localizedDescription
                    }
                }
            }
        }
        .sheet(isPresented: $showsPasteSheet) {
            NavigationStack {
                TextEditor(text: $pasteText)
                    .font(.system(.caption, design: .monospaced))
                    .padding()
                    .navigationTitle("粘贴 LX 脚本")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showsPasteSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("导入") {
                                do {
                                    let meta = try engine.importScript(rawScript: pasteText)
                                    showsPasteSheet = false
                                    message = "已导入「\(meta.name)」。"
                                } catch {
                                    message = error.localizedDescription
                                }
                            }
                        }
                    }
            }
        }
        .alert("提示", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func healthColor(_ health: MeloLXScriptHealth) -> Color {
        switch health {
        case .available: .green
        case .checking: .orange
        case .unavailable: .red
        case .unknown: .secondary
        }
    }
}

struct MeloBackupPage: View {
    @Environment(PlaylistLibrary.self) private var playlistLibrary: PlaylistLibrary?
    @State private var showsExporter = false
    @State private var showsImporter = false
    @State private var document: MeloBackupJSONDocument?
    @State private var message: String?

    var body: some View {
        List {
            Section {
                Button {
                    do {
                        let playlists = (playlistLibrary?.playlists ?? []).compactMap { pl -> MeloBackupPlaylist? in
                            guard !pl.isSystem, !pl.isDownloadedSnapshot else { return nil }
                            let songs = (playlistLibrary?.songs(in: pl.id) ?? []).map { song in
                                MeloBackupTrack(
                                    id: song.id,
                                    rawId: nil,
                                    source: song.isNeteaseCatalogSong ? "netease" : "local",
                                    title: song.title,
                                    artist: song.artist,
                                    album: song.album,
                                    durationMs: song.duration * 1000,
                                    coverUrl: song.artworkURL?.absoluteString
                                )
                            }
                            return MeloBackupPlaylist(id: pl.id, name: pl.title, tracks: songs, description: pl.description)
                        }
                        let payload = MeloBackupData(
                            localPlaylists: playlists,
                            trackLyricOffsets: MeloLyricOffsetStore.shared.offsets
                        )
                        document = MeloBackupJSONDocument(data: try MeloBackupService.encode(payload))
                        showsExporter = true
                    } catch {
                        message = "导出失败：\(error.localizedDescription)"
                    }
                } label: {
                    Label("导出 Melo JSON 备份", systemImage: "square.and.arrow.up")
                }

                Button {
                    showsImporter = true
                } label: {
                    Label("导入桌面端 JSON 备份", systemImage: "square.and.arrow.down")
                }
            } footer: {
                Text("兼容 Windows 桌面端 Melo-Music 的 schemaVersion: 1 JSON 换机备份文件，可互通歌词时间轴偏移与本地歌单元数据。")
            }

            Section("当前已记录") {
                LabeledContent("歌词时间轴偏移", value: "\(MeloLyricOffsetStore.shared.offsets.count) 首")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("跨端备份")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showsExporter,
            document: document,
            contentType: .json,
            defaultFilename: "melo-backup.json"
        ) { result in
            if case .success = result {
                message = "已导出 melo-backup.json。"
            }
        }
        .fileImporter(
            isPresented: $showsImporter,
            allowedContentTypes: [.json, .plainText, .data, .item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                if url.pathExtension.lowercased() == "js" {
                    do {
                        let meta = try MeloLXScriptEngine.shared.importScriptFile(at: url)
                        message = "检测到这是 LX 音源脚本，已自动导入「补充音源」：\(meta.name)。"
                    } catch {
                        message = "识别为 LX 脚本但导入失败：\(error.localizedDescription)"
                    }
                    return
                }
                do {
                    let needsStop = url.startAccessingSecurityScopedResource()
                    defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
                    let raw = try Data(contentsOf: url)
                    let decoded = try MeloBackupService.decode(raw)
                    var offsetCount = 0
                    if let offsets = decoded.trackLyricOffsets, !offsets.isEmpty {
                        MeloLyricOffsetStore.shared.merge(offsets)
                        offsetCount = offsets.count
                    }
                    let playlistCount = decoded.localPlaylists?.count ?? 0
                    let likeCount = decoded.likedTrackIds?.count ?? 0
                    message = "已读取桌面端备份：合并 \(offsetCount) 条歌词偏移（备份内含 \(playlistCount) 个歌单、\(likeCount) 首喜爱）。"
                } catch {
                    message = "备份解析失败：\(error.localizedDescription)"
                }
            }
        }
        .alert("提示", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }
}

private struct MeloBackupJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
