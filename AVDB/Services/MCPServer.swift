//
//  MCPServer.swift
//  AVDB
//
//  Build 361: MCP (Model Context Protocol) server over Streamable HTTP.
//  AVDB acts as a read-only MCP server on the local network so external
//  AI clients can search movies, read details, and list favorites.
//  Transport is a minimal HTTP/1.1 server on Network.framework
//  (NWListener) — no third-party dependencies. The server is OFF by
//  default, only runs while the app is in the foreground, and every
//  request must carry `Authorization: Bearer <token>` where the token
//  is a random secret stored in the Keychain. Only read-only tools are
//  exposed: no writes, no login, no 115 push, and magnet links are
//  never returned (count only).
//

import Darwin
import Foundation
import Network
import Security

// MARK: - Settings / token storage

enum MCPSettings {
    static let enabledKey = "avdb.mcp.enabled"
    static let portKey = "avdb.mcp.port"
    static let defaultPort = 8765
    static let keychainService = "app.avdb.mcp"
    static let keychainAccount = "access-token"

    static var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var port: Int {
        get {
            let stored = UserDefaults.standard.integer(forKey: portKey)
            return (1024...65535).contains(stored) ? stored : defaultPort
        }
        set { UserDefaults.standard.set(newValue, forKey: portKey) }
    }

    /// Random access token, generated on first use and kept in Keychain.
    static func accessToken() -> String {
        if let existing = keychainRead(), !existing.isEmpty { return existing }
        let fresh = generateToken()
        keychainWrite(fresh)
        return fresh
    }

    @discardableResult
    static func resetToken() -> String {
        let fresh = generateToken()
        keychainWrite(fresh)
        return fresh
    }

    private static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func keychainRead() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func keychainWrite(_ token: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        _ = status
    }

    /// First IPv4 address on the Wi-Fi interface (en0), for display.
    static func lanIPAddress() -> String? {
        var address: String?
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let flags = Int32(current.pointee.ifa_flags)
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET),
               String(cString: current.pointee.ifa_name) == "en0" {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                               &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    address = String(cString: host)
                }
            }
            cursor = current.pointee.ifa_next
        }
        return address
    }
}

// MARK: - Server store (UI-facing state + listener lifecycle)

@MainActor
final class MCPServerStore: ObservableObject {
    static let shared = MCPServerStore()

    @Published private(set) var isRunning = false
    @Published private(set) var statusText = "已停止"
    @Published private(set) var requestCount = 0
    @Published private(set) var lastRequestAt: Date?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "avdb.mcp.server")

    var endpointDescription: String {
        let host = MCPSettings.lanIPAddress() ?? "<手机局域网 IP>"
        return "http://\(host):\(MCPSettings.port)/mcp"
    }

    /// Start when the user enables the toggle (foreground only).
    func start() {
        guard listener == nil else { return }
        let port = MCPSettings.port
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            statusText = "端口无效"
            return
        }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params, on: nwPort)
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.statusText = "运行中 · \(self.endpointDescription)"
                    case .failed(let error):
                        self.isRunning = false
                        self.statusText = "启动失败：\(error.localizedDescription)"
                        self.listener = nil
                    case .cancelled:
                        self.isRunning = false
                        if MCPSettings.isEnabled { self.statusText = "已暂停（App 在后台）" }
                    default:
                        break
                    }
                }
            }
            self.listener = listener
            listener.start(queue: queue)
            statusText = "启动中…"
        } catch {
            statusText = "启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        statusText = "已停止"
    }

    /// Scene-phase hooks: foreground resumes when enabled, background stops.
    func resumeIfEnabled() {
        if MCPSettings.isEnabled { start() }
    }

    func suspendForBackground() {
        guard listener != nil else { return }
        listener?.cancel()
        listener = nil
        isRunning = false
        statusText = "已暂停（App 在后台）"
    }

    func restartForPortChange() {
        let wasRunning = listener != nil
        stop()
        if wasRunning || MCPSettings.isEnabled { start() }
    }

    private func noteRequest() {
        requestCount += 1
        lastRequestAt = Date()
    }

    // MARK: Connection handling (minimal HTTP/1.1, one request per connection)

    private nonisolated func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private nonisolated func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > 1_048_576 {
                self.respond(connection, status: 413, body: Data("{\"error\":\"payload too large\"}".utf8))
                return
            }
            if let request = MCPHTTPRequest.parse(buffer) {
                Task { @MainActor in self.noteRequest() }
                Task {
                    let response = await MCPDispatcher.handle(request)
                    self.respond(connection, status: response.status,
                                 body: response.body, contentType: response.contentType)
                }
                return
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receive(connection, buffer: buffer)
        }
    }

    private nonisolated func respond(_ connection: NWConnection, status: Int,
                                     body: Data, contentType: String = "application/json") {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 202: reason = "Accepted"
        case 400: reason = "Bad Request"
        case 401: reason = "Unauthorized"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        case 413: reason = "Payload Too Large"
        default: reason = "Internal Server Error"
        }
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        if status == 401 { head += "WWW-Authenticate: Bearer\r\n" }
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

