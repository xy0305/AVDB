import Foundation
import UIKit
import ImageIO
import CoreImage
import CryptoKit

struct DetailPosterArtwork: @unchecked Sendable {
    let image: UIImage
    let backdrop: UIImage
    let tint: UIColor
    // Travel with the decoded winner through the cache and synchronous snapshot.
    let provenance: PosterProvenance
    // Build 285: winner URL and NATIVE front size (before the 1800 px display cap) decide
    // whether the AI enhancer may run; HQ native covers are never enhanced.
    var sourceURL: String = ""
    var nativeWidth: Int = 0
    var nativeHeight: Int = 0
    /// Official resolver winner before JavDBCoverEnhance / AICover. Home hero uses this.
    var rawImage: UIImage? = nil
}

/// A separate cookie-free session is essential: this resolver never sees a 115
/// cookie, bearer header, account settings, JavaScript, or public-page scripts.
private final class PosterRedirectGuard: NSObject, URLSessionTaskDelegate {
    let host: String
    let path: String
    init(url: URL) { self.host = url.host!.lowercased(); self.path = url.path }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let target = request.url, target.scheme == "https", target.host?.lowercased() == host,
              target.path == path, target.user == nil, target.password == nil, target.port == nil,
              target.query == nil, target.fragment == nil,
              (host != "www.tenhow.net" || TenhowPoster.permitsRedirect(from: URL(string: "https://" + host + path)!, to: target)) else {
            completionHandler(nil); return
        }
        completionHandler(request)
    }
}

extension Notification.Name {
    /// Build 331: a DetailPosterResolver winner landed (payload: movie id).
    /// The home hero upgrades immediately when the user returns from detail.
    static let detailPosterWinnerResolved = Notification.Name("avdb.detail.poster.winnerResolved")
}

/// Build 331: memory layer of the bidirectional detail ↔ home winner share,
/// keyed by account scope + movie id (+ enhance tag / cache version), never by
/// the full movie record. The detail page's full record and the hero's ranking
/// / merged record therefore meet on the same winner. HeroCoverDisk is the
/// persistent layer underneath.
enum DetailPosterWinners {
    private struct Entry { let art: DetailPosterArtwork; let expires: Date }
    private static let lock = NSLock()
    private static var entries: [String: Entry] = [:]
    private static var order: [String] = []
    static let capacity = 40
    static let positiveTTL: TimeInterval = 30 * 60

    static func key(movieID: String, account: String?) -> String {
        let scope = SHA256.hash(data: Data((account ?? "guest").utf8)).map { String(format: "%02x", $0) }.joined()
        return scope + "#" + movieID + "#" + JavDBCoverEnhance.cacheTag + "#" + DetailPosterResolver.cacheVersion
    }

    static func winner(movieID: String, account: String?) -> DetailPosterArtwork? {
        let key = key(movieID: movieID, account: account)
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[key] else { return nil }
        guard entry.expires > Date() else { entries[key] = nil; order.removeAll { $0 == key }; return nil }
        return entry.art
    }

    static func store(_ art: DetailPosterArtwork, movieID: String, account: String?) {
        let key = key(movieID: movieID, account: account)
        let ttl = art.provenance.label == "JavDB" ? DetailPosterResolver.fallbackTTL : positiveTTL
        lock.lock()
        entries[key] = Entry(art: art, expires: Date().addingTimeInterval(ttl))
        order.removeAll { $0 == key }
        order.append(key)
        while order.count > capacity, let oldest = order.first {
            order.removeFirst(); entries[oldest] = nil
        }
        lock.unlock()
        let id = movieID
        Task { @MainActor in
            NotificationCenter.default.post(name: .detailPosterWinnerResolved, object: nil, userInfo: ["movieID": id])
        }
    }

    static func invalidate() {
        lock.lock(); entries.removeAll(); order.removeAll(); lock.unlock()
    }

    #if DEBUG
    static func resetForTests() { invalidate() }
    #endif
}

