//
//  Movie.swift
//  AVDB
//
//  影片及相关数据模型（snake_case 字段，兼容 API 返回值）。
//

import Foundation

/// 影片通用模型
// Build 351: enrichment feed DTOs live with the models (not in the
// feed client) so the model layer stays self-contained — several
// regression harnesses compile Movie.swift on its own.
struct MovieEnrichment: Decodable {
    let javdbID: String
    let code: String?
    let plot: String?
    let plotSource: String?
    let director: String?
    let maker: String?
    let series: String?
    let durationMin: Int?
    let score: Double?
    let scoreSource: String?
    let stills: [String]?
    let trailerURL: String?
    let coverHiresURL: String?
    let enrichedAt: String?
    enum CodingKeys: String, CodingKey {
        case code, plot, director, maker, series, stills, score
        case javdbID = "javdb_id"
        case plotSource = "plot_source"
        case durationMin = "duration_min"
        case scoreSource = "score_source"
        case trailerURL = "trailer_url"
        case coverHiresURL = "cover_hires_url"
        case enrichedAt = "enriched_at"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        javdbID = JSONFlex.string(c, .javdbID) ?? ""
        code = try? c.decode(String.self, forKey: .code)
        plot = try? c.decode(String.self, forKey: .plot)
        plotSource = try? c.decode(String.self, forKey: .plotSource)
        director = try? c.decode(String.self, forKey: .director)
        maker = try? c.decode(String.self, forKey: .maker)
        series = try? c.decode(String.self, forKey: .series)
        durationMin = JSONFlex.int(c, .durationMin)
        score = JSONFlex.double(c, .score)
        scoreSource = try? c.decode(String.self, forKey: .scoreSource)
        stills = try? c.decode([String].self, forKey: .stills)
        trailerURL = try? c.decode(String.self, forKey: .trailerURL)
        coverHiresURL = try? c.decode(String.self, forKey: .coverHiresURL)
        enrichedAt = try? c.decode(String.self, forKey: .enrichedAt)
    }
}

struct ActorEnrichment: Decodable {
    let javdbID: String?
    let name: String
    let birthday: String?
    let heightCM: Int?
    let bust: String?
    let waist: String?
    let hip: String?
    let cup: String?
    let birthplace: String?
    let bio: String?
    let avatarHires: String?
    let enrichedAt: String?
    enum CodingKeys: String, CodingKey {
        case name, birthday, cup, birthplace, bio
        case javdbID = "javdb_id"
        case heightCM = "height_cm"
        case bust, waist, hip
        case avatarHires = "avatar_hires"
        case enrichedAt = "enriched_at"
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        javdbID = JSONFlex.string(c, .javdbID)
        name = JSONFlex.string(c, .name) ?? ""
        birthday = JSONFlex.string(c, .birthday)
        heightCM = JSONFlex.int(c, .heightCM)
        bust = JSONFlex.string(c, .bust)
        waist = JSONFlex.string(c, .waist)
        hip = JSONFlex.string(c, .hip)
        cup = JSONFlex.string(c, .cup)
        birthplace = try? c.decode(String.self, forKey: .birthplace)
        bio = try? c.decode(String.self, forKey: .bio)
        avatarHires = try? c.decode(String.self, forKey: .avatarHires)
        enrichedAt = try? c.decode(String.self, forKey: .enrichedAt)
    }
}

extension MovieEnrichment {
    /// The pipeline's upscaled covers live on the user's VPS static
    /// host (one file per movie id, nothing else is served there).
    /// Only a cover_hires_url with this exact shape is trusted.
    static func isEnrichmentCover(_ value: String) -> Bool {
        guard let url = URL(string: value),
              url.scheme == "http" || url.scheme == "https",
              url.host?.lowercased() == "163.47.40.207", url.port == 8901,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return false }
        let path = url.path
        guard path.hasSuffix(".jpg"), !path.dropFirst().contains("/") else { return false }
        return true
    }
}

public struct Movie: Decodable, Identifiable, Hashable {
    public init(
        id: String,
        type: String? = nil,
        number: String? = nil,
        title: String? = nil,
        thumbURL: String? = nil,
        coverURL: String? = nil
    ) {
        self.id = id
        self.type = type
        self.number = number
        self.numberLetter = nil
        self.title = title
        self.originalURL = nil
        self.originTitle = nil
        self.summary = nil
        self.desc = nil
        self.thumbURL = thumbURL
        self.coverURL = coverURL
        self.duration = nil
        self.score = nil
        self.rating = nil
        self.releaseDate = nil
        self.magnetsCount = nil
        self.firstMagnets = nil
        self.crackModelKey = nil
        self.hasLTXMagnets = nil
        self.crackRequestsCount = nil
        self.crackRequested = nil
        self.canPlay = nil
        self.playSubtitle = nil
        self.hasPreviewVideo = nil
        self.hasCnsub = nil
        self.hasPreviewImages = nil
        self.tags = nil
        self.category = nil
        self.actors = nil
        self.actorNames = nil
        self.makerID = nil
        self.makerName = nil
        self.directorID = nil
        self.directorName = nil
        self.publisherID = nil
        self.publisherName = nil
        self.seriesID = nil
        self.seriesName = nil
        self.fileSize = nil
        self.reviewsCount = nil
        self.commentsCount = nil
        self.wantWatchCount = nil
        self.watchedCount = nil
        self.newMagnets = nil
        self.hasNewMagnets = false
        self.previewImages = nil
        self.playSources = nil
        self.previewVideoURL = nil
        self.relativeMovies = nil
        self.actorMovies = nil
        self.review = nil
    }
    public let id: String
    public private(set) var type: String?

