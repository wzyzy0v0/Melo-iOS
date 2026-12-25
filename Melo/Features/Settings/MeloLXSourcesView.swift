import SwiftUI
import UniformTypeIdentifiers

struct MeloLXSourcesView: View {
    let engine: LXScriptEngine

    @State private var showsFileImporter = false
    @State private var showsPasteSheet = false
    @State private var showsURLAlert = false
    @State private var urlText = ""
    @State private var pasteText = ""
    @State private var message: String?

    var body: some View {
        List {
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
            } footer: {
                Text("兼容 lx-music-desktop v2 协议，运行在端内 JavaScriptCore 沙箱中，自动按 flac24bit → flac → 320k → 128k 降级重试。")
            }

            Section("已安装音源（\(engine.sources.count)）") {
                if engine.sources.isEmpty {
                    ContentUnavailableView(
                        "暂无自定义音源",
                        systemImage: "terminal",
                        description: Text("导入兼容脚本后即可用于解析在线无损播放链接。")
                    )
                } else {
                    ForEach(engine.sources) { source in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.name)
                                    .font(.headline)
                                Text("\(source.author) · v\(source.version)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if !source.supportedSources.isEmpty {
                                    Text("支持平台：\(source.supportedSources.keys.sorted().joined(separator: ", "))")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { source.isEnabled },
                                set: { _ in engine.toggleSource(id: source.id) }
                            ))
                            .labelsHidden()
                        }
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            engine.removeSource(id: engine.sources[idx].id)
                        }
                    }
                }
            }
        }
        .navigationTitle("LX 自定义音源")
        .fileImporter(
            isPresented: $showsFileImporter,
            allowedContentTypes: [UTType.sourceCode, UTType.plainText, UTType(filenameExtension: "js")].compactMap { $0 },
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
}
