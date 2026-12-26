import Foundation
import Observation

public enum MeloAudioSourceChoice: Equatable, Hashable, Sendable {
    case auto
    case netease
    case lxScript(id: String)

    public var storageValue: String {
        switch self {
        case .auto: "auto"
        case .netease: "netease"
        case .lxScript(let id): "lx:\(id)"
        }
    }

    public init(storageValue: String) {
        if storageValue == "netease" {
            self = .netease
        } else if storageValue.hasPrefix("lx:") {
            let id = String(storageValue.dropFirst(3))
            self = id.isEmpty ? .auto : .lxScript(id: id)
        } else {
            self = .auto
        }
    }
}

@MainActor @Observable
public final class MeloAudioSourceOverrideStore {
    public static let shared = MeloAudioSourceOverrideStore()
    private static let defaultsKey = "melo.audioSource.trackOverrides"

    public private(set) var overrides: [String: String]
    public private(set) var revision = 0

    private init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String]
        self.overrides = saved ?? [:]
    }

    public func choice(for key: String) -> MeloAudioSourceChoice {
        guard let raw = overrides[key] else { return .auto }
        return MeloAudioSourceChoice(storageValue: raw)
    }

    public func setChoice(_ choice: MeloAudioSourceChoice, for key: String) {
        if choice == .auto {
            overrides.removeValue(forKey: key)
        } else {
            overrides[key] = choice.storageValue
        }
        UserDefaults.standard.set(overrides, forKey: Self.defaultsKey)
        revision &+= 1
    }
}

public enum MeloLyricsSourceChoice: String, CaseIterable, Equatable, Hashable, Sendable {
    case auto
    case netease
    case neteaseOriginalOnly
    case qq
    case kugou
    case lrclib

    public var title: String {
        switch self {
        case .auto: "自动优选（多源打分）"
        case .netease: "网易云歌词"
        case .neteaseOriginalOnly: "网易云（仅原文）"
        case .qq: "QQ 音乐歌词"
        case .kugou: "酷狗音乐歌词"
        case .lrclib: "LRCLIB 歌词库"
        }
    }
}

@MainActor @Observable
public final class MeloLyricsSourceOverrideStore {
    public static let shared = MeloLyricsSourceOverrideStore()
    private static let defaultsKey = "melo.lyricsSource.trackOverrides"

    public private(set) var overrides: [String: String]
    public private(set) var revision = 0

    private init() {
        let saved = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: String]
        self.overrides = saved ?? [:]
    }

    public func choice(for trackID: String) -> MeloLyricsSourceChoice {
        guard let raw = overrides[trackID],
              let parsed = MeloLyricsSourceChoice(rawValue: raw) else {
            return .auto
        }
        return parsed
    }

    public func setChoice(_ choice: MeloLyricsSourceChoice, for trackID: String) {
        if choice == .auto {
            overrides.removeValue(forKey: trackID)
        } else {
            overrides[trackID] = choice.rawValue
        }
        UserDefaults.standard.set(overrides, forKey: Self.defaultsKey)
        revision &+= 1
    }
}