    /// List endpoints omit `type`; retain the explicit request catalog, never guess from artwork.
    public func withCatalogType(_ catalog: String?) -> Movie {
        guard type == nil || type?.isEmpty == true, let catalog, ["0", "1", "2", "3"].contains(catalog) else { return self }
        var copy = self
        copy.type = catalog
        return copy
    }
    // Bound source record retained separately from primary API metadata.
    var catalogueMetadata: ScrapedMetadata? = nil
    /// Build 351: upscaled cover published by the server enrichment
    /// pipeline (feed cover_hires_url). Not a display field by itself:
    /// DetailPosterResolver admits it as a poster candidate ranked above
    /// the plain cover_url but below any genuine HD source. Nil for
    /// almost every movie; never decoded from the JavDB payload.
    var enrichmentCoverURL: String? = nil
    func withCatalogueMetadata(_ metadata: ScrapedMetadata) -> Movie {
        guard let number, let key = CatalogueIdentity.key(number), key == CatalogueIdentity.key(metadata.number),
              !["1", "2", "3", "4"].contains(type ?? "") else { return self }
        var copy = self
        copy.catalogueMetadata = metadata
        if title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false { copy.title = metadata.title }
        if summary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false && desc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false { copy.summary = metadata.summary }
        if thumbURL?.isEmpty != false { copy.thumbURL = metadata.poster }
        if coverURL?.isEmpty != false { copy.coverURL = metadata.cover }
        if duration == nil { copy.duration = metadata.duration }
        if releaseDate?.isEmpty != false { copy.releaseDate = metadata.releaseDate }
        if actorNames?.isEmpty != false && actors?.isEmpty != false { copy.actorNames = metadata.actorNames }
        if makerName?.isEmpty != false { copy.makerName = metadata.maker }
        if publisherName?.isEmpty != false { copy.publisherName = metadata.publisher }
        if seriesName?.isEmpty != false { copy.seriesName = metadata.series }
        return copy
    }
    /// Build 351: fill-empty merge of a server enrichment feed entry
    /// (EnrichmentFeedClient) — the same contract as withCatalogueMetadata:
    /// a field the native record already carries is never overwritten.
    /// Stills merge with dedup instead of only filling an empty list,
    /// because the payload's own stills and DMM's overlap only partly.
    func mergingEnrichment(_ enrichment: MovieEnrichment) -> Movie {
        guard enrichment.javdbID == id else { return self }
        var copy = self
        if summary?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
            && desc?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false,
           let plot = enrichment.plot, !plot.isEmpty { copy.summary = plot }
        if directorName?.isEmpty != false, let director = enrichment.director, !director.isEmpty { copy.directorName = director }
        if makerName?.isEmpty != false, let maker = enrichment.maker, !maker.isEmpty { copy.makerName = maker }
        if seriesName?.isEmpty != false, let series = enrichment.series, !series.isEmpty { copy.seriesName = series }
        if score == nil, let value = enrichment.score, value > 0 { copy.score = value }
        if duration == nil, let minutes = enrichment.durationMin, minutes > 0 { copy.duration = minutes }
        if let stills = enrichment.stills, !stills.isEmpty {
            var seen = Set((previewImages ?? []).map { $0.largeURL ?? $0.thumbURL ?? "" })
            var merged = previewImages ?? []
            for url in stills where seen.insert(url).inserted {
                merged.append(PreviewImage(thumbURL: url, largeURL: url))
            }
            if merged.count != (previewImages ?? []).count { copy.previewImages = merged }
        }
        if previewVideoURL?.isEmpty != false, let trailer = enrichment.trailerURL, !trailer.isEmpty { copy.previewVideoURL = trailer }
        if let hires = enrichment.coverHiresURL, MovieEnrichment.isEnrichmentCover(hires) {
            copy.enrichmentCoverURL = hires
        }
        return copy
    }
    public let number: String?
    public let numberLetter: String?
    public private(set) var title: String?
    public let originalURL: String?
    public let originTitle: String?
    public private(set) var summary: String?
    public let desc: String?
    public private(set) var thumbURL: String?
    public private(set) var coverURL: String?
    public private(set) var duration: Int?
    public private(set) var score: Double?
    public let rating: Double?
    public private(set) var releaseDate: String?

    public let magnetsCount: Int?
    /// Build 356: list payloads carry `first_magnets` as the literal
    /// strings "today" / "yesterday" (verified live 2026-12-05 against
    /// /api/v1/movies/latest, three rounds) — the server's own
    /// first-seed-day marker behind the official 「今日首種/昨日首種」 badge.
    public let firstMagnets: String?
    /// Build 356: `crack_model` object ({key, name}) from list payloads;
    /// only the key is kept ("ltx" is the LTX crack line). Null for
    /// ordinary releases.
    public let crackModelKey: String?
    /// Build 381 (official 1.9.47): list payloads mark movies carrying an
    /// LTX magnet (「含LTX磁鏈」). The exact key is not login-verified, so
    /// decoding accepts the strings-evidenced `ltx_magnets` plus the
    /// sibling spellings, as bool / count / list.
    public let hasLTXMagnets: Bool?
    /// Build 381: 求破解 vote count (`crack_requests_count`, strings).
    public let crackRequestsCount: Int?
    /// Build 381: whether this account already asked for a crack
    /// (`movie_crack_request`, strings; bool or object tolerated).
    public let crackRequested: Bool?
    public let canPlay: Bool?
    public let playSubtitle: String?
    public let hasPreviewVideo: Bool?
    public let hasCnsub: Bool?
    public let hasPreviewImages: Bool?

