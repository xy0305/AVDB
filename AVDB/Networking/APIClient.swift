//
//  APIClient.swift
//  AVDB
//
//  JAVDB HTTP 客户端：负责签名、鉴权头、统一响应包裹解析。
//

import Foundation

extension Notification.Name {
    static let avdbCatalogAccountChanged = Notification.Name("avdb.catalog.accountChanged")
}

/// 统一响应包裹结构
public struct JavDBResponse<T: Decodable>: Decodable {
    public let success: Int
    public let action: String?
    public let message: String?
    public let data: T?

    public var isSuccess: Bool { success == 1 }
}

/// 空数据占位（某些接口 data 为 null）
public struct EmptyData: Decodable {}

/// API 错误
public enum JavDBError: Error, LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case apiError(action: String?, message: String?)
    case decodeError(String)
    case notLoggedIn
    case invalidSignature

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的 URL"
        case .httpError(let code, let msg): return "HTTP \(code): \(msg)"
        case .apiError(_, let message): return message ?? "请求失败"
        case .decodeError(let msg): return "解析失败: \(msg)"
        case .notLoggedIn: return "需要登录"
        case .invalidSignature: return "签名校验失败"
        }
    }
}

/// JAVDB HTTP 客户端
public final class APIClient: @unchecked Sendable {
    public static let shared = APIClient()

    private let session: URLSession
    private let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    /// 当前登录 token（JWT）
    public private(set) var token: String?
    private let tokenLock = NSLock()

    /// 当前登录用户
    @MainActor public var currentUser: User?

