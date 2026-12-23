import Foundation
//
//  JSONFlex.swift
//  AVDB
//
//  兼容 JAVDB API 把同一字段返回成 String / Int / Double / Bool 的情况。
//

import Foundation

enum JSONFlex {
    static func string<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        if let s = try? c.decode(String.self, forKey: key) { return s }
        if let i = try? c.decode(Int.self, forKey: key) { return String(i) }
        if let d = try? c.decode(Double.self, forKey: key) {
            return d.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(d)) : String(d)
        }
        if let b = try? c.decode(Bool.self, forKey: key) { return b ? "true" : "false" }
        return nil
    }

    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        if let i = try? c.decode(Int.self, forKey: key) { return i }
        if let s = try? c.decode(String.self, forKey: key) { return Int(s) }
        if let d = try? c.decode(Double.self, forKey: key) { return Int(d) }
        return nil
    }

    static func double<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double? {
        if let d = try? c.decode(Double.self, forKey: key) { return d }
        if let i = try? c.decode(Int.self, forKey: key) { return Double(i) }
        if let s = try? c.decode(String.self, forKey: key) { return Double(s) }
        return nil
    }

    static func bool<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Bool? {
        if let b = try? c.decode(Bool.self, forKey: key) { return b }
        if let i = try? c.decode(Int.self, forKey: key) { return i != 0 }
        if let s = try? c.decode(String.self, forKey: key) {
            let t = s.lowercased()
            if ["1", "true", "yes"].contains(t) { return true }
            if ["0", "false", "no", ""].contains(t) { return false }
        }
        return nil
    }
}

public struct Actor: Decodable, Identifiable, Hashable {
    public let id: String
    public let name: String?
    public let otherName: String?
    /// Original API search identity; never a localized display label.
    public let keyword: String?
    public let avatarURL: String?
    public let coverURL: String?
    public private(set) var birthday: String?
    public let age: Int?
    public private(set) var height: Int?
    public private(set) var cup: String?
    public let bloodType: String?
    public let hobby: String?
    public let heightText: String?
    public let gender: Int?
    public let type: Int?
    public let videosCount: Int?
    public let nameZht: String?
    public let twitterID: String?
    public let instagramID: String?
    public private(set) var bust: String?
    public private(set) var waist: String?
    public private(set) var hips: String?
    public private(set) var birthplace: String?
    public let cons: String?
    /// Build 351: biography from the server enrichment feed (Wikipedia /
    /// Wikidata via the pipeline). The JavDB payload has no such field;
    /// when present it is decoded from a `bio` key, and the enrichment
    /// merge can also fill it.
    public private(set) var bio: String?
    /// Build 351: enrichment portrait (gfriends / Wikidata), ranked by
    /// ActorAvatarArtwork directly below the JavDB original avatar and
    /// above the JavBus chain. Never decoded from the JavDB payload.
    var enrichmentAvatarURL: String? = nil

    /// Build 351: fill-empty merge of a server enrichment feed entry
    /// (EnrichmentFeedClient); a field the native record already carries
    /// is never overwritten.
    func mergingEnrichment(_ enrichment: ActorEnrichment) -> Actor {
        var copy = self
        if birthday?.isEmpty != false, let value = enrichment.birthday, !value.isEmpty { copy.birthday = value }
        if height == nil, let value = enrichment.heightCM, value > 0 { copy.height = value }
        if cup?.isEmpty != false, let value = enrichment.cup, !value.isEmpty { copy.cup = value }
        if bust?.isEmpty != false, let value = enrichment.bust, !value.isEmpty { copy.bust = value }
        if waist?.isEmpty != false, let value = enrichment.waist, !value.isEmpty { copy.waist = value }
        if hips?.isEmpty != false, let value = enrichment.hip, !value.isEmpty { copy.hips = value }
        if birthplace?.isEmpty != false, let value = enrichment.birthplace, !value.isEmpty { copy.birthplace = value }
        if bio?.isEmpty != false, let value = enrichment.bio, !value.isEmpty { copy.bio = value }
        if let avatar = enrichment.avatarHires, !avatar.isEmpty { copy.enrichmentAvatarURL = avatar }
        return copy
    }

    public var displayName: String {
        if let z = nameZht, !z.isEmpty { return z }
        if let other = otherName, !other.isEmpty { return other }
        return name ?? id
    }

    enum CodingKeys: String, CodingKey {
        case id, name, keyword, age, height, cup, hobby, gender, type, birthday, cons, bio
        case otherName = "other_name"
        case avatarURL = "avatar_url"
        case coverURL = "cover_url"
        case bloodType = "blood_type"
        case heightText = "height_text"
        case videosCount = "videos_count"
        case nameZht = "name_zht"
        case twitterID = "twitter_id"
        case instagramID = "instagram_id"
        case bust, waist, hips, birthplace
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? ""
        name = try? c.decode(String.self, forKey: .name)
        otherName = try? c.decode(String.self, forKey: .otherName)
        keyword = try? c.decode(String.self, forKey: .keyword)
        avatarURL = try? c.decode(String.self, forKey: .avatarURL)
        coverURL = try? c.decode(String.self, forKey: .coverURL)
        birthday = JSONFlex.string(c, .birthday)
        age = JSONFlex.int(c, .age)
        height = JSONFlex.int(c, .height)
        cup = JSONFlex.string(c, .cup)
        bloodType = try? c.decode(String.self, forKey: .bloodType)
        hobby = try? c.decode(String.self, forKey: .hobby)
        heightText = try? c.decode(String.self, forKey: .heightText)
        gender = JSONFlex.int(c, .gender)
        type = JSONFlex.int(c, .type)
        videosCount = JSONFlex.int(c, .videosCount)
        nameZht = try? c.decode(String.self, forKey: .nameZht)
        twitterID = try? c.decode(String.self, forKey: .twitterID)
        instagramID = try? c.decode(String.self, forKey: .instagramID)
        bust = JSONFlex.string(c, .bust)
        waist = JSONFlex.string(c, .waist)
        hips = JSONFlex.string(c, .hips)
        birthplace = try? c.decode(String.self, forKey: .birthplace)
        cons = try? c.decode(String.self, forKey: .cons)
        bio = try? c.decode(String.self, forKey: .bio)
    }
}
import Foundation

// Compiled offline from actor-mapping.xml. Exact normalized lookup only.
// Conflicting aliases are omitted and never auto-assigned to either actor.
struct ActorAliasIndex: Decodable, Sendable {
    struct Actor: Decodable, Sendable {
        let id: String
        let canonical: String
        let display: String
        let aliases: [String]
    }
    struct Conflict: Decodable, Sendable {
        let alias: String
        let actors: [String]
    }
    let schema: Int
    let actors: [Actor]
    let conflicts: [Conflict]