    public let tags: [Tag]?
    public let category: String?
    public private(set) var actors: [Actor]?
    public private(set) var actorNames: [String]?

    public let makerID: String?
    public private(set) var makerName: String?
    public let directorID: String?
    public private(set) var directorName: String?
    public let publisherID: String?
    public private(set) var publisherName: String?
    public let seriesID: String?
    public private(set) var seriesName: String?

    public let fileSize: Int?
    public let reviewsCount: Int?
    public let commentsCount: Int?
    public let wantWatchCount: Int?
    public let watchedCount: Int?

    public let newMagnets: [Magnet]?
    public let hasNewMagnets: Bool
    public private(set) var previewImages: [PreviewImage]?
    public let playSources: [PlaySource]?
    public private(set) var previewVideoURL: String?
    public let relativeMovies: [Movie]?
    public let actorMovies: [Movie]?
    public let review: Review?

    // 派生字段
    /// Build 330: merge detail cover / actors / CID-bearing fields into a
    /// ranking-list movie so DetailPosterResolver can run with the same inputs
    /// as the iPhone detail page. Never copies `small_covers` into coverURL.
    func mergingHeroDetail(_ detail: Movie) -> Movie {
        guard detail.id == id else { return self }
        var copy = self
        if let cover = detail.coverURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cover.isEmpty, !cover.contains("/small_covers/") {
            copy.coverURL = cover
        }
        if let thumb = detail.thumbURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !thumb.isEmpty, (copy.thumbURL == nil || copy.thumbURL?.isEmpty == true) {
            copy.thumbURL = thumb
        }
        if let actors = detail.actors, !actors.isEmpty, (copy.actors ?? []).isEmpty {
            copy.actors = actors
        }
        if let names = detail.actorNames, !names.isEmpty, (copy.actorNames ?? []).isEmpty {
            copy.actorNames = names
        }
        if copy.type == nil || copy.type?.isEmpty == true, let type = detail.type, !type.isEmpty {
            copy.type = type
        }
        if copy.catalogueMetadata == nil, let meta = detail.catalogueMetadata {
            copy.catalogueMetadata = meta
        }
        return copy
    }

