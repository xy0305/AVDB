//
//  MovieStackView.swift
//  AVDB
//
//  Build 361: 「卡片堆叠」查看方式；Build 363 按真机反馈重做视觉：
//  无底部按钮、无装饰盘，点卡进详情；后续卡在下方逐级露出
//  明显的部分框，上一张在上方露小边，上下滑动逐张翻。所有影片列表共用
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

/// 卡片堆叠：当前大卡 + 下方后续卡部分框 + 上方上一张小边，上下滑逐张翻。
/// Build 364: 363 编辑时误把本结构体头与属性声明并入 MovieDisplayModeBar，
/// 导致 movies/index/dragOffset 等全部 cannot find in scope、CI 编译失败；
/// 此处恢复完整声明，视觉与手势保持 363 不变。
struct MovieStackView: View {
    let movies: [Movie]
    var showRank: Bool = false
    var onAppearLast: ((Movie) -> Void)? = nil

    @State private var index = 0
    @State private var dragOffset: CGFloat = 0
    @State private var openMovie: Movie?
    @State private var dragStartTime: Date?

    private var current: Movie? {
        movies.indices.contains(index) ? movies[index] : nil
    }

    // Build 363 堆叠参数：错位/缩放逐级，后续卡在下方露出明显部分框。
    private static let layerOffsets: [CGFloat] = [0, 30, 58]
    private static let layerScales: [CGFloat] = [1, 0.94, 0.88]
    private static let cardWidth: CGFloat = 288
    private static let cardHeight: CGFloat = 412

    /// 上滑进度 0...1：后续卡随拖拽上移放大，趋近当前卡位置。
    private var upProgress: CGFloat {
        min(1, max(0, -dragOffset / 160))
    }

    /// 下滑进度 0...1：上一张随拖拽下移放大。
    private var downProgress: CGFloat {
        min(1, max(0, dragOffset / 160))
    }

    var body: some View {
        VStack(spacing: 10) {
            if let current {
                ZStack {
                    // 上一张：上方露小边，下滑时趋近当前卡。
                    if index > 0 {
                        stackCard(movies[index - 1], isCurrent: false)
                            .scaleEffect(0.95 + 0.05 * downProgress)
                            .offset(y: -28 + 28 * downProgress)
                            .opacity(0.65 + 0.35 * downProgress)
                            .allowsHitTesting(false)
                    }
                    // 后续卡：下方逐级露出部分框（错位 30/58、缩放
                    // 0.94/0.88、逐级变暗），上滑时插值上移放大。
                    ForEach(Array([2, 1].enumerated()), id: \.offset) { _, depth in
                        if movies.indices.contains(index + depth) {
                            let baseOffset = Self.layerOffsets[depth]
                            let baseScale = Self.layerScales[depth]
                            let prevOffset = Self.layerOffsets[depth - 1]
                            let prevScale = Self.layerScales[depth - 1]
                            stackCard(movies[index + depth], isCurrent: false)
                                .scaleEffect(baseScale + (prevScale - baseScale) * upProgress)
                                .offset(y: baseOffset + (prevOffset - baseOffset) * upProgress)
                                .opacity(1 - Double(depth) * 0.22)
                                .brightness(-Double(depth) * 0.06)
                                .allowsHitTesting(false)
                        }
                    }
                    stackCard(current, isCurrent: true)
                        .offset(y: dragOffset)
                        .rotationEffect(.degrees(Double(dragOffset) / 120))
                        // Build 362: 堆叠卡嵌在各列表的外层纵向 ScrollView 里，
                        // 普通 .gesture 的 DragGesture 会被滚动手势截获（361 实测
                        // 上下滑不动）。highPriorityGesture 优先于父级滚动；
                        // contentShape 让整卡都是拖拽命中区，点卡进详情。
                        // 卡外区域仍可滚动页面，不锁外层 ScrollView。
                        .contentShape(Rectangle())
                        .highPriorityGesture(dragGesture)
                        .accessibilityIdentifier("movie-stack-card-\(current.id)")
                        .accessibilityHint("点击进入详情，上下滑动翻找影片")
                }
                // 预留上方小边与下方两级部分框的露出高度，计数不被压住。
                .frame(height: Self.cardHeight + 76)
                .padding(.top, 4)

                Text("\(index + 1) / \(movies.count) · 上下滑动翻找影片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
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
                if dragStartTime == nil { dragStartTime = value.time }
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
                // 点按：位移小且时长短 → 进详情。DragGesture.Value 无
                // startTime，时长用 onChanged 自存的 dragStartTime 算。
                let duration = dragStartTime.map { value.time.timeIntervalSince($0) } ?? 0
                dragStartTime = nil
                if abs(translation.height) < 10, abs(translation.width) < 10,
                   duration < 0.4 {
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
        let cardWidth = Self.cardWidth
        let cardHeight = Self.cardHeight
        return ZStack(alignment: .bottomLeading) {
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
        .frame(width: cardWidth, height: cardHeight)
    }

}
