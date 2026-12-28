//
//  LibraryFeaturesView.swift
//  AVDB
//
//  稍后再看、下载队列、新作提醒、抽签历史和三连挑战。
//

import SwiftUI

struct WatchLaterView: View {
    @ObservedObject private var store = WatchLaterStore.shared

    var body: some View {
        MoviePosterGrid(movies: store.items.map(\.movie))
            .navigationTitle("稍后再看")
            .overlay {
                if store.items.isEmpty {
                    ContentUnavailableView("还没有稍后再看", systemImage: "clock", description: Text("在详情页加入后会出现在这里"))
                }
            }
    }
}

struct UpdateNoticesView: View {
    @ObservedObject private var store = UpdateNoticeStore.shared

    var body: some View {
        List(store.notices) { notice in
            NavigationLink {
                MovieDetailView(movieID: notice.movieID)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(notice.tagName).font(.caption).foregroundStyle(.secondary)
                    Text(notice.number).font(.headline)
                    Text(notice.title).font(.caption).lineLimit(2)
                }
            }
            .swipeActions {
                Button("已读", role: .destructive) { store.dismiss(notice.id) }
            }
        }
        .navigationTitle("新作提醒")
        .overlay {
            if store.notices.isEmpty {
                ContentUnavailableView("暂无新作", systemImage: "bell", description: Text("关注演员、厂牌或系列后会在这里提示"))
            }
        }
        .task { await store.refresh() }
        .refreshable { await store.refresh() }
    }
}

// MARK: - 观看历史（Build 277）

/// Cover for one history entry: saved detail poster → HQ list pipeline (avbase/DMM/Amazon tip → JavDB);
/// Tangxin entries load their own poster through TangxinClient. Same 0.7 card aspect as MoviePosterCard.
struct PlaybackHistoryCover: View {
    let item: PlaybackHistoryItem
    var maxPixelSize: Int = 700
    @ObservedObject private var store = PlaybackHistoryStore.shared
    @AppStorage("tangxin.systemProxyCompatibility") private var tangxinCompatibility = false

    var body: some View {
        ClippedAspectFill(aspectRatio: 0.7, cornerRadius: 12) {
            artwork
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let source = item.source, !source.isEmpty {
                            GlassChip(text: source, tint: .black, font: .caption2.weight(.semibold),
                                      foreground: .white, compact: true, tintStrength: 0.35)
                        }
                        if let fraction = item.fraction {
                            PlaybackHistoryProgressBar(fraction: fraction)
                        }
                    }
                    .padding(6)
                    .allowsHitTesting(false)
                }
        }
        .compositingGroup()
        .accessibilityHidden(true)
    }

    @ViewBuilder private var artwork: some View {
        if item.isOne {
            OneImage(url: item.posterURL.flatMap { URL(string: $0) })
        } else if item.isTangxin {
            TangxinImage(url: item.posterURL.flatMap { URL(string: $0) },
                         client: TangxinClient().withDNSMode(tangxinCompatibility ? .systemProxy : .strict))
        } else if let image = store.artwork(for: item.movieID) {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
        } else {
            MoviePosterImage(movie: item.movie, maxPixelSize: maxPixelSize)
        }
    }
}

struct PlaybackHistoryProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.35))
                Capsule().fill(Color.accentColor)
                    .frame(width: max(3, geo.size.width * fraction))
            }
        }
        .frame(height: 3)
    }
}

/// Destination for one entry: catalog detail (resume via the detail's play buttons / saved progress),
/// or the Tangxin detail for 糖心 entries.
struct PlaybackHistoryDestination: View {
    let item: PlaybackHistoryItem
    /// Build 280: a plain tap resumes on the recorded source; the long-press menu picks 从头 / 详情.
    var launch: PlaybackHistoryLaunch = .resume
    @AppStorage("tangxin.systemProxyCompatibility") private var tangxinCompatibility = false
    private var autoLaunch: PlaybackAutoLaunch {
        PlaybackAutoLaunch(route: PlaybackHistoryRoute.route(source: item.source, isTangxin: item.isTangxin, isOne: item.isOne),
                           fromBeginning: launch == .fromStart, position: item.position, length: item.length)
    }
    var body: some View {
        if item.isOne {
            OneDetailView(seed: OneArticle.stub(id: Int(item.movieID.dropFirst(PlaybackHistoryList.onePrefix.count)) ?? 0,
                                                title: item.title,
                                                cover: item.posterURL.flatMap { URL(string: $0) }))
        } else if item.isTangxin, let page = item.pageURL.flatMap { URL(string: $0) } {
            TangxinDetailView(video: TangxinVideo(url: page, title: item.title,
                                                  poster: item.posterURL.flatMap { URL(string: $0) }, author: nil),
                              client: TangxinClient().withDNSMode(tangxinCompatibility ? .systemProxy : .strict))
        } else if launch == .details {
            MovieDetailView(movieID: item.movieID, seed: item.movie)
        } else {
            MovieDetailView(movieID: item.movieID, seed: item.movie, autoLaunch: autoLaunch)
        }
    }
}