    /// Build 331: field-level merge by movie id. `self` is the latest raw
    /// ranking DTO (rank / title / score etc. follow it); non-empty enriched
    /// cover / thumb / actors / type / CID-bearing catalogue metadata from the
    /// previously merged hero record are never overwritten by the sparse DTO.
    func preservingHeroEnrichment(from enriched: Movie) -> Movie {
        guard enriched.id == id else { return self }
        var copy = self
        if let cover = enriched.coverURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cover.isEmpty, !cover.contains("/small_covers/") {
            copy.coverURL = cover
        }
        if (copy.thumbURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let thumb = enriched.thumbURL, !thumb.isEmpty {
            copy.thumbURL = thumb
        }
        if let actors = enriched.actors, !actors.isEmpty { copy.actors = actors }
        if let names = enriched.actorNames, !names.isEmpty { copy.actorNames = names }
        if let type = enriched.type, !type.isEmpty { copy.type = type }
        if let meta = enriched.catalogueMetadata { copy.catalogueMetadata = meta }
        return copy
    }

    public var displayTitle: String { title ?? number ?? "未知影片" }
    public var displayNumber: String { number ?? id }

    /// 官方番号前缀：`filter_by={type}:c:{prefix}:`（IPX-123 → IPX，Tushy.2026.08.16 → Tushy）
    public var codePrefix: String {
        let n = displayNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = CatalogueIdentity.parts(n), parsed.prefix.contains(where: { $0.isNumber }) { return parsed.prefix }
        if let letter = numberLetter, !letter.isEmpty { return letter }
        if let parsed = CatalogueIdentity.parts(n) { return parsed.prefix }
        if let r = n.range(of: #"^[A-Za-z]+"#, options: .regularExpression) {
            return String(n[r])
        }
        return n
    }

    public var catalogType: String {
        let t = type ?? "0"
        return t.isEmpty ? "0" : t
    }
    public var scoreText: String {
        guard let s = score, s > 0 else { return "N/A" }
        return String(format: "%.2f", s)
    }

    /// 高清官方封面（DMM/MGS 直链，无水印），作为详情页大开图首选。
    public var hdCoverURL: String? {
        CoverURLBuilder.coverURLs(for: number).poster
    }
    public var hdBackdropURL: String? {
        CoverURLBuilder.coverURLs(for: number).backdrop
    }

    enum CodingKeys: String, CodingKey {
        case id, type, number, title, summary, desc, duration, score, rating, category
        case numberLetter = "number_letter"
        case originalURL = "original_url"
        case originTitle = "origin_title"
        case thumbURL = "thumb_url"
        case coverURL = "cover_url"
        case releaseDate = "release_date"
        case magnetsCount = "magnets_count"
        case firstMagnets = "first_magnets"
        case crackModel = "crack_model"
        case ltxMagnets = "ltx_magnets"
        case hasLtxMagnets = "has_ltx_magnets"
        case ltxMagnetsCount = "ltx_magnets_count"
        case crackRequestsCount = "crack_requests_count"
        case movieCrackRequest = "movie_crack_request"
        case crackRequestedAlt = "crack_requested"
        case canPlay = "can_play"
        case playSubtitle = "play_subtitle"
        case hasPreviewVideo = "has_preview_video"
        case hasCnsub = "has_cnsub"
        case hasPreviewImages = "has_preview_images"
        case tags, actors
        case actorNames = "actor_names"
        case makerID = "maker_id"
        case makerName = "maker_name"
        case directorID = "director_id"
        case directorName = "director_name"
        case publisherID = "publisher_id"
        case publisherName = "publisher_name"
        case seriesID = "series_id"
        case seriesName = "series_name"
        case fileSize = "file_size"
        case reviewsCount = "reviews_count"
        case commentsCount = "comments_count"
        case wantWatchCount = "want_watch_count"
        case watchedCount = "watched_count"
        case newMagnets = "new_magnets"
        case previewImages = "preview_images"
        case playSources = "play_sources"
        case previewVideoURL = "preview_video_url"
        case relativeMovies = "relative_movies"
        case actorMovies = "actor_movies"
        case review
        case maker, director, publisher, series
    }

    /// Build 356: `crack_model` arrives as {"key": "ltx", "name": "LTX"}
    /// (verified live 2026-12-05); tolerate a bare string too.
    private struct CrackModelRef: Decodable {
        let key: String?

        enum CodingKeys: String, CodingKey { case key }

        init(from decoder: Decoder) throws {
            if let c = try? decoder.container(keyedBy: CodingKeys.self) {
                key = try? c.decode(String.self, forKey: .key)
            } else if let s = try? decoder.singleValueContainer().decode(String.self) {
                key = s
            } else {
                key = nil
            }
        }
    }

    private struct NamedRef: Decodable {
        let id: String?
        let name: String?

        enum CodingKeys: String, CodingKey { case id, name }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = JSONFlex.string(c, .id)
            name = try? c.decode(String.self, forKey: .name)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? ""
        type = JSONFlex.string(c, .type)
        number = JSONFlex.string(c, .number)
        numberLetter = JSONFlex.string(c, .numberLetter)
        title = try? c.decode(String.self, forKey: .title)
        originalURL = try? c.decode(String.self, forKey: .originalURL)
        originTitle = try? c.decode(String.self, forKey: .originTitle)
        summary = try? c.decode(String.self, forKey: .summary)
        desc = try? c.decode(String.self, forKey: .desc)
        thumbURL = try? c.decode(String.self, forKey: .thumbURL)
        coverURL = try? c.decode(String.self, forKey: .coverURL)
        duration = JSONFlex.int(c, .duration)
        score = JSONFlex.double(c, .score)
        rating = JSONFlex.double(c, .rating)
        releaseDate = JSONFlex.string(c, .releaseDate)
        magnetsCount = JSONFlex.int(c, .magnetsCount)
        firstMagnets = JSONFlex.string(c, .firstMagnets)
        crackModelKey = (try? c.decode(CrackModelRef.self, forKey: .crackModel))?.key
        // Build 381: `ltx_magnets` may arrive as bool, count or list.
        if let flag = JSONFlex.bool(c, .ltxMagnets) ?? JSONFlex.bool(c, .hasLtxMagnets) {
            hasLTXMagnets = flag
        } else if let count = JSONFlex.int(c, .ltxMagnets) ?? JSONFlex.int(c, .ltxMagnetsCount) {
            hasLTXMagnets = count > 0
        } else if let list = try? c.decode([Magnet].self, forKey: .ltxMagnets) {
            hasLTXMagnets = !list.isEmpty
        } else {
            hasLTXMagnets = nil
        }
        crackRequestsCount = JSONFlex.int(c, .crackRequestsCount)
        if let flag = JSONFlex.bool(c, .movieCrackRequest) ?? JSONFlex.bool(c, .crackRequestedAlt) {
            crackRequested = flag
        } else if c.contains(.movieCrackRequest),
                  (try? c.decodeNil(forKey: .movieCrackRequest)) != true {
            // An object payload means a request record exists.
            crackRequested = true
        } else {
            crackRequested = nil
        }
        canPlay = JSONFlex.bool(c, .canPlay)
        playSubtitle = JSONFlex.string(c, .playSubtitle)
        hasPreviewVideo = JSONFlex.bool(c, .hasPreviewVideo)
        hasCnsub = JSONFlex.bool(c, .hasCnsub)
        hasPreviewImages = JSONFlex.bool(c, .hasPreviewImages)
        tags = try? c.decode([Tag].self, forKey: .tags)
        category = JSONFlex.string(c, .category)
        actors = try? c.decode([Actor].self, forKey: .actors)
        actorNames = try? c.decode([String].self, forKey: .actorNames)
        var makerID = JSONFlex.string(c, .makerID)
        var makerName = try? c.decode(String.self, forKey: .makerName)
        var directorID = JSONFlex.string(c, .directorID)
        var directorName = try? c.decode(String.self, forKey: .directorName)
        var publisherID = JSONFlex.string(c, .publisherID)
        var publisherName = try? c.decode(String.self, forKey: .publisherName)
        var seriesID = JSONFlex.string(c, .seriesID)
        var seriesName = try? c.decode(String.self, forKey: .seriesName)
        if let ref = try? c.decode(NamedRef.self, forKey: .maker) {
            if makerID == nil || makerID?.isEmpty == true { makerID = ref.id }
            if makerName == nil || makerName?.isEmpty == true { makerName = ref.name }
        }
        if let ref = try? c.decode(NamedRef.self, forKey: .director) {
            if directorID == nil || directorID?.isEmpty == true { directorID = ref.id }
            if directorName == nil || directorName?.isEmpty == true { directorName = ref.name }
        }
        if let ref = try? c.decode(NamedRef.self, forKey: .publisher) {
            if publisherID == nil || publisherID?.isEmpty == true { publisherID = ref.id }
            if publisherName == nil || publisherName?.isEmpty == true { publisherName = ref.name }
        }
        if let ref = try? c.decode(NamedRef.self, forKey: .series) {
            if seriesID == nil || seriesID?.isEmpty == true { seriesID = ref.id }
            if seriesName == nil || seriesName?.isEmpty == true { seriesName = ref.name }
        }
        self.makerID = makerID
        self.makerName = makerName
        self.directorID = directorID
        self.directorName = directorName
        self.publisherID = publisherID
        self.publisherName = publisherName
        self.seriesID = seriesID
        self.seriesName = seriesName
        fileSize = JSONFlex.int(c, .fileSize)
        reviewsCount = JSONFlex.int(c, .reviewsCount)
        commentsCount = JSONFlex.int(c, .commentsCount)
        wantWatchCount = JSONFlex.int(c, .wantWatchCount)
        watchedCount = JSONFlex.int(c, .watchedCount)
        if let flag = JSONFlex.bool(c, .newMagnets) {
            newMagnets = nil
            hasNewMagnets = flag
        } else if let list = try? c.decode([Magnet].self, forKey: .newMagnets) {
            newMagnets = list
            hasNewMagnets = !list.isEmpty
        } else {
            newMagnets = nil
            hasNewMagnets = false
        }
        previewImages = try? c.decode([PreviewImage].self, forKey: .previewImages)
        playSources = try? c.decode([PlaySource].self, forKey: .playSources)
        previewVideoURL = try? c.decode(String.self, forKey: .previewVideoURL)
        relativeMovies = try? c.decode([Movie].self, forKey: .relativeMovies)
        actorMovies = try? c.decode([Movie].self, forKey: .actorMovies)
        review = try? c.decode(Review.self, forKey: .review)
    }

    /// 在线可播口径（can_play / play_subtitle 标记），playBadge 与
    /// 求LTX破解状态页签共用。
    public var isPlayableOnline: Bool {
        canPlay == true || playSubtitle == "1" || playSubtitle == "true"
    }

    /// 播放角标。官方 `play_subtitle` 经常是 1/0，不是文案。
    public var playBadge: String? {
        let playable = isPlayableOnline
        if isLTXCrack && playable {
            return "LTX可播放"
        }
        if let s = playSubtitle, !s.isEmpty,
           s != "0", s != "1", s != "true", s != "false" {
            return s
        }
        if playable {
            return hasCnsub == true ? "中字可播放" : "可播放"
        }
        return nil
    }

    /// Build 356 (official 1.9.39): first-seed-day badge text, driven by
    /// the server's `first_magnets` marker ("today" / "yesterday").
    public var firstMagnetBadge: String? {
        switch firstMagnets {
        case "today": return "今日首種"
        case "yesterday": return "昨日首種"
        default: return nil
        }
    }

    /// Build 356: true when the list payload marks this release as an
    /// LTX crack (crack_model.key == "ltx").
    public var isLTXCrack: Bool { crackModelKey == "ltx" }

    /// Build 381 (official 1.9.47): true when the payload marks an LTX
    /// magnet, or the release itself is the LTX crack line.
    public var hasLTXMagnetBadge: Bool { hasLTXMagnets == true || isLTXCrack }

    public var magnetStatusText: String? {
        // Official 1.9.47: 「含LTX磁鏈」 wins over the plain magnet marks,
        // and shows even when magnets_count is absent from a sparse DTO.
        if hasLTXMagnetBadge { return "含LTX磁鏈" }
        let count = magnetsCount ?? 0
        if count <= 0 { return nil }
        if hasCnsub == true { return "含中字磁鏈" }
        return "含磁鏈"
    }

    public var isNewMagnet: Bool { hasNewMagnets }
}

/// 标签
public struct Tag: Decodable, Identifiable, Hashable {
    public let id: String
    public let name: String?
    public let coverURL: String?
    public let count: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, count
        case coverURL = "cover_url"
        case videosCount = "videos_count"
    }

