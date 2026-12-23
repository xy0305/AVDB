import Foundation
import Combine
import SwiftUI
import Security
import CryptoKit

// Build 351: on-device translation of movie plots and titles through the
// user's own xAI API key. The key is entered in 设置 → AI 翻译（自定义 API）, is
// stored only in the device keychain, and requests go from this device
// straight to api.x.ai — no other server, account token or request
// signature is involved, and nothing here touches the metadata APIs.
// Without a key the feature is invisible: the detail page simply never
// shows the translate button.
//
// The prompt assembly and the cache design follow the enrichment
// pipeline's translation spec (Amane): instruction + per-field note +
// a fixed "output only the translation" constraint; cache key =
// sha256(source text) + target language + field + sha256(system prompt),
// so editing the prompt invalidates old translations automatically and
// the same plot is never translated twice.

/// Device-only API key. Never logged, bundled, or echoed back into the field.
struct XAITranslationKeyStore: ExternalTokenStore {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.avdb.xai-translation",
         kSecAttrAccount as String: "api-key",
         kSecAttrSynchronizable as String: false]
    }
    func read() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw ExternalLibraryError.keychain(status)
        }
        return token
    }
    func write(_ token: String) throws {
        let attributes: [String: Any] = [kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ExternalLibraryError.keychain(status) }
    }
    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ExternalLibraryError.keychain(status) }
    }
}

// Build 377: custom API (OpenAI-compatible). The user may point AI
// translation at any OpenAI-compatible Chat Completions endpoint — xAI,
// another vendor, or a third-party relay (中转站) — with their own key,
// base URL, model and an "append /v1" switch. Defaults stay xAI so an
// existing xAI key keeps working unchanged. The key stays in the same
// keychain item used since Build 351 (service app.avdb.xai-translation,
// account api-key), so a key saved by an earlier build is read as-is.

/// Endpoint assembly, independent of storage so it can be reasoned about alone.
enum AITranslationEndpoint {
    static let defaultBaseURL = "https://api.x.ai"

    /// Accepts a pasted address; adds https:// when the scheme is missing.
    /// Returns nil when the result is not an http(s) URL with a host.
    static func normalizeBaseURL(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return defaultBaseURL }
        if !value.contains("://") { value = "https://" + value }
        while value.hasSuffix("/") { value = String(value.dropLast()) }
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = url.host, !host.isEmpty,
              url.query == nil, url.fragment == nil, !value.contains(" ") else { return nil }
        return value
    }

    /// append /v1 on: strip one trailing "/v1", then base + /v1/chat/completions.
    /// off: base is used verbatim, then + /chat/completions.
    /// A full ".../chat/completions" address is always used as entered.
    static func chatCompletionsURL(baseURL: String, appendV1: Bool) -> URL? {
        guard var base = normalizeBaseURL(baseURL) else { return nil }
        if base.lowercased().hasSuffix("/chat/completions") { return URL(string: base) }
        if appendV1 {
            if base.hasSuffix("/v1") { base = String(base.dropLast(3)) }
            while base.hasSuffix("/") { base = String(base.dropLast()) }
            return URL(string: base + "/v1/chat/completions")
        }
        return URL(string: base + "/chat/completions")
    }

    /// Build 377 model refresh: same base and /v1 rule as chat completions,
    /// ending in /models. A full ".../chat/completions" address becomes
    /// ".../models" on the same path.
    static func modelsURL(baseURL: String, appendV1: Bool) -> URL? {
        guard let base = normalizeBaseURL(baseURL) else { return nil }
        if base.lowercased().hasSuffix("/chat/completions") {
            return URL(string: String(base.dropLast("/chat/completions".count)) + "/models")
        }
        guard let chat = chatCompletionsURL(baseURL: baseURL, appendV1: appendV1)?.absoluteString,
              chat.hasSuffix("/chat/completions") else { return nil }
        return URL(string: String(chat.dropLast("/chat/completions".count)) + "/models")
    }
}

