//
//  JAVDBUI.swift
//  AVDB
//
//  共用 UI：分段选择器、海报卡、网格、区块标题。
//  原则：内容（海报、文字）用正常底；悬浮控件（Tab、芯片）用玻璃。
//

import SwiftUI

// MARK: - iPad / 自适应布局

/// 根据设备提供自适应布局参数。
enum AdaptiveLayout {
    static func columnCount(width: CGFloat, padding: CGFloat, spacing: CGFloat = 12) -> Int {
        let usable = max(0, min(width, contentMaxWidth) - padding * 2)
        // Keep the familiar phone three-column layout, but never crush split-window cards.
        let minimum: CGFloat = width < 600 ? 100 : 150
        return min(6, max(1, Int((usable + spacing) / (minimum + spacing))))
    }

    /// 是否 iPad（或 Mac Catalyst 等大屏）
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    /// 内容区最大宽度（iPad 居中限制，避免无限拉伸）
    static var contentMaxWidth: CGFloat { 1100 }

    /// 水平内边距
    static var horizontalPadding: CGFloat { isPad ? 24 : 16 }

    /// 网格水平内边距
    static var gridPadding: CGFloat { isPad ? 20 : 12 }
}

// Scene-local geometry: never infer split-window dimensions from UIScreen.
private struct AvailableLayoutSizeKey: EnvironmentKey {
    static let defaultValue = CGSize(width: 375, height: 667)
}
extension EnvironmentValues {
    var availableLayoutSize: CGSize {
        get { self[AvailableLayoutSizeKey.self] }
        set { self[AvailableLayoutSizeKey.self] = newValue }
    }
}
struct SceneLayoutReader: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content
                .environment(\.availableLayoutSize, geometry.size)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

enum JAVDBPalette {
    static let accent = Color.accentColor
    static let magnetGreen = Color(red: 0.20, green: 0.62, blue: 0.38)
    static let cnsubOrange = Color(red: 0.90, green: 0.55, blue: 0.12)
    static let playRed = Color(red: 0.78, green: 0.22, blue: 0.28)
    static let ltxGold = Color(red: 0.96, green: 0.78, blue: 0.24)
    static let chipGray = Color(.systemGray6)
    static let chipSelected = Color.accentColor
}

enum MovieCatalogType: String, CaseIterable, Identifiable {
    case all = "all"
    case censored = "0"
    case uncensored = "1"
    case western = "2"
    case fc2 = "3"
    case anime = "4"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .censored: return "有碼"
        case .uncensored: return "無碼"
        case .western: return "歐美"
        case .fc2: return "FC2"
        case .anime: return "動漫"
        }
    }

    /// 類別頁不展示「全部」，只保留有碼/無碼/歐美/FC2/動漫。
    static var categoryTabs: [MovieCatalogType] {
        [.censored, .uncensored, .western, .fc2, .anime]
    }
}

enum RankPeriod: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    var id: String { rawValue }
    var title: String {
        switch self {
        case .daily: return "日榜"
        case .weekly: return "周榜"
        case .monthly: return "月榜"
        }
    }
}

/// 官方下划线 Tab（全部 / 有碼 / 無碼 …）——滑动指示条带弹簧过渡
struct UnderlineTabBar<Tab: Hashable>: View {
    let tabs: [(Tab, String)]
    @Binding var selection: Tab
    /// 排行等少量标签应铺满且不可拖；类别/演员字母多时才横向滚动。
    var scrolls: Bool = true
    @Namespace private var underlineNS

    var body: some View {
        VStack(spacing: 0) {
            if scrolls {
                ScrollView(.horizontal, showsIndicators: false) {
                    tabRow(flexible: false)
                        .padding(.horizontal, 8)
                }
            } else {
                tabRow(flexible: true)
                    .padding(.horizontal, 4)
                    .tabSwipe(tabs: tabs.map(\.0), selection: $selection)
            }
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
        }
    }