    public init(id: String, name: String?, coverURL: String? = nil, count: Int? = nil) {
        self.id = id
        self.name = name
        self.coverURL = coverURL
        self.count = count
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? ""
        name = try? c.decode(String.self, forKey: .name)
        coverURL = try? c.decode(String.self, forKey: .coverURL)
        count = JSONFlex.int(c, .count) ?? JSONFlex.int(c, .videosCount)
    }
}

/// v2/tags 分组（基本 / 年份 / 月份 / 主题…）
public struct TagGroup: Decodable, Identifiable, Hashable {
    public let category: String?
    public let categoryID: String?
    public let tags: [Tag]?

    public var id: String { categoryID ?? category ?? "taggroup" }

    enum CodingKeys: String, CodingKey {
        case category, tags
        case categoryID = "category_id"
    }
}

public struct TagGroupListData: Decodable {
    public let tags: [TagGroup]?
}

/// 演员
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

/// 演员详情（嵌套 actor + 筛选标签）
public struct ActorDetailPayload: Decodable {
    public let actor: Actor?
    public let filterTags: [Tag]?
    public let tags: [Tag]?
    public let shareInfo: String?
    public let hasCollected: Bool?

    enum CodingKeys: String, CodingKey {
        case actor, tags
        case filterTags = "filter_tags"
        case shareInfo = "share_info"
        case hasCollected = "has_collected"
    }
}

