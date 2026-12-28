//
//  MovieGridView.swift
//  AVDB
//
//  通用的影片网格视图（组件）。
//

import SwiftUI

/// Build 381 (official 1.9.47): 快捷搜索入口 for detail-adjacent list
/// pages （清單 / 收藏 / 看過 / 想看…）. Detail and rankings already had
/// their own search buttons; this modifier fills the remaining pages.
struct QuickSearchToolbar: ViewModifier {
    @State private var showSearch = false

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("搜索")
                    .accessibilityIdentifier("quick-search-entry")
                }
            }
            .navigationDestination(isPresented: $showSearch) { SearchView() }
    }
}

extension View {
    func quickSearchToolbar() -> some View { modifier(QuickSearchToolbar()) }
}

struct MovieGridView: View {
    let title: String
    @ObservedObject var viewModel: MovieListViewModel

    var body: some View {
        ScrollView {
            if viewModel.movies.isEmpty && viewModel.isLoading {
                ProgressView()
                    .padding(.top, 50)
            }
            // Build 361: shared poster grid — 网格/堆叠 switching and
            // pagination come from MoviePosterGrid like every other list.
            MoviePosterGrid(movies: viewModel.movies, onAppearLast: { movie in
                viewModel.loadMoreIfNeeded(current: movie)
            })
            .frame(maxWidth: AdaptiveLayout.contentMaxWidth)
            .frame(maxWidth: .infinity)

            if viewModel.isLoading && !viewModel.movies.isEmpty {
                ProgressView()
                    .padding()
            }
        }
        .liquidGlassPage()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .quickSearchToolbar()
        .task {
            if viewModel.movies.isEmpty {
                await viewModel.loadMore()
            }
        }
        .refreshable {
            await viewModel.refresh()
        }
    }
}