@MainActor final class XAISettings: ObservableObject {
    static let shared = XAISettings()
    static let defaultModel = "grok-4-1-fast-non-reasoning"
    static let defaultBaseURL = AITranslationEndpoint.defaultBaseURL
    private let store: ExternalTokenStore
    private let defaults: UserDefaults
    private let modelKey = "avdb.xai.model"
    private let baseURLKey = "avdb.aiTranslation.baseURL"
    private let appendV1Key = "avdb.aiTranslation.appendV1"
    private let modelListKey = "avdb.aiTranslation.modelList"
    private let modelListSourceKey = "avdb.aiTranslation.modelListSource"
    @Published private(set) var configured = false
    @Published private(set) var model: String
    @Published private(set) var baseURL: String
    @Published private(set) var appendV1: Bool
    /// Last successfully fetched model ids, and the models endpoint they came from.
    @Published private(set) var modelList: [String]
    @Published private(set) var modelListSource: String
    init(store: ExternalTokenStore = XAITranslationKeyStore(), defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        model = defaults.string(forKey: modelKey) ?? Self.defaultModel
        baseURL = defaults.string(forKey: baseURLKey) ?? Self.defaultBaseURL
        appendV1 = (defaults.object(forKey: appendV1Key) as? Bool) ?? true
        modelList = defaults.stringArray(forKey: modelListKey) ?? []
        modelListSource = defaults.string(forKey: modelListSourceKey) ?? ""
        configured = ((try? store.read()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
    func currentKey() -> String? {
        let value = ((try? store.read()) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }
    var endpointURL: URL? { AITranslationEndpoint.chatCompletionsURL(baseURL: baseURL, appendV1: appendV1) }
    /// Identity of the provider used for a translation, for the cache key.
    var providerIdentity: String { (endpointURL?.absoluteString ?? baseURL) + "|" + model }

    /// Empty key input keeps the stored key. Only the clear action deletes it.
    func save(replacementKey: String, model rawModel: String, baseURL rawBase: String, appendV1 newAppend: Bool) throws {
        let trimmed = replacementKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 4096, trimmed.utf8.allSatisfy({ (33...126).contains($0) }) else { throw ExternalLibraryError.invalidToken }
        guard let normalizedBase = AITranslationEndpoint.normalizeBaseURL(rawBase) else { throw AITranslationConfigError.invalidBaseURL }
        if !trimmed.isEmpty { try store.write(trimmed) }
        let newModel = rawModel.trimmingCharacters(in: .whitespacesAndNewlines)
        model = newModel.isEmpty ? Self.defaultModel : newModel
        baseURL = normalizedBase
        appendV1 = newAppend
        defaults.set(model, forKey: modelKey)
        defaults.set(baseURL, forKey: baseURLKey)
        defaults.set(appendV1, forKey: appendV1Key)
        configured = currentKey() != nil
    }
    func clear() throws {
        try store.clear()
        configured = false
    }
    /// Called only after a successful, non-empty refresh.
    func storeModelList(_ ids: [String], source: String) {
        modelList = ids
        modelListSource = source
        defaults.set(ids, forKey: modelListKey)
        defaults.set(source, forKey: modelListSourceKey)
    }
    /// Pick a listed model. Keeps the stored key untouched.
    func selectModel(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model = trimmed
        defaults.set(model, forKey: modelKey)
    }
}

enum AITranslationConfigError: LocalizedError {
    case invalidBaseURL
    var errorDescription: String? { "API 地址无效，请填写 http:// 或 https:// 开头的地址" }
}

struct XAISettingsView: View {
    @ObservedObject private var settings = XAISettings.shared
    @State private var key = ""
    @State private var model = ""
    @State private var baseURL = ""
    @State private var appendV1 = true
    @State private var status = ""
    @State private var testing = false
    @State private var refreshing = false
    @State private var modelListStatus = ""
    private var previewURL: String {
        AITranslationEndpoint.chatCompletionsURL(baseURL: baseURL, appendV1: appendV1)?.absoluteString ?? "地址无效"
    }
    var body: some View {
        Form {
            Section("自定义 API") {
                SecureField("API Key（不回显）", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("xai-api-key")
                TextField("API 地址，默认 https://api.x.ai", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .accessibilityIdentifier("ai-translation-base-url")
                Toggle("自动追加 /v1", isOn: $appendV1)
                    .accessibilityIdentifier("ai-translation-append-v1")
                TextField("模型", text: $model)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("xai-model")
                Button(refreshing ? "正在刷新模型…" : "刷新模型列表") { refreshModels() }
                    .disabled(refreshing)
                    .accessibilityIdentifier("ai-translation-refresh-models")
                if !settings.modelList.isEmpty {
                    NavigationLink {
                        AITranslationModelListView(current: model) { picked in
                            model = picked
                            settings.selectModel(picked)
                        }
                    } label: {
                        LabeledContent("从列表选择模型", value: "\(settings.modelList.count) 个")
                    }
                    .accessibilityIdentifier("ai-translation-model-list")
                }
                if !modelListStatus.isEmpty {
                    Text(modelListStatus).font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("ai-translation-model-list-status")
                }
                LabeledContent("请求地址") {
                    Text(previewURL).font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("ai-translation-endpoint")
                }
                Text(settings.configured ? "已设置（不显示内容）" : "未设置")
                    .accessibilityIdentifier("xai-configuration")
                Button("保存") {
                    do {
                        try settings.save(replacementKey: key, model: model, baseURL: baseURL, appendV1: appendV1)
                        key = ""
                        model = settings.model
                        baseURL = settings.baseURL
                        status = settings.configured ? "已保存到本机钥匙串" : "已保存地址和模型；未填写 Key，已保留原 Key"
                    } catch AITranslationConfigError.invalidBaseURL {
                        key = ""
                        status = "API 地址无效，请填写 http:// 或 https:// 开头的地址"
                    } catch {
                        key = ""
                        status = "保存失败，请检查 Key 格式或解锁设备后重试"
                    }
                }.accessibilityIdentifier("xai-save")
                Button(testing ? "测试中…" : "测试连接") {
                    testing = true
                    status = ""
                    Task {
                        do {
                            let reply = try await XAITranslationService.testConnection()
                            status = "连接成功：" + String(reply.prefix(40))
                        } catch {
                            status = "连接失败：" + error.localizedDescription
                        }
                        testing = false
                    }
                }
                .disabled(testing || !settings.configured)
                .accessibilityIdentifier("ai-translation-test")
                Button("清除 Key", role: .destructive) {
                    do { try settings.clear(); key = ""; status = "已清除本机 Key" }
                    catch { key = ""; status = "清除失败，请解锁设备后重试" }
                }.accessibilityIdentifier("xai-clear")
                if !status.isEmpty { Text(status).accessibilityIdentifier("xai-status") }
            }
            Section("说明") {
                Text("支持任何兼容 OpenAI Chat Completions 的服务，包括第三方中转站。默认地址 https://api.x.ai、默认模型 grok-4-1-fast-non-reasoning，之前填写的 xAI Key 会继续保留。")
                Text("「自动追加 /v1」开启时，只需填主机地址；地址末尾已有 /v1 也不会重复。服务商路径不是 /v1（例如 /api/paas/v4）时请关闭，地址会按原样使用，再接 /chat/completions。也可以直接填完整的 …/chat/completions 地址。")
                Text("Key 只存本机钥匙串，翻译请求由本机直连所填的 API 地址，并携带该 Key。不写入日志，不进入 IPA。留空保存不会清除已有 Key。")
                Text("未设置 Key 时翻译功能整体停用：详情页不显示「翻译成中文」按钮，也不会发出任何翻译请求。")
            }
        }
        .navigationTitle("AI 翻译（自定义 API）")
        .onAppear { model = settings.model; baseURL = settings.baseURL; appendV1 = settings.appendV1 }
        .onDisappear { key = "" }
        .task {
            // Build 377: refresh all available models automatically when the page opens.
            if !settings.configured && key.isEmpty { return }
            refreshModels()
        }
    }

    /// Uses the key typed in the field, otherwise the saved key, plus the
    /// address and /v1 switch as currently shown. Failure, an empty list or
    /// an unsupported response keeps the current model, the previous list
    /// and the saved key, and shows a short error.
    private func refreshModels() {
        guard !refreshing else { return }
        let typedKey = key
        let rawBase = baseURL
        let append = appendV1
        refreshing = true
        modelListStatus = ""
        Task {
            do {
                let ids = try await XAITranslationService.fetchModels(enteredKey: typedKey, baseURL: rawBase, appendV1: append)
                settings.storeModelList(ids, source: AITranslationEndpoint.modelsURL(baseURL: rawBase, appendV1: append)?.absoluteString ?? "")
                modelListStatus = "已获取 \(ids.count) 个模型"
            } catch {
                modelListStatus = "刷新模型失败：" + error.localizedDescription + "（保留当前模型和原列表）"
            }
            refreshing = false
        }
    }
}

/// Every model id returned by the last successful refresh. Tapping one selects it.
struct AITranslationModelListView: View {
    @ObservedObject private var settings = XAISettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let current: String
    let onPick: (String) -> Void
    private var shown: [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? settings.modelList : settings.modelList.filter { $0.localizedCaseInsensitiveContains(q) }
    }
    var body: some View {
        List(shown, id: \.self) { id in
            Button {
                onPick(id)
                dismiss()
            } label: {
                HStack {
                    Text(id).foregroundStyle(.primary)
                    Spacer()
                    if id == current { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
            }
        }
        .searchable(text: $query, prompt: "筛选模型")
        .navigationTitle("选择模型")
    }
}

enum AITranslationModelsError: LocalizedError {
    case http(Int), empty
    var errorDescription: String? {
        switch self {
        case .http(let code): return code == 404 || code == 405 ? "该服务不提供模型列表（HTTP \(code)），可手动填写模型" : "HTTP \(code)"
        case .empty: return "返回的模型列表为空"
        }
    }
}

enum XAITranslationError: LocalizedError {
    case notConfigured, empty, http(Int), schema
    var errorDescription: String? {
        switch self {
        case .notConfigured: return "未设置 xAI API Key"
        case .empty: return "翻译结果为空，请重试"
        case .http(let code): return "翻译失败（HTTP \(code)），请重试"
        case .schema: return "翻译响应格式无效，请重试"
        }
    }
}

/// Content-addressed translation cache in Caches: one JSON object keyed
/// by XAITranslationService.cacheKey. Pure cache — deleting the file
/// only costs re-translation.
final class XAITranslationCache {
    static let shared = XAITranslationCache()
    private let lock = NSLock()
    private var entries: [String: String]
    private static func fileURL() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("XAITranslation351/translations.json")
    }
    private init() {
        if let data = try? Data(contentsOf: Self.fileURL()),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            entries = decoded
        } else {
            entries = [:]
        }
    }
    func value(forKey key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return entries[key]
    }
    func store(_ value: String, forKey key: String) {
        lock.lock()
        entries[key] = value
        let snapshot = entries
        lock.unlock()
        let url = Self.fileURL()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

enum XAITranslationService {
    static let promptVersion = "amane351-v1"
    static let targetLanguage = "简体中文"

    /// Japanese text (contains kana) is what gets translated; text that
    /// is already Chinese (kanji only) or empty is left alone.
    static func needsTranslation(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains(Int($0.value)) }
    }

    static func systemPrompt(field: String) -> String {
        let note = field == "title"
            ? "翻译应简洁自然, 保留专有名词、番号与人名"
            : "完整通顺地翻译全部内容, 保留番号、人名与片假名术语"
        return "你是专业的影视元数据翻译. 将用户提供的文本翻译为\(targetLanguage). \(note) 只输出译文本身, 不要解释、不要引号、不要附加任何内容."
    }

    /// Build 377: the endpoint and model are part of the key, so switching
    /// provider or model never reuses a translation produced elsewhere.
    static func cacheKey(text: String, field: String, provider: String) -> String {
        sha256(text) + "|" + targetLanguage + "|" + field + "|" + sha256(systemPrompt(field: field)) + "|" + promptVersion + "|" + sha256(provider)
    }
    private static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// OpenAI-compatible replies carry a string; some relays return an
    /// array of {"type":"text","text":...} parts, which are joined.
    static func messageContent(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let parts = value as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    /// Sends one tiny saved-configuration request; never includes the key in errors.
    @MainActor
    static func testConnection() async throws -> String {
        guard let apiKey = XAISettings.shared.currentKey() else { throw XAITranslationError.notConfigured }
        guard let endpoint = XAISettings.shared.endpointURL else { throw AITranslationConfigError.invalidBaseURL }
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": XAISettings.shared.model,
            "messages": [["role": "user", "content": "Reply with OK."]]
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw XAITranslationError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = payload["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else { throw XAITranslationError.schema }
        return (messageContent(message["content"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// GET the OpenAI-compatible models endpoint. The key is sent only in the
    /// Authorization header and never logged or included in errors.
    @MainActor
    static func fetchModels(enteredKey: String, baseURL: String, appendV1: Bool) async throws -> [String] {
        let typed = enteredKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let apiKey = typed.isEmpty ? XAISettings.shared.currentKey() : typed else { throw XAITranslationError.notConfigured }
        guard let url = AITranslationEndpoint.modelsURL(baseURL: baseURL, appendV1: appendV1) else { throw AITranslationConfigError.invalidBaseURL }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw AITranslationModelsError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        let ids = parseModelIDs(data)
        guard !ids.isEmpty else { throw AITranslationModelsError.empty }
        return ids
    }

    /// {"data":[{"id":...}]} is the OpenAI shape; also accepts {"models":[...]},
    /// a bare array, and string entries. Duplicates removed, order kept.
    static func parseModelIDs(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var raw: [Any] = []
        if let array = json as? [Any] { raw = array }
        else if let object = json as? [String: Any] {
            raw = (object["data"] as? [Any]) ?? (object["models"] as? [Any]) ?? []
        }
        var seen = Set<String>()
        var ids: [String] = []
        for entry in raw {
            let id: String?
            if let s = entry as? String { id = s }
            else if let o = entry as? [String: Any] { id = (o["id"] as? String) ?? (o["name"] as? String) }
            else { id = nil }
            guard let value = id?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty, !seen.contains(value) else { continue }
            seen.insert(value)
            ids.append(value)
        }
        return ids
    }

    @MainActor
    static func translate(text: String, field: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw XAITranslationError.empty }
        let key = cacheKey(text: trimmed, field: field, provider: XAISettings.shared.providerIdentity)
        if let hit = XAITranslationCache.shared.value(forKey: key) { return hit }
        guard let apiKey = XAISettings.shared.currentKey() else { throw XAITranslationError.notConfigured }
        guard let endpoint = XAISettings.shared.endpointURL else { throw AITranslationConfigError.invalidBaseURL }
        var request = URLRequest(url: endpoint, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": XAISettings.shared.model,
            "temperature": 0.3,
            "messages": [
                ["role": "system", "content": systemPrompt(field: field)],
                ["role": "user", "content": trimmed]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw XAITranslationError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        guard let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = payload["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = messageContent(message["content"]) else { throw XAITranslationError.schema }
        var result = content
        if let start = result.range(of: "<think>"), let end = result.range(of: "</think>") {
            result.removeSubrange(start.lowerBound..<end.upperBound)
        }
        result = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw XAITranslationError.empty }
        XAITranslationCache.shared.store(result, forKey: key)
        return result
    }
}