/// 系列（GET /api/v1/series?type=N，字段 id/type/name/videos_count）
public struct Series: Decodable, Identifiable, Hashable {
    public let id: String
    public let type: Int?
    public let name: String?
    public let videosCount: Int?

    public var displayName: String { name ?? id }

    enum CodingKeys: String, CodingKey {
        case id, type, name
        case videosCount = "videos_count"
    }
}

/// 系列字母索引项（GET /api/v1/series/letters，字段 id/letter/type/description/videos_count/views_count）
public struct SeriesLetter: Decodable, Identifiable, Hashable {
    public let id: String
    public let letter: String?
    public let type: Int?
    public let description: String?
    public let videosCount: Int?
    public let viewsCount: Int?

    public var displayName: String { letter ?? description ?? id }

    enum CodingKeys: String, CodingKey {
        case id, letter, type, description
        case videosCount = "videos_count"
        case viewsCount = "views_count"
    }
}

/// 演员推荐（新人 / 月排名 / 推荐）
public struct ActorRecommendData: Decodable {
    public let newActors: [Actor]?
    public let monthlyActors: [Actor]?
    public let recommendActors: [Actor]?

    enum CodingKeys: String, CodingKey {
        case newActors = "new_actors"
        case monthlyActors = "monthly_actors"
        case recommendActors = "recommend_actors"
    }
}

/// 佳片推荐时间段
public struct RecommendPeriod: Codable, Identifiable, Hashable {
    public let period: Int?
    public let moviesCount: Int?
    public let viewsCount: Int?
    public let createdAt: String?

    public var id: Int { period ?? 0 }

    public var titleText: String { "第\(period ?? 0)期" }

    public var dateText: String {
        guard let createdAt, createdAt.count >= 10 else { return "" }
        return String(createdAt.prefix(10))
    }

    enum CodingKeys: String, CodingKey {
        case period
        case moviesCount = "movies_count"
        case viewsCount = "views_count"
        case createdAt = "created_at"
    }
}

public struct RecommendPeriodListData: Codable {
    public let periods: [RecommendPeriod]?
    public let currentPage: Int?
    enum CodingKeys: String, CodingKey {
        case periods
        case currentPage = "current_page"
    }
}

public struct RecommendMoviesData: Decodable {
    public let period: Int?
    public let movies: [Movie]?
}

/// 广告
public struct AdItem: Codable, Identifiable, Hashable {
    public let id: Int?
    public let imageURL: String?
    public let url: String?
    public let md5: String?

    enum CodingKeys: String, CodingKey {
        case id, url, md5
        case imageURL = "image_url"
    }
}

public struct AdsData: Codable {
    public let enabled: Bool?
    public let ads: [String: [AdItem]]?
}

/// 磁力链接（API：name/hash/size/cnsub/hd/files_count/created_at/pikpak_url）
public struct Magnet: Decodable, Identifiable, Hashable {
    public let name: String?
    public let hash: String?
    public let size: Int64?
    public let cnsub: Bool?
    public let hd: Bool?
    public let filesCount: Int?
    public let createdAt: String?
    public let pikpakURL: String?

    public var id: String { hash ?? name ?? "magnet" }
    public var isHd: Bool? { hd }
    public var hasCnsub: Bool? { cnsub }
    public var date: String? { createdAt }

    enum CodingKeys: String, CodingKey {
        case name, hash, size, cnsub, hd
        case filesCount = "files_count"
        case createdAt = "created_at"
        case pikpakURL = "pikpak_url"
        case link, magnet, id
        case isHd = "is_hd"
        case hasCnsub = "has_cnsub"
        case fileCount = "file_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try? c.decode(String.self, forKey: .name)
        hash = JSONFlex.string(c, .hash)
            ?? JSONFlex.string(c, .id)
        size = JSONFlex.int(c, .size).map(Int64.init)
        cnsub = JSONFlex.bool(c, .cnsub) ?? JSONFlex.bool(c, .hasCnsub)
        hd = JSONFlex.bool(c, .hd) ?? JSONFlex.bool(c, .isHd)
        filesCount = JSONFlex.int(c, .filesCount) ?? JSONFlex.int(c, .fileCount)
        createdAt = JSONFlex.string(c, .createdAt)
        pikpakURL = try? c.decode(String.self, forKey: .pikpakURL)
    }

    public init(link: ExternalLink) {
        name = link.title
        let raw = link.downloadURL
        let lower = raw.lowercased()
        if lower.hasPrefix("magnet:"), let hashStart = raw.range(of: "btih:", options: .caseInsensitive) {
            let rest = raw[hashStart.upperBound...]
            hash = String(rest.prefix { $0.isHexDigit })
            pikpakURL = nil
        } else {
            hash = nil
            pikpakURL = raw
        }
        size = link.sizeMB.map { Int64($0 * 1_000_000) }
        cnsub = link.chinese
        hd = link.uhd
        filesCount = nil
        createdAt = nil
    }

    public var displayName: String { name ?? (isED2K ? "ed2k 链接" : "磁力链接") }

    public var stableID: String { hash ?? pikpakURL ?? name ?? displayName }

    public var isED2K: Bool {
        pikpakURL?.lowercased().hasPrefix("ed2k:") == true
    }

