//
//  MovieDetailView.swift
//  AVDB
//
//  影片详情页：封面/剧照/信息/磁力/预览/播放/影评。
//

import SwiftUI
import AVKit
import UIKit

struct MovieDetailView: View {
    let movieID: String
    @StateObject private var vm: MovieDetailViewModel
    @AppStorage("detail.showCoverTitle") private var showCoverTitle = true
    @ScaledMetric(relativeTo: .largeTitle) private var portraitTitleSize: CGFloat = 34
    @State private var play115 = false
    /// Build 280: 「从头播放」 for the next 115 session only.
    @State private var pan115FromStart = false
    /// Build 280: 观看历史 tap → resume on the same source (115 or re-resolved online line).
    private var autoLaunch: PlaybackAutoLaunch?
    @State private var autoLaunchDone = false
    @StateObject private var onlineResume = OnlineResumeRequest()
    @ObservedObject private var historyStore = PlaybackHistoryStore.shared
    @State private var showOnlinePlayback = false
    @State private var onlineVersions = false
    @StateObject private var onlinePlaybackModel = OnlinePlaybackModel()
    @State private var showTrailer = false
    @State private var posterPresentation: DetailPosterPresentation<DetailPosterArtwork>?
    // Build 285: on-device AI enhancement of a low-resolution hero cover.
    @StateObject private var aiCover = AICoverEnhanceModel()
    @State private var showCoverViewer = false
    @AppStorage(AICoverEnhanceMode.defaultsKey) private var aiCoverMode = AICoverEnhanceMode.auto.rawValue
    private var aiCoverKey: String {
        guard let art = posterArtwork, !usesLandscapeLayout else { return "none#" + aiCoverMode }
        return art.sourceURL + "#\(art.nativeWidth)x\(art.nativeHeight)#" + aiCoverMode
    }
    private let posterSeed: Movie?
    private var posterMovie: Movie? { posterSeed ?? vm.posterMovie ?? vm.movie }

    private var posterRequestKey: String {
        guard let movie = posterMovie else { return "pending#\(movieID)#\(posterAccountEpoch)" }
        let western = movie.type == "2" ? "#" + TPDBCoverSettings.shared.namespace.uuidString + "#" + (movie.originTitle ?? movie.title ?? "") + "#" + (movie.releaseDate ?? "") + "#" + String(movie.duration ?? 0) + "#" + (movie.originalURL ?? "") : ""
        return DetailPosterResolver.identity(movie: movie, account: APIClient.shared.token) + "#\(posterAccountEpoch)" + western
    }