enum DetailPosterResolver {
    // Build 284: a JavDB fallback winner is kept only briefly, so a later DMM success
    // (network/proxy recovered) replaces it on the next open instead of after 2 minutes.
    private static let cache = DetailPosterCache<DetailPosterArtwork>(ttl: { value in
        value?.provenance.label == "JavDB" ? DetailPosterResolver.fallbackTTL : nil
    })
    static let fallbackTTL: TimeInterval = 20
    static let cacheVersion = "dmm284"
    private static let javbusPages = DetailPosterCache<String>(positiveTTL: 6 * 3600, negativeTTL: 30 * 60)
    private static let tenhowPages = DetailPosterCache<String>(positiveTTL: 6 * 3600, negativeTTL: 300)

    static func navigationSeed(_ movie: Movie, movieID: String) -> Movie? {
        guard movie.id == movieID, movie.type == "0",
              TenhowPoster.number(movie.number ?? "") != nil,
              !actorIdentities(movie).flatMap({ $0 }).filter({ !$0.isEmpty }).isEmpty,
              !validatedSources(movie).isEmpty else { return nil }
        return movie
    }

    static func actorIdentities(_ movie: Movie) -> [[String]] {
        let structured = (movie.actors ?? []).map { actor in
            ([actor.name, actor.otherName, actor.keyword].compactMap { $0 }).flatMap {
                $0.components(separatedBy: CharacterSet(charactersIn: ",，、;/；|\n"))
            }
        }
        // actor_names is the API's original identity fallback, never UI displayName.
        return structured.isEmpty ? (movie.actorNames ?? []).map { [$0] } : structured
    }

    static func tenhowPaths(_ movie: Movie) -> [String] {
        guard !FrontPosterPolicy.usesOriginal(type: movie.type, number: movie.number),
              TenhowPoster.number(movie.number ?? "") != nil else { return [] }
        return TenhowPoster.pages(identities: actorIdentities(movie))
    }

    #if DEBUG
    private static let fixtureCache = DetailPosterCache<DetailPosterArtwork>()
    static func fixtureLayout(movie: Movie, account: String?) -> DetailPosterLayout<DetailPosterArtwork> {
        fixtureCache.snapshot(key: identity(movie: movie, account: account))
    }
    static func fixtureResolve(movie: Movie, account: String?,
        operation: @escaping @Sendable () async -> DetailPosterArtwork?) async -> DetailPosterArtwork? {
        await fixtureCache.value(key: identity(movie: movie, account: account), operation: operation)
    }
    #endif

    static func identity(movie: Movie, account: String?) -> String {
        // Opaque memory-only account namespace; never log credentials.
        let scope = SHA256.hash(data: Data((account ?? "guest").utf8)).map { String(format: "%02x", $0) }.joined()
        let actors = actorIdentities(movie).map { $0.joined(separator: "|") }.joined(separator: ";")
        // Separate enhanced vs raw JavDB cover rasters in the detail cache.
        return scope + "#" + movie.id + "#" + (movie.type ?? "") + "#" + (movie.number ?? "") + "#" + (movie.coverURL ?? "") + "#" + (movie.thumbURL ?? "") + "#" + actors + "#" + (movie.catalogueMetadata?.images.joined(separator: "|") ?? "") + "#" + JavDBCoverEnhance.cacheTag + "#" + cacheVersion + "#" + (movie.enrichmentCoverURL ?? "")
    }

    /// Drop detail poster winners when the JavDB cover-enhance toggle flips.
    static func invalidateCoverCaches() {
        cache.invalidate()
        DetailPosterWinners.invalidate()
    }