/// One long-press choice from 观看历史 (navigated programmatically).
struct PlaybackHistoryMenuTarget: Hashable, Identifiable {
    let item: PlaybackHistoryItem
    let launch: PlaybackHistoryLaunch
    var id: String { item.id + "|" + launch.rawValue }
}

/// Build 280 long-press menu: 续播 / 从头播放 / 查看详情 / 删除.
struct PlaybackHistoryMenu: View {
    let item: PlaybackHistoryItem
    @Binding var target: PlaybackHistoryMenuTarget?
    var body: some View {
        let resume = PlaybackResumePolicy.startPosition(position: item.position, length: item.length, fromBeginning: false)
        Button { target = PlaybackHistoryMenuTarget(item: item, launch: .resume) } label: {
            Label(resume.map { "续播 " + PlaybackResumePolicy.clock($0) } ?? "续播", systemImage: "play.fill")
        }
        Button { target = PlaybackHistoryMenuTarget(item: item, launch: .fromStart) } label: {
            Label("从头播放", systemImage: "backward.end")
        }
        Button { target = PlaybackHistoryMenuTarget(item: item, launch: .details) } label: {
            Label("查看详情", systemImage: "info.circle")
        }
        Button(role: .destructive) { PlaybackHistoryActions.delete(item) } label: { Label("删除", systemImage: "trash") }
    }
}

@MainActor
final class PlaybackHistoryNavigator: ObservableObject {
    static let shared = PlaybackHistoryNavigator()
    @Published var target: PlaybackHistoryMenuTarget?
}

/// Attached to 我的's NavigationStack root, outside the List.
struct PlaybackHistoryMenuDestinations: ViewModifier {
    @ObservedObject private var navigator = PlaybackHistoryNavigator.shared
    func body(content: Content) -> some View {
        content.navigationDestination(item: $navigator.target) { PlaybackHistoryDestination(item: $0.item, launch: $0.launch) }
    }
}

@MainActor
enum PlaybackHistoryActions {
    static func delete(_ item: PlaybackHistoryItem) {
        let store = PlaybackHistoryStore.shared
        if !item.isTangxin && !item.isOne { PlaybackResumeStore.shared.clear(number: item.number, scope: store.scope) }
        store.remove(item.id)
    }
}

/// Tangxin detail pushes author / tag / video values; the 我的 stack must resolve them too.
struct TangxinHistoryDestinations: ViewModifier {
    @AppStorage("tangxin.systemProxyCompatibility") private var tangxinCompatibility = false
    func body(content: Content) -> some View {
        let client = TangxinClient().withDNSMode(tangxinCompatibility ? .systemProxy : .strict)
        content
            .navigationDestination(for: TangxinVideo.self) { TangxinDetailView(video: $0, client: client) }
            .navigationDestination(for: TangxinAuthor.self) { author in
                TangxinListView(root: author.url, title: author.name, client: client, isAuthor: true)
            }
            .navigationDestination(for: TangxinTag.self) { tag in
                TangxinListView(root: tag.url, title: tag.name, client: client)
            }
    }
}

/// Build 308: ONE detail pushes episode / keyword values; the 我的 stack must resolve them too.
struct OneHistoryDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: OneArticle.self) { OneDetailView(seed: $0) }
            .navigationDestination(for: OneKeyword.self) { keyword in
                OneListView(source: .keyword(keyword.keyword))
                    .navigationTitle(keyword.keyword)
                    .navigationBarTitleDisplayMode(.inline)
            }
    }
}

/// 「我的」页：最近观看横向封面条 + 全部入口。
struct PlaybackHistorySection: View {
    @ObservedObject private var store = PlaybackHistoryStore.shared
    @State private var pendingDelete: PlaybackHistoryItem?
    /// The section lives inside 我的's List (lazy) → the destination is attached outside it (UserView).
    @ObservedObject private var navigator = PlaybackHistoryNavigator.shared

