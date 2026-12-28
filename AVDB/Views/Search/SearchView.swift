//
//  SearchView.swift
//  AVDB
//
//  固定搜索栏 + 官方類型/篩選/排序（movie_type / movie_filter_by / movie_sort_by）。
//

import SwiftUI

/// 搜索分类（对应 /api/v2/search 的 type）
enum SearchCategory: String, CaseIterable, Identifiable {
    case movie
    case actor
    case series
    case maker
    case director
    case list
    case code

    var id: String { rawValue }

    var title: String {
        switch self {
        case .movie: return "影片"
        case .actor: return "演員"
        case .series: return "系列"
        case .maker: return "片商"
        case .director: return "導演"
        case .list: return "清單"
        case .code: return "番號"
        }
    }

    var typeValue: String { rawValue }

    var showsMovieFilters: Bool { self == .movie }
}

struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var keyword: String
    @State private var submitted: String

    /// Build 381 (official 1.9.47): tapping a 番號 inside a review jumps
    /// straight into search for that code.
    init(initialKeyword: String = "") {
        _keyword = State(initialValue: initialKeyword)
        _submitted = State(initialValue: initialKeyword)
    }
    @State private var category: SearchCategory = .movie
    @State private var movieType: SearchMovieType = .all
    @State private var filterBy: MovieFilterBy = .all
    @State private var sortBy: MovieSortBy = .relevance
    @StateObject private var suggest = SearchSuggestStore.shared
    @FocusState private var isSearchFocused: Bool
    /// Build 299: home→search push + keyboard + tag cloud used to hitch together.
    /// Hold tags/keyboard until the navigation transition finishes.
    @State private var openSettled = false

    var body: some View {
        VStack(spacing: 0) {
            pinnedSearchBar

            if !submitted.isEmpty {
                categoryPicker
                if category.showsMovieFilters {
                    officialMovieFilters
                }
            }

            Group {
                if submitted.isEmpty {
                    if openSettled {
                        VStack(spacing: 0) {
                            // Build 356 (official 1.9.39): advanced search entry.
                            NavigationLink {
                                AdvancedSearchView()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                    Text("高級搜索")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("類別 / 演員 / 片商 / 導演 / 系列 / 標籤")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("advanced-search-entry")
                            Divider()
                            SearchIdleView(
                                hotKeywords: suggest.hotKeywords,
                                history: suggest.history,
                                onPick: { pick($0) },
                                onClearHistory: { suggest.clearHistory() }
                            )
                        }
                    } else {
                        // Light placeholder while the push animates — no FlowLayout / glass chips.
                        Color.clear
                    }
                } else {
                    SearchResultView(
                        keyword: submitted,
                        category: category,
                        sortBy: sortBy,
                        filterBy: filterBy,
                        movieType: movieType
                    )
                    .id("\(submitted)_\(category.rawValue)_\(movieType.id)_\(filterBy.rawValue)_\(sortBy.rawValue)")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .liquidGlassPage()
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(AdaptiveLayout.isPad ? .visible : .automatic, for: .tabBar)
        .task {
            // Hot keywords are usually prefetched from Home; refresh in the background.
            async let hot: Void = suggest.loadHotKeywords()
            // ~one navigation push; then reveal chips and focus the field (keyboard).
            try? await Task.sleep(nanoseconds: 340_000_000)
            openSettled = true
            if submitted.isEmpty {
                isSearchFocused = true
            }
            await hot
        }
        .modifier(HidesFloatingTabBar())
    }

    /// 钉在顶部，不随列表滚动、不走系统 searchable。
    private var pinnedSearchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("搜索番號 / 關鍵詞", text: $keyword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isSearchFocused)
                    .onSubmit { submit() }
                if keyword.isEmpty {
                    // Build 325: the scan glyph moved here from the removed home search bar.
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.tint)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if !keyword.isEmpty {
                    Button {
                        keyword = ""
                        submitted = ""
                        isSearchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlassRect(cornerRadius: 22, interactive: false)

            Button("取消") {
                if submitted.isEmpty, keyword.isEmpty {
                    dismiss()
                } else {
                    keyword = ""
                    submitted = ""
                    isSearchFocused = true
                }
            }
            .font(.body)
            .foregroundStyle(.tint)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var categoryPicker: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(SearchCategory.allCases) { cat in
                        Button {
                            GlassHaptic.tap()
                            withAnimation(GlassMotion.select) {
                                category = cat
                            }
                        } label: {
                            VStack(spacing: 8) {
                                Text(cat.title)
                                    .font(.subheadline.weight(category == cat ? .semibold : .regular))
                                    .foregroundStyle(category == cat ? Color.accentColor : Color.primary)
                                Capsule(style: .continuous)
                                    .fill(
                                        category == cat
                                            ? AnyShapeStyle(
                                                LinearGradient(
                                                    colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
                                                    startPoint: .leading,
                                                    endPoint: .trailing
                                                )
                                            )
                                            : AnyShapeStyle(Color.clear)
                                    )
                                    .frame(height: 2)
                            }
                            .padding(.horizontal, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
            Divider()
        }
    }

    /// 官方搜索页：類型 / 篩選 / 排序 三行芯片。
    private var officialMovieFilters: some View {
        VStack(alignment: .leading, spacing: 10) {
            officialChipRow("類型", SearchMovieType.allCases, selection: $movieType) { $0.title }
            officialChipRow("篩選", MovieFilterBy.allCases, selection: $filterBy) { $0.title }
            officialChipRow("排序", MovieSortBy.allCases, selection: $sortBy) { $0.title }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func officialChipRow<T: Hashable & Identifiable>(
        _ label: String,
        _ items: [T],
        selection: Binding<T>,
        title: @escaping (T) -> String
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(width: 36, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        let selected = selection.wrappedValue == item
                        Button {
                            GlassHaptic.tap()
                            withAnimation(GlassMotion.select) {
                                selection.wrappedValue = item
                            }
                        } label: {
                            Text(title(item))
                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .shadow(color: selected ? .black.opacity(0.18) : .clear, radius: 1, y: 0.5)
                                .liquidGlass(tint: selected ? Color.accentColor.opacity(0.7) : nil, interactive: false)
                        }
                        .pressableGlass(scale: 0.94)
                    }
                }
            }
        }
    }

    private func submit() {
        pick(keyword)
    }

    private func pick(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        keyword = trimmed
        submitted = trimmed
        suggest.addHistory(trimmed)
        isSearchFocused = false
    }
}

/// 空搜索页：近期热搜（startup.recent_keywords）+ 本地历史。
private struct SearchIdleView: View {
    let hotKeywords: [String]
    let history: [String]
    let onPick: (String) -> Void
    let onClearHistory: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !hotKeywords.isEmpty {
                    keywordSection(title: "近期熱搜", words: hotKeywords)
                }
                if !history.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        keywordSection(title: "歷史搜索", words: history)
                        Button("清空", action: onClearHistory)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 4)
                    }
                }
                if hotKeywords.isEmpty && history.isEmpty {
                    ContentUnavailableView("搜索", systemImage: "magnifyingglass", description: Text("输入番号、演员名或关键词"))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private func keywordSection(title: String, words: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
            // Build 299: static fill chips (scrolling: true) — no material resample /
            // dual shadows / stagger animations on first paint of the tag cloud.
            FlowLayout(spacing: 8) {
                ForEach(Array(words.enumerated()), id: \.offset) { _, word in
                    Button {
                        GlassHaptic.tap()
                        onPick(word)
                    } label: {
                        Text(word)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .glassSurface(in: Capsule(), elevation: 0.2, scrolling: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

@MainActor
final class SearchSuggestStore: ObservableObject {
    static let shared = SearchSuggestStore()

    @Published private(set) var hotKeywords: [String] = []
    @Published private(set) var history: [String] = []

    private let historyKey = "avdb.search.history"
    private let historyLimit = 30
    private var hotLoadTask: Task<Void, Never>?

    private init() {
        history = UserDefaults.standard.stringArray(forKey: historyKey) ?? []
    }

    /// Kick the hot-keyword fetch before SearchView pushes. History is already warm.
    func prefetch() {
        guard hotLoadTask == nil, hotKeywords.isEmpty else { return }
        hotLoadTask = Task { await self.fetchHotKeywords() }
    }

    func loadHotKeywords() async {
        if let existing = hotLoadTask {
            await existing.value
            return
        }
        let task = Task { await self.fetchHotKeywords() }
        hotLoadTask = task
        await task.value
        if hotLoadTask == task { hotLoadTask = nil }
    }

    private func fetchHotKeywords() async {
        if let words = try? await JavDBSDK.shared.startup().recentKeywords, !words.isEmpty,
           hotKeywords != words {
            hotKeywords = words
        }
        hotLoadTask = nil
    }

    func addHistory(_ keyword: String) {
        var next = history.filter { $0.caseInsensitiveCompare(keyword) != .orderedSame }
        next.insert(keyword, at: 0)
        if next.count > historyLimit { next = Array(next.prefix(historyLimit)) }
        history = next
        UserDefaults.standard.set(next, forKey: historyKey)
    }

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: historyKey)
    }
}

struct SearchResultView: View {
    let keyword: String
    let category: SearchCategory
    var sortBy: MovieSortBy = .relevance
    var filterBy: MovieFilterBy = .all
    var movieType: SearchMovieType = .all

    var body: some View {
        switch category {
        case .movie:
            SearchMovieResultView(
                keyword: keyword,
                type: "movie",
                sortBy: sortBy,
                filterBy: filterBy,
                movieType: movieType
            )
        case .actor:
            SearchActorResultView(keyword: keyword)
        case .list:
            SearchListResultView(keyword: keyword)
        case .series, .maker, .director, .code:
            SearchNamedResultView(keyword: keyword, category: category)
        }
    }
}

/// Build 352: JavDB now requires login for search (verified live
/// 2026-11-21: anonymous /api/v2/search → JWTVerificationError). When a
/// search fails with an auth error, every result tab shows this prompt
/// with a login entry instead of a raw error string (movie tab) or a
/// silent empty page (actor/named/list tabs swallowed errors with try?).
/// Login posts .avdbCatalogAccountChanged, and the result views reload
/// on it, so a successful login continues the search automatically.
struct SearchLoginPrompt: View {
    @EnvironmentObject private var appState: AppState
    @State private var showLogin = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("搜索需要登录")
                .font(.headline)
            Text("JavDB 现在要求登录后才能搜索，登录成功后会自动重新加载。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("去登录") { showLogin = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("search-error-login")
        }
        .padding()
        .sheet(isPresented: $showLogin) {
            LoginView()
                .environmentObject(appState)
        }
    }
}

/// 影片结果
struct SearchMovieResultView: View {
    let keyword: String
    var type: String = "movie"
    var sortBy: MovieSortBy = .relevance
    var filterBy: MovieFilterBy = .all
    var movieType: SearchMovieType = .all
    @StateObject private var vm: MovieListViewModel

    init(
        keyword: String,
        type: String = "movie",
        sortBy: MovieSortBy = .relevance,
        filterBy: MovieFilterBy = .all,
        movieType: SearchMovieType = .all
    ) {
        self.keyword = keyword
        self.type = type
        self.sortBy = sortBy
        self.filterBy = filterBy
        self.movieType = movieType
        _vm = StateObject(wrappedValue: MovieListViewModel { page in
            try await JavDBSDK.shared.search(
                keyword: keyword,
                page: page,
                type: type,
                sortBy: sortBy,
                filterBy: filterBy,
                movieType: movieType
            )
        })
    }

    var body: some View {
        ScrollView {
            MoviePosterGrid(movies: vm.movies, onAppearLast: { movie in
                vm.loadMoreIfNeeded(current: movie)
            })
            if vm.movies.isEmpty, !vm.isLoading, let error = vm.errorMessage {
                // Build 335: a failed search (e.g. the API's new login gate)
                // must not render as a silent empty result page.
                // Build 352: an auth failure gets the login prompt, not the
                // server's raw「請登錄帳號」string.
                if JavDBError.isAuthenticationMessage(error) {
                    SearchLoginPrompt()
                } else {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            if vm.isLoading { ProgressView().padding() }
        }
        .task { if vm.movies.isEmpty { await vm.loadMore() } }
        .refreshable { await vm.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .avdbCatalogAccountChanged)) { _ in
            Task { await vm.refresh() }
        }
    }
}

/// Build 358: results for the advanced-search score path
/// (GET /api/v1/advanced_search). Same grid / login-prompt shell as
/// SearchMovieResultView, but the loader calls
/// JavDBSDK.advancedSearch — keyword + score range + paging only.
struct AdvancedSearchMovieResultView: View {
    let keyword: String
    var scoreMin: Double? = nil
    var scoreMax: Double? = nil
    @StateObject private var vm: MovieListViewModel

    init(
        keyword: String,
        scoreMin: Double? = nil,
        scoreMax: Double? = nil
    ) {
        self.keyword = keyword
        self.scoreMin = scoreMin
        self.scoreMax = scoreMax
        _vm = StateObject(wrappedValue: MovieListViewModel { page in
            try await JavDBSDK.shared.advancedSearch(
                keyword: keyword,
                page: page,
                scoreMin: scoreMin,
                scoreMax: scoreMax
            )
        })
    }

    var body: some View {
        ScrollView {
            MoviePosterGrid(movies: vm.movies, onAppearLast: { movie in
                vm.loadMoreIfNeeded(current: movie)
            })
            if vm.movies.isEmpty, !vm.isLoading, let error = vm.errorMessage {
                if JavDBError.isAuthenticationMessage(error) {
                    SearchLoginPrompt()
                } else {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            if vm.isLoading { ProgressView().padding() }
        }
        .task { if vm.movies.isEmpty { await vm.loadMore() } }
        .refreshable { await vm.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .avdbCatalogAccountChanged)) { _ in
            Task { await vm.refresh() }
        }
    }
}

/// 演员结果
struct SearchActorResultView: View {
    let keyword: String
    @State private var actors: [Actor] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var needsLogin = false

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(actors) { actor in
                    NavigationLink {
                        ActorDetailView(actorID: actor.id)
                    } label: {
                        VStack(spacing: 6) {
                            ActorAvatarArtwork(actor: actor)
                                .frame(width: 90, height: 90)
                                .clipped()
                                .clipShape(Circle())
                                .contentShape(Circle())
                            Text(actor.displayName)
                                .font(.caption)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            // Build 352: errors are no longer swallowed by try? — an auth
            // failure shows the login prompt, anything else its message.
            if actors.isEmpty, !loading {
                if needsLogin {
                    SearchLoginPrompt()
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            if loading { ProgressView().padding() }
        }
        .task { await load() }
        .refreshable { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: .avdbCatalogAccountChanged)) { _ in
            Task { await reload() }
        }
    }

    private func load() async {
        guard actors.isEmpty, !loading else { return }
        await reload()
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            actors = try await JavDBSDK.shared.searchActors(keyword: keyword)
            errorMessage = nil
            needsLogin = false
        } catch {
            needsLogin = JavDBError.isAuthenticationFailure(error)
            errorMessage = error.localizedDescription
        }
    }
}

/// 系列 / 片商 / 导演 / 番号前缀
struct SearchNamedResultView: View {
    let keyword: String
    let category: SearchCategory
    @State private var items: [NamedResult] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var needsLogin = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(items) { item in
                    NavigationLink {
                        namedDestination(item)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name ?? item.id)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                if let c = item.videosCount {
                                    Text("\(c) 部")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .padding(.horizontal, 16)
            // Build 352: same error surfacing as the actor tab.
            if items.isEmpty, !loading {
                if needsLogin {
                    SearchLoginPrompt()
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            if loading { ProgressView().padding() }
        }
        .task { await load() }
        .refreshable { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: .avdbCatalogAccountChanged)) { _ in
            Task { await reload() }
        }
    }

    @ViewBuilder
    private func namedDestination(_ item: NamedResult) -> some View {
        switch category {
        case .series:
            SeriesMoviesView(seriesID: item.id, title: item.name ?? item.id)
        case .maker:
            MakerMoviesView(makerID: item.id, title: item.name ?? item.id)
        case .director:
            DirectorMoviesView(directorID: item.id, title: item.name ?? item.id)
        case .code:
            SeriesNumberMoviesView(number: item.id, title: item.name ?? item.id)
        default:
            Text(item.name ?? item.id)
        }
    }

    private func load() async {
        guard items.isEmpty, !loading else { return }
        await reload()
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            items = try await JavDBSDK.shared.searchNamed(keyword: keyword, type: category.typeValue)
            errorMessage = nil
            needsLogin = false
        } catch {
            needsLogin = JavDBError.isAuthenticationFailure(error)
            errorMessage = error.localizedDescription
        }
    }
}

/// 清单结果
struct SearchListResultView: View {
    let keyword: String
    @State private var lists: [MovieList] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var needsLogin = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(lists) { list in
                    NavigationLink {
                        ListDetailView(listID: list.id, title: list.displayName)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(list.displayName)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                if let n = list.movieCount {
                                    Text("\(n) 部")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .padding(.horizontal, 16)
            // Build 352: same error surfacing as the actor tab.
            if lists.isEmpty, !loading {
                if needsLogin {
                    SearchLoginPrompt()
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            if loading { ProgressView().padding() }
        }
        .task { await load() }
        .refreshable { await reload() }
        .onReceive(NotificationCenter.default.publisher(for: .avdbCatalogAccountChanged)) { _ in
            Task { await reload() }
        }
    }

    private func load() async {
        guard lists.isEmpty, !loading else { return }
        await reload()
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            lists = try await JavDBSDK.shared.searchLists(keyword: keyword)
            errorMessage = nil
            needsLogin = false
        } catch {
            needsLogin = JavDBError.isAuthenticationFailure(error)
            errorMessage = error.localizedDescription
        }
    }
}

/// Build 356 (official 1.9.39): advanced search — one form combining
/// the proven search parameters (keyword + movie_type + movie_filter_by
/// + movie_sort_by) with entity pickers for actor / maker / director /
/// series / tag that resolve names through the existing search and tag
/// endpoints and land on the existing per-entity movie lists.
/// Build 358: the score-range section below is wired to
/// /api/v1/advanced_search — score_min / score_max were proven live
/// with an account token on 2026-12-05 (they are silently ignored on
/// /api/v2/search). The score path deliberately carries ONLY keyword +
/// score range + paging: composing it with the type/filter/sort
/// pickers above or the entity sections below is unverified, so those
/// keep their existing paths. Date-range controls are still NOT
/// included: an exhaustive live probe (a dozen formats × a dozen
/// candidate names across both endpoints) found no release-date
/// parameter the server honours.
struct AdvancedSearchView: View {
    @StateObject private var vm = AdvancedSearchViewModel()
    @State private var keyword = ""
    @State private var movieType: SearchMovieType = .all
    @State private var filterBy: MovieFilterBy = .all
    @State private var sortBy: MovieSortBy = .relevance
    @State private var useScoreMin = false
    @State private var scoreMin = 4.0
    @State private var useScoreMax = false
    @State private var scoreMax = 5.0

    var body: some View {
        Form {
            Section {
                TextField("番號 / 關鍵詞（可空）", text: $keyword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("advanced-search-keyword")
                Picker("類別", selection: $movieType) {
                    ForEach(SearchMovieType.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                Picker("篩選", selection: $filterBy) {
                    ForEach(MovieFilterBy.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                Picker("排序", selection: $sortBy) {
                    ForEach(MovieSortBy.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                NavigationLink {
                    SearchMovieResultView(
                        keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines),
                        sortBy: sortBy,
                        filterBy: filterBy,
                        movieType: movieType
                    )
                } label: {
                    Label("按以上條件搜尋影片", systemImage: "magnifyingglass")
                }
                .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("影片條件")
            } footer: {
                Text("日期區間的服務端參數經實測仍未找到可用格式，本版未提供日期控件；評分區間已實測可用，見下方「評分區間」。")
            }

            // Build 358: score range, proven on /api/v1/advanced_search
            // (see the view's doc comment). This path carries keyword +
            // score range only — the pickers above and the entity
            // sections below are NOT combined with it.
            Section {
                Toggle("最低分", isOn: $useScoreMin)
                    .accessibilityIdentifier("advanced-search-score-min-toggle")
                if useScoreMin {
                    Stepper(value: $scoreMin, in: 0.0...5.0, step: 0.1) {
                        Text("最低分 \(scoreMin, specifier: "%.1f")")
                    }
                    .accessibilityIdentifier("advanced-search-score-min")
                }
                Toggle("最高分", isOn: $useScoreMax)
                    .accessibilityIdentifier("advanced-search-score-max-toggle")
                if useScoreMax {
                    Stepper(value: $scoreMax, in: 0.0...5.0, step: 0.1) {
                        Text("最高分 \(scoreMax, specifier: "%.1f")")
                    }
                    .accessibilityIdentifier("advanced-search-score-max")
                }
                NavigationLink {
                    AdvancedSearchMovieResultView(
                        keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines),
                        scoreMin: useScoreMin ? scoreMin : nil,
                        scoreMax: useScoreMax ? scoreMax : nil
                    )
                } label: {
                    Label("按評分搜尋影片", systemImage: "star.leadinghalf.filled")
                }
                .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (!useScoreMin && !useScoreMax))
            } header: {
                Text("評分區間")
            } footer: {
                Text("評分搜尋走進階搜索接口，只按關鍵詞＋評分查找，不與上方類別／篩選／排序及下方各選擇器組合。評分 0 分代表未評分影片，設定最低分會把未評分影片一併篩掉。")
            }

            entitySection(
                title: "演員",
                placeholder: "輸入演員名查找",
                query: $vm.actorQuery,
                isLoading: vm.actorLoading,
                onSearch: { Task { await vm.searchActors() } }
            ) {
                ForEach(vm.actorResults) { actor in
                    NavigationLink {
                        ActorDetailView(actorID: actor.id)
                    } label: {
                        HStack {
                            Text(actor.displayName)
                            Spacer()
                            if let count = actor.videosCount {
                                Text("\(count) 部").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            entitySection(
                title: "片商",
                placeholder: "輸入片商名查找",
                query: $vm.makerQuery,
                isLoading: vm.makerLoading,
                onSearch: { Task { await vm.searchNamed(kind: .maker) } }
            ) {
                ForEach(vm.makerResults) { item in
                    NavigationLink {
                        MakerMoviesView(makerID: item.id, title: item.name ?? item.id, type: tagCatalogType)
                    } label: {
                        namedRow(item)
                    }
                }
            }

            entitySection(
                title: "導演",
                placeholder: "輸入導演名查找",
                query: $vm.directorQuery,
                isLoading: vm.directorLoading,
                onSearch: { Task { await vm.searchNamed(kind: .director) } }
            ) {
                ForEach(vm.directorResults) { item in
                    NavigationLink {
                        DirectorMoviesView(directorID: item.id, title: item.name ?? item.id, type: tagCatalogType)
                    } label: {
                        namedRow(item)
                    }
                }
            }

            entitySection(
                title: "系列",
                placeholder: "輸入系列名查找",
                query: $vm.seriesQuery,
                isLoading: vm.seriesLoading,
                onSearch: { Task { await vm.searchNamed(kind: .series) } }
            ) {
                ForEach(vm.seriesResults) { item in
                    NavigationLink {
                        SeriesMoviesView(seriesID: item.id, title: item.name ?? item.id, type: tagCatalogType)
                    } label: {
                        namedRow(item)
                    }
                }
            }

            entitySection(
                title: "標籤",
                placeholder: "輸入標籤名查找",
                query: $vm.tagQuery,
                isLoading: vm.tagLoading,
                onSearch: { Task { await vm.searchTags(catalogType: tagCatalogType) } }
            ) {
                ForEach(vm.tagResults) { tag in
                    NavigationLink {
                        TagMoviesView(tag: tag, catalogType: tagCatalogType)
                    } label: {
                        HStack {
                            Text(tag.name ?? tag.id)
                            Spacer()
                            if let count = tag.count {
                                Text("\(count) 部").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if let error = vm.errorMessage {
                Section {
                    Text(error).font(.caption).foregroundColor(.red)
                }
            }
        }
        .navigationTitle("高級搜索")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Tag/maker/series/director lists are per-catalog; follow the
    /// form's 类别 pick (FC2/anime fall back to the censored catalog,
    /// matching the endpoints' 0–3 type range).
    private var tagCatalogType: String {
        switch movieType {
        case .censored, .uncensored, .western, .fc2: return movieType.rawValue
        default: return "0"
        }
    }

    private func namedRow(_ item: NamedResult) -> some View {
        HStack {
            Text(item.name ?? item.id)
            Spacer()
            if let count = item.videosCount {
                Text("\(count) 部").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func entitySection<Content: View>(
        title: String,
        placeholder: String,
        query: Binding<String>,
        isLoading: Bool,
        onSearch: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Section(title) {
            HStack {
                TextField(placeholder, text: query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(onSearch)
                Button("查找") { onSearch() }
                    .disabled(isLoading || query.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if isLoading { ProgressView().controlSize(.small) }
            }
            content()
        }
    }
}

@MainActor
final class AdvancedSearchViewModel: ObservableObject {
    enum NamedKind { case maker, director, series }

    @Published var actorQuery = ""
    @Published var makerQuery = ""
    @Published var directorQuery = ""
    @Published var seriesQuery = ""
    @Published var tagQuery = ""

    @Published private(set) var actorResults: [Actor] = []
    @Published private(set) var makerResults: [NamedResult] = []
    @Published private(set) var directorResults: [NamedResult] = []
    @Published private(set) var seriesResults: [NamedResult] = []
    @Published private(set) var tagResults: [Tag] = []

    @Published private(set) var actorLoading = false
    @Published private(set) var makerLoading = false
    @Published private(set) var directorLoading = false
    @Published private(set) var seriesLoading = false
    @Published private(set) var tagLoading = false

    @Published var errorMessage: String?

    func searchActors() async {
        let q = actorQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !actorLoading else { return }
        actorLoading = true
        defer { actorLoading = false }
        do {
            actorResults = try await JavDBSDK.shared.searchActors(keyword: q)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func searchNamed(kind: NamedKind) async {
        let query: String
        let type: String
        switch kind {
        case .maker: query = makerQuery; type = "maker"
        case .director: query = directorQuery; type = "director"
        case .series: query = seriesQuery; type = "series"
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        switch kind {
        case .maker: makerLoading = true
        case .director: directorLoading = true
        case .series: seriesLoading = true
        }
        defer {
            switch kind {
            case .maker: makerLoading = false
            case .director: directorLoading = false
            case .series: seriesLoading = false
            }
        }
        do {
            let items = try await JavDBSDK.shared.searchNamed(keyword: q, type: type)
            switch kind {
            case .maker: makerResults = items
            case .director: directorResults = items
            case .series: seriesResults = items
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Tags have no search endpoint; resolve by loading the catalog's
    /// tag groups once and matching names locally.
    func searchTags(catalogType: String) async {
        let q = tagQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !tagLoading else { return }
        tagLoading = true
        defer { tagLoading = false }
        do {
            let groups = try await JavDBSDK.shared.tagGroups(type: catalogType)
            let all = groups.flatMap { $0.tags ?? [] }
            tagResults = Array(all.filter {
                ($0.name ?? "").localizedCaseInsensitiveContains(q)
            }.prefix(30))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
