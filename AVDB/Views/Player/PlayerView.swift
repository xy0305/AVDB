//
//  PlayerView.swift
//  AVDB
//
//  KSPlayer SwiftUI render layer + AVDB-owned chrome and exclusive pan output.
//

import SwiftUI
import UIKit
import MediaPlayer
import AVFoundation
import KSPlayer

struct PlayerView: View {
    let movieID: String
    let sourceID: Int
    @StateObject private var vm: PlayerViewModel

    init(movieID: String, sourceID: Int) {
        self.movieID = movieID
        self.sourceID = sourceID
        _vm = StateObject(wrappedValue: PlayerViewModel(movieID: movieID, sourceID: sourceID))
    }

    var body: some View {
        Group {
            if let url = vm.streamURL {
                KSChromePlayer(
                    url: url,
                    title: vm.title,
                    subtitle: vm.currentQuality,
                    headers: vm.headers,
                    historyMovie: vm.historyMovie,
                    historySource: "JavDB",
                    // Catalog player: stable JavDB movie id (番号 arrives later with the detail request).
                    resumeKey: PlaybackResumeKey.make(number: movieID, source: "JavDB")
                )
            } else if vm.isLoading {
                ProgressView("加载播放源…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
            } else if let err = vm.errorMessage {
                ContentUnavailableView {
                    Label("无法播放", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(err)
                } actions: {
                    Button("重试") { Task { await vm.load() } }
                }
            }
        }
        .background(Color.black)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if vm.qualities.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(vm.qualities, id: \.self) { q in
                            Button(q) { vm.selectQuality(q) }
                        }
                    } label: {
                        Text(vm.currentQuality.isEmpty ? "清晰度" : vm.currentQuality)
                    }
                }
            }
        }
        .task { await vm.load(); await vm.loadHistoryMovie() }
    }
}

@MainActor
final class PlayerViewModel: ObservableObject {
    @Published var playData: PlayData?
    @Published private(set) var historyMovie: Movie?

    func loadHistoryMovie() async {
        let account = APIClient.shared.token
        let movie = try? await sdk.movieDetail(movieID)
        guard !Task.isCancelled, APIClient.shared.token == account, movie?.id == movieID else { return }
        historyMovie = movie
    }
    @Published var currentEpisodeIndex = 1
    @Published var currentQuality = ""
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var streamURL: URL?
    @Published var qualities: [String] = []

    let headers: [String: String] = [
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        "Referer": "https://javdb.com/",
    ]

    private let sdk = JavDBSDK.shared
    let movieID: String
    let sourceID: Int
    var title: String { "第\(currentEpisodeIndex)集" }

    init(movieID: String, sourceID: Int) {
        self.movieID = movieID
        self.sourceID = sourceID
    }

