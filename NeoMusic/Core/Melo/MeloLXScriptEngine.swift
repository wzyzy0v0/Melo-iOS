import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore
import Observation

public struct MeloLXScriptMetadata: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var description: String
    public var version: String
    public var author: String
    public var homepage: String
    public var fileName: String
    public var isEnabled: Bool
    public var supportedSources: [String: [String]]

    public init(
        id: String,
        name: String,
        description: String,
        version: String,
        author: String,
        homepage: String = "",
        fileName: String,
        isEnabled: Bool = true,
        supportedSources: [String: [String]] = [:]
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.version = version
        self.author = author
        self.homepage = homepage
        self.fileName = fileName
        self.isEnabled = isEnabled
        self.supportedSources = supportedSources
    }
}

public struct MeloLXResolvedBadge: Equatable, Sendable {
    public let scriptName: String
    public let qualityCode: String
    public let qualityLabel: String

    public init(scriptName: String, qualityCode: String) {
        self.scriptName = scriptName
        self.qualityCode = qualityCode
        switch qualityCode.lowercased() {
        case "flac24bit": self.qualityLabel = "Hi-Res"
        case "flac": self.qualityLabel = "FLAC"
        case "320k": self.qualityLabel = "320K"
        case "128k": self.qualityLabel = "128K"
        default: self.qualityLabel = qualityCode.uppercased()
        }
    }
}

public enum MeloLXScriptError: LocalizedError, Sendable {
    case invalidScript(String)
    case noEnabledSource
    case resolutionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidScript(let msg): "LX 音源脚本无效：\(msg)"
        case .noEnabledSource: "尚未启用任何 LX 补充音源脚本"
        case .resolutionFailed(let msg): "LX 音源解析失败：\(msg)"
        }
    }
}

public enum MeloLXHeaderParser {
    public struct Header: Equatable, Sendable {
        public let name: String
        public let description: String
        public let version: String
        public let author: String
        public let homepage: String
    }

    public static func parse(_ rawScript: String, fallbackName: String = "自定义 LX 音源") -> Header {
        guard let blockRange = rawScript.range(of: #"/\*[\s\S]*?\*/"#, options: .regularExpression) else {
            return Header(
                name: fallbackName,
                description: "兼容 lx-music-desktop 自定义源脚本",
                version: "1.0.0",
                author: "社区作者",
                homepage: ""
            )
        }
        let block = String(rawScript[blockRange])
        func extract(_ tag: String) -> String {
            let pattern = "@\(tag)\\s+(.+)"
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: block, range: NSRange(location: 0, length: (block as NSString).length)),
                  match.numberOfRanges >= 2 else {
                return ""
            }
            return (block as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let parsedName = extract("name")
        let desc = extract("description")
        let ver = extract("version")
        let author = extract("author")
        return Header(
            name: parsedName.isEmpty ? fallbackName : parsedName,
            description: desc.isEmpty ? "兼容 lx-music-desktop 自定义源脚本" : desc,
            version: ver.isEmpty ? "1.0.0" : ver,
            author: author.isEmpty ? "社区作者" : author,
            homepage: extract("homepage")
        )
    }

    public static func qualityCandidates(preferredNeteaseLevel: String, available: [String]) -> [String] {
        let chain: [String] = switch preferredNeteaseLevel.lowercased() {
        case "jymaster", "jyeffect", "sky", "hires": ["flac24bit", "flac", "320k", "128k"]
        case "lossless": ["flac", "320k", "128k"]
        case "exhigh": ["320k", "128k"]
        default: ["128k"]
        }
        guard !available.isEmpty else { return chain }
        let allowed = Set(available.map { $0.lowercased() })
        let matched = chain.filter { allowed.contains($0.lowercased()) }
        return matched.isEmpty ? available : matched
    }
}

@MainActor @Observable
public final class MeloLXScriptEngine {
    public static let shared = MeloLXScriptEngine()

