//
//  JavDBSDK.swift
//  AVDB
//
//  JAVDB 官方 App 全端点 SDK 封装。
//  覆盖文档第 5 节「其它接口清单」的全部端点。
//

import Foundation

/// 搜索排序（官方：movie_sort_by）
public enum MovieSortBy: String, CaseIterable, Identifiable {
    case relevance = "relevance"
    case release = "release"
    case update = "update"
    case score = "score"

    public var id: String { rawValue }
    public static var `default`: MovieSortBy { .relevance }

    public var title: String {
        switch self {
        case .relevance: return "相關度"
        case .release: return "發佈時間"
        case .update: return "更新時間"
        case .score: return "評分"
        }
    }
}

/// 搜索筛选（官方：movie_filter_by）
public enum MovieFilterBy: String, CaseIterable, Identifiable {
    case all = "all"
    case playable = "can_play"
    case magnets = "magnets"
    case subtitle = "subtitle"
    case single = "single"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .playable: return "可播放"
        case .magnets: return "含磁鏈"
        case .subtitle: return "字幕"
        case .single: return "單體"
        }
    }
}

/// 搜索類型（官方：movie_type，空=全部，0–4 對應有碼/無碼/歐美/FC2/動漫）
public enum SearchMovieType: String, CaseIterable, Identifiable {
    case all = ""
    case censored = "0"
    case uncensored = "1"
    case western = "2"
    case fc2 = "3"
    case anime = "4"

    public var id: String { rawValue.isEmpty ? "all" : rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .censored: return "有碼"
        case .uncensored: return "無碼"
        case .western: return "歐美"
        case .fc2: return "FC2"
        case .anime: return "動漫"
        }
    }
}

/// 热评时段（官方 hotly 的 period 参数，Build 356 实测）
public enum HotReviewsPeriod: String, CaseIterable, Identifiable {
    case week
    case weekly
    case monthly
    case all

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .week: return "本週"
        case .weekly: return "上週熱評"
        case .monthly: return "上月熱評"
        case .all: return "全部"
        }
    }
}

/// 关于页单条网址（/api/v1/about 分组数组元素 {name,meta,url}）
public struct AboutLink: Decodable, Identifiable {
    public let name: String?
    public let meta: String?
    public let url: String?

    public var id: String { url ?? name ?? "" }

    public init(name: String? = nil, meta: String? = nil, url: String? = nil) {
        self.name = name
        self.meta = meta
        self.url = url
    }

    enum CodingKeys: String, CodingKey { case name, meta, url }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decode(String.self, forKey: .name)
        meta = try? c.decode(String.self, forKey: .meta)
        url = try? c.decode(String.self, forKey: .url)
    }
}

/// 关于页内容：分组网址为主，plainText 为旧 {content} 形态兜底。
public struct AboutContent: Decodable {
    public let groups: [[AboutLink]]
    public let plainText: String?

    public init(groups: [[AboutLink]], plainText: String?) {
        self.groups = groups
        self.plainText = plainText
    }

    enum CodingKeys: String, CodingKey { case content }

    public init(from decoder: Decoder) throws {
        if let groups = try? [[AboutLink]](from: decoder) {
            self.groups = groups
            self.plainText = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.groups = []
        self.plainText = try? c.decode(String.self, forKey: .content)
    }
}

/// JAVDB SDK
@MainActor
public final class JavDBSDK {
    public static let shared = JavDBSDK()

    private let client: APIClient

    init(client: APIClient = .shared) { self.client = client }

    // Memory only, bounded, scoped to the active JavDB account (backend is fixed).
    private var knownMovies: [String: [String: Movie]] = [:]
    private var knownAccount: String?
    private func updateKnownScope() {
        if knownAccount != client.token { knownMovies.removeAll(); knownAccount = client.token }
    }
    private func rememberMovies(_ movies: [Movie]) {
        updateKnownScope()
        for movie in movies {
            guard !movie.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let key = JRPolicy.movieCode(number: movie.number, title: movie.title) else { continue }
            if knownMovies[key] == nil && knownMovies.count >= 256 { knownMovies.removeAll() }
            if (knownMovies[key]?.count ?? 0) < 2 || knownMovies[key]?[movie.id] != nil {
                knownMovies[key, default: [:]][movie.id] = movie
            }
        }
    }
    func hasAmbiguousMovie(code: String) -> Bool {
        updateKnownScope()
        guard let key = JRPolicy.exactCode(code) else { return false }
        return (knownMovies[key]?.count ?? 0) > 1
    }
    func cachedExactMovie(code: String) -> Movie? {
        updateKnownScope()
        guard let key = JRPolicy.exactCode(code), let matches = knownMovies[key], matches.count == 1 else { return nil }
        return matches.values.first
    }

    // MARK: - 搜索类

    /// 主搜索（GET /api/v2/search）
    /// Build 335: the API now rejects anonymous search outright (success=0,
    /// JWTVerificationError「請登錄帳號」— verified live; the official v1.9.29
    /// client sends its token here too). Search therefore uses the account
    /// token like the detail calls have since Build 327; a missing/expired
    /// token surfaces the auth error instead of a silent empty result.
    /// Build 352: re-verified live 2026-11-21 — anonymous search is still
    /// rejected, and with no stored token the request can only fail
    /// anonymously, so the search family fails fast with notLoggedIn and
    /// lets the UI route the user to login instead of firing a request
    /// that is guaranteed to be rejected.
    public func search(
        keyword: String,
        page: Int = 1,
        type: String = "movie",
        sortBy: MovieSortBy = .relevance,
        filterBy: MovieFilterBy = .all,
        movieType: SearchMovieType = .all,
        limit: Int = 20
    ) async throws -> [Movie] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        // Bind results/cache writes to the account that issued this request.
        let requestAccount = client.token
        var query: [String: String] = [
            "q": keyword,
            "page": "\(page)",
            "type": type,
            "movie_sort_by": sortBy.rawValue,
            "limit": "\(min(limit, 50))",
        ]
        if filterBy != .all {
            query["movie_filter_by"] = filterBy.rawValue
        }
        if movieType != .all {
            query["movie_type"] = movieType.rawValue
        }
        let resp: JavDBResponse<MovieListData> = try await client.get("/api/v2/search", query: query, useToken: true)
        try Task.checkCancellation()
        guard requestAccount == client.token else { throw CancellationError() }
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        let movies = (resp.data?.movies ?? []).map { $0.withCatalogType(movieType.rawValue) }
        rememberMovies(movies)
        return movies
    }

    /// 进阶搜索（GET /api/v1/advanced_search）
    /// Build 358: the score-range parameters live on THIS endpoint, not
    /// on /api/v2/search (which silently ignores score_min/score_max —
    /// proven live 2026-12-05 with an account token: baseline q=人妻
    /// returned 50 rows; adding score_min=4.5 left only 3 rows
    /// overlapping the baseline, sampled survivors scored 4.7/5.0/5.0
    /// and every excluded sample was 0.0; score_max=3.5 samples were
    /// all ≤ 3.5). The keyword parameter is `q` (`keywords` is ignored),
    /// page/limit mean the same as in search, the payload is the same
    /// MovieListData shape, and with no conditions at all the endpoint
    /// returns an empty set. A score of 0.0 means "unrated"
    /// server-side, so score_min also drops unrated movies.
    /// Only keyword + score range + paging are wired here: whether the
    /// endpoint composes with movie_type / movie_filter_by /
    /// movie_sort_by or the entity pickers is unverified, so those stay
    /// on the /api/v2/search path (see AdvancedSearchView).
    /// Token discipline matches search(): the endpoint is login-gated,
    /// so a missing token fails fast with notLoggedIn.
    public func advancedSearch(
        keyword: String,
        page: Int = 1,
        scoreMin: Double? = nil,
        scoreMax: Double? = nil,
        limit: Int = 20
    ) async throws -> [Movie] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        // Bind results/cache writes to the account that issued this request.
        let requestAccount = client.token
        var query: [String: String] = [
            "q": keyword,
            "page": "\(page)",
            "limit": "\(min(limit, 50))",
        ]
        if let scoreMin {
            query["score_min"] = String(format: "%.1f", scoreMin)
        }
        if let scoreMax {
            query["score_max"] = String(format: "%.1f", scoreMax)
        }
        let resp: JavDBResponse<MovieListData> = try await client.get("/api/v1/advanced_search", query: query, useToken: true)
        try Task.checkCancellation()
        guard requestAccount == client.token else { throw CancellationError() }
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    /// Resolve through the same movie request/decoder as native SearchMovieResultView.
    /// `type=code` returns data.codes (series-number categories), NOT data.movies.
    public func exactMovie(code: String, refresh: Bool = false, verifyAllPages: Bool = false) async throws -> Movie? {
        guard let key = JRPolicy.exactCode(code) else { return nil }
        let account = client.token
        updateKnownScope()
        if !refresh && !verifyAllPages, let cached = cachedExactMovie(code: code) { return cached }
        if (knownMovies[key]?.count ?? 0) > 1 { throw JRError.message("同一番号对应多个有效影片 ID，无法安全选择；请在原生搜索中核对。") }
        var candidates: [String: Movie] = [:]
        // Bounded search includes later pages; never select the first fuzzy hit.
        for page in 1...3 {
            try Task.checkCancellation()
            let results = try await search(keyword: code, page: page, type: "movie")
            try Task.checkCancellation()
            guard account == client.token else { throw CancellationError() }
            for movie in results {
                let id = movie.id.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !id.isEmpty, JRPolicy.movieCode(number: movie.number, title: movie.title) == key else { continue }
                candidates[id] = movie
            }
            if candidates.count > 1 { throw JRError.message("同一番号对应多个有效影片 ID，无法安全选择；请在原生搜索中核对。") }
            // Inspect the entire returned page for ambiguity, but do not delay a
            // unique exact hit behind speculative pages 2/3.
            if !verifyAllPages, let match = candidates.values.first { return match }
            if results.count < 20 { break }
        }
        return candidates.values.first
    }