    var currentEpisode: PlayData.Episode? {
        playData?.movies?.first { $0.index == currentEpisodeIndex }
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            apply(try await sdk.moviePlay(movieID, sourceID: sourceID))
        } catch {
            if let data = try? await sdk.movieResumePlay(movieID, sourceID: sourceID),
               data.movies?.isEmpty == false {
                apply(data)
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func apply(_ data: PlayData) {
        playData = data
        if let first = data.movies?.first {
            currentEpisodeIndex = first.index
            let order = ["1080p", "720p", "480p", "360p"]
            qualities = order.filter { first.urls?[$0] != nil }
            if qualities.isEmpty { qualities = Array((first.urls ?? [:]).keys) }
            if let q = qualities.first { selectQuality(q) }
        }
    }

    func selectQuality(_ quality: String) {
        currentQuality = quality
        guard let url = currentEpisode?.urls?[quality]?.url, let u = URL(string: url) else { return }
        streamURL = u
    }
}

/// Build 387: position to restore after a failure-driven stream swap.
/// Pan115/ONE replace the player instance (.id(url)) on refresh/HLS
/// fallback, so the target must survive outside @State; keyed by
/// resumeKey/progressID and consumed by the next instance's applyResume.
final class FailureResumeBox: @unchecked Sendable {
    static let shared = FailureResumeBox()
    private let lock = NSLock()
    private var entries: [String: (position: Double, at: Date)] = [:]
    func save(_ key: String, position: Double) {
        lock.lock(); entries[key] = (position, Date()); lock.unlock()
    }
    func take(_ key: String) -> Double? {
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries.removeValue(forKey: key),
              Date().timeIntervalSince(entry.at) < 600 else { return nil }
        return entry.position
    }
}

/// 横屏铺满 + 进度条 + 左亮度右音量。
struct KSChromePlayer: View {
    let url: URL
    var title: String = ""
    var subtitle: String = ""
    var headers: [String: String] = [:]
    /// Online-session opt-in only. Nil leaves AVPlayerItem unconstrained, including 115 and catalog playback.
    var onlineQuality: OnlineQualityChoice? = nil
    var progressID: String? = nil
    var supportsFramePreview: Bool = true
    var onPlaybackFailure: (() -> Void)? = nil
    // A source child must not restore portrait while its owning playback route remains alive.
    var managesOrientation: Bool = true
    var onSelectSource: (() -> Void)? = nil
    var onSelectEpisode: (() -> Void)? = nil
    @State private var failureReported = false
    @State private var playbackDiagnostic: PlaybackDiagnostic?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var coordinator = KSVideoPlayer.Coordinator()
    @StateObject private var audio = PlaybackAudioLease()
    @StateObject private var lut = NativeLUTController()
    @StateObject private var seekPreview = SeekPreviewController()
    var publicSubtitleQuery: String = "" // Explicit public metadata only; never infer from URL/title/path.
    var onVideoMetrics: ((URL, PlaybackVideoMetrics?, Bool) -> Void)? = nil
    var historyMovie: Movie? = nil
    var historyArtwork: UIImage? = nil
    /// Display label for 「观看历史」 (JavDB / 115 / MissAV / 糖心…). Never a URL.
    var historySource: String? = nil
    /// Tangxin only: public page + poster so the history entry reopens its own detail.
    var historyPage: URL? = nil
    var historyPoster: URL? = nil
    /// Build 280 续播: 番号 + 来源 key (PlaybackResumeKey). Online session ids change, so the caller
    /// re-resolves the stream and the player seeks to the stored position once the new item is ready.
    var resumeKey: String? = nil
    /// 「从头播放」: ignore any stored position for this session (still records new progress).
    var startFromBeginning: Bool = false
    @State private var resumeHandledURL: URL?
    @State private var resumeToast: TimeInterval?
    @State private var resumeToastTask: Task<Void, Never>?
    @GestureState private var lutHold = false
    @State private var lutHoldConsumed = false
    @State private var historyGate = PlaybackHistoryStartGate()
    @State private var historyRecordedID: String?
    @State private var historyScope = PlaybackHistoryStore.shared.scope
    @State private var historyToken = APIClient.shared.token
    @State private var lastVideoMetrics: PlaybackVideoMetrics?
    @State private var metricsSettled = false
    @State private var qualityGeneration = 0
    @State private var appliedQuality: OnlineQualityChoice?
    @State private var observedResolution: CGSize = .zero
    @StateObject private var onlineSubtitles = OnlineSubtitleModel()
    @State private var showOnlineSubtitles = false
    @State private var editingSubtitlePosition = false
    @State private var adjustSubtitleAfterDismiss = false
    @State private var showLUT = false
    @State private var playbackActive = false
    @State private var isPlaying = false
    @State private var isBuffering = true
    @State private var hasStarted = false
    @State private var showChrome = true
    @State private var hideTask: Task<Void, Never>?
    @State private var tickTask: Task<Void, Never>?

    @State private var currentTime: TimeInterval = 0
    @State private var duration: TimeInterval = 0
    @State private var isSeeking = false
    @State private var seekValue: Double = 0

    @State private var overlay: OverlayKind?
    @State private var overlayValue: Double = 0
    @State private var adjustmentNotice: String?
    @State private var seekPending = false
    @State private var seekGeneration = 0
    /// Build 378: watchdog for a seek whose completion never arrives or reports finished == false.
    @State private var seekWatchdog: Task<Void, Never>?
    @State private var seekWatchdogRetried = false
    /// Build 385: post-seek buffering watchdog (seek finished but the
    /// engine spins without time advancing). Stage 0 = none, 1 = micro-seek
    /// retry used, 2 = handed to onPlaybackFailure.
    @State private var seekBufferWatchdog: Task<Void, Never>?
    @State private var seekRecoveryStage = 0
    /// Build 387: seek-window error tolerance. An .error while seekPending
    /// or within 10 s of the last seek gets one same-position retry before
    /// it is handed to onPlaybackFailure (115 refresh/HLS fallback).
    @State private var lastSeekAt: Date?
    @State private var lastSeekTarget: Double = 0
    @State private var seekErrorRetried = false
    @State private var horizontalDrag = false
    @State private var scrubStart: Double = 0
    @State private var skipHUD: SkipHUD?
    @State private var fillMode: FillMode = .fit
    /// Build 323 倍速: session choice, re-applied to a replaced item / reset player layer.
    @State private var playbackRate: Float = 1.0
    /// Build 323: measured network bytes/s (AVPlayerItem access log); nil = not measurable → hidden.
    @State private var downloadSpeed: Double?
    @State private var throughput = PlaybackThroughputSampler()

    private enum OverlayKind { case brightness, volume, seek }
    private enum FillMode: String, CaseIterable {
        case fit = "适应屏幕"
        case fill = "填满屏幕"
        case stretch = "拉伸填满"
    }
    private struct SkipHUD: Equatable {
        var forward: Bool
        var seconds: Int
    }

    private var playerOptions: KSOptions {
        KSOptions.logger = PlaybackPrivateLogger()
        let o = KSOptions()
        if !headers.isEmpty { o.appendHeader(headers) }
        if let ua = headers["User-Agent"] { o.userAgent = ua }
        if let referer = headers["Referer"] { o.referer = referer }
        KSOptions.isAutoPlay = true
        // Build 365 起播: second-open (first frame once ≥2 frames decoded,
        // FFmpeg path) + smaller forward buffer (default 3 s → 1.5 s; AVPlayer
        // path already sets automaticallyWaitsToMinimizeStalling=false).
        o.isSecondOpen = true
        o.preferredForwardBufferDuration = 1.5
        // Build 385: KSPlayer defaults are already isAccurateSeek=false
        // (keyframe seek, no zero-tolerance frame hunt on big 115 files)
        // and maxBufferDuration=30; pin both so a KSPlayer bump cannot
        // silently change seek behaviour. preferredForwardBufferDuration
        // stays 1.5: with isSecondOpen the seek playable threshold is
        // half of it, so raising it after a seek would delay first frame.
        o.isAccurateSeek = false
        o.maxBufferDuration = 30
        o.videoAdaptable = fillMode != .stretch
        o.canStartPictureInPictureAutomaticallyFromInline = false
        return o
    }

    var body: some View {
        GeometryReader { geo in
            videoArea(height: geo.size.height, width: geo.size.width, safeArea: geo.safeAreaInsets)
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .overlay(alignment: .top) {
            // Build 387: diagnostic only once failure is final (reported);
            // a transient seek-window error being retried shows no banner.
            if failureReported, let playbackDiagnostic {
                Text(playbackDiagnostic.display)
                    .font(.caption).foregroundStyle(.white)
                    .padding(10).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.top, 54).padding(.horizontal)
                    .accessibilityIdentifier("player.safe-diagnostic")
                    .allowsHitTesting(false)
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .statusBarHidden(true)
        .background { if managesOrientation { PlaybackOrientationHost().allowsHitTesting(false) } }
        .sheet(isPresented: $showOnlineSubtitles, onDismiss: {
            showChrome = true
            startTicker()
            scheduleHide()
            if adjustSubtitleAfterDismiss {
                adjustSubtitleAfterDismiss = false
                editingSubtitlePosition = true
                showChrome = false
                hideTask?.cancel()
            }
        }) { OnlineSubtitlePanel(model: onlineSubtitles, adjustPosition: {
            adjustSubtitleAfterDismiss = true
            showOnlineSubtitles = false
        }) }
        .onChange(of: showOnlineSubtitles) { _, presented in
            if presented { cancelPlayerDrag(); hideTask?.cancel(); showChrome = true }
        }
        .sheet(isPresented: $showLUT, onDismiss: {
            // Sheet dismissal is not a playback-route exit. Preserve item, LUT and orientation.
            lut.setPanelCovered(false)
            showChrome = true
            startTicker()
            scheduleHide()
        }) { NativeLUTPanel(model: lut) }
        .onChange(of: showLUT) { _, presented in
            lut.setPanelCovered(presented)
            if presented { cancelPlayerDrag(); hideTask?.cancel(); showChrome = true }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            configureSeekPreview()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--subtitle-controls-fixture"), !ProcessInfo.processInfo.arguments.contains("--subtitle-no-cue") {
                onlineSubtitles.cues = [.init(start: 0, end: 120, text: "中性字幕样式测试\n第二行保留完整文本")]
            }
            #endif
            guard !playbackActive else {
                showChrome = true
                startTicker()
                return
            }
            playbackActive = true
            coordinator.isMaskShow = false
            // Audio ownership starts in AudioOwnedKSVideoPlayer.makeUIView, before KSPlayer construction.
            wireCoordinator()
            startTicker()
            scheduleHide()
        }
        .onChange(of: progressID) { _, _ in onlineSubtitles.clear() }
        .onChange(of: publicSubtitleQuery) { _, _ in onlineSubtitles.clear() }
        .onChange(of: url) { _, _ in
            lut.detach()
            qualityGeneration += 1
            appliedQuality = nil
            observedResolution = .zero
            playbackDiagnostic = nil
            failureReported = false
            editingSubtitlePosition = false
            onlineSubtitles.clear()
            seekGeneration += 1
            seekPending = false
            seekWatchdog?.cancel()
            seekWatchdog = nil
            seekBufferWatchdog?.cancel()
            seekBufferWatchdog = nil
            seekRecoveryStage = 0
            lastSeekAt = nil
            seekErrorRetried = false
            throughput.reset()
            downloadSpeed = nil
            cancelPlayerDrag()
            configureSeekPreview()
        }
        .onChange(of: headers) { _, _ in
            cancelPlayerDrag()
            configureSeekPreview()
        }
        .onChange(of: supportsFramePreview) { _, _ in
            cancelPlayerDrag()
            configureSeekPreview()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            flushHistory(force: true)
        }
        .onDisappear {
            flushHistory(force: true)
            seekPreview.close()
            // UIKit full-screen/adaptive sheet presentations may disappear the presenter.
            // They must not tear down playback or force the whole app to portrait.
            guard !showLUT else { return }
            guard !showOnlineSubtitles else { return }
            // Visibility is not lifetime: background/PiP/covering presentations must keep playing.
            cancelPlayerDrag()
            hideTask?.cancel()
            tickTask?.cancel()
        }
    }

    private func configureSeekPreview() {
        seekPreview.configure(url: url, headers: headers, supported: supportsFramePreview)
    }

    private func stopPlayback() {
        onlineSubtitles.clear()
        seekPreview.close()
        playbackActive = false
        seekGeneration += 1
        seekPending = false
        seekWatchdog?.cancel()
        seekWatchdog = nil
        seekBufferWatchdog?.cancel()
        seekBufferWatchdog = nil
        cancelPlayerDrag()
        hideTask?.cancel()
        tickTask?.cancel()
        lut.detach()
        coordinator.playerLayer?.pause()
    }

    @ViewBuilder
    private func videoArea(height: CGFloat, width: CGFloat, safeArea: EdgeInsets) -> some View {
        ZStack {
            Color.black
            AudioOwnedKSVideoPlayer(player: coordinator, audio: audio, url: url, options: playerOptions, onStop: stopPlayback)
                .onAppear { applyFillMode() }
            NativeLUTOverlay(model: lut)
                .allowsHitTesting(false)
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                let clock = coordinator.playerLayer?.player.currentPlaybackTime ?? 0
                let text = OnlineSubtitleParser.display(onlineSubtitles.cues, at: clock, offset: onlineSubtitles.offset)
                SubtitlePresentationOverlay(text: text, safeArea: safeArea, editing: editingSubtitlePosition) {
                    editingSubtitlePosition = false
                    showChrome = true
                    scheduleHide()
                }
            }.zIndex(editingSubtitlePosition ? 30 : 20) // Captions remain white above the chrome scrim; normal mode is noninteractive.
            if showChrome {
                chromeOverlay.zIndex(10) // Controls are above the transparent gesture receiver.
                    .padding(.top, safeArea.top)
                    .padding(.leading, safeArea.leading)
                    .padding(.trailing, safeArea.trailing)
                    .padding(.bottom, safeArea.bottom)
            }
            // KSVideoPlayer renders only the underlying player view (no official pan).
            // This transparent sibling owns the only pan output; chrome stays above it.
            PlayerGestureLayer(
                excludedTop: safeArea.top + 80,
                excludedBottom: safeArea.bottom + 116,
                blocked: editingSubtitlePosition || showOnlineSubtitles || showLUT || seekPending || (isSeeking && !horizontalDrag),
                sourceID: url,
                onDoubleTap: { x, width in
                    AVDBDoubleTapPolicy.perform(x: x, width: width,
                        toggle: { toggleActualPlayback() }, seek: { skip(by: $0) })
                },
                onSingleTap: { toggleChrome() },
                onAdjustment: { side, value, notice in
                    hideTask?.cancel()
                    adjustmentNotice = notice
                    if let value {
                        overlay = side == .brightness ? .brightness : .volume
                        overlayValue = Double(value)
                    } else { overlay = nil }
                },
                onSeekChanged: { dx in handleHorizontalDrag(dx) },
                onEnded: { cancelled in
                    if horizontalDrag && !cancelled {
                        seek(to: seekValue)
                        currentTime = seekValue
                    }
                    cancelPlayerDrag()
                    if showChrome { scheduleHide() }
                }
            )
            if !hasStarted {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.15)
                    .allowsHitTesting(false)
            }
            if let resumeToast {
                // Only the capsule is hit-testable; the rest of the screen stays with the gesture layer.
                resumeToastView(resumeToast, safeArea: safeArea).zIndex(40)
            }
            if lut.holdingOriginal {
                Text("原图 · 松开恢复 LUT")
                    .font(.caption.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, safeArea.top + 70)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("player.lut.hold-original")
            }
            if let overlay {
                overlayHUD(overlay)
                    .allowsHitTesting(false)
            }
            if let adjustmentNotice {
                Text(adjustmentNotice)
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
                    .allowsHitTesting(false)
            }
            if let skipHUD {
                skipOverlay(skipHUD)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .contentShape(Rectangle())
    }

    private func cancelPlayerDrag() {
        seekPreview.cancel()
        isSeeking = false
        horizontalDrag = false
        overlay = nil
        adjustmentNotice = nil
    }

    private func handleHorizontalDrag(_ dx: CGFloat) {
        guard !seekPending, duration.isFinite, duration > 0 else { return }
        if !horizontalDrag {
            horizontalDrag = true
            isSeeking = true
            scrubStart = currentTime
            seekValue = currentTime
            showChromeForSeek()
        }
        // Build 356 (official 1.9.39 parity): non-linear drag mapping —
        // small drags fine-tune, large drags accelerate (SeekGestureCurve).
        seekValue = min(duration, max(0, scrubStart + SeekGestureCurve.seconds(forDragPoints: Double(dx), duration: duration)))
        overlayValue = seekValue
        seekPreview.request(time: seekValue, duration: duration)
        overlay = .seek
    }

    /// Read the engine now, not the asynchronously refreshed chrome state.
    private func toggleActualPlayback() {
        guard let layer = coordinator.playerLayer else { return }
        if layer.player.isPlaying {
            layer.pause()
        } else {
            audio.begin()
            layer.play()
        }
        if showChrome { scheduleHide() }
    }

    private func skip(by seconds: Double) {
        showChromeForSeek()
        let next = min(max(duration, 0), max(0, currentTime + seconds))
        seek(to: next)
        currentTime = next
        let forward = seconds > 0
        if skipHUD?.forward == forward {
            skipHUD?.seconds += Int(abs(seconds))
        } else {
            skipHUD = SkipHUD(forward: forward, seconds: Int(abs(seconds)))
        }
        hideTask?.cancel()
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            skipHUD = nil
            if showChrome { scheduleHide() }
        }
    }

    private func skipOverlay(_ hud: SkipHUD) -> some View {
        HStack {
            if hud.forward { Spacer() }
            VStack(spacing: 6) {
                Image(systemName: hud.forward ? "goforward.10" : "gobackward.10")
                    .font(.system(size: 28, weight: .semibold))
                Text("\(hud.seconds) 秒")
                    .font(.caption.monospacedDigit().weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(.black.opacity(0.45), in: Circle())
            .padding(.horizontal, 28)
            if !hud.forward { Spacer() }
        }
    }

    @ViewBuilder
    private func overlayHUD(_ kind: OverlayKind) -> some View {
        if kind == .seek {
            seekHUD
        } else {
            levelHUD(kind)
        }
    }

    private var seekHUD: some View {
        seekPreviewCard.frame(width: 192)
    }

    private var seekPreviewCard: some View {
        VStack(spacing: 4) {
            ZStack {
                Color.black.opacity(0.8)
                if let image = seekPreview.image {
                    Image(decorative: image, scale: 1)
                        .resizable().aspectRatio(contentMode: .fit)
                } else {
                    VStack(spacing: 5) {
                        if seekPreview.loading { ProgressView().tint(.white) }
                        Text(seekPreview.loading ? "正在提取画面…" : "此位置暂无预览")
                            .font(.caption2)
                    }
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            Text("\(formatTime(seekValue)) / \(formatTime(duration))")
                .font(.caption.monospacedDigit().weight(.semibold))
            Text("原始画面 · 不含 LUT")
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.65))
        }
        .foregroundStyle(.white)
        .padding(6)
        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("player.seek.preview")
        .allowsHitTesting(false)
    }

    private func levelHUD(_ kind: OverlayKind) -> some View {
        VStack(spacing: 10) {
            Image(systemName: kind == .brightness
                  ? (overlayValue > 0.5 ? "sun.max.fill" : "sun.min.fill")
                  : (overlayValue > 0.01 ? "speaker.wave.2.fill" : "speaker.slash.fill"))
                .font(.system(size: 22, weight: .semibold))
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 6, height: 90)
                .overlay(alignment: .bottom) {
                    Capsule()
                        .fill(Color.white)
                        .frame(height: 90 * overlayValue)
                }
                .clipShape(Capsule())
            Text("\(Int(overlayValue * 100))%")
                .font(.caption.monospacedDigit())
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Build 323 播放页样式: thin white line icons and plain white text over a light scrim — no capsules,
    /// glass or dark fills. Only AVDB's own functions are shown (no AirPlay/弹幕/next-episode placeholders).
    private var chromeOverlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .frame(width: 52, height: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
                .zIndex(20)

                Text(title.isEmpty ? "正在播放" : title)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 420, alignment: .leading)
                    .layoutPriority(1)

                Spacer(minLength: 8)

                Button {
                    if onlineSubtitles.query.isEmpty { onlineSubtitles.query = String(publicSubtitleQuery.prefix(200)) }
                    showOnlineSubtitles = true
                } label: {
                    Image(systemName: onlineSubtitles.cues.isEmpty ? "captions.bubble" : "captions.bubble.fill")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.white).frame(width: 48, height: 48)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .fixedSize().layoutPriority(2).zIndex(20)
                    .accessibilityLabel("在线字幕").accessibilityIdentifier("player.subtitle.settings")
                Button {
                    // A completed press-and-hold must not also open the panel on release.
                    if lutHoldConsumed { lutHoldConsumed = false } else { showLUT = true }
                } label: {
                    Image(systemName: "camera.filters")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        // LUT on: a small white dot under the line icon instead of a filled capsule.
                        .overlay(alignment: .bottom) {
                            if lut.enabled { Circle().fill(.white).frame(width: 4, height: 4).offset(y: 8) }
                        }
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .layoutPriority(2)
                .zIndex(20)
                .accessibilityLabel("LUT 调色设置")
                .accessibilityHint("轻点打开设置；按住临时查看原图，松开恢复")
                .accessibilityIdentifier("player.lut.settings")
                // Build 280 按住看原图: lives in the top chrome bar, which the UIKit gesture receiver excludes
                // (excludedTop), so it never competes with pan seek / brightness / volume / double tap.
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.35)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .updating($lutHold) { value, state, _ in
                            if case .second(true, _) = value { state = true }
                        }
                )
                .onChange(of: lutHold) { _, holding in
                    if holding {
                        lutHoldConsumed = true
                        hideTask?.cancel()
                        lut.holdOriginal(true)
                    } else {
                        lut.holdOriginal(false)
                        scheduleHide()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            lutHoldConsumed = false
                        }
                    }
                }
                Spacer(minLength: 8).frame(maxWidth: 16) // keep the three icons grouped at the right

                Menu {
                    if !AdaptiveLayout.isPad {
                    Button("横屏全屏") {
                        OrientationLock.set(.landscapeRight, keepLocked: true)
                    }
                    Button("竖屏播放") {
                        OrientationLock.set(.portrait, keepLocked: true)
                    }
                    }
                    Divider()
                    ForEach(FillMode.allCases, id: \.self) { mode in
                        Button {
                            fillMode = mode
                            applyFillMode()
                        } label: {
                            if fillMode == mode {
                                Label(mode.rawValue, systemImage: "checkmark")
                            } else {
                                Text(mode.rawValue)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("画面与方向")

                // Real network throughput only (AVPlayerItem access-log bytes); hidden when it cannot be measured.
                if let downloadSpeed {
                    Text(PlaybackThroughputSampler.display(downloadSpeed))
                        .font(.system(size: 13, weight: .regular).monospacedDigit())
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .lineLimit(1).fixedSize()
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("player.download.speed")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.leading, 12)

            // The UIKit single/double recognizers own the empty video area even with chrome visible.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)

            progressBar
                .padding(.horizontal, 28)

            HStack(spacing: 18) {
                Button {
                    if isPlaying {
                        coordinator.playerLayer?.pause()
                    } else {
                        audio.begin()
                        coordinator.playerLayer?.play()
                    }
                } label: {
                    Group {
                        if isBuffering {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 26, weight: .regular))
                                .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "暂停" : "播放")
                .accessibilityIdentifier("player.play.toggle")

                Spacer(minLength: 8)

                if onlineQuality != nil {
                    Text(onlineQualityStatus)
                        .font(.system(size: 13, weight: .regular)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .accessibilityIdentifier("player.online-quality-status")
                }
                if let onSelectSource {
                    Button(action: onSelectSource) {
                        chromeTextLabel(subtitle.isEmpty ? "播放源" : subtitle)
                            .frame(maxWidth: 180)
                    }.buttonStyle(.plain)
                        .accessibilityLabel("选择播放源")
                        .accessibilityIdentifier("player.source.settings")
                } else if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 15, weight: .regular)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
                if let onSelectEpisode {
                    Button(action: onSelectEpisode) {
                        chromeTextLabel("选集")
                    }.buttonStyle(.plain)
                        .accessibilityLabel("选择集数")
                        .accessibilityIdentifier("player.episode.settings")
                }

                Menu {
                    ForEach(Self.playbackRates, id: \.self) { rate in
                        Button {
                            selectPlaybackRate(rate)
                        } label: {
                            if playbackRate == rate {
                                Label(Self.rateTitle(rate), systemImage: "checkmark")
                            } else {
                                Text(Self.rateTitle(rate))
                            }
                        }
                    }
                } label: {
                    chromeTextLabel(playbackRate == 1 ? "倍速" : Self.rateTitle(playbackRate))
                }
                .accessibilityLabel("倍速：\(Self.rateTitle(playbackRate))")
                .accessibilityIdentifier("player.playback.rate")
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 10)
            .padding(.top, 2)
        }
        .background {
            LinearGradient(
                colors: [Color.black.opacity(0.45), .clear, .clear, Color.black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    /// Plain white text control label (1080P / 选集 / 倍速 style): no capsule, 48pt hit height.
    private func chromeTextLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
    }

    static let playbackRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    static func rateTitle(_ rate: Float) -> String {
        let tenths = Double(rate) * 10
        return String(format: tenths == tenths.rounded() ? "%.1fx" : "%.2fx", Double(rate))
    }

    /// 倍速: KSAVPlayer/KSMEPlayer `playbackRate` (AVPlayer only applies it while playing, so no paused autoplay).
    private func selectPlaybackRate(_ rate: Float) {
        playbackRate = rate
        applyPlaybackRate()
        scheduleHide()
    }

    /// Re-applied on readyToPlay and every tick, so a replaced item / reset layer in this session keeps the choice.
    private func applyPlaybackRate() {
        guard let player = coordinator.playerLayer?.player else { return }
        if player.playbackRate != playbackRate { player.playbackRate = playbackRate }
    }

    private var progressBar: some View {
        HStack(spacing: 12) {
            Text(formatTime(isSeeking ? seekValue : currentTime))
                .font(.system(size: 14, weight: .regular).monospacedDigit())
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                .lineLimit(1)
                .frame(minWidth: 44, alignment: .leading)
                .fixedSize()
            GeometryReader { geo in
                let shown = isSeeking ? seekValue : currentTime
                let fraction = duration > 0 ? CGFloat(min(1, max(0, shown / duration))) : 0
                // Thin drawn track (no glass/capsule wrapper, no large thumb). The real Slider sits on top,
                // nearly transparent, so drag editing, accessibility and UI tests keep the native control.
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.32)).frame(height: 3)
                    Capsule().fill(Color.white).frame(width: max(0, geo.size.width * fraction), height: 3)
                    Circle().fill(Color.white)
                        .frame(width: isSeeking ? 12 : 7, height: isSeeking ? 12 : 7)
                        .offset(x: min(max(0, geo.size.width * fraction - (isSeeking ? 6 : 3.5)), max(0, geo.size.width - (isSeeking ? 12 : 7))))
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .allowsHitTesting(false)
                Slider(
                    value: Binding(
                        get: { isSeeking ? seekValue : currentTime },
                        set: { newValue in
                            guard !seekPending, duration.isFinite, duration > 0 else { return }
                            showChromeForSeek()
                            isSeeking = true
                            seekValue = min(duration, max(0, newValue))
                            seekPreview.request(time: seekValue, duration: duration)
                        }
                    ),
                    in: 0...max(duration, 0.1)
                ) { editing in
                    if editing {
                        guard !seekPending, duration.isFinite, duration > 0 else { return }
                        showChromeForSeek()
                        if !isSeeking { seekValue = min(duration, max(0, currentTime)) }
                        isSeeking = true
                        seekPreview.request(time: seekValue, duration: duration)
                    } else if isSeeking && !horizontalDrag {
                        seek(to: seekValue)
                        currentTime = seekValue
                        isSeeking = false
                        seekPreview.cancel()
                        scheduleHide()
                    }
                }
                .disabled(seekPending || duration <= 0)
                .opacity(0.02)
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .tint(.white)
                .controlSize(.small)
                .accessibilityIdentifier("player.progress")
                // SwiftUI Slider only seeks via thumb drag; tap the track to jump (UISlider-style).
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { event in
                        tapSeekProgress(atX: event.location.x, width: geo.size.width)
                    }
                )
                .overlay {
                    GeometryReader { geometry in
                        if isSeeking && !horizontalDrag {
                            let cardWidth = min(192.0, max(0, geometry.size.width - 16))
                            let fraction = min(1, max(0, seekValue / max(duration, 0.1)))
                            let half = cardWidth / 2 + 8
                            seekPreviewCard
                                .frame(width: cardWidth)
                                .position(x: min(max(half, geometry.size.width * fraction), geometry.size.width - half), y: -82)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(height: 34)
            Text(formatTime(duration))
                .font(.system(size: 14, weight: .regular).monospacedDigit())
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                .lineLimit(1)
                .frame(minWidth: 44, alignment: .trailing)
                .fixedSize()
        }
    }

    /// Map a tap on the progress track to an absolute seek. Drag continues to use Slider editing.
    private func tapSeekProgress(atX x: CGFloat, width: CGFloat) {
        guard !seekPending, !horizontalDrag, duration.isFinite, duration > 0, width > 0 else { return }
        let fraction = min(1, max(0, Double(x / width)))
        let target = duration * fraction
        showChromeForSeek()
        seekValue = target
        seek(to: target)
        currentTime = target
        isSeeking = false
        seekPreview.cancel()
        scheduleHide()
    }

    private func applyFillMode() {
        lut.setLayoutCompatible(fillMode == .fit)
        guard let player = coordinator.playerLayer?.player else { return }
        switch fillMode {
        case .fit:
            player.contentMode = .scaleAspectFit
        case .fill:
            player.contentMode = .scaleAspectFill
        case .stretch:
            player.contentMode = .scaleToFill
        }
    }

    private func wireCoordinator() {
        coordinator.isMaskShow = false
        coordinator.onFinish = { layer, error in
            guard let error else { return }
            // Reduce synchronously; never move NSError/userInfo into UI state or logs.
            let safe = PlaybackDiagnostic.system(error, stage: .decode, url: url)
            Task { @MainActor in
                guard playbackActive, coordinator.playerLayer === layer else { return }
                playbackDiagnostic = safe
            }
        }
        coordinator.onStateChanged = { layer, state in
            Task { @MainActor in
                // Ignore stale completion from a source that has already been replaced.
                guard coordinator.playerLayer === layer else { return }
                if state.isPlaying { audio.begin() } // Includes system remote/PiP resume after completion.
                if state == .playedToTheEnd || state == .error {
                    guard layer.state == state else { return } // A newer source/retry already superseded this terminal event.
                    // Stop output without overwriting KSPlayerLayer's terminal state: play() must
                    // still see playedToTheEnd (seek to zero) / error (prepare retry).
                    layer.player.pause()
                    audio.end()
                }
                if state == .error, !failureReported {
                    // Build 387: dragging the progress bar can push the
                    // engine into .error on the 115 CDN link; retry the
                    // same position once instead of failing immediately
                    // (which flashed the "….net 播放失败" banner and lost
                    // the dragged position on refresh).
                    if inSeekErrorWindow, !seekErrorRetried {
                        seekErrorRetried = true
                        retrySeekAfterError()
                    } else {
                        reportPlaybackFailure()
                    }
                }
                if state.isPlaying || state == .readyToPlay {
                    // Recovery succeeded: no stale diagnostic banner.
                    playbackDiagnostic = nil
                }
                isPlaying = state.isPlaying
                if state == .paused { flushHistory(force: true) }
                if state == .playedToTheEnd { flushHistory(force: true, position: max(currentTime, duration)) }
                isBuffering = state == .buffering || state == .preparing
                if state.isPlaying || state == .readyToPlay || state == .paused {
                    if !hasStarted { PlaybackStartupLog.firstFrame() }
                    hasStarted = true
                }
                if state == .readyToPlay {
                    if resumeHandledURL != url {
                        resumeHandledURL = url
                        applyResume()
                    }
                    audio.begin()
                    coordinator.playerLayer?.play()
                    applyOnlineQuality()
                    applyFillMode()
                    applyPlaybackRate()
                    syncTime()
                }
            }
        }
    }

    /// Build 280: 番号+来源 position first, then the legacy per-item PlaybackProgressStore (115 / 糖心).
    /// Items watched beyond 95 % (or within the last 15 s) start from the beginning.
    private func applyResume() {
        // Build 387: failure-swap position wins over stored resume and
        // over startFromBeginning (the user dragged there this session).
        if let key = resumeKey ?? progressID,
           let pending = FailureResumeBox.shared.take(key), pending.isFinite, pending >= 1 {
            let engineDuration = coordinator.playerLayer?.player.duration ?? 0
            let start = engineDuration > 2 ? min(pending, engineDuration - 1) : pending
            seekGeneration += 1
            let token = seekGeneration
            seekPending = true
            lut.noteSeek()
            seekWatchdogRetried = false
            seekRecoveryStage = 0
            lastSeekAt = Date()
            lastSeekTarget = start
            seekErrorRetried = false
            issueSeek(time: start, autoPlay: true, token: token)
            armSeekWatchdog(time: start, autoPlay: true, token: token)
            currentTime = start
            seekValue = start
            return
        }
        var saved: (Double, Double)?
        if let resumeKey, let entry = PlaybackResumeStore.shared.entry(resumeKey, scope: historyScope) {
            saved = (entry.position, entry.length)
        } else if let progressID, let legacy = PlaybackProgressStore.progress(for: progressID) {
            saved = (legacy.time, legacy.duration)
        }
        let engineDuration = coordinator.playerLayer?.player.duration ?? 0
        guard let saved,
              let start = PlaybackResumePolicy.startPosition(position: saved.0, length: saved.1 > 1 ? saved.1 : engineDuration,
                                                             fromBeginning: startFromBeginning) else { return }
        seekGeneration += 1
        let token = seekGeneration
        seekPending = true
        lut.noteSeek()
        seekWatchdogRetried = false
        seekRecoveryStage = 0
        issueSeek(time: start, autoPlay: true, token: token)
        armSeekWatchdog(time: start, autoPlay: true, token: token)
        currentTime = start
        showResumeToast(start)
    }

    private func showResumeToast(_ position: TimeInterval) {
        resumeToastTask?.cancel()
        resumeToast = position
        resumeToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { resumeToast = nil }
        }
    }

    /// Toast 「从头」: seek to zero and remember it, so the next session also starts from the beginning.
    private func restartFromBeginning() {
        resumeToastTask?.cancel()
        withAnimation { resumeToast = nil }
        seek(to: 0)
        currentTime = 0
        if let resumeKey { PlaybackResumeStore.shared.save(resumeKey, position: 0, length: duration, scope: historyScope, force: true) }
    }

    /// Only after this item's resume decision and real start; never overwrite a stored point with the 0 s of a loading item.
    private func saveResume(force: Bool, position: TimeInterval? = nil) {
        guard let resumeKey, resumeHandledURL == url, hasStarted, !seekPending else { return }
        let value = position ?? currentTime
        guard value.isFinite, value >= 1 || force else { return }
        PlaybackResumeStore.shared.save(resumeKey, position: value, length: duration, scope: historyScope, force: force)
    }

    private func resumeToastView(_ position: TimeInterval, safeArea: EdgeInsets) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.circlepath")
                Text(PlaybackResumePolicy.toast(position))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                Button("从头") { restartFromBeginning() }
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(.white.opacity(0.22), in: Capsule())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("player.resume.restart")
            }
            .foregroundStyle(.white)
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 6)
            .background(.black.opacity(0.72), in: Capsule())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("player.resume.toast")
            .padding(.bottom, safeArea.bottom + 128)
        }
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }

    private func startTicker() {
        tickTask?.cancel()
        tickTask = Task { @MainActor in
            let start = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                syncTime()
                if let movie = historyMovie, APIClient.shared.token == historyToken,
                   historyGate.sample(time: currentTime, playing: coordinator.playerLayer?.player.isPlaying == true,
                                      seeking: isSeeking || seekPending, failed: failureReported) {
                    PlaybackHistoryStore.shared.record(movie, artwork: historyArtwork, scope: historyScope,
                                                       source: historySource, page: historyPage, poster: historyPoster)
                    historyRecordedID = movie.id
                }
                applyOnlineQuality()
                applyPlaybackRate()
                sampleThroughput()
                publishVideoMetrics(timedOut: Date().timeIntervalSince(start) > 30)
                if !hasStarted, !failureReported, Date().timeIntervalSince(start) > 30, onPlaybackFailure != nil {
                    reportPlaybackFailure()
                }
                lut.tick(coordinator.playerLayer?.player as? KSAVPlayer)
            }
        }
    }

    @MainActor
    private func applyOnlineQuality() {
        guard let choice = onlineQuality, let av = coordinator.playerLayer?.player as? KSAVPlayer,
              let item = av.player.currentItem else { return }
        let generation = qualityGeneration
        let applied = OnlineQualitySession.apply(peakBitRate: choice.peakBitRate, maximumResolution: choice.maximumResolution, label: choice.label, generation: generation, to: item)
        guard generation == qualityGeneration else { return }
        appliedQuality = choice
        _ = applied
        let presented = item.presentationSize
        if presented.width > 1, presented.height > 1 { observedResolution = presented }
    }

    /// Real downloaded bytes from the AVPlayerItem access log, sampled over time. Never the encoded/indicated bitrate.
    /// KSMEPlayer (FFmpeg) exposes no byte counter, so the label stays hidden there.
    @MainActor
    private func sampleThroughput() {
        let item = (coordinator.playerLayer?.player as? KSAVPlayer)?.player.currentItem
        let total = item.flatMap { PlaybackThroughputSampler.transferredBytes($0) }
        throughput.sample(totalBytes: total, at: ProcessInfo.processInfo.systemUptime)
        if downloadSpeed != throughput.bytesPerSecond { downloadSpeed = throughput.bytesPerSecond }
    }

    var onlineQualityStatus: String {
        OnlinePlaybackQualityStatus.display(mode: (appliedQuality ?? onlineQuality)?.mode.rawValue ?? "automatic", label: (appliedQuality ?? onlineQuality)?.label ?? "自动", cap: (appliedQuality ?? onlineQuality)?.maximumResolution, observed: observedResolution)
    }

    @MainActor
    private func publishVideoMetrics(timedOut: Bool) {
        guard onVideoMetrics != nil, playbackActive else { return }
        var value: PlaybackVideoMetrics?
        if let engine = coordinator.playerLayer?.player {
            if let av = engine as? KSAVPlayer {
                // Public KSAVPlayer.player is AVQueuePlayer. Unlike KS naturalSize
                // (loaded asset track), presentationSize follows the playing HLS rendition.
                let size = av.player.currentItem?.presentationSize ?? .zero
                value = PlaybackVideoMetrics(width: Double(size.width), height: Double(size.height), evidence: .presentation)
            } else {
                // KSMEPlayer exposes selected-track naturalSize, not per-frame evidence.
                let size = engine.naturalSize
                value = PlaybackVideoMetrics(width: Double(size.width), height: Double(size.height), evidence: .track)
            }
        }
        let settled = hasStarted || timedOut || failureReported
        guard value != lastVideoMetrics || settled != metricsSettled else { return }
        lastVideoMetrics = value
        metricsSettled = settled
        onVideoMetrics?(url, value, settled)
    }

    private func syncTime() {
        guard !isSeeking, !seekPending, let layer = coordinator.playerLayer else { return }
        currentTime = layer.player.currentPlaybackTime
        let d = layer.player.duration
        if d.isFinite, d > 0 { duration = d }
        if let progressID {
            PlaybackProgressStore.save(movieID: progressID, time: currentTime, duration: duration)
        }
        saveResume(force: false)
        flushHistory(force: false)
    }

    /// 观看历史 resume point. Only after the start gate recorded this session; ticks write every ≥10 s,
    /// pause / end / exit / background force a write.
    private func flushHistory(force: Bool, position: TimeInterval? = nil) {
        if force { saveResume(force: true, position: position) }
        guard let id = historyRecordedID, APIClient.shared.token == historyToken else { return }
        PlaybackHistoryStore.shared.updateProgress(id, position: position ?? currentTime, duration: duration,
                                                   scope: historyScope, force: force)
    }

    private func seek(to time: TimeInterval) {
        guard let layer = coordinator.playerLayer, time.isFinite else { return }
        // Build 385: scrub preview extraction shares the 115 CDN link;
        // stop it on every seek path (slider, tap, horizontal drag, skip)
        // so it cannot compete with the seek's own range requests.
        seekPreview.cancel()
        showChromeForSeek()
        lastSeekAt = Date()
        lastSeekTarget = time
        seekErrorRetried = false
        seekRecoveryStage = 0
        seekBufferWatchdog?.cancel()
        seekBufferWatchdog = nil
        seekGeneration += 1
        let token = seekGeneration
        seekPending = true
        // 295: hide Metal LUT immediately so AVPlayerLayer shows during rebuffer.
        lut.noteSeek()
        if layer.options.isSeekedAutoPlay { audio.begin() }
        seekWatchdogRetried = false
        issueSeek(time: time, autoPlay: layer.options.isSeekedAutoPlay, token: token)
        armSeekWatchdog(time: time, autoPlay: layer.options.isSeekedAutoPlay, token: token)
    }

    /// Build 378: KSPlayer 2.3.4 sets the engine to .seeking and only leaves it when the seek
    /// completes with finished == true and autoPlay calls play(). Two cases leave playback paused
    /// in .seeking (or the UI locked by seekPending):
    /// 1. finished == false for the latest seek (not ready / not seekable yet, cancelled seek):
    ///    KSPlayerLayer does not call play(), and changeLoadState ignores .seeking.
    /// 2. KSMEPlayer (FFmpeg fallback) drops the seek without calling completion when its reader is
    ///    still .opened — possible right after readyToPlay, e.g. the resume seek on open.
    private func issueSeek(time: TimeInterval, autoPlay: Bool, token: Int) {
        guard let layer = coordinator.playerLayer else { seekPending = false; scheduleHide(); return }
        layer.seek(time: time, autoPlay: autoPlay) { finished in
            Task { @MainActor in
                guard seekGeneration == token else { return }
                if finished {
                    seekWatchdog?.cancel()
                    seekWatchdog = nil
                    seekPending = false
                    // Build 385: finished only means the seek landed; the
                    // engine can still spin in buffering forever (the 378
                    // watchdog is cancelled above). Watch for that.
                    if autoPlay { armSeekBufferWatchdog(time: time, token: token) }
                    // Build 386: seek landed; chrome hides 5 s from here.
                    scheduleHide()
                    return
                }
                // Latest seek did not finish. Retry once shortly (engine may not have been seekable),
                // otherwise release the UI and resume playback so the engine leaves .seeking.
                if !seekWatchdogRetried {
                    seekWatchdogRetried = true
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    guard seekGeneration == token, seekPending else { return }
                    issueSeek(time: time, autoPlay: autoPlay, token: token)
                    armSeekWatchdog(time: time, autoPlay: autoPlay, token: token)
                    return
                }
                recoverFromUnfinishedSeek(autoPlay: autoPlay, token: token)
            }
        }
    }

    private func armSeekWatchdog(time: TimeInterval, autoPlay: Bool, token: Int) {
        seekWatchdog?.cancel()
        seekWatchdog = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled, seekGeneration == token, seekPending else { return }
            if !seekWatchdogRetried {
                seekWatchdogRetried = true
                issueSeek(time: time, autoPlay: autoPlay, token: token)
                armSeekWatchdog(time: time, autoPlay: autoPlay, token: token)
                return
            }
            recoverFromUnfinishedSeek(autoPlay: autoPlay, token: token)
        }
    }

    private func recoverFromUnfinishedSeek(autoPlay: Bool, token: Int) {
        guard seekGeneration == token else { return }
        seekWatchdog?.cancel()
        seekWatchdog = nil
        seekPending = false
        scheduleHide()
        guard let layer = coordinator.playerLayer else { return }
        // Build 387: seek retry exhausted with the engine still errored:
        // hand over to refresh/HLS instead of sitting on a dead frame.
        if layer.state == .error, !failureReported {
            reportPlaybackFailure()
            return
        }
        // Only resume when the engine is not deliberately paused by the user and autoplay was wanted.
        if autoPlay, layer.state != .paused, layer.state != .playedToTheEnd, layer.state != .error {
            audio.begin()
            layer.play()
            armSeekBufferWatchdog(time: layer.player.currentPlaybackTime, token: token)
        }
        syncTime()
    }

    /// Build 385: after a seek lands, if ~8 s pass with the engine still
    /// buffering/preparing and playback time has not advanced past the
    /// target, recover once with a same-position micro-seek + play; if it
    /// sticks again, hand over to onPlaybackFailure (115 refresh/HLS
    /// fallback). Only inside the post-seek window: a user pause, an ended
    /// or errored engine, or time advancing (weak network making progress)
    /// all disarm it without consuming the recovery.
    private func armSeekBufferWatchdog(time: TimeInterval, token: Int) {
        seekBufferWatchdog?.cancel()
        seekBufferWatchdog = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, seekGeneration == token,
                  !seekPending, !isSeeking,
                  let layer = coordinator.playerLayer else { return }
            guard layer.state != .paused, layer.state != .playedToTheEnd,
                  layer.state != .error else { return }
            let now = layer.player.currentPlaybackTime
            let advanced = now.isFinite && now > time + 1
            guard !advanced, isBuffering || !layer.player.isPlaying else { return }
            if seekRecoveryStage == 0 {
                seekRecoveryStage = 1
                lastSeekAt = Date()
                lastSeekTarget = time
                seekPreview.cancel()
                audio.begin()
                seekPending = true
                seekWatchdogRetried = false
                issueSeek(time: time, autoPlay: true, token: token)
                armSeekWatchdog(time: time, autoPlay: true, token: token)
            } else if seekRecoveryStage == 1, !failureReported {
                seekRecoveryStage = 2
                showChromeForSeek()
                scheduleHide()
                reportPlaybackFailure()
            }
        }
    }

    /// Build 387: true while a seek is in flight or landed <10 s ago.
    private var inSeekErrorWindow: Bool {
        if seekPending || isSeeking { return true }
        guard let lastSeekAt else { return false }
        return Date().timeIntervalSince(lastSeekAt) < 10
    }

    /// Build 387: one same-position retry after a seek-window .error.
    /// play() on an errored KSPlayer layer re-prepares the item; the seek
    /// then lands at the dragged target instead of refreshing the link.
    private func retrySeekAfterError() {
        let target = max(lastSeekTarget, seekPending || isSeeking ? seekValue : currentTime)
        seekGeneration += 1
        let token = seekGeneration
        seekPending = true
        seekWatchdogRetried = false
        lastSeekAt = Date()
        lastSeekTarget = target
        showChromeForSeek()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard seekGeneration == token, playbackActive,
                  let layer = coordinator.playerLayer else { return }
            audio.begin()
            layer.play()
            issueSeek(time: target, autoPlay: true, token: token)
            armSeekWatchdog(time: target, autoPlay: true, token: token)
        }
    }