    var body: some View {
        Section {
            NavigationLink { PlaybackHistoryView() } label: {
                HStack {
                    Label("观看历史", systemImage: "play.rectangle.on.rectangle")
                    Spacer()
                    Text(store.items.isEmpty ? "全部" : "全部 \(store.items.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("me.history.all")
            if store.items.isEmpty {
                Text("还没有观看记录，开始播放后会显示在这里")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("me.history.empty")
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(Array(store.items.prefix(20))) { item in
                            NavigationLink { PlaybackHistoryDestination(item: item, launch: .resume) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    PlaybackHistoryCover(item: item, maxPixelSize: 500)
                                        .frame(width: 96)
                                    Text(item.isTangxin ? item.title : item.number)
                                        .font(.caption.weight(.semibold)).foregroundStyle(.tint).lineLimit(1)
                                    Text(PlaybackHistoryFormat.relative(item.playedAt))
                                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 96, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("me.history.item.\(item.id)")
                            .contextMenu { PlaybackHistoryMenu(item: item, target: $navigator.target) }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
        }
    }
}

struct PlaybackHistoryView: View {
    @ObservedObject private var store = PlaybackHistoryStore.shared
    @State private var confirmClear = false
    @State private var menuTarget: PlaybackHistoryMenuTarget?
    @Environment(\.availableLayoutSize) private var layoutSize
    @State private var measuredWidth: CGFloat = 0

    private var columns: [GridItem] {
        let count = AdaptiveLayout.columnCount(width: measuredWidth > 0 ? measuredWidth : layoutSize.width,
                                               padding: AdaptiveLayout.gridPadding, spacing: 12)
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: count)
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(store.items) { item in
                    NavigationLink { PlaybackHistoryDestination(item: item, launch: .resume) } label: {
                        card(item)
                    }
                    .buttonStyle(.plain)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .clipped()
                    .accessibilityIdentifier("history.item.\(item.id)")
                    .contextMenu { PlaybackHistoryMenu(item: item, target: $menuTarget) }
                }
            }
            .padding(.horizontal, AdaptiveLayout.gridPadding)
            .padding(.vertical, 12)
            .background {
                GeometryReader { geo in
                    Color.clear.onAppear { measuredWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in measuredWidth = w }
                }
            }
            if !store.items.isEmpty {
                Text("点按续播 · 长按可从头播放 / 查看详情 / 删除 · 仅保存在本机，不含视频链接")
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.bottom, 16)
            }
        }
        .navigationTitle("观看历史")
        .navigationDestination(item: $menuTarget) { PlaybackHistoryDestination(item: $0.item, launch: $0.launch) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空", role: .destructive) { confirmClear = true }
                    .disabled(store.items.isEmpty)
                    .accessibilityIdentifier("history.clear")
            }
        }
        .confirmationDialog("清空本机的全部观看历史？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空观看历史", role: .destructive) { store.clear() }
            Button("取消", role: .cancel) {}
        }
        .overlay {
            if store.items.isEmpty {
                ContentUnavailableView("还没有观看历史", systemImage: "play.rectangle",
                                       description: Text("实际开始播放作品后记录，仅保存在本机，不含视频链接。"))
            }
        }
    }

    private func subtitle(_ item: PlaybackHistoryItem) -> String {
        let when = PlaybackHistoryFormat.relative(item.playedAt)
        guard let progress = PlaybackHistoryFormat.progressText(item) else { return when }
        return when + " · " + progress
    }