    private var posterLayout: DetailPosterLayout<DetailPosterArtwork> {
        // Never paint a previous movie/account/source while a new task is scheduled.
        if let presentation = posterPresentation, presentation.key == posterRequestKey { return presentation.layout }
        guard let movie = posterMovie else { return .resolving }
        // Western artwork is always the independent landscape path, never DVD front.
        if movie.type == "2" { return .landscape }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") {
            if movie.id == "neutral-wide" { return .landscape }
            return DetailPosterResolver.fixtureLayout(movie: movie, account: APIClient.shared.token)
        }
        #endif
        return DetailPosterResolver.initialLayout(movie: movie, account: APIClient.shared.token)
    }

    private var posterArtwork: DetailPosterArtwork? { posterLayout.artwork }
    private var usesLandscapeLayout: Bool { posterLayout.isLandscape }
    @State private var showPosterResources = false
    @State private var tpdbArtwork: TPDBLandscape?
    @State private var tpdbArtworkKey = ""
    private var activeTPDBArtwork: TPDBLandscape? { tpdbArtworkKey == posterRequestKey ? tpdbArtwork : nil }
    @State private var posterAccountEpoch = UUID()
    @State private var reviewPanelHeight: CGFloat = 76
    @StateObject private var reviewsVM = ReviewsListViewModel()
    @ObservedObject private var externalSettings = ExternalLibrarySettings.shared
    @State private var showSearch = false
    @Environment(\.availableLayoutSize) private var layoutSize
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState
    @State private var showLogin = false

    init(movieID: String, seed: Movie? = nil, autoLaunch: PlaybackAutoLaunch? = nil) {
        self.movieID = movieID
        self.autoLaunch = autoLaunch
        // A clicked list record with a complete poster identity can start image
        // discovery immediately, independently of the detail/review requests.
        // Incomplete records retain the existing metadata-first path.
        let trusted = seed.flatMap { DetailPosterResolver.navigationSeed($0, movieID: movieID) }
        posterSeed = trusted
        let model = MovieDetailViewModel(movieID: movieID)
        model.movie = trusted
        _vm = StateObject(wrappedValue: model)
    }

    init(movie: Movie) { self.init(movieID: movie.id, seed: movie) }

    #if DEBUG
    init(fixture: Movie) {
        movieID = fixture.id
        posterSeed = nil
        let model = MovieDetailViewModel(movieID: fixture.id)
        model.movie = fixture
        _vm = StateObject(wrappedValue: model)
    }

    init(authErrorFixture message: String, isAuth: Bool) {
        movieID = "auth-fixture"
        posterSeed = nil
        autoLaunch = nil
        let model = MovieDetailViewModel(movieID: "auth-fixture")
        model.errorMessage = message
        model.isAuthError = isAuth
        model.isLoading = false
        _vm = StateObject(wrappedValue: model)
    }
    #endif

    var body: some View {
        ScrollView(.vertical) {
            if let movie = vm.movie {
                detailContent(movie)
            } else if vm.isLoading {
                ProgressView().tint(.white).padding(.top, 120)
            } else if let err = vm.errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 40)).foregroundColor(.orange)
                    Text(err)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .accessibilityIdentifier("detail-error-message")
                    Button("重试") { Task { await reloadDetail() } }
                        .buttonStyle(.borderedProminent)
                    if vm.isAuthError {
                        Button("去登录") { showLogin = true }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("detail-error-login")
                    }
                }
                .foregroundStyle(.primary)
                .colorScheme(.dark)
                .padding(.top, 120)
            }
        }
        .scrollIndicators(.hidden)
        .modifier(HorizontalScrollLock())
        .background {
            Group {
                if let movie = vm.movie {
                    detailBackground(movie)
                } else {
                    // Same dark page treatment as a successful detail load, so a
                    // failed request does not flash a white system background.
                    detailPageBackground
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if usesLandscapeLayout { detailChrome }
        }
        .ignoresSafeArea(edges: usesLandscapeLayout ? [] : .top)
        .overlay(alignment: .top) {
            if !usesLandscapeLayout { detailChrome }
        }
        .sheet(isPresented: $showOnlinePlayback, onDismiss: { onlinePlaybackModel.cancelPending() }) {
            if let movie = vm.movie {
                OnlinePlaybackSheet(number: movie.displayNumber, model: onlinePlaybackModel, versions: $onlineVersions)
                    .onAppear {
                        onlinePlaybackModel.historyMovie = movie
                        onlinePlaybackModel.historyArtwork = posterArtwork?.image ?? activeTPDBArtwork?.image
                    }
            }
        }
        .onChange(of: movieID) { _, _ in
            showOnlinePlayback = false; onlinePlaybackModel.reset(); onlineVersions = false
        }
        // Build 385: warm the 115 file/stream caches while the user reads
        // the detail page, so 播放 115 原画 skips the search. Once per
        // movie id; fire-and-forget and silent on failure.
        .task(id: vm.movie?.id) {
            if let movie = vm.movie { Pan115PlayerViewModel.prefetch(movie: movie) }
        }
        .onChange(of: vm.movie?.displayNumber) { _, _ in
            onlinePlaybackModel.reset(); onlineVersions = false
        }
        .sheet(isPresented: $showPosterResources) {
            if let movie = vm.movie {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 24) {
                            playSection(movie)
                            magnetsSection(movie)
                        }.padding(.vertical)
                    }
                    .navigationTitle("播放与下载资源")
                    .toolbar { ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showPosterResources = false }
                    } }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .avdbCatalogAccountChanged)) { _ in
            var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
            withTransaction(transaction) { posterAccountEpoch = UUID(); posterPresentation = nil }
            showOnlinePlayback = false; onlinePlaybackModel.reset()
            Task { await reloadDetail() }
        }
        .sheet(isPresented: $showLogin) {
            LoginView()
                .environmentObject(appState)
        }
        .alert("操作未完成", isPresented: Binding(
            get: { vm.movie != nil && vm.errorMessage != nil },
            set: { if !$0 { vm.errorMessage = nil } }
        )) { Button("好", role: .cancel) { vm.errorMessage = nil } }
        message: { Text(vm.errorMessage ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: .tpdbCoverChanged)) { _ in
            tpdbArtwork = nil; tpdbArtworkKey = ""; posterAccountEpoch = UUID()
        }
        .task(id: posterRequestKey + "#tpdb") {
            let key = posterRequestKey
            tpdbArtwork = nil; tpdbArtworkKey = ""
            guard let movie = posterMovie, movie.type == "2" else { return }
            let result = await TPDBArtworkService.resolve(movie: movie, namespace: DetailPosterResolver.identity(movie: movie, account: APIClient.shared.token))
            guard !Task.isCancelled, posterRequestKey == key else { return }
            tpdbArtwork = result; tpdbArtworkKey = key
        }
        .task(id: posterRequestKey) {
            guard let movie = posterMovie else { return }
            let key = posterRequestKey
            let account = APIClient.shared.token
            let generation = UUID()
            let initial = posterLayout
            setPosterPresentation(.init(key: key, generation: generation, layout: initial))
            // Warm positive/negative and definite unsupported outcomes are final for
            // this visit. Metadata changes cannot reprobe or flip the chosen layout.
            guard case .resolving = initial else { return }
            let art: DetailPosterArtwork?
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") {
                art = await DetailPosterResolver.fixtureResolve(movie: movie, account: account) {
                    if ProcessInfo.processInfo.arguments.contains("--delayed-detail-poster") {
                        do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { return nil }
                    }
                    return Self.neutralHeroArtwork(wide: false)
                }
            } else {
                art = await DetailPosterResolver.resolveShared(movie: movie, account: account)
            }
            #else
            art = await DetailPosterResolver.resolveShared(movie: movie, account: account)
            #endif
            guard !Task.isCancelled, posterRequestKey == key, APIClient.shared.token == account,
                  var presentation = posterPresentation else { return }
            presentation.complete(art, key: key, generation: generation)
            setPosterPresentation(presentation)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: 76)
        }
        .overlay(alignment: .bottom) {
            if let movie = vm.movie, !ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") || ProcessInfo.processInfo.arguments.contains("--long-detail-title") || ProcessInfo.processInfo.arguments.contains("--detail-hero-reviews-panel") {
                DraggableReviewsPanel(
                    movieID: movie.id,
                    total: movie.commentsCount ?? 0,
                    panelHeight: $reviewPanelHeight,
                    vm: reviewsVM,
                    availableHeight: max(280, layoutSize.height),
                    shareMovie: movie,
                    shareCover: posterArtwork?.image ?? activeTPDBArtwork?.image
                )
                .frame(height: reviewPanelHeight, alignment: .top)
                .accessibilityIdentifier("detail-reviews-panel")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(AdaptiveLayout.isPad ? .visible : .hidden, for: .tabBar)
        .stationaryDetailBackGesture()
        .navigationDestination(isPresented: $showSearch) { SearchView() }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") { return }
            if ProcessInfo.processInfo.arguments.contains("--detail-auth-fixture") { return }
            #endif
            await reloadDetail()
            // Build 281: the detail payload feeds the on-device recommender (no extra request).
            if let movie = vm.movie { RecommendationIngest.remember(movie) }
            if let autoLaunch, !autoLaunchDone, let movie = vm.movie {
                autoLaunchDone = true
                launchResume(autoLaunch, movie: movie)
            }
            if let movie = vm.movie {
                await reviewsVM.load(movieID: movie.id)
            }
        }
        .fullScreenCover(isPresented: $play115, onDismiss: { pan115FromStart = false }) {
            if let movie = vm.movie { Pan115PlayerView(movie: movie, historyArtwork: posterArtwork?.image ?? activeTPDBArtwork?.image, startFromBeginning: pan115FromStart) }
        }
        .fullScreenCover(item: $onlineResume.plan) { plan in
            OnlineQualityPlayer(plan: plan, historyMovie: vm.movie,
                                historyArtwork: posterArtwork?.image ?? activeTPDBArtwork?.image,
                                startFromBeginning: onlineResume.startFromBeginning)
                .id(plan.id)
        }
        .overlay(alignment: .top) { onlineResumeBanner }
        .onDisappear { onlineResume.cancel() }
        .task(id: aiCoverKey) {
            let art = usesLandscapeLayout ? nil : posterArtwork
            aiCover.prepare(image: art?.image, source: art?.sourceURL ?? "", nativeWidth: art?.nativeWidth ?? 0,
                            nativeHeight: art?.nativeHeight ?? 0, number: vm.movie?.displayNumber,
                            mode: AICoverEnhanceMode(rawValue: aiCoverMode) ?? .auto)
        }
        .fullScreenCover(isPresented: $showCoverViewer) {
            if let art = posterArtwork { AICoverViewer(image: art.image, model: aiCover) }
        }
        .fullScreenCover(isPresented: $showTrailer) {
            if let url = vm.movie?.previewVideoURL.flatMap(URL.init) {
                TrailerPlayerView(url: url, onClose: { showTrailer = false })
            }
        }
    }

    private func setPosterPresentation(_ presentation: DetailPosterPresentation<DetailPosterArtwork>) {
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction) { posterPresentation = presentation }
    }

    private var detailChrome: some View {
        HStack(spacing: 10) {
            chromeButton("chevron.left") { dismiss() }
            Spacer(minLength: 0)
            // 分享卡片入口：菜单含「生成卡片」，封面借详情已解析的 posterArtwork。
            MovieShareCardMenuButton(movie: vm.movie,
                                     cover: posterArtwork?.image ?? activeTPDBArtwork?.image,
                                     landscape: usesLandscapeLayout)
            chromeButton("magnifyingglass") { showSearch = true }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func chromeButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .background(.black.opacity(usesLandscapeLayout ? 0 : 0.30), in: Circle())
                .liquidGlassCircle(interactive: false)
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        .accessibilityLabel(icon == "chevron.left" ? "返回" : "搜索")
    }

    private func detailBackground(_ movie: Movie) -> some View {
        // Bitmap blur was pre-rendered once off-main; scrolling does not run a filter.
        if let art = posterArtwork {
            return AnyView(ZStack {
                Color(art.tint)
                Image(uiImage: art.backdrop).resizable().scaledToFill().opacity(0.22)
                Color(art.tint).opacity(0.65)
            }.clipped())
        }
        return AnyView(legacyDetailBackground(movie))
    }

    private var detailPageBackground: some View {
        // 进详情时不要对整屏封面做实时 blur，否则 push 转场会掉帧。
        ZStack {
            Color(red: 0.12, green: 0.12, blue: 0.14)
            LinearGradient(
                colors: [
                    Color(red: 0.24, green: 0.22, blue: 0.25).opacity(0.85),
                    Color(red: 0.10, green: 0.10, blue: 0.12)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            LinearGradient(
                colors: [.white.opacity(0.16), .clear, .black.opacity(0.18)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    private func legacyDetailBackground(_ movie: Movie) -> some View {
        detailPageBackground
    }

    private func reloadDetail() async {
        await vm.load()
        if vm.isAuthError, APIClient.shared.hasToken {
            // Build 340: a business endpoint's auth error does not mark the
            // session by itself; AppState revalidates against the profile
            // endpoint, which alone arbitrates the credential.
            appState.revalidateCredential()
        }
    }

    private func detailContent(_ movie: Movie) -> some View {
        VStack(spacing: 0) {
            if usesLandscapeLayout {
                heroHeader(movie)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("legacy-landscape-header")
            } else {
                // Resolving has exactly the portrait viewport and real metadata /
                // actions, but no speculative cover (especially no wide fallback).
                portraitHero(movie, art: posterArtwork)
                movieInfoCard(movie).padding(.horizontal, 20).padding(.top, 24)
            }

            VStack(alignment: .leading, spacing: 20) {
                if let tags = movie.tags, !tags.isEmpty { tagsSection(tags) }
                if let actors = movie.actors, !actors.isEmpty { actorsSection(actors) }
                if let summary = movie.summary, !summary.isEmpty { summarySection(summary) }
                if let trailer = movie.previewVideoURL, let url = URL(string: trailer) {
                    deferredSection { trailerSection(url) }
                }
                if let images = movie.previewImages, !images.isEmpty {
                    deferredSection { previewImagesSection(images) }
                }
                // Build 381: logged-in users also get the magnet section at
                // zero magnets so 提交磁鏈 is reachable for unseeded movies.
                if (movie.magnetsCount ?? 0) > 0 || externalSettings.enabled || APIClient.shared.hasToken {
                    deferredSection { magnetsSection(movie) }
                }
                if !vm.actorMovies.isEmpty {
                    deferredSection { actorMoviesSection(vm.actorMovies) }
                }
                if !vm.relatedMovies.isEmpty {
                    deferredSection { relatedSection(vm.relatedMovies) }
                }
                deferredSection { relatedListsSection }
            }
            .padding(.top, 26)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemBackground))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        }
        .frame(maxWidth: AdaptiveLayout.isPad ? 900 : AdaptiveLayout.contentMaxWidth)
        .frame(maxWidth: .infinity)
    }

    /// Build 372: runtime top safe-area inset of the key window (notch, Dynamic
    /// Island, or plain status bar). The detail page ignores the top safe area,
    /// so SwiftUI would report 0 here; the window inset stays correct.
    private var portraitHeroTopInset: CGFloat {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let inset = (windows.first { $0.isKeyWindow } ?? windows.first)?.safeAreaInsets.top ?? 0
        return max(0, inset)
    }

    /// Build 373: plain fill behind the hero while the cover is still loading
    /// (the Build 372 tinted backdrop is replaced by the mirrored continuation).
    private func portraitHeroTopBackdrop(tint: UIColor) -> some View {
        Color(tint)
    }

    /// Build 373: the strip above the shifted sharp cover is the cover's own top,
    /// mirrored upward and blurred, and it fades down across the safe-area
    /// boundary into the sharp cover so the hard edge disappears.
    /// Blur ~7 pt and fade ~26 pt follow the approved mock.
    private func portraitHeroTopContinuation(image: UIImage, width: CGFloat,
                                             imageHeight: CGFloat, topInset: CGFloat) -> some View {
        let blurRadius: CGFloat = 7
        let fadeLength: CGFloat = 26
        // Mirroring keeps the artwork continuous at the boundary: the row just
        // above it is the same row as the sharp cover's top row.
        // Flipping about the centre keeps the content inside the layout bounds;
        // shifting up by (imageHeight - topInset) puts the image's top edge on
        // the safe-area boundary.
        let mirrored = Image(uiImage: image).resizable().scaledToFill()
            .frame(width: width, height: imageHeight, alignment: .top)
            .scaleEffect(x: 1, y: -1, anchor: .center)
            .offset(y: topInset - imageHeight)
            .blur(radius: blurRadius, opaque: true)
        // Blurred copy of the sharp cover itself, only below the boundary, so the
        // fade below the boundary dissolves blurred artwork into sharp artwork.
        let belowBoundary = Image(uiImage: image).resizable().scaledToFill()
            .frame(width: width, height: imageHeight, alignment: .top)
            .clipped()
            .offset(y: topInset)
            .blur(radius: blurRadius, opaque: true)
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    Color.clear.frame(height: topInset)
                    Color.black
                }
            }
        return ZStack(alignment: .top) {
            mirrored
            belowBoundary
        }
        .frame(width: width, height: imageHeight, alignment: .top)
        .clipped()
        .mask(alignment: .top) {
            VStack(spacing: 0) {
                Color.black.frame(height: topInset)
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: fadeLength)
                Color.clear
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Build 374: the portrait cover is shown complete, at full width, down to
    /// its own bottom edge (Build 372/373 clipped the shifted cover's bottom at
    /// the old hero frame and faded it into the tint). Its height follows the
    /// displayed artwork's aspect ratio.
    private func portraitCoverHeight(image: UIImage?, width: CGFloat, fallback: CGFloat) -> CGFloat {
        guard let image, image.size.width > 0, image.size.height > 0 else { return fallback }
        return width * image.size.height / image.size.width
    }

    /// Build 374: below the sharp cover, the cover's own bottom artwork is
    /// mirrored downward and blurred (same idea as the Build 373 top
    /// continuation), so the metadata and actions sit on the cover's colours
    /// instead of a flat band with a hard cut. It starts exactly at the sharp
    /// cover's bottom edge, never over the sharp artwork, and dissolves into
    /// the page background at the bottom of the hero.
    private func portraitHeroBottomContinuation(image: UIImage, width: CGFloat,
                                                coverHeight: CGFloat, coverBottom: CGFloat) -> some View {
        let blurRadius: CGFloat = 16
        // Flipping about the centre keeps the content inside the layout bounds;
        // after the flip the image's bottom row is its top row. Offsetting down
        // by coverBottom puts that row on the cover's bottom edge.
        let mirrored = Image(uiImage: image).resizable()
            .frame(width: width, height: coverHeight)
            .scaleEffect(x: 1, y: -1, anchor: .center)
            .offset(y: coverBottom)
            .blur(radius: blurRadius, opaque: true)
        return ZStack(alignment: .top) {
            mirrored
        }
        .frame(width: width, alignment: .top)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .mask(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: coverBottom)
                Rectangle().fill(.black)
            }
        }
        .mask(alignment: .bottom) {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 90)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func portraitHero(_ movie: Movie, art: DetailPosterArtwork?) -> some View {
        let tint = art?.tint ?? UIColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1)
        let geometry = DetailPortraitGeometry(availableSize: layoutSize, isPad: AdaptiveLayout.isPad)
        let width = geometry.width
        let imageHeight = geometry.imageHeight
        // Build 372: the portrait page ignores the top safe area, so the sharp
        // cover used to start under the notch / Dynamic Island. Shift the sharp
        // cover down by the device's own top safe-area inset.
        // Build 373: the strip above is filled by portraitHeroTopContinuation.
        // Build 374: the sharp cover is no longer clipped at the old hero
        // frame; it runs to its own bottom edge at full width.
        let topInset = portraitHeroTopInset
        let displayImage: UIImage?
        if let art {
            displayImage = aiCover.display(art.image)
        } else {
            displayImage = nil
        }
        let coverHeight = portraitCoverHeight(image: displayImage, width: width, fallback: imageHeight)
        let coverBottom = topInset + coverHeight
        return VStack(spacing: 0) {
            ZStack(alignment: .top) {
                portraitHeroTopBackdrop(tint: tint)
                    .frame(width: width, height: coverBottom, alignment: .top)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Group {
                    if let displayImage {
                        Image(uiImage: displayImage).resizable()
                    } else {
                        Color(tint).overlay(alignment: .top) {
                            ProgressView().tint(.white.opacity(0.65)).padding(.top, 120)
                        }
                    }
                }
                .frame(width: width, height: coverHeight, alignment: .top)
                .clipped()
                .offset(y: topInset)
                .contentShape(Rectangle())
                .onTapGesture { if art != nil, aiCover.viewerTapAllowed { showCoverViewer = true } }
                .modifier(AICoverPressToCompare(model: aiCover))
                .accessibilityHidden(true)
                .accessibilityIdentifier("detail-hero-artwork")
                // Build 373: drawn above the sharp cover so the blurred continuation
                // can fade down across the safe-area boundary into the artwork.
                if let displayImage, topInset > 0 {
                    portraitHeroTopContinuation(image: displayImage, width: width,
                                                imageHeight: coverHeight, topInset: topInset)
                }
            }
            .frame(width: width, height: coverBottom, alignment: .top)
            .clipped()

            // Build 374: metadata and the action row sit below the sharp cover,
            // on the mirrored blurred continuation. No bottom fade covers the art.
            VStack(alignment: .leading, spacing: 0) {
                portraitMetadata(movie)
                    .padding(.horizontal, 18).padding(.top, 10)
                // Build 286: AI 增强 sits under the metadata row, never on top of the cover art.
                if art != nil, AICoverMetaChip.visible(aiCover) {
                    AICoverMetaChip(model: aiCover) { showCoverViewer = true }
                        .padding(.horizontal, 18).padding(.top, 10)
                        .transition(.opacity)
                }
                portraitControls(movie)
                    .padding(.horizontal, 18).padding(.top, 10)
                if showCoverTitle {
                    DetailReadableTitle(title: movie.displayTitle,
                                        identifier: art == nil ? "resolving-hero-title" : "portrait-hero-title",
                                        font: .system(size: portraitTitleSize * (AdaptiveLayout.isPad ? 1.24 : 1), weight: .bold),
                                        collapsedLines: 2,
                                        showTranslate: TitleTranslator.needsTranslation(
                                            title: movie.title ?? "", originTitle: movie.originTitle))
                        .shadow(color: .black.opacity(0.25), radius: 8)
                        .padding(.horizontal, 32).padding(.top, 18)
                    // Build 351: the translated title rides under the
                    // original once the plot translation has run.
                    if vm.showingTranslation, let translated = vm.translatedTitle, !translated.isEmpty {
                        Text(translated)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 32)
                            .padding(.top, 6)
                            .accessibilityIdentifier("portrait-hero-title-zh")
                    }
                }
                if let summary = movie.summary, !summary.isEmpty {
                    Text(summary).font(.subheadline).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18).padding(.top, 18)
                        .accessibilityIdentifier("portrait-hero-synopsis")
                } else {
                    Text("「\(movie.displayNumber)」").font(.system(size: 13))
                        .frame(maxWidth: .infinity).padding(.top, 22)
                }
                PlaybackResourceCards(configured115: Pan115Settings.shared.isConfigured,
                                       onlineAvailable: movie.type != "2" && OnlineIdentity.key(movie.displayNumber) != nil,
                                       externalAvailable: (movie.magnetsCount ?? 0) > 0 || externalSettings.enabled,
                                       play115: { play115 = true },
                                       openOnline: { showOnlinePlayback = true },
                                       openExternal: { showPosterResources = true })
                .padding(.horizontal, 18).padding(.top, 30)
                .buttonStyle(.plain)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("portrait-hero-resources")
            }
            .padding(.bottom, 10)
        }
        .background(alignment: .top) {
            if let displayImage {
                portraitHeroBottomContinuation(image: displayImage, width: width,
                                               coverHeight: coverHeight, coverBottom: coverBottom)
            }
        }
        .foregroundStyle(.white)
        .frame(width: width)
    }



    // Text wraps at narrow widths / accessibility sizes instead of forcing the
    // metadata or controls outside the available detail width.
    private func portraitMetadata(_ movie: Movie) -> some View {
        let values = [movie.displayNumber, movie.releaseDate,
                      movie.duration.map { "\($0 / 60) 小时 \($0 % 60) 分钟" },
                      movie.hasCnsub == true ? "中字" : nil].compactMap { $0 }
        return Text(values.joined(separator: " · "))
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("portrait-hero-metadata")
    }

    private func portraitControls(_ movie: Movie) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                portraitPlayButton
                portraitActionGroup(movie)
            }
            // Large Dynamic Type can need a full-width play label. Never shrink
            // the four existing 44pt action hit targets to keep a single row.
            VStack(spacing: 12) {
                portraitPlayButton.frame(maxWidth: .infinity)
                portraitActionGroup(movie).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        // Do not apply an identifier to ViewThatFits: SwiftUI forwards it to
        // the selected branch and replaces the play button's stable AX identity.
    }

    /// Build 280: the detail play button offers 续播 when 观看历史 has a resumable position on 115 / online.
    private var historyResume: (launch: PlaybackAutoLaunch, title: String, compact: String, source: String, progress: Double?)? {
        guard let movie = vm.movie, let item = historyStore.items.first(where: { $0.movieID == movie.id }) else { return nil }
        let route = PlaybackHistoryRoute.route(source: item.source, isTangxin: false)
        switch route {
        case .pan115: break
        case .online: guard movie.type != "2", OnlineIdentity.key(movie.displayNumber) != nil else { return nil }
        default: return nil
        }
        let key = PlaybackResumeKey.make(number: movie.displayNumber, source: item.source)
        let entry = key.flatMap { PlaybackResumeStore.shared.entry($0, scope: historyStore.scope) }
        let position = entry?.position ?? item.position, length = entry?.length ?? item.length
        guard let title = PlaybackResumePolicy.buttonTitle(position: position, length: length, source: item.source),
              let compact = PlaybackResumePolicy.compactTitle(position: position, length: length) else { return nil }
        return (PlaybackAutoLaunch(route: route, fromBeginning: false, position: item.position, length: item.length), title, compact,
                item.source ?? "", PlaybackResumePolicy.progress(position: position, length: length))
    }

    private func playPrimary() {
        if let resume = historyResume, let movie = vm.movie { launchResume(resume.launch, movie: movie) }
        else { play115 = true }
    }

    private func launchResume(_ launch: PlaybackAutoLaunch, movie: Movie) {
        // Older (≤279) history entries only have the history position: seed the 番号+来源 book once.
        if case .online(let label) = launch.route, let key = PlaybackResumeKey.make(number: movie.displayNumber, source: label) {
            PlaybackResumeStore.shared.seed(key, position: launch.position, length: launch.length, scope: historyStore.scope)
        }
        switch launch.route {
        case .pan115:
            if let key = PlaybackResumeKey.make(number: movie.displayNumber, source: "115") {
                PlaybackResumeStore.shared.seed(key, position: launch.position, length: launch.length, scope: historyStore.scope)
            }
            pan115FromStart = launch.fromBeginning
            play115 = true
        case .online(let label):
            guard let source = OnlineSource.allCases.first(where: { $0.label == label }) else { showOnlinePlayback = true; return }
            onlineResume.start(source, number: movie.displayNumber, fromBeginning: launch.fromBeginning)
        case .javdb, .tangxin, .one, .detailsOnly:
            break // stay on the detail page
        }
    }

    @ViewBuilder private var onlineResumeBanner: some View {
        switch onlineResume.phase {
        case .idle: EmptyView()
        case .working(let text):
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text(text).font(.footnote.weight(.semibold)).lineLimit(2)
                Button("取消") { onlineResume.cancel() }.font(.footnote.weight(.bold))
            }
            .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 10)
            .background(.black.opacity(0.75), in: Capsule())
            .padding(.top, 60)
            .accessibilityIdentifier("detail.resume.online")
        case .failed(let text):
            HStack(spacing: 10) {
                Text(text).font(.footnote).lineLimit(3)
                Button("手动选择") { onlineResume.cancel(); showOnlinePlayback = true }.font(.footnote.weight(.bold))
                Button { onlineResume.cancel() } label: { Image(systemName: "xmark") }
            }
            .foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 10)
            .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 14))
            .padding(.top, 60).padding(.horizontal, 16)
            .accessibilityIdentifier("detail.resume.failed")
        }
    }

    /// Build 288: one compact pill for both 「▶ 播放」 and 「▶ 续播 02:25」 (source + 从头播放 in the long-press menu,
    /// watched fraction as a thin underline), so the icon group always stays on the same row.
    private var portraitPlayButton: some View {
        let resume = historyResume
        return Button {
            GlassHaptic.tap()
            playPrimary()
        } label: {
            DetailPlayPill(title: resume?.compact ?? "播放", progress: resume?.progress, compact: true)
        }
        .buttonStyle(.plain)
        .contextMenu { playMenu }
        .accessibilityLabel(resume.map { $0.compact + ($0.source.isEmpty ? "" : "，来源 " + $0.source) } ?? "播放")
        .accessibilityHint(resume == nil ? "" : "长按可从头播放")
        .accessibilityIdentifier("portrait-hero-play")
    }

    @ViewBuilder private var playMenu: some View {
        if let resume = historyResume, let movie = vm.movie {
            Button { launchResume(resume.launch, movie: movie) } label: { Label(resume.title, systemImage: "clock.arrow.circlepath") }
            Button {
                var fromStart = resume.launch; fromStart.fromBeginning = true
                launchResume(fromStart, movie: movie)
            } label: { Label("从头播放", systemImage: "backward.end") }
        }
        Button { play115 = true } label: { Label("播放 115 原画", systemImage: "play.fill") }
    }

    private func portraitActionGroup(_ movie: Movie) -> some View {
        HStack(spacing: 0) {
            posterAction("arrow.down.circle", label: "下载资源") { showPosterResources = true }
            NavigationLink { MyListsView(movieID: movie.id) } label: {
                Image(systemName: "rectangle.stack.badge.plus")
                    .font(.system(size: 21, weight: .regular))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                    .frame(height: 36)   // Build 374: slightly shorter row
            }.accessibilityLabel("存入清单")
            posterAction(vm.reviewStatus == "want_watch" ? "heart.fill" : "heart", label: "想看") {
                Task { await vm.setReviewStatus("want_watch") }
            }
            .accessibilityIdentifier("detail-want-watch")
            .accessibilityValue(vm.reviewPending ? "正在保存" : (vm.reviewStatus == "want_watch" ? "已选中" : "未选中"))
            .accessibilityHint(vm.reviewStatus == "want_watch" ? "再次轻点取消想看" : "轻点标记想看")
            .disabled(vm.reviewPending || !vm.reviewLoaded)
            posterAction(vm.reviewStatus == "watched" ? "checkmark.rectangle.fill" : "checkmark.rectangle", label: "看过") {
                Task { await vm.setReviewStatus("watched") }
            }
            .accessibilityIdentifier("detail-watched")
            .accessibilityValue(vm.reviewPending ? "正在保存" : (vm.reviewStatus == "watched" ? "已选中" : "未选中"))
            .accessibilityHint(vm.reviewStatus == "watched" ? "再次轻点取消看过" : "轻点标记看过")
            .disabled(vm.reviewPending || !vm.reviewLoaded)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6).padding(.vertical, 2)
        // Build 335: match play — the home-style Liquid Glass capsule
        // replaces the clear capsule with a white outline.
        // Build 339: match play — .clear glass, backdrop shows through.
        .liquidGlass(interactive: false, clear: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("portrait-hero-actions")
    }

    private func posterAction(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 23, weight: .regular))
                .frame(width: 44, height: 44).contentShape(Rectangle())
                .frame(height: 36)   // Build 374: slightly shorter row below the full cover; 44 pt hit shape kept
        }.buttonStyle(.plain)
            .contentShape(Rectangle())
            .accessibilityLabel(label)
    }

    #if DEBUG
    private static func neutralHeroArtwork(wide: Bool) -> DetailPosterArtwork? {
        guard !wide else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        // Build 374: screenshot-only portrait fixture with the MFYD-211 cover
        // aspect (1170x1830) and a bright frame plus bottom bands, so the full
        // bottom edge and the mirrored continuation below it can be checked.
        let bottomProbe = ProcessInfo.processInfo.arguments.contains("--detail-hero-bottom-bands")
        let fixtureSize = bottomProbe ? CGSize(width: 700, height: 1095) : CGSize(width: 700, height: 1000)
        let image = UIGraphicsImageRenderer(size: fixtureSize, format: format).image { ctx in
            UIColor(red: 0.48, green: 0.36, blue: 0.29, alpha: 1).setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 700, height: 1000))
            UIColor(red: 0.74, green: 0.60, blue: 0.41, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 170, y: 100, width: 360, height: 360))
            UIColor(red: 0.21, green: 0.27, blue: 0.31, alpha: 1).setFill()
            ctx.cgContext.fill(CGRect(x: 130, y: 500, width: 440, height: 500))
            // Build 373: screenshot-only bands across the top of the neutral
            // fixture, so the mirrored, blurred top continuation is visible.
            // Never used by the app outside this debug launch argument.
            if ProcessInfo.processInfo.arguments.contains("--detail-hero-top-bands") {
                let bands: [UIColor] = [
                    UIColor(red: 0.85, green: 0.30, blue: 0.25, alpha: 1),
                    UIColor(red: 0.95, green: 0.75, blue: 0.30, alpha: 1),
                    UIColor(red: 0.30, green: 0.55, blue: 0.80, alpha: 1),
                    UIColor(red: 0.35, green: 0.70, blue: 0.45, alpha: 1),
                ]
                for (i, color) in bands.enumerated() {
                    color.setFill()
                    ctx.fill(CGRect(x: CGFloat(i) * 175, y: 0, width: 175, height: 70))
                }
                UIColor(red: 0.90, green: 0.90, blue: 0.92, alpha: 1).setFill()
                ctx.fill(CGRect(x: 0, y: 70, width: 700, height: 24))
            }
            if bottomProbe {
                let h = fixtureSize.height
                let bands: [UIColor] = [
                    UIColor(red: 0.30, green: 0.55, blue: 0.80, alpha: 1),
                    UIColor(red: 0.35, green: 0.70, blue: 0.45, alpha: 1),
                    UIColor(red: 0.95, green: 0.75, blue: 0.30, alpha: 1),
                    UIColor(red: 0.85, green: 0.30, blue: 0.25, alpha: 1),
                ]
                for (i, color) in bands.enumerated() {
                    color.setFill()
                    ctx.fill(CGRect(x: CGFloat(i) * 175, y: h - 110, width: 175, height: 110))
                }
                // Bright frame on all four edges: the bottom line must be visible.
                UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1).setStroke()
                let frame = UIBezierPath(rect: CGRect(x: 5, y: 5, width: 690, height: h - 10))
                frame.lineWidth = 10
                frame.stroke()
                let label = "BOTTOM EDGE" as NSString
                label.draw(at: CGPoint(x: 230, y: h - 80), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 52), .foregroundColor: UIColor.white])
            }
        }
        return DetailPosterArtwork(image: image, backdrop: image, tint: UIColor(red: 0.59, green: 0.50, blue: 0.45, alpha: 1), provenance: PosterProvenance(source: "fixture://neutral"))
    }
    #endif

    private func heroHeader(_ movie: Movie) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if showCoverTitle {
                DetailReadableTitle(title: movie.displayTitle, identifier: "landscape-detail-title",
                                    font: .system(size: 28, weight: .bold),
                                    showTranslate: TitleTranslator.needsTranslation(
                                        title: movie.title ?? "", originTitle: movie.originTitle))
                    .foregroundStyle(.white)
                if vm.showingTranslation, let translated = vm.translatedTitle, !translated.isEmpty {
                    Text(translated)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .accessibilityIdentifier("landscape-detail-title-zh")
                }
            }

            ZStack(alignment: .bottomTrailing) {
                if let art = activeTPDBArtwork {
                    Image(uiImage: art.image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("tpdb-landscape-artwork")
                } else {
                    JavDBImage(
                        // 优先顺序：JAVDB cover_url 无水印 → 首张剧照 → DMM 横版 → Tenhow 竖版
                        url: movie.coverURL,
                        fallbackURL: movie.previewImages?.first?.largeURL ?? movie.previewImages?.first?.thumbURL,
                        secondFallbackURL: movie.hdBackdropURL,
                        contentMode: .fill,
                        showsSourceLabel: true
                    )
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1.47, contentMode: .fit)
                    .clipped()
                }

                Button {
                    GlassHaptic.tap()
                    playPrimary()
                } label: {
                    Image(systemName: historyResume == nil ? "play.fill" : "clock.arrow.circlepath")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.96))
                        .frame(width: 56, height: 56)
                        .liquidGlassCircle()
                }
                .pressableGlass(scale: 0.9)
                .padding(12)
                .contextMenu { playMenu }
                .accessibilityLabel(historyResume?.title ?? "播放")
                .accessibilityIdentifier("landscape-hero-play")
            }
            .liquidCover(cornerRadius: 16)


            movieInfoCard(movie)

            HStack(spacing: 10) {
                GlassActionPill(
                    title: vm.reviewStatus == "want_watch" ? "已想看" : "想看",
                    icon: vm.reviewStatus == "want_watch" ? "heart.fill" : "heart",
                    isSelected: vm.reviewStatus == "want_watch",
                    tint: .pink,
                    minimumHitHeight: 44
                ) {
                    Task { await vm.setReviewStatus("want_watch") }
                }
                .disabled(vm.reviewPending || !vm.reviewLoaded)
                .accessibilityValue(vm.reviewPending ? "正在保存" : (vm.reviewStatus == "want_watch" ? "已选中" : "未选中"))
                GlassActionPill(
                    title: vm.reviewStatus == "watched" ? "已看過" : "看過",
                    icon: vm.reviewStatus == "watched" ? "checkmark.circle.fill" : "checkmark.circle",
                    isSelected: vm.reviewStatus == "watched",
                    tint: .green,
                    minimumHitHeight: 44
                ) {
                    Task { await vm.setReviewStatus("watched") }
                }
                .disabled(vm.reviewPending || !vm.reviewLoaded)
                .accessibilityValue(vm.reviewPending ? "正在保存" : (vm.reviewStatus == "watched" ? "已选中" : "未选中"))
                NavigationLink {
                    MyListsView(movieID: movie.id)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 14, weight: .semibold))
                        Text("存入清單")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                    .liquidGlass(interactive: false)
                }
                .pressableGlass(scale: 0.94)
            }
            .font(.caption)
            .padding(.bottom, 4)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func movieInfoCard(_ movie: Movie) -> some View {
        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 20) {
                detailLinkLine("番号：", movie.displayNumber) {
                    SeriesNumberMoviesView(
                        number: movie.codePrefix,
                        title: movie.displayNumber,
                        type: movie.catalogType
                    )
                }
                if let date = movie.releaseDate { detailInfoLine("发行日期：", date) }
                if let duration = movie.duration { detailInfoLine("长度：", "\(duration) 分钟") }
                if let director = movie.directorName, !director.isEmpty {
                    if let id = movie.directorID, !id.isEmpty {
                        detailLinkLine("导演：", director) {
                            DirectorMoviesView(directorID: id, title: director, type: movie.catalogType)
                        }
                    } else {
                        detailInfoLine("导演：", director, underline: true)
                    }
                }
                if let maker = movie.makerName, !maker.isEmpty {
                    if let id = movie.makerID, !id.isEmpty {
                        detailLinkLine("制作商：", maker) {
                            MakerMoviesView(makerID: id, title: maker, type: movie.catalogType)
                        }
                    } else {
                        detailInfoLine("制作商：", maker, underline: true)
                    }
                }
                if let series = movie.seriesName, !series.isEmpty, let id = movie.seriesID, !id.isEmpty {
                    detailLinkLine("系列：", series) {
                        SeriesMoviesView(seriesID: id, title: series, type: movie.catalogType)
                    }
                }
                let count = movie.reviewsCount ?? movie.commentsCount ?? 0
                detailInfoLine("评分：", count > 0 ? "共\(count)人评分" : movie.scoreText)
                    .accessibilityIdentifier("detail-info-rating")
                // Build 381 (official 1.9.47): 想看破解版 / 已求破解 / 已有LTX破解。
                CrackRequestButton(movie: movie)
                if usesLandscapeLayout {
                    if let art = activeTPDBArtwork {
                        Text(art.label).font(.system(size: 18)).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("detail-cover-source")
                    }
                } else if let art = posterArtwork {
                    Text(art.provenance.text).font(.system(size: 18)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("detail-cover-source")
                }
            }
            .padding(20)
            .padding(.trailing, movie.score == nil ? 0 : 62)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let score = movie.score, score > 0 {
                VStack(spacing: 1) {
                    Text("AvPlay").font(.caption2.weight(.bold))
                    Text(String(format: "%.1f", score)).font(.system(size: 28, weight: .bold))
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                .frame(width: 72, height: 86)
                .background {
                    let shape = UnevenRoundedRectangle(
                        bottomLeadingRadius: 18,
                        bottomTrailingRadius: 18,
                        style: .continuous
                    )
                    GlassBody(shape: shape, tint: .orange, tintStrength: 0.58)
                }
                .overlay {
                    GlassRim(
                        shape: UnevenRoundedRectangle(
                            bottomLeadingRadius: 18,
                            bottomTrailingRadius: 18,
                            style: .continuous
                        )
                    )
                }
                .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                .padding(.trailing, 18)
            }
        }
        .foregroundStyle(Color(red: 0.16, green: 0.12, blue: 0.13))
        .glassSurface(
            in: RoundedRectangle(cornerRadius: 16, style: .continuous),
            tint: Color(red: 0.98, green: 0.96, blue: 0.95),
            tintStrength: 0.96,
            elevation: 0.8,
            scrolling: true
        )
    }

    private func deferredSection<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        DeferredDetailSection(content: content)
    }

    private func detailInfoLine(_ label: String, _ value: String, underline: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(label)
            Text(value).underline(underline)
        }
        .font(.system(size: 18, weight: .regular))
    }

    private func detailLinkLine<D: View>(_ label: String, _ value: String, @ViewBuilder destination: () -> D) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(label)
            NavigationLink(destination: destination()) {
                Text(value)
                    .underline()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
        .font(.system(size: 18, weight: .regular))
    }

    private func heroAction(_ systemName: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.title3.weight(.medium))
                Text(title)
                    .font(.caption2)
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func headerSection(_ movie: Movie) -> some View {
        HStack(alignment: .top, spacing: 12) {
            JavDBImage(url: movie.coverURL ?? movie.thumbURL, fallbackURL: movie.hdCoverURL)
                .frame(width: 120, height: 168)
                .liquidCover(cornerRadius: 10)

            VStack(alignment: .leading, spacing: 6) {
                Text(movie.displayNumber)
                    .font(.title3.bold())
                    .textSelection(.enabled)
                    .onTapGesture {
                        UIPasteboard.general.string = movie.displayNumber
                    }

                Text(movie.displayTitle)
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                HStack(spacing: 12) {
                    if let score = movie.score, score > 0 {
                        Label(String(format: "%.2f", score), systemImage: "star.fill")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                    if let date = movie.releaseDate {
                        Label(date, systemImage: "calendar")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                HStack(spacing: 12) {
                    if let duration = movie.duration {
                        Label("\(duration)分钟", systemImage: "clock")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    if movie.hasCnsub == true {
                        Label("中字", systemImage: "character.bubble.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                    if movie.hasPreviewVideo == true {
                        Label("预览", systemImage: "play.circle")
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }

                // 制作信息
                VStack(alignment: .leading, spacing: 3) {
                    if let maker = movie.makerName { infoRow("片商", maker) }
                    if let director = movie.directorName { infoRow("导演", director) }
                    if let publisher = movie.publisherName { infoRow("发行", publisher) }
                    if let series = movie.seriesName { infoRow("系列", series) }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(label).foregroundColor(.gray)
            Text(value).lineLimit(2)
        }
    }

    private func tagsSection(_ tags: [Tag]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "标签", icon: "tag.fill", trailingTitle: nil)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(Array(tags.enumerated()), id: \.element.id) { idx, tag in
                    NavigationLink {
                        TagMoviesView(tag: tag, catalogType: vm.movie?.catalogType ?? "0")
                    } label: {
                        Text(tag.name ?? "")
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .glassSurface(in: Capsule(), elevation: 0.35, scrolling: true)
                            .contentShape(Capsule())
                    }
                    .pressableGlass(scale: 0.94)
                    }
            }
        }
        .padding(.horizontal)
    }

    private func actorsSection(_ actors: [Actor]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "演员", icon: "person.2.fill", trailingTitle: nil)
                .padding(.horizontal)

            // 静态自适应网格，避免横向 ScrollView 让头像被手指拖动。
            // 演员较多时自动换行，点击进入详情的行为保持不变。
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 70, maximum: 82), spacing: 12)],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(actors) { actor in
                    NavigationLink {
                        ActorDetailView(actorID: actor.id)
                    } label: {
                        VStack(spacing: 4) {
                            ActorAvatarArtwork(actor: actor, numbers: [vm.movie?.number].compactMap { $0 })
                                .frame(width: 70, height: 70)
                                .clipShape(Circle())
                            Text(actor.name ?? "")
                                .font(.caption2)
                                .lineLimit(1)
                                .frame(width: 70)
                        }
                        .frame(width: 70)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal)
        }
    }

    private func summarySection(_ summary: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "简介", icon: "text.alignleft", trailingTitle: nil)
            Text(vm.showingTranslation ? (vm.translatedPlot ?? summary) : summary)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassSurface(in: RoundedRectangle(cornerRadius: 14, style: .continuous), elevation: 0.4, scrolling: true)
            // Build 351: on-device xAI translation. The button exists only
            // when a key is configured and the plot is Japanese.
            if vm.canTranslatePlot {
                HStack(spacing: 12) {
                    Button {
                        Task { await vm.toggleTranslation() }
                    } label: {
                        HStack(spacing: 6) {
                            if vm.translationBusy { ProgressView().controlSize(.small) }
                            Text(vm.showingTranslation ? "查看原文" : "翻译成中文")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .disabled(vm.translationBusy)
                    .accessibilityIdentifier("detail-translate-plot")
                    if let error = vm.translationError, !vm.showingTranslation {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                            .accessibilityIdentifier("detail-translate-error")
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal)
    }

    private func previewImagesSection(_ images: [PreviewImage]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "剧照", icon: "photo.on.rectangle", trailingTitle: nil)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { idx, img in
                        JavDBImage(url: img.largeURL ?? img.thumbURL, maxPixelSize: 720)
                            .frame(width: 260, height: 160)
                            .liquidCover(cornerRadius: 14)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func playSection(_ movie: Movie) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("播放").font(.headline)
                Text("115 原画")
                    .font(.caption)
                    .foregroundColor(JAVDBPalette.accent)
            }

            Button {
                play115 = true
            } label: {
                HStack {
                    Image(systemName: "play.circle.fill")
                        .foregroundColor(JAVDBPalette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("播放 115 原画")
                            .foregroundColor(.primary)
                        Text(Pan115Settings.shared.isConfigured
                             ? "等待离线完成后自动播放"
                             : "请先在「我的」填写 115 Cookie")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(.gray)
                }
                .padding()
                .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal)
    }

    private func trailerSection(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "预告片", icon: "play.rectangle.fill", trailingTitle: nil)
            Button {
                GlassHaptic.tap()
                showTrailer = true
            } label: {
                ZStack {
                    JavDBImage(url: vm.movie?.coverURL ?? vm.movie?.thumbURL, contentMode: .fill)
                        .frame(height: 180)
                        .clipped()
                    LinearGradient(
                        colors: [.black.opacity(0.15), .black.opacity(0.45)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .liquidGlassCircle()
                }
                .liquidCover(cornerRadius: 16)
            }
            .pressableGlass(scale: 0.98)
        }
        .padding(.horizontal)
    }

    private func magnetsSection(_ movie: Movie) -> some View {
        MagnetSectionContent(
            movie: movie,
            magnets: vm.magnets,
            loadingMagnets: vm.loadingMagnets,
            externalStatus: vm.externalStatus
        )
        .padding(.horizontal)
        .task(id: externalSettings.revision) { await vm.loadMagnets() }
    }

    /// 磁链排序方式（@AppStorage 记住选择；对齐官方 1.9.46 五项排序与文案）。
    private enum MagnetSortOrder: String, CaseIterable, Identifiable {
        case `default`
        case dateDesc
        case sizeDesc
        case sizeAsc
        case filesAsc

        var id: String { rawValue }

        var title: String {
            switch self {
            case .default: return "預設排序"
            case .dateDesc: return "日期（新→舊）"
            case .sizeDesc: return "文件大小（大→小）"
            case .sizeAsc: return "文件大小（小→大）"
            case .filesAsc: return "文件數（少→多）"
            }
        }
    }

    /// Build 371 (official 1.9.46): magnet list type filter, persisted.
    private enum MagnetTypeFilter: String, CaseIterable, Identifiable {
        case all
        case magnet
        case ed2k
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return "全部"
            case .magnet: return "磁力"
            case .ed2k: return "ED2K"
            }
        }
        func includes(_ magnet: Magnet) -> Bool {
            switch self {
            case .all: return true
            case .magnet: return !magnet.isED2K
            case .ed2k: return magnet.isED2K
            }
        }
    }

    /// 磁力链接段内容：标题行带排序菜单，列表按所选方式排序（缺字段沉底、保持原序稳定）。
    private struct MagnetSectionContent: View {
        let movie: Movie
        let magnets: [Magnet]
        let loadingMagnets: Bool
        let externalStatus: String?
        @AppStorage("avdb.magnetSort") private var sortRaw = MagnetSortOrder.default.rawValue
        @AppStorage("avdb.magnetTypeFilter") private var filterRaw = MagnetTypeFilter.all.rawValue
        // Build 381 (official 1.9.47): 提交磁鏈入口。
        @State private var showMagnetSubmit = false

        private var typeFilter: MagnetTypeFilter {
            MagnetTypeFilter(rawValue: filterRaw) ?? .all
        }

        private var sortOrder: MagnetSortOrder {
            MagnetSortOrder(rawValue: sortRaw) ?? .default
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    GlassSectionHeader(
                        title: "磁力链接",
                        icon: "link",
                        badge: "\(movie.magnetsCount ?? 0)",
                        trailingTitle: nil
                    )
                    Spacer()
                    Menu {
                        ForEach(MagnetSortOrder.allCases) { order in
                            Button {
                                sortRaw = order.rawValue
                            } label: {
                                if order == sortOrder {
                                    Label(order.title, systemImage: "checkmark")
                                } else {
                                    Text(order.title)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(sortOrder.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.systemGray5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .accessibilityIdentifier("magnet-sort-menu")
                    .disabled(magnets.count < 2)
                }
                Picker("类型", selection: $filterRaw) {
                    ForEach(MagnetTypeFilter.allCases) { filter in
                        Text("\(filter.title) \(magnets.filter(filter.includes).count)")
                            .tag(filter.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("magnet-type-filter")
                // Build 381 (official 1.9.47): 提交磁鏈，審核通過後出現在
                // 本列表；進度在「我的-我的磁鏈提交」查看。
                Button {
                    GlassHaptic.tap()
                    showMagnetSubmit = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text("提交磁鏈")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
                    .liquidGlass(interactive: false)
                }
                .buttonStyle(.plain)
                .pressableGlass(scale: 0.94)
                .accessibilityIdentifier("magnet-submit-entry")
                .sheet(isPresented: $showMagnetSubmit) {
                    MagnetSubmitSheet(movie: movie)
                }
                if magnets.isEmpty && loadingMagnets {
                    ProgressView()
                } else if sortedMagnets.isEmpty {
                    Text("暂无\(typeFilter.title)链接")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(sortedMagnets, id: \.stableID) { magnet in
                        MagnetRow(magnet: magnet, movieID: movie.id, movieNumber: movie.displayNumber)
                    }
                }
                if let status = externalStatus {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }

        private var sortedMagnets: [Magnet] {
            let magnets = magnets.filter(typeFilter.includes)
            guard sortOrder != .default else { return magnets }
            // 带原始下标做稳定排序的 tiebreak；nil 键沉底。
            return magnets.enumerated().sorted { lhs, rhs in
                switch sortOrder {
                case .default:
                    return lhs.offset < rhs.offset
                case .dateDesc:
                    return Self.isBefore(
                        key: Self.dateKey(lhs.element), other: Self.dateKey(rhs.element),
                        offset: lhs.offset, otherOffset: rhs.offset, ascending: false)
                case .sizeDesc:
                    return Self.isBefore(
                        key: Self.normalizedBytes(lhs.element), other: Self.normalizedBytes(rhs.element),
                        offset: lhs.offset, otherOffset: rhs.offset, ascending: false)
                case .sizeAsc:
                    return Self.isBefore(
                        key: Self.normalizedBytes(lhs.element), other: Self.normalizedBytes(rhs.element),
                        offset: lhs.offset, otherOffset: rhs.offset, ascending: true)
                case .filesAsc:
                    return Self.isBefore(
                        key: lhs.element.filesCount.map(Double.init),
                        other: rhs.element.filesCount.map(Double.init),
                        offset: lhs.offset, otherOffset: rhs.offset, ascending: true)
                }
            }.map(\.element)
        }

        /// nil 沉底；键相等时保持原始顺序。
        private static func isBefore(
            key: Double?, other: Double?,
            offset: Int, otherOffset: Int, ascending: Bool
        ) -> Bool {
            switch (key, other) {
            case (nil, nil):
                return offset < otherOffset
            case (nil, _):
                return false
            case (_, nil):
                return true
            case let (a?, b?):
                if a == b { return offset < otherOffset }
                return ascending ? a < b : a > b
            }
        }

        /// size 单位不统一（见 Magnet.sizeText 注释：多为 MB、大值按字节），
        /// 与 sizeText 同一阈值归一为字节再排：<100_000 按 MB，其余按字节。
        private static func normalizedBytes(_ magnet: Magnet) -> Double? {
            guard let size = magnet.size, size > 0 else { return nil }
            return size < 100_000 ? Double(size) * 1_000_000 : Double(size)
        }

        /// createdAt 解析为时间戳；常见格式逐个试，解析不了返回 nil 沉底。
        private static func dateKey(_ magnet: Magnet) -> Double? {
            guard let raw = magnet.createdAt?.trimmingCharacters(in: .whitespaces),
                  !raw.isEmpty else { return nil }
            if let date = ISO8601DateFormatter().date(from: raw) {
                return date.timeIntervalSince1970
            }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
                formatter.dateFormat = format
                if let date = formatter.date(from: raw) {
                    return date.timeIntervalSince1970
                }
            }
            return nil
        }
    }

    private func reviewsSection(_ movie: Movie) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink {
                ReviewsListView(movieID: movie.id, total: vm.reviews.count)
            } label: {
                HStack {
                    Text("影评 (\(vm.reviews.count))")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("全部")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            if vm.reviews.isEmpty {
                Text("暂无影评")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(vm.reviews.prefix(3)) { review in
                    ReviewRow(review: review, movieID: movie.id,
                              shareMovie: movie,
                              shareCover: posterArtwork?.image ?? activeTPDBArtwork?.image)
                }
            }
        }
        .padding(.horizontal)
        .task { await vm.loadReviews() }
    }

    private func relatedSection(_ movies: [Movie]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "猜你喜欢", icon: "sparkles", trailingTitle: nil)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(movies) { movie in
                        NavigationLink {
                            MovieDetailView(movieID: movie.id)
                        } label: {
                            MovieCoverCard(movie: movie)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func actorMoviesSection(_ movies: [Movie]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "Ta 还出演过", icon: "person.crop.rectangle.stack", trailingTitle: nil)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(movies) { movie in
                        NavigationLink {
                            MovieDetailView(movieID: movie.id)
                        } label: {
                            MovieCoverCard(movie: movie)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var relatedListsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassSectionHeader(title: "相关片单", icon: "list.bullet.rectangle", trailingTitle: nil)
            if vm.relatedLists.isEmpty {
                if vm.loadingLists {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } else {
                ForEach(vm.relatedLists) { list in
                    NavigationLink {
                        ListDetailView(listID: list.id, title: list.displayName)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(list.displayName)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                HStack(spacing: 8) {
                                    if let n = list.movieCount { Text("\(n) 部") }
                                    if let c = list.collectionsCount { Text("\(c) 收藏") }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .glassSurface(
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous),
                            elevation: 0.35,
                            scrolling: true
                        )
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if list.id == vm.relatedLists.last?.id {
                            Task { await vm.loadMoreRelatedLists() }
                        }
                    }
                }
                if vm.loadingLists { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .padding(.horizontal)
        .task { await vm.loadRelatedLists() }
    }
}

@MainActor
final class MovieDetailViewModel: ObservableObject {
    let movieID: String
    @Published var movie: Movie?
    // Immutable native image identity for this visit; text enrichment cannot
    // restart the winner task, change geometry or publish a second winner.
    // Build 351: the one deliberate exception is the enrichment merge adding
    // an upscaled-cover candidate — that re-keys the poster task so the new
    // candidate can compete (it still ranks below any genuine HD source).
    @Published private(set) var posterMovie: Movie?
    private var loadGeneration = UUID()
    @Published var relatedMovies: [Movie] = []
    @Published var actorMovies: [Movie] = []
    @Published var magnets: [Magnet] = []
    @Published var externalStatus: String?
    private var nativeMagnets: [Magnet] = []
    private var loadedNativeMagnets = false
    @Published var reviews: [Review] = []
    @Published var relatedLists: [MovieList] = []
    @Published var reviewStatus: String?
    @Published private(set) var reviewPending = false
    @Published private(set) var reviewLoaded = false
    private var reviewRevision = 0
    private let updateReview: (String, String?) async throws -> String?
    @Published var isLoading = false
    @Published var loadingMagnets = false
    @Published var loadingLists = false
    @Published var errorMessage: String?
    @Published var isAuthError = false
    private var listsPage = 1
    private var listsHasMore = true

    private let sdk: JavDBSDK

    init(movieID: String? = nil,
         updateReview: ((String, String?) async throws -> String?)? = nil,
         sdk: JavDBSDK = .shared) {
        self.movieID = movieID ?? ""
        self.sdk = sdk
        self.updateReview = updateReview ?? { try await sdk.updateMovieReview($0, status: $1) }
        reviewLoaded = updateReview != nil
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") { reviewLoaded = true }
        #endif
    }

    func load() async {
        guard !movieID.isEmpty else { return }
        let generation = UUID()
        let revision = reviewRevision
        loadGeneration = generation
        let account = APIClient.shared.token
        isLoading = true
        errorMessage = nil
        isAuthError = false
        defer { if loadGeneration == generation { isLoading = false } }
        do {
            let full = try await sdk.movieDetailFull(movieID, onNative: { native in
                guard !Task.isCancelled, self.loadGeneration == generation,
                      APIClient.shared.token == account, native.movie?.id == self.movieID else { return }
                if self.posterMovie == nil { self.posterMovie = native.movie }
                self.movie = native.movie
            })
            guard !Task.isCancelled, loadGeneration == generation,
                  APIClient.shared.token == account, full.movie?.id == movieID else { return }
            movie = full.movie
            // Build 351: best-effort server enrichment (plot / director /
            // score / stills / trailer / upscaled cover from the feed).
            // A miss or a failed fetch leaves the native record untouched
            // and never enters the error path.
            if let base = full.movie,
               let enrichment = await EnrichmentFeedState.shared.movieEnrichment(javdbID: base.id) {
                guard !Task.isCancelled, loadGeneration == generation,
                      APIClient.shared.token == account else { return }
                let merged = base.mergingEnrichment(enrichment)
                movie = merged
                if posterMovie?.id == merged.id { posterMovie = merged }
            }
            relatedMovies = full.movie?.relativeMovies
                ?? full.relativeMovies
                ?? []
            actorMovies = full.movie?.actorMovies
                ?? full.actorMovies
                ?? []
            let authenticatedStatus = try await sdk.movieReview(movieID)?.status
            guard !Task.isCancelled, loadGeneration == generation, APIClient.shared.token == account,
                  reviewRevision == revision, !reviewPending else { return }
            reviewStatus = authenticatedStatus
            reviewLoaded = true
            // Build 335: 「猜你喜欢」 is fed by the may_also_like endpoint
            // (list-grade movies with HD covers), not only by the detail
            // payload's relatives, which often carry just a small thumb.
            // Payload relatives stay as fallback/extras; any failure keeps
            // the payload list untouched.
            if let liked = try? await sdk.mayAlsoLike(movieID), !liked.isEmpty {
                guard !Task.isCancelled, loadGeneration == generation,
                      APIClient.shared.token == account else { return }
                var seen = Set<String>()
                var merged: [Movie] = []
                for item in liked + relatedMovies where seen.insert(item.id).inserted {
                    merged.append(item)
                }
                relatedMovies = Array(merged.prefix(18))
            }
            // Build 335: 「Ta 还出演过」 upgrades to the actor endpoint the
            // official detail page uses (list-grade movies, HD covers);
            // payload entries remain as extras, the current movie is dropped.
            let payloadMovie = full.movie
            if let primary = payloadMovie?.actors?.first(where: { $0.gender == 0 })
                ?? payloadMovie?.actors?.first {
                let catalogType = payloadMovie?.type.flatMap { ["0", "1", "2", "3", "4"].contains($0) ? $0 : nil } ?? "0"
                if let list = try? await sdk.actorMovies(primary.id, page: 1, limit: 21, type: catalogType),
                   !list.isEmpty {
                    guard !Task.isCancelled, loadGeneration == generation,
                          APIClient.shared.token == account else { return }
                    var seen = Set<String>()
                    var merged: [Movie] = []
                    for item in list + actorMovies where item.id != movieID && seen.insert(item.id).inserted {
                        merged.append(item)
                    }
                    if !merged.isEmpty { actorMovies = Array(merged.prefix(18)) }
                }
            }
            // Build 335: both rails get catalogue enrichment so items whose
            // cards would otherwise sit on the small thumb (original-type
            // titles — VR / uncensored / unknown prefixes — and items with
            // no cover) gain the HD catalogue poster their cards upgrade
            // to. The rails already show the merged lists while this runs.
            relatedMovies = await enrichRailCovers(relatedMovies, generation: generation, account: account)
            actorMovies = await enrichRailCovers(actorMovies, generation: generation, account: account)
        } catch {
            guard !Task.isCancelled, loadGeneration == generation, APIClient.shared.token == account else { return }
            errorMessage = error.localizedDescription
            isAuthError = JavDBError.isAuthenticationFailure(error)
        }
    }

    // Build 351: on-device xAI translation of the plot and title. All
    // state is keyed to the exact source text, so a different movie (or a
    // reloaded record) never shows a stale translation.
    @Published private(set) var translatedPlot: String?
    @Published private(set) var translatedTitle: String?
    @Published private(set) var showingTranslation = false
    @Published private(set) var translationBusy = false
    @Published var translationError: String?
    private var translationSourcePlot: String?
    private var translationSourceTitle: String?

    /// The translate button exists only with a key configured and a
    /// Japanese plot on screen; no key → no button, no request, no error.
    var canTranslatePlot: Bool {
        guard XAISettings.shared.configured,
              let summary = movie?.summary, !summary.isEmpty else { return false }
        return XAITranslationService.needsTranslation(summary)
    }

    func toggleTranslation() async {
        if showingTranslation {
            showingTranslation = false
            return
        }
        guard let current = movie, let plot = current.summary, !plot.isEmpty else { return }
        if translatedPlot != nil, translationSourcePlot == plot {
            showingTranslation = true
            return
        }
        guard XAISettings.shared.configured else { return }
        translationBusy = true
        translationError = nil
        defer { translationBusy = false }
        do {
            let translated = try await XAITranslationService.translate(text: plot, field: "plot")
            guard !Task.isCancelled, movie?.id == current.id else { return }
            translatedPlot = translated
            translationSourcePlot = plot
            showingTranslation = true
            // The Chinese title rides along with the plot translation and
            // is shown as small text under the original title.
            let title = current.displayTitle
            if translatedTitle == nil || translationSourceTitle != title,
               XAITranslationService.needsTranslation(title),
               let translated = try? await XAITranslationService.translate(text: title, field: "title") {
                translatedTitle = translated
                translationSourceTitle = title
            }
        } catch {
            guard !Task.isCancelled else { return }
            translationError = (error as? LocalizedError)?.errorDescription ?? "翻译失败，请重试"
        }
    }

    /// Build 335: best-effort catalogue enrichment for rail items that have
    /// no HD-capable cover yet (original-type titles and cover-less items).
    /// Bounded to the first few items that need it; any failure or account
    /// change keeps the items already shown.
    private func enrichRailCovers(_ movies: [Movie], generation: UUID, account: String?) async -> [Movie] {
        var result = movies
        var enrichedCount = 0
        for index in result.indices where enrichedCount < 12 {
            let item = result[index]
            let original = FrontPosterPolicy.usesOriginal(type: item.type, number: item.number)
            let missingCover = item.coverURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
            guard original || missingCover else { continue }
            guard !Task.isCancelled, loadGeneration == generation,
                  APIClient.shared.token == account else { return result }
            enrichedCount += 1
            if let enriched = try? await sdk.catalogueEnriched(item) {
                result[index] = enriched
            }
        }
        return result
    }

    func loadMagnets() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") { return }
        #endif
        guard !movieID.isEmpty else { return }
        let settings = ExternalLibrarySettings.shared
        let generation = settings.revision
        magnets = nativeMagnets // Drop old source results before fetching under a new configuration.
        externalStatus = nil
        loadingMagnets = true
        defer { if generation == settings.revision { loadingMagnets = false } }
        if !loadedNativeMagnets, let m = try? await sdk.movieMagnets(movieID) {
            guard !Task.isCancelled, generation == settings.revision else { return }
            nativeMagnets = m
            magnets = m
            loadedNativeMagnets = true
        }
        guard !Task.isCancelled, generation == settings.revision else { return }
        guard settings.enabled else { externalStatus = "外部数据库已停用"; return }
        let number = movie?.displayNumber ?? movie?.number ?? ""
        do {
            guard let token = try settings.token(), !token.isEmpty else {
                externalStatus = "外部数据库未配置令牌，请前往「我的 → 外部数据库」保存。"
                return
            }
            let links = try await ExternalLibraryClient.shared.fetchLinks(for: number)
            guard !Task.isCancelled, generation == settings.revision else { return }
            var existing = Set(magnets.compactMap(\.magnetURL))
            let extra = links.compactMap { link -> Magnet? in
                guard existing.insert(link.downloadURL).inserted else { return nil }
                return Magnet(link: link)
            }
            magnets.append(contentsOf: extra)
            externalStatus = links.isEmpty ? "外部数据库查询成功，暂无资源" : "外部数据库已加载"
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == settings.revision else { return }
            externalStatus = error.localizedDescription
        }
    }

    func loadReviews() async {
        guard !movieID.isEmpty, reviews.isEmpty else { return }
        if let r = try? await sdk.movieReviews(movieID) {
            reviews = r
        }
    }

    func reloadReviewForAccount() async {
        reviewRevision += 1
        let revision = reviewRevision
        let account = APIClient.shared.token
        reviewStatus = nil; reviewLoaded = false; reviewPending = false
        guard account?.isEmpty == false else { return }
        do {
            let status = try await sdk.movieReview(movieID)?.status
            guard reviewRevision == revision, APIClient.shared.token == account else { return }
            reviewStatus = status; reviewLoaded = true
        } catch {
            guard reviewRevision == revision, APIClient.shared.token == account else { return }
            errorMessage = error.localizedDescription
        }
    }

    func setReviewStatus(_ status: String) async {
        guard !movieID.isEmpty, reviewLoaded, !reviewPending else { return }
        // Both controls share one pending lock because the server has ONE review status.
        let old = reviewStatus
        let desired: String? = old == status ? nil : status
        let account = APIClient.shared.token
        reviewRevision += 1
        let revision = reviewRevision
        reviewPending = true
        reviewStatus = desired
        defer { if reviewRevision == revision { reviewPending = false } }
        do {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") {
                try await Task.sleep(nanoseconds: 150_000_000)
                return
            }
            #endif
            let actual = try await updateReview(movieID, desired)
            guard reviewRevision == revision else { return }
            guard APIClient.shared.token == account else { reviewStatus = nil; reviewLoaded = false; return }
            guard actual == desired else {
                throw JavDBError.apiError(action: nil, message: "状态未确认，请重试")
            }
            reviewStatus = actual
        } catch {
            guard reviewRevision == revision else { return }
            guard APIClient.shared.token == account else { reviewStatus = nil; reviewLoaded = false; return }
            reviewStatus = old
            errorMessage = "操作未确认，已恢复原显示：\(error.localizedDescription)"
        }
    }

    func loadRelatedLists() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--detail-hero-fixture") { return }
        #endif
        guard !movieID.isEmpty, relatedLists.isEmpty else { return }
        listsPage = 1
        listsHasMore = true
        await fetchRelatedLists()
    }

    func loadMoreRelatedLists() async {
        guard listsHasMore, !loadingLists else { return }
        listsPage += 1
        await fetchRelatedLists()
    }

    private func fetchRelatedLists() async {
        loadingLists = true
        defer { loadingLists = false }
        let next = (try? await sdk.relatedLists(movieID, page: listsPage, limit: 24)) ?? []
        if next.isEmpty {
            listsHasMore = false
            return
        }
        if listsPage == 1 {
            relatedLists = next
        } else {
            let ids = Set(relatedLists.map(\.id))
            relatedLists.append(contentsOf: next.filter { !ids.contains($0.id) })
        }
    }
}

/// 磁力行：点击推送到 115 离线；长按菜单（推送115/复制磁链/使用PikPak打开）
struct MagnetRow: View {
    let magnet: Magnet
    var movieID: String = ""
    var movieNumber: String = ""
    @Environment(\.openURL) private var openURL
    @State private var pushing = false
    @State private var toast: String?

    private var magnetURL: String? { magnet.magnetURL }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(magnet.displayName)
                    .font(.caption)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if let size = magnet.sizeText {
                        Text(size).font(.caption2).foregroundColor(.secondary)
                    }
                    if magnet.isHd == true {
                        Text("HD").font(.caption2).foregroundColor(.blue)
                    }
                    if magnet.hasCnsub == true {
                        Text("中字").font(.caption2).foregroundColor(.green)
                    }
                    if let filesCount = magnet.filesCount, filesCount > 0 {
                        Text("\(filesCount) 个文件").font(.caption2).foregroundColor(.secondary)
                    }
                    if let createdAt = magnet.createdAt, !createdAt.isEmpty {
                        Text(String(createdAt.prefix(10))).font(.caption2).foregroundColor(.secondary)
                    }
                    if let toast {
                        Text(toast)
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                }
            }
            Spacer()
            Button {
                copyMagnet()
                toast = "已复制"
            } label: {
                Image(systemName: "doc.on.doc")
                    .foregroundColor(.orange)
            }
            .buttonStyle(.plain)

            Button {
                Task { await pushTo115() }
            } label: {
                if pushing {
                    ProgressView()
                } else {
                    Image(systemName: "icloud.and.arrow.up")
                        .foregroundColor(.blue)
                }
            }
            .buttonStyle(.plain)
            .disabled(pushing)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        .glassSurface(in: RoundedRectangle(cornerRadius: 12, style: .continuous), elevation: 0.45, scrolling: true)
        .glassPressFeedback()
        .onTapGesture {
            GlassHaptic.tap()
            Task { await pushTo115() }
        }
        // 长按菜单取代原长按复制：复制保留在菜单内，点按仍为推送115。
        .contextMenu {
            Button {
                Task { await pushTo115() }
            } label: {
                Label("推送115", systemImage: "icloud.and.arrow.up")
            }
            .disabled(pushing)
            Button {
                GlassHaptic.success()
                copyMagnet()
                toast = "已复制"
            } label: {
                Label("复制磁链", systemImage: "doc.on.doc")
            }
            Button {
                openPikPak()
            } label: {
                Label("使用PikPak打开", systemImage: "arrow.up.forward.app")
            }
        }
    }

    private func copyMagnet() {
        UIPasteboard.general.string = magnetURL
    }

    private func openPikPak() {
        // pikpak_url 为网页链接时直接打开；该字段有时装的是 magnet/ed2k 本体
        // （见 Magnet.magnetURL），那种情况走下面的 add= 兜底。
        if let raw = magnet.pikpakURL, !raw.isEmpty,
           let url = URL(string: raw),
           url.scheme == "http" || url.scheme == "https" {
            openURL(url)
            return
        }
        // ⚠️ 未实证：PikPak 网页版 add 参数格式未经登录/真机验证，装机验收。
        guard let link = magnetURL,
              let encoded = link.addingPercentEncoding(
                withAllowedCharacters: CharacterSet.alphanumerics
                    .union(CharacterSet(charactersIn: "-._~"))),
              let url = URL(string: "https://mypikpak.com/drive/all?add=\(encoded)")
        else {
            toast = "无磁力链接"
            return
        }
        openURL(url)
    }

    private func pushTo115() async {
        guard let url = magnetURL else {
            toast = "无磁力链接"
            return
        }
        guard DownloadLinkDetector.isOfflineResource(url) else {
            toast = "仅支持有效 magnet / ed2k 资源，网页或播放流不可推送"
            return
        }
        let settings = Pan115Settings.shared
        guard settings.isConfigured else {
            toast = settings.missingHint
            return
        }
        pushing = true
        defer { pushing = false }
        do {
            let result = try await Pan115Client.shared.addOfflineTask(
                url: url,
                cookie: settings.cookie,
                folderCID: settings.folderCID
            )
            if !movieID.isEmpty {
                Pan115PlaybackCache.save(movieID: movieID, magnet: url)
            }
            toast = result.message
        } catch {
            toast = error.localizedDescription
        }
    }
}

/// 影评行：正文可识别磁力/ed2k 链接（复制/推送115），番号可点击复制。
struct ReviewRow: View {
    let review: Review
    var movieID: String = ""
    /// 短评分享卡片的影片上下文（详情页传入当前影片+封面；列表场景可空，
    /// 卡片改用 review.movie 摘要）。
    var shareMovie: Movie? = nil
    var shareCover: UIImage? = nil

    @State private var linkStates: [String: LinkState] = [:]
    @State private var toast: String?
    // Build 381 (official 1.9.47): inline 番號 tap jumps to search;
    // inline magnet/ed2k tap opens the copy/open action menu.
    @State private var searchNumber: String?
    @State private var menuLink: DownloadLinkKind?

    enum LinkState {
        case idle
        case pushing
    }

    /// 从正文提取的下载链接（磁力/ed2k）
    private var links: [DownloadLinkKind] {
        DownloadLinkDetector.downloadLinks(in: review.content ?? "")
    }
    /// 从正文提取的番号
    private var numbers: [String] {
        DownloadLinkDetector.numbers(in: review.content ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 用户信息行
            HStack(spacing: 8) {
                Text((review.userName ?? "匿名").prefix(1))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.blue)
                    .frame(width: 32, height: 32)
                    .background {
                        Circle().fill(Color(.secondarySystemBackground))
                        Circle().fill(Color.blue.opacity(0.16))
                        Circle().fill(
                            LinearGradient(
                                colors: [.white.opacity(0.35), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1.5)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(review.userName ?? "匿名")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                    
                    if let date = review.createdAt {
                        Text(Self.shortDate(date))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                
                Spacer()
                
                if let score = review.score {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(score)")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .foregroundStyle(.orange.gradient)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassSurface(
                        in: Capsule(),
                        tint: .orange,
                        tintStrength: 0.16,
                        elevation: 0.3
                    )
                }

                // 短评分享卡片入口
                ReviewShareCardButton(review: review, movie: shareMovie, cover: shareCover)
            }

            // 评论内容（Build 381: 番號/磁鏈/ed2k 内联可点）
            if let content = review.content {
                Text(Self.attributedContent(content))
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .lineLimit(8)
                    .environment(\.openURL, OpenURLAction { url in
                        handleInlineURL(url)
                    })
            }

            // 识别到的下载链接
            if !links.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                        linkRow(link)
                    }
                }
                .padding(.top, 4)
            }

            // 识别到的番号（Build 381: 点击跳轉搜索，與官方一致）
            if !numbers.isEmpty {
                FlowTags(numbers: numbers) { number in
                    searchNumber = number
                }
                .padding(.top, 4)
            }

            if let toast {
                Text(toast)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.green.opacity(0.15), in: Capsule())
            }
        }
        .navigationDestination(isPresented: Binding(
            get: { searchNumber != nil },
            set: { if !$0 { searchNumber = nil } }
        )) {
            SearchView(initialKeyword: searchNumber ?? "")
        }
        .confirmationDialog(
            menuLink?.label ?? "連結",
            isPresented: Binding(
                get: { menuLink != nil },
                set: { if !$0 { menuLink = nil } }),
            titleVisibility: .visible
        ) {
            if let link = menuLink {
                Button("複製連結") { copyText(link.rawValue) }
                Button("打開連結") { openLink(link) }
                Button("推送到115") { Task { await push(to: link) } }
            }
            Button("取消", role: .cancel) { menuLink = nil }
        } message: {
            Text(menuLink?.rawValue ?? "")
        }
    }

    /// Build 381: review text with tappable 番號 (avdb-number://) and
    /// magnet/ed2k (avdb-link://, percent-encoded payload) spans.
    private static func attributedContent(_ content: String) -> AttributedString {
        let text = DownloadLinkDetector.cleanedText(content)
        var result = AttributedString()
        var cursor = text.startIndex
        for span in DownloadLinkDetector.spans(in: content) {
            if cursor < span.range.lowerBound {
                result += AttributedString(String(text[cursor..<span.range.lowerBound]))
            }
            var piece = AttributedString(String(text[span.range]))
            switch span.kind {
            case .number(let number):
                piece.link = URL(string: "avdb-number://open?q=\(number)")
                piece.foregroundColor = .blue
                piece.underlineStyle = .single
            case .magnet, .ed2k:
                let encoded = span.kind.rawValue.addingPercentEncoding(
                    withAllowedCharacters: .alphanumerics) ?? ""
                piece.link = URL(string: "avdb-link://open?q=\(encoded)")
                piece.foregroundColor = .green
                piece.underlineStyle = .single
            }
            result += piece
            cursor = span.range.upperBound
        }
        if cursor < text.endIndex {
            result += AttributedString(String(text[cursor...]))
        }
        return result
    }

    private func handleInlineURL(_ url: URL) -> OpenURLAction.Result {
        let payload = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "q" })?.value ?? ""
        switch url.scheme {
        case "avdb-number":
            guard !payload.isEmpty else { return .discarded }
            searchNumber = payload.uppercased()
            return .handled
        case "avdb-link":
            let decoded = payload
            guard !decoded.isEmpty else { return .discarded }
            menuLink = decoded.lowercased().hasPrefix("ed2k:")
                ? .ed2k(decoded) : .magnet(decoded)
            return .handled
        default:
            return .systemAction
        }
    }

    private func openLink(_ link: DownloadLinkKind) {
        guard let url = URL(string: link.rawValue) else {
            toast = "連結格式不正確"
            return
        }
        UIApplication.shared.open(url) { ok in
            if !ok { toast = "沒有可打開此連結的 App，已複製連結" }
        }
        UIPasteboard.general.string = link.rawValue
    }

    private func linkRow(_ link: DownloadLinkKind) -> some View {
        let key = link.rawValue
        let state = linkStates[key] ?? .idle
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: link.isDownloadLink ? "link.circle.fill" : "number.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(link.isDownloadLink ? Color.green : Color.blue)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    
                    Text(link.rawValue)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                
                Spacer()
            }

            HStack(spacing: 12) {
                Button {
                    copyText(link.rawValue)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12, weight: .semibold))
                        Text("复制")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)

                if link.isDownloadLink {
                    Button {
                        Task { await push(to: link) }
                    } label: {
                        HStack(spacing: 4) {
                            if case .pushing = state {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "icloud.and.arrow.up")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("推送到115")
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .foregroundStyle(.green)
                    }
                    .buttonStyle(.plain)
                    .disabled(linkStates[key] != nil)
                }
            }
        }
        .padding(10)
        .glassSurface(in: RoundedRectangle(cornerRadius: 12, style: .continuous), elevation: 0.5)
    }

    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        toast = "已复制"
    }

    private func push(to link: DownloadLinkKind) async {
        let key = link.rawValue
        let settings = Pan115Settings.shared
        guard settings.isConfigured else {
            toast = settings.missingHint
            return
        }
        linkStates[key] = .pushing
        defer { linkStates[key] = nil }
        do {
            let result = try await Pan115Client.shared.addOfflineTask(
                url: link.rawValue,
                cookie: settings.cookie,
                folderCID: settings.folderCID
            )
            if !movieID.isEmpty {
                Pan115PlaybackCache.save(movieID: movieID, magnet: link.rawValue)
            }
            toast = result.message
        } catch {
            toast = error.localizedDescription
        }
    }

    private static func shortDate(_ raw: String) -> String {
        if raw.count >= 10 { return String(raw.prefix(10)) }
        return raw
    }
}

/// 简单流式标签（自动换行）
struct FlowTags: View {
    let numbers: [String]
    let onTap: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(numbers, id: \.self) { number in
                Button {
                    onTap(number)
                } label: {
                    Text(number)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .glassSurface(in: Capsule(), elevation: 0.3)
                }
                .buttonStyle(.plain)
                .foregroundColor(.primary)
            }
        }
    }
}