    /// Build 387: final failure handover. Persist the current target
    /// position first so the refreshed/HLS stream resumes where the user
    /// dragged to, not from the beginning or a stale resume point.
    private func reportPlaybackFailure() {
        guard !failureReported else { return }
        let target = seekPending || isSeeking ? seekValue
            : (inSeekErrorWindow ? max(currentTime, lastSeekTarget) : currentTime)
        if target.isFinite, target >= 1 {
            if let key = resumeKey ?? progressID {
                FailureResumeBox.shared.save(key, position: target)
            }
            if let resumeKey {
                PlaybackResumeStore.shared.save(resumeKey, position: target, length: duration,
                                                scope: historyScope, force: true)
            }
            if let progressID {
                PlaybackProgressStore.save(movieID: progressID, time: target, duration: duration)
            }
        }
        if playbackDiagnostic == nil {
            playbackDiagnostic = PlaybackDiagnostic(stage: .decode, category: .unknown,
                host: PlaybackDiagnostic.resourceHost(url))
        }
        failureReported = true
        onPlaybackFailure?()
    }

    private func formatTime(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "00:00" }
        let total = Int(t)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    private func toggleChrome() {
        hideTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) { showChrome.toggle() }
        if showChrome { scheduleHide() }
    }

    /// Build 386: any seek keeps the whole chrome (top bar, progress bar,
    /// buttons) visible from drag start until the seek lands; the 5 s
    /// auto-hide only counts from landing (see scheduleHide guard and the
    /// reschedule on seek completion/recovery).
    private func showChromeForSeek() {
        hideTask?.cancel()
        hideTask = nil
        if !showChrome {
            withAnimation(.easeInOut(duration: 0.2)) { showChrome = true }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            // Build 386: never hide mid-seek; restart the 5 s clock so the
            // chrome survives until the seek lands, then hides normally.
            if seekPending || isSeeking {
                scheduleHide()
                return
            }
            withAnimation { showChrome = false }
        }
    }
}

