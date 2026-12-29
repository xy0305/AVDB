//
//  Official1947Views.swift
//  AVDB
//
//  Build 381 (official 1.9.47): 磁鏈提交 / 我的磁鏈提交 / 求LTX破解。
//  Endpoints and copy follow the official 1.9.47 strings; payload shapes
//  are not login-verified, so failures surface as-is instead of faking
//  success (see JavDBSDK's Build 381 section).
//

import SwiftUI
import UIKit

// MARK: - 磁鏈提交

/// 提交磁鏈表單（官方 magnet_submit_name/size/files/link/unit inputs）。
/// 審核通過後出現在影片磁鏈列表；待審核可撤回，撤回不退當日額度。
struct MagnetSubmitSheet: View {
    let movie: Movie
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var link = ""
    @State private var size = ""
    @State private var unit = "GB"
    @State private var files = ""
    @State private var isSending = false
    @State private var message: String?
    @State private var sent = false

    private var linkValid: Bool {
        let raw = link.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw.hasPrefix("magnet:?") || raw.hasPrefix("ed2k://")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(movie.displayNumber)
                        .font(.headline)
                    Text(movie.displayTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Section("磁鏈") {
                    TextField("名稱", text: $name)
                        .accessibilityIdentifier("magnet-submit-name")
                    TextField("magnet / ed2k 連結", text: $link, axis: .vertical)
                        .lineLimit(2...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("magnet-submit-link")
                    if !link.isEmpty && !linkValid {
                        Text("連結格式不正確，請貼上 magnet 或 ed2k 連結")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    HStack {
                        TextField("大小", text: $size)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("magnet-submit-size")
                        Picker("單位", selection: $unit) {
                            Text("MB").tag("MB")
                            Text("GB").tag("GB")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 120)
                        .accessibilityIdentifier("magnet-submit-unit")
                    }
                    TextField("文件數", text: $files)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("magnet-submit-files")
                }
                Section {
                    Text("審核通過後將出現在影片磁鏈列表。待審核的提交可撤回，撤回不退當日額度。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let message {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(sent ? Color.green : Color.red)
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Text(sent ? "已提交" : "提交磁鏈")
                            if isSending { ProgressView().controlSize(.small) }
                        }
                    }
                    .disabled(isSending || sent || !linkValid)
                    .accessibilityIdentifier("magnet-submit-confirm")
                }
            }
            .navigationTitle("提交磁鏈")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func submit() async {
        guard !isSending, linkValid else { return }
        isSending = true
        defer { isSending = false }
        let trimmedSize = size.trimmingCharacters(in: .whitespaces)
        do {
            _ = try await JavDBSDK.shared.submitMagnet(
                movieID: movie.id,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                link: link.trimmingCharacters(in: .whitespacesAndNewlines),
                size: trimmedSize.isEmpty ? "" : trimmedSize + unit,
                filesCount: files.trimmingCharacters(in: .whitespaces))
            sent = true
            message = "已提交，等待審核。可在「我的-我的磁鏈提交」查看進度。"
            GlassHaptic.success()
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - 我的磁鏈提交

/// 「我的-我的磁鏈提交」：審核記錄，待審核可撤回（不退當日額度）。
struct MyMagnetSubmissionsView: View {
    @State private var items: [MagnetSubmission] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var withdrawTarget: MagnetSubmission?
    @State private var isWithdrawing = false
    @State private var resultMessage: String?

    var body: some View {
        List {
            if let loadError, items.isEmpty {
                Text(loadError).font(.caption).foregroundStyle(.red)
            }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(item.movie?.displayNumber ?? item.name ?? "磁鏈提交")
                            .font(.headline)
                            .lineLimit(1)
                        Spacer()
                        Text(item.statusTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusColor(item))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(statusColor(item).opacity(0.14), in: Capsule())
                    }
                    if let title = item.movie?.displayTitle, !title.isEmpty {
                        Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let name = item.name, !name.isEmpty, item.movie != nil {
                        Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    HStack(spacing: 10) {
                        if let size = item.sizeText, !size.isEmpty { Text(size) }
                        if let files = item.filesCount, files > 0 { Text("\(files) 個文件") }
                        if let created = item.createdAt, !created.isEmpty {
                            Text(String(created.prefix(16)))
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    if let note = item.reviewNote, !note.isEmpty {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                    }
                    if item.isPending {
                        Button(role: .destructive) {
                            withdrawTarget = item
                        } label: {
                            Text("撤回提交").font(.caption.weight(.semibold))
                        }
                        .disabled(isWithdrawing)
                        .accessibilityIdentifier("magnet-submission-withdraw")
                    }
                }
                .padding(.vertical, 3)
            }
            if isLoading { ProgressView() }
        }
        .navigationTitle("我的磁鏈提交")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassList()
        .overlay {
            if items.isEmpty && !isLoading && loadError == nil {
                ContentUnavailableView(
                    "暫無提交", systemImage: "link.badge.plus",
                    description: Text("在影片詳情頁的磁力鏈接區提交磁鏈，審核記錄會出現在這裡"))
            }
        }
        .confirmationDialog(
            "撤回這條提交？撤回後將刪除，且不退當日額度。",
            isPresented: Binding(
                get: { withdrawTarget != nil },
                set: { if !$0 { withdrawTarget = nil } }),
            titleVisibility: .visible
        ) {
            Button("撤回", role: .destructive) { Task { await withdraw() } }
            Button("取消", role: .cancel) { withdrawTarget = nil }
        }
        .alert("提示", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("確定", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func statusColor(_ item: MagnetSubmission) -> Color {
        switch item.statusTitle {
        case "已通過": return .green
        case "未通過": return .red
        case "已撤回": return .gray
        default: return .orange
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            items = try await JavDBSDK.shared.myMagnetSubmissions()
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func withdraw() async {
        guard let target = withdrawTarget, !isWithdrawing else { return }
        isWithdrawing = true
        defer { isWithdrawing = false; withdrawTarget = nil }
        do {
            _ = try await JavDBSDK.shared.withdrawMagnetSubmission(target.id)
            items.removeAll { $0.id == target.id }
            resultMessage = "已撤回提交（當日額度不退回）"
        } catch {
            resultMessage = "撤回失敗：\(error.localizedDescription)"
        }
    }
}

// MARK: - 求LTX破解

/// 「我的-求LTX破解」：顶部 VIP 红点提醒横幅 + 状态页签
/// （全部/破解可播/已有破解磁鏈/等待中，计数本地计算）+ 我的求破解
/// 清单；求破解榜（有碼 Top 60 按投票，LTX 破解上線後自動移除）
/// 从导航栏右侧入口进入。版式照官方 1.9.47 截图。
struct MyCrackRequestsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var tab = "mine"
    @State private var statusTab = "all"
    @State private var mine: [CrackRequestEntry] = []
    @State private var ranking: [CrackRequestEntry] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var removingIDs: Set<String> = []
    @State private var resultMessage: String?

    /// 状态分类口径：破解可播 = LTX 且可在线播放（isLTXCrack &&
    /// isPlayableOnline，同 playBadge 口径）；已有破解磁鏈 = 有 LTX
    /// 磁链但不可播；等待中 = 两者皆无（含无影片数据的条目）。
    private func category(of entry: CrackRequestEntry) -> String {
        guard let movie = entry.movie else { return "waiting" }
        if movie.isLTXCrack && movie.isPlayableOnline { return "playable" }
        if movie.hasLTXMagnetBadge { return "magnet" }
        return "waiting"
    }

    private var filteredMine: [CrackRequestEntry] {
        statusTab == "all" ? mine : mine.filter { category(of: $0) == statusTab }
    }

    private var shown: [CrackRequestEntry] { tab == "mine" ? filteredMine : ranking }

    private var statusTabs: [(key: String, title: String)] {
        [("all", "全部"), ("playable", "破解可播"),
         ("magnet", "已有破解磁鏈"), ("waiting", "等待中")]
    }

    private func count(for key: String) -> Int {
        key == "all" ? mine.count : mine.filter { category(of: $0) == key }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            if tab == "mine" {
                if appState.currentUser?.isVip != true {
                    vipBanner
                }
                statusTabRow
            }

            List {
                if let loadError, shown.isEmpty {
                    Text(loadError).font(.caption).foregroundStyle(.red)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, entry in
                    row(index: index, entry: entry)
                }
                if isLoading { ProgressView() }
                if tab == "ranking" {
                    Text("有碼 Top 60 按求破解投票排序，LTX 破解上線後自動移除。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .liquidGlassList()
            .overlay {
                if shown.isEmpty && !isLoading && loadError == nil {
                    emptyState
                }
            }
        }
        .navigationTitle("求LTX破解")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(tab == "mine" ? "求破解榜" : "我的求破解") {
                    tab = tab == "mine" ? "ranking" : "mine"
                }
                .accessibilityIdentifier("crack-requests-ranking-toggle")
            }
        }
        .alert("提示", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("確定", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
        .task { await load() }
        .onChange(of: tab) { _, _ in Task { await load() } }
        .refreshable { await load() }
    }

    /// 官方横幅：非 VIP 显示，开通后（is_vip）隐藏。
    private var vipBanner: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("不想天天手動回來翻進度？")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("開通 VIP 開啟站內紅點提醒，出 LTX 破解磁鏈或支援線上播放第一時間通知你。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            NavigationLink {
                PlansView()
            } label: {
                Text("開通 VIP 開啟提醒")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.blue, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("crack-requests-vip-banner")
        }
        .padding(16)
        .background(
            Color(red: 1.0, green: 0.965, blue: 0.89),
            in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var statusTabRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(statusTabs, id: \.key) { item in
                    Button {
                        statusTab = item.key
                    } label: {
                        Text("\(item.title) (\(count(for: item.key)))")
                            .font(.subheadline.weight(statusTab == item.key ? .semibold : .regular))
                            .foregroundStyle(statusTab == item.key ? Color.blue : Color.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                statusTab == item.key ? Color.blue.opacity(0.12) : Color.clear,
                                in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("crack-requests-status-\(item.key)")
                }
            }
            .padding(.horizontal, 16)
            // 胶囊高 = subheadline 行高约 20 + 上下 padding 16，内容与
            // 容器同高，不留纵向可滚空间（384 修页签行可上下拖）。
            .frame(height: 36)
        }
        .frame(height: 36)
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .padding(.vertical, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.secondary.opacity(0.08))
                    .frame(width: 150, height: 150)
                Circle()
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
                    .frame(width: 104, height: 104)
                Image(systemName: "tray")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.secondary)
            }
            Text(tab == "mine" ? "暫無求破解影片記錄" : "暫無排行")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("crack-requests-empty")
    }

    @ViewBuilder
    private func row(index: Int, entry: CrackRequestEntry) -> some View {
        HStack(spacing: 12) {
            if tab == "ranking" {
                Text("\(index + 1)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(index < 3 ? Color.orange : Color.secondary)
                    .frame(width: 32)
            }
            if let movie = entry.movie {
                NavigationLink {
                    MovieDetailView(movieID: movie.id)
                } label: {
                    HStack(spacing: 12) {
                        MoviePosterImage(movie: movie)
                            .frame(width: 44, height: 63)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(movie.displayNumber).font(.subheadline.weight(.semibold))
                            Text(movie.displayTitle)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            if let votes = entry.votes, votes > 0 {
                                Text("\(votes) 人求破解")
                                    .font(.caption2).foregroundStyle(.orange)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.id).font(.subheadline.weight(.semibold))
                    if let votes = entry.votes, votes > 0 {
                        Text("\(votes) 人求破解").font(.caption2).foregroundStyle(.orange)
                    }
                }
            }
            Spacer(minLength: 0)
            if tab == "mine" {
                Button(role: .destructive) {
                    Task { await remove(entry) }
                } label: {
                    if removingIDs.contains(entry.id) {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("取消").font(.caption.weight(.semibold))
                    }
                }
                .disabled(removingIDs.contains(entry.id))
                .accessibilityIdentifier("crack-request-remove")
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if tab == "mine" {
                mine = try await JavDBSDK.shared.myCrackRequests()
            } else {
                ranking = try await JavDBSDK.shared.crackRequestRanking()
            }
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func remove(_ entry: CrackRequestEntry) async {
        guard !removingIDs.contains(entry.id) else { return }
        removingIDs.insert(entry.id)
        defer { removingIDs.remove(entry.id) }
        do {
            _ = try await JavDBSDK.shared.batchRemoveCrackRequests(movieIDs: [entry.id])
            mine.removeAll { $0.id == entry.id }
        } catch {
            resultMessage = "取消失敗：\(error.localizedDescription)"
        }
    }
}

// MARK: - 想看破解版按鈕（詳情頁）

/// 詳情頁「想看破解版」：已含 LTX 磁鏈時顯示已上線；已求過顯示已求破解
/// （再點取消）；未求過點按提交。狀態先讀詳情 payload 的
/// movie_crack_request，未帶該欄位時以我的求破解清單兜底核對。
struct CrackRequestButton: View {
    let movie: Movie
    @State private var requested: Bool?
    @State private var isWorking = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                Task { await toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: movie.hasLTXMagnetBadge
                        ? "lock.open.fill"
                        : (requested == true ? "checkmark.circle.fill" : "lock.open"))
                        .font(.system(size: 14, weight: .semibold))
                    Text(movie.hasLTXMagnetBadge
                        ? "已有LTX破解"
                        : (requested == true ? "已求破解" : "想看破解版"))
                        .font(.system(size: 13, weight: .semibold))
                    if let count = movie.crackRequestsCount, count > 0, !movie.hasLTXMagnetBadge {
                        Text("\(count)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.18), in: Capsule())
                    }
                    if isWorking { ProgressView().controlSize(.small) }
                }
                .foregroundStyle(movie.hasLTXMagnetBadge ? Color.black : Color.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(Capsule())
                .background(
                    movie.hasLTXMagnetBadge ? JAVDBPalette.ltxGold.opacity(0.92) : Color.clear,
                    in: Capsule())
                .liquidGlass(interactive: false)
            }
            .buttonStyle(.plain)
            .pressableGlass(scale: 0.94)
            .disabled(isWorking || movie.hasLTXMagnetBadge)
            .accessibilityIdentifier("detail-crack-request")
            .accessibilityValue(requested == true ? "已求破解，再點取消" : "未求破解")
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: movie.id) { await loadState() }
    }

    private func loadState() async {
        if let known = movie.crackRequested {
            requested = known
            return
        }
        guard APIClient.shared.hasToken, !movie.hasLTXMagnetBadge else { return }
        if let mine = try? await JavDBSDK.shared.myCrackRequests(limit: 60) {
            requested = mine.contains { $0.id == movie.id }
        }
    }

    private func toggle() async {
        guard !isWorking, !movie.hasLTXMagnetBadge else { return }
        guard APIClient.shared.hasToken else {
            message = "請先登入後再求破解"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            if requested == true {
                _ = try await JavDBSDK.shared.batchRemoveCrackRequests(movieIDs: [movie.id])
                requested = false
                message = "已取消求破解"
            } else {
                _ = try await JavDBSDK.shared.requestCrack(movieID: movie.id)
                requested = true
                message = "已求破解，LTX 資源上線時會以站內通知提醒"
                GlassHaptic.success()
            }
        } catch {
            message = error.localizedDescription
        }
    }
}