    private func tabRow(flexible: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.0) { tab, title in
                Button {
                    GlassHaptic.tap()
                    withAnimation(GlassMotion.select) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 8) {
                        Text(title)
                            .font(.subheadline.weight(selection == tab ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(flexible ? 0.7 : 1)
                            .foregroundStyle(selection == tab ? Color.accentColor : Color.primary)
                            .frame(maxWidth: flexible ? .infinity : nil)
                        ZStack {
                            if selection == tab {
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .matchedGeometryEffect(id: "tab-underline", in: underlineNS)
                            } else {
                                Color.clear.frame(height: 2)
                            }
                        }
                        .frame(height: 2)
                    }
                    .padding(.horizontal, flexible ? 2 : 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 胶囊筛选条（≤4 项用分段控件，>4 用单行横向滚动 chip 行）。
struct CapsuleChipBar<Tab: Hashable>: View {
    let tabs: [(Tab, String)]
    @Binding var selection: Tab

    var body: some View {
        if tabs.count <= 4 {
            SegmentedControlBar(tabs: tabs, selection: $selection)
        } else {
            ScrollingChipBar(tabs: tabs, selection: $selection)
        }
    }
}

/// 单行横向滚动 chip 行：chip 按内容定宽、单行不换行、等高，
/// 不再包一层大胶囊容器；选中态为强调色实心胶囊，与上方
/// UnderlineTabBar 的蓝色风格一致。Build 357 取代旧 SegmentChipBar
/// 的等宽硬塞——6 个筛选并排时每格只剩约 38pt，长标题（LTX可播放）
/// 被逐字压成竖排（用户 2026-12-05 装机截图）。
struct ScrollingChipBar<Tab: Hashable>: View {
    let tabs: [(Tab, String)]
    @Binding var selection: Tab

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tabs, id: \.0) { tab, title in
                        Button {
                            GlassHaptic.tap()
                            withAnimation(GlassMotion.select) {
                                selection = tab
                            }
                        } label: {
                            Text(title)
                                .font(.subheadline.weight(selection == tab ? .semibold : .regular))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(selection == tab ? Color.white : Color.primary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(
                                    selection == tab ? Color.accentColor : Color(.secondarySystemFill),
                                    in: Capsule(style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .id(tab)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .onAppear {
                proxy.scrollTo(selection, anchor: .center)
            }
            .onChange(of: selection) { _, newValue in
                withAnimation(GlassMotion.select) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }
}

/// ≤4 项分段控件：悬浮玻璃底 + 选中实心胶囊
private struct SegmentedControlBar<Tab: Hashable>: View {
    let tabs: [(Tab, String)]
    @Binding var selection: Tab
    @Namespace private var chipNS

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.0) { tab, title in
                Button {
                    GlassHaptic.tap()
                    withAnimation(GlassMotion.select) {
                        selection = tab
                    }
                } label: {
                    Text(title)
                        .font(.footnote.weight(selection == tab ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .foregroundStyle(selection == tab ? Color.white : Color.secondary)
                        .shadow(color: selection == tab ? .black.opacity(0.16) : .clear, radius: 1, y: 0.5)
                        .background {
                            if selection == tab {
                                ZStack {
                                    Capsule(style: .continuous).fill(.ultraThinMaterial)
                                    Capsule(style: .continuous).fill(Color.accentColor.opacity(0.72))
                                    Capsule(style: .continuous).fill(
                                        LinearGradient(
                                            colors: [.white.opacity(0.28), .clear, .black.opacity(0.08)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                }
                                .matchedGeometryEffect(id: "chip-seg", in: chipNS)
                                .overlay {
                                    Capsule(style: .continuous).strokeBorder(
                                        LinearGradient(
                                            colors: [.white.opacity(0.5), .clear, .black.opacity(0.1)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 0.55
                                    )
                                }
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .liquidGlass()
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .tabSwipe(tabs: tabs.map(\.0), selection: $selection)
    }
}

/// 顶部分段选择器（兼容旧名）。
struct SegmentedTabBar<Tab: Hashable>: View {
    let tabs: [(Tab, String)]
    @Binding var selection: Tab

    var body: some View {
        if tabs.count <= 4 {
            SegmentedControlBar(tabs: tabs, selection: $selection)
        } else {
            // 多标签：等宽按钮，选中态用轻底色指示（非悬浮，不用玻璃）
            HStack(spacing: 0) {
                ForEach(tabs, id: \.0) { tab, title in
                    Button {
                        withAnimation(GlassMotion.select) {
                            selection = tab
                        }
                    } label: {
                        Text(title)
                            .font(.footnote.weight(selection == tab ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(selection == tab ? Color.accentColor : Color.secondary)
                            .background {
                                if selection == tab {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.1))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)
        }
    }
}

/// 条子固定，左右滑只切选中项，不把按钮拖走。
private struct TabSwipeModifier<Tab: Hashable>: ViewModifier {
    let tabs: [Tab]
    @Binding var selection: Tab

    func body(content: Content) -> some View {
        content.highPriorityGesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .local)
                .onEnded { value in
                    let dx = value.translation.width
                    guard abs(dx) > abs(value.translation.height), abs(dx) > 40 else { return }
                    guard let idx = tabs.firstIndex(of: selection) else { return }
                    let next = dx < 0 ? idx + 1 : idx - 1
                    guard tabs.indices.contains(next) else { return }
                    withAnimation(GlassMotion.select) {
                        selection = tabs[next]
                    }
                }
        )
    }
}

private extension View {
    func tabSwipe<Tab: Hashable>(tabs: [Tab], selection: Binding<Tab>) -> some View {
        modifier(TabSwipeModifier(tabs: tabs, selection: selection))
    }
}

/// 先用无内容视图定宽高，再 overlay 图片。避免 Image 按原图像素撑开格子。
/// iPad 宽窗口里 LazyVGrid 会把格子的布局边界放大到整行；绘制裁剪不够，
/// 必须同时把命中测试裁回封面，否则点一张会落到邻居或点不中。
struct ClippedAspectFill<Content: View>: View {
    var aspectRatio: CGFloat
    var cornerRadius: CGFloat = 8
    @ViewBuilder var content: () -> Content

    var body: some View {
        Color.clear
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay { content() }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// 三列海报卡 —— 内容干净，封面带高光边、角标玻璃化。
/// 不要在这里加手势：外层负责导航，卡片手势会和 ScrollView 抢点击。
struct MoviePosterCard: View {
    let movie: Movie
    var rank: Int? = nil
    /// Build 300: all grids upgrade visible cards to HD.
    var upgradesVisibleHQ = true
    // Optional JavVerse presentation only; all existing callers retain their original layout.
    var artwork: AnyView? = nil
    var expandsTitle = false
    var sourceNumber: String? = nil
    var numberIdentifier = "movie-poster-number"

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ClippedAspectFill(aspectRatio: 0.7) {
                Group {
                    if let artwork { artwork }
                    else { MoviePosterImage(movie: movie, upgradesVisibleHQ: upgradesVisibleHQ) }
                }
                    .overlay {
                        LinearGradient(
                            colors: [.white.opacity(0.10), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                        .allowsHitTesting(false)
                    }
                    .overlay(alignment: .topLeading) {
                        if let rank {
                            GlassChip(
                                text: "\(rank)",
                                tint: rank <= 3 ? .orange : .blue,
                                font: .caption.bold(),
                                foreground: rank <= 3 ? .white : .primary,
                                compact: true,
                                tintStrength: rank <= 3 ? 0.68 : 0.12
                            )
                            .padding(6)
                            .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if let score = movie.score, score > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.yellow)
                                Text(String(format: "%.1f", score))
                                    .font(.caption2.weight(.bold))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.52), in: Capsule(style: .continuous))
                            .overlay {
                                Capsule(style: .continuous)
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                            }
                            .padding(6)
                            .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let badge = movie.playBadge {
                            let isLTX = badge == "LTX可播放"
                            GlassChip(
                                text: badge,
                                tint: isLTX ? JAVDBPalette.ltxGold : (badge.contains("中字") ? JAVDBPalette.cnsubOrange : JAVDBPalette.playRed),
                                font: .caption2.weight(.semibold),
                                foreground: isLTX ? .black : .white,
                                compact: true,
                                tintStrength: isLTX ? 0.92 : 0.66
                            )
                            .padding(5)
                            .allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        // Build 356 (official 1.9.39): 今日首種 / 昨日首種.
                        if let badge = movie.firstMagnetBadge {
                            GlassChip(
                                text: badge,
                                tint: .green,
                                font: .caption2.weight(.semibold),
                                foreground: .white,
                                compact: true,
                                tintStrength: 0.66
                            )
                            .padding(5)
                            .allowsHitTesting(false)
                        }
                    }
            }
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text(movie.displayTitle)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(expandsTitle ? 3 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: expandsTitle ? nil : 36, alignment: .top)
                .fixedSize(horizontal: false, vertical: expandsTitle)

            Text(sourceNumber ?? movie.displayNumber)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tint)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(numberIdentifier)

            if let date = movie.releaseDate, !date.isEmpty {
                Text(date)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                if let status = movie.magnetStatusText {
                    Text(status)
                        .font(.caption2)
                        .foregroundColor(status.contains("LTX") ? JAVDBPalette.ltxGold : (movie.hasCnsub == true ? JAVDBPalette.cnsubOrange : JAVDBPalette.magnetGreen))
                }
                if movie.isNewMagnet {
                    GlassChip(
                        text: "新種",
                        tint: JAVDBPalette.magnetGreen,
                        font: .caption2.weight(.semibold),
                        foreground: JAVDBPalette.magnetGreen,
                        compact: true,
                        tintStrength: 0.14
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .clipped()
    }
}

/// 自适应列数海报网格（iPhone 3 列，iPad 4–6 列）
struct MoviePosterGrid: View {
    /// Build 300: default on for every list (search, rankings, categories, actors, lists…).
    var upgradesVisibleHQ = true
    /// Build 344: the floating tab bar overlays the bottom ~94 pt of the
    /// screen (a ~60 pt pill above the home-indicator zone), and grid
    /// pages do not receive that bottom inset — the last row used to rest
    /// underneath the bar and could only be seen while holding a
    /// rubber-band overscroll. The grid reserves the clearance as bottom
    /// padding so the last row can rest clear of the bar on every page
    /// that uses this grid.
    static let tabBarBottomClearance: CGFloat = 100
    let movies: [Movie]
    var showRank: Bool = false
    var scrollTargets: Bool = false
    var onAppearLast: ((Movie) -> Void)? = nil

    @Environment(\.availableLayoutSize) private var layoutSize
    @State private var measuredWidth: CGFloat = 0
    /// Build 361: 网格/堆叠查看方式，全局记忆，所有列表页共用。
    @AppStorage(MovieListDisplayMode.storageKey) private var displayModeRaw = MovieListDisplayMode.grid.rawValue

    private var displayMode: Binding<MovieListDisplayMode> {
        Binding(
            get: { MovieListDisplayMode(rawValue: displayModeRaw) ?? .grid },
            set: { displayModeRaw = $0.rawValue }
        )
    }

    private var columnCount: Int {
        AdaptiveLayout.columnCount(width: measuredWidth > 0 ? measuredWidth : layoutSize.width, padding: AdaptiveLayout.gridPadding, spacing: 12)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: columnCount)
    }

    var body: some View {
        VStack(spacing: 4) {
            MovieDisplayModeBar(mode: displayMode)
            if displayMode.wrappedValue == .stack {
                MovieStackView(movies: movies, showRank: showRank, onAppearLast: onAppearLast)
            } else {
                posterGrid
            }
        }
    }

    private var posterGrid: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(Array(movies.enumerated()), id: \.element.id) { idx, movie in
                // iPad regular width expands a NavigationLink's accessibility/hit
                // frame across neighboring LazyVGrid cells. A visible cover tap
                // then misses or opens the wrong movie. Keep one link outside
                // the cell and clip every cell to its own card.
                NavigationLink {
                    posterDestination(movie)
                } label: {
                    MoviePosterCard(movie: movie, rank: showRank ? idx + 1 : nil, upgradesVisibleHQ: upgradesVisibleHQ)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("poster-\(movie.id)")
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .clipped()
                .contentShape(Rectangle())
                .id(movie.id)
                .onAppear {
                    if movie.id == movies.last?.id {
                        onAppearLast?(movie)
                    }
                    // Build 303: while scrolling, warm a few HQ covers ahead of the visible range.
                    if upgradesVisibleHQ {
                        HomeHQPosterPrefetch.scheduleAhead(movies: movies, around: idx)
                    }
                }
            }
        }
        .scrollTargetLayout(isEnabled: scrollTargets)
        .padding(.horizontal, AdaptiveLayout.gridPadding)
        .padding(.bottom, Self.tabBarBottomClearance)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: PosterGridWidthKey.self, value: geometry.size.width)
            }
        }
        .onPreferenceChange(PosterGridWidthKey.self) { measuredWidth = $0 }
    }

    @ViewBuilder
    private func posterDestination(_ movie: Movie) -> some View {
        let movieID = movie.id
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--poster-navigation-fixture") {
            Text("Neutral detail \(movieID)")
                .accessibilityIdentifier("detail-\(movieID)")
                .navigationTitle("Neutral detail")
                .toolbar(.visible, for: .navigationBar)
        } else {
            MovieDetailView(movie: movie)
        }
        #else
        MovieDetailView(movie: movie)
        #endif
    }
}

private struct PosterGridWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

struct SectionHeaderBar: View {
    let title: String
    var trailing: String? = "全部"
    var action: (() -> Void)? = nil

    var body: some View {
        GlassSectionHeader(
            title: title,
            trailingTitle: trailing,
            action: action
        )
        .padding(.horizontal, AdaptiveLayout.horizontalPadding)
    }
}

struct EmptyStateView: View {
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.035), in: Capsule(style: .continuous))
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}