    /// 分类搜索：按演员/系列/片商/导演/清单/番号 搜索。
    /// type 对应 /api/v2/search 的 type 参数：actor/series/maker/director/list/code。
    public func searchActors(keyword: String, page: Int = 1, limit: Int = 20) async throws -> [Actor] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        let query: [String: String] = [
            "q": keyword, "page": "\(page)", "type": "actor", "limit": "\(min(limit, 50))",
        ]
        let resp: JavDBResponse<ActorListData> = try await client.get("/api/v2/search", query: query, useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.actors ?? []
    }

    /// 分类搜索：系列 / 片商 / 导演（都返回 {id,name,videos_count} 结构）。
    /// type 对应 /api/v2/search 的 type：series / maker / director。
    public func searchNamed(keyword: String, type: String, page: Int = 1, limit: Int = 20) async throws -> [NamedResult] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        let query: [String: String] = [
            "q": keyword, "page": "\(page)", "type": type, "limit": "\(min(limit, 50))",
        ]
        let resp: JavDBResponse<NamedListData> = try await client.get("/api/v2/search", query: query, useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.items ?? []
    }

    /// 分类搜索：清单（type=list，返回 {id,name,movies_count}）。
    public func searchLists(keyword: String, page: Int = 1, limit: Int = 20) async throws -> [MovieList] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        struct ListData: Decodable { let lists: [MovieList]? }
        let query: [String: String] = [
            "q": keyword, "page": "\(page)", "type": "list", "limit": "\(min(limit, 50))",
        ]
        let resp: JavDBResponse<ListData> = try await client.get("/api/v2/search", query: query, useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.lists ?? []
    }

    /// 以图搜图（GET /api/v2/search_image）
    public func searchImage(_ imageURL: String) async throws -> [Movie] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v2/search_image", query: ["image_url": imageURL], useToken: true)
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    /// 磁力搜索（GET /api/v1/search_magnet）— 350: 服务端已改为必须带 JWT
    public func searchMagnet(_ keyword: String, page: Int = 1) async throws -> [Magnet] {
        guard client.token != nil else { throw JavDBError.notLoggedIn }
        let resp: JavDBResponse<MagnetListData> = try await client.get(
            "/api/v1/search_magnet", query: ["q": keyword, "page": "\(page)"], useToken: true)
        return resp.data?.magnets ?? []
    }

    // MARK: - 影片 / 元数据

    private func enrichCatalogue(_ movie: Movie) async throws -> Movie {
        guard let number = movie.number, CatalogueIdentity.key(number) != nil,
              !["1", "2", "3", "4"].contains(movie.type ?? "") else { return movie }
        let account = client.token
        let metadata = await CatalogueMetadataService.shared.lookup(number: number, originalURL: movie.originalURL)
        try Task.checkCancellation()
        guard account == client.token else { throw CancellationError() }
        return metadata.map { movie.withCatalogueMetadata($0) } ?? movie
    }

    /// Authenticated detail reads ignore URLCache when a token is present so a
    /// previously cached anonymous body cannot be reused after login.
    /// Anonymous calls keep the default cache policy.
    private func movieDetailCachePolicy() -> URLRequest.CachePolicy {
        if let token = client.token, !token.isEmpty {
            return .reloadIgnoringLocalCacheData
        }
        return .useProtocolCachePolicy
    }

    /// 影片详情（GET /api/v4/movies/{id}）
    /// Build 331: `catalogue: false` returns the native detail record only
    /// (the home hero pipeline decides whether the avbase lookup is needed).
    public func movieDetail(_ id: String, fromRankings: Bool = false, catalogue: Bool = true) async throws -> Movie {
        let resp: JavDBResponse<MovieDetailData> = try await client.get(
            "/api/v4/movies/\(id)", query: ["from_rankings": fromRankings ? "true" : "false"],
            useToken: true, cachePolicy: movieDetailCachePolicy())
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        guard let movie = resp.data?.movie else {
            throw JavDBError.apiError(action: nil, message: "获取详情失败")
        }
        return catalogue ? try await enrichCatalogue(movie) : movie
    }

    /// Build 331: catalogue lookup for a native detail record whose response
    /// did not already carry a DMM CID (home hero pipeline only).
    public func catalogueEnriched(_ movie: Movie) async throws -> Movie {
        try await enrichCatalogue(movie)
    }

    /// 影片详情完整数据（含相似推荐/演员影片）
    public func movieDetailFull(_ id: String, fromRankings: Bool = false,
                                onNative: ((MovieDetailData) async -> Void)? = nil) async throws -> MovieDetailData {
        let resp: JavDBResponse<MovieDetailData> = try await client.get(
            "/api/v4/movies/\(id)", query: ["from_rankings": fromRankings ? "true" : "false"],
            useToken: true, cachePolicy: movieDetailCachePolicy())
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        guard let data = resp.data else {
            throw JavDBError.apiError(action: nil, message: "获取详情失败")
        }
        guard let movie = data.movie else { return data }
        return try await DetailMetadataDelivery.complete(native: data, onNative: onNative) { native in
            MovieDetailData(movie: try await self.enrichCatalogue(movie), relativeMovies: native.relativeMovies, actorMovies: native.actorMovies)
        }
    }

    /// 磁力列表（GET /api/v1/movies/{id}/magnets）
    /// Build 352 补：2026-11-21 复查实测该接口匿名已回 JWTVerificationError，改带 token。
    public func movieMagnets(_ id: String, page: Int = 1) async throws -> [Magnet] {
        let resp: JavDBResponse<MagnetListData> = try await client.get(
            "/api/v1/movies/\(id)/magnets", query: ["page": "\(page)"], useToken: true)
        return resp.data?.magnets ?? []
    }