    static func bundled(in bundle: Bundle = .main) -> ActorAliasIndex? {
        guard let url = bundle.url(forResource: "ActorAliasIndex", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(ActorAliasIndex.self, from: data),
              value.schema == 1 else { return nil }
        return value
    }
}

enum ActorNameNormalizer {
    static func orderedUnique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = key(trimmed)
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { return nil }
            return trimmed
        }
    }

    // NFKC + casefold + collapsed whitespace. No translation, romanization, or substring match.
    static func key(_ value: String) -> String {
        value.precomposedStringWithCompatibilityMapping
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

struct ActorAliasRecord: Hashable, Sendable {
    let id: String
    let canonical: String
    let display: String
    let aliases: [String]
}

// Bounded in-memory index. Lookup never guesses an unmapped same-name person.
struct ActorAliasCatalog: Sendable {
    let records: [ActorAliasRecord]
    private let byAlias: [String: String]
    let conflicts: [String: [String]]

    init(index: ActorAliasIndex) {
        var records: [ActorAliasRecord] = []
        var byAlias: [String: String] = [:]
        for actor in index.actors {
            let record = ActorAliasRecord(id: actor.id, canonical: actor.canonical, display: actor.display, aliases: actor.aliases)
            records.append(record)
            for alias in actor.aliases {
                let key = ActorNameNormalizer.key(alias)
                guard !key.isEmpty, byAlias[key] == nil else { continue }
                byAlias[key] = actor.id
            }
        }
        self.records = records
        self.byAlias = byAlias
        self.conflicts = Dictionary(uniqueKeysWithValues: index.conflicts.map {
            (ActorNameNormalizer.key($0.alias), $0.actors)
        })
    }

    /// Build 348: the bundled index never changes at runtime, so the
    /// catalog is built exactly once. Rebuilding it on every call meant
    /// re-reading and re-decoding the 922 KB / 8,115-record JSON and
    /// rebuilding every lookup table on the main actor — and
    /// JavBusActorService.names() is called for every actor cell's
    /// task identity on every body pass, which made actor grids
    /// （排行榜演員月榜 above all) stutter while scrolling.
    private static let cached = ActorAliasCatalog(index: ActorAliasIndex.bundled() ?? ActorAliasIndex(schema: 1, actors: [], conflicts: []))

    static func bundled() -> ActorAliasCatalog { cached }

    func record(id: String) -> ActorAliasRecord? { records.first { $0.id == id } }

    func lookup(_ names: [String]) -> ActorAliasRecord? {
        let keys = Set(names.map(ActorNameNormalizer.key).filter { !$0.isEmpty && conflicts[$0] == nil })
        guard !keys.isEmpty else { return nil }
        let ids = Set(keys.compactMap { byAlias[$0] })
        guard ids.count == 1, let id = ids.first else { return nil }
        return record(id: id)
    }

    func isConflict(_ name: String) -> Bool { conflicts[ActorNameNormalizer.key(name)] != nil }
}

// Display identity for external rankings. Source rank/order stays with the caller.
struct ExternalActorIdentity: Hashable, Sendable {
    let sourceName: String
    let canonical: String?
    let display: String
    let mapID: String?
    let queries: [String]
    var unified: Bool { mapID != nil }

    static func resolve(sourceName: String, aliases: [String], catalog: ActorAliasCatalog) -> ExternalActorIdentity {
        let visible = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let supplied = ([visible] + aliases).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let record = catalog.lookup(supplied) else {
            return ExternalActorIdentity(sourceName: visible, canonical: nil, display: visible.isEmpty ? (aliases.first ?? "") : visible, mapID: nil, queries: ActorNameNormalizer.orderedUnique(supplied))
        }
        let known = Set(record.aliases.map(ActorNameNormalizer.key))
        let priority = ([record.canonical] + supplied).filter { known.contains(ActorNameNormalizer.key($0)) }
        return ExternalActorIdentity(sourceName: visible, canonical: record.canonical, display: record.display, mapID: record.id, queries: ActorNameNormalizer.orderedUnique(priority + record.aliases))
    }
}

import Foundation

// Source identities are paths, NEVER JavDB IDs. No executable site code is evaluated.
enum JRPolicy {
    static let defaultDomain = "https://javranking.cc"
    static func domain(_ input: String) throws -> URL {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = raw.contains("://") ? raw : "https://" + raw
        guard var c = URLComponents(string: value), let host = c.host?.lowercased(),
              ["http", "https"].contains(c.scheme?.lowercased() ?? ""),
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              c.path.isEmpty || c.path == "/", c.port == nil,
              host.contains("."), !host.contains(":"), !host.contains(" "),
              host != "localhost", !host.hasSuffix(".local"),
              host.range(of: #"^[0-9.]+$"#, options: .regularExpression) == nil else {
            throw JRError.message("请输入 HTTPS 域名，不含路径、端口、账号、查询或片段。")
        }
        c.scheme = "https"; c.host = host; c.path = ""; return c.url!
    }
    static func sameHost(_ url: URL, base: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil, let h = url.host?.lowercased(), let b = base.host?.lowercased() else { return false }
        return h == b || h.hasSuffix("." + b)
    }
    static func route(_ href: String, relativeTo page: String, base: URL) -> String? {
        let raw = JRHTML.text(href)
        guard !raw.isEmpty, !raw.contains("#"), !raw.lowercased().hasPrefix("javascript:"),
              !raw.lowercased().hasPrefix("mailto:") else { return nil }
        guard var origin = URLComponents(string: page.hasPrefix("http") ? page : base.absoluteString + (page.hasPrefix("/") ? page : "/" + page)),
              let originURL = origin.url, sameHost(originURL, base: base) else { return nil }
        let url: URL
        if raw.hasPrefix("?") {
            // A query-only href replaces (never appends to) the current query.
            // Keep the directory path explicit rather than re-resolving it as a file.
            origin.percentEncodedQuery = String(raw.dropFirst())
            origin.fragment = nil
            guard let resolved = origin.url else { return nil }
            url = resolved
        } else {
            guard let resolved = URL(string: raw, relativeTo: originURL)?.absoluteURL else { return nil }
            url = resolved
        }
        guard sameHost(url, base: base), let components = URLComponents(url: url, resolvingAgainstBaseURL: true), components.fragment == nil else { return nil }
        let queryPart = components.percentEncodedQuery
        // URL.path on Darwin omits trailing directory slashes. Read the component
        // path so /zh-hans/ and pagination retain their canonical identities.
        let p = components.path
        guard p.hasPrefix("/zh-hans/"), !p.contains(".."), !p.hasSuffix(".md") else { return nil }
        let allowed = ["videos", "actors", "makers", "directors", "rankings", "explore", "pick", "most-awarded-videos", "most-awarded-actors", "most-awarded-male-actors", "search", "about", "help", "privacy", "terms", "feedback", "extension", "sponsor"]
        guard p == "/zh-hans/" || allowed.contains(p.split(separator: "/").dropFirst().first.map(String.init) ?? "") else { return nil }
        let path = p.hasSuffix("/") || p == "/" ? p : p + "/"
        guard let q = queryPart, !q.isEmpty else { return path }
        let items = q.split(separator: "&").map(String.init).filter { !$0.isEmpty }
        guard items.allSatisfy({ ["page", "q", "cat", "sort"].contains($0.split(separator: "=").first.map(String.init) ?? "") }) else { return nil }
        return path + "?" + items.joined(separator: "&")
    }
    static func image(_ value: String?, base: URL) -> String? {
        guard let value, let u = URL(string: value, relativeTo: base)?.absoluteURL,
              u.scheme == "https", u.user == nil, u.password == nil, u.port == nil else { return nil }
        let h = u.host?.lowercased() ?? ""
        // Observed public image hosts only. Third-party player sites are not image sources.
        let allowed = h == "jdbstatic.com" || h.hasSuffix(".jdbstatic.com")
            || h == "static.javranking.cc" || h == "javranking.cc"
        guard sameHost(u, base: base) || allowed else { return nil }
        return u.absoluteString
    }
    // Complete tokens only. FC2's optional PPV marker does not change its
    // article identity; digits stay byte-exact (no integer or substring matching).
    static func foldedCode(_ input: String) -> String {
        var value = input.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")).uppercased()
        for dash in ["‐", "‑", "‒", "–", "—", "−"] { value = value.replacingOccurrences(of: dash, with: "-") }
        return value
    }
    static func catalogueCode(_ input: String) -> String? {
        let value = foldedCode(input)
        return JRHTML.matches(#"^(FC2(?:[-_ ]?PPV)?[-_ ]?[0-9]+|[A-Z]{1,4}[0-9]{1,4}[-_ ][0-9]{2,10}|[0-9]{1,4}[A-Z]{2,12}[-_]?[0-9]{2,10}|[A-Z]{2,12}[-_]?[0-9]{2,10}|[0-9]{6}_[0-9]{3})(?=\s|$)"#, value).first?[1]
    }
    static func movieCode(number: String?, title: String?) -> String? {
        // A present number is authoritative: a conflicting title cannot override it.
        if let number, !number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return exactCode(number)
        }
        guard let title, let initial = catalogueCode(title.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return exactCode(initial)
    }
    static func exactCode(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = foldedCode(value)
        if let digits = JRHTML.matches(#"^FC2(?:[-_ ]?PPV)?[-_ ]?([0-9]+)$"#, folded).first?[1] {
            return "FC2PPV" + digits
        }
        // Keep the studio/serial boundary when both contain digits. Removing
        // it would collide R18-292 with R1-8292 in exact caches and API matching.
        if let m = JRHTML.matches(#"^([A-Z]{1,4}[0-9]{1,4})[-_ ]([0-9]{2,10})$"#, folded).first {
            return m[1] + "-" + m[2]
        }
        guard !JRHTML.matches(#"^(?:[A-Z]{1,4}[0-9]{1,4}[-_ ][0-9]{2,10}|[0-9]{1,4}[A-Z]{2,12}[-_ ]?[0-9]{2,10}|[A-Z]{2,12}[-_ ]?[0-9]{2,10}|[0-9]{6}_[0-9]{3})$"#, folded).isEmpty else { return nil }
        return normalizedCode(folded)
    }
    static func normalizedCode(_ code: String) -> String {
        code.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .uppercased().filter { $0.isLetter || $0.isNumber }
    }
}
enum JRError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let s) = self { return s }; return nil }
}
struct JRLink: Identifiable, Hashable {
    let path: String; let title: String
    var id: String { path }
}
struct JRVideo: Identifiable, Hashable {
    let path: String
    var code: String = ""
    var title: String = ""
    var image: String?
    var subtitle: String = ""
    var date: String = ""
    var score: Double = 0
    var categories: [Int] = []
    var rank: Int? = nil
    var id: String { "javranking:" + path }
}
struct JRPage {
    var title = "JAV Ranking"
    var videos: [JRVideo] = []
    var links: [JRLink] = []
    var detail: JRVideo?
    var metadata: [String] = []
    var paragraphs: [String] = []
    var images: [String] = []
    var magnets: [String] = []
    var next: String?
}
struct JRCategory: Identifiable {
    let id: Int; let name: String; let aliases: [String]
}
struct JRIndex {
    var videos: [JRVideo] = []
    var categories: [JRCategory] = []
    var entities: [JRLink] = []
    var aliases: [String: String] = [:]
    // The public explore HTML is a static first-page shell even for ?page=2.
    // Its published filter index is the data source for native pagination.
    func explorePage(number: Int) throws -> JRPage {
        let size = 20
        guard number > 0, number <= max(1, (videos.count + size - 1) / size) else {
            throw JRError.message("片库页码超出公开索引范围")
        }
        let start = (number - 1) * size
        var page = JRPage()
        page.title = "片库探索 · 第 \(number) 页"
        page.videos = Array(videos.dropFirst(start).prefix(size))
        page.links = [JRLink(path: "/zh-hans/rankings/", title: "全部排行榜")]
        if start + size < videos.count { page.next = "/zh-hans/explore/?page=\(number + 1)" }
        return page
    }
    static func parse(_ data: Data, base: URL) throws -> JRIndex {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["videos"] as? [[String: Any]] else { throw JRError.message("站点索引格式已改变") }
        var result = JRIndex(); var seen = Set<String>()
        for (offset, r) in rows.enumerated() {
            if offset % 128 == 0 { try Task.checkCancellation() }
            guard let n = r["videoId"] as? Int, n > 0 else { continue }
            let path = "/zh-hans/videos/\(n)/"
            guard seen.insert(path).inserted else { continue }
            result.videos.append(JRVideo(path: path, code: r["code"] as? String ?? "", title: r["title"] as? String ?? "未提供标题", image: JRPolicy.image(r["coverUrl"] as? String, base: base), subtitle: (r["actorLinks"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " · "), date: r["releaseDate"] as? String ?? "", score: (r["score"] as? NSNumber)?.doubleValue ?? 0, categories: r["categoryIds"] as? [Int] ?? []))
        }
        for r in root["categories"] as? [[String: Any]] ?? [] {
            if let id = r["id"] as? Int, let name = r["name"] as? String { result.categories.append(JRCategory(id: id, name: name, aliases: r["aliases"] as? [String] ?? [])) }
        }
        for r in root["entities"] as? [[String: Any]] ?? [] {
            guard let kind = r["kind"] as? String, ["actor", "maker", "director"].contains(kind), let slug = r["slug"] as? String, let name = r["name"] as? String,
                  slug.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { continue }
            let path = "/zh-hans/\(kind)s/\(slug)/"
            result.entities.append(JRLink(path: path, title: name))
            result.aliases[path] = ([name] + (r["aliases"] as? [String] ?? [])).joined(separator: " ")
        }
        return result
    }
}

// Small inert HTML tree: handles quoted attributes and void tags, strips scripts/styles.
// Only known metadata/card selectors are consumed; there is no browser or JS runtime.
final class JRNode {
    let tag: String; let attrs: [String: String]
    var children: [JRNode] = []; var raw = ""
    init(_ tag: String, _ attrs: [String: String] = [:]) { self.tag = tag; self.attrs = attrs }
    private var cachedText: String?
    var text: String {
        if let cachedText { return cachedText }
        let value = JRHTML.text(raw + children.map(\.text).joined(separator: " "))
        cachedText = value
        return value
    }
    func all(_ predicate: (JRNode) -> Bool) -> [JRNode] {
        var found: [JRNode] = []
        var pending = Array(children.reversed())
        while let node = pending.popLast() {
            if predicate(node) { found.append(node) }
            pending.append(contentsOf: node.children.reversed())
        }
        return found
    }
    func has(_ name: String) -> Bool { attrs[name] != nil }
    func cls(_ value: String) -> Bool { (attrs["class"] ?? "").split(separator: " ").contains(Substring(value)) }
}
enum JRHTML {
    private static let expressions = NSCache<NSString, NSRegularExpression>()
    static func matches(_ pattern: String, _ s: String) -> [[String]] {
        let key = pattern as NSString
        let re: NSRegularExpression
        if let cached = expressions.object(forKey: key) { re = cached }
        else {
            guard let compiled = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
            expressions.countLimit = 32
            expressions.setObject(compiled, forKey: key)
            re = compiled
        }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }
    private static let whitespace = try! NSRegularExpression(pattern: #"\s+"#)
    private static let numericEntity = try! NSRegularExpression(pattern: #"&#(x[0-9a-f]+|[0-9]+);"#, options: .caseInsensitive)
    static func text(_ input: String) -> String {
        var s = input
        if s.contains("&") {
            for (a,b) in [("&amp;","&"),("&quot;","\""),("&#39;","'"),("&apos;","'"),("&lt;","<"),("&gt;",">"),("&nbsp;"," ")] { s = s.replacingOccurrences(of: a, with: b) }
            let ns = s as NSString
            let output = NSMutableString(string: s)
            // Reverse range replacement is bounded, unlike rescanning the whole
            // string for every numeric entity (including duplicate entities).
            for m in numericEntity.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
                let value = ns.substring(with: m.range(at: 1))
                let hex = value.lowercased().hasPrefix("x")
                if let n = UInt32(hex ? String(value.dropFirst()) : value, radix: hex ? 16 : 10), let scalar = UnicodeScalar(n) {
                    output.replaceCharacters(in: m.range, with: String(scalar))
                }
            }
            s = output as String
        }
        return whitespace.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static let inertBlocks = try! NSRegularExpression(pattern: #"<(script|style|template)\b[^>]*>.*?</\1\s*>|<!--.*?-->"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
    static func tree(_ html: String) throws -> JRNode {
        let inert = inertBlocks.stringByReplacingMatches(in: html, range: NSRange(location: 0, length: (html as NSString).length), withTemplate: "")
        let root = JRNode("root"); var stack = [root]
        let void: Set<String> = ["img","input","meta","link","br","hr","source","wbr","area","embed"]
        var tokenCount = 0
        for token in tokens(inert) {
            tokenCount += 1
            if tokenCount % 1024 == 0 { try Task.checkCancellation() }
            guard tokenCount <= 500_000, stack.count <= 128 else { throw JRError.message("页面结构超出安全解析限制，请在来源浏览器查看完整内容") }
            let t = token
            if t.hasPrefix("</") {
                let name = t.dropFirst(2).prefix { $0.isLetter || $0.isNumber }.lowercased()
                if let idx = stack.lastIndex(where: { $0.tag == name }), idx > 0 { stack.removeSubrange(idx...) }
            } else if t.hasPrefix("<") {
                guard let name = matches(#"^<([a-z][a-z0-9-]*)"#,t).first?[1] else { continue }
                var attrs: [String:String] = [:]
                for m in matches(#"\s([a-z_:][a-z0-9_:.-]*)(?:\s*=\s*(?:\"([^\"]*)\"|'([^']*)'|([^\s>]+)))?"#,t) { attrs[m[1].lowercased()] = text(m[2].isEmpty ? (m[3].isEmpty ? m[4] : m[3]) : m[2]) }
                let n = JRNode(name.lowercased(), attrs); stack.last!.children.append(n)
                if !void.contains(n.tag) && !t.hasSuffix("/>") { stack.append(n) }
            } else { let n = JRNode("text"); n.raw = t; stack.last!.children.append(n) }
        }
        return root
    }
    // Quote-aware split. A tag regex stops at the first unquoted '>' inside a real attribute.
    static func tokens(_ html: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inTag = false
        var quote: Character?
        for ch in html {
            if inTag {
                current.append(ch)
                if let q = quote {
                    if ch == q { quote = nil }
                } else if ch == "\"" || ch == "'" {
                    quote = ch
                } else if ch == ">" {
                    result.append(current)
                    current = ""
                    inTag = false
                }
            } else if ch == "<" {
                if !current.isEmpty { result.append(current); current = "" }
                current = "<"
                inTag = true
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
    // A list-only, explicitly provisional first screen. Full parsing still runs
    // and replaces it; detail metadata/comments are never truncated here.
    static func firstCards(_ html: String, path: String, base: URL) throws -> JRPage? {
        guard !path.contains("/videos/"), html.utf8.count > 256_000,
              let start = html.range(of: "<main", options: .caseInsensitive) else { return nil }
        var cursor = start.lowerBound
        var end: String.Index?
        for _ in 0..<13 { // include the site's optional sponsor article
            guard let close = html.range(of: "</article>", options: .caseInsensitive, range: cursor..<html.endIndex) else { break }
            end = close.upperBound; cursor = close.upperBound
        }
        guard let end, html.distance(from: start.lowerBound, to: end) < 160_000 else { return nil }
        let page = try parse(String(html[start.lowerBound..<end]) + "</main>", path: path, base: base)
        return page.videos.isEmpty ? nil : page
    }
    static func parse(_ html: String, path: String, base: URL) throws -> JRPage {
        guard html.utf8.count <= 12 * 1024 * 1024 else { throw JRError.message("公开页面超出安全大小限制") }
        let root = try tree(html); var page = JRPage()
        guard let main = root.all({ $0.tag == "main" }).first else { throw JRError.message("站点未返回公开内容，可能受到访问限制。请稍后重试。") }
        page.title = main.all { $0.tag == "h1" }.first?.text ?? "JAV Ranking"
        var seen = Set<String>()
        for node in main.all({ $0.has("data-video-card") || $0.cls("video-card") }) {
            guard let a = node.all({ $0.has("data-video-card-title") }).first,
                  let href = a.attrs["href"], let route = JRPolicy.route(href, relativeTo: path, base: base), route.contains("/videos/"), seen.insert(route).inserted else { continue }
            page.videos.append(JRVideo(path: route, code: node.all { $0.has("data-video-card-code") }.first?.text ?? "", title: a.text, image: JRPolicy.image(node.all { $0.tag == "img" }.first?.attrs["src"], base: base), subtitle: node.all { $0.has("data-video-card-actors") }.first?.text ?? "", rank: node.all { $0.cls("video-card__rank") }.first.flatMap { Int($0.text) }))
        }
        var linkSeen = Set<String>()
        // Public site navigation lives in header/footer, outside <main>.
        // The same route policy excludes account, external and executable links.
        for a in root.all({ $0.tag == "a" }) {
            guard let href = a.attrs["href"], let route = JRPolicy.route(href, relativeTo: path, base: base), !route.contains("/videos/"), route != path else { continue }
            let title = a.text.isEmpty ? (a.attrs["aria-label"] ?? route) : a.text
            // Numeric pagination and the Next button share a URL. Inspect every
            // pagination anchor before deduplicating ordinary navigation links.
            if route.contains("page=") {
                let label = title + (a.attrs["aria-label"] ?? "")
                if a.attrs["rel"] == "next" || label.contains("下一") { page.next = route }
                continue
            }
            guard linkSeen.insert(route).inserted else { continue }
            page.links.append(JRLink(path: route, title: title))
        }
        for m in matches(#"<script[^>]*type=[\"']application/ld\+json[\"'][^>]*>(.*?)</script>"#,html) {
            guard let data = m[1].data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: data) as? [String:Any] else { continue }
            if j["@type"] as? String == "Movie" {
                page.detail = JRVideo(path: path, code: j["alternateName"] as? String ?? "", title: j["name"] as? String ?? page.title, image: JRPolicy.image(j["image"] as? String, base: base), date: j["datePublished"] as? String ?? "")
                page.metadata = [j["datePublished"] as? String, j["duration"] as? String].compactMap { $0 }
                if let actors = j["actor"] as? [[String:Any]] { page.metadata.append(actors.compactMap { $0["name"] as? String }.joined(separator: " · ")) }
            }
            if j["@type"] as? String == "ItemList", let entries = j["itemListElement"] as? [[String:Any]] {
                var ranked: [JRVideo] = []
                var rankedPaths = Set<String>()
                for entry in entries {
                    guard let href = entry["url"] as? String,
                          let route = JRPolicy.route(href, relativeTo: path, base: base), route.contains("/videos/"),
                          let title = entry["name"] as? String, rankedPaths.insert(route).inserted else { continue }
                    let card = page.videos.first { $0.path == route }
                    ranked.append(JRVideo(path: route, code: JRPolicy.catalogueCode(title) ?? card?.code ?? "", title: title,
                                          image: card?.image, subtitle: card?.subtitle ?? "", rank: entry["position"] as? Int))
                }
                if !ranked.isEmpty {
                    page.videos = ranked + page.videos.filter { !rankedPaths.contains($0.path) }
                }
                let links = entries.compactMap { r -> JRLink? in
                    guard let u = r["url"] as? String, let p = JRPolicy.route(u, relativeTo: path, base: base), !p.contains("/videos/"), let title = r["name"] as? String else { return nil }; return JRLink(path: p, title: title)
                }
                if !links.isEmpty { page.links = links + page.links.filter { a in !links.contains(where: { $0.path == a.path }) } }
            }
        }
        if path.contains("/videos/") {
            page.paragraphs = main.all { $0.tag == "blockquote" || $0.cls("review-card") || $0.cls("review-list") }.map(\.text).filter { !$0.isEmpty }
            page.magnets = Array(Set(main.all { $0.tag == "a" }.compactMap { $0.attrs["href"] }.filter { $0.hasPrefix("magnet:?xt=urn:btih:") })).sorted()
            page.images = Array(Set(main.all { $0.tag == "img" }.compactMap { JRPolicy.image($0.attrs["src"], base: base) })).sorted()
            page.metadata += main.all { $0.tag == "dd" || $0.cls("facts-panel__row") }.map(\.text).filter { !$0.isEmpty }
        } else if page.videos.isEmpty && page.links.isEmpty || ["about","help","privacy","terms","feedback","extension","sponsor"].contains(path.split(separator: "/").dropFirst().first.map(String.init) ?? "") {
            page.paragraphs = main.all { ["h2","h3","p","li"].contains($0.tag) }.map(\.text).filter { !$0.isEmpty && $0.count < 3000 }
        }
        return page
    }
}


import Foundation

/// Independent parser of public JavBus detail markup; no GPL implementation copied.
/// Evidence: z291173301/MDCx e037880e0add4433bcf0ab8c926b836ec04801f1
/// mdcx/crawlers/javbus.py getWebNumber/getCover; public live details 2026-10-19.
/// Deliberately supports only the evidenced first-party /pics/cover/ main jacket.
/// No guessed CID, thumbnail rewrite, search fallback, third-party CDN or cookies.
enum JavBusPoster {
    static func number(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard s.range(of: #"^[A-Z]{2,12}-[0-9]{2,5}$"#, options: .regularExpression) != nil,
              let digits = s.split(separator: "-").last, let n = Int(digits), n > 0 else { return nil }
        // Keep complete prefix AND digit string; no FC2, suffix, padding or alias guess.
        return s
    }
    static func clean(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "www.javbus.com" && url.user == nil
            && url.password == nil && url.port == nil && url.query == nil && url.fragment == nil
            && !url.absoluteString.contains("%")
    }
    static func page(number raw: String) -> URL? {
        number(raw).flatMap { URL(string: "https://www.javbus.com/" + $0) }
    }
    static func allowedPage(_ url: URL, number raw: String) -> Bool {
        guard let n = number(raw), clean(url) else { return false }
        return url.path == "/" + n
    }
    static func allowedImage(_ url: URL) -> Bool {
        clean(url) && url.path.range(of: #"^/pics/cover/[A-Za-z0-9]{1,40}_b\.jpg$"#, options: .regularExpression) != nil
    }
    static func images(html: String, number raw: String, finalURL: URL) throws -> [String] {
        guard html.utf8.count <= 768 * 1024, let wanted = number(raw), allowedPage(finalURL, number: wanted) else { return [] }
        let lower = html.lowercased()
        for marker in ["age verification", "id=\"ageverify\"", "driver-verify", "cf-chl-", "challenge-platform", "captcha", "just a moment"] {
            if lower.contains(marker) { return [] }
        }
        let tree = try JRHTML.tree(html)
        let movies = tree.all { $0.tag == "div" && $0.cls("movie") }
        guard movies.count == 1 else { return [] }
        let movie = movies[0]
        let infos = movie.all { $0.tag == "div" && $0.cls("info") }
        guard infos.count == 1 else { return [] }
        var identities: [String] = []
        for p in infos[0].all({ $0.tag == "p" }) {
            try Task.checkCancellation()
            let spans = p.children.filter { $0.tag == "span" }
            guard let header = spans.first, header.cls("header"),
                  ["識別碼:", "识别码:"].contains(header.text.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
            guard spans.count == 2, let n = number(spans[1].text) else { return [] }
            identities.append(n)
        }
        guard identities == [wanted] else { return [] }
        let mains = movie.all { $0.tag == "a" && $0.cls("bigImage") }
        guard mains.count == 1, let href = mains[0].attrs["href"],
              let url = URL(string: href, relativeTo: finalURL)?.absoluteURL,
              allowedImage(url) else { return [] }
        return [url.absoluteString] // href, never an img src or gallery sample.
    }
}


@MainActor enum JavDBConstants { static let baseURL = "https://example.invalid" }
@MainActor final class APIClient { static let shared = APIClient(); var token: String? = "fixture-account-a" }
@MainActor enum ActorAvatarFallback {
 struct Result { let url: String? }
 static func existing(_ actor: Actor) -> String? { [actor.avatarURL,actor.coverURL].compactMap { $0 }.first { !$0.isEmpty } }
 static func resetCache() {}
 static func resolveMissing(actor:Actor,names:[String],existingFailed:Bool) async -> Result { Result(url:nil) }
}

import Foundation

/// Independent public-markup implementation; no ActorArchives code or DLL is loaded.
enum JavBusActorParser {
    struct Entry: Sendable, Equatable { let name: String; let actorURL: String; let imageURL: String }
    static func allowedImage(_ url: URL) -> Bool {
        JavBusPoster.clean(url) && url.path.range(of: #"^/pics/actress/[A-Za-z0-9]{1,40}_a\.(jpg|png)$"#, options: .regularExpression) != nil
    }
    static func entries(html: String, number: String, finalURL: URL) throws -> [Entry] {
        try Task.checkCancellation()
        guard html.utf8.count <= 768 * 1024, let wanted = JavBusPoster.number(number),
              JavBusPoster.allowedPage(finalURL, number: wanted) else { return [] }
        let lower = html.lowercased()
        guard !["cf-chl-", "challenge-platform", "captcha", "just a moment", "age verification", "driver-verify"].contains(where: lower.contains) else { return [] }
        let tree = try JRHTML.tree(html)
        // Real pages also label the magnet-submit form and magnet table as `movie`.
        // Ignore only these evidenced, identity-free auxiliary containers; an unknown
        // extra movie or any auxiliary carrying info/actor identity remains ambiguous.
        let movies = tree.all { $0.tag == "div" && $0.cls("movie") }.filter { node in
            let auxiliary = node.attrs["id"] == "mag-submit" || node.children.contains { $0.tag == "table" && $0.attrs["id"] == "magnet-table" }
            let identity = node.all { ($0.tag == "div" && $0.cls("info")) || ($0.tag == "a" && $0.cls("avatar-box")) || ($0.tag == "span" && $0.cls("header")) }
            return !auxiliary || !identity.isEmpty
        }
        guard movies.count == 1 else { return [] }
        let infos = movies[0].all { $0.tag == "div" && $0.cls("info") }
        guard infos.count == 1 else { return [] }
        var numbers: [String] = []
        for p in infos[0].all({ $0.tag == "p" }) {
            let spans = p.children.filter { $0.tag == "span" }
            guard let header = spans.first, header.cls("header"),
                  ["識別碼:", "识别码:"].contains(header.text) else { continue }
            guard spans.count == 2, let n = JavBusPoster.number(spans[1].text) else { return [] }
            numbers.append(n)
        }
        guard numbers == [wanted] else { return [] }
        var entries: [Entry] = []
        for node in tree.all({ $0.tag == "a" && $0.cls("avatar-box") }) {
            try Task.checkCancellation()
            guard let href = node.attrs["href"], let actor = URL(string: href, relativeTo: finalURL)?.absoluteURL,
                  JavBusPoster.clean(actor), actor.path.range(of: #"^/star/[A-Za-z0-9]{1,40}$"#, options: .regularExpression) != nil else { continue }
            let images = node.all { $0.tag == "img" }
            let labels = node.all { $0.tag == "span" }.map(\.text).filter { !$0.isEmpty }
            guard images.count == 1, labels.count == 1, let src = images[0].attrs["src"],
                  let url = URL(string: src, relativeTo: finalURL)?.absoluteURL, allowedImage(url),
                  !["nowprinting", "noimage", "no_image", "unknown", "placeholder"].contains(where: url.path.lowercased().contains) else { continue }
            let name = labels[0]
            if let title = images[0].attrs["title"], ActorNameNormalizer.key(title) != ActorNameNormalizer.key(name) { continue }
            let entry = Entry(name: name, actorURL: actor.absoluteString, imageURL: url.absoluteString)
            if !entries.contains(entry) { entries.append(entry) }
        }
        return entries
    }
    static func select(_ entries: [Entry], names: [String]) -> String? {
        let wanted = Set(names.map(ActorNameNormalizer.key).filter { !$0.isEmpty })
        let hits = entries.filter { wanted.contains(ActorNameNormalizer.key($0.name)) }
        // Even identical names belonging to two star IDs are ambiguous, never first-image wins.
        guard Set(hits.map(\.actorURL)).count == 1, Set(hits.map(\.imageURL)).count == 1 else { return nil }
        return hits.first?.imageURL
    }
}

enum ActorAvatarRedirectPolicy {
    static func permits(from: URL, to: URL, hops: Int) -> Bool {
        guard hops < 3, JavBusPoster.clean(from), JavBusPoster.clean(to), from.path == to.path else { return false }
        return JavBusActorParser.allowedImage(to) || JavBusPoster.number(String(to.path.dropFirst())).map { JavBusPoster.allowedPage(to, number: $0) } == true
    }
}
/// One public, credential-free header policy for both stages and redirect reconstruction.
enum JavBusActorRequests {
    static let version = "public-headers253"
    static let userAgent = "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36"
    static let language = "zh-CN,zh;q=0.9,en;q=0.7"
    static let pageAccept = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
    static let imageAccept = "image/avif,image/webp,image/*,*/*;q=0.8"
    static func validSource(_ url: URL) -> Bool {
        guard let n = JavBusPoster.number(String(url.path.dropFirst())) else { return false }
        return JavBusPoster.allowedPage(url, number: n)
    }
    static func request(_ url: URL, sourceURL: URL? = nil) -> URLRequest? {
        let image = JavBusActorParser.allowedImage(url)
        guard image ? sourceURL.map(validSource) == true : validSource(url) && sourceURL == nil else { return nil }
        var result = URLRequest(url: url)
        result.httpShouldHandleCookies = false
        result.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        result.setValue(language, forHTTPHeaderField: "Accept-Language")
        result.setValue(image ? imageAccept : pageAccept, forHTTPHeaderField: "Accept")
        if image { result.setValue(sourceURL!.absoluteString, forHTTPHeaderField: "Referer") }
        return result
    }
    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = 8; config.timeoutIntervalForResource = 10
        return config
    }
    static func redirected(from: URL, to: URL, hops: Int, sourceURL: URL?) -> URLRequest? {
        guard from.host?.lowercased() == to.host?.lowercased(), ActorAvatarRedirectPolicy.permits(from: from, to: to, hops: hops) else { return nil }
        return request(to, sourceURL: sourceURL)
    }
}
private final class JavBusActorRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private var hops = 0
    private let sourceURL: URL?
    init(sourceURL: URL? = nil) { self.sourceURL = sourceURL }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let from = response.url, let to = request.url,
              let clean = JavBusActorRequests.redirected(from: from, to: to, hops: hops, sourceURL: sourceURL) else { completionHandler(nil); return }
        hops += 1
        completionHandler(clean)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}

/// Shared, bounded, cancellable page cache. Policy-versioned scope isolates old failures.
/// No account token/cookie is sent to JavBus.
@MainActor enum JavBusActorService {
    struct Page: Sendable {
        let entries: [JavBusActorParser.Entry]; let status: Int
        var sourceURL: URL? = nil
    }
    struct Artwork: Sendable { let imageURL: URL; let sourceURL: URL }
    private static var sources: [String: URL] = [:]
    static func lookupArtwork(actor: Actor, numbers: [String], existingFailed: Bool = false) async throws -> Artwork? {
        guard let hit = try await lookup(actor: actor, numbers: numbers, existingFailed: existingFailed),
              let image = URL(string: hit), let source = sources[hit] else { return nil }
        return Artwork(imageURL: image, sourceURL: source)
    }
    typealias Fetch = @MainActor (String) async throws -> Page
    private struct Cached { let page: Page; let expiry: Date }
    private static var cache: [String: Cached] = [:]
    private static var busy = Set<String>()
    private static var active = 0
    private static var epoch = 0
    private static var scope = ""
    private static var works: [String: [String]] = [:]
    static var currentScope: String { JavBusActorRequests.version + "|" + JavDBConstants.baseURL + "|" + (APIClient.shared.token ?? "anonymous") }
    static func reset() { epoch += 1; cache.removeAll(); works.removeAll(); imageCache.removeAll(); sources.removeAll() }
    static func synchronize() {
        if scope != currentScope { reset(); scope = currentScope }
    }
    static let maxWorks = 6
    static func remember(actorID: String, numbers: [String]) {
        synchronize()
        let values = ActorNameNormalizer.orderedUnique(numbers.compactMap(JavBusPoster.number))
        if !values.isEmpty, works[actorID] != Array(values.prefix(maxWorks)) {
            works[actorID] = Array(values.prefix(maxWorks))
            NotificationCenter.default.post(name: Notification.Name("avdb.actor.worksChanged"), object: actorID)
        }
        if works.count > 240 { works.removeAll(); works[actorID] = Array(values.prefix(maxWorks)) }
    }
    static func knownNumbers(actorID: String) -> [String] { synchronize(); return works[actorID] ?? [] }
    static func names(_ actor: Actor) -> [String] {
        let source = [actor.name, actor.otherName, actor.keyword, actor.nameZht].compactMap { $0 }
            .flatMap { $0.components(separatedBy: CharacterSet(charactersIn: ",，、;；|/／\n")) }
        let catalog = ActorAliasCatalog.bundled()
        let mapped = catalog.lookup(source)
        let aliases = (mapped.map { [$0.canonical] + $0.aliases } ?? []).filter { !catalog.isConflict($0) }
        return ActorNameNormalizer.orderedUnique(source + aliases)
    }
    static func lookup(actor: Actor, numbers: [String], existingFailed: Bool = false, budget: TimeInterval = 25, fetch: Fetch? = nil) async throws -> String? {
        guard existingFailed || ActorAvatarFallback.existing(actor) == nil else { return nil }
        synchronize(); let generation = epoch, startingScope = currentScope
        let candidates = Array(ActorNameNormalizer.orderedUnique(numbers.compactMap(JavBusPoster.number)).prefix(maxWorks))
        let deadline = Date().addingTimeInterval(min(25, max(0, budget)))
        for number in candidates {
            guard Date() < deadline else { break }
            try Task.checkCancellation()
            let key = scope + "|" + number
            // Awaiting callers share the completed page, not uncancellable detached tasks.
            while busy.contains(key) || active >= 2 {
                guard Date() < deadline else { return nil }
                try await Task.sleep(nanoseconds: 50_000_000)
                try Task.checkCancellation()
                guard generation == epoch, startingScope == currentScope else { throw CancellationError() }
                if !busy.contains(key), let cached = cache[key], cached.expiry > Date() { break }
            }
            guard generation == epoch, startingScope == currentScope else { throw CancellationError() }
            guard Date() < deadline else { return nil }
            let page: Page
            if let cached = cache[key], cached.expiry > Date() { page = cached.page }
            else {
                active += 1; busy.insert(key)
                defer { active -= 1; busy.remove(key) }
                do { page = try await (fetch ?? request)(number) }
                catch is CancellationError { throw CancellationError() }
                catch {
                    try Task.checkCancellation()
                    if generation == epoch, startingScope == currentScope { cache[key] = Cached(page: Page(entries: [], status: 0), expiry: Date().addingTimeInterval(600)) }
                    continue
                }
                try Task.checkCancellation()
                guard generation == epoch, startingScope == currentScope else { throw CancellationError() }
                if cache.count >= 120 { cache.removeAll() }
                cache[key] = Cached(page: page, expiry: Date().addingTimeInterval(page.status == 200 && !page.entries.isEmpty ? 86400 : 600))
            }
            if [302, 401, 403, 429].contains(page.status) { return nil }
            guard page.status == 200 else { continue } // Includes 403: never a successful match.
            if let result = JavBusActorParser.select(page.entries, names: names(actor)) {
                if let source = page.sourceURL, JavBusPoster.allowedPage(source, number: number) {
                    if sources.count >= 720 { sources.removeAll() }
                    sources[result] = source
                }
                return result
            }
        }
        return nil
    }
    private static var imageCache: [String: (Data?, Date)] = [:]
    static func imageData(_ url: URL, sourceURL: URL) async throws -> Data? {
        guard JavBusActorParser.allowedImage(url), sources[url.absoluteString] == sourceURL,
              let request = JavBusActorRequests.request(url, sourceURL: sourceURL) else { return nil }
        synchronize(); let startingScope = currentScope, generation = epoch
        let key = scope + "|image|" + sourceURL.absoluteString + "|" + url.absoluteString
        while busy.contains(key) || active >= 2 { try await Task.sleep(nanoseconds: 50_000_000); try Task.checkCancellation() }
        guard generation == epoch, startingScope == currentScope else { throw CancellationError() }
        if let hit = imageCache[key], hit.1 > Date() { return hit.0 }
        active += 1; busy.insert(key)
        defer { active -= 1; busy.remove(key) }
        let session = URLSession(configuration: JavBusActorRequests.configuration(), delegate: JavBusActorRedirects(sourceURL: sourceURL), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        var result: Data?
        if let http = response as? HTTPURLResponse, http.statusCode == 200, let finalURL = http.url, JavBusActorParser.allowedImage(finalURL), finalURL.path == url.path,
           ["image/jpeg", "image/png"].contains(http.mimeType?.lowercased() ?? "") {
            var data = Data()
            for try await byte in bytes {
                if data.count % 4096 == 0 { try Task.checkCancellation() }
                guard data.count < 2 * 1024 * 1024 else { return nil }
                data.append(byte)
            }
            if ActorPortraitBytes.valid(data) { result = data }
        }
        try Task.checkCancellation()
        guard generation == epoch, startingScope == currentScope else { throw CancellationError() }
        if imageCache.count >= 60 { imageCache.removeAll() }
        imageCache[key] = (result, Date().addingTimeInterval(result == nil ? 600 : 86400))
        return result
    }
    static func request(_ number: String) async throws -> Page {
        guard let url = JavBusPoster.page(number: number) else { return Page(entries: [], status: 0) }
        let session = URLSession(configuration: JavBusActorRequests.configuration(), delegate: JavBusActorRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let request = JavBusActorRequests.request(url) else { return Page(entries: [], status: 0) }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url, JavBusPoster.allowedPage(finalURL, number: number),
              http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") == true else {
            return Page(entries: [], status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        var data = Data()
        for try await byte in bytes {
            if data.count % 4096 == 0 { try Task.checkCancellation() }
            guard data.count < 768 * 1024 else { return Page(entries: [], status: 0) }
            data.append(byte)
        }
        guard let html = String(data: data, encoding: .utf8) else { return Page(entries: [], status: 0) }
        // Parsing never runs on the UI actor. Cancellation is explicitly forwarded;
        // this short-lived CPU task cannot become detached background network work.
        let parser = Task.detached(priority: .utility) {
            try JavBusActorParser.entries(html: html, number: number, finalURL: finalURL)
        }
        let entries = try await withTaskCancellationHandler(operation: { try await parser.value }, onCancel: { parser.cancel() })
        try Task.checkCancellation()
        return Page(entries: entries, status: 200, sourceURL: finalURL)
    }
}

enum ActorPortraitBytes {
    static func valid(_ data: Data) -> Bool {
        data.starts(with: [0xff, 0xd8, 0xff]) || data.starts(with: [137,80,78,71,13,10,26,10])
    }
}

/// Deliberately narrow public agency-portrait source. Only one whitelisted agency
/// collection, exact alias filenames from its real index, never guessed actor URLs.
/// Delegate receives bounded chunks off the UI actor. AsyncBytes per-byte iteration
/// for a multi-megabyte public index is intentionally avoided.
private final class AgencyPortraitDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let url: URL
    let image: Bool
    let limit: Int
    var continuation: CheckedContinuation<Data, Error>?
    private var data = Data()
    private var accepted = false
    private(set) var response: HTTPURLResponse?
    init(url: URL, image: Bool) { self.url = url; self.image = image; self.limit = image ? 2 * 1024 * 1024 : 8 * 1024 * 1024 }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse; self.response = http
        accepted = http?.statusCode == 200 && http?.url == url && (image ? ["image/jpeg","image/png"] : ["application/json","text/plain"]).contains(http?.mimeType?.lowercased() ?? "") && response.expectedContentLength <= Int64(limit)
        completionHandler(accepted ? .allow : .cancel)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard accepted, chunk.count <= limit - data.count else { accepted = false; dataTask.cancel(); return }
        data.append(chunk)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let completion = continuation; continuation = nil
        if let error { completion?.resume(throwing:error) }
        else if !accepted { completion?.resume(throwing:URLError(.badServerResponse)) }
        else { completion?.resume(returning:data) }
    }
}

@MainActor enum GfriendsPortraits {
    struct Result { let url: String; let data: Data; let group: String }
    nonisolated static let root = "https://raw.githubusercontent.com/gfriends/gfriends/master/"
    /// Curated public agency / card portrait collections only. Wiki scrapes and
    /// retail jacket dumps stay out of scope: lower fidelity and multi-person
    /// wraps are not treated as single-person HQ portraits.
    nonisolated static let groups: [String] = [
        "6-Tpowers", "1-FALENO", "0-Hand-Storage", "2-Juicy-Honey", "3-MUTEKI",
        "1-Diaz", "2-Dahlia", "3-Allpro", "3-Arrows", "3-Lovepop", "6-Capsule", "6-Mines",
        "4-Kawaii", "5-Premium", "5-Ebody", "5-痴女天堂",
        "7-S1", "7-Madonna", "7-Moodyz", "7-未満",
        "8-Ideapocket", "8-GRAPHIS", "8-Honnaka", "8-KiraKira", "8-Bambi", "8-Cmore", "8-Digigra",
        "v-Prestige", "v-Attackers", "v-Fitch", "v-桃太郎",
        "w-OPPAI", "w-えむっ娘ラボ",
        "x-BeFree", "x-DAS", "x-WANZ", "x-KMP", "x-溜池ゴロー",
        "2-Nanairo", "y-Attractive",
    ]
    /// Compatibility alias for older probes that named only the first agency.
    nonisolated static let group = "6-Tpowers"
    private(set) static var diagnostics: [String:String] = [:]
    private static var index: [String: [String: String]]?
    private static var expiry = Date.distantPast
    private static var busy = false
    private static var epoch = 0
    private static var cache: [String:(Result?,Date)] = [:]
    static func reset() { epoch += 1; index = nil; expiry = .distantPast; cache.removeAll(); diagnostics.removeAll() }
    nonisolated static func allowedGroup(_ name: String) -> Bool { groups.contains(name) }
    static func allowed(_ url: URL) -> Bool {
        guard url.scheme == "https", url.host == "raw.githubusercontent.com", url.port == nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        let path = url.path
        if path == "/gfriends/gfriends/master/Filetree.json" { return true }
        let rootPrefix = "/gfriends/gfriends/master/Content/"
        guard path.hasPrefix(rootPrefix) else { return false }
        let rest = String(path.dropFirst(rootPrefix.count))
        guard let slash = rest.firstIndex(of: "/") else { return false }
        let groupName = String(rest[..<slash])
        guard allowedGroup(groupName) else { return false }
        let file = String(rest[rest.index(after: slash)...])
        return file.count < 180 && !file.contains("/") && !file.contains("\\") && !file.contains("..") && !file.contains("%") && !file.contains("?") && !file.contains("#") && !file.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) && file.lowercased().hasSuffix(".jpg")
    }
    nonisolated static func parse(_ data: Data) throws -> [String: [String: String]] {
        try Task.checkCancellation()
        guard data.count <= 8 * 1024 * 1024,
              let object = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let content = object["Content"] as? [String:Any] else { return [:] }
        var result: [String: [String: String]] = [:]
        for group in groups {
            try Task.checkCancellation()
            guard let rows = content[group] as? [String:String], !rows.isEmpty, rows.count <= 25000 else { continue }
            result[group] = rows
        }
        return result
    }
    /// Single-collection exact match. Conflicting alias targets inside one group stay rejected.
    static func select(_ rows: [String:String], names: [String], group: String = "6-Tpowers") -> URL? {
        guard allowedGroup(group) else { return nil }
        let wanted = Set(names.map(ActorNameNormalizer.key).filter { !$0.isEmpty })
        var hits = Set<URL>()
        for (name, value) in rows {
            guard name.lowercased().hasSuffix(".jpg"), wanted.contains(ActorNameNormalizer.key(String(name.dropLast(4)))) else { continue }
            let pieces = value.components(separatedBy: "?t=")
            guard pieces.count == 2, !pieces[1].isEmpty, pieces[1].allSatisfy(\.isNumber) else { continue }
            let file = pieces[0]
            let url = URL(string: root)!.appendingPathComponent("Content").appendingPathComponent(group).appendingPathComponent(file)
            if allowed(url) { hits.insert(url) }
        }
        return hits.count == 1 ? hits.first : nil
    }
    /// Walk curated agencies in priority order; first group with a unique exact hit wins.
    /// Cross-group duplicates never auto-merge; later agencies are not consulted after a hit.
    static func select(index: [String: [String: String]], names: [String]) -> (url: URL, group: String)? {
        for group in groups {
            guard let rows = index[group], let url = select(rows, names: names, group: group) else { continue }
            return (url, group)
        }
        return nil
    }
    private static func download(_ url: URL, image: Bool) async throws -> Data? {
        guard allowed(url) else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false; config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = 12; config.timeoutIntervalForResource = 30
        let delegate = AgencyPortraitDownload(url:url,image:image)
        let session = URLSession(configuration:config,delegate:delegate,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let kind = image ? "image" : "index"
        do {
            try Task.checkCancellation()
            let data: Data = try await withTaskCancellationHandler(operation: {
                try await withCheckedThrowingContinuation { continuation in
                    delegate.continuation = continuation
                    var request = URLRequest(url:url); request.httpShouldHandleCookies = false
                    session.dataTask(with:request).resume()
                }
            }, onCancel: { session.invalidateAndCancel() })
            try Task.checkCancellation()
            diagnostics[kind] = "HTTP \(delegate.response?.statusCode ?? 0) \(delegate.response?.mimeType ?? "") bytes=\(data.count)"
            return !image || ActorPortraitBytes.valid(data) ? data : nil
        } catch {
            diagnostics[kind] = "HTTP \(delegate.response?.statusCode ?? 0) \(delegate.response?.mimeType ?? "") error=\(error.localizedDescription)"
            throw error
        }
    }
    static func lookup(names: [String]) async throws -> Result? {
        let starting = epoch, scope = JavBusActorService.currentScope
        while busy { try await Task.sleep(nanoseconds:50_000_000); try Task.checkCancellation() }
        guard starting == epoch, scope == JavBusActorService.currentScope else { throw CancellationError() }
        busy = true; defer { busy = false }
        let key = names.map(ActorNameNormalizer.key).sorted().joined(separator:"|")
        if let hit = cache[key], hit.1 > Date() { return hit.0 }
        if expiry < Date() {
            let rows: [String: [String: String]]
            if let data = try? await download(URL(string:root+"Filetree.json")!,image:false) {
                let parser = Task.detached(priority: .utility) { try parse(data) }
                rows = try await withTaskCancellationHandler(operation: { try await parser.value }, onCancel: { parser.cancel() })
            } else { rows = [:] }
            try Task.checkCancellation()
            guard starting == epoch, scope == JavBusActorService.currentScope else { throw CancellationError() }
            diagnostics["indexedGroups"] = String(rows.count)
            diagnostics["indexedRows"] = String(rows.values.reduce(0) { $0 + $1.count })
            index = rows
            expiry = Date().addingTimeInterval(rows.isEmpty ? 600 : 86400)
        }
        try Task.checkCancellation()
        guard starting == epoch, scope == JavBusActorService.currentScope else { throw CancellationError() }
        var result: Result?
        if let index, let hit = select(index: index, names: names), let data = try? await download(hit.url, image: true) {
            diagnostics["selectedGroup"] = hit.group
            result = Result(url: hit.url.absoluteString, data: data, group: hit.group)
        }
        try Task.checkCancellation()
        guard starting == epoch, scope == JavBusActorService.currentScope else { throw CancellationError() }
        if cache.count >= 60 { cache.removeAll() }
        cache[key] = (result, Date().addingTimeInterval(result == nil ? 600 : 86400))
        return result
    }
}


import Foundation
import ImageIO
import CryptoKit

@MainActor enum ProductionLive253 {
    static func run() async throws -> [String: Any] {
        JavBusActorService.reset()
        let actor = try JSONDecoder().decode(Actor.self, from: Data(#"{"id":"neutral-live253","name":"池田マリナ"}"#.utf8))
        let page = try await JavBusActorService.request("DSOD-070")
        precondition(page.status == 200, "production JavBus page must be 200")
        guard page.entries.contains(where: { ActorNameNormalizer.key($0.name) == ActorNameNormalizer.key(actor.name ?? "") }) else {
            try await structureDiagnostic()
            throw URLError(.cannotParseResponse)
        }
        guard let hit = try await JavBusActorService.lookupArtwork(actor: actor, numbers: ["DSOD-070"]),
              let data = try await JavBusActorService.imageData(hit.imageURL, sourceURL: hit.sourceURL),
              let src = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw URLError(.cannotDecodeContentData) }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dir.appendingPathComponent("portrait253.jpg"))
        return ["onlineJavBusSuccess": true, "source": "modified production JavBusActorService", "gfriendsCounted": false,
                "pageStatus": page.status, "entries": page.entries.count, "actor": actor.name ?? "", "imageURL": hit.imageURL.absoluteString,
                "sourceURL": hit.sourceURL.absoluteString, "referer": JavBusActorRequests.request(hit.imageURL, sourceURL: hit.sourceURL)!.value(forHTTPHeaderField: "Referer")!,
                "bytes": data.count, "sha256": SHA256.hash(data: data).map { String(format:"%02x",$0) }.joined(),
                "width": image.width, "height": image.height, "os": ProcessInfo.processInfo.operatingSystemVersionString]
    }
    static func structureDiagnostic() async throws {
        let url = JavBusPoster.page(number:"DSOD-070")!
        let session = URLSession(configuration:JavBusActorRequests.configuration(),delegate:JavBusActorRedirects(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:JavBusActorRequests.request(url)!)
        var data = Data()
        for try await b in bytes { guard data.count < 768*1024 else { break }; data.append(b) }
        let html = String(decoding:data,as:UTF8.self), tree = try JRHTML.tree(html)
        let movies = tree.all { $0.tag == "div" && $0.cls("movie") }
        let infos = movies.flatMap { $0.all { $0.tag == "div" && $0.cls("info") } }
        let result:[String:Any] = ["status":(response as? HTTPURLResponse)?.statusCode ?? 0,"movies":movies.count,"infos":infos.count,
            "movieNodes":movies.map { node in ["attrs":node.attrs.description,"children":node.children.filter { $0.tag != "text" }.map { $0.tag + $0.attrs.description }.joined(separator:"|"),"infos":String(node.all { $0.tag == "div" && $0.cls("info") }.count)] }, "headers":infos.flatMap { $0.all { $0.tag == "span" && $0.cls("header") }.map(\.text) },
            "numberSpans":infos.flatMap { $0.all { $0.tag == "p" }.prefix(2).map { $0.children.filter { $0.tag == "span" }.map(\.text) } },
            "markers":["cf-chl-","challenge-platform","captcha","just a moment","age verification","driver-verify"].filter { html.lowercased().contains($0) },
            "avatars":tree.all { $0.tag == "a" && $0.cls("avatar-box") }.map { node in ["href":node.attrs["href"] ?? "", "labels":node.all { $0.tag == "span" }.map(\.text).joined(separator:"|"), "images":node.all { $0.tag == "img" }.map { ($0.attrs["src"] ?? "") + " title=" + ($0.attrs["title"] ?? "") }.joined(separator:"|")] }]
        try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:"evidence253/structure253.json"))
    }
    static func checks() async throws {
        let page = JavBusPoster.page(number: "DSOD-070")!, image = URL(string:"https://www.javbus.com/pics/actress/neutral_a.jpg")!
        let p = JavBusActorRequests.request(page)!, i = JavBusActorRequests.request(image, sourceURL:page)!
        precondition(p.value(forHTTPHeaderField:"Accept") == JavBusActorRequests.pageAccept)
        precondition(i.value(forHTTPHeaderField:"Accept") == JavBusActorRequests.imageAccept)
        for req in [p,i] {
            precondition(req.value(forHTTPHeaderField:"User-Agent") == JavBusActorRequests.userAgent)
            precondition(req.value(forHTTPHeaderField:"Accept-Language") == JavBusActorRequests.language)
            precondition(!req.httpShouldHandleCookies && req.value(forHTTPHeaderField:"Cookie") == nil && req.value(forHTTPHeaderField:"Authorization") == nil)
        }
        precondition(i.value(forHTTPHeaderField:"Referer") == page.absoluteString)
        precondition(JavBusActorRequests.request(image) == nil)
        let c = JavBusActorRequests.configuration()
        precondition(c.httpCookieStorage == nil && c.urlCredentialStorage == nil && c.urlCache == nil && !c.httpShouldSetCookies)
        for (from,source) in [(page,Optional<URL>.none),(image,Optional(page))] {
            let r = JavBusActorRequests.redirected(from:from,to:from,hops:0,sourceURL:source)!
            precondition(r.value(forHTTPHeaderField:"User-Agent") == JavBusActorRequests.userAgent)
            precondition(r.value(forHTTPHeaderField:"Accept-Language") == JavBusActorRequests.language)
            precondition(r.value(forHTTPHeaderField:"Referer") == source?.absoluteString)
            precondition(r.value(forHTTPHeaderField:"Accept") == (source == nil ? JavBusActorRequests.pageAccept : JavBusActorRequests.imageAccept))
            precondition(JavBusActorRequests.redirected(from:from,to:from,hops:3,sourceURL:source) == nil)
            for unsafe in ["https://www.javbus.com/doc/driver-verify","https://www.javbus.com/login","https://evil.invalid/DSOD-070","http://www.javbus.com/DSOD-070","https://127.0.0.1/DSOD-070","https://192.168.1.1/DSOD-070","https://www.javbus.com/DSOD-070?x=1"] {
                precondition(JavBusActorRequests.redirected(from:from,to:URL(string:unsafe)!,hops:0,sourceURL:source) == nil)
            }
        }
        let neutral = """
        <div class="row movie"><div class="info"><p><span class="header">識別碼:</span><span>DSOD-070</span></p></div></div>
        <a class="avatar-box" href="/star/neutralA"><img src="/pics/actress/neutralA_a.jpg" title="中性演員甲"><span>中性演員甲</span></a>
        <a class="avatar-box" href="/star/neutralB"><img src="/pics/actress/neutralB_a.jpg" title="中性演員乙"><span>中性演員乙</span></a>
        """
        let auxiliary = "<div class='movie' id='mag-submit'><button>Neutral auxiliary</button></div><div class='movie'><table id='magnet-table'></table><div id='movie-loading'></div></div>"
        let parsed = try JavBusActorParser.entries(html:neutral+auxiliary,number:"DSOD-070",finalURL:page)
        precondition(parsed.count == 2)
        precondition(JavBusActorParser.select(parsed,names:["中性演員乙"])?.contains("neutralB_a.jpg") == true)
        for extra in ["<div class='movie'></div>","<div class='movie' id='mag-submit'><div class='info'></div></div>","<div class='movie'><table id='magnet-table'></table><span class='header'>識別碼:</span></div>",neutral] {
            let rejected = try JavBusActorParser.entries(html:neutral+auxiliary+extra,number:"DSOD-070",finalURL:page)
            precondition(rejected.isEmpty,"unknown or identity-bearing extra movie remains ambiguous")
        }
        let mismatch = try JavBusActorParser.entries(html:(neutral+auxiliary).replacingOccurrences(of:"DSOD-070",with:"DSOD-071"),number:"DSOD-070",finalURL:page)
        precondition(mismatch.isEmpty)
        precondition(JavBusActorService.currentScope.contains("public-headers253"))
        let rejected = try await JavBusActorService.imageData(image, sourceURL:page)
        precondition(rejected == nil, "unproven source cannot download")
        print("PASS253 new header/context/redirect/security/version checks; original 57 assertions run separately unchanged")
    }
}

@main struct Main253 {
 @MainActor static func main() async throws {
  try await ProductionLive253.checks()
  let result = try await ProductionLive253.run()
  try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:"evidence253/macos.json"))
 }
}
