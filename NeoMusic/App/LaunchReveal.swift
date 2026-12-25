import SwiftUI

struct LaunchReveal: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var finished = false
    @State private var scale: CGFloat = 1.0
    @State private var opacity: Double = 1.0

    var body: some View {
        if !finished {
            ZStack {
                Color("LaunchBackground")
                    .ignoresSafeArea()
                Image("MeloLaunchLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .scaleEffect(scale)
            }
            .opacity(opacity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                if reduceMotion {
                    finished = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(220))
                withAnimation(.easeInOut(duration: 0.42)) {
                    scale = 1.18
                    opacity = 0
                }
                try? await Task.sleep(for: .milliseconds(450))
                finished = true
            }
            .onChange(of: phase) { _, newPhase in
                if newPhase == .background { finished = true }
            }
        }
    }
}
