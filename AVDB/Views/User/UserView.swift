//
//  UserView.swift
//  AVDB
//
//  我的页：登录/用户信息/收藏/VIP 会员/钱包/关于。
//

import SwiftUI

struct UserView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var pan115 = Pan115Settings.shared
    @ObservedObject private var notifications = NotificationsStore.shared
    @State private var showLogin = false
    @AppStorage(TitleTranslator.storageKey) private var titleTranslator = TitleTranslator.google.rawValue

    var body: some View {
        NavigationStack {
            List {
                if let user = appState.currentUser {
                    // Native account navigation remains available with a cached profile.
                    if appState.sessionStatus == .cached {
                        Text("已恢复本机资料；网络异常不影响账户入口，连接恢复后自动同步")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section {
                        HStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 1)
                                    .frame(width: 76, height: 76)
                                JavDBImage(url: user.avatarURL)
                                    .frame(width: 64, height: 64)
                                    .clipShape(Circle())
                                    .overlay {
                                        Circle().strokeBorder(
                                            LinearGradient(
                                                colors: [.white.opacity(0.7), .white.opacity(0.15)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 1.5
                                        )
                                    }
                                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text(user.displayName)
                                    .font(.headline)
                                HStack(spacing: 8) {
                                    if user.isVip == true {
                                        GlassChip(
                                            text: "VIP 会员",
                                            tint: .orange,
                                            font: .caption.weight(.semibold),
                                            foreground: .white,
                                            compact: false,
                                            tintStrength: 0.68
                                        )
                                    }
                                    if let n = user.wantWatchCount {
                                        GlassChip(
                                            text: "想看 \(n)",
                                            tint: .blue,
                                            font: .caption2,
                                            foreground: .secondary,
                                            compact: true,
                                            tintStrength: 0.10
                                        )
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 8)
                    }

                    RecommendationSection()
                    PlaybackHistorySection()
                    FollowUpdatesSection()

                    Section("我的") {
                        NavigationLink {
                            ReviewMoviesView(title: "我想看", status: "want_watch")
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("我想看")
                                    if let n = user.wantWatchCount {
                                        Text("我想看 \(n) 部影片")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: "heart")
                            }
                        }
                        NavigationLink {
                            ReviewMoviesView(title: "我看過的", status: "watched")
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("我看過的")
                                    if let n = user.watchedCount {
                                        Text("我已看過 \(n) 部影片")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } icon: {
                                Image(systemName: "heart.fill")
                            }
                        }
                        NavigationLink { MyListsView() } label: {
                            Label("我的清單", systemImage: "bookmark.fill")
                        }
                    }

                    Section {
                        NavigationLink { WatchLaterView() } label: {
                            Label("稍后再看", systemImage: "clock")
                        }
                        NavigationLink { UpdateNoticesView() } label: {
                            Label("新作提醒", systemImage: "bell")
                        }
                        NavigationLink { NotificationsView() } label: {
                            HStack {
                                Label("站內通知", systemImage: "bell.badge")
                                Spacer()
                                if notifications.unreadCount > 0 {
                                    Text("\(notifications.unreadCount)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.red, in: Capsule())
                                        .accessibilityIdentifier("notifications-unread-badge")
                                }
                            }
                        }
                        NavigationLink { DownloadQueueView() } label: {
                            Label("下载队列", systemImage: "arrow.down.circle")
                        }
                        NavigationLink { DrawHistoryView() } label: {
                            Label("抽签历史", systemImage: "sparkles")
                        }
                        NavigationLink {
                            FollowingTagsView()
                        } label: {
                            Label("我的關注", systemImage: "eye")
                        }
                        NavigationLink {
                            FavoritesHubView()
                        } label: {
                            Label("我的收藏", systemImage: "plus.circle")
                        }
                        NavigationLink {
                            RecentViewedView()
                        } label: {
                            Label("近期瀏覽", systemImage: "clock")
                        }
                        NavigationLink {
                            FeedbackView()
                        } label: {
                            Label("我的反饋", systemImage: "text.bubble")
                        }
                    }

                    Section("会员") {
                        NavigationLink("开通/续费 VIP") {
                            PlansView()
                        }
                        NavigationLink("我的钱包") {
                            WalletView()
                        }
                    }

                    Section {
                        Button("退出登录", role: .destructive) {
                            appState.logout()
                        }
                    }

                } else if appState.isLoggedIn {
                    Section("正在恢复账户") {
                        Label(appState.sessionStatus == .unavailable ? "账户服务暂时不可用" : "正在自动加载个人资料", systemImage: "person.crop.circle")
                        Text("系统会自动重试；本轮重试结束后，将在回到前台或连接恢复时继续，无需手动加载。")
                            .font(.footnote).foregroundStyle(.secondary)

                    }

                    Section {
                        Button("退出登录", role: .destructive) {
                            appState.logout()
                        }
                    }
                } else {
                    // 未登录
                    if appState.sessionStatus == .needsReauth {
                        Text("服务器已拒绝登录凭证，请重新登录")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if appState.sessionStatus == .needsReauth {
                        Section {
                            Button("退出登录", role: .destructive) {
                                appState.logout()
                            }
                        }
                    }
                    Section {
                        Button {
                            GlassHaptic.tap()
                            showLogin = true
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 1)
                                        .frame(width: 56, height: 56)
                                    Image(systemName: "person.crop.circle.badge.plus")
                                        .font(.system(size: 28, weight: .light))
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 48, height: 48)
                                        .liquidGlassCircle(tint: Color.accentColor.opacity(0.2))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("登录 / 注册")
                                        .font(.headline)
                                    Text("同步关注、收藏与观看记录")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                        .pressableGlass(scale: 0.98)
                    }
                    // Logged-out playback lives in the device-only guest scope.
                    RecommendationSection()
                    PlaybackHistorySection()
                    FollowUpdatesSection()
                }

                CoverTitleSettingsSection()

                PlaybackDisplaySettingsSection()

                Section("下载") {
                    NavigationLink {
                        Pan115SettingsView()
                    } label: {
                        HStack {
                            Label("115 离线", systemImage: "icloud.and.arrow.down")
                            Spacer()
                            GlassChip(
                                text: pan115.isConfigured ? "已配置" : "未配置",
                                tint: pan115.isConfigured ? .green : .gray,
                                font: .caption2,
                                foreground: pan115.isConfigured ? .green : .secondary,
                                compact: true,
                                tintStrength: pan115.isConfigured ? 0.16 : 0.08
                            )
                        }
                    }
                }

                Section("来源") {
                    NavigationLink {
                        TPDBCoverSettingsView()
                    } label: {
                        Label("欧美封面 / ThePornDB", systemImage: "photo.on.rectangle")
                    }
                    .accessibilityIdentifier("tpdb-settings-entry")
                    NavigationLink {
                        TMDBAvatarSettingsView()
                    } label: {
                        HStack {
                            Label("TMDB 头像", systemImage: "person.crop.square")
                            Spacer()
                            Text(TMDBAvatarSettings.shared.configured ? "已设置" : "未设置")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("tmdb-avatar-settings-entry")
                    NavigationLink {
                        ExternalLibrarySettingsView()
                    } label: {
                        Label("外部数据库", systemImage: "externaldrive.badge.person.crop")
                    }
                    .accessibilityIdentifier("external-settings-entry")
                    NavigationLink {
                        JavRankingView()
                    } label: {
                        Label("JAV Ranking", systemImage: "list.number")
                    }
                }

                Section("AI 翻译") {
                    NavigationLink {
                        XAISettingsView()
                    } label: {
                        HStack {
                            Label("AI 翻译（xAI）", systemImage: "translate")
                            Spacer()
                            Text(XAISettings.shared.configured ? "已设置" : "未设置")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("xai-settings-entry")
                    Picker(selection: $titleTranslator) {
                        ForEach(TitleTranslator.allCases) { source in
                            Text(source.title).tag(source.rawValue)
                        }
                    } label: {
                        Label("标题翻译源", systemImage: "character.book.closed")
                    }
                    .accessibilityIdentifier("title-translator-setting")
                }

                Section("MCP") {
                    NavigationLink {
                        MCPSettingsView()
                    } label: {
                        HStack {
                            Label("MCP 服务器", systemImage: "server.rack")
                            Spacer()
                            Text(MCPSettings.isEnabled ? "已开启" : "已关闭")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("mcp-settings-entry")
                }

                Section("关于") {
                    NavigationLink("关于 AVDB") {
                        AboutView()
                    }
                }
            }
            .frame(maxWidth: AdaptiveLayout.isPad ? 760 : .infinity)
            .frame(maxWidth: .infinity)
            .navigationTitle("我的")
            .liquidGlassList()
            .task {
                // Build 356: keep the 站内通知 unread badge fresh on entry.
                if appState.isLoggedIn { await notifications.refresh() }
            }
            .modifier(TangxinHistoryDestinations())
            .modifier(OneHistoryDestinations())
            .modifier(PlaybackHistoryMenuDestinations())
            .sheet(isPresented: $showLogin) {
                LoginView()
            }
        }
    }
}

/// 收藏视图
struct FavoritesHubView: View {
    var body: some View {
        List {
            NavigationLink("收藏的演员") { CollectedView(kind: .actor) }
            NavigationLink("收藏的片商") { CollectedView(kind: .maker) }
            NavigationLink("收藏的系列") { CollectedView(kind: .series) }
            NavigationLink("收藏的导演") { CollectedView(kind: .director) }
            NavigationLink("收藏的番号") { CollectedView(kind: .code) }
            NavigationLink("收藏的清单") { CollectedListsView() }
        }
        .navigationTitle("我的收藏")
        .liquidGlassList()
    }
}

struct CollectedView: View {
    enum Kind: String {
        case actor = "演员"
        case maker = "片商"
        case series = "系列"
        case director = "导演"
        case code = "番号"
    }
    let kind: Kind
    @StateObject private var vm = CollectedViewModel()
    @State private var actorType: String = "all"
    @State private var isEditing = false
    @State private var selectedActors: Set<String> = []
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var resultMessage: String?

    /// IDs currently listed, per kind (Build 371 multi-select for every kind).
    private var listedIDs: [String] {
        switch kind {
        case .actor: return vm.actors.map(\.id)
        case .maker, .director: return vm.people.map(\.id)
        case .code: return vm.codes.compactMap(\.id)
        case .series: return vm.series.map(\.id)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if kind == .actor {
                actorTypeTab
            }
            content
        }
        .navigationTitle("收藏的\(kind.rawValue)")
        .liquidGlassPage()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isEditing {
                    HStack(spacing: 16) {
                        Button(selectedActors.count == listedIDs.count && !listedIDs.isEmpty ? "取消全选" : "全选") {
                            if selectedActors.count == listedIDs.count {
                                selectedActors.removeAll()
                            } else {
                                selectedActors = Set(listedIDs)
                            }
                        }
                        .disabled(listedIDs.isEmpty || isDeleting)
                        Button("取消") {
                            isEditing = false
                            selectedActors.removeAll()
                        }
                        .disabled(isDeleting)
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            if isDeleting { ProgressView() } else { Text("删除(\(selectedActors.count))") }
                        }
                        .disabled(selectedActors.isEmpty || isDeleting)
                    }
                } else {
                    Button("编辑") { isEditing = true }
                        .disabled(listedIDs.isEmpty)
                }
            }
        }
        .confirmationDialog(
            "取消收藏已选的 \(selectedActors.count) 项\(kind.rawValue)？",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) { Task { await deleteSelected() } }
            Button("取消", role: .cancel) {}
        }
        .alert("提示", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("確定", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
        .task { await vm.load(kind, type: actorType) }
        .onChange(of: actorType) { _, newValue in
            Task { await vm.load(kind, type: newValue) }
        }
    }

    private var actorTypeTab: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach([("all", "全部"), ("0", "有码"), ("1", "无码"), ("2", "欧美")], id: \.0) { type, title in
                    LiquidFilterChip(
                        title: title,
                        isSelected: actorType == type
                    ) {
                        actorType = type
                    }
                }
            }
            .padding(.horizontal)
        }
        .frame(height: 48)
    }

    @ViewBuilder
    private var content: some View {
        if kind == .actor {
            actorGrid
        } else {
            listView
        }
    }

    private var actorGrid: some View {
        ScrollView {
            CollectedActorGrid(vm: vm, isEditing: isEditing, selectedActors: $selectedActors)
            if vm.isLoading { ProgressView().padding() }
            if let err = vm.errorMessage {
                Text(err).foregroundColor(.red).padding()
            }
        }
    }

    private var listView: some View {
        List {
            switch kind {
            case .maker, .director:
                ForEach(vm.people) { person in
                    selectableRow(id: person.id, title: person.name ?? "") {
                        ActorDetailView(actorID: person.id)
                    }
                }
            case .code:
                ForEach(vm.codes) { code in
                    if let id = code.id {
                        selectableRow(id: id, title: code.number ?? code.title ?? "") {
                            MovieDetailView(movieID: id)
                        }
                    } else { Text(code.number ?? code.title ?? "") }
                }
            case .series:
                ForEach(vm.series) { movie in
                    selectableRow(id: movie.id, title: movie.displayNumber) {
                        MovieDetailView(movieID: movie.id)
                    }
                }
            case .actor:
                EmptyView()
            }
            if vm.isLoading { ProgressView() }
            if let err = vm.errorMessage {
                Text(err).foregroundColor(.red).padding()
            }
        }
    }

    @ViewBuilder
    private func selectableRow<Destination: View>(
        id: String, title: String, @ViewBuilder destination: () -> Destination
    ) -> some View {
        if isEditing {
            Button {
                if selectedActors.contains(id) {
                    selectedActors.remove(id)
                } else {
                    selectedActors.insert(id)
                }
            } label: {
                HStack {
                    Image(systemName: selectedActors.contains(id) ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selectedActors.contains(id) ? .blue : .gray)
                    Text(title).foregroundStyle(.primary)
                    Spacer()
                }
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink(title) { destination() }
        }
    }

    /// Build 371: official batch endpoints first, per-item fallback.
    private func deleteSelected() async {
        guard !isDeleting, !selectedActors.isEmpty else { return }
        isDeleting = true
        defer { isDeleting = false }
        let targets = listedIDs.filter { selectedActors.contains($0) }
        let sdk = JavDBSDK.shared
        do {
            switch kind {
            case .actor:
                do { _ = try await sdk.batchUncollectActors(ids: targets) }
                catch {
                    for id in targets { _ = try await sdk.collectActor(id, collect: false) }
                }
            case .maker, .director, .series, .code:
                let type: String
                let plural: String
                switch kind {
                case .maker: type = "maker"; plural = "makers"
                case .director: type = "director"; plural = "directors"
                case .series: type = "series"; plural = "series"
                default: type = "code"; plural = "codes"
                }
                do { _ = try await sdk.batchUncollect(type: type, ids: targets) }
                catch {
                    for id in targets { _ = try await sdk.uncollectNamed(type: plural, id: id) }
                }
            }
            resultMessage = "已删除 \(targets.count) 项"
            selectedActors.removeAll()
            isEditing = false
            await vm.load(kind, type: actorType)
        } catch {
            resultMessage = "删除失败：\(error.localizedDescription)"
        }
    }
}

/// 收藏演员网格（自适应列数）
private struct CollectedActorGrid: View {
    @ObservedObject var vm: CollectedViewModel
    var isEditing: Bool
    @Binding var selectedActors: Set<String>
    @Environment(\.availableLayoutSize) private var layoutSize

    private var columns: [GridItem] {
        let count = AdaptiveLayout.columnCount(width: layoutSize.width, padding: AdaptiveLayout.gridPadding, spacing: 14)
        return Array(repeating: GridItem(.flexible()), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(vm.actors) { actor in
                Button {
                    if isEditing {
                        if selectedActors.contains(actor.id) {
                            selectedActors.remove(actor.id)
                        } else {
                            selectedActors.insert(actor.id)
                        }
                    }
                } label: {
                    NavigationLink {
                        ActorDetailView(actorID: actor.id)
                    } label: {
                        VStack(spacing: 8) {
                            ZStack(alignment: .topTrailing) {
                                ActorAvatarArtwork(actor: actor, contentMode: .fill)
                                    .frame(width: 110, height: 110)
                                    .clipped()
                                    .liquidCover(cornerRadius: 12)
                                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                if isEditing {
                                    Image(systemName: selectedActors.contains(actor.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(selectedActors.contains(actor.id) ? .blue : .gray)
                                        .padding(6)
                                }
                            }
                            Text(actor.displayName)
                                .font(.caption)
                                .lineLimit(1)
                                .foregroundColor(.primary)
                        }
                        .frame(width: 110)
                    }
                    .disabled(isEditing)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
    }
}

@MainActor
final class CollectedViewModel: ObservableObject {
    @Published var actors: [Actor] = []
    @Published var people: [Actor] = []
    @Published var codes: [Code] = []
    @Published var series: [Movie] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    func load(_ kind: CollectedView.Kind, type: String = "all") async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let sdk = JavDBSDK.shared
        do {
            switch kind {
            case .actor:
                actors = try await sdk.collectedActors(page: 1, limit: 200, type: type)
            case .maker:
                people = try await sdk.collectedMakers(page: 1, limit: 24)
            case .director:
                people = try await sdk.collectedDirectors(page: 1, limit: 24)
            case .code:
                codes = try await sdk.collectedCodes(page: 1, limit: 24)
            case .series:
                series = try await sdk.collectedSeries(page: 1, limit: 24)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// 最近浏览（接口一次返回全部，page/limit 无效）
struct RecentViewedView: View {
    @StateObject private var vm: MovieListViewModel = MovieListViewModel { page in
        if page > 1 { return [] }
        return try await JavDBSDK.shared.recentViewed()
    }
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var showRemoveConfirm = false
    @State private var isRemoving = false
    @State private var resultMessage: String?

    var body: some View {
        Group {
            if isSelecting {
                ScrollView {
                    SelectableMovieGrid(
                        movies: vm.movies,
                        selectedIDs: selectedIDs,
                        onToggle: { movie in
                            if selectedIDs.contains(movie.id) {
                                selectedIDs.remove(movie.id)
                            } else {
                                selectedIDs.insert(movie.id)
                            }
                        }
                    )
                    if vm.isLoading { ProgressView().padding() }
                }
                .liquidGlassPage()
                .navigationTitle("已选 \(selectedIDs.count) 部")
                .navigationBarTitleDisplayMode(.inline)
            } else {
                MovieGridView(title: "近期瀏覽", viewModel: vm)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    HStack(spacing: 16) {
                        Button(selectedIDs.count == vm.movies.count && !vm.movies.isEmpty ? "取消全选" : "全选") {
                            if selectedIDs.count == vm.movies.count {
                                selectedIDs = []
                            } else {
                                selectedIDs = Set(vm.movies.map(\.id))
                            }
                        }
                        .disabled(vm.movies.isEmpty || isRemoving)
                        Button("取消") {
                            isSelecting = false
                            selectedIDs = []
                        }
                        .disabled(isRemoving)
                        Button(role: .destructive) {
                            showRemoveConfirm = true
                        } label: {
                            if isRemoving {
                                ProgressView()
                            } else {
                                Text("移除(\(selectedIDs.count))")
                            }
                        }
                        .disabled(selectedIDs.isEmpty || isRemoving)
                    }
                } else {
                    Button("编辑") {
                        GlassHaptic.tap()
                        isSelecting = true
                    }
                    .disabled(vm.movies.isEmpty)
                }
            }
        }
        .confirmationDialog(
            "从近期浏览中移除已选的 \(selectedIDs.count) 部影片？",
            isPresented: $showRemoveConfirm,
            titleVisibility: .visible
        ) {
            Button("移除", role: .destructive) {
                Task { await batchRemove() }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("提示", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("確定", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    /// 调批量移除接口（字段名未实证，见 JavDBSDK.batchRemoveRecentViewed 注释）；
    /// 成功后本地即时移除，失败保留勾选并提示。
    private func batchRemove() async {
        guard !isRemoving, !selectedIDs.isEmpty else { return }
        isRemoving = true
        defer { isRemoving = false }
        // 按当前列表顺序提交，避免 Set 迭代顺序不稳定。
        let targets = vm.movies.map(\.id).filter { selectedIDs.contains($0) }
        do {
            _ = try await JavDBSDK.shared.batchRemoveRecentViewed(ids: targets)
            vm.movies.removeAll { selectedIDs.contains($0.id) }
            isSelecting = false
            selectedIDs = []
            resultMessage = "已移除 \(targets.count) 部影片"
        } catch {
            resultMessage = "移除失败：\(error.localizedDescription)"
        }
    }
}

/// 会员计划
struct PlansView: View {
    @StateObject private var vm = PlansViewModel()
    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(vm.plans) { plan in
                    VStack(spacing: 8) {
                        Text(plan.name ?? plan.title ?? "VIP")
                            .font(.headline)
                        if let price = plan.price {
                            Text(String(format: "¥%.2f", price))
                                .font(.title2.bold())
                                .foregroundColor(.orange)
                        }
                        if let days = plan.days {
                            Text("\(days)天")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if let desc = plan.description {
                            Text(desc)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                        Button("购买") {
                            Task { await vm.purchase(plan) }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .padding()
        }
        .navigationTitle("VIP 会员")
        .liquidGlassList()
        .task { await vm.load() }
    }
}

@MainActor
final class PlansViewModel: ObservableObject {
    @Published var plans: [Plan] = []

    func load() async {
        if let p = try? await JavDBSDK.shared.plansV3() {
            if !p.isEmpty { plans = p; return }
        }
        plans = (try? await JavDBSDK.shared.plansV4()) ?? []
    }

    func purchase(_ plan: Plan) async {
        _ = try? await JavDBSDK.shared.paymentOrder(planID: plan.id ?? 0)
    }
}

/// 钱包
struct WalletView: View {
    @StateObject private var vm = WalletViewModel()

    var body: some View {
        List {
            Section("余额") {
                if let balance = vm.wallet.balance {
                    Text(String(format: "¥%.2f", balance))
                        .font(.title2.bold())
                }
                if let coin = vm.wallet.coin {
                    LabeledContent("金币", value: String(format: "%.2f", coin))
                }
            }
            if let total = vm.wallet.totalIncome {
                Section("累计收益") {
                    LabeledContent("总收入", value: String(format: "¥%.2f", total))
                }
            }
        }
        .navigationTitle("钱包")
        .liquidGlassList()
        .task { await vm.load() }
    }
}

@MainActor
final class WalletViewModel: ObservableObject {
    @Published var wallet = Wallet(balance: nil, coin: nil, totalIncome: nil, pendingIncome: nil)

    func load() async {
        wallet = (try? await JavDBSDK.shared.wallet()) ?? wallet
    }
}

/// 关于：/api/v1/about 分组网址列表（实测组0 官网/永久/App安装、
/// 组1 其他可用网址、组2 Telegram），点开浏览器；纯文本形态作兜底。
struct AboutView: View {
    @State private var content: AboutContent?
    @State private var loading = true
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AVDB")
                        .font(.largeTitle.bold())
                    Text("JAVDB 第三方客户端")
                        .foregroundColor(.secondary)
                }

                if loading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                } else if let content, !content.groups.isEmpty {
                    ForEach(Array(content.groups.enumerated()), id: \.offset) { index, group in
                        if !group.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(groupTitle(index))
                                    .font(.headline)
                                ForEach(group) { link in
                                    linkRow(link)
                                }
                            }
                        }
                    }
                } else if let plainText = content?.plainText, !plainText.isEmpty {
                    Text(plainText)
                        .font(.subheadline)
                        .textSelection(.enabled)
                } else {
                    Text("暂无可用网址，稍后再试。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("关于")
        .liquidGlassPage()
        .task {
            content = try? await JavDBSDK.shared.about()
            loading = false
        }
    }

    /// 接口不带组名，按实测顺序命名；多出的组给通用名。
    private func groupTitle(_ index: Int) -> String {
        switch index {
        case 0: return "官方网址"
        case 1: return "其他可用网址"
        case 2: return "Telegram"
        default: return "网址 \(index + 1)"
        }
    }

    private func linkRow(_ link: AboutLink) -> some View {
        Button {
            if let raw = link.url, let url = URL(string: raw) { openURL(url) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(link.name ?? link.url ?? "网址")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let meta = link.meta, !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    if let url = link.url, !url.isEmpty {
                        Text(url)
                            .font(.caption)
                            .foregroundStyle(.blue)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .disabled(link.url == nil)
    }
}

/// Token input is intentionally never populated from Keychain.
struct ExternalLibrarySettingsView: View {
    @ObservedObject private var settings = ExternalLibrarySettings.shared
    @State private var baseURL = ""
    @State private var enabled = false
    @State private var token = ""
    @State private var message: String?
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("外部数据库") {
                Toggle("启用外部数据库", isOn: $enabled)
                    .accessibilityIdentifier("external-enabled")
                TextField("服务器根地址", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .accessibilityIdentifier("external-base-url")
                SecureField("新令牌（留空保留已保存令牌）", text: $token)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()
                    .accessibilityIdentifier("external-token")
                Text(settings.hasToken ? "令牌已保存（不显示内容）" : "未配置令牌，不会发送请求")
                    .accessibilityIdentifier("external-token-status")
                if let error = settings.storageError {
                    Text(error).foregroundStyle(.red)
                }
            }
            Section {
                Button("保存设置") {
                    do {
                        try settings.save(baseURL: baseURL, enabled: enabled, replacementToken: token)
                        token = ""
                        baseURL = settings.baseURL
                        message = "设置已保存，后续查询立即使用新设置。"
                    } catch { message = error.localizedDescription }
                }
                .accessibilityIdentifier("external-save")
                Button("清除已保存令牌", role: .destructive) { confirmClear = true }
                    .accessibilityIdentifier("external-clear")
                if let message { Text(message).font(.footnote) }
            } footer: {
                Text("令牌仅存于本机钥匙串，不会显示或复制。留空保存不会清除令牌；返回将放弃未保存的编辑。更换服务器须重新填写令牌，或先清除旧令牌。停用后不查询。")
            }
            Section("传输风险") {
                Text("HTTP 未加密：令牌与查询内容可能被网络中间人读取或篡改。默认服务器使用 HTTP；请仅在知晓风险时启用，建议改用可信的 HTTPS 服务。钥匙串保护本机存储，不会让 HTTP 变安全。")
                    .foregroundStyle(.orange)
                Text("所有重定向均拒绝。请直接填写最终服务器根地址。未配置令牌时不请求；本页不会自动验证或发送账号数据。")
                    .font(.footnote)
            }
        }
        .navigationTitle("外部数据库")
        .onAppear {
            settings.refreshStatus()
            baseURL = settings.baseURL
            enabled = settings.enabled
        }
        .onDisappear { token = "" }
        .confirmationDialog("清除后外部数据库将停止查询，直到重新保存令牌。", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清除令牌", role: .destructive) {
                do {
                    try settings.clearToken()
                    token = ""
                    message = "已清除令牌，不再发送外部数据库请求。"
                } catch { message = error.localizedDescription }
            }
            Button("取消", role: .cancel) { }
        }
    }
}

/// Shared by the production settings page and neutral UI fixture.
struct CoverTitleSettingsSection: View {
    @AppStorage("detail.showCoverTitle") private var showCoverTitle = true
    @AppStorage("javdb.cover.enhance.enabled") private var coverEnhance = false
    @AppStorage(HQPosterDiskCache.limitKey) private var hqCacheLimitMB = HQPosterDiskCache.defaultLimitMB
    @AppStorage(ImageLine.storageKey) private var imageLineRaw = ImageLine.internationalCDN.rawValue
    @State private var hqCacheBytes = 0
    @State private var hqCacheFiles = 0

    private func refreshHQUsage() {
        let usage = HQPosterDiskCache.usage()
        hqCacheBytes = usage.bytes
        hqCacheFiles = usage.files
    }

    var body: some View {
        AICoverSettingsSection()
        Section {
            Toggle("显示封面标题", isOn: $showCoverTitle)
                .accessibilityIdentifier("detail-cover-title-setting")
            Toggle("JavDB 早期封面清晰化", isOn: $coverEnhance)
                .accessibilityIdentifier("javdb-cover-enhance-setting")
                .onChange(of: coverEnhance) { _, _ in
                    Task { await ImageLoader.shared.clearCache() }
                    DetailPosterResolver.invalidateCoverCaches()
                }
        } header: {
            Text("详情显示")
        } footer: {
            Text("封面标题仅控制 App 叠加文字。清晰化默认关闭，只对 JavDB 原生封面（tp.mllsh.com / tp.spfcas.com / c0.jdbstatic.com 的 covers）做系统 Core Image 轻度锐化并缓存；不处理 DMM / Amazon / JavBus / Tenhow / TPDB / 头像等其它来源。高分辨率封面会自动跳过。")
        }
        Section {
            Picker("图片线路", selection: $imageLineRaw) {
                ForEach(ImageLine.allCases) { line in
                    Text(line.title).tag(line.rawValue)
                }
            }
            .accessibilityIdentifier("image-line-setting")
            .onChange(of: imageLineRaw) { _, _ in
                Task { await ImageLoader.shared.clearCache() }
                DetailPosterResolver.invalidateCoverCaches()
            }
        } header: {
            Text("网络设置")
        } footer: {
            Text("默认先加载官方高清封面大图（DMM / MGS / DUGA / Tenhow / Amazon），加载不到自动切 JavDB 封面线路。国际 CDN：高清封面先经 VPS 缓存线路加载，失败自动回退直链；默认线路：先直连图片原站，失败自动切 VPS 缓存线路。切换后清图片缓存立即生效。两条线路都失败时占位图才显示失败提示，点按可重试。")
        }
        Section {
            Picker("缓存上限", selection: $hqCacheLimitMB) {
                ForEach(HQPosterDiskCache.limitChoicesMB, id: \.self) { Text("\($0) MB").tag($0) }
            }
            .accessibilityIdentifier("hq-poster-cache-cap")
            .onChange(of: hqCacheLimitMB) { _, _ in
                HQPosterDiskCache.trimNow()
                refreshHQUsage()
            }
            HStack {
                Text("已缓存")
                Spacer()
                Text(verbatim: "\(ByteCountFormatter.string(fromByteCount: Int64(hqCacheBytes), countStyle: .file)) / \(hqCacheLimitMB) MB · \(hqCacheFiles) 张")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityIdentifier("hq-poster-cache-usage")
            Button("清除高清封面缓存", role: .destructive) {
                HQPosterDiskCache.removeAll()
                refreshHQUsage()
            }
            .disabled(hqCacheBytes == 0)
            .accessibilityIdentifier("hq-poster-cache-clear")
        } header: {
            Text("高清封面缓存")
        } footer: {
            Text("只缓存已验证的高清封面图片（DMM / Amazon 等来源），普通封面不占这个空间。超出上限时自动清除最久未用的；改小上限会立即清理。")
        }
        .onAppear { refreshHQUsage() }
    }
}

/// Build 356 (official 1.9.39 parity): playback/display settings —
/// currently the 「螢幕常亮」 switch backed by ScreenAwakeSettings.
struct PlaybackDisplaySettingsSection: View {
    @ObservedObject private var screenAwake = ScreenAwakeSettings.shared

    var body: some View {
        Section {
            Toggle("螢幕常亮", isOn: $screenAwake.enabled)
                .accessibilityIdentifier("screen-awake-setting")
        } header: {
            Text("播放與顯示")
        } footer: {
            Text("開啟後 App 使用期間螢幕不自動熄滅；關閉後恢復系統自動鎖屏。")
        }
    }
}