/// Build 323: network download speed from cumulative transferred bytes (delta bytes / delta time over a short window).
/// Build 356 (official 1.9.39: 「小幅滑動微調，大幅滑動快速跳轉」):
/// distance → seconds mapping for the horizontal seek drag. The first
/// `fineZonePoints` of travel move at `fineRate` seconds per point
/// (micro-adjust); beyond that the offset grows with an accelerating
/// curve whose full-travel value is a fixed share of the duration, so a
/// full-width swipe crosses most of any movie while a 10 pt nudge still
/// lands within a couple of seconds. Pure and side-effect free.
enum SeekGestureCurve {
    static let fineZonePoints = 30.0
    static let fineRate = 0.06
    /// Drag distance at which the accelerated share reaches its cap.
    static let fullTravelPoints = 420.0
    static let acceleratedShare = 0.85
    static let accelerationExponent = 1.6

    static func seconds(forDragPoints dx: Double, duration: Double) -> Double {
        guard duration.isFinite, duration > 0, dx != 0 else { return 0 }
        let travel = abs(dx)
        let fine = min(travel, fineZonePoints) * fineRate
        var accelerated = 0.0
        if travel > fineZonePoints {
            let t = min(1, (travel - fineZonePoints) / (fullTravelPoints - fineZonePoints))
            accelerated = pow(t, accelerationExponent) * duration * acceleratedShare
        }
        return (dx < 0 ? -1 : 1) * (fine + accelerated)
    }
}