/// 评论面板：把手拖动改高度，列表用系统 ScrollView，互不抢手势。
struct DraggableReviewsPanel: View {
    let movieID: String
    let total: Int
    @Binding var panelHeight: CGFloat
    @ObservedObject var vm: ReviewsListViewModel
    let availableHeight: CGFloat
    /// 短评分享卡片的影片上下文（详情页传入）。
    var shareMovie: Movie? = nil
    var shareCover: UIImage? = nil

    private let collapsedHeight: CGFloat = 76
    private var maximumHeight: CGFloat {
        let top = max(59, safeTop + 12)
        return max(300, availableHeight - top)
    }

    private var safeTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .safeAreaInsets.top ?? 59
    }
    private var mediumHeight: CGFloat { collapsedHeight + (maximumHeight - collapsedHeight) * 0.55 }

    @State private var panelState: PanelState = .collapsed
    @State private var dragStartHeight: CGFloat?

    enum PanelState {
        case collapsed, medium, expanded

        func height(collapsed: CGFloat, medium: CGFloat, max: CGFloat) -> CGFloat {
            switch self {
            case .collapsed: return collapsed
            case .medium: return medium
            case .expanded: return max
            }
        }
    }

    /// 展开中：高度略高于收起就显示列表，拖动过程内容跟着长高，避免「松手才蹦出来」
    private var isContentVisible: Bool {
        panelHeight > collapsedHeight + 6 || panelState != .collapsed
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .frame(height: collapsedHeight)
                .contentShape(Rectangle())
                .gesture(handleDrag, including: .all)
                .onTapGesture { toggleFromHeader() }

            if isContentVisible {
                sortSection
                reviewsList
            }
        }
        .frame(height: panelHeight, alignment: .top)
        .frame(maxWidth: .infinity)
        .background(Color(.systemBackground))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .contentShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.10), radius: 10, y: -2)
        .safeAreaPadding(.bottom)
        // Build 341: 面板展开时若首屏加载曾失败且列表仍空，自动补加载一次，
        // 不再逼用户靠切换排序触发唯一重试路径。加载成功过则不触发。
        // Build 342: 条件放宽到「还没成功加载过」——首屏 load 挂在 .task
        // 链路尾部（reloadDetail 之后才触发），面板先展开时 load 可能
        // 根本还没开始（loadFailed 仍为 false），341 的条件救不了未加载。
        .onChange(of: isContentVisible) { _, visible in
            if visible, vm.reviews.isEmpty, !vm.isLoading, (vm.loadFailed || !vm.hasLoadedOnce) {
                Task { await vm.load(movieID: movieID) }
            }
        }
    }

    private var handleDrag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                let dx = abs(value.translation.width)
                let dy = abs(value.translation.height)
                guard dy >= dx else { return }
                if dragStartHeight == nil { dragStartHeight = panelHeight }
                let next = (dragStartHeight ?? panelHeight) - value.translation.height
                // 拖动过程直接改高度，不套动画，保证跟手
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    panelHeight = min(maximumHeight, max(collapsedHeight, next))
                }
            }
            .onEnded { value in
                defer { dragStartHeight = nil }
                guard abs(value.translation.height) >= abs(value.translation.width) else { return }
                let start = dragStartHeight ?? panelHeight
                let predicted = start - value.predictedEndTranslation.height
                let velocityY = value.predictedEndTranslation.height - value.translation.height
                snap(to: predicted, velocityY: velocityY)
            }
    }

    private func toggleFromHeader() {
        let next: PanelState = panelState == .collapsed ? .medium : .collapsed
        withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.88)) {
            panelState = next
            panelHeight = next.height(collapsed: collapsedHeight, medium: mediumHeight, max: maximumHeight)
        }
    }

    private func snap(to predicted: CGFloat, velocityY: CGFloat) {
        let span = max(1, maximumHeight - collapsedHeight)
        let next: PanelState
        if velocityY < -900 {
            next = .expanded
        } else if velocityY > 900 {
            next = .collapsed
        } else if predicted < collapsedHeight + span * 0.28 {
            next = .collapsed
        } else if predicted < collapsedHeight + span * 0.72 {
            next = .medium
        } else {
            next = .expanded
        }
        withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.88)) {
            panelState = next
            panelHeight = next.height(collapsed: collapsedHeight, medium: mediumHeight, max: maximumHeight)
        }
    }

    private var headerSection: some View {
        VStack(spacing: 9) {
            Capsule()
                .fill(Color.secondary.opacity(0.4))
                .frame(width: 42, height: 5)
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.blue)
                    Text("评论")
                        .font(.system(size: 18, weight: .bold))
                }
                if total > 0 {
                    Text("\(total.formatted())")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(panelState == .collapsed ? 0 : 180))
            }
            .padding(.horizontal, 22)
        }
    }

    private var sortSection: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Text("排序方式")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Picker("排序方式", selection: $vm.sortBy) {
                    Text("最热").tag("hotly")
                    Text("最新").tag("recently")
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
                .onChange(of: vm.sortBy) { _, _ in
                    Task { await vm.load(movieID: movieID, force: true) }
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            Divider()
        }
    }

    // Build 342: 评论空态的三个互斥派生状态，列表为空时至多命中其一：
    // 失败且不在加载中 → 重试行；还没成功加载过 → 等待占位（未开始、
    // 首屏加载中、失败重试中都归这里）；成功加载过且确实为空 →
    // 「暂无评论」。成功加载过后刷新在途时三者都不命中，只剩列表
    // 底部的加载转圈（原有行为）。
    private var showReviewsRetry: Bool {
        vm.reviews.isEmpty && vm.loadFailed && !vm.isLoading
    }
    private var showReviewsPending: Bool {
        vm.reviews.isEmpty && !vm.hasLoadedOnce && !showReviewsRetry
    }
    private var showReviewsEmpty: Bool {
        vm.reviews.isEmpty && vm.hasLoadedOnce && !vm.loadFailed && !vm.isLoading
    }

    private var reviewsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if showReviewsRetry {
                    // Build 341: 加载失败不再伪装成「暂无评论」，给可点的重试。
                    Button {
                        Task { await vm.load(movieID: movieID, force: true) }
                    } label: {
                        VStack(spacing: 6) {
                            Text("评论加载失败")
                            Text("重试")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 50)
                    }
                    .buttonStyle(.plain)
                } else if showReviewsPending {
                    // Build 342: 首屏还没成功加载过（未开始或加载中），
                    // 显示等待占位，不抢先渲染「暂无评论」。
                    VStack(spacing: 6) {
                        ProgressView()
                        Text("加载中")
                    }
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 50)
                } else if showReviewsEmpty {
                    Text("暂无评论")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 50)
                }
                ForEach(vm.reviews, id: \.stableReviewID) { review in
                    ReviewRow(review: review, movieID: movieID,
                              shareMovie: shareMovie, shareCover: shareCover)
                        .padding(14)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .onAppear {
                            if review.stableReviewID == vm.reviews.last?.stableReviewID {
                                Task { await vm.loadMore(movieID: movieID) }
                            }
                        }
                }
                if vm.isLoading {
                    ProgressView().padding()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// 影评独立列表，可滚动翻页
struct ReviewsListView: View {
    let movieID: String
    var total: Int = 0
    @StateObject private var vm = ReviewsListViewModel()

    var body: some View {
        List {
            ForEach(vm.reviews, id: \.stableReviewID) { review in
                ReviewRow(review: review, movieID: movieID)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .onAppear {
                        if review.stableReviewID == vm.reviews.last?.stableReviewID {
                            Task { await vm.loadMore(movieID: movieID) }
                        }
                    }
            }
            if vm.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .listStyle(.plain)
        .navigationTitle("影评 (\(total > 0 ? "\(total)" : "\(vm.reviews.count)"))")
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.load(movieID: movieID) }
        .refreshable { await vm.load(movieID: movieID, force: true) }
    }
}

@MainActor
final class ReviewsListViewModel: ObservableObject {
    @Published var reviews: [Review] = []
    @Published var isLoading = false
    @Published var sortBy = "hotly"
    /// Build 341: 首屏（replace）加载失败标记。此前 fetch 把错误全吞掉，
    /// 失败与「真的没有评论」在 UI 上无从区分；置位后空态显示重试入口、
    /// 面板展开时自动补一次加载。成功（含成功空结果）清除。
    @Published private(set) var loadFailed = false
    /// Build 342: 是否已有过一次成功 fetch。341 只分得出「失败」，分不出
    /// 「还没开始加载」与「加载成功但确实没评论」：详情页 .task 要先等
    /// reloadDetail 等步骤走完才调 load，面板在此之前展开就会撞上假
    /// 空态。成功（含成功空结果）置位，失败不置位。
    @Published private(set) var hasLoadedOnce = false
    private var page = 1
    private var hasMore = true

    func load(movieID: String, force: Bool = false) async {
        if !force, isLoading { return }
        if !force, !reviews.isEmpty { return }
        page = 1
        hasMore = true
        await fetch(movieID: movieID, replace: true)
    }

    func loadMore(movieID: String) async {
        guard hasMore, !isLoading else { return }
        page += 1
        await fetch(movieID: movieID, replace: false)
    }

    private func fetch(movieID: String, replace: Bool) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let next = try await JavDBSDK.shared.movieReviews(
                movieID, page: page, sortBy: sortBy, limit: 24
            )
            loadFailed = false
            hasLoadedOnce = true
            if replace {
                reviews = next
            } else if !next.isEmpty {
                let ids = Set(reviews.map(\.stableReviewID))
                reviews.append(contentsOf: next.filter { !ids.contains($0.stableReviewID) })
            }
            hasMore = !next.isEmpty
        } catch {
            if replace {
                loadFailed = true
                page = 1
            } else {
                page = max(1, page - 1)
            }
        }
    }
}

