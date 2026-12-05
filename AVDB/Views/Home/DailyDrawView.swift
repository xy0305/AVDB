//
//  DailyDrawView.swift
//  AVDB
//
//  每日抽签：点击后卡牌沿中轴旋转，停在随机番号封面上。
//

import SwiftUI

struct DailyDrawView: View {
    @StateObject private var vm = DailyDrawViewModel()
    @State private var rotation = 0.0
    @State private var isSpinning = false
    @State private var selectedMovie: Movie?
    @State private var showCover = false
    @State private var showResult = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.11, blue: 0.16),
                    Color(red: 0.18, green: 0.13, blue: 0.22)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                VStack(spacing: 6) {
                    Text("每日抽签")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)
                    Text(vm.statusText)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                }

                drawCard
                    .rotation3DEffect(
                        .degrees(rotation),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.55
                    )

                if let movie = selectedMovie, showResult {
                    VStack(spacing: 4) {
                        Text(movie.displayNumber)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                        Text(movie.displayTitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))

                    NavigationLink {
                        MovieDetailView(movieID: movie.id)
                    } label: {
                        Text("查看详情")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.orange, in: Capsule())
                    }
                    .padding(.horizontal, 48)
                }

                Spacer(minLength: 0)

                Button {
                    Task { await draw() }
                } label: {
                    Label(isSpinning ? "抽签中" : "开始抽签", systemImage: "sparkles")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 220, height: 54)
                        .background(
                            isSpinning ? Color.white.opacity(0.18) : Color.orange,
                            in: Capsule()
                        )
                }
                .disabled(isSpinning || vm.pool.isEmpty)
                .padding(.bottom, 24)
            }
            .padding(.top, 24)
        }
        .navigationTitle("每日抽签")
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.loadPool() }
    }

    private var drawCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.86, green: 0.28, blue: 0.34), Color(red: 0.45, green: 0.12, blue: 0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            if showCover, let movie = selectedMovie {
                MoviePosterImage(movie: movie, maxPixelSize: 900)
                    .frame(width: 230, height: 230 / 0.7)
                    .clipped()
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 34, weight: .semibold))
                    Text("AVDB")
                        .font(.system(size: 28, weight: .black))
                }
                .foregroundStyle(.white.opacity(0.9))
            }
        }
        .frame(width: 230, height: 230 / 0.7)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
    }

    private func draw() async {
        guard !isSpinning, let movie = vm.randomMovie(excludingToday: true) else { return }
        isSpinning = true
        showResult = false
        showCover = false
        GlassHaptic.tap()
        withAnimation(.easeIn(duration: 0.45)) {
            rotation += 90
        }
        try? await Task.sleep(nanoseconds: 450_000_000)
        selectedMovie = movie
        showCover = true
        rotation += 180
        withAnimation(.easeOut(duration: 0.55)) {
            rotation += 90
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
            showResult = true
        }
        GlassHaptic.success()
        DrawHistoryStore.shared.add(movie)
        isSpinning = false
    }
}

@MainActor
final class DailyDrawViewModel: ObservableObject {
    @Published var pool: [Movie] = []
    @Published var statusText = "准备今日签池"

    func loadPool() async {
        guard pool.isEmpty else { return }
        statusText = "正在准备签池"
        let sdk = JavDBSDK.shared
        let page = dailyPage()
        let latest = (try? await sdk.latestMovies(page: page, limit: 24, type: "all", sortBy: "update")) ?? []
        let next = (try? await sdk.latestMovies(page: page + 1, limit: 24, type: "all", sortBy: "update")) ?? []
        var seen = Set<String>()
        pool = (latest + next).filter { seen.insert($0.id).inserted && ($0.coverURL ?? $0.thumbURL) != nil }
        statusText = pool.isEmpty ? "签池加载失败，请稍后重试" : "今日 \(pool.count) 张卡牌"
    }

    func randomMovie(excludingToday: Bool = false) -> Movie? {
        let today = DrawHistoryStore.today
        let available = excludingToday ? pool.filter { !DrawHistoryStore.shared.contains($0.id, on: today) } : pool
        return (available.isEmpty ? pool : available).randomElement()
    }

    private func dailyPage() -> Int {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return (day % 12) + 1
    }
}

/// Build 356 (official 1.9.39): 「手氣不錯」 — one random group of
/// movies drawn from the recommend + latest pools; one tap (or pull)
/// swaps in a fresh group. Reuses the same pools as the home rails and
/// the daily draw; no new endpoint.
struct LuckyMoviesView: View {
    @StateObject private var vm = LuckyMoviesViewModel()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if vm.isLoading && vm.movies.isEmpty {
                    ProgressView()
                        .padding(.top, 40)
                } else if vm.movies.isEmpty {
                    Text("暫時抽不到影片，點下方按鈕重試")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 40)
                } else {
                    MoviePosterGrid(movies: vm.movies)
                }
                Button {
                    GlassHaptic.tap()
                    Task { await vm.shuffle() }
                } label: {
                    Label("換一組", systemImage: "dice.fill")
                        .font(.headline)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .disabled(vm.isLoading)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("手氣不錯")
        .navigationBarTitleDisplayMode(.inline)
        .task { if vm.movies.isEmpty { await vm.shuffle() } }
        .refreshable { await vm.shuffle() }
    }
}

@MainActor
final class LuckyMoviesViewModel: ObservableObject {
    @Published var movies: [Movie] = []
    @Published var isLoading = false

    private var round = 0

    /// Each shuffle walks one page deeper into both pools and re-draws,
    /// so consecutive groups are not the same nine posters reshuffled.
    func shuffle() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        round += 1
        var pool: [Movie] = []
        if let recommended = try? await JavDBSDK.shared.recommendMovies(page: round) {
            pool += recommended
        }
        if let latest = try? await JavDBSDK.shared.latestMovies(page: round, limit: 24) {
            pool += latest
        }
        var seen = Set<String>()
        pool = pool.filter { seen.insert($0.id).inserted }
        movies = Array(pool.shuffled().prefix(9))
    }
}
