//
//  MovieStackView.swift
//  AVDB
//
//  Build 361: 「卡片堆叠」查看方式；Build 366 按参考图重做为唱片堆叠；Build 363 按真机反馈重做视觉：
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

/// 卡片堆叠。Build 366：按参考图（曲库堆叠）重做视觉——
/// 缩小居中的竖版海报卡，右侧从卡后探出黑色唱片；下方 3 张后续卡
/// 逐级下移、缩小、变淡，底部露出条带显示番号/标题；卡面左下
/// 番号+标题，右下「▶ 播放」胶囊；堆叠下方「≡ 打开详情」「▶ 立即播放」
/// 两个胶囊按钮，再下面是计数。上下滑动翻卡、点卡进详情保持 362/363 逻辑。
struct MovieStackView: View {
    let movies: [Movie]
    var showRank: Bool = false
    var onAppearLast: ((Movie) -> Void)? = nil

    @State private var index = 0
    @State private var dragOffset: CGFloat = 0
    @State private var openMovie: Movie?
    @State private var dragStartTime: Date?
    /// Build 366: 「▶ 播放」/「立即播放」直接打开 115 播放器（与详情页主播放按钮同一入口）。
    @State private var playMovie: Movie?

    private var current: Movie? {
        movies.indices.contains(index) ? movies[index] : nil
    }

    // Build 366 堆叠参数：当前卡 + 下方 3 张后续卡，错位/缩放逐级。
    private static let layerOffsets: [CGFloat] = [0, 38, 74, 106]
    private static let layerScales: [CGFloat] = [1, 0.93, 0.86, 0.79]
    private static let layerOpacities: [Double] = [1, 0.80, 0.58, 0.40]
    private static let cardWidth: CGFloat = 236
    private static let cardHeight: CGFloat = 336
    private static let discSize: CGFloat = 292
    /// 唱片中心相对卡片中心右移，使右侧露出约 1/4 张唱片。
    private static let discShift: CGFloat = 50
    /// 卡片+唱片整体视觉居中：卡片左移唱片露出宽度的一半。
    private static var groupShift: CGFloat {
        -(discShift + discSize / 2 - cardWidth / 2) / 2
    }

    /// 上滑进度 0...1：后续卡随拖拽上移放大，趋近当前卡位置。
    private var upProgress: CGFloat {
        min(1, max(0, -dragOffset / 160))
    }

    /// 下滑进度 0...1：上一张随拖拽下移放大。
    private var downProgress: CGFloat {
        min(1, max(0, dragOffset / 160))
    }