/// 预告片播放器：系统 AVKit，m3u8 免费预览（sign 已含在 URL，无需登录）。
struct TrailerPlayerView: View {
    let url: URL
    var onClose: (() -> Void)? = nil
    @StateObject private var playback: TrailerPlayback

    init(url: URL, onClose: (() -> Void)? = nil) {
        self.url = url
        self.onClose = onClose
        _playback = StateObject(wrappedValue: TrailerPlayback(url: url))
    }

    var body: some View {
        AudioOwnedTrailerPlayer(playback: playback)
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                Button {
                    onClose?()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.white)
                        .padding()
                }
            }
            // Player/model destruction, not transient disappearance, stops and releases this preview.
    }
}

/// 滑到附近才创建重区块，避免打开详情时一次绘制全部玻璃和图片。
private struct DeferredDetailSection<Content: View>: View {
    let content: () -> Content
    @State private var isVisible = false

    var body: some View {
        Group {
            if isVisible {
                content()
            } else {
                Color.clear.frame(height: 180)
            }
        }
        .onAppear { isVisible = true }
    }
}

/// 固定详情页，避免整页被左右拖动。
private struct HorizontalScrollLock: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}

// Build226: pure policy shared verbatim with the macOS Swift regression.
struct DetailBackGesturePolicy {
    static let edge: CGFloat = 26
    static func starts(x: CGFloat, width: CGFloat, rtl: Bool) -> Bool {
        let leading = rtl ? width - x : x
        return width > 0 && leading >= 0 && leading <= edge
    }
    static func horizontal(x: CGFloat, y: CGFloat, rtl: Bool) -> Bool {
        let forward = rtl ? -x : x
        return forward > 0 && forward > abs(y) * 1.5
    }
    static func commits(x: CGFloat, y: CGFloat, velocity: CGFloat, width: CGFloat, rtl: Bool) -> Bool {
        let forward = rtl ? -x : x
        let speed = rtl ? -velocity : velocity
        guard horizontal(x: x, y: y, rtl: rtl), speed > -100 else { return false }
        return forward >= min(120, max(72, width * 0.22)) || (forward >= 36 && speed >= 650)
    }
}