// MARK: - HTTP request parsing

struct MCPHTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data

    /// Returns nil while headers/body are incomplete.
    static func parse(_ data: Data) -> MCPHTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerEnd = data.range(of: separator) else { return nil }
        let headerData = data.subdata(in: data.startIndex..<headerEnd.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return MCPHTTPRequest(method: "", path: "", headers: [:], body: Data())
        }
        var lines = headerText.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { return nil }
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else {
            return MCPHTTPRequest(method: "", path: "", headers: [:], body: Data())
        }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = headerEnd.upperBound
        guard data.count - bodyStart >= contentLength else { return nil }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        let rawPath = String(requestLine[1])
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath
        return MCPHTTPRequest(method: String(requestLine[0]), path: path,
                              headers: headers, body: body)
    }

    var isAuthorized: Bool {
        guard let auth = headers["authorization"] else { return false }
        return auth == "Bearer \(MCPSettings.accessToken())"
    }
}

// MARK: - JSON-RPC / MCP dispatch

struct MCPHTTPResponse {
    let status: Int
    let body: Data
    var contentType: String = "application/json"
}

enum MCPDispatcher {
    static let defaultProtocolVersion = "2025-03-26"
    static let serverName = "AVDB"
    static let serverVersion = "363"

    static func handle(_ request: MCPHTTPRequest) async -> MCPHTTPResponse {
        switch (request.method, request.path) {
        case ("GET", "/health"):
            return MCPHTTPResponse(status: 200, body: Data("ok".utf8), contentType: "text/plain")
        case ("GET", "/mcp"):
            // Streamable HTTP allows servers to refuse the GET (SSE) stream.
            return MCPHTTPResponse(status: 405,
                                   body: Data("{\"error\":\"SSE stream not supported; POST JSON-RPC to /mcp\"}".utf8))
        case ("POST", "/mcp"):
            guard request.isAuthorized else {
                return MCPHTTPResponse(status: 401,
                                       body: Data("{\"error\":\"unauthorized: Bearer token required\"}".utf8))
            }
            return await handleRPC(request.body)
        default:
            return MCPHTTPResponse(status: 404, body: Data("{\"error\":\"not found\"}".utf8))
        }
    }

    private static func handleRPC(_ body: Data) async -> MCPHTTPResponse {
        guard let object = try? JSONSerialization.jsonObject(with: body) else {
            return rpcError(id: nil, code: -32700, message: "Parse error")
        }
        if let batch = object as? [Any] {
            var results: [[String: Any]] = []
            for item in batch {
                if let reply = await dispatch(item) { results.append(reply) }
            }
            if results.isEmpty { return MCPHTTPResponse(status: 202, body: Data()) }
            return jsonResponse(results)
        }
        guard let reply = await dispatch(object) else {
            // Notification: no response body.
            return MCPHTTPResponse(status: 202, body: Data())
        }
        return jsonResponse(reply)
    }

    /// Returns nil for notifications.
    private static func dispatch(_ object: Any) async -> [String: Any]? {
        guard let rpc = object as? [String: Any],
              let method = rpc["method"] as? String else {
            return errorObject(id: nil, code: -32600, message: "Invalid Request")
        }
        let id = rpc["id"]
        let params = rpc["params"] as? [String: Any] ?? [:]
        if id == nil || method.hasPrefix("notifications/") {
            return nil
        }
        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String
            return resultObject(id: id, result: [
                "protocolVersion": requested ?? defaultProtocolVersion,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": serverName, "version": serverVersion],
                "instructions": "AVDB read-only movie catalog. Tools: search_movies, get_movie_detail, list_favorites, latest_movies, rankings. Magnet links are never returned, only counts.",
            ])
        case "ping":
            return resultObject(id: id, result: [:])
        case "tools/list":
            return resultObject(id: id, result: ["tools": MCPTools.definitions])
        case "tools/call":
            guard let name = params["name"] as? String else {
                return errorObject(id: id, code: -32602, message: "Missing tool name")
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            do {
                let text = try await MCPTools.call(name: name, arguments: arguments)
                return resultObject(id: id, result: [
                    "content": [["type": "text", "text": text]],
                    "isError": false,
                ])
            } catch let error as MCPToolError {
                return resultObject(id: id, result: [
                    "content": [["type": "text", "text": error.message]],
                    "isError": true,
                ])
            } catch {
                return resultObject(id: id, result: [
                    "content": [["type": "text", "text": "Tool failed: \(error.localizedDescription)"]],
                    "isError": true,
                ])
            }
        default:
            return errorObject(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private static func resultObject(id: Any?, result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result]
    }

    private static func errorObject(id: Any?, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id ?? NSNull(),
         "error": ["code": code, "message": message]]
    }

    private static func rpcError(id: Any?, code: Int, message: String) -> MCPHTTPResponse {
        jsonResponse(errorObject(id: id, code: code, message: message))
    }

    private static func jsonResponse(_ object: Any) -> MCPHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        return MCPHTTPResponse(status: 200, body: data)
    }
}

