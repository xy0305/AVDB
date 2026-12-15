//
//  MovieGridView.swift
//  AVDB
//
//  通用的影片网格视图（组件）。
//

import SwiftUI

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