/// A completion-only leading-edge pan. Never drives a percent transition or a
/// view transform; even the committed pop is unanimated to keep artwork fixed.
struct StationaryDetailBackGesture: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.install() }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) { controller.uninstall() }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        private weak var installedNavigation: UINavigationController?
        private weak var detailController: UIViewController?
        private var previousPopEnabled: Bool?
        private var pan: UIPanGestureRecognizer?
        private var committed = false
        private var rtl: Bool { installedNavigation?.view.effectiveUserInterfaceLayoutDirection == .rightToLeft }
        override func loadView() {
            view = UIView(); view.backgroundColor = .clear; view.isUserInteractionEnabled = false
        }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); install() }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); uninstall() }
        func install() {
            guard viewIfLoaded?.window != nil, pan == nil, let nav = navigationController,
                  let top = nav.topViewController else { return }
            var ancestor: UIViewController? = self
            while ancestor != nil && ancestor !== top { ancestor = ancestor?.parent }
            guard ancestor === top else { return }
            installedNavigation = nav; detailController = top; committed = false
            previousPopEnabled = nav.interactivePopGestureRecognizer?.isEnabled
            nav.interactivePopGestureRecognizer?.isEnabled = false
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.maximumNumberOfTouches = 1; recognizer.delegate = self
            recognizer.cancelsTouchesInView = true
            nav.view.addGestureRecognizer(recognizer); pan = recognizer
        }
        func uninstall() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            if let enabled = previousPopEnabled { installedNavigation?.interactivePopGestureRecognizer?.isEnabled = enabled }
            pan = nil; previousPopEnabled = nil; installedNavigation = nil; detailController = nil
        }
        private var canPop: Bool {
            guard let nav = installedNavigation, let detail = detailController else { return false }
            return !committed && nav.topViewController === detail && nav.viewControllers.count > 1
                && nav.presentedViewController == nil && detail.presentedViewController == nil
                && nav.transitionCoordinator == nil && detail.viewIfLoaded?.window != nil
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard canPop, let view = gestureRecognizer.view else { return false }
            return DetailBackGesturePolicy.starts(x: touch.location(in: view).x, width: view.bounds.width, rtl: rtl)
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard canPop, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            return DetailBackGesturePolicy.horizontal(x: velocity.x, y: velocity.y, rtl: rtl)
        }
        // Give only edge-origin, horizontal-intent back pans priority over a
        // scroll pan. Vertical intent fails shouldBegin, releasing the scroller;
        // no simultaneous scrolling may move artwork during an accepted pan.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard canPop, let scroll = other.view as? UIScrollView else { return false }
            return other === scroll.panGestureRecognizer
        }
        @objc private func handle(_ sender: UIPanGestureRecognizer) {
            #if DEBUG
            recordProbe(sender)
            #endif
            guard sender.state == .ended, canPop, let nav = installedNavigation else { return }
            let delta = sender.translation(in: nav.view), velocity = sender.velocity(in: nav.view)
            guard DetailBackGesturePolicy.commits(x: delta.x, y: delta.y, velocity: velocity.x, width: nav.view.bounds.width, rtl: rtl) else { return }
            committed = true
            nav.popViewController(animated: false)
        }
        #if DEBUG
        private var startFrames: [CGRect] = []
        private var startOffsets: [CGPoint] = []
        private var probeSamples = 0
        private var probeStable = true
        private var probeInteractive = false
        private func recordProbe(_ sender: UIPanGestureRecognizer) {
            guard ProcessInfo.processInfo.arguments.contains("--detail-back-probe"), let root = detailController?.view else { return }
            func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap { views($0) } }
            let all = views(root)
            let frames = all.map { $0.layer.presentation()?.frame ?? $0.layer.frame }
            let offsets = all.compactMap { ($0 as? UIScrollView)?.contentOffset }
            let interactive = installedNavigation?.interactivePopGestureRecognizer?.isEnabled == true
                || installedNavigation?.transitionCoordinator?.isInteractive == true
            if sender.state == .began {
                startFrames = frames; startOffsets = offsets; probeSamples = 0; probeStable = true
                probeInteractive = interactive
            } else if sender.state == .changed {
                probeSamples += 1
                probeInteractive = probeInteractive || interactive
                probeStable = probeStable && frames == startFrames && offsets == startOffsets
                if probeSamples == 1, let window = root.window {
                    // Native window render while touches are active, not a web
                    // recreation. Only enabled by the neutral fixture UI test.
                    let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                        window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
                    }
                    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    try? image.pngData()?.write(to: folder.appendingPathComponent("226-mid-pan-\(Int(window.bounds.width))x\(Int(window.bounds.height)).png"))
                }
            }
            if sender.state == .ended || sender.state == .cancelled {
                UserDefaults.standard.set("samples=\(probeSamples);stable=\(probeStable);interactive=\(probeInteractive)", forKey: "detail-back-probe")
                NotificationCenter.default.post(name: Notification.Name("detail-back-probe"), object: nil)
            }
        }
        #endif
    }
}