    static func validatedSources(_ movie: Movie) -> [String] {
        let original = FrontPosterPolicy.usesOriginal(type: movie.type, number: movie.number)
        let sources = FrontPosterPolicy.sources(thumb: movie.thumbURL, cover: movie.coverURL, original: original)
        let rules = original ? [] : DetailPosterPolicy.candidates(number: movie.number)
        // Exact official metadata is checked against the movie BEFORE any URL
        // transform. Only one two-CDN pair, never a Cartesian candidate expansion.
        let exact: [String] = original ? [] : ([movie.thumbURL, movie.coverURL].compactMap { $0 }.compactMap { source -> [String]? in
            let values = DMMPoster.candidates(metadata: source, number: movie.number ?? "")
            return values.isEmpty ? nil : values
        }.first ?? [])
        let bound = movie.catalogueMetadata?.images ?? []
        let validated = (bound + exact + sources + rules).filter { source in
            guard let url = URL(string: source), !url.path.contains("/small_covers/") else { return false }
            if bound.contains(source) { return AvbaseMetadata.allowedDiscoveredImage(url) }
            guard allowed(url) else { return false }
            return !DetailPosterPolicy.allowedPublicImage(url) || exact.contains(source) || rules.contains(source)
        }
        // Start a JavDB and MGS opportunity where available, not two new DMM
        // variants that could consume every non-Tenhow/Amazon family slot.
        let anchors = [validated.first { source in
            guard let url = URL(string: source) else { return false }
            return !DetailPosterPolicy.allowedPublicImage(url) && !AvbaseMetadata.allowedDiscoveredImage(url)
        }, validated.first { URL(string: $0)?.host == "image.mgstage.com" }].compactMap { $0 }
        // Build 284: DMM rule candidates (ps portrait, pl jacket) directly after the anchors, so a
        // second JavDB size or metadata copy can never push the DMM jacket out of the 4 slots.
        let dmm = validated.filter { rules.contains($0) && !anchors.contains($0) }
        let rest = validated.filter { !anchors.contains($0) && !dmm.contains($0) }
        // Build 351: the enrichment pipeline's upscaled cover ranks above
        // the plain thumb/cover sources but below the anchors and the DMM
        // rule candidates. resolve() additionally drops it from the pool
        // whenever a genuine HD source (>= 1200 px native) decoded, so it
        // can never displace a true high-resolution original.
        if let hires = movie.enrichmentCoverURL, EnrichmentFeedClient.isEnrichmentCover(hires) {
            return anchors + dmm + [hires] + rest
        }
        return anchors + dmm + rest
    }

    /// Build 351: a stored winner predates the enrichment merge when the
    /// movie now carries an upscaled cover the winner did not come from
    /// and the winner itself is below genuine-HD size. Such a winner must
    /// not short-circuit a fresh resolve that includes the new candidate.
    static func winnerPredatesEnrichment(_ art: DetailPosterArtwork, movie: Movie) -> Bool {
        guard let hires = movie.enrichmentCoverURL, !hires.isEmpty, art.sourceURL != hires else { return false }
        return max(art.nativeWidth, art.nativeHeight) < 1200
    }

    static func catalogueEligible(_ movie: Movie) -> Bool {
        CatalogueIdentity.key(movie.number ?? "") != nil && !["1", "2", "3", "4"].contains(movie.type ?? "")
    }

    static func initialLayout(movie: Movie, account: String?) -> DetailPosterLayout<DetailPosterArtwork> {
        let saved = cache.snapshot(key: identity(movie: movie, account: account))
        if case .resolving = saved {
            // Build 331: the identity key includes the full movie record, so the
            // detail page's full record and the home hero's ranking record never
            // met. A winner for the same movie id (either side) is used directly.
            if let shared = DetailPosterWinners.winner(movieID: movie.id, account: account),
               !winnerPredatesEnrichment(shared, movie: movie) { return .portrait(shared) }
            // Definite unsupported/no eligible candidates: retain legacy immediately.
            if validatedSources(movie).isEmpty && tenhowPaths(movie).isEmpty && !catalogueEligible(movie) { return .landscape }
        }
        return saved
    }

    /// Coalesce in-flight resolve work with the home hero *by movie id*, so a
    /// sparse ranking DTO and the detail page do not run the same resolve twice.
    /// The identity cache is still consulted first. Build 351: flights are
    /// keyed by the full identity inside the id slot — a record that gained
    /// an enrichment cover mid-visit starts its own resolve instead of
    /// joining the pre-enrichment one.
    private static let idFlightLock = NSLock()
    private static var idFlights: [String: (key: String, task: Task<DetailPosterArtwork?, Never>)] = [:]