    private static let fallbackEnabledKey = "melo.lx.fallbackEnabled"
    private static let preferLXKey = "melo.lx.preferLXSource"

    public private(set) var sources: [MeloLXScriptMetadata] = []
    public private(set) var lastError: String?
    public private(set) var resolvedBadgesBySongID: [Int64: MeloLXResolvedBadge] = [:]
    public private(set) var resolvedBadgesByTrackKey: [String: MeloLXResolvedBadge] = [:]

    public var isFallbackEnabled: Bool {
        didSet { UserDefaults.standard.set(isFallbackEnabled, forKey: Self.fallbackEnabledKey) }
    }

    public var preferLXSource: Bool {
        didSet { UserDefaults.standard.set(preferLXSource, forKey: Self.preferLXKey) }
    }

    public var hasEnabledSources: Bool {
        sources.contains { $0.isEnabled }
    }

    private var runtimes: [String: MeloLXScriptRuntime] = [:]
    private let directoryURL: URL
    private let registryURL: URL

    private init() {
        let defaults = UserDefaults.standard
        self.isFallbackEnabled = defaults.object(forKey: Self.fallbackEnabledKey) as? Bool ?? true
        self.preferLXSource = defaults.object(forKey: Self.preferLXKey) as? Bool ?? false

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL.applicationSupportDirectory
        let dir = appSupport.appending(path: "Melo/lx-sources", directoryHint: .isDirectory)
        self.directoryURL = dir
        self.registryURL = dir.appending(path: "registry.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        loadRegistry()
    }

    public func resolvedBadge(for songID: Int64) -> MeloLXResolvedBadge? {
        resolvedBadgesBySongID[songID]
    }

    public func resolvedBadge(forTrackKey key: String) -> MeloLXResolvedBadge? {
        resolvedBadgesByTrackKey[key]
    }

    public func clearResolvedBadge(for songID: Int64) {
        resolvedBadgesBySongID.removeValue(forKey: songID)
        resolvedBadgesByTrackKey.removeValue(forKey: "netease-song:\(songID)")
    }

    public func clearResolvedBadge(forTrackKey key: String) {
        resolvedBadgesByTrackKey.removeValue(forKey: key)
    }

    public func recordResolvedBadge(_ badge: MeloLXResolvedBadge, for songID: Int64) {
        resolvedBadgesBySongID[songID] = badge
        resolvedBadgesByTrackKey["netease-song:\(songID)"] = badge
    }

    public func recordResolvedBadge(_ badge: MeloLXResolvedBadge, forTrackKey key: String) {
        resolvedBadgesByTrackKey[key] = badge
    }

    private func loadRegistry() {
        guard let data = try? Data(contentsOf: registryURL),
              let saved = try? JSONDecoder().decode([MeloLXScriptMetadata].self, from: data) else {
            return
        }
        sources = saved
    }

    private func saveRegistry() {
        if let data = try? JSONEncoder().encode(sources) {
            try? data.write(to: registryURL, options: .atomic)
        }
    }

    @discardableResult
    public func importScript(rawScript: String, fallbackName: String = "自定义 LX 音源") throws -> MeloLXScriptMetadata {
        let trimmed = rawScript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MeloLXScriptError.invalidScript("脚本内容为空")
        }
        let header = MeloLXHeaderParser.parse(trimmed, fallbackName: fallbackName)
        let id = UUID().uuidString
        let fileName = "\(id).js"
        try trimmed.write(to: directoryURL.appending(path: fileName), atomically: true, encoding: .utf8)

        let meta = MeloLXScriptMetadata(
            id: id,
            name: header.name,
            description: header.description,
            version: header.version,
            author: header.author,
            homepage: header.homepage,
            fileName: fileName,
            isEnabled: true
        )
        sources.insert(meta, at: 0)
        saveRegistry()
        lastError = nil
        return meta
    }

