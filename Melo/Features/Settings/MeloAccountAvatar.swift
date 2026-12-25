import SwiftUI

struct MeloAccountAvatar: View {
    let profile: NeteaseProfile?
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let urlStr = profile?.avatarUrl, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        }
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0, green: 120 / 255, blue: 212 / 255),
                    Color(red: 35 / 255, green: 158 / 255, blue: 245 / 255),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: profile == nil ? "person.fill" : "music.note")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}