struct MCPToolError: Error {
    let message: String
}

// MARK: - Tools (read-only)

enum MCPTools {
    static var definitions: [[String: Any]] {
        [
            tool(name: "search_movies",
                 description: "Search movies by keyword or catalog number (e.g. SSIS-123). Requires the user to be logged in inside AVDB.",
                 properties: [
                    "query": ["type": "string", "description": "Keyword or catalog number"],
                    "page": ["type": "integer", "description": "Page number, default 1"],
                    "limit": ["type": "integer", "description": "Max results, default 20, max 50"],
                 ], required: ["query"]),
            tool(name: "get_movie_detail",
                 description: "Get full detail for one movie by AVDB id or catalog number. Magnet links are not returned, only the magnet count.",
                 properties: [
                    "id": ["type": "string", "description": "AVDB movie id"],
                    "number": ["type": "string", "description": "Catalog number, e.g. SSIS-123 (alternative to id)"],
                 ], required: []),
            tool(name: "list_favorites",
                 description: "List the logged-in user's favorites: want-to-watch, watched, collected lists, or collected actors.",
                 properties: [
                    "kind": ["type": "string", "enum": ["want_watch", "watched", "lists", "actors"],
                             "description": "Default want_watch"],
                    "page": ["type": "integer", "description": "Page number, default 1"],
                    "limit": ["type": "integer", "description": "Max results, default 24"],
                 ], required: []),
            tool(name: "latest_movies",
                 description: "Latest released movies.",
                 properties: [
                    "page": ["type": "integer", "description": "Page number, default 1"],
                    "limit": ["type": "integer", "description": "Max results, default 20, max 50"],
                    "type": ["type": "string", "description": "Catalog type: all, 0 censored, 1 uncensored, 2 western, 3 FC2"],
                 ], required: []),
            tool(name: "rankings",
                 description: "Movie rankings by catalog type and period. Requires login inside AVDB.",
                 properties: [
                    "type": ["type": "string", "description": "Catalog type: 0 censored, 1 uncensored, 2 western, 3 FC2. Default 0"],
                    "period": ["type": "string", "enum": ["daily", "weekly", "monthly"],
                               "description": "Default weekly"],
                    "page": ["type": "integer", "description": "Page number, default 1"],
                 ], required: []),
        ]
    }

    private static func tool(name: String, description: String,
                             properties: [String: Any], required: [String]) -> [String: Any] {
        [
            "name": name,
            "description": description,
            "inputSchema": [
                "type": "object",
                "properties": properties,
                "required": required,
            ],
            "annotations": ["readOnlyHint": true],
        ]
    }

