//
//  MovieStackView.swift
//  AVDB
//
//  Build 361: 「卡片堆叠」查看方式。大封面卡居中、右侧碟片探出、
//  后续卡片在下方错位堆叠，上下滑动逐张翻。所有影片列表共用
//  MoviePosterGrid / MovieGridView 时自动获得网格/堆叠切换，
//  模式全局记忆。只渲染当前与邻近几张，滑近末尾复用现有分页。
//

import SwiftUI

enum MovieListDisplayMode: String, CaseIterable {
    case grid
    case stack

    static let storageKey = "avdb.movieList.displayMode"

    var title: String {
        switch self {
        case .grid: return "网格"
        case .stack: return "堆叠"
        }
    }

    var icon: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .stack: return "square.stack.3d.up"
        }
    }
}

/// 网格 / 堆叠切换条，出现在每个影片列表顶部。
struct MovieDisplayModeBar: View {
    @Binding var mode: MovieListDisplayMode

    var body: some View {
        HStack(spacing: 8) {
            Spacer()
            ForEach(MovieListDisplayMode.allCases, id: \.self) { candidate in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        mode = candidate
                    }
                } label: {
                    Label(candidate.title, systemImage: candidate.icon)
                        .font(.caption.weight(mode == candidate ? .semibold : .regular))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            mode == candidate ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.08),
                            in: Capsule(style: .continuous)
                        )
                        .foregroundStyle(mode == candidate ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("movie-display-mode-\(candidate.rawValue)")
            }
        }
        .padding(.horizontal, AdaptiveLayout.gridPadding)
        .padding(.vertical, 4)
    }
}

/// 卡片堆叠：当前大卡 + 下方 2 张错位后续卡，上下滑逐张翻。
struct MovieStackView: View {
    let movies: [Movie]
    var showRank: Bool = false
    var onAppearLast: ((Movie) -> Void)? = nil
    var onOpenList: () -> Void

    @State private var index = 0
    @State private var dragOffset: CGFloat = 0
    @State private var openMovie: Movie?

    private var current: Movie? {
        movies.indices.contains(index) ? movies[index] : nil
    }