    public var magnetURL: String? {
        if let pikpakURL, pikpakURL.lowercased().hasPrefix("ed2k:") || pikpakURL.lowercased().hasPrefix("magnet:") {
            return pikpakURL
        }
        if let hash, !hash.isEmpty {
            return "magnet:?xt=urn:btih:\(hash)"
        }
        return pikpakURL
    }

    public var sizeText: String? {
        guard let size, size > 0 else { return nil }
        // 实测磁力 size 多为 MB（如 5294 ≈ 5.29 GB）；更大则按字节。
        if size < 100_000 {
            if size >= 1000 {
                return String(format: "%.2f GB", Double(size) / 1000.0)
            }
            return String(format: "%.0f MB", Double(size))
        }
        let gb = Double(size) / 1_000_000_000
        if gb >= 1 { return String(format: "%.2f GB", gb) }
        return String(format: "%.1f MB", Double(size) / 1_000_000)
    }
}

/// 预览图/剧照（API 无 id，用 URL 作稳定标识）
public struct PreviewImage: Decodable, Identifiable, Hashable {
    public let thumbURL: String?
    public let largeURL: String?

    public var id: String { largeURL ?? thumbURL ?? "preview" }

    enum CodingKeys: String, CodingKey {
        case thumbURL = "thumb_url"
        case largeURL = "large_url"
    }
}

/// 播放源
public struct PlaySource: Codable, Identifiable, Hashable {
    public let id: Int
    public let name: String?
}

/// 影片搜索/列表响应 data
public struct MovieListData: Decodable {
    public let currentPage: Int?
    public let movies: [Movie]?

    enum CodingKeys: String, CodingKey {
        case movies
        case currentPage = "current_page"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        currentPage = JSONFlex.int(c, .currentPage)
        movies = try c.decodeIfPresent([Movie].self, forKey: .movies)
    }
}

/// 影片详情响应 data
public struct MovieDetailData: Decodable {
    public let movie: Movie?
    public let relativeMovies: [Movie]?
    public let actorMovies: [Movie]?

    enum CodingKeys: String, CodingKey {
        case movie
        case relativeMovies = "relative_movies"
        case actorMovies = "actor_movies"
    }
}

/// 磁力列表响应 data
public struct MagnetListData: Decodable {
    public let magnets: [Magnet]?
    public let currentPage: Int?
    public let totalPages: Int?

    enum CodingKeys: String, CodingKey {
        case magnets
        case currentPage = "current_page"
        case totalPages = "total_pages"
    }
}

/// 播放响应 data（多集 + 多清晰度）
public struct PlayData: Codable {
    public struct Episode: Codable, Identifiable {
        public let index: Int
        public let name: String?
        public let urls: [String: StreamURL]?

        public var id: Int { index }
    }
    public struct StreamURL: Codable {
        public let url: String?
        public let size: Int64?
        public let duration: Int?
    }
    public let movies: [Episode]?
    public let sourceID: Int?
    public let sourceName: String?

    enum CodingKeys: String, CodingKey {
        case movies
        case sourceID = "source_id"
        case sourceName = "source_name"
    }
}

/// 排行榜条目
public struct RankingItem: Decodable, Identifiable {
    public let id: String?
    public let rank: Int?
    public let movie: Movie?
    public let actor: Actor?

    public var identifier: String { id ?? movie?.id ?? actor?.id ?? UUID().uuidString }
}

/// 片单（官方 related：name / movies_count / collections_count / views_count）
public struct MovieList: Decodable, Identifiable, Hashable {
    public let id: String
    public let name: String?
    public let title: String?
    public let description: String?
    public let coverURL: String?
    public let movieCount: Int?
    public let collectionsCount: Int?
    public let viewsCount: Int?
    public let createdAt: String?
    public let shareInfo: String?
    public let isDefault: Bool?
    public let userID: Int?
    public let userName: String?
    public let isFavorite: Bool?
    public let isPrivate: Bool?
    public let hasMovie: Bool?
    public let privacy: String?

    public var displayName: String {
        if name == "default" { return "預設清單" }
        return name ?? title ?? "片单"
    }

    enum CodingKeys: String, CodingKey {
        case id, name, title, description, privacy
        case coverURL = "cover_url"
        case movieCount = "movie_count"
        case moviesCount = "movies_count"
        case collectionsCount = "collections_count"
        case viewsCount = "views_count"
        case createdAt = "created_at"
        case shareInfo = "share_info"
        case isDefault = "is_default"
        case userID = "user_id"
        case userName = "user_name"
        case isFavorite = "is_favorite"
        case isPrivate = "is_private"
        case hasMovie = "has_movie"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? ""
        name = try? c.decode(String.self, forKey: .name)
        title = try? c.decode(String.self, forKey: .title)
        description = try? c.decode(String.self, forKey: .description)
        coverURL = try? c.decode(String.self, forKey: .coverURL)
        movieCount = JSONFlex.int(c, .movieCount) ?? JSONFlex.int(c, .moviesCount)
        collectionsCount = JSONFlex.int(c, .collectionsCount)
        viewsCount = JSONFlex.int(c, .viewsCount)
        createdAt = JSONFlex.string(c, .createdAt)
        shareInfo = try? c.decode(String.self, forKey: .shareInfo)
        isDefault = JSONFlex.bool(c, .isDefault)
        userID = JSONFlex.int(c, .userID)
        userName = try? c.decode(String.self, forKey: .userName)
        isFavorite = JSONFlex.bool(c, .isFavorite)
        isPrivate = JSONFlex.bool(c, .isPrivate)
        hasMovie = JSONFlex.bool(c, .hasMovie)
        privacy = try? c.decode(String.self, forKey: .privacy)
    }
}