    @discardableResult
    public func importScriptFile(at url: URL) throws -> MeloLXScriptMetadata {
        let needsStop = url.startAccessingSecurityScopedResource()
        defer { if needsStop { url.stopAccessingSecurityScopedResource() } }
        let content = try String(contentsOf: url, encoding: .utf8)
        return try importScript(rawScript: content, fallbackName: url.deletingPathExtension().lastPathComponent)
    }

    @discardableResult
    public func importScriptFromURL(_ urlString: String) async throws -> MeloLXScriptMetadata {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw MeloLXScriptError.invalidScript("请输入合法的 http/https 链接")
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let script = String(data: data, encoding: .utf8) else {
            throw MeloLXScriptError.invalidScript("下载脚本失败")
        }
        let fallback = url.deletingPathExtension().lastPathComponent
        return try importScript(rawScript: script, fallbackName: fallback.isEmpty ? "在线 LX 音源" : fallback)
    }

    public func toggleSource(id: String) {
        guard let idx = sources.firstIndex(where: { $0.id == id }) else { return }
        sources[idx].isEnabled.toggle()
        if !sources[idx].isEnabled {
            runtimes.removeValue(forKey: id)
        }
        saveRegistry()
    }

    public func removeSource(id: String) {
        runtimes.removeValue(forKey: id)
        if let meta = sources.first(where: { $0.id == id }) {
            try? FileManager.default.removeItem(at: directoryURL.appending(path: meta.fileName))
        }
        sources.removeAll { $0.id == id }
        saveRegistry()
    }

    public func resolvePlayableURL(
        songID: Int64,
        title: String,
        artist: String,
        album: String,
        preferredNeteaseLevel: String,
        platform: String = "wy",
        preferredScriptID: String? = nil
    ) async throws -> (url: URL, badge: MeloLXResolvedBadge) {
        let result = try await resolvePlayableURL(
            trackKey: "netease-song:\(songID)",
            rawID: String(songID),
            title: title,
            artist: artist,
            album: album,
            preferredNeteaseLevel: preferredNeteaseLevel,
            platform: platform,
            preferredScriptID: preferredScriptID
        )
        recordResolvedBadge(result.badge, for: songID)
        return result
    }

    public func resolvePlayableURL(
        trackKey: String,
        rawID: String,
        title: String,
        artist: String,
        album: String,
        preferredNeteaseLevel: String,
        platform: String = "wy",
        preferredScriptID: String? = nil
    ) async throws -> (url: URL, badge: MeloLXResolvedBadge) {
        let candidatesSources: [MeloLXScriptMetadata]
        if let preferredScriptID {
            candidatesSources = sources.filter { $0.id == preferredScriptID }
            guard !candidatesSources.isEmpty else {
                throw MeloLXScriptError.invalidScript("所选 LX 脚本不存在或已被删除")
            }
        } else {
            candidatesSources = sources.filter(\.isEnabled)
            guard !candidatesSources.isEmpty else {
                throw MeloLXScriptError.noEnabledSource
            }
        }
        var errors: [String] = []
        for meta in candidatesSources {
            do {
                let runtime = try runtime(for: meta)
                let declared = await runtime.initializeIfNeeded()
                if let idx = sources.firstIndex(where: { $0.id == meta.id }), !declared.isEmpty {
                    sources[idx].supportedSources = declared
                    saveRegistry()
                }
                if preferredScriptID == nil && !declared.isEmpty && declared[platform] == nil {
                    continue
                }
                let candidates = MeloLXHeaderParser.qualityCandidates(
                    preferredNeteaseLevel: preferredNeteaseLevel,
                    available: declared[platform] ?? []
                )
                for q in candidates {
                    if let resolved = try? await runtime.requestMusicURL(
                        platform: platform,
                        songID: rawID,
                        title: title,
                        artist: artist,
                        album: album,
                        quality: q
                    ) {
                        let badge = MeloLXResolvedBadge(scriptName: meta.name, qualityCode: q)
                        recordResolvedBadge(badge, forTrackKey: trackKey)
                        return (resolved, badge)
                    }
                }
            } catch {
                errors.append("\(meta.name): \(error.localizedDescription)")
            }
        }
        let message = errors.isEmpty ? "没有可用音源返回有效播放地址" : errors.joined(separator: "; ")
        lastError = message
        throw MeloLXScriptError.resolutionFailed(message)
    }

