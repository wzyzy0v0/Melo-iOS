import SwiftUI

struct MeloTabOrderView: View {
    let playlistIDs: [String]
    @AppStorage(MeloTabOrder.storageKey) private var storedOrder = MeloTabOrder.defaultRaw
    @AppStorage(MeloTabOrder.hiddenKey) private var storedHidden: String?

    private var allTabs: [MeloTab] {
        MeloTabOrder.resolve(storedOrder, playlists: playlistIDs)
    }

    private var hiddenSet: Set<MeloTab> {
        let visible = Set(MeloTabOrder.visible(order: storedOrder, hidden: storedHidden, playlists: playlistIDs))
        return Set(allTabs).subtracting(visible)
    }

    var body: some View {
        List {
            Section {
                ForEach(allTabs, id: \.self) { tab in
                    let isVisible = !hiddenSet.contains(tab)
                    HStack(spacing: 12) {
                        Button {
                            toggle(tab)
                        } label: {
                            Image(systemName: isVisible ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isVisible ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                }
                .onMove { offsets, destination in
                    var updated = allTabs
                    updated.move(fromOffsets: offsets, toOffset: destination)
                    storedOrder = MeloTabOrder.raw(updated)
                }
            } header: {
                Text("可排序标签（最多显示 \(MeloTabOrder.maxVisible) 个）")
            } footer: {
                Text("搜索固定显示在最右侧，拖动右侧把手可调整底部标签顺序。")
            }

            Section("固定标签") {
                Label(MeloTab.search.title, systemImage: MeloTab.search.systemImage)
                    .foregroundStyle(.secondary)
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("标签页")
    }

    private func toggle(_ tab: MeloTab) {
        var hidden = hiddenSet
        if hidden.contains(tab) {
            let visibleCount = allTabs.count - hidden.count
            guard visibleCount < MeloTabOrder.maxVisible else { return }
            hidden.remove(tab)
        } else {
            let visibleCount = allTabs.count - hidden.count
            guard visibleCount > 1 else { return }
            hidden.insert(tab)
        }
        storedHidden = MeloTabOrder.raw(hidden)
    }
}