/// 影评里带回的影片摘要（hotly 实测返回 movie{id,number,title,thumb_url}），
/// 供短评分享卡片在没有影片上下文时取番号/标题/封面。
public struct ReviewMovieSummary: Decodable, Hashable {
    public let id: String?
    public let number: String?
    public let title: String?
    public let thumbURL: String?

    enum CodingKeys: String, CodingKey {
        case id, number, title
        case thumbURL = "thumb_url"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id)
        number = try? c.decode(String.self, forKey: .number)
        title = try? c.decode(String.self, forKey: .title)
        thumbURL = try? c.decode(String.self, forKey: .thumbURL)
    }
}

/// 影评
public struct Review: Decodable, Identifiable, Hashable {
    public let id: String?
    public let movieID: String?
    public let userID: Int?
    public let userName: String?
    public let content: String?
    public let score: Int?
    public let createdAt: String?
    public let likeCount: Int?
    public let isLiked: Bool?
    public let status: String?
    public let statusTitle: String?
    /// 分享卡片用：接口带回的影片摘要（详情页内短评可借当前影片上下文，此字段可空）。
    public let movie: ReviewMovieSummary?
    /// 分享卡片用：评论者看过部数（顶层 watched_count 或嵌套 user.watched_count）。
    public let userWatchedCount: Int?

    public var identifier: String { stableReviewID }
    public var stableReviewID: String {
        id ?? "\(userID ?? 0)-\(content ?? "")-\(createdAt ?? "")"
    }

    public var isWantWatch: Bool { status == "want_watch" }
    public var isWatched: Bool { status == "watched" }

    enum CodingKeys: String, CodingKey {
        case id, content, score, status
        case movieID = "movie_id"
        case userID = "user_id"
        case userName = "user_name"
        case createdAt = "created_at"
        case likeCount = "like_count"
        case isLiked = "is_liked"
        case likesCount = "likes_count"
        case liked
        case username
        case statusTitle = "status_title"
        case movie, user
        case watchedCount = "watched_count"
        case userWatchedCount = "user_watched_count"
    }

    private struct ReviewUserRef: Decodable {
        let watchedCount: Int?
        enum CodingKeys: String, CodingKey {
            case watchedCount = "watched_count"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            watchedCount = JSONFlex.int(c, .watchedCount)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id)
        movieID = JSONFlex.string(c, .movieID)
        userID = JSONFlex.int(c, .userID)
        userName = (try? c.decode(String.self, forKey: .userName))
            ?? (try? c.decode(String.self, forKey: .username))
        content = try? c.decode(String.self, forKey: .content)
        score = JSONFlex.int(c, .score)
        createdAt = JSONFlex.string(c, .createdAt)
        likeCount = JSONFlex.int(c, .likeCount) ?? JSONFlex.int(c, .likesCount)
        isLiked = JSONFlex.bool(c, .isLiked) ?? JSONFlex.bool(c, .liked)
        status = try? c.decode(String.self, forKey: .status)
        statusTitle = try? c.decode(String.self, forKey: .statusTitle)
        movie = try? c.decode(ReviewMovieSummary.self, forKey: .movie)
        userWatchedCount = JSONFlex.int(c, .userWatchedCount)
            ?? JSONFlex.int(c, .watchedCount)
            ?? (try? c.decode(ReviewUserRef.self, forKey: .user))?.watchedCount
    }
}

/// 文章
public struct Article: Decodable, Identifiable, Hashable {
    public let id: String?
    public let title: String?
    public let content: String?
    public let coverURL: String?
    public let createdAt: String?
    public let authorName: String?

    public var identifier: String { stableArticleID }
    public var stableArticleID: String { id ?? title ?? createdAt ?? "article" }

    enum CodingKeys: String, CodingKey {
        case id, title, content, author
        case coverURL = "cover_url"
        case createdAt = "created_at"
        case authorName = "author_name"
        case releasedAt = "released_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id)
        title = try? c.decode(String.self, forKey: .title)
        content = try? c.decode(String.self, forKey: .content)
        coverURL = try? c.decode(String.self, forKey: .coverURL)
        createdAt = JSONFlex.string(c, .createdAt) ?? JSONFlex.string(c, .releasedAt)
        if let name = try? c.decode(String.self, forKey: .authorName) {
            authorName = name
        } else if let author = try? c.decode([String: JSONValue].self, forKey: .author) {
            authorName = author["name"]?.stringValue
        } else {
            authorName = nil
        }
    }
}

private enum JSONValue: Decodable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let i = try? c.decode(Int.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        self = .null
    }
    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        default: return nil
        }
    }
}

/// 分类/标签（首页展示）
public struct Category: Codable, Identifiable {
    public let id: String
    public let name: String?
    public let coverURL: String?

    enum CodingKeys: String, CodingKey {
        case id, name
        case coverURL = "cover_url"
    }
}

/// 磁力应用（magnet_apps 接口）
public struct MagnetApp: Codable, Identifiable {
    public let id: String?
    public let name: String?
    public let iconURL: String?
    public let scheme: String?

    enum CodingKeys: String, CodingKey {
        case id, name, scheme
        case iconURL = "icon_url"
    }
}

/// 番号
public struct Code: Codable, Identifiable {
    public let id: String?
    public let number: String?
    public let title: String?
    public let coverURL: String?

    enum CodingKeys: String, CodingKey {
        case id, number, title
        case coverURL = "cover_url"
    }
}