struct PlaybackThroughputSampler: Equatable {
    private var lastBytes: Int64?
    private var lastTime: TimeInterval = 0
    private var window: [Sample] = []
    private(set) var bytesPerSecond: Double?
    private struct Sample: Equatable { var bytes: Int64; var seconds: Double }
    static let windowSeconds: Double = 2.0

    /// Sum of `numberOfBytesTransferred` over the item's access-log events; nil when there is no network log.
    static func transferredBytes(_ item: AVPlayerItem) -> Int64? {
        guard let events = item.accessLog()?.events, !events.isEmpty else { return nil }
        let total = events.reduce(Int64(0)) { $0 + max(0, $1.numberOfBytesTransferred) }
        return total > 0 ? total : nil
    }

    mutating func reset() {
        lastBytes = nil
        window.removeAll()
        bytesPerSecond = nil
    }

    mutating func sample(totalBytes: Int64?, at time: TimeInterval) {
        guard let totalBytes, totalBytes > 0 else { reset(); return }
        defer { lastBytes = totalBytes; lastTime = time }
        guard let previous = lastBytes, time > lastTime else { return }
        guard totalBytes >= previous else { window.removeAll(); bytesPerSecond = nil; return } // new item / log
        window.append(Sample(bytes: totalBytes - previous, seconds: time - lastTime))
        var seconds = window.reduce(0) { $0 + $1.seconds }
        while window.count > 1, seconds - window[0].seconds >= Self.windowSeconds {
            seconds -= window[0].seconds
            window.removeFirst()
        }
        let bytes = window.reduce(Int64(0)) { $0 + $1.bytes }
        bytesPerSecond = seconds > 0 ? Double(bytes) / seconds : nil
    }