    static func resolveShared(movie: Movie, account: String?) async -> DetailPosterArtwork? {
        let id = movie.id
        if let cached = cache.snapshot(key: identity(movie: movie, account: account)).artwork {
            return cached
        }
        if let shared = DetailPosterWinners.winner(movieID: id, account: account),
           !winnerPredatesEnrichment(shared, movie: movie) {
            return shared
        }
        let flightKey = identity(movie: movie, account: account)
        let task: Task<DetailPosterArtwork?, Never> = {
            idFlightLock.lock(); defer { idFlightLock.unlock() }
            if let existing = idFlights[id], existing.key == flightKey { return existing.task }
            let created = Task { await resolve(movie: movie, account: account) }
            idFlights[id] = (flightKey, created)
            return created
        }()
        let value = await task.value
        idFlightLock.lock()
        if idFlights[id]?.key == flightKey { idFlights[id] = nil }
        idFlightLock.unlock()
        return value
    }

    static func resolve(movie: Movie, account: String?) async -> DetailPosterArtwork? {
        let key = identity(movie: movie, account: account)
        return await cache.value(key: key) { () async -> DetailPosterArtwork? in
            let original = FrontPosterPolicy.usesOriginal(type: movie.type, number: movie.number)
            let validated = validatedSources(movie)
            let paths = tenhowPaths(movie)
            let discover: (@Sendable (TimeInterval) async -> [String])?
            let catalogue = catalogueEligible(movie)
            if paths.isEmpty && !catalogue { discover = nil }
            else {
                discover = { @Sendable timeout in
                    // Native detail and poster selection share one leased lookup.
                    // Tenhow/Amazon and exact-record metadata run concurrently,
                    // never a second serial four-second gate before selection.
                    async let tenhow = discoverTenhow(paths: paths, number: movie.number ?? "", namespace: key, timeout: timeout)
                    async let metadata: ScrapedMetadata? = catalogue ? CatalogueMetadataService.shared.lookup(number: movie.number ?? "", originalURL: movie.originalURL, timeout: timeout) : nil
                    let (images, fetched) = await (tenhow, metadata)
                    let record = fetched.map { Self.upgradedDMM($0, number: movie.number ?? "") }
                    if paths.isEmpty, let record {
                        // Missing native actor identities may be filled by the
                        // exact record. Retain the old Tenhow/Amazon opportunity,
                        // inside the same global 12-second selection budget.
                        let enrichedPaths = tenhowPaths(movie.withCatalogueMetadata(record))
                        if !enrichedPaths.isEmpty {
                            let extra = await discoverTenhow(paths: enrichedPaths, number: movie.number ?? "", namespace: key, timeout: timeout)
                            return extra + record.images
                        }
                    }
                    return images + (record?.images ?? [])
                }
            }
            let supplemental: (@Sendable (TimeInterval) async -> [String])?
            if original || JavBusPoster.number(movie.number ?? "") == nil {
                supplemental = nil
            } else {
                supplemental = { @Sendable timeout in
                    await discoverJavBus(number: movie.number ?? "", timeout: timeout)
                }
            }
            let decoded: [DecodedPoster] = await DetailPosterSelection.collect(sources: validated, discover: discover, supplemental: supplemental) { source, timeout in
                guard let url = URL(string: source) else { return nil }
                // Amateur jp.jpg is a complete single image, never a DVD jacket.
                let singleImage = url.path.contains("/digital/amateur/") || url.lastPathComponent.hasPrefix("h1-")
                return await download(url: url, timeout: timeout, derive: !original && !singleImage)
            }
            // Build 351: the upscaled enrichment cover is a fallback, not a
            // peer of genuine HD sources. If any other candidate decoded
            // from a native bitmap at least 1200 px on its longest side,
            // the upscaled cover leaves the pool before the winner is
            // picked, whatever its own pixel count says.
            var pool = decoded
            if let hires = movie.enrichmentCoverURL, !hires.isEmpty,
               pool.contains(where: { $0.quality.source == hires }),
               pool.contains(where: { candidate in
                   guard candidate.quality.source != hires, let cg = candidate.originalImage.cgImage else { return false }
                   return max(cg.width, cg.height) >= 1200
               }) {
                pool.removeAll { $0.quality.source == hires }
            }
            guard !Task.isCancelled,
                  let winner = DetailPosterQuality.winner(pool.map(\.quality)),
                  let selected = pool.first(where: { $0.quality.source == winner.source }) else { return nil }
            // Tip list grids with the verified HQ URL (Amazon/DMM/MGS/Tenhow).
            ListHQCoverCache.store(number: movie.number, source: winner.source)
            // Build 326: write accepted HQ back to HQPosterDiskCache under the
            // title-scoped hero key so the home hero can hit priority 1 next time.
            HeroCoverDisk.storeAccepted(selected.image, number: movie.number, source: winner.source)
            // No intermediate publication. The winner cache, not ImageLoader's
            // independently downsampled source cache, is the only warm fast path.
            guard var art = await artwork(image: selected.image, source: winner.source, derive: false,
                                           original: selected.originalImage) else { return nil }
            art.sourceURL = winner.source; art.nativeWidth = winner.width; art.nativeHeight = winner.height
            // Persist the uncropped original for the home hero when it is an accepted portrait;
            // the display raster is also stored so title-key fallback stays a usable front.
            HeroCoverDisk.storeAccepted(art.rawImage ?? art.image, number: movie.number, source: winner.source)
            HeroCoverDisk.storeAccepted(art.image, number: movie.number, source: winner.source)
            // Build 331: share by movie id with the home hero (memory layer;
            // HeroCoverDisk above is the persistent layer).
            DetailPosterWinners.store(art, movieID: movie.id, account: account)
            return art
        }
    }