    /// 视频流（GET /api/v1/movies/{id}/play，需 VIP token）
    public func moviePlay(_ id: String, sourceID: Int, fromRankings: Bool = false) async throws -> PlayData {
        let resp: JavDBResponse<PlayData> = try await client.get(
            "/api/v1/movies/\(id)/play",
            query: ["source_id": "\(sourceID)", "from_rankings": fromRankings ? "true" : "false"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data ?? PlayData(movies: nil, sourceID: nil, sourceName: nil)
    }

    /// 续播（GET /api/v1/movies/{id}/resume_play）
    public func movieResumePlay(_ id: String, sourceID: Int? = nil) async throws -> PlayData {
        var query: [String: String] = [:]
        if let sid = sourceID { query["source_id"] = "\(sid)" }
        let resp: JavDBResponse<PlayData> = try await client.get(
            "/api/v1/movies/\(id)/resume_play", query: query, useToken: true)
        return resp.data ?? PlayData(movies: nil, sourceID: nil, sourceName: nil)
    }

    /// 影评列表（GET /api/v1/movies/{id}/reviews）
    /// Build 341: 带 token 且校验 isSuccess——错误包络不再静默吞成空列表，
    /// 与同文件其余详情接口（327/335 起的房规）一致。
    public func movieReviews(_ id: String, page: Int = 1, sortBy: String = "hotly", limit: Int = 24) async throws -> [Review] {
        let resp: JavDBResponse<ReviewListData> = try await client.get(
            "/api/v1/movies/\(id)/reviews",
            query: ["page": "\(page)", "sort_by": sortBy, "limit": "\(limit)"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.reviews ?? []
    }

    /// 最新发布（GET /api/v1/movies/latest）
    /// type: all / 0有码 1无码 2欧美 3 FC2 4动漫
    public func latestMovies(
        page: Int = 1,
        limit: Int = 20,
        type: String? = nil,
        filterBy: String? = nil,
        sortBy: String? = nil,
        useToken: Bool = false
    ) async throws -> [Movie] {
        var query = ["page": "\(page)", "limit": "\(min(limit, 50))"]
        if let type { query["type"] = type }
        if let filterBy { query["filter_by"] = filterBy }
        if let sortBy { query["sort_by"] = sortBy }
        // Build 356: the LTX latest filters (filter_by=ltx_magnets) are
        // login-gated server-side — anonymous calls return
        // JWTVerificationError (verified live 2026-12-05, three rounds) —
        // so LTX selections pass useToken: true. Plain latest stays
        // anonymous as before.
        let resp: JavDBResponse<MovieListData> = try await client.get("/api/v1/movies/latest", query: query, useToken: useToken)
        guard resp.isSuccess else { throw JavDBError.apiError(action: resp.action, message: resp.message) }
        guard let decoded = resp.data?.movies else { throw JavDBError.decodeError("最新列表响应缺少 movies 列表") }
        let movies = decoded.map { $0.withCatalogType(type) }
        rememberMovies(movies)
        return movies
    }

    /// TOP250（GET /api/v1/movies/top）
    /// type: all | video_type | year；type_value: 空 / 0有码 1无码 2欧美 3FC2 / 年份
    /// Build 381 (official 1.9.47): TOP250 新增「VR」與「LTX破解」分類。
    /// LTX破解走已實證的 filter_by=ltx_magnets（latest 同值，Build 356）；
    /// VR 的 type_value 未經登入態實證，按 video_type 的既有形狀傳 "vr"
    /// 並同步帶 top_type / movie_type（官方 strings 兩鍵均在），伺服器
    /// 不認時錯誤會原樣浮出，不會靜默顯示錯榜。
    public func topMovies(
        startRank: Int = 1,
        type: String = "all",
        typeValue: String = "",
        ignoreWatched: Bool = false,
        page: Int = 1,
        limit: Int = 25,
        filterBy: String? = nil
    ) async throws -> [Movie] {
        var query: [String: String] = [
            "start_rank": "\(startRank)",
            "type": type,
            "type_value": typeValue,
            "ignore_watched": ignoreWatched ? "true" : "false",
            "page": "\(page)",
            "limit": "\(min(limit, 50))",
        ]
        if let filterBy, !filterBy.isEmpty { query["filter_by"] = filterBy }
        if typeValue == "vr" {
            query["top_type"] = "vr"
            query["movie_type"] = "vr"
        }
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v1/movies/top", query: query, useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        guard let decoded = resp.data?.movies else {
            throw JavDBError.decodeError("TOP250 响应缺少 movies 列表")
        }
        let movies = decoded.map { $0.withCatalogType(type == "video_type" ? typeValue : nil) }
        rememberMovies(movies)
        return movies
    }

    /// 按标签/片单筛影片（GET /api/v1/movies/tags）
    /// 片单：filter_by=0:l:{listID}:
    public func moviesByTag(
        filterBy: String,
        type: String? = "0",
        page: Int = 1,
        limit: Int = 24,
        sortBy: String = "update",
        orderBy: String = "desc",
        filterByTags: String? = nil
    ) async throws -> [Movie] {
        var query = [
            "filter_by": filterBy,
            "page": "\(page)",
            "limit": "\(limit)",
            "sort_by": sortBy,
            "order_by": orderBy,
        ]
        if let type { query["type"] = type }
        if let filterByTags, !filterByTags.isEmpty { query["filter_by_tags"] = filterByTags }
        // Build 352: /api/v1/movies/tags is login-gated server-side now
        // (verified live 2026-11-21: anonymous → JWTVerificationError).
        // It backs category browsing, list pages and the recommender's tag
        // path, so it must send the account token like search does.
        let resp: JavDBResponse<MovieListData> = try await client.get("/api/v1/movies/tags", query: query, useToken: true)
        let movies = (resp.data?.movies ?? []).map { $0.withCatalogType(type) }
        rememberMovies(movies)
        return movies
    }

    /// 标签/分类（兼容旧调用）
    public func movieTags() async throws -> [Tag] {
        let groups = try await tagGroups(type: "0")
        return groups.flatMap { $0.tags ?? [] }
    }

    /// 推荐（GET /api/v1/movies/recommend）
    public func recommendMovies(page: Int = 1, period: Int? = nil) async throws -> [Movie] {
        var query = ["page": "\(page)"]
        if let period { query["period"] = "\(period)" }
        else { query["period"] = "-1" }
        let resp: JavDBResponse<RecommendMoviesData> = try await client.get(
            "/api/v1/movies/recommend", query: query)
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    /// 推荐时间段（GET /api/v1/movies/recommend_periods）
    public func recommendPeriods(page: Int = 1, limit: Int = 24) async throws -> [RecommendPeriod] {
        let resp: JavDBResponse<RecommendPeriodListData> = try await client.get(
            "/api/v1/movies/recommend_periods",
            query: ["page": "\(page)", "limit": "\(limit)"])
        return resp.data?.periods ?? []
    }

    /// 相似推荐（GET /api/v1/movies/may_also_like）
    /// Build 335: this endpoint joined search behind the JWT gate (anonymous
    /// calls now return JWTVerificationError), so it sends the token too. The
    /// detail page's「猜你喜欢」rail is fed from here.
    public func mayAlsoLike(_ id: String) async throws -> [Movie] {
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v1/movies/may_also_like", query: ["id": id, "limit": "9"], useToken: true)
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    // MARK: - 演员 / 导演 / 系列 / 片商 / 发行商

    /// 演员列表（GET /api/v1/actors）
    /// type: 0有码 1无码 2欧美 3 FC2；gender: 0女 1男
    public func actors(page: Int = 1, type: String = "0", gender: String? = nil) async throws -> [Actor] {
        var query = ["page": "\(page)", "type": type]
        if let gender { query["gender"] = gender }
        let resp: JavDBResponse<ActorListData> = try await client.get("/api/v1/actors", query: query)
        return resp.data?.actors ?? []
    }

    /// 演员详情（GET /api/v1/actors/{id}）
    public func actorDetail(_ id: String) async throws -> ActorDetailPayload {
        let resp: JavDBResponse<ActorDetailPayload> = try await client.get(
            "/api/v1/actors/\(id)", query: ["from_rankings": "false"])
        guard let data = resp.data, data.actor != nil else {
            throw JavDBError.apiError(action: nil, message: "获取演员失败")
        }
        return data
    }

    /// 演员作品（GET /api/v1/movies/tags?filter_by={type}:a:{id}:{filter}）
    /// 官方详情页的参演列表走这个，不是 /movies/latest?authorid=（后者会忽略 authorid 返回全站最新）。
    public func actorMovies(
        _ id: String,
        page: Int = 1,
        limit: Int = 21,
        type: String = "0",
        filter: String = "",
        filterByTags: String? = nil,
        sortBy: String = "release",
        orderBy: String = "desc",
        year: String? = nil
    ) async throws -> [Movie] {
        var filterBy = "\(type):a:\(id):\(filter)"
        if let year, !year.isEmpty {
            filterBy += ":\(year)"
        }
        return try await moviesByTag(
            filterBy: filterBy,
            type: nil,
            page: page,
            limit: limit,
            sortBy: sortBy,
            orderBy: orderBy,
            filterByTags: filterByTags
        )
    }

    /// 关注/取消关注演员（POST /api/v1/actors/{id}/collect_actions）
    /// 官方 App 的 name 是动作名：collect / uncollect，不是演员姓名。
    @discardableResult
    public func collectActor(_ id: String, collect: Bool) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/actors/\(id)/collect_actions",
            form: ["name": collect ? "collect" : "uncollect"],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 关注/取消关注演员（POST /api/v1/actors/{id}/collect_actions）
    /// 官方 App 使用 name=follow / unfollow；收藏使用 collect / uncollect。
    @discardableResult
    public func followActor(_ id: String, follow: Bool) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/actors/\(id)/collect_actions",
            form: ["name": follow ? "follow" : "unfollow"],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 演员推荐（GET /api/v1/actors/recommend）
    public func recommendActors() async throws -> ActorRecommendData {
        let resp: JavDBResponse<ActorRecommendData> = try await client.get("/api/v1/actors/recommend")
        return resp.data ?? ActorRecommendData(newActors: nil, monthlyActors: nil, recommendActors: nil)
    }

    /// 导演详情（GET /api/v1/directors/{id}）
    /// Build 352: login-gated server-side now (verified live 2026-11-21).
    public func directorDetail(_ id: String) async throws -> Movie? {
        let resp: JavDBResponse<MovieDetailData> = try await client.get("/api/v1/directors/\(id)", useToken: true)
        return resp.data?.movie
    }

    /// 系列详情（GET /api/v1/series/{id}）
    public func seriesDetail(_ id: String) async throws -> Movie? {
        let resp: JavDBResponse<MovieDetailData> = try await client.get("/api/v1/series/\(id)")
        return resp.data?.movie
    }

    /// 系列字母索引（GET /api/v1/series/letters）——返回 {id, letter, type, description, videos_count, views_count}
    /// 默认接口只返回 10 条，需传 limit 拉满（分页用 page）。
    public func seriesLetters(page: Int = 1, limit: Int = 100) async throws -> [SeriesLetter] {
        struct LetterList: Decodable { let letters: [SeriesLetter]? }
        let resp: JavDBResponse<LetterList> = try await client.get(
            "/api/v1/series/letters",
            query: ["page": "\(page)", "limit": "\(min(limit, 100))"])
        return resp.data?.letters ?? []
    }

    /// 系列列表（GET /api/v1/series?type=N）type: 0有码 1无码 2欧美
    /// Build 352: the list endpoint is login-gated server-side now
    /// (verified live 2026-11-21; series detail/letters remain anonymous).
    public func series(type: String = "0", page: Int = 1, limit: Int = 50) async throws -> [Series] {
        struct SeriesList: Decodable { let series: [Series]? }
        let resp: JavDBResponse<SeriesList> = try await client.get(
            "/api/v1/series",
            query: ["type": type, "page": "\(page)", "limit": "\(min(limit, 100))"],
            useToken: true)
        return resp.data?.series ?? []
    }

    /// 片商列表（GET /api/v1/makers）返回 data.makers；type: 0有码 1无码 2欧美 3FC2
    public func makers(type: String = "0", page: Int = 1, limit: Int = 50) async throws -> [Actor] {
        struct MakersData: Decodable { let makers: [Actor]? }
        let resp: JavDBResponse<MakersData> = try await client.get(
            "/api/v1/makers", query: ["type": type, "page": "\(page)", "limit": "\(min(limit, 100))"])
        return resp.data?.makers ?? []
    }

    /// 导演列表（GET /api/v1/directors）返回 data.directors；type: 0有码 1无码 2欧美 3FC2
    public func directors(type: String = "0", page: Int = 1, limit: Int = 50) async throws -> [Actor] {
        struct DirectorsData: Decodable { let directors: [Actor]? }
        let resp: JavDBResponse<DirectorsData> = try await client.get(
            "/api/v1/directors", query: ["type": type, "page": "\(page)", "limit": "\(min(limit, 100))"])
        return resp.data?.directors ?? []
    }

    /// 片商详情（GET /api/v1/makers/{id}）
    /// Build 352: login-gated server-side now (verified live 2026-11-21).
    public func makerDetail(_ id: String) async throws -> Movie? {
        let resp: JavDBResponse<MovieDetailData> = try await client.get("/api/v1/makers/\(id)", useToken: true)
        return resp.data?.movie
    }

    /// 发行商详情（GET /api/v1/publishers/{id}）
    /// Build 352: same detail family as makers/directors, which the server
    /// now gates behind login (verified live 2026-11-21); send the token.
    public func publisherDetail(_ id: String) async throws -> Movie? {
        let resp: JavDBResponse<MovieDetailData> = try await client.get("/api/v1/publishers/\(id)", useToken: true)
        return resp.data?.movie
    }

    /// 排行榜（GET /api/v1/rankings）— 350: 服务端已改为必须带 JWT
    /// type: 0有码 1无码 2欧美 3 FC2；period: daily/weekly/monthly
    public func rankings(type: String, period: String, page: Int = 1) async throws -> [Movie] {
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v1/rankings",
            query: ["type": type, "period": period, "page": "\(page)"], useToken: true)
        guard resp.isSuccess else { throw JavDBError.apiError(action: resp.action, message: resp.message) }
        let movies = (resp.data?.movies ?? []).map { $0.withCatalogType(type) }
        rememberMovies(movies)
        return movies
    }

    /// 演员排行榜（GET /api/v1/rankings/actors）— 350: 服务端已改为必须带 JWT
    public func actorRankings(type: String = "0", period: String = "monthly", page: Int = 1) async throws -> [Actor] {
        let resp: JavDBResponse<ActorListData> = try await client.get(
            "/api/v1/rankings/actors",
            query: ["type": type, "period": period, "page": "\(page)"], useToken: true)
        return resp.data?.actors ?? []
    }

    /// 热播排行（GET /api/v1/rankings/playback）— 350: 服务端已改为必须带 JWT
    public func playbackRankings(filterBy: String = "all", period: String = "daily", page: Int = 1) async throws -> [Movie] {
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v1/rankings/playback",
            query: ["filter_by": filterBy, "period": period, "page": "\(page)"], useToken: true)
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    /// 筛选项（GET /api/v2/tags）type: 0有码 1无码 2欧美 3 FC2
    /// Build 352 补：2026-11-21 复查实测 /api/v2/tags 匿名已回 JWTVerificationError，改带 token。
    public func tagGroups(type: String) async throws -> [TagGroup] {
        let resp: JavDBResponse<TagGroupListData> = try await client.get("/api/v2/tags", query: ["type": type], useToken: true)
        return resp.data?.tags ?? []
    }

    /// 广告（GET /api/v1/ads）
    public func adsPayload() async throws -> AdsData {
        let resp: JavDBResponse<AdsData> = try await client.get("/api/v1/ads")
        return resp.data ?? AdsData(enabled: nil, ads: nil)
    }

    // MARK: - 片单 / 标签 / 影评 / 文章

    /// 创建关注（POST /api/v1/following_tags，form name+value 必填）
    public func followTag(name: String, value: String) async throws -> FollowingTag? {
        let resp: JavDBResponse<FollowingTag> = try await client.post(
            "/api/v1/following_tags",
            form: ["name": name, "value": value],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data
    }

    /// 取消关注（DELETE /api/v1/following_tags/{id}）
    public func unfollowTag(_ tagID: Int) async throws -> Bool {
        let resp: JavDBResponse<FollowingTag> = try await client.delete(
            "/api/v1/following_tags/\(tagID)",
            useToken: true
        )
        return resp.isSuccess
    }

    /// 批量取消关注（POST /api/v1/following_tags/batch_destroy，form ids）
    public func unfollowTags(_ ids: [Int]) async throws -> Bool {
        guard !ids.isEmpty else { return true }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/following_tags/batch_destroy",
            form: ["ids": ids.map(String.init).joined(separator: ",")],
            useToken: true
        )
        return resp.isSuccess
    }

    /// 拉取关注列表。官方没有 GET /following_tags（404）。
    /// 登录后用 POST /api/v1/following_tags/batch_push + tags=[] 拉全量。
    public func followingTags() async throws -> [FollowingTag] {
        struct FollowListData: Decodable {
            let followingTags: [FollowingTag]?
            enum CodingKeys: String, CodingKey {
                case followingTags = "following_tags"
            }
        }
        let resp: JavDBResponse<FollowListData> = try await client.post(
            "/api/v1/following_tags/batch_push",
            form: ["tags": "[]"],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return (resp.data?.followingTags ?? []).sorted { ($0.priority ?? 0) < ($1.priority ?? 0) }
    }

    /// 获取关注的标签列表（GET /api/v1/following_tags）
    /// 收藏/取消收藏清单（POST /api/v1/lists/{id}/collect_actions2 或 /collect_actions）
    public func toggleListCollection(_ id: String, collect: Bool) async throws -> Bool {
        // 先尝试 collect_actions2（官方字符串里出现的版本）
        let form = ["name": collect ? "collect" : "uncollect"]
        var resp: JavDBResponse<EmptyData>
        do {
            resp = try await client.post(
                "/api/v1/lists/\(id)/collect_actions2",
                form: form,
                useToken: true
            )
        } catch {
            // 如果失败，尝试不带 2 的版本
            resp = try await client.post(
                "/api/v1/lists/\(id)/collect_actions",
                form: form,
                useToken: true
            )
        }
        return resp.isSuccess
    }

    /// 将影片加入/移出片单（POST /api/v1/lists/{id}/movie_actions）。
    /// 官方 form 是 name=add|remove + movie_id，不是 action=。
    public func listMovieAction(_ listID: String, movieID: String, add: Bool) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/lists/\(listID)/movie_actions",
            form: ["movie_id": movieID, "name": add ? "add" : "remove"],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 片单列表（GET /api/v1/lists，sort_by 必填，缺了 HTTP 500）
    public func lists(page: Int = 1, limit: Int = 24) async throws -> [MovieList] {
        struct ListData: Decodable { let lists: [MovieList]? }
        let resp: JavDBResponse<ListData> = try await client.get(
            "/api/v1/lists",
            query: ["sort_by": "create", "page": "\(page)", "limit": "\(limit)"],
            useToken: true
        )
        return resp.data?.lists ?? []
    }

    /// 我的片单（GET /api/v1/lists/simple）。传 movie_id 时每项带 has_movie。
    public func simpleLists(movieID: String? = nil) async throws -> [MovieList] {
        struct ListData: Decodable { let lists: [MovieList]? }
        var query: [String: String] = [:]
        if let movieID { query["movie_id"] = movieID }
        let resp: JavDBResponse<ListData> = try await client.get(
            "/api/v1/lists/simple", query: query, useToken: true)
        return resp.data?.lists ?? []
    }

    /// 想看 / 看过（POST /api/v1/movies/{id}/reviews，form status=want_watch|watched）
    @discardableResult
    public func setMovieReview(_ movieID: String, status: String) async throws -> Review? {
        struct Wrap: Decodable { let review: Review? }
        let resp: JavDBResponse<Wrap> = try await client.post(
            "/api/v1/movies/\(movieID)/reviews",
            form: ["status": status],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.review
    }

    /// Authenticated, uncached read: anonymous detail responses do not identify this user's mark.
    public func movieReview(_ movieID: String) async throws -> Review? {
        let resp: JavDBResponse<MovieDetailData> = try await client.get(
            "/api/v4/movies/\(movieID)", useToken: true, cachePolicy: .reloadIgnoringLocalCacheData)
        guard resp.isSuccess, let movie = resp.data?.movie else {
            throw JavDBError.apiError(action: resp.action, message: resp.message ?? "读取作品状态失败")
        }
        return movie.review
    }

    /// Toggle-off is DELETE of the real review ID, not another add-only POST.
    /// Protocol reference: FlanChanXwO/javdb-cli UserEndpoint.Unmark.
    public func updateMovieReview(_ movieID: String, status: String?) async throws -> String? {
        let account = client.token
        guard account?.isEmpty == false else {
            throw JavDBError.apiError(action: nil, message: "请先登录")
        }
        if let status {
            _ = try await setMovieReview(movieID, status: status)
        } else if let reviewID = try await movieReview(movieID)?.id {
            guard client.token == account else { throw CancellationError() }
            guard !reviewID.isEmpty, reviewID.allSatisfy({ $0.isNumber }) else {
                throw JavDBError.apiError(action: nil, message: "无法确认记录标识，请重试")
            }
            let resp: JavDBResponse<EmptyData> = try await client.delete(
                "/api/v1/movies/\(movieID)/reviews/\(reviewID)", useToken: true)
            guard resp.isSuccess else { throw JavDBError.apiError(action: resp.action, message: resp.message) }
        }
        // Read-after-write consistency; never turn nil into the requested ON state.
        for attempt in 0..<3 {
            guard client.token == account else { throw CancellationError() }
            let actual = try await movieReview(movieID)?.status
            guard client.token == account else { throw CancellationError() }
            if actual == status { return actual }
            if attempt < 2 { try await Task.sleep(nanoseconds: 250_000_000) }
        }
        throw JavDBError.apiError(action: nil, message: "状态写入后尚未确认，请重试或重新载入详情")
    }

    /// 相关片单（GET /api/v1/lists/related?movie_id=）
    public func relatedLists(_ movieID: String, page: Int = 1, limit: Int = 24) async throws -> [MovieList] {
        struct ListData: Decodable {
            let lists: [MovieList]?
            let currentPage: Int?
            enum CodingKeys: String, CodingKey {
                case lists
                case currentPage = "current_page"
            }
        }
        let resp: JavDBResponse<ListData> = try await client.get(
            "/api/v1/lists/related",
            query: ["movie_id": movieID, "page": "\(page)", "limit": "\(limit)"])
        return resp.data?.lists ?? []
    }

    /// 片单元数据（GET /api/v1/lists/{id}）只有名称/计数，没有影片。
    public func listInfo(_ id: String) async throws -> MovieList? {
        struct Wrap: Decodable { let list: MovieList? }
        let resp: JavDBResponse<Wrap> = try await client.get("/api/v1/lists/\(id)")
        return resp.data?.list
    }

    /// 片单影片：官方走 /api/v1/movies/tags?filter_by=0:l:{id}:
    public func listMovies(_ id: String, page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        try await moviesByTag(
            filterBy: "0:l:\(id):",
            type: "0",
            page: page,
            limit: limit,
            sortBy: "update"
        )
    }

    /// 系列影片：filter_by={type}:s:{id}:（type: 0有码 1无码 2欧美）
    public func seriesMovies(_ id: String, type: String = "0", page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        try await moviesByTag(
            filterBy: "\(type):s:\(id):",
            type: type,
            page: page,
            limit: limit,
            sortBy: "release"
        )
    }

    /// 番号前缀影片：官方接口 filter_by=0:c:{prefix}:，按番号数字倒序分页。
    public func moviesByNumber(_ number: String, page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        try await moviesByTag(
            filterBy: "0:c:\(number):",
            type: "0",
            page: page,
            limit: limit,
            sortBy: "digit",
            orderBy: "desc"
        )
    }

    /// 片商影片：filter_by=0:m:{id}:
    /// 片商影片：filter_by={type}:m:{id}:（type: 0有码 1无码 2欧美 3FC2）
    public func makerMovies(_ id: String, type: String = "0", page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        try await moviesByTag(
            filterBy: "\(type):m:\(id):",
            type: type,
            page: page,
            limit: limit,
            sortBy: "release"
        )
    }

    /// 导演影片：filter_by={type}:d:{id}:（type: 0有码 1无码 2欧美 3FC2）
    public func directorMovies(_ id: String, type: String = "0", page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        try await moviesByTag(
            filterBy: "\(type):d:\(id):",
            type: type,
            page: page,
            limit: limit,
            sortBy: "release"
        )
    }

    /// 兼容旧调用
    public func listDetail(_ id: String) async throws -> [Movie] {
        try await listMovies(id)
    }

    /// 关注的标签（GET /api/v1/following_tags）
    /// 标签（GET /api/v2/tags）
    /// Build 352 补：同 tagGroups，/api/v2/tags 已要求登录，改带 token。
    public func tags() async throws -> [Tag] {
        let resp: JavDBResponse<TagListData> = try await client.get("/api/v2/tags", useToken: true)
        return resp.data?.tags ?? []
    }

    /// 热门影评（GET /api/v1/reviews/hotly?period=）
    /// Build 356: the endpoint's ParameterInvalid drift is diagnosed —
    /// it now REQUIRES period (anonymous probe 2026-12-05: no period →
    /// ParameterInvalid「参数不能为空: period」). Verified values:
    /// week = current week, weekly = last week (reviews created
    /// 2026-11-23…28), monthly = last month (2026-11-02…28),
    /// all = all-time; unknown values fall back to week. The old
    /// parameterless call therefore always failed and the page silently
    /// showed nothing (the Build 341/342 `try? ?? []` swallow).
    /// page/limit 实测 2026-12-13 生效（period=week&page=2&limit=5
    /// 返回第二页 5 条，review 带 movie{id,number,title,thumb_url}）。
    public func hotReviews(period: HotReviewsPeriod = .week, page: Int = 1, limit: Int = 20) async throws -> [Review] {
        let resp: JavDBResponse<ReviewListData> = try await client.get(
            "/api/v1/reviews/hotly",
            query: ["period": period.rawValue, "page": "\(page)", "limit": "\(limit)"])
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.reviews ?? []
    }

    /// 文章列表（GET /api/v1/articles）
    public func articles(page: Int = 1) async throws -> [Article] {
        struct ArticleData: Decodable { let articles: [Article]? }
        let resp: JavDBResponse<ArticleData> = try await client.get("/api/v1/articles", query: ["page": "\(page)"])
        return resp.data?.articles ?? []
    }

    // MARK: - 登录 / 用户

    /// 登录验证码（POST /api/v1/auth/captcha，空 form；GET 是 404，必须 POST）。
    /// 2026-12-13 探针连测三次：返回 {captcha_type:"image", captcha_key:"32位",
    /// image:"base64 GIF 200x70", expires_in:300}。验证码一次性，登录失败须换新。
    public func fetchCaptcha() async throws -> (key: String, imageData: Data, expiresIn: Int) {
        struct CaptchaData: Decodable {
            let captchaType: String?
            let captchaKey: String?
            let image: String?
            let expiresIn: Int?

            enum CodingKeys: String, CodingKey {
                case image
                case captchaType = "captcha_type"
                case captchaKey = "captcha_key"
                case expiresIn = "expires_in"
            }
        }
        let resp: JavDBResponse<CaptchaData> = try await client.post("/api/v1/auth/captcha", form: [:])
        guard resp.isSuccess, let data = resp.data,
              let key = data.captchaKey, !key.isEmpty,
              let image = data.image,
              let imageData = Data(base64Encoded: image, options: .ignoreUnknownCharacters),
              !imageData.isEmpty else {
            throw JavDBError.apiError(action: resp.action, message: resp.message ?? "验证码获取失败")
        }
        return (key: key, imageData: imageData, expiresIn: data.expiresIn ?? 300)
    }

    /// 登录（POST /api/v1/sessions）
    /// 2026-12-13 探针实证：form 必须带 captcha + captcha_key，否则返回
    /// action=UpgradeRequired「请更新 App 到最新版本后再试」（与 app_version_number
    /// 无关，保持 1.9.28 不动）；验证码错返回 action=InvalidCaptcha
    /// 「验证码错误，请重新输入」；正确才进凭据校验。旧签名以默认参数保留兼容，
    /// 但无验证码的调用会被服务端拒绝，实际登录必须先 fetchCaptcha。
    public func login(
        username: String,
        password: String,
        captcha: String = "",
        captchaKey: String = ""
    ) async throws -> User {
        let deviceUUID = UUID().uuidString
        let form: [String: String] = [
            "username": username,
            "password": password,
            "captcha": captcha,
            "captcha_key": captchaKey,
            "device_uuid": deviceUUID,
            "device_name": "AVDB",
            "device_model": "iPhone",
            "platform": "ios",
            "system_version": "18.0",
            "app_channel": "official",
            "app_version": "official",
            "app_version_number": "1.9.28",
        ]
        let resp: JavDBResponse<SessionData> = try await client.post("/api/v1/sessions", form: form)
        guard resp.isSuccess, let token = resp.data?.token, let user = resp.data?.user else {
            throw JavDBError.apiError(action: resp.action, message: resp.message ?? "登录失败")
        }
        client.setToken(token)
        client.currentUser = user
        if let tags = resp.data?.followingTags {
            FollowingTagsStore.shared.replace(tags)
        } else {
            await FollowingTagsStore.shared.refreshFromServer()
        }
        return user
    }

    /// 设置 Token（用于 Token 登录）
    public func setToken(_ token: String) {
        client.setToken(token)
    }

    /// 登出
    public func logout() {
        client.setToken(nil)
        client.currentUser = nil
        Task { @MainActor in
            FollowingTagsStore.shared.clear()
        }
    }

    /// 用户信息（GET /api/v1/users，需 token）。关注列表不在此接口，需另走 batch_push。
    /// Profile validation must not wait for unrelated following-tags requests or
    /// mutate account stores before AppState checks its token epoch.
    public func profile() async throws -> User {
        let resp: JavDBResponse<UserData> = try await client.get("/api/v1/users", useToken: true)
        guard resp.isSuccess, let user = resp.data?.user else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return user
    }

    public func userInfo() async throws -> (user: User, followingTags: [FollowingTag]) {
        let resp: JavDBResponse<UserData> = try await client.get("/api/v1/users", useToken: true)
        guard resp.isSuccess, let user = resp.data?.user else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        client.currentUser = user
        let tags: [FollowingTag]
        if let cached = resp.data?.followingTags, !cached.isEmpty {
            tags = cached
        } else {
            tags = (try? await followingTags()) ?? []
        }
        FollowingTagsStore.shared.replace(tags)
        return (user, tags)
    }

    /// 最近浏览（GET /api/v1/users/recent_viewed）
    public func recentViewed() async throws -> [Movie] {
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v1/users/recent_viewed", useToken: true)
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    /// 批量移除最近浏览（POST /api/v1/users/batch_remove_recent_viewed）。
    /// 端点存在已实证（匿名请求返回 JWTVerificationError）；
    /// ⚠️ 字段名未实证（需登录态才能验）：按官方命名习惯用 movie_ids（逗号分隔字符串），
    /// 装机验收时若失败，优先核对字段名/分隔格式（如 ids、movie_id、JSON 数组）。
    @discardableResult
    public func batchRemoveRecentViewed(ids: [String]) async throws -> Bool {
        guard !ids.isEmpty else { return true }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/users/batch_remove_recent_viewed",
            form: ["movie_ids": ids.joined(separator: ",")],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    // MARK: - Build 371 batch removal (official 1.9.46 endpoints, reversed
    // from the official IPA strings; field names follow the proven
    // batch_destroy / batch_remove_recent_viewed form conventions and are
    // unverified against a logged-in account — callers fall back to
    // per-item removal when a batch call throws).

    /// 批量取消收藏演员（POST /api/v1/actors/batch_uncollection，form ids）
    @discardableResult
    public func batchUncollectActors(ids: [String]) async throws -> Bool {
        guard !ids.isEmpty else { return true }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/actors/batch_uncollection",
            form: ["ids": ids.joined(separator: ",")],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 批量移除想看/看过记录（POST /api/v1/users/batch_remove_reviews，form movie_ids）
    @discardableResult
    public func batchRemoveReviews(movieIDs: [String]) async throws -> Bool {
        guard !movieIDs.isEmpty else { return true }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/users/batch_remove_reviews",
            form: ["movie_ids": movieIDs.joined(separator: ",")],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 批量取消收藏片商/系列/导演/番号（POST /api/v1/users/batch_uncollect，
    /// form ids + type=maker|series|director|code）
    @discardableResult
    public func batchUncollect(type: String, ids: [String]) async throws -> Bool {
        guard !ids.isEmpty else { return true }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/users/batch_uncollect",
            form: ["ids": ids.joined(separator: ","), "type": type],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 逐个取消收藏（批量接口失败时的回退）：POST /api/v1/{makers|series|directors|codes}/{id}/collect_actions
    @discardableResult
    public func uncollectNamed(type: String, id: String) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/\(type)/\(id)/collect_actions",
            form: ["name": "uncollect"],
            useToken: true
        )
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 收藏的演员/番号/导演/片商/系列/片单（GET /api/v1/users/collected_*）
    public func collectedActors(page: Int = 1, limit: Int = 30, type: String = "all") async throws -> [Actor] {
        let resp: JavDBResponse<ActorListData> = try await client.get(
            "/api/v1/users/collected_actors", query: ["type": type, "page": "\(page)", "limit": "\(limit)"], useToken: true)
        return resp.data?.actors ?? []
    }
    public func collectedCodes(page: Int = 1, limit: Int = 24) async throws -> [Code] {
        struct CodeData: Decodable { let codes: [Code]? }
        let resp: JavDBResponse<CodeData> = try await client.get(
            "/api/v1/users/collected_codes", query: ["page": "\(page)", "limit": "\(limit)"], useToken: true)
        return resp.data?.codes ?? []
    }
    public func collectedDirectors(page: Int = 1, limit: Int = 24) async throws -> [Actor] {
        struct DirectorData: Decodable { let directors: [Actor]? }
        let resp: JavDBResponse<DirectorData> = try await client.get(
            "/api/v1/users/collected_directors", query: ["page": "\(page)", "limit": "\(limit)"], useToken: true)
        return resp.data?.directors ?? []
    }
    public func collectedMakers(page: Int = 1, limit: Int = 24) async throws -> [Actor] {
        struct MakerData: Decodable { let makers: [Actor]? }
        let resp: JavDBResponse<MakerData> = try await client.get(
            "/api/v1/users/collected_makers", query: ["page": "\(page)", "limit": "\(limit)"], useToken: true)
        return resp.data?.makers ?? []
    }
    public func collectedSeries(page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        struct SeriesData: Decodable { let series: [Movie]? }
        let resp: JavDBResponse<SeriesData> = try await client.get(
            "/api/v1/users/collected_series", query: ["page": "\(page)", "limit": "\(limit)"], useToken: true)
        return resp.data?.series ?? []
    }
    public func collectedLists(page: Int = 1, limit: Int = 24) async throws -> [MovieList] {
        struct ListData: Decodable { let lists: [MovieList]? }
        let resp: JavDBResponse<ListData> = try await client.get(
            "/api/v1/users/collected_lists", query: ["sort_by": "create", "page": "\(page)", "limit": "\(limit)"], useToken: true)
        return resp.data?.lists ?? []
    }

    /// 用户反馈（POST /api/v1/users/feedback）
    public func submitFeedback(content: String) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/users/feedback", form: ["content": content], useToken: true)
        return resp.isSuccess
    }

    /// 站内通知（GET /api/v1/users/notifications）— Build 356.
    /// Endpoint existence verified live 2026-12-05: anonymous calls
    /// return JWTVerificationError (route exists, login-gated), while
    /// sibling guesses (/api/v1/notifications, /users/messages,
    /// /users/notices) return 404. Payload shape needs a token, so the
    /// list wrapper tolerates the common collection keys and the screen
    /// is verified on device.
    public func notifications(page: Int = 1, limit: Int = 24) async throws -> [UserNotification] {
        struct NoticeData: Decodable {
            let items: [UserNotification]?
            enum CodingKeys: String, CodingKey {
                case notifications, list, items
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                items = try c.decodeIfPresent([UserNotification].self, forKey: .notifications)
                    ?? c.decodeIfPresent([UserNotification].self, forKey: .list)
                    ?? c.decodeIfPresent([UserNotification].self, forKey: .items)
            }
        }
        let resp: JavDBResponse<NoticeData> = try await client.get(
            "/api/v1/users/notifications",
            query: ["page": "\(page)", "limit": "\(limit)"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.items ?? []
    }

    /// 我的反馈列表（GET /api/v1/feedbacks）— Build 356. Existence
    /// verified live 2026-12-05 the same way as notifications
    /// (JWTVerificationError anonymously, not 404); payload shape is
    /// verified on device.
    public func myFeedbacks(page: Int = 1, limit: Int = 24) async throws -> [FeedbackThread] {
        struct FeedbackData: Decodable {
            let items: [FeedbackThread]?
            enum CodingKeys: String, CodingKey {
                case feedbacks, list, items
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                items = try c.decodeIfPresent([FeedbackThread].self, forKey: .feedbacks)
                    ?? c.decodeIfPresent([FeedbackThread].self, forKey: .list)
                    ?? c.decodeIfPresent([FeedbackThread].self, forKey: .items)
            }
        }
        let resp: JavDBResponse<FeedbackData> = try await client.get(
            "/api/v1/feedbacks",
            query: ["page": "\(page)", "limit": "\(limit)"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.items ?? []
    }

    /// 反馈详情（GET /api/v1/feedbacks/{id}）— Build 356. The /{id}
    /// route's existence is verified the same way; thread/reply field
    /// names follow the flexible FeedbackThread model.
    public func feedbackDetail(_ id: String) async throws -> FeedbackThread? {
        struct Wrap: Decodable { let feedback: FeedbackThread? }
        let resp: JavDBResponse<Wrap> = try await client.get(
            "/api/v1/feedbacks/\(id)", useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.feedback
    }

    /// 回复反馈（POST /api/v1/feedbacks/{id}/replies）— Build 356.
    /// INFERRED contract: the collection and detail routes are
    /// live-verified, but no reply route could be probed anonymously
    /// (GET on the replies path returns 404; POST cannot be probed
    /// without an account). Wired per the inferred REST shape and
    /// verified on device; the detail screen surfaces failures instead
    /// of pretending a reply was sent.
    public func replyFeedback(_ id: String, content: String) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/feedbacks/\(id)/replies",
            form: ["content": content],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    // MARK: - Build 381 official 1.9.47: magnet submissions / crack requests
    //
    // Endpoints and field clues are from the official 1.9.47 strings
    // (/api/v1/magnet_submissions[/], /api/v1/users/crack_requests,
    // /api/v1/users/batch_remove_crack_requests,
    // /api/v1/rankings/crack_requests, magnet_submit_* inputs,
    // crack_requests_count, movie_crack_request, app_crack_request_limit).
    // None of these payloads is login-verified: list wrappers tolerate
    // the common collection keys (and a bare array), form fields follow
    // the proven conventions of the sibling endpoints, and every screen
    // surfaces server errors instead of faking success.

    /// 提交磁鏈（POST /api/v1/magnet_submissions）。官方文案：審核通過後
    /// 出現在影片磁鏈列表；待審核可撤回，撤回不退當日額度。
    @discardableResult
    public func submitMagnet(movieID: String, name: String, link: String,
                             size: String, filesCount: String) async throws -> Bool {
        var form = ["movie_id": movieID, "name": name, "link": link]
        if !size.isEmpty { form["size"] = size }
        if !filesCount.isEmpty { form["files_count"] = filesCount }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/magnet_submissions", form: form, useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 我的磁鏈提交（GET /api/v1/magnet_submissions）
    public func myMagnetSubmissions(page: Int = 1, limit: Int = 24) async throws -> [MagnetSubmission] {
        struct SubmissionData: Decodable {
            let items: [MagnetSubmission]?
            enum CodingKeys: String, CodingKey {
                case magnetSubmissions = "magnet_submissions"
                case submissions, list, items
            }
            init(from decoder: Decoder) throws {
                if let bare = try? [MagnetSubmission](from: decoder) {
                    items = bare
                    return
                }
                let c = try decoder.container(keyedBy: CodingKeys.self)
                items = try c.decodeIfPresent([MagnetSubmission].self, forKey: .magnetSubmissions)
                    ?? c.decodeIfPresent([MagnetSubmission].self, forKey: .submissions)
                    ?? c.decodeIfPresent([MagnetSubmission].self, forKey: .list)
                    ?? c.decodeIfPresent([MagnetSubmission].self, forKey: .items)
            }
        }
        let resp: JavDBResponse<SubmissionData> = try await client.get(
            "/api/v1/magnet_submissions",
            query: ["page": "\(page)", "limit": "\(limit)"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return resp.data?.items ?? []
    }

    /// 撤回待審核的磁鏈提交（POST /api/v1/magnet_submissions/{id}/withdraw，
    /// 失敗時回退 DELETE /api/v1/magnet_submissions/{id}）。官方文案：
    /// 撤回後刪除且不退當日額度。
    @discardableResult
    public func withdrawMagnetSubmission(_ id: String) async throws -> Bool {
        do {
            let resp: JavDBResponse<EmptyData> = try await client.post(
                "/api/v1/magnet_submissions/\(id)/withdraw", form: [:], useToken: true)
            guard resp.isSuccess else {
                throw JavDBError.apiError(action: resp.action, message: resp.message)
            }
            return true
        } catch {
            let resp: JavDBResponse<EmptyData> = try await client.delete(
                "/api/v1/magnet_submissions/\(id)", useToken: true)
            guard resp.isSuccess else {
                throw JavDBError.apiError(action: resp.action, message: resp.message)
            }
            return true
        }
    }

    /// 我的求LTX破解（GET /api/v1/users/crack_requests）
    public func myCrackRequests(page: Int = 1, limit: Int = 24) async throws -> [CrackRequestEntry] {
        try await crackRequestList(
            path: "/api/v1/users/crack_requests", page: page, limit: limit)
    }

    /// 求破解榜（GET /api/v1/rankings/crack_requests）：有碼 Top 60 按
    /// 投票排序，LTX 破解上線後自動移除（官方文案）。
    public func crackRequestRanking(page: Int = 1, limit: Int = 60) async throws -> [CrackRequestEntry] {
        try await crackRequestList(
            path: "/api/v1/rankings/crack_requests", page: page, limit: limit)
    }

    private func crackRequestList(path: String, page: Int, limit: Int) async throws -> [CrackRequestEntry] {
        struct CrackData: Decodable {
            let items: [CrackRequestEntry]?
            enum CodingKeys: String, CodingKey {
                case crackRequests = "crack_requests"
                case list, items, movies
            }
            init(from decoder: Decoder) throws {
                if let bare = try? [CrackRequestEntry](from: decoder) {
                    items = bare
                    return
                }
                let c = try decoder.container(keyedBy: CodingKeys.self)
                items = try c.decodeIfPresent([CrackRequestEntry].self, forKey: .crackRequests)
                    ?? c.decodeIfPresent([CrackRequestEntry].self, forKey: .list)
                    ?? c.decodeIfPresent([CrackRequestEntry].self, forKey: .items)
                    ?? c.decodeIfPresent([CrackRequestEntry].self, forKey: .movies)
            }
        }
        let resp: JavDBResponse<CrackData> = try await client.get(
            path,
            query: ["page": "\(page)", "limit": "\(limit)"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        let items = resp.data?.items ?? []
        rememberMovies(items.compactMap(\.movie))
        return items
    }

    /// 想看破解版（POST /api/v1/users/crack_requests，form movie_id）。
    /// LTX 資源上線時官方經站內通知紅點提醒。
    @discardableResult
    public func requestCrack(movieID: String) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/users/crack_requests",
            form: ["movie_id": movieID],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 取消求破解（POST /api/v1/users/batch_remove_crack_requests，
    /// form movie_ids 逗號分隔——沿用 batch_remove_reviews 的已證慣例，
    /// 欄位名未經登入態實證）。
    @discardableResult
    public func batchRemoveCrackRequests(movieIDs: [String]) async throws -> Bool {
        guard !movieIDs.isEmpty else { return true }
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v1/users/batch_remove_crack_requests",
            form: ["movie_ids": movieIDs.joined(separator: ",")],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        return true
    }

    /// 標記站內通知已讀（POST /api/v2/users/read_notifications，官方
    /// 1.9.47 strings）。失敗不阻斷通知列表本身，呼叫端自行忽略。
    @discardableResult
    public func markNotificationsRead() async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post(
            "/api/v2/users/read_notifications", form: [:], useToken: true)
        return resp.isSuccess
    }

    /// 我想看 / 我看过（GET /api/v2/users/review_movies?status=want_watch|watched）
    public func reviewMovies(status: String, page: Int = 1, limit: Int = 24) async throws -> [Movie] {
        let resp: JavDBResponse<MovieListData> = try await client.get(
            "/api/v2/users/review_movies",
            query: ["status": status, "page": "\(page)", "limit": "\(min(limit, 50))"],
            useToken: true)
        guard resp.isSuccess else {
            throw JavDBError.apiError(action: resp.action, message: resp.message)
        }
        let movies = resp.data?.movies ?? []
        rememberMovies(movies)
        return movies
    }

    /// 某用户的影评（GET /api/v2/users/{id}/reviews）
    /// Build 352 补：2026-11-21 复查实测该接口匿名已回 JWTVerificationError，改带 token。
    public func userReviews(_ userID: Int) async throws -> [Review] {
        let resp: JavDBResponse<ReviewListData> = try await client.get(
            "/api/v2/users/\(userID)/reviews", useToken: true)
        return resp.data?.reviews ?? []
    }

    // MARK: - 上报 / 广告 / 其它

    /// 启动配置（GET /api/v1/startup）
    public func startup() async throws -> StartupData {
        let resp: JavDBResponse<StartupData> = try await client.get("/api/v1/startup")
        return resp.data ?? StartupData(splashAd: nil, user: nil, backupDomainsData: nil, recentKeywords: nil, recentMagnetKeywords: nil)
    }

    /// 关于（GET /api/v1/about）
    /// 实测 2026-12-13：data 为分组数组 [[{name,meta,url}...]...]
    /// （组0 官网/永久/App安装，组1 其他可用网址1-7，组2 Telegram），
    /// 旧 {content} 解码恒失败、关于页一直空白。保留 content 纯文本
    /// 形态作兜底，两种 data 形状都收。
    public func about() async throws -> AboutContent {
        let resp: JavDBResponse<AboutContent> = try await client.get("/api/v1/about")
        return resp.data ?? AboutContent(groups: [], plainText: nil)
    }

    /// 帮助（GET /api/v1/helps）
    public func helps() async throws -> [Article] {
        struct HelpData: Decodable { let helps: [Article]? }
        let resp: JavDBResponse<HelpData> = try await client.get("/api/v1/helps")
        return resp.data?.helps ?? []
    }

    /// 广告（GET /api/v1/ads）
    public func ads() async throws -> StartupData.SplashAd.AdInfo? {
        struct AdData: Decodable { let ad: StartupData.SplashAd.AdInfo? }
        let resp: JavDBResponse<AdData> = try await client.get("/api/v1/ads")
        return resp.data?.ad
    }

    /// 上报影片播放（POST /api/v1/logs/movie_played）
    public func reportMoviePlayed(movieID: String, sourceID: Int? = nil) async throws -> Bool {
        var form = ["movie_id": movieID]
        if let sid = sourceID { form["source_id"] = "\(sid)" }
        let resp: JavDBResponse<EmptyData> = try await client.post("/api/v1/logs/movie_played", form: form, useToken: true)
        return resp.isSuccess
    }

    /// 上报激活（POST /api/v2/logs/activated）
    public func reportActivated() async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.post("/api/v2/logs/activated", form: [:], useToken: true)
        return resp.isSuccess
    }

    /// 磁力应用（GET /api/v1/magnet_apps）
    public func magnetApps() async throws -> [MagnetApp] {
        struct AppData: Decodable { let apps: [MagnetApp]? }
        let resp: JavDBResponse<AppData> = try await client.get("/api/v1/magnet_apps")
        return resp.data?.apps ?? []
    }

    /// 番号详情（GET /api/v1/codes/{id}）
    /// Build 352 补：匿名无从取得 code id 实测，与 makers/directors 详情同族一并改带 token。
    public func codeDetail(_ id: String) async throws -> Code? {
        struct CodeData: Decodable { let code: Code? }
        let resp: JavDBResponse<CodeData> = try await client.get("/api/v1/codes/\(id)", useToken: true)
        return resp.data?.code
    }

    /// 番号收藏动作（GET /api/v1/codes/{id}/collect_actions）
    public func codeCollectActions(_ id: String) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.get(
            "/api/v1/codes/\(id)/collect_actions", useToken: true)
        return resp.isSuccess
    }

    // MARK: - 会员 / 钱包

    /// 会员计划 v3（GET /api/v3/plans）
    public func plansV3() async throws -> [Plan] {
        struct PlanData: Decodable { let plans: [Plan]? }
        let resp: JavDBResponse<PlanData> = try await client.get("/api/v3/plans")
        return resp.data?.plans ?? []
    }

    /// 会员计划 v4（GET /api/v4/plans）
    public func plansV4() async throws -> [Plan] {
        struct PlanData: Decodable { let plans: [Plan]? }
        let resp: JavDBResponse<PlanData> = try await client.get("/api/v4/plans")
        return resp.data?.plans ?? []
    }

    /// 支付订单（GET /api/v2/plans/payment_order）
    public func paymentOrder(planID: Int) async throws -> String? {
        struct OrderData: Decodable { let orderID: String? }
        let resp: JavDBResponse<OrderData> = try await client.get(
            "/api/v2/plans/payment_order", query: ["plan_id": "\(planID)"], useToken: true)
        return resp.data?.orderID
    }

    /// 钱包（GET /api/v1/wallets）
    public func wallet() async throws -> Wallet {
        let resp: JavDBResponse<Wallet> = try await client.get("/api/v1/wallets", useToken: true)
        return resp.data ?? Wallet(balance: nil, coin: nil, totalIncome: nil, pendingIncome: nil)
    }

    /// 提现（GET /api/v2/wallets/withdraw）
    public func withdraw(amount: Double) async throws -> Bool {
        let resp: JavDBResponse<EmptyData> = try await client.get(
            "/api/v2/wallets/withdraw", query: ["amount": "\(amount)"], useToken: true)
        return resp.isSuccess
    }

    /// 提现记录（GET /api/v1/wallets/withdraw_logs）
    public func withdrawLogs() async throws -> [[String: String]] {
        struct LogsData: Decodable { let logs: [[String: String]]? }
        let resp: JavDBResponse<LogsData> = try await client.get(
            "/api/v1/wallets/withdraw_logs", useToken: true)
        return resp.data?.logs ?? []
    }
}

// MARK: - 辅助响应 data 结构

/// 标签列表
public struct TagListData: Decodable {
    public let tags: [Tag]?
}

/// 演员列表
public struct ActorListData: Decodable {
    public let actors: [Actor]?
}

/// 分类搜索结果项（系列/片商/导演，字段统一 id/name/videos_count）
public struct NamedResult: Decodable, Identifiable, Hashable {
    public let id: String
    public let name: String?
    public let videosCount: Int?

    enum CodingKeys: String, CodingKey {
        case id, name
        case videosCount = "videos_count"
    }
}

/// 分类搜索响应（兼容 series/makers/directors 三字段名）
public struct NamedListData: Decodable {
    public let items: [NamedResult]?

    enum CodingKeys: String, CodingKey {
        case series, makers, directors, codes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([NamedResult].self, forKey: .series)
            ?? c.decodeIfPresent([NamedResult].self, forKey: .makers)
            ?? c.decodeIfPresent([NamedResult].self, forKey: .directors)
            ?? c.decodeIfPresent([NamedResult].self, forKey: .codes)
    }
}

/// 影评列表
public struct ReviewListData: Decodable {
    public let reviews: [Review]?
}

/// 字符串列表
public struct StringListData: Codable {
    public let items: [String]?

    enum CodingKeys: String, CodingKey {
        case items
    }
}