    static func display(_ bytesPerSecond: Double) -> String {
        let mb = 1024.0 * 1024.0
        if bytesPerSecond >= mb { return String(format: "%.1f MB/s", bytesPerSecond / mb) }
        return String(format: "%.0f KB/s", max(0, bytesPerSecond) / 1024.0)
    }
}

/// Route lifetime, not source-item or sheet visibility, owns orientation.
struct PlaybackOrientationHost: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        var entered = false
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !entered else { return }
            entered = true
            OrientationLock.set(.landscapeRight, keepLocked: true)
        }
    }
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        if controller.entered { OrientationLock.set(.portrait, keepLocked: true) }
    }
}

@MainActor
enum OrientationLock {
    private static var generation = 0
    static func set(_ mask: UIInterfaceOrientationMask, keepLocked: Bool = false) {
        guard UIDevice.current.userInterfaceIdiom != .pad else { return }
        generation += 1
        let token = generation
        let target: UIInterfaceOrientationMask = UIDevice.current.userInterfaceIdiom == .pad && mask == .portrait ? .all : mask
        KSOptions.supportedInterfaceOrientations = target
        request(target, token: token, attempt: 0)
    }
    private static func request(_ mask: UIInterfaceOrientationMask, token: Int, attempt: Int) {
        guard token == generation else { return }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var host = root
        while let presented = host.presentedViewController, !presented.isBeingDismissed { host = presented }
        // Refresh the entire presentation chain: SwiftUI's presenting controller also votes.
        root.setNeedsUpdateOfSupportedInterfaceOrientations()
        host.setNeedsUpdateOfSupportedInterfaceOrientations()
        if let parent = host.parent { parent.setNeedsUpdateOfSupportedInterfaceOrientations() }
        if mask != .all, host.viewIfLoaded?.window != nil, !host.isBeingDismissed, !host.isBeingPresented {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
        // Presentation may still be animating on entry. Bounded retries are cancelled by exit.
        guard attempt < 5, !mask.contains(UIInterfaceOrientationMask(rawValue: 1 << scene.interfaceOrientation.rawValue)) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            request(mask, token: token, attempt: attempt + 1)
        }
    }
}