    private func card(_ item: PlaybackHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            PlaybackHistoryCover(item: item)
            if !item.isTangxin {
                Text(item.number)
                    .font(.caption.weight(.semibold)).foregroundStyle(.tint).lineLimit(1)
            }
            Text(item.title)
                .font(.subheadline).foregroundStyle(.primary).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 36, alignment: .top)
            Text(subtitle(item))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct DrawHistoryView: View {
    @ObservedObject private var store = DrawHistoryStore.shared

    var body: some View {
        List(store.records) { record in
            NavigationLink {
                MovieDetailView(movieID: record.movieID)
            } label: {
                HStack {
                    MoviePosterImage(movie: Movie(id: record.movieID, type: record.type, number: record.number,
                                                 thumbURL: record.thumbURL ?? record.coverURL, coverURL: record.coverURL), maxPixelSize: 480)
                        .frame(width: 48, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.number).font(.headline)
                        Text(record.day).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("抽签历史")
        .overlay {
            if store.records.isEmpty {
                ContentUnavailableView("还没有抽签记录", systemImage: "sparkles")
            }
        }
    }
}

struct DownloadQueueView: View {
    @StateObject private var queue = DownloadQueueStore()
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var showDeleteConfirm = false

    private var allIDs: [UUID] {
        (queue.pending + queue.finished + queue.failed).map(\.id)
    }

    var body: some View {
        List {
            if !queue.pending.isEmpty {
                Section("等待") {
                    ForEach(queue.pending) { item in
                        selectableQueueRow(item, "等待推送")
                    }
                }
            }
            if !queue.finished.isEmpty {
                Section("完成") {
                    ForEach(queue.finished) { item in
                        selectableQueueRow(item, "完成")
                    }
                }
            }
            if !queue.failed.isEmpty {
                Section("失败") {
                    ForEach(queue.failed) { item in
                        selectableQueueRow(item, "失败")
                    }
                }
            }
        }
        .navigationTitle(isSelecting ? "已选 \(selectedIDs.count) 项" : "下载队列")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isSelecting {
                    HStack(spacing: 16) {
                        Button(selectedIDs.count == allIDs.count && !allIDs.isEmpty ? "取消全选" : "全选") {
                            if selectedIDs.count == allIDs.count {
                                selectedIDs = []
                            } else {
                                selectedIDs = Set(allIDs)
                            }
                        }
                        .disabled(allIDs.isEmpty)
                        Button("取消") {
                            isSelecting = false
                            selectedIDs = []
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Text("删除(\(selectedIDs.count))")
                        }
                        .disabled(selectedIDs.isEmpty)
                    }
                } else {
                    Button("编辑") { isSelecting = true }
                        .disabled(allIDs.isEmpty)
                }
            }
        }
        .confirmationDialog(
            "删除已选的 \(selectedIDs.count) 条下载记录？（不影响已推送到 115 的离线任务）",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                queue.pending.removeAll { selectedIDs.contains($0.id) }
                queue.finished.removeAll { selectedIDs.contains($0.id) }
                queue.failed.removeAll { selectedIDs.contains($0.id) }
                selectedIDs = []
                isSelecting = false
            }
            Button("取消", role: .cancel) {}
        }
        .overlay {
            if queue.pending.isEmpty && queue.finished.isEmpty && queue.failed.isEmpty {
                ContentUnavailableView("队列是空的", systemImage: "arrow.down.circle", description: Text("详情页可批量推送磁力或 ed2k"))
            }
        }
    }

    @ViewBuilder
    private func selectableQueueRow(_ item: DownloadQueueStore.Item, _ state: String) -> some View {
        if isSelecting {
            Button {
                if selectedIDs.contains(item.id) {
                    selectedIDs.remove(item.id)
                } else {
                    selectedIDs.insert(item.id)
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: selectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selectedIDs.contains(item.id) ? .blue : .gray)
                    queueRow(item.number, state == "等待推送" ? item.title : item.message, state)
                    Spacer()
                }
            }
            .buttonStyle(.plain)
        } else {
            queueRow(item.number, state == "等待推送" ? item.title : item.message, state)
        }
    }

    private func queueRow(_ title: String, _ subtitle: String, _ state: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text(state).font(.caption2).foregroundStyle(.blue)
        }
    }
}

@MainActor
final class DownloadQueueStore: ObservableObject {
    struct Item: Identifiable {
        let id = UUID()
        let number: String
        let title: String
        var message: String
    }

    @Published var pending: [Item] = []
    @Published var finished: [Item] = []
    @Published var failed: [Item] = []
    static let shared = DownloadQueueStore()

    func enqueue(movie: Movie, links: [String]) {
        let settings = Pan115Settings.shared
        guard settings.isConfigured else {
            failed.insert(Item(number: movie.displayNumber, title: movie.displayTitle, message: settings.missingHint), at: 0)
            return
        }
        let items = links.map { Item(number: movie.displayNumber, title: $0, message: "等待推送") }
        pending.append(contentsOf: items)
        Task {
            for item in items {
                pending.removeAll { $0.id == item.id }
                do {
                    let result = try await Pan115Client.shared.addOfflineTask(
                        url: item.title,
                        cookie: settings.cookie,
                        folderCID: settings.folderCID
                    )
                    finished.insert(Item(number: item.number, title: item.title, message: result.message), at: 0)
                } catch {
                    failed.insert(Item(number: item.number, title: item.title, message: error.localizedDescription), at: 0)
                }
            }
        }
    }
}