    static func call(name: String, arguments: [String: Any]) async throws -> String {
        let sdk = JavDBSDK.shared
        switch name {
        case "search_movies":
            guard let query = arguments["query"] as? String, !query.isEmpty else {
                throw MCPToolError(message: "Missing required argument: query")
            }
            let movies = try await sdk.search(keyword: query,
                                              page: intArg(arguments, "page", 1),
                                              limit: intArg(arguments, "limit", 20))
            return jsonText(["query": query, "count": movies.count,
                             "movies": movies.map(movieSummary)])
        case "get_movie_detail":
            let movie = try await resolveDetail(arguments)
            return jsonText(movieDetail(movie))
        case "list_favorites":
            guard APIClient.shared.hasToken else {
                throw MCPToolError(message: "Not logged in inside AVDB. Open AVDB and log in first.")
            }
            let kind = arguments["kind"] as? String ?? "want_watch"
            let page = intArg(arguments, "page", 1)
            let limit = intArg(arguments, "limit", 24)
            switch kind {
            case "want_watch", "watched":
                let movies = try await sdk.reviewMovies(status: kind, page: page, limit: limit)
                return jsonText(["kind": kind, "count": movies.count,
                                 "movies": movies.map(movieSummary)])
            case "lists":
                let lists = try await sdk.collectedLists(page: page, limit: limit)
                return jsonText(["kind": kind, "count": lists.count, "lists": lists.map {
                    ["id": $0.id, "name": $0.displayName,
                     "movie_count": $0.movieCount ?? 0] as [String: Any]
                }])
            case "actors":
                let actors = try await sdk.collectedActors(page: page, limit: limit)
                return jsonText(["kind": kind, "count": actors.count, "actors": actors.map {
                    ["id": $0.id, "name": $0.name ?? ""] as [String: Any]
                }])
            default:
                throw MCPToolError(message: "Unknown kind: \(kind). Use want_watch, watched, lists, or actors.")
            }
        case "latest_movies":
            let movies = try await sdk.latestMovies(page: intArg(arguments, "page", 1),
                                                    limit: intArg(arguments, "limit", 20),
                                                    type: arguments["type"] as? String,
                                                    useToken: APIClient.shared.hasToken)
            return jsonText(["count": movies.count, "movies": movies.map(movieSummary)])
        case "rankings":
            let movies = try await sdk.rankings(type: arguments["type"] as? String ?? "0",
                                                period: arguments["period"] as? String ?? "weekly",
                                                page: intArg(arguments, "page", 1))
            return jsonText(["count": movies.count, "movies": movies.map(movieSummary)])
        default:
            throw MCPToolError(message: "Unknown tool: \(name)")
        }
    }

    private static func resolveDetail(_ arguments: [String: Any]) async throws -> Movie {
        let sdk = JavDBSDK.shared
        if let id = arguments["id"] as? String, !id.isEmpty {
            return try await sdk.movieDetail(id, catalogue: false)
        }
        if let number = arguments["number"] as? String, !number.isEmpty {
            let results = try await sdk.search(keyword: number, page: 1, limit: 20)
            let match = results.first { $0.number?.uppercased() == number.uppercased() } ?? results.first
            guard let match else {
                throw MCPToolError(message: "No movie found for number: \(number)")
            }
            return try await sdk.movieDetail(match.id, catalogue: false)
        }
        throw MCPToolError(message: "Provide either id or number.")
    }

    private static func intArg(_ arguments: [String: Any], _ key: String, _ fallback: Int) -> Int {
        if let value = arguments[key] as? Int { return max(1, value) }
        if let value = arguments[key] as? Double { return max(1, Int(value)) }
        if let value = arguments[key] as? String, let parsed = Int(value) { return max(1, parsed) }
        return fallback
    }

    private static func movieSummary(_ movie: Movie) -> [String: Any] {
        var dict: [String: Any] = [
            "id": movie.id,
            "number": movie.displayNumber,
            "title": movie.displayTitle,
        ]
        if let score = movie.score, score > 0 { dict["score"] = score }
        if let date = movie.releaseDate { dict["release_date"] = date }
        if let duration = movie.duration { dict["duration_minutes"] = duration }
        if let cover = movie.coverURL { dict["cover_url"] = cover }
        if let count = movie.magnetsCount { dict["magnets_count"] = count }
        if let names = movie.actorNames, !names.isEmpty { dict["actors"] = names }
        return dict
    }

    private static func movieDetail(_ movie: Movie) -> [String: Any] {
        var dict = movieSummary(movie)
        if let summary = movie.summary ?? movie.desc { dict["summary"] = summary }
        if let maker = movie.makerName { dict["maker"] = maker }
        if let director = movie.directorName { dict["director"] = director }
        if let series = movie.seriesName { dict["series"] = series }
        if let tags = movie.tags?.compactMap({ $0.name }), !tags.isEmpty { dict["tags"] = tags }
        let actorNames = movie.actors?.compactMap { $0.name } ?? movie.actorNames ?? []
        if !actorNames.isEmpty { dict["actors"] = actorNames }
        if let want = movie.wantWatchCount { dict["want_watch_count"] = want }
        if let watched = movie.watchedCount { dict["watched_count"] = watched }
        // Magnet links are intentionally not exposed over MCP; count only.
        dict["magnets_note"] = "Magnet links are not returned by AVDB MCP; magnets_count only."
        return dict
    }

    private static func jsonText(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object,
                                                     options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