    private static let tokenKey = "avdb.javdb.token"

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        session = URLSession(configuration: config)
        token = UserDefaults.standard.string(forKey: Self.tokenKey)
    }

    // Isolated transport for deterministic protocol replay; never writes a test token to defaults.
    init(session: URLSession, token: String?) {
        self.session = session
        self.token = token
    }

    // MARK: - Token 管理

    public func setToken(_ token: String?) {
        tokenLock.lock()
        self.token = token
        tokenLock.unlock()
        if let token, !token.isEmpty {
            UserDefaults.standard.set(token, forKey: Self.tokenKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.tokenKey)
        }
        // Identity change only: new token, logout, or account switch.
        // Marking needsReauth keeps the credential and must not clear the cache.
        URLCache.shared.removeAllCachedResponses()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .avdbCatalogAccountChanged, object: nil)
        }
    }

    public var hasToken: Bool {
        tokenLock.lock()
        defer { tokenLock.unlock() }
        return token != nil
    }

    // MARK: - 基础请求

    /// 构造完整 URL（自动附加必带 query 参数）
    public func makeURL(path: String, query: [String: String]? = nil) -> URL? {
        var comps = URLComponents(string: JavDBConstants.baseURL + path)
        var items = JavDBConstants.baseQuery.map { URLQueryItem(name: $0.key, value: $0.value) }
        if let q = query {
            for (k, v) in q {
                items.append(URLQueryItem(name: k, value: v))
            }
        }
        comps?.queryItems = items
        return comps?.url
    }

    /// 发送 GET 请求并解码
    public func get<T: Decodable>(
        _ path: String,
        query: [String: String]? = nil,
        useToken: Bool = false,
        cachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy
    ) async throws -> T {
        guard let url = makeURL(path: path, query: query) else {
            throw JavDBError.invalidURL
        }
        var request = URLRequest(url: url, cachePolicy: cachePolicy)
        request.httpMethod = "GET"
        return try await perform(request: request, useToken: useToken)
    }

    /// 发送 POST 请求并解码（application/x-www-form-urlencoded）
    public func post<T: Decodable>(
        _ path: String,
        form: [String: String],
        useToken: Bool = false
    ) async throws -> T {
        guard let url = makeURL(path: path, query: nil) else {
            throw JavDBError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        return try await perform(request: request, useToken: useToken)
    }

    /// 发送 DELETE 请求并解码
    public func delete<T: Decodable>(
        _ path: String,
        form: [String: String] = [:],
        useToken: Bool = false
    ) async throws -> T {
        guard let url = makeURL(path: path, query: nil) else {
            throw JavDBError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        if !form.isEmpty {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var body = URLComponents()
            body.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
            request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        }
        return try await perform(request: request, useToken: useToken)
    }

    /// 以表单/JSON 混合优先，直接请求
    private func request<T: Decodable>(
        url: URL,
        method: String,
        useToken: Bool
    ) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = method
        return try await perform(request: request, useToken: useToken)
    }

    private func perform<T: Decodable>(request: URLRequest, useToken: Bool) async throws -> T {
        try await perform(request: request, useToken: useToken, retried: false)
    }

    private func perform<T: Decodable>(request: URLRequest, useToken: Bool, retried: Bool) async throws -> T {
        var req = request
        await appendHeaders(to: &req, useToken: useToken)
        let (data, response) = try await session.data(for: req)

        // ApiSignerV2: device expired / bad signature / clock skew -> fix once and resend.
        if !retried, let envelope = try? decode(JavDBResponse<DeviceRegisterData>.self, from: data),
           envelope.success == 0, let action = envelope.action {
            if action == "ClockSkew" {
                if let serverTime = envelope.data?.server_time {
                    JavDBDeviceStore.shared.syncClock(serverTime: serverTime)
                }
                return try await perform(request: request, useToken: useToken, retried: true)
            }
            if action == "DeviceExpired" || action == "InvalidSignature" {
                JavDBDeviceStore.shared.clear()
                return try await perform(request: request, useToken: useToken, retried: true)
            }
        }

        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw JavDBError.httpError(http.statusCode, "鉴权失败或无访问权限，请检查登录状态")
            } else if http.statusCode == 400 {
                // 400 多为 InvalidSignature 或 ParameterInvalid
                if let err = try? decode(JavDBResponse<EmptyData>.self, from: data) {
                    throw JavDBError.apiError(action: err.action, message: err.message)
                }
            } else if http.statusCode == 404 {
                throw JavDBError.apiError(action: "ResourceNotFound", message: "资源不存在")
            } else if http.statusCode >= 500 {
                throw JavDBError.httpError(http.statusCode, "服务器错误")
            }
        }

        return try decode(T.self, from: data)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            // 尝试解析多种日期格式
            let formats = [
                "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
                "yyyy-MM-dd'T'HH:mm:ssZ",
                "yyyy-MM-dd",
            ]
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            for f in formats {
                formatter.dateFormat = f
                if let d = formatter.date(from: raw) {
                    return d
                }
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "无法解析日期: \(raw)")
        }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            throw JavDBError.decodeError(error.localizedDescription)
        }
    }

    private func appendHeaders(to request: inout URLRequest, useToken: Bool) async {
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN", forHTTPHeaderField: "accept-language")
        request.setValue("keep-alive", forHTTPHeaderField: "connection")
        if useToken {
            tokenLock.lock()
            let t = token
            tokenLock.unlock()
            if let t = t {
                request.setValue("Bearer \(t)", forHTTPHeaderField: "authorization")
            }
        }
        // ApiSignerV2 device signature; legacy jdsignature only if registration fails.
        if let device = await ensureDevice(), let url = request.url {
            let store = JavDBDeviceStore.shared
            let ts = store.now()
            let nonce = JavDBApiV2.makeNonce()
            let canonical = JavDBApiV2.canonical(
                method: request.httpMethod ?? "GET",
                path: url.path,
                query: url.query ?? "",
                body: request.httpBody ?? Data(),
                timestamp: ts, nonce: nonce, identity: device.id)
            request.setValue(device.id, forHTTPHeaderField: "X-JD-Device")
            request.setValue(String(ts), forHTTPHeaderField: "X-JD-Ts")
            request.setValue(nonce, forHTTPHeaderField: "X-JD-Nonce")
            request.setValue(JavDBApiV2.sign(key: Data(device.secret.utf8), canonical: canonical),
                             forHTTPHeaderField: "X-JD-Sign")
        } else {
            request.setValue(JavDBSignature.make(), forHTTPHeaderField: "jdsignature")
        }
    }

    // MARK: - ApiSignerV2 device registration

    private struct DeviceRegisterData: Decodable {
        let device_id: String?
        let device_secret: String?
        let server_time: Int?
    }

    private var deviceTask: Task<(id: String, secret: String)?, Never>?
    private let deviceTaskLock = NSLock()
    private var registerBackoffUntil: Date = .distantPast

    private func ensureDevice() async -> (id: String, secret: String)? {
        let store = JavDBDeviceStore.shared
        if let id = store.deviceId, let secret = store.loadSecret(), !id.isEmpty, !secret.isEmpty {
            return (id, secret)
        }
        deviceTaskLock.lock()
        if Date() < registerBackoffUntil {
            deviceTaskLock.unlock()
            return nil
        }
        if let task = deviceTask {
            deviceTaskLock.unlock()
            return await task.value
        }
        let task = Task<(id: String, secret: String)?, Never> { [weak self] in
            guard let self else { return nil }
            let result = await self.registerDevice()
            self.deviceTaskLock.lock()
            self.deviceTask = nil
            if result == nil, self.registerBackoffUntil < Date() {
                self.registerBackoffUntil = Date().addingTimeInterval(60)
            }
            self.deviceTaskLock.unlock()
            return result
        }
        deviceTask = task
        deviceTaskLock.unlock()
        return await task.value
    }

    private func registerDevice() async -> (id: String, secret: String)? {
        let store = JavDBDeviceStore.shared
        for attempt in 0..<2 {
            let body = Data("{\"platform\":\"ios\",\"app_version\":\"official\",\"app_version_number\":\"\(JavDBConstants.appVersionNumber)\"}".utf8)
            let ts = store.now()
            let nonce = JavDBApiV2.makeNonce()
            let canonical = JavDBApiV2.canonical(
                method: "POST", path: "/api/v2/devices", query: "", body: body,
                timestamp: ts, nonce: nonce, identity: JavDBConstants.apiV2KeyId)
            guard let url = URL(string: JavDBConstants.baseURL + "/api/v2/devices") else { return nil }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 10
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(JavDBConstants.apiV2KeyId, forHTTPHeaderField: "X-JD-Key")
            request.setValue(String(ts), forHTTPHeaderField: "X-JD-Ts")
            request.setValue(nonce, forHTTPHeaderField: "X-JD-Nonce")
            request.setValue(JavDBApiV2.sign(key: JavDBApiV2.appKey(), canonical: canonical),
                             forHTTPHeaderField: "X-JD-Sign")
            request.httpBody = body
            guard let (data, _) = try? await session.data(for: request),
                  let envelope = try? decode(JavDBResponse<DeviceRegisterData>.self, from: data)
            else { return nil }
            if let serverTime = envelope.data?.server_time {
                store.syncClock(serverTime: serverTime)
            }
            if envelope.success == 1, let id = envelope.data?.device_id,
               let secret = envelope.data?.device_secret,
               store.save(deviceId: id, secret: secret) {
                return (id, secret)
            }
            if envelope.action == "ClockSkew", attempt == 0 {
                continue
            }
            if envelope.action == "InvalidAppKey" {
                deviceTaskLock.lock()
                registerBackoffUntil = Date().addingTimeInterval(1800)
                deviceTaskLock.unlock()
            }
            return nil
        }
        return nil
    }
}