struct TripleDrawView: View {
    @State private var picks: [Movie] = []
    @State private var savedID: String?

    var body: some View {
        VStack(spacing: 18) {
            if picks.isEmpty {
                ContentUnavailableView("准备三张卡牌", systemImage: "rectangle.stack")
            } else {
                HStack(spacing: 10) {
                    ForEach(picks) { movie in
                        Button {
                            WatchLaterStore.shared.toggle(movie)
                            savedID = movie.id
                            GlassHaptic.success()
                        } label: {
                            VStack(spacing: 6) {
                                MoviePosterImage(movie: movie, maxPixelSize: 900)
                                    .frame(width: 108, height: 152)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                Text(savedID == movie.id ? "已想看" : movie.displayNumber)
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button("再抽三张") { Task { await load() } }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .navigationTitle("随机挑战")
        .task { if picks.isEmpty { await load() } }
    }

    private func load() async {
        let page = Int.random(in: 1...8)
        let movies = (try? await JavDBSDK.shared.latestMovies(page: page, limit: 12, type: "all")) ?? []
        picks = Array(movies.shuffled().prefix(3))
        savedID = nil
    }
}

// MARK: - 站内通知（Build 356）

/// Build 356 (official 1.9.39): station notifications from
/// /api/v1/users/notifications. This is the server inbox — distinct
/// from UpdateNoticeStore's local new-release reminders. The endpoint
/// is live-verified to exist (login-gated); its payload shape is
/// verified on device, so load failures surface as an error row
/// instead of a fake empty inbox.
@MainActor
final class NotificationsStore: ObservableObject {
    static let shared = NotificationsStore()

    @Published var items: [UserNotification] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    var unreadCount: Int { items.filter { $0.isRead == false }.count }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await JavDBSDK.shared.notifications()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Build 381 (official 1.9.47): opening the inbox clears the red
    /// dot — including the LTX crack-request上线 notice — via
    /// POST /api/v2/users/read_notifications. Local state flips only
    /// after the server accepts; failure keeps the badge honest.
    func markAllRead() async {
        guard unreadCount > 0 else { return }
        guard (try? await JavDBSDK.shared.markNotificationsRead()) == true else { return }
        items = items.map {
            UserNotification(id: $0.id, title: $0.title, content: $0.content,
                             createdAt: $0.createdAt, isRead: true)
        }
    }
}

struct NotificationsView: View {
    @ObservedObject private var store = NotificationsStore.shared

    var body: some View {
        List {
            if let err = store.errorMessage, store.items.isEmpty {
                Text(err).font(.caption).foregroundColor(.red)
            }
            ForEach(store.items) { notice in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if notice.isRead == false {
                            Circle().fill(Color.red).frame(width: 8, height: 8)
                        }
                        Text(notice.title ?? "通知")
                            .font(.headline)
                            .lineLimit(1)
                    }
                    if let content = notice.content, !content.isEmpty {
                        Text(content)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    if let created = notice.createdAt, !created.isEmpty {
                        Text(created)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 3)
            }
            if store.isLoading { ProgressView() }
        }
        .navigationTitle("站內通知")
        .liquidGlassList()
        .overlay {
            if store.items.isEmpty && !store.isLoading && store.errorMessage == nil {
                ContentUnavailableView("暫無通知", systemImage: "bell.slash", description: Text("站內消息會出現在這裡"))
            }
        }
        .task {
            await store.refresh()
            await store.markAllRead()
        }
        .refreshable { await store.refresh() }
    }
}

// MARK: - 我的反馈（Build 356）

/// Build 356 (official 1.9.39): feedback home — submit through the
/// long-existing POST /api/v1/users/feedback (previously without any
/// UI), and browse the account's own feedback threads from
/// GET /api/v1/feedbacks (live-verified to exist, login-gated; payload
/// shape verified on device). Reply submission inside a thread follows
/// the inferred REST contract documented on JavDBSDK.replyFeedback.
struct FeedbackView: View {
    @State private var threads: [FeedbackThread] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var draft = ""
    @State private var isSending = false
    @State private var sendMessage: String?

    var body: some View {
        List {
            Section {
                TextEditor(text: $draft)
                    .frame(minHeight: 90)
                    .accessibilityIdentifier("feedback-draft")
                Button {
                    Task { await submit() }
                } label: {
                    HStack {
                        Text("提交反饋")
                        if isSending { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isSending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let sendMessage {
                    Text(sendMessage).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("提交反饋")
            } footer: {
                Text("反饋會送到 JavDB 客服；客服回覆後會出現在下方「我的反饋」裡。")
            }

            Section("我的反饋") {
                if isLoading && threads.isEmpty {
                    ProgressView()
                } else if let loadError, threads.isEmpty {
                    Text(loadError).font(.caption).foregroundColor(.red)
                } else if threads.isEmpty {
                    Text("暫無反饋記錄").foregroundStyle(.secondary)
                }
                ForEach(threads) { thread in
                    NavigationLink {
                        FeedbackDetailView(thread: thread)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(thread.content ?? "")
                                .font(.subheadline)
                                .lineLimit(2)
                            HStack(spacing: 8) {
                                if let created = thread.createdAt, !created.isEmpty {
                                    Text(created).font(.caption2).foregroundStyle(.tertiary)
                                }
                                if let status = thread.status, !status.isEmpty {
                                    Text(status).font(.caption2).foregroundStyle(.secondary)
                                }
                                if let count = thread.replies?.count, count > 0 {
                                    Text("\(count) 則往來").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("我的反饋")
        .liquidGlassList()
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            threads = try await JavDBSDK.shared.myFeedbacks()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func submit() async {
        let content = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            if try await JavDBSDK.shared.submitFeedback(content: content) {
                draft = ""
                sendMessage = "已提交，客服回覆會出現在下方列表。"
                await load()
            } else {
                sendMessage = "提交未成功，請稍後重試。"
            }
        } catch {
            sendMessage = error.localizedDescription
        }
    }
}

/// Build 356: one feedback thread — the original message, the
/// back-and-forth with support (image attachments render when the
/// payload carries them), and a reply box on the inferred contract.
struct FeedbackDetailView: View {
    let thread: FeedbackThread
    @State private var detail: FeedbackThread?
    @State private var replyDraft = ""
    @State private var isSending = false
    @State private var sendMessage: String?

    private var shown: FeedbackThread { detail ?? thread }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(thread.content ?? "")
                        .font(.body)
                    if let created = thread.createdAt, !created.isEmpty {
                        Text(created).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("我的反饋")
            }

            if let replies = shown.replies, !replies.isEmpty {
                Section("客服往來") {
                    ForEach(replies) { reply in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(reply.isStaff == true ? "客服" : "我")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(reply.isStaff == true ? Color.accentColor : .secondary)
                                if let created = reply.createdAt, !created.isEmpty {
                                    Text(created).font(.caption2).foregroundStyle(.tertiary)
                                }
                            }
                            if let content = reply.content, !content.isEmpty {
                                Text(content).font(.subheadline)
                            }
                            if let image = reply.imageURL, !image.isEmpty {
                                JavDBImage(url: image)
                                    .frame(maxWidth: 220, maxHeight: 220)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section {
                TextEditor(text: $replyDraft)
                    .frame(minHeight: 70)
                    .accessibilityIdentifier("feedback-reply-draft")
                Button {
                    Task { await sendReply() }
                } label: {
                    HStack {
                        Text("回覆")
                        if isSending { ProgressView().controlSize(.small) }
                    }
                }
                .disabled(isSending || replyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let sendMessage {
                    Text(sendMessage).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("繼續回覆")
            } footer: {
                Text("圖片附件的發送方式待接口確認後補上；已收到的附圖會直接顯示在往來記錄裡。")
            }
        }
        .navigationTitle("反饋詳情")
        .liquidGlassList()
        .task {
            detail = try? await JavDBSDK.shared.feedbackDetail(thread.id)
        }
    }

    private func sendReply() async {
        let content = replyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            if try await JavDBSDK.shared.replyFeedback(thread.id, content: content) {
                replyDraft = ""
                sendMessage = "已送出。"
                detail = try? await JavDBSDK.shared.feedbackDetail(thread.id)
            } else {
                sendMessage = "回覆未成功，請稍後重試。"
            }
        } catch {
            sendMessage = error.localizedDescription
        }
    }
}