    /// Build 282: an exact avbase record names the real FANZA CID (e.g. h_1240milk00311).
    /// Learn the label prefix for lists / later lookups and put the awsimgsrc HQ pair
    /// (ps portrait 745×1081, pl jacket 1600×1081) ahead of the 800 px / 147 px pics copies.
    static func upgradedDMM(_ record: ScrapedMetadata, number: String) -> ScrapedMetadata {
        var out = record
        var hq: [String] = []
        if let cid = record.digitalCID?.lowercased(), !cid.isEmpty {
            DMMLabelPrefixes.shared.learn(cid: cid, number: number)
        }
        for image in record.images {
            if let cid = DMMCoverURLs.cid(image), image.contains("/digital/video/") {
                DMMLabelPrefixes.shared.learn(cid: cid, number: number)
            }
            for url in DMMCoverURLs.upgrade(image) where !hq.contains(url) { hq.append(url) }
        }
        guard let portrait = hq.first(where: { $0.hasSuffix("ps.jpg") }) else { return record }
        out.poster = portrait
        out.cover = hq.first(where: { $0.hasSuffix("pl.jpg") }) ?? record.cover
        return out
    }

    private static func discoverJavBus(number: String, timeout: TimeInterval) async -> [String] {
        guard timeout > 0, !Task.isCancelled, let url = JavBusPoster.page(number: number) else { return [] }
        // Cookie-free, one exact page, no automatic age confirmation, aliases or
        // cross-host redirects. An age/WAF/error result is a 30-minute miss.
        let html = await javbusPages.value(key: url.absoluteString) {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil; config.httpShouldSetCookies = false
            config.urlCredentialStorage = nil; config.urlCache = nil
            config.timeoutIntervalForRequest = timeout; config.timeoutIntervalForResource = timeout
            let session = URLSession(configuration: config, delegate: PosterRedirectGuard(url: url), delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            do {
                var request = URLRequest(url: url); request.timeoutInterval = timeout
                request.setValue("text/html", forHTTPHeaderField: "Accept")
                let (bytes, response) = try await session.bytes(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      response.url == url, response.expectedContentLength <= 768 * 1024 else { return nil }
                var data = Data()
                for try await byte in bytes {
                    try Task.checkCancellation()
                    guard data.count < 768 * 1024 else { return nil }
                    data.append(byte)
                }
                guard let html = String(data: data, encoding: .utf8),
                      !(try JavBusPoster.images(html: html, number: number, finalURL: url)).isEmpty else { return nil }
                return html
            } catch { return nil }
        }
        guard !Task.isCancelled, let html else { return [] }
        return (try? JavBusPoster.images(html: html, number: number, finalURL: url)) ?? []
    }

    private static func discoverTenhow(paths: [String], number: String, namespace: String, timeout: TimeInterval) async -> [String] {
        let deadline = ProcessInfo.processInfo.systemUptime + min(timeout, 4)
        var matches = Set<String>()
        var official = Set<String>()
        for path in paths.prefix(2) {
            guard !Task.isCancelled, TenhowPoster.allowedPage(path) else { return [] }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { break }
            let html = await tenhowPages.value(key: namespace + path) {
                await tenhowHTML(path: path, timeout: min(2, remaining))
            }
            if let html, let match = try? TenhowPoster.match(html: html, number: number) {
                matches.formUnion(match.images); official.formUnion(match.official)
            }
        }
        guard !Task.isCancelled, matches.count == 1, let tenhow = matches.first else { return [] }
        var result = [tenhow]
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        if remaining > 0.1, let url = URL(string: tenhow), let asin = AmazonPoster.asin(url) {
            // Exact same-record ASIN only → public CDN MAIN._SCRM_ (calibre /
            // bookfere convention). Same pixels as Build196 bare I/ originals;
            // no product HTML / captcha in the hot path. Parser helpers for the
            // HTML landingImage path remain for fixtures and offline tests.
            // Never title/keyword/ASIN search.
            if let hq = AmazonPoster.directHQ(asin: asin) {
                result.append(hq)
            }
        }
        // Tenhow and Amazon always lead. Do not enumerate alternate CIDs, pl
        // jackets or classifications. Ambiguous cross-page products add nothing.
        if official.count <= 2 { result += official.sorted() }
        return Task.isCancelled ? [] : result
    }

    private static func tenhowHTML(path: String, timeout: TimeInterval) async -> String? {
        guard TenhowPoster.allowedPage(path), timeout > 0,
              let url = URL(string: "https://www.tenhow.net" + path) else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = timeout; config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config, delegate: PosterRedirectGuard(url: url), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            var request = URLRequest(url: url); request.timeoutInterval = timeout
            request.setValue("text/html", forHTTPHeaderField: "Accept")
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  response.expectedContentLength <= 768 * 1024 else { return nil }
            var data = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard data.count < 768 * 1024 else { return nil }
                data.append(byte)
            }
            return String(data: data, encoding: .utf8)
        } catch { return nil }
    }