extension View {
    func stationaryDetailBackGesture() -> some View {
        background { StationaryDetailBackGesture().frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true) }
    }
}

#if DEBUG
/// Self-authored geometric artwork and fictional catalog metadata (CC0).
/// Uses MovieDetailView itself, not an HTML recreation or a screenshot mock.
struct DetailHeroFixtureGallery: View {
    var nested = false
    @State private var backProbe = ""

    private func movie(wide: Bool) -> Movie {
        let title = ProcessInfo.processInfo.arguments.contains("--long-detail-title")
            ? String(repeating: "静かな庭園と四季の光をめぐる幾何学の物語。中性排版测试，完整封面与可阅读的信息。", count: 8)
            : "静谧之光\\nNeutral Study"
        let json = """
        {"id":"neutral-\(wide ? "wide" : "portrait")","type":"0","number":"DEMO-123",
        "title":"\(title)","cover_url":"fixture://poster/\(wide ? "wrap" : "portrait")",
        "release_date":"2026-10-15","duration":134,"magnets_count":0,
        "summary":"自制几何图形用于验证海报详情层级与安全区域，不含真实影片或人物。",
        "tags":[{"id":"neutral-tag","name":"几何艺术"}]}
        """
        return try! JSONDecoder().decode(Movie.self, from: Data(json.utf8))
    }
    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("--detail-back-root") {
            MovieDetailView(fixture: movie(wide: false))
        } else {
            gallery
        }
    }
    private var gallery: some View {
        List {
            CoverTitleSettingsSection()
            NavigationLink("Portrait detail") { MovieDetailView(fixture: movie(wide: false)) }
                .accessibilityIdentifier("neutral-portrait-link")
            NavigationLink("Wide detail") { MovieDetailView(fixture: movie(wide: true)) }
                .accessibilityIdentifier("neutral-wide-link")
            if ProcessInfo.processInfo.arguments.contains("--detail-back-probe") {
                if nested {
                    Text("Existing intermediate level").accessibilityIdentifier("detail-back-intermediate")
                } else {
                    NavigationLink("Nested fixtures") { DetailHeroFixtureGallery(nested: true) }
                        .accessibilityIdentifier("detail-back-nested-link")
                }
                Text(backProbe).accessibilityIdentifier("detail-back-probe-result")
            }
        }.navigationTitle("Neutral Detail Fixtures")
        .onAppear { backProbe = UserDefaults.standard.string(forKey: "detail-back-probe") ?? "" }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("detail-back-probe"))) { _ in
            backProbe = UserDefaults.standard.string(forKey: "detail-back-probe") ?? ""
        }
    }
}
#endif

