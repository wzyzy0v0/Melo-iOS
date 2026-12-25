import SwiftUI

@main
struct MeloApp: App {
    @State private var library = MeloLibraryStore()

    var body: some Scene {
        WindowGroup {
            MeloRootView(library: library)
                .task {
                    await library.bootstrap()
                }
        }
    }
}