    var body: some View {
        VStack(spacing: 14) {
            if let current {
                ZStack {
                    // 后续 3 张：下方逐级露出条带（番号/标题可读），上滑时插值上移放大。
                    ForEach(Array([3, 2, 1].enumerated()), id: \.offset) { _, depth in
                        if movies.indices.contains(index + depth) {
                            let baseOffset = Self.layerOffsets[depth]
                            let baseScale = Self.layerScales[depth]
                            let prevOffset = Self.layerOffsets[depth - 1]
                            let prevScale = Self.layerScales[depth - 1]
                            behindCard(movies[index + depth])
                                .scaleEffect(baseScale + (prevScale - baseScale) * upProgress, anchor: .bottom)
                                .offset(y: baseOffset + (prevOffset - baseOffset) * upProgress)
                                .opacity(Self.layerOpacities[depth])
                                .allowsHitTesting(false)
                        }
                    }
                    // 上一张：仅在下滑时从上方出现，静止时不露边（参考图无上方卡）。
                    if index > 0, dragOffset > 0 {
                        frontCard(movies[index - 1])
                            .scaleEffect(0.92 + 0.08 * downProgress)
                            .offset(y: -Self.cardHeight * 0.55 * (1 - downProgress) - 20)
                            .opacity(Double(downProgress))
                            .allowsHitTesting(false)
                    }
                    frontCard(current)
                        .offset(y: dragOffset)
                        .rotationEffect(.degrees(Double(dragOffset) / 120))
                        // Build 362: 堆叠卡嵌在各列表的外层纵向 ScrollView 里，
                        // highPriorityGesture 优先于父级滚动；点击并入拖拽判定。
                        .contentShape(Rectangle())
                        .highPriorityGesture(dragGesture)
                        .accessibilityIdentifier("movie-stack-card-\(current.id)")
                        .accessibilityHint("点击进入详情，上下滑动翻找影片")
                        // 右侧探出的黑色唱片：作为当前卡的 background，画在卡后、
                        // 后续卡之前，并跟随拖拽。
                        .background {
                            discView(movie: current, size: Self.discSize)
                                .offset(x: Self.discShift)
                                .opacity(1 - Double(downProgress) * 0.6)
                        }
                        // 「▶ 播放」胶囊：手势之后再 overlay，点击由按钮接收，
                        // 不被卡片的 highPriorityGesture 抢走。
                        .overlay(alignment: .bottomTrailing) {
                            playCapsule {
                                playMovie = current
                            }
                            .padding(.trailing, 12)
                            .padding(.bottom, 14)
                            .accessibilityIdentifier("movie-stack-card-play")
                        }
                }
                .offset(x: Self.groupShift)
                // 预留下方三级条带高度。
                .frame(height: Self.cardHeight + Self.layerOffsets[3] + 8)
                .padding(.top, 6)

                HStack(spacing: 14) {
                    Button {
                        openMovie = current
                    } label: {
                        Label("打开详情", systemImage: "list.bullet")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.black.opacity(0.85))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(Color.white, in: Capsule(style: .continuous))
                            .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("movie-stack-open-detail")

                    Button {
                        playMovie = current
                    } label: {
                        Label("立即播放", systemImage: "play.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 12)
                            .background(Color(white: 0.16), in: Capsule(style: .continuous))
                            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("movie-stack-play-now")
                }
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
        .fullScreenCover(item: $playMovie) { movie in
            Pan115PlayerView(movie: movie)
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

    /// 当前卡：海报 + 底部渐隐 + 左下番号/标题/日期时长。
    private func frontCard(_ movie: Movie) -> some View {
        let cardWidth = Self.cardWidth
        let cardHeight = Self.cardHeight
        return ZStack(alignment: .bottomLeading) {
            MoviePosterImage(movie: movie, upgradesVisibleHQ: true)
                .frame(width: cardWidth, height: cardHeight)
                .clipped()
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.42),
                            .init(color: .black.opacity(0.55), location: 0.72),
                            .init(color: .black.opacity(0.86), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                }
                .overlay(alignment: .topLeading) {
                    if showRank {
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
                .shadow(color: .black.opacity(0.26), radius: 18, y: 10)

            VStack(alignment: .leading, spacing: 4) {
                Text(movie.displayNumber)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(movie.displayTitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.88))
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
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.leading, 14)
            .padding(.trailing, 84)
            .padding(.bottom, 16)
            .frame(width: cardWidth, alignment: .leading)
            .allowsHitTesting(false)
        }
        .frame(width: cardWidth, height: cardHeight)
    }

    /// 后续卡：同一张海报压暗成参考图的灰调层，底部条带显示番号 + 标题。
    private func behindCard(_ movie: Movie) -> some View {
        let cardWidth = Self.cardWidth
        let cardHeight = Self.cardHeight
        return ZStack(alignment: .bottomLeading) {
            MoviePosterImage(movie: movie, upgradesVisibleHQ: false)
                .frame(width: cardWidth, height: cardHeight)
                .clipped()
                .saturation(0.25)
                .overlay {
                    LinearGradient(
                        colors: [Color(white: 0.36), Color(white: 0.22)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .opacity(0.62)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 6)

            VStack(alignment: .leading, spacing: 1) {
                Text(movie.displayNumber)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                Text(movie.displayTitle)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 7)
            .frame(width: cardWidth, alignment: .leading)
        }
        .frame(width: cardWidth, height: cardHeight)
    }

    /// 卡面右下「▶ 播放」半透明胶囊。
    private func playCapsule(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("播放")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .background(Color.white.opacity(0.22), in: Capsule(style: .continuous))
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(.white.opacity(0.25), lineWidth: 0.6)
            }
        }
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    /// 黑色黑胶唱片（纯 SwiftUI 绘制），中心贴片用海报。
    private func discView(movie: Movie, size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.16), Color(white: 0.07), Color(white: 0.03)],
                        center: .center,
                        startRadius: size * 0.18,
                        endRadius: size * 0.5
                    )
                )
            // 沟槽反光
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.white.opacity(0.0), .white.opacity(0.10), .white.opacity(0.0),
                                 .white.opacity(0.08), .white.opacity(0.0), .white.opacity(0.10),
                                 .white.opacity(0.0)],
                        center: .center
                    )
                )
            ForEach(0..<7, id: \.self) { ring in
                Circle()
                    .strokeBorder(.white.opacity(ring % 2 == 0 ? 0.07 : 0.04), lineWidth: 0.7)
                    .padding(size * (0.20 + CGFloat(ring) * 0.04))
            }
            Circle()
                .strokeBorder(.white.opacity(0.10), lineWidth: 1)
            // 中心贴片：海报裁圆 + 暗红底色
            Circle()
                .fill(Color(red: 0.62, green: 0.16, blue: 0.24))
                .frame(width: size * 0.36, height: size * 0.36)
            MoviePosterImage(movie: movie, upgradesVisibleHQ: false)
                .frame(width: size * 0.36, height: size * 0.36)
                .clipShape(Circle())
                .overlay {
                    Circle().strokeBorder(.black.opacity(0.35), lineWidth: 1)
                }
            Circle()
                .fill(Color(white: 0.05))
                .frame(width: size * 0.035, height: size * 0.035)
            Circle()
                .strokeBorder(.white.opacity(0.35), lineWidth: 0.8)
                .frame(width: size * 0.035, height: size * 0.035)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.30), radius: 14, y: 8)
        .allowsHitTesting(false)
        .id(movie.id)
    }
}