extension JavDBError {
    /// Auth-class failures: login required or the stored credential was rejected.
    /// HTTP 200 + success:0 + action JWTVerificationError is auth, not success and not a generic error.
    public static func isAuthenticationFailure(_ error: Error) -> Bool {
        if let error = error as? JavDBError {
            switch error {
            case .httpError(let code, let message):
                return code == 401 || isAuthenticationMessage(message)
            case .notLoggedIn:
                return true
            case .apiError(let action, let message):
                return isAuthenticationAction(action) || isAuthenticationMessage(message)
            default:
                return isAuthenticationMessage(error.errorDescription)
            }
        }
        return isAuthenticationMessage(error.localizedDescription)
    }

    public static func isAuthenticationAction(_ action: String?) -> Bool {
        action == "JWTVerificationError"
    }

    public static func isAuthenticationMessage(_ message: String?) -> Bool {
        guard var text = message, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        for (from, to) in [
            ("錄", "录"), ("録", "录"),
            ("帳", "帐"), ("賬", "帐"),
            ("號", "号"),
            ("登陸", "登录"),
        ] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        let lower = text.lowercased()
        if lower.contains("请登录") || lower.contains("请先登录")
            || lower.contains("需要登录") || lower.contains("请重新登录") {
            return true
        }
        if lower.contains("please log in") || lower.contains("please login") || lower.contains("login required") {
            return true
        }
        return false
    }
}
