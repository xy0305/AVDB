//
//  FollowingTagsView.swift
//  AVDB
//
//  我的关注：POST /following_tags/batch_push 拉列表。
//

import SwiftUI

struct FollowingTagsView: View {
    @StateObject private var store = FollowingTagsStore.shared
    @State private var editMode: EditMode = .inactive

    var body: some View {
        Group {
            if store.tags.isEmpty && store.isLoading {
                ProgressView()
            } else if store.tags.isEmpty {
                GlassEmptyView(
                    icon: "eye.slash",
                    title: "暫無關注",
                    subtitle: "在演員 / 類別 / 清單頁可以加入關注"
                )
                // Build 356 (official 1.9.39): after deleting everything,
                // one tap restores the common preset tags.
                Button {
                    Task { await restoreCommonTags() }
                } label: {
                    Label("一鍵加回常用標籤", systemImage: "arrow.counterclockwise")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("following-tags-restore-common")
                if let err = store.errorMessage {
                    Text(err).font(.caption).foregroundColor(.red)
                }
            } else {
                List {
                    ForEach(Array(store.tags.enumerated()), id: \.element.id) { idx, tag in
                        NavigationLink {
                            FollowingTagDestination(tag: tag)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "eye.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 34, height: 34)
                                    .liquidGlassCircle(tint: Color.accentColor.opacity(0.2))
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(tag.displayName)
                                        .font(.body.weight(.medium))
                                    if let typeText = tag.typeText {
                                        GlassChip(
                                            text: typeText,
                                            tint: .blue,
                                            font: .caption2,
                                            foreground: .secondary,
                                            compact: true,
                                            tintStrength: 0.10
                                        )
                                    }
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .staggerAppear(index: idx % 10)
                    }
                    .onDelete { indexSet in
                        Task { await deleteTagsRemote(at: indexSet) }
                    }
                    if CommonFollowingTag.missingPresets(in: store.tags) != nil {
                        Section {
                            Button {
                                Task { await restoreCommonTags() }
                            } label: {
                                Label("加回常用標籤", systemImage: "arrow.counterclockwise")
                            }
                            .accessibilityIdentifier("following-tags-restore-common")
                        }
                    }
                }
            }
        }
        .navigationTitle("我的關注")
        .liquidGlassList()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !store.tags.isEmpty {
                    EditButton()
                }
            }
        }
        .environment(\.editMode, $editMode)
        .task {
            await store.refreshFromServer()
        }
        .refreshable {
            await store.refreshFromServer()
        }
    }

    private func deleteTagsRemote(at indexSet: IndexSet) async {
        let ids = indexSet.map { store.tags[$0].id }
        for id in ids {
            _ = try? await JavDBSDK.shared.unfollowTag(id)
            store.remove(id)
        }
    }

    /// Build 356: re-follow every preset the account is missing, through
    /// the same single-create endpoint list follows already use.
    private func restoreCommonTags() async {
        guard let missing = CommonFollowingTag.missingPresets(in: store.tags) else { return }
        for preset in missing {
            if let tag = try? await JavDBSDK.shared.followTag(name: preset.name, value: preset.value) {
                store.add(tag)
            }
        }
        await store.refreshFromServer()
    }
}

/// Build 356 (official 1.9.39): the built-in common following tags the
/// official app restores in one tap. Values are filter_by strings in
/// the protocol the app already uses: catalog defaults are the
/// categories page's own `{type}:t:m::::` filter (CategoriesViewModel),
/// and the genre preset uses the proven `0:t::{tagID}::` form
/// (RecommendationJavDBSource) with tag 17 (巨乳, per the
/// CategoriesViewModel protocol examples). Server acceptance of the
/// create calls is verified on device.
enum CommonFollowingTag {
    static let presets: [(name: String, value: String)] = [
        ("有碼", "0:t:m::::"),
        ("無碼", "1:t:m::::"),
        ("歐美", "2:t:m::::"),
        ("巨乳", "0:t::17::"),
    ]

    /// Presets whose value is not already followed; nil when complete.
    static func missingPresets(in tags: [FollowingTag]) -> [(name: String, value: String)]? {
        let existing = Set(tags.compactMap { $0.value })
        let missing = presets.filter { !existing.contains($0.value) }
        return missing.isEmpty ? nil : missing
    }
}

/// 点进关注项：演员走详情，片单走 ListDetail，其它走 movies/tags filter_by。
struct FollowingTagDestination: View {
    let tag: FollowingTag

    var body: some View {
        if let actorID = tag.parsedActorID {
            ActorDetailView(actorID: actorID)
        } else if tag.name == "list", let listID = tag.value, !listID.isEmpty {
            ListDetailView(listID: listID, title: tag.displayName)
        } else if let filter = tag.moviesFilterBy {
            FollowingTagMoviesView(title: tag.displayName, filterBy: filter)
        } else {
            Text("無法打開此關注")
                .foregroundColor(.secondary)
                .navigationTitle(tag.displayName)
        }
    }
}

struct FollowingTagMoviesView: View {
    let title: String
    let filterBy: String
    @StateObject private var vm: MovieListViewModel

    init(title: String, filterBy: String) {
        self.title = title
        self.filterBy = filterBy
        _vm = StateObject(wrappedValue: MovieListViewModel { page, sort in
            try await JavDBSDK.shared.moviesByTag(
                filterBy: filterBy,
                type: nil,
                page: page,
                limit: 21,
                sortBy: sort.sortBy,
                orderBy: sort.orderBy
            )
        })
    }

    var body: some View {
        MovieGridView(title: title, viewModel: vm)
    }
}

struct ReviewMoviesView: View {
    let title: String
    let status: String
    @StateObject private var vm: MovieListViewModel

    init(title: String, status: String) {
        self.title = title
        self.status = status
        _vm = StateObject(wrappedValue: MovieListViewModel { page in
            try await JavDBSDK.shared.reviewMovies(status: status, page: page, limit: 24)
        })
    }

    var body: some View {
        MovieGridView(title: title, viewModel: vm)
    }
}
