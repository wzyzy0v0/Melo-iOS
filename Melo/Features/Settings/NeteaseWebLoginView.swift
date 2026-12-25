import SwiftUI
import WebKit

struct NeteaseWebLoginView: View {
    let netease: NeteaseService
    let onCompleted: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var statusText = "请在下方页面登录网易云音乐"
    @State private var didCapture = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: didCapture ? "checkmark.circle.fill" : "lock.shield")
                    .foregroundStyle(didCapture ? .green : .secondary)
                Text(statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))

            NeteaseLoginWebRepresentable { cookie in
                guard !didCapture else { return }
                didCapture = true
                statusText = "已获取登录凭据，正在同步…"
                Task {
                    await netease.updateCookie(cookie)
                    onCompleted()
                    dismiss()
                }
            }
        }
        .navigationTitle("登录网易云音乐")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct NeteaseLoginWebRepresentable: UIViewRepresentable {
    let onCookieCaptured: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookieCaptured: onCookieCaptured)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: "https://music.163.com/m/login") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookieCaptured: @MainActor (String) -> Void
        private var captured = false

        init(onCookieCaptured: @escaping @MainActor (String) -> Void) {
            self.onCookieCaptured = onCookieCaptured
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            checkCookies(in: webView)
        }

        private func checkCookies(in webView: WKWebView) {
            guard !captured else { return }
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                let relevant = cookies.filter { $0.domain.contains("163.com") }
                let hasMusicU = relevant.contains { $0.name == "MUSIC_U" && !$0.value.isEmpty }
                guard hasMusicU else { return }
                let header = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                Task { @MainActor [weak self] in
                    guard let self, !self.captured else { return }
                    self.captured = true
                    self.onCookieCaptured(header)
                }
            }
        }
    }
}