/// Best-effort public UIKit adapter, not an Apple-guaranteed system-volume API.
/// Keep the real MPVolumeView nonhidden, alpha 1, in this player's live scene.
private final class PlayerVolumeView: MPVolumeView {
    init() {
        super.init(frame: CGRect(x: -120, y: 0, width: 100, height: 44))
        showsRouteButton = false
        showsVolumeSlider = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout(); layoutIfNeeded()
    }
    private func slider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider { return slider }
        return view.subviews.lazy.compactMap { self.slider(in: $0) }.first
    }
    func submit(_ value: CGFloat) -> Bool {
        guard window != nil, !isHidden, alpha == 1 else { return false }
        setNeedsLayout(); layoutIfNeeded()
        guard let slider = slider(in: self), slider.window === window, slider.isEnabled else { return false }
        slider.setValue(Float(min(1, max(0, value))), animated: false)
        slider.sendActions(for: .valueChanged)
        return true // submitted request, not an independent hardware measurement
    }
}

struct PlayerGestureLayer: UIViewRepresentable {
    final class GestureView: UIView {
        fileprivate let volume = PlayerVolumeView()
        var cancelPan: (() -> Void)?
        var excludedTop: CGFloat = 80
        var excludedBottom: CGFloat = 116
        var blocked = false
        private var previousBounds = CGRect.zero
        override init(frame: CGRect) {
            super.init(frame: frame)
            addSubview(volume) // mounted before the first touch; same UIWindowScene as player
            NotificationCenter.default.addObserver(self, selector: #selector(environmentChanged), name: UIDevice.orientationDidChangeNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(environmentChanged), name: UIApplication.willResignActiveNotification, object: nil)
        }
        @objc private func environmentChanged() { cancelPan?() }
        deinit { NotificationCenter.default.removeObserver(self) }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layoutSubviews() {
            super.layoutSubviews()
            if previousBounds != .zero, previousBounds != bounds { cancelPan?() }
            previousBounds = bounds
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { cancelPan?() }
        }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            guard bounds.contains(point) else { return false }
            return !blocked && point.y >= excludedTop && point.y <= bounds.height - excludedBottom
        }
    }
    var excludedTop: CGFloat
    var excludedBottom: CGFloat
    var blocked: Bool
    var sourceID: URL
    var onDoubleTap: (CGFloat, CGFloat) -> Void
    var onSingleTap: () -> Void
    var onAdjustment: (AVDBAdjustmentPan.Side, CGFloat?, String?) -> Void
    var onSeekChanged: (CGFloat) -> Void
    var onEnded: (Bool) -> Void