    private static func allowed(_ url: URL) -> Bool {
        if DetailPosterPolicy.allowedPublicImage(url) { return true }
        guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return false }
        let host = url.host?.lowercased()
        return (host == JavDBConstants.imageCDNHost || host == JavDBConstants.legacyImageCDNHost || host == JavDBConstants.webCDNHost)
            && (url.path.contains("/covers/") || url.path.contains("/small_covers/"))
    }

    struct DecodedPoster: @unchecked Sendable {
        let image: UIImage
        let quality: DetailPosterQuality
        /// Uncropped ImageIO bitmap. The home hero paints this; `image` may be a
        /// color-preserving front crop for the detail page.
        let originalImage: UIImage
    }

    static func decode(data: Data, sourceURL: String, derive: Bool) -> DecodedPoster? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let rawHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              rawWidth > 0, rawHeight > 0, rawWidth <= 10000, rawHeight <= 10000,
              rawWidth * rawHeight <= 40_000_000,
              // Full native decode, applying EXIF orientation; never enlarge.
              var cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(rawWidth, rawHeight)
              ] as CFDictionary) else { return nil }
        // DMM NOW PRINTING placeholders (147×200 ps, portrait 590×800 pl, 2,732-byte body).
        if let host = URL(string: sourceURL)?.host, host.hasSuffix("dmm.co.jp"),
           DMMImageValidation.classify(width: rawWidth, height: rawHeight, bytes: data.count, source: sourceURL) == .placeholder {
            DMMJacketOnly.shared.observe(source: sourceURL, width: rawWidth, height: rawHeight)
            return nil
        }
        let originalImage = UIImage(cgImage: cg)
        var cropped = false
        // Build 351: the enrichment upscaled cover is a DVD jacket at 2x;
        // it derives its front with the same measured crop as a JavBus jacket.
        let javbusJacket = URL(string: sourceURL).map(JavBusPoster.allowedImage) == true
            || EnrichmentFeedClient.isEnrichmentCover(sourceURL)
        if derive, let rect = FrontPosterPolicy.cropRect(width: cg.width, height: cg.height, source: sourceURL, validatedJacket: javbusJacket) {
            guard let front = PosterColorCrop.crop(originalImage, to: rect), let frontCG = front.cgImage else { return nil }
            cg = frontCG; cropped = true
        }
        guard DetailPosterPolicy.eligible(width: cg.width, height: cg.height) else { return nil }
        let quality = DetailPosterQuality(source: sourceURL, width: cg.width, height: cg.height, originalPortrait: !cropped)
        // Keep only a bounded rendered raster per successful candidate. Score
        // above came from its real native front dimensions, not this downsample.
        if cg.height > 1800 {
            let scale = 1800 / Double(cg.height)
            guard let context = CGContext(data: nil, width: max(1, Int(Double(cg.width) * scale)), height: 1800,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(cg, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
            guard let resized = context.makeImage() else { return nil }
            cg = resized
        }
        return DecodedPoster(image: UIImage(cgImage: cg), quality: quality, originalImage: originalImage)
    }

    /// Build 284: one selection slot = the URL plus its same-image DMM alternates
    /// (awsimgsrc ↔ pics, digital → mono). Stops at the first decodable non-placeholder.
    private static func download(url: URL, timeout: TimeInterval, derive: Bool) async -> DecodedPoster? {
        let started = ProcessInfo.processInfo.systemUptime
        if let hit = await downloadOne(url: url, timeout: timeout, derive: derive) { return hit }
        for alternate in DMMCoverURLs.fallbacks(for: url.absoluteString) {
            let left = timeout - (ProcessInfo.processInfo.systemUptime - started)
            guard left > 0.5, !Task.isCancelled, let next = URL(string: alternate) else { break }
            if let hit = await downloadOne(url: next, timeout: left, derive: derive) { return hit }
        }
        return nil
    }

    private static func downloadOne(url: URL, timeout: TimeInterval, derive: Bool) async -> DecodedPoster? {
        // Build 369/371: official HD hosts try the selected line first
        // (international CDN = VPS cover-cache, default = direct), then
        // automatically switch to the other line on any failure, including
        // placeholder decode rejection. Provenance/quality keep the
        // original URL either way.
        guard let proxied = CoverCacheProxy.proxiedURL(for: url, forceOfficialLine: true) else {
            return await downloadOneAttempt(url: url, sourceURL: url, timeout: timeout, derive: derive)
        }
        let transports = ImageLine.current == .internationalCDN ? [proxied, url] : [url, proxied]
        for transport in transports {
            if let hit = await downloadOneAttempt(url: transport, sourceURL: url, timeout: timeout, derive: derive) {
                return hit
            }
            if Task.isCancelled { return nil }
        }
        return nil
    }

    private static func downloadOneAttempt(url: URL, sourceURL: URL, timeout: TimeInterval, derive: Bool) async -> DecodedPoster? {
        guard timeout > 0, !Task.isCancelled else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: PosterRedirectGuard(url: url), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let dmm = sourceURL.host?.hasSuffix("dmm.co.jp") == true
        let started = ProcessInfo.processInfo.systemUptime
        var attempt = 0
        while true {
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = timeout
            request.setValue("image/*", forHTTPHeaderField: "Accept")
            if dmm { request.setValue(DMMProbePolicy.userAgent, forHTTPHeaderField: "User-Agent") }
            let (bytes, response) = try await session.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            // Build 282: one short backoff retry for transient DMM CDN failures (5xx / 429).
            if dmm, status != 200, attempt < DMMProbePolicy.retries, DMMProbePolicy.shouldRetry(status: status),
               ProcessInfo.processInfo.systemUptime - started + DMMProbePolicy.backoff(attempt) < timeout * 0.6 {
                try? await Task.sleep(nanoseconds: UInt64(DMMProbePolicy.backoff(attempt) * 1_000_000_000))
                attempt += 1; continue
            }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  response.expectedContentLength <= 12 * 1024 * 1024 else { return nil }
            var data = Data()
            for try await byte in bytes {
                if data.count >= 12 * 1024 * 1024 { return nil }
                data.append(byte)
            }
            try Task.checkCancellation()
            if let h = sourceURL.host?.lowercased(), h == JavDBConstants.imageCDNHost || h == JavDBConstants.legacyImageCDNHost {
                data = JavDBSignature.decryptImage(data)
            }
            return await Task.detached(priority: .utility) {
                decode(data: data, sourceURL: sourceURL.absoluteString, derive: derive)
            }.value
        } catch {
            // Timeouts / dropped connections on DMM: one retry inside the same budget.
            if dmm, !Task.isCancelled, attempt < DMMProbePolicy.retries,
               ProcessInfo.processInfo.systemUptime - started + DMMProbePolicy.backoff(attempt) < timeout * 0.6 {
                try? await Task.sleep(nanoseconds: UInt64(DMMProbePolicy.backoff(attempt) * 1_000_000_000))
                attempt += 1; continue
            }
            return nil
        }
        }
    }

    private static func artwork(image: UIImage, source: String, derive: Bool, original: UIImage? = nil) async -> DetailPosterArtwork? {
        guard !Task.isCancelled else { return nil }
        return await Task.detached(priority: .utility) { () -> DetailPosterArtwork? in
            var display = image
            if derive {
                display = PosterColorCrop.cropIfNeeded(image, source: source)
            }
            guard let cg = display.cgImage else { return nil }
            guard DetailPosterPolicy.eligible(width: cg.width, height: cg.height) else { return nil }
            let space = CGColorSpaceCreateDeviceRGB()
            var pixel = [UInt8](repeating: 0, count: 4)
            pixel.withUnsafeMutableBytes { bytes in
                if let ctx = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                       bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                }
            }
            // Muted sampled palette, not a hardcoded skin/scene or screenshot color.
            let tint = UIColor(red: CGFloat(pixel[0]) / 255 * 0.65 + 0.16,
                               green: CGFloat(pixel[1]) / 255 * 0.65 + 0.14,
                               blue: CGFloat(pixel[2]) / 255 * 0.65 + 0.13, alpha: 1)
            let input = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 0.08, y: 0.08))
            let blurred = input.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12]).cropped(to: input.extent)
            let backdrop = CIContext(options: [.cacheIntermediates: false]).createCGImage(blurred, from: input.extent).map { UIImage(cgImage: $0) } ?? UIImage(cgImage: cg)
            // Enhance only the displayed JavDB-native winner; quality score already used raw pixels.
            // Home hero uses rawImage (no AICover / JavDBCoverEnhance).
            // Home hero paints the uncropped original (zero pixel reprocessing).
            // The detail page uses the color-preserving cropped / enhanced display raster.
            let raw = original ?? image
            let enhanced = JavDBCoverEnhance.maybeApply(UIImage(cgImage: cg, scale: display.scale, orientation: display.imageOrientation), source: source)
            return DetailPosterArtwork(image: enhanced, backdrop: backdrop, tint: tint, provenance: PosterProvenance(source: source), rawImage: raw)
        }.value
    }
}
