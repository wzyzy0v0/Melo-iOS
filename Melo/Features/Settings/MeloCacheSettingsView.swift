import SwiftUI

struct MeloCacheSettingsView: View {
    let library: MeloLibraryStore
    @State private var coverCacheBytes: Int64 = 0

    var body: some View {
        List {
            Section("本地空间占用") {
                LabeledContent("本地音频文件") {
                    Text(ByteCountFormatter.string(fromByteCount: library.localStorageBytes, countStyle: .file))
                }
                LabeledContent("封面缩略图缓存") {
                    Text(ByteCountFormatter.string(fromByteCount: coverCacheBytes, countStyle: .file))
                }
            }

            Section {
                Button("清理封面与歌词内存缓存", role: .destructive) {
                    LocalMusicScanner.clearCoverCache()
                    library.lyricsService.clearCache()
                    refreshSizes()
                }
            } footer: {
                Text("不会删除「文件 → 我的 iPhone → Melo → Music」中的任何用户本地音频。")
            }
        }
        .navigationTitle("存储与缓存")
        .onAppear { refreshSizes() }
    }

    private func refreshSizes() {
        coverCacheBytes = LocalMusicScanner.directorySizeBytes(at: LocalMusicScanner.coversCacheDirectoryURL)
    }
}