    func makeUIView(context: Context) -> GestureView {
        let view = GestureView()
        view.backgroundColor = .clear
        view.clipsToBounds = true
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.recognizer = pan
        view.cancelPan = { [weak coordinator = context.coordinator] in coordinator?.cancel() }
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = context.coordinator
        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTap(_:)))
        singleTap.require(toFail: doubleTap)
        singleTap.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        return view
    }
    func updateUIView(_ uiView: GestureView, context: Context) {
        let c = context.coordinator
        if sourceID != c.parent.sourceID || (blocked && !c.parent.blocked) { c.cancel() }
        c.parent = self
        uiView.excludedTop = excludedTop
        uiView.excludedBottom = excludedBottom
        uiView.blocked = blocked
    }
    static func dismantleUIView(_ uiView: GestureView, coordinator: Coordinator) {
        coordinator.cancel()
        uiView.cancelPan = nil
    }
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PlayerGestureLayer
        weak var recognizer: UIPanGestureRecognizer?
        var state = AVDBAdjustmentPan()
        var dragStart = CGPoint.zero
        init(parent: PlayerGestureLayer) { self.parent = parent }
        func cancel() {
            let active = state.active
            state.end()
            if active { parent.onEnded(true) }
            if let recognizer, recognizer.state == .began || recognizer.state == .changed {
                recognizer.isEnabled = false; recognizer.isEnabled = true
            }
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            !parent.blocked && gestureRecognizer.view?.window != nil
            // Do not test velocity/displacement here: UIKit does not retry a slow start.
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard !parent.blocked, let view = gestureRecognizer.view else { return false }
            var target = touch.view
            while let node = target {
                if node is UIControl { return false }
                if node === view { break }
                target = node.superview
            }
            let point = touch.location(in: view)
            guard point.y >= parent.excludedTop, point.y <= view.bounds.height - parent.excludedBottom else { return false }
            if gestureRecognizer === recognizer { dragStart = point } // original touchdown half
            return true
        }
        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view as? GestureView else { return }
            if gesture.state == .cancelled || gesture.state == .failed { cancel(); return }
            if gesture.state == .began {
                guard !parent.blocked else { cancel(); return }
                state.begin(origin: dragStart, size: view.bounds.size)
            }
            guard state.active else { return }
            guard !parent.blocked, state.size == view.bounds.size else { cancel(); return }
            let point = gesture.translation(in: view)
            if state.axis == nil {
                let initial = state.side == .brightness ? (view.window?.screen.brightness ?? UIScreen.main.brightness) : CGFloat(AVAudioSession.sharedInstance().outputVolume)
                _ = state.lock(translation: point, initial: initial)
            }
            if state.axis == .vertical {
                // Horizontal seek remains available in portrait; adjustments are landscape-only.
                guard view.bounds.width > view.bounds.height else { cancel(); return }
                if let value = state.update(translation: point, size: view.bounds.size) {
                    if state.side == .brightness {
                        guard let screen = view.window?.screen else { cancel(); return }
                        screen.brightness = value
                        parent.onAdjustment(.brightness, value, nil)
                    } else if view.volume.submit(value) {
                        parent.onAdjustment(.volume, value, nil)
                    } else {
                        parent.onAdjustment(.volume, nil, "当前音频路由无法调节音量，请使用硬件音量键")
                    }
                }
            } else if let dx = state.horizontal(translation: point, size: view.bounds.size) {
                parent.onSeekChanged(dx)
            }
            if gesture.state == .ended {
                state.end()
                parent.onEnded(false)
            }
        }
        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard !parent.blocked, let view = gesture.view else { return }
            let point = gesture.location(in: view)
            parent.onDoubleTap(point.x, view.bounds.width)
        }
        @objc func singleTap(_ gesture: UITapGestureRecognizer) { parent.onSingleTap() }
    }
}

// KSPlayer emits full request/errors to its logger. App diagnostics are typed;
// third-party free-text messages must not become our diagnostic log stream.
private struct PlaybackPrivateLogger: LogHandler {
    func log(level: LogLevel, message: CustomStringConvertible, file: String, function: String, line: UInt) {}
}