// MARK: - Portrait viewport policy (also exercised by the native regression)
struct DetailPortraitGeometry {
    let width: CGFloat
    let imageHeight: CGFloat
    let titleTop: CGFloat
    let controlsTop: CGFloat

    init(availableSize: CGSize, isPad: Bool) {
        width = max(1, min(availableSize.width, isPad ? 900 : 600))
        imageHeight = min(width * 1.58, max(600, availableSize.height * 0.8))
        // Scene geometry excludes safe-area bars. The width-based lower-hero
        // cap and 56% scene anchor keep the title near 50% of the full display.
        titleTop = min(width * 1.06, max(390, availableSize.height * 0.56))
        // Reserve a readable two-line title + metadata interval even when the
        // scene is shorter than the display. This puts the whole row near 64%
        // on tall phones instead of the previous ~51–59% placement.
        controlsTop = max(titleTop + 132, min(width * 1.42, availableSize.height * 0.64))
    }
}

// Two invisible measurements use the exact same SwiftUI font and wrapping width
// as the readable title, including Japanese and accessibility Dynamic Type.
private struct DetailTitleHeights: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// 标题翻译源（设置「我的」里选，详情页标题后 [翻译] 按源拼网页链接）。
/// 与 xAI 简介翻译互不影响：这个只开浏览器网页翻译。
enum TitleTranslator: String, CaseIterable, Identifiable {
    case google
    case bing
    case baidu

