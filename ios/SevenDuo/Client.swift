import Foundation
import ImageIO
import Security

enum SecureAccount {
    private static var key: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "quest.dexedrne.sevenduo",
         kSecAttrAccount as String: "777"]
    }

    static func read() throws -> Account? {
        var request = key
        request[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw ChatError.storage }
        return try JSONDecoder().decode(Account.self, from: data)
    }

    static func save(_ account: Account?) throws {
        guard let account else {
            let status = SecItemDelete(key as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw ChatError.storage }
            return
        }
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(account),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        var status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(key.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ChatError.storage }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class Client {
    private let transport: URLSession
    private var bearer: (token: String, expiry: Date)?
    private var sessionID = UUID()
    private var renewing: Task<String, Error>?
    private(set) var account: Account? {
        didSet {
            #if os(iOS)
            if let id = oldValue?.layerStoreID, id != account?.layerStoreID {
                LayerPane.forget(id)
            }
            #endif
        }
    }
    private let persist: (Account?) throws -> Void

    init(config: URLSessionConfiguration = .ephemeral, persist: @escaping (Account?) throws -> Void = SecureAccount.save) {
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 12
        transport = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        self.persist = persist
    }

    func restore() throws { account = try SecureAccount.read() }

    func publicCard(for handle: String) async throws -> OuterContent.LayerCard? {
        struct Game: Decodable {
            let id: String
            let stats: [String: Int]
            enum Keys: CodingKey { case id, stats }
            init(from decoder: Decoder) throws {
                let fields = try decoder.container(keyedBy: Keys.self)
                id = try fields.decode(String.self, forKey: .id)
                stats = (try? fields.decode([String: Int].self, forKey: .stats)) ?? [:]
            }
        }
        struct Player: Decodable { let handle: String; let picture: String?; let games: [Game]? }
        let name = handle.lowercased()
        guard name.range(of: #"^[a-z0-9_-][a-z0-9_.-]{0,63}$"#, options: .regularExpression) != nil else { return nil }
        let player = URL(string: "https://sevensevenseven.net/api/player/")!.appending(component: name)
        let data = try await request(player, nil, nil)
        let profile = try JSONDecoder().decode(Player.self, from: data)
        guard profile.handle.lowercased() == name else { return nil }
        let totals = profile.games?.first { $0.id == "layer777" }?.stats.filter {
            OuterContent.LayerCard.counters.contains($0.key) && $0.value >= 0
        } ?? [:]
        var photo: CGImage?
        if let picture = profile.picture,
           picture.range(of: #"^https://sevensevenseven\.net/face/[a-zA-Z0-9_-]+\.(webp|png|jpe?g)(\?v=[a-zA-Z0-9_-]+)?$"#,
                         options: .regularExpression) != nil, let url = URL(string: picture) {
            try Task.checkCancellation()
            photo = try? await image(at: url, original: false)
        }
        return .init(handle: handle, picture: photo, totals: totals)
    }

    // Only a tap may request the original. Automatic previews stay on Remilia hosts.
    nonisolated func chatImage(_ media: Media, original: Bool = false) async throws -> CGImage? {
        guard !original || !media.isVideo, let url = original ? media.link : media.preview else { return nil }
        return try await image(at: url, original: original)
    }

    private nonisolated func image(at url: URL, original: Bool) async throws -> CGImage? {
        let limit = (original ? 24 : 8) * 1024 * 1024
        let (bytes, response) = try await transport.bytes(from: url)
        defer { bytes.task.cancel() }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true, response.expectedContentLength <= limit else { return nil }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { return nil }
            data.append(byte)
        }
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: original ? 2560 : 480
        ] as CFDictionary)
    }

    // AVPlayer must never forward a chat credential to a redirect or a playlist URL.
    func videoSource(_ media: Media) async throws -> URL {
        guard media.isVideo, let link = media.link else { throw ChatError.malformed }
        guard let url = media.protectedVideo else { return link }
        let id = sessionID
        return try await withAccess { token in
            var request = URLRequest(url: url)
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            let (temp, response) = try await transport.download(for: request)
            defer { try? FileManager.default.removeItem(at: temp) }
            try Task.checkCancellation()
            guard id == sessionID else { throw CancellationError() }
            guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ChatError.malformed }
            guard status == 200 else { throw ChatError.http(status) }
            guard let ext = ["video/mp4":"mp4", "video/quicktime":"mov", "video/webm":"webm",
                             "video/x-m4v":"m4v"][response.mimeType ?? ""] else { throw ChatError.malformed }
            let file = temp.appendingPathExtension(ext)
            try FileManager.default.moveItem(at: temp, to: file)
            return file
        }
    }

    func prepareLayer() throws {
        guard var current = account else { throw ChatError.expired }
        guard current.layerStoreID == nil else { return }
        current.layerStoreID = UUID()
        try persist(current)
        account = current
    }

    func setAccount(_ value: Account?) throws {
        try persist(value)
        sessionID = UUID()
        renewing?.cancel()
        renewing = nil
        bearer = nil
        account = value
    }

    private func request(_ url: URL, _ body: [String: Any]?, _ token: String?) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue("7cli/0.3.3 (iOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await transport.data(for: req)
        guard let code = (response as? HTTPURLResponse)?.statusCode else { throw ChatError.malformed }
        if !(200..<300).contains(code) {
            if code != 401, url.path.hasPrefix("/api/v1/me/beetle") {
                let result = try? decodeResponse(BeetleResult.self, data)
                if let result { _ = try result.checked(status: code) }
                if code == 403 { throw BeetleIssue.access }
            }
            throw ChatError.http(code)
        }
        return data
    }

    @discardableResult
    func hub(_ path: String, _ body: [String: Any] = [:], token: String? = nil) async throws -> Data {
        let url = URL(string: "https://sevensevenseven.net")!.appending(path: path)
        return try await request(url, body, token)
    }

    func layerUpdates() async throws -> LayerUpdates {
        let data = try await request(URL(string: "https://sevensevenseven.net/api/game/layer777")!, nil, nil)
        let feed = try JSONDecoder().decode(LayerUpdates.self, from: data)
        guard feed.id == "layer777", feed.playing >= 0, !feed.updates.isEmpty else { throw ChatError.malformed }
        return feed
    }

    private func access() async throws -> String {
        guard let current = account else { throw ChatError.expired }
        if let bearer, bearer.expiry.timeIntervalSinceNow > 60 { return bearer.token }
        if let renewing { return try await renewing.value }
        let task = Task<String, Error> {
            defer { if !Task.isCancelled { renewing = nil } }
            do {
                // Presence is managed separately, never as a side effect of refreshing a token.
                let data = try await hub("cli/token", ["silent": true], token: current.cliToken)
                try Task.checkCancellation()
                let grant = try JSONDecoder().decode(Grant.self, from: data)
                guard !grant.token.isEmpty else { throw ChatError.malformed }
                if let rotated = grant.cliToken, rotated != current.cliToken, !rotated.isEmpty {
                    // Layer may have opened while the token request was in flight.
                    let replacement = Account(cliToken: rotated, handle: current.handle, layerStoreID: account?.layerStoreID)
                    try persist(replacement)
                    account = replacement
                }
                let expiry = grant.until.map { Date(timeIntervalSince1970: $0 / 1000) }
                bearer = (grant.token, expiry ?? Date().addingTimeInterval(240))
                return grant.token
            } catch ChatError.http(401) {
                try Task.checkCancellation()
                try persist(nil)
                account = nil
                throw ChatError.expired
            }
        }
        renewing = task
        return try await task.value
    }

    @discardableResult
    func chat(body: [String: Any]? = nil, before: String? = nil, reactionID: String? = nil) async throws -> Data {
        var url = URL(string: "https://www.remilia.net/api/v1/global-chat/messages")!
        if let reactionID {
            guard !reactionID.isEmpty, reactionID.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                throw ChatError.malformed
            }
            url.append(path: reactionID + "/reactions")
        } else if body == nil {
            url.append(queryItems: [URLQueryItem(name: "limit", value: "50")])
            if let before { url.append(queryItems: [URLQueryItem(name: "before", value: before)]) }
        }
        return try await authorized(url, body: body)
    }

    private func authorized(_ url: URL, body: [String: Any]? = nil) async throws -> Data {
        try await withAccess { token in try await request(url, body, token) }
    }

    private func withAccess<T>(_ operation: @MainActor (String) async throws -> T) async throws -> T {
        let id = sessionID
        for attempt in 0...1 {
            guard id == sessionID else { throw CancellationError() }
            let token = try await access()
            try Task.checkCancellation()
            guard id == sessionID else { throw CancellationError() }
            do {
                return try await operation(token)
            } catch ChatError.http(401) where attempt == 0 {
                if bearer?.token == token { bearer = nil }
            }
        }
        throw ChatError.expired
    }

    private struct Envelope<Value: Decodable>: Decodable { let data: Value }

    private func decodeResponse<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(Envelope<Value>.self, from: data) { return wrapped.data }
        return try decoder.decode(type, from: data)
    }

    private let beetleURL = URL(string: "https://www.remilia.net/api/v1/me/beetle")!

    func beetleStatus() async throws -> BeetleStatus {
        let data = try await authorized(beetleURL)
        return try decodeResponse(BeetleStatus.self, data)
    }

    func beetleAction(_ action: BeetleAction) async throws -> BeetleResult {
        let data = try await authorized(beetleURL.appending(path: "actions/" + action.rawValue), body: [:])
        return try decodeResponse(BeetleResult.self, data).checked()
    }

    func page(before: String? = nil) async throws -> Page {
        let data = try await chat(before: before)
        return try decodeResponse(Page.self, data)
    }
}