    var body: some View {
        VStack(spacing: 14) {
            if let current {
                ZStack {
                    // 后续卡片：错位 + 缩放 + 半透明，只渲染邻近两张。
                    ForEach(Array([2, 1].enumerated()), id: \.offset) { _, depth in
                        if movies.indices.contains(index + depth) {
                            stackCard(movies[index + depth], isCurrent: false)
                                .scaleEffect(1 - CGFloat(depth) * 0.045)
                                .offset(y: CGFloat(depth) * 18)
                                .opacity(1 - Double(depth) * 0.28)
                                .allowsHitTesting(false)
                        }
                    }
                    stackCard(current, isCurrent: true)
                        .offset(y: dragOffset)
                        .rotationEffect(.degrees(Double(dragOffset) / 90))
                        // Build 362: 堆叠卡嵌在各列表的外层纵向 ScrollView 里，
                        // 普通 .gesture 的 DragGesture 会被滚动手势截获（361 实测
                        // 上下滑不动）。highPriorityGesture 优先于父级滚动；
                        // contentShape 让整卡（含碟片探出区）都是拖拽命中区。
                        // 卡外区域仍可滚动页面，不锁外层 ScrollView。
                        .contentShape(Rectangle())
                        .highPriorityGesture(dragGesture)
                        .accessibilityIdentifier("movie-stack-card-\(current.id)")
                }
                .padding(.top, 8)

                Text("\(index + 1) / \(movies.count) · 上下滑动翻找影片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                HStack(spacing: 12) {
                    Button {
                        onOpenList()
                    } label: {
                        Label("打开列表", systemImage: "list.bullet")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("movie-stack-open-list")

                    Button {
                        openMovie = current
                    } label: {
                        Label("查看详情", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("movie-stack-open-detail")
                }
                .padding(.horizontal, AdaptiveLayout.gridPadding)
            } else {
                EmptyStateView(text: "暂无影片")
                    .padding(.top, 40)
            }
        }
        .padding(.bottom, MoviePosterGrid.tabBarBottomClearance)
        .navigationDestination(item: $openMovie) { movie in
            MovieDetailView(movie: movie)
        }
        .onChange(of: movies.count) { _, count in
            if index >= count { index = max(0, count - 1) }
        }
        .onChange(of: index) { _, newIndex in
            // 滑近末尾提前触发分页，与网格 onAppearLast 同一入口。
            if newIndex >= movies.count - 3, let last = movies.last {
                onAppearLast?(last)
            }
            if movies.indices.contains(newIndex + 1) {
                HomeHQPosterPrefetch.scheduleAhead(movies: movies, around: newIndex + 1)
            }
        }
    }

    private var dragGesture: some Gesture {
        // Build 362: minimumDistance 0 从按下就跟手；点击并入同一手势
        // 判定（小位移+短时=点卡进详情），不再叠 onTapGesture 抢手势。
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // 横向为主的拖动不翻卡，避免误触。
                guard abs(value.translation.height) >= abs(value.translation.width) else { return }
                // 边界橡皮筋：首张下拉、末张上滑阻尼。
                let raw = value.translation.height
                if (index == 0 && raw > 0) || (index >= movies.count - 1 && raw < 0) {
                    dragOffset = raw * 0.32
                } else {
                    dragOffset = raw
                }
            }
            .onEnded { value in
                let translation = value.translation
                // 点按：位移小且时长短 → 进详情。
                if abs(translation.height) < 10, abs(translation.width) < 10,
                   value.time.timeIntervalSince(value.startTime) < 0.4 {
                    dragOffset = 0
                    openMovie = current
                    return
                }
                let predicted = value.predictedEndTranslation.height
                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                    if predicted < -70, index < movies.count - 1 {
                        index += 1
                    } else if predicted > 70, index > 0 {
                        index -= 1
                    }
                    dragOffset = 0
                }
            }
    }

    private func stackCard(_ movie: Movie, isCurrent: Bool) -> some View {
        let cardWidth: CGFloat = 262
        let cardHeight: CGFloat = 374
        return ZStack(alignment: .bottomLeading) {
            // 右侧探出的碟片（纯 SwiftUI 绘制）。
            discView(size: cardHeight * 0.82)
                .offset(x: cardWidth * 0.52)
                .opacity(isCurrent ? 1 : 0.55)

            MoviePosterImage(movie: movie, upgradesVisibleHQ: true)
                .frame(width: cardWidth, height: cardHeight)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.72)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if showRank, isCurrent {
                        GlassChip(
                            text: "\(index + 1)",
                            tint: index < 3 ? .orange : .blue,
                            font: .caption.bold(),
                            foreground: index < 3 ? .white : .primary,
                            compact: true,
                            tintStrength: index < 3 ? 0.68 : 0.12
                        )
                        .padding(10)
                        .allowsHitTesting(false)
                    }
                }
                .shadow(color: .black.opacity(0.28), radius: 18, y: 10)

            if isCurrent {
                VStack(alignment: .leading, spacing: 4) {
                    Text(movie.displayNumber)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(movie.displayTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        if let score = movie.score, score > 0 {
                            Label(String(format: "%.1f", score), systemImage: "star.fill")
                                .foregroundStyle(.yellow)
                        }
                        if let date = movie.releaseDate, !date.isEmpty {
                            Text(date)
                        }
                        if let duration = movie.duration, duration > 0 {
                            Text("\(duration) 分钟")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
                }
                .padding(16)
                .frame(width: cardWidth, alignment: .leading)
                .allowsHitTesting(false)
            }
        }
        .frame(width: cardWidth + 72, height: cardHeight)
    }

    private func discView(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.gray.opacity(0.9), .white.opacity(0.55), .gray.opacity(0.85),
                                 .black.opacity(0.75), .gray.opacity(0.9)],
                        center: .center
                    )
                )
            Circle()
                .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                .padding(size * 0.14)
            Circle()
                .strokeBorder(.black.opacity(0.25), lineWidth: 1)
                .padding(size * 0.3)
            Circle()
                .fill(.white.opacity(0.92))
                .frame(width: size * 0.2, height: size * 0.2)
            Circle()
                .fill(.black.opacity(0.55))
                .frame(width: size * 0.07, height: size * 0.07)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
        .allowsHitTesting(false)
    }
}