    static let storageKey = "avdb.titleTranslator"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: return "Google"
        case .bing: return "必应"
        case .baidu: return "百度"
        }
    }

    func url(for title: String) -> URL? {
        // 只放行 ASCII 非保留字符，标题里的 & = # / 空格等一律编码，
        // 否则会截断 text 参数或串进百度 hash 路由。
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let encoded = title.addingPercentEncoding(withAllowedCharacters: allowed) ?? title
        switch self {
        case .google:
            return URL(string: "https://translate.google.com/translate?sl=auto&tl=zh-CN&text=\(encoded)")
        case .bing:
            return URL(string: "https://www.bing.com/translator?from=auto&to=zh-Hans&text=\(encoded)")
        case .baidu:
            return URL(string: "https://fanyi.baidu.com/#auto/zh/\(encoded)")
        }
    }

    /// 无中文标题判定：title 与 origin_title 相同 = 未翻译的原题；
    /// 含假名 = 日文原题；无汉字但有字母 = 英文等外文题。
    /// 纯汉字（已译中文题）不显示 [翻译]。
    static func needsTranslation(title: String, originTitle: String?) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if let origin = originTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !origin.isEmpty, origin == trimmed {
            return true
        }
        var hasKana = false
        var hasHan = false
        var hasLetter = false
        for scalar in trimmed.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9D:
                hasKana = true
            case 0x3400...0x4DBF, 0x4E00...0x9FFF:
                hasHan = true
            default:
                if CharacterSet.letters.contains(scalar) { hasLetter = true }
            }
        }
        if hasKana { return true }
        return !hasHan && hasLetter
    }
}

private struct DetailReadableTitle: View {
    let title: String
    let identifier: String
    var font: Font = .title2.weight(.bold)
    var collapsedLines: Int = 3
    /// 无中文标题时为 true，标题后显示 [翻译]。
    var showTranslate = false
    @State private var expanded = false
    @State private var truncated = false
    @Environment(\.openURL) private var openURL
    @AppStorage(TitleTranslator.storageKey) private var translatorRaw = TitleTranslator.google.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 长按整段选字复制。展开/收起是标题下方独立按钮、无手势冲突，
            // 故直接 textSelection，不必退到 contextMenu 复制。
            titleText.lineLimit(expanded ? nil : collapsedLines)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .accessibilityIdentifier(identifier)
                .background(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        titleText.lineLimit(collapsedLines).fixedSize(horizontal: false, vertical: true)
                            .background { GeometryReader { proxy in
                                Color.clear.preference(key: DetailTitleHeights.self, value: ["collapsed": proxy.size.height])
                            } }
                        titleText.fixedSize(horizontal: false, vertical: true)
                            .background { GeometryReader { proxy in
                                Color.clear.preference(key: DetailTitleHeights.self, value: ["full": proxy.size.height])
                            } }
                    }.hidden().accessibilityHidden(true).allowsHitTesting(false)
                }
            if showTranslate || truncated {
                HStack(spacing: 20) {
                    if showTranslate {
                        Button {
                            let source = TitleTranslator(rawValue: translatorRaw) ?? .google
                            if let url = source.url(for: title) { openURL(url) }
                        } label: {
                            Text("[翻译]")
                                .font(.subheadline.weight(.semibold))
                                .underline()
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("detail-title-translate")
                    }
                    if truncated {
                        Button { expanded.toggle() } label: {
                            Text(expanded ? "收起标题" : "展开全文")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("detail-title-toggle")
                            .accessibilityValue(expanded ? "已展开" : "已收起")
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .onPreferenceChange(DetailTitleHeights.self) { heights in
            truncated = (heights["full"] ?? 0) > (heights["collapsed"] ?? 0) + 1
        }
    }
    private var titleText: some View {
        Text(title).font(font).lineSpacing(4).multilineTextAlignment(.leading)
    }
}
