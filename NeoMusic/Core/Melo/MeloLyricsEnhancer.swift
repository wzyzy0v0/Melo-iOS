import Foundation
import Observation

public enum MeloLRCLIBClient {
    private struct Record: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    public static func fetchFallbackLRC(
        title: String,
        artist: String,
        album: String,
        durationSeconds: Int?
    ) async -> String? {
        var components = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if let durationSeconds, durationSeconds > 0 {
            items.append(URLQueryItem(name: "duration", value: String(durationSeconds)))
        }
        components?.queryItems = items
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Melo-iOS/0.1.0 (https://github.com/wzyzy0v0/Melo-iOS)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let record = try? JSONDecoder().decode(Record.self, from: data) else {
            return nil
        }
        if let synced = record.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return synced
        }
        if let plain = record.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return plain
        }
        return nil
    }
}

@MainActor @Observable
public final class MeloLyricOffsetStore {
    public static let shared = MeloLyricOffsetStore()
    private static let defaultsKey = "melo.lyrics.trackOffsets"

    public private(set) var offsets: [String: Double]
    public private(set) var revision = 0

    private init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: Double]
        self.offsets = saved ?? [:]
    }

    public func offset(for trackID: String) -> Double {
        offsets[trackID] ?? 0
    }

    public func adjust(for trackID: String, delta: Double) {
        let next = ((offset(for: trackID) + delta) * 10).rounded() / 10
        offsets[trackID] = min(max(next, -15), 15)
        persist()
    }

    public func reset(for trackID: String) {
        offsets.removeValue(forKey: trackID)
        persist()
    }

    public func merge(_ imported: [String: Double]) {
        for (key, value) in imported where value.isFinite {
            offsets[key] = min(max(value, -15), 15)
        }
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(offsets, forKey: Self.defaultsKey)
        revision &+= 1
    }
}