    private func runtime(for meta: MeloLXScriptMetadata) throws -> MeloLXScriptRuntime {
        if let existing = runtimes[meta.id] { return existing }
        let code = try String(contentsOf: directoryURL.appending(path: meta.fileName), encoding: .utf8)
        let created = MeloLXScriptRuntime(metadata: meta, rawScript: code)
        runtimes[meta.id] = created
        return created
    }
}

private final class MeloLXScriptRuntime: @unchecked Sendable {
    private let metadata: MeloLXScriptMetadata
    private let rawScript: String
    private let queue = DispatchQueue(label: "com.wzyzy0v0.melo.lx.runtime")
    private var context: JSContext?
    private var requestHandler: JSValue?
    private var declaredSources: [String: [String]] = [:]
    private var initialized = false

    init(metadata: MeloLXScriptMetadata, rawScript: String) {
        self.metadata = metadata
        self.rawScript = rawScript
    }

    func initializeIfNeeded() async -> [String: [String]] {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: [:])
                    return
                }
                if self.initialized {
                    continuation.resume(returning: self.declaredSources)
                    return
                }
                self.bootstrap()
                self.initialized = true
                continuation.resume(returning: self.declaredSources)
            }
        }
    }

    func requestMusicURL(
        platform: String,
        songID: String,
        title: String,
        artist: String,
        album: String,
        quality: String
    ) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self, let ctx = self.context, let handler = self.requestHandler else {
                    continuation.resume(throwing: MeloLXScriptError.invalidScript("脚本未注册 request 处理器"))
                    return
                }
                let payload: [String: Any] = [
                    "source": platform,
                    "action": "musicUrl",
                    "info": [
                        "type": quality,
                        "musicInfo": [
                            "songmid": songID,
                            "hash": songID,
                            "id": songID,
                            "rid": songID,
                            "name": title,
                            "singer": artist,
                            "albumName": album,
                        ],
                    ],
                ]
                guard let promise = handler.call(withArguments: [payload]), !promise.isUndefined else {
                    continuation.resume(throwing: MeloLXScriptError.resolutionFailed("request 未返回 Promise"))
                    return
                }
                var finished = false
                let lock = NSLock()
                let finish: (Result<URL, Error>) -> Void = { result in
                    lock.lock()
                    defer { lock.unlock() }
                    guard !finished else { return }
                    finished = true
                    continuation.resume(with: result)
                }
                let onFulfilled: @convention(block) (JSValue) -> Void = { val in
                    let str = val.isString ? val.toString() : val.forProperty("url")?.toString()
                    if let s = str, let url = URL(string: s), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                        finish(.success(url))
                    } else {
                        finish(.failure(MeloLXScriptError.resolutionFailed("返回的 URL 无效")))
                    }
                }
                let onRejected: @convention(block) (JSValue) -> Void = { err in
                    finish(.failure(MeloLXScriptError.resolutionFailed(err.toString() ?? "未知错误")))
                }
                promise.invokeMethod("then", withArguments: [
                    unsafeBitCast(onFulfilled, to: AnyObject.self),
                    unsafeBitCast(onRejected, to: AnyObject.self),
                ])
                ctx.evaluateScript("void 0;")
                DispatchQueue.global().asyncAfter(deadline: .now() + 12) {
                    finish(.failure(MeloLXScriptError.resolutionFailed("请求超时")))
                }
            }
        }
    }

    private func bootstrap() {
        let vm = JSVirtualMachine()
        guard let ctx = JSContext(virtualMachine: vm) else { return }
        ctx.exceptionHandler = { _, _ in }

        let sendBlock: @convention(block) (String, JSValue) -> Void = { [weak self] eventName, data in
            guard let self, eventName == "inited", let dict = data.toDictionary() else { return }
            if let sourcesDict = dict["sources"] as? [String: Any] {
                var parsed: [String: [String]] = [:]
                for (key, value) in sourcesDict {
                    if let info = value as? [String: Any], let q = info["qualitys"] as? [String] {
                        parsed[key] = q
                    }
                }
                self.declaredSources = parsed
            }
        }
        let onBlock: @convention(block) (String, JSValue) -> Void = { [weak self] eventName, handler in
            if eventName == "request", !handler.isUndefined {
                self?.requestHandler = handler
            }
        }
        let md5Block: @convention(block) (String) -> String = { input in
            Insecure.MD5.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let randomHexBlock: @convention(block) (Int) -> String = { count in
            let size = min(max(count, 1), 1024)
            var bytes = [UInt8](repeating: 0, count: size)
            _ = SecRandomCopyBytes(kSecRandomDefault, size, &bytes)
            return bytes.map { String(format: "%02x", $0) }.joined()
        }
        let aesBlock: @convention(block) (String, String, String, String) -> String = { base64Input, mode, keyStr, ivStr in
            guard let input = Data(base64Encoded: base64Input),
                  let keyData = keyStr.data(using: .utf8) else { return "" }
            let ivData = ivStr.data(using: .utf8) ?? Data(count: kCCBlockSizeAES128)
            let isECB = mode.lowercased().contains("ecb")
            let options = CCOptions(kCCOptionPKCS7Padding | (isECB ? kCCOptionECBMode : 0))
            var outLength = 0
            var outData = Data(count: input.count + kCCBlockSizeAES128)
            let outCapacity = outData.count
            let status = outData.withUnsafeMutableBytes { outBytes in
                input.withUnsafeBytes { inBytes in
                    keyData.withUnsafeBytes { keyBytes in
                        ivData.withUnsafeBytes { ivBytes in
                            CCCrypt(
                                CCOperation(kCCEncrypt),
                                CCAlgorithm(kCCAlgorithmAES),
                                options,
                                keyBytes.baseAddress,
                                keyData.count,
                                isECB ? nil : ivBytes.baseAddress,
                                inBytes.baseAddress,
                                input.count,
                                outBytes.baseAddress,
                                outCapacity,
                                &outLength
                            )
                        }
                    }
                }
            }
            guard status == kCCSuccess else { return "" }
            outData.count = outLength
            return outData.base64EncodedString()
        }

        let requestBridge: @convention(block) (String, JSValue, JSValue) -> Void = { [weak self] urlString, options, callback in
            guard let url = URL(string: urlString) else {
                callback.call(withArguments: ["Invalid URL", NSNull(), NSNull()])
                return
            }
            let opts = options.toDictionary() ?? [:]
            let method = (opts["method"] as? String ?? "GET").uppercased()
            let timeout = TimeInterval((opts["timeout"] as? NSNumber)?.doubleValue ?? 15000) / 1000.0
            var req = URLRequest(url: url, timeoutInterval: max(3, min(timeout, 30)))
            req.httpMethod = method
            if let headers = opts["headers"] as? [String: Any] {
                for (k, v) in headers {
                    req.setValue("\(v)", forHTTPHeaderField: k)
                }
            }
            if method != "GET" && method != "HEAD" {
                if let body = opts["body"] {
                    if let s = body as? String {
                        req.httpBody = s.data(using: .utf8)
                    } else if let obj = try? JSONSerialization.data(withJSONObject: body) {
                        req.httpBody = obj
                        if req.value(forHTTPHeaderField: "Content-Type") == nil {
                            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        }
                    }
                } else if let form = opts["form"] as? [String: Any] {
                    var comps = URLComponents()
                    comps.queryItems = form.map { URLQueryItem(name: $0.key, value: "\($0.value)") }
                    req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
                    if req.value(forHTTPHeaderField: "Content-Type") == nil {
                        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                    }
                }
            }
            URLSession.shared.dataTask(with: req) { data, response, error in
                self?.queue.async {
                    if let error {
                        callback.call(withArguments: [error.localizedDescription, NSNull(), NSNull()])
                        return
                    }
                    let http = response as? HTTPURLResponse
                    let status = http?.statusCode ?? 0
                    let rawText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    var parsedBody: Any = rawText
                    if let d = data, let json = try? JSONSerialization.jsonObject(with: d) {
                        parsedBody = json
                    }
                    var respHeaders: [String: String] = [:]
                    http?.allHeaderFields.forEach { k, v in
                        respHeaders["\(k)".lowercased()] = "\(v)"
                    }
                    let respObj: [String: Any] = [
                        "statusCode": status,
                        "statusMessage": HTTPURLResponse.localizedString(forStatusCode: status),
                        "headers": respHeaders,
                        "raw": rawText,
                        "body": parsedBody,
                    ]
                    callback.call(withArguments: [NSNull(), respObj, parsedBody])
                }
            }.resume()
        }

        ctx.setObject(unsafeBitCast(sendBlock, to: AnyObject.self), forKeyedSubscript: "__melo_send" as NSString)
        ctx.setObject(unsafeBitCast(onBlock, to: AnyObject.self), forKeyedSubscript: "__melo_on" as NSString)
        ctx.setObject(unsafeBitCast(requestBridge, to: AnyObject.self), forKeyedSubscript: "__melo_request" as NSString)
        ctx.setObject(unsafeBitCast(md5Block, to: AnyObject.self), forKeyedSubscript: "__melo_md5" as NSString)
        ctx.setObject(unsafeBitCast(randomHexBlock, to: AnyObject.self), forKeyedSubscript: "__melo_randomHex" as NSString)
        ctx.setObject(unsafeBitCast(aesBlock, to: AnyObject.self), forKeyedSubscript: "__melo_aes" as NSString)

        let infoJSON: String = {
            let dict: [String: String] = [
                "name": metadata.name,
                "description": metadata.description,
                "version": metadata.version,
                "author": metadata.author,
                "homepage": metadata.homepage,
            ]
            let data = (try? JSONSerialization.data(withJSONObject: dict)) ?? Data("{}".utf8)
            return String(data: data, encoding: .utf8) ?? "{}"
        }()

        ctx.evaluateScript("""
        var globalThis = this;
        var window = this;
        var console = { log: function() {}, warn: function() {}, error: function() {} };
        var setTimeout = function(fn) { if (typeof fn === 'function') fn(); return 0; };
        var clearTimeout = function() {};
        var lx = {
          EVENT_NAMES: { request: 'request', inited: 'inited', updateAlert: 'updateAlert' },
          env: 'mobile',
          version: '2.0.0',
          currentScriptInfo: \(infoJSON),
          on: function(name, handler) { __melo_on(name, handler); },
          send: function(name, data) { __melo_send(name, data); },
          request: function(url, options, callback) {
            if (typeof options === 'function') { callback = options; options = {}; }
            __melo_request(String(url), options || {}, callback || function() {});
            return function() {};
          },
          utils: {
            crypto: {
              md5: function(str) { return __melo_md5(String(str)); },
              randomBytes: function(n) { return __melo_randomHex(Number(n) || 16); },
              aesEncrypt: function(buf, mode, key, iv) { return __melo_aes(String(buf), String(mode), String(key), String(iv || '')); }
            },
            buffer: {
              from: function(v) { return String(v); },
              bufToString: function(v) { return String(v); }
            }
          }
        };
        """)

        ctx.evaluateScript(rawScript)
        self.context = ctx
    }
}
