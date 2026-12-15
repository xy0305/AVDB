//
//  AVDBApp.swift
//  AVDB
//
//  App 入口。官方 App 为浅色界面。
//

import AVFoundation
import SwiftUI
import KSPlayer
import UIKit
import Network
import CryptoKit

final class AVDBAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Build 280 追更提醒: BGAppRefreshTask must be registered before launch finishes.
        FollowBackgroundRefresh.register()
        return true
    }
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : KSOptions.supportedInterfaceOrientations
    }
}

@main
struct AVDBApp: App {
    @UIApplicationDelegateAdaptor(AVDBAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    // Audio is intentionally untouched at launch. Only a concrete player may own the session.

    init() { AICoverCloudRuntime.start() }   // 290: Wi‑Fi flag for 仅 Wi‑Fi 上传 + pre-290 cache migration (background)

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                    .environmentObject(appState)
                    .preferredColorScheme(.light)
                    .tint(Color(red: 0.12, green: 0.48, blue: 0.96))
                    .liquidGlassChrome()
                    .onChange(of: appState.currentUser?.id, initial: true) { _, accountID in
                        PlaybackHistoryStore.shared.activate(accountID: accountID)
                    }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active {
                            appState.restoreLogin()
                            FollowUpdateChecker.shared.foregroundCheck()
                            // Build 361: MCP server runs foreground-only.
                            MCPServerStore.shared.resumeIfEnabled()
                        }
                        if phase == .background {
                            MCPServerStore.shared.suspendForBackground()
                            if !FollowStore.shared.targets.isEmpty { FollowBackgroundRefresh.schedule() }
                        }
                    }
                // Build 356 (official 1.9.39 parity): privacy shield — while
                // the scene is not active the app-switcher snapshot must show
                // a blurred cover instead of the real screen.
                if scenePhase != .active {
                    PrivacyShieldView()
                        .transition(.identity)
                }
            }
            .onAppear { ScreenAwakeSettings.shared.apply() }
        }
    }
}

/// Build 356: full-screen cover shown whenever the scene leaves the
/// active phase, so the recent-apps snapshot is blurred out.
struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("AVDB")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Cached identity is UI data, never proof of server authentication.
@MainActor
final class AppState: ObservableObject {
    enum SessionStatus { case signedOut, restoring, cached, validated, unavailable, needsReauth }
    @Published var isLoggedIn = false
    @Published var currentUser: User?
    @Published private(set) var sessionStatus: SessionStatus = .signedOut
    private(set) var restoreTask: Task<Void, Never>?
    private var revalidation: (token: String, task: Task<Void, Never>)?
    private var epoch = UUID()
    private var activeToken: String?
    private var monitor: NWPathMonitor?
    private let defaults: UserDefaults
    private let readToken: () -> String?
    private let fetchProfile: () async throws -> User
    private let pause: (UInt64) async throws -> Void

    init(defaults: UserDefaults = .standard,
         readToken: @escaping () -> String? = { APIClient.shared.token },
         fetchProfile: @escaping () async throws -> User = { try await JavDBSDK.shared.profile() },
         pause: @escaping (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
         observeNetwork: Bool = true) {
        self.defaults = defaults
        self.readToken = readToken
        self.fetchProfile = fetchProfile
        self.pause = pause
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--poster-navigation-fixture") { return }
        #endif
        restoreLogin()
        if observeNetwork {
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                guard path.status == .satisfied else { return }
                Task { @MainActor [weak self] in self?.resumeValidation() }
            }
            monitor.start(queue: DispatchQueue(label: "avdb.session.network"))
            self.monitor = monitor
        }
    }

    deinit { monitor?.cancel(); restoreTask?.cancel(); revalidation?.task.cancel() }

    private func key(_ token: String) -> String {
        "avdb.profile.v1." + SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func save(_ user: User, token: String) {
        // Whitelist only fields rendered by the native account page. No email,
        // password, token, avatar URL (which could contain credentials), or bio.
        var value: [String: Any] = ["id": user.id]
        value["username"] = user.username
        value["is_vip"] = user.isVip
        value["want_watch_count"] = user.wantWatchCount
        value["watched_count"] = user.watchedCount
        if let data = try? JSONSerialization.data(withJSONObject: value) {
            defaults.set(data, forKey: key(token))
        }
    }

    func acceptLogin(_ user: User) {
        restoreTask?.cancel(); restoreTask = nil; epoch = UUID()
        activeToken = readToken()
        guard let token = activeToken, !token.isEmpty else { return }
        save(user, token: token)
        currentUser = user; isLoggedIn = true; sessionStatus = .validated
    }

    func logout() {
        if let token = activeToken ?? readToken() { defaults.removeObject(forKey: key(token)) }
        restoreTask?.cancel(); restoreTask = nil; epoch = UUID(); activeToken = nil
        currentUser = nil; isLoggedIn = false; sessionStatus = .signedOut
        JavDBSDK.shared.logout()
    }

    /// Same-person credential rejection: keep the stored token, drop the cached
    /// profile presentation, and do not automatically retry the dead token.
    /// Does not call logout() or setToken(nil), and is not an identity change.
    func markNeedsReauth() {
        guard let token = (activeToken ?? readToken()).flatMap({ $0.isEmpty ? nil : $0 }) else { return }
        restoreTask?.cancel(); restoreTask = nil
        defaults.removeObject(forKey: key(token))
        currentUser = nil
        isLoggedIn = false
        sessionStatus = .needsReauth
    }

    /// Build 340: a business endpoint's auth-class error is not proof the
    /// credential is dead — that is the Build 327 principle, and since 335
    /// the detail page's token-carrying endpoints can draw an auth-class
    /// reply for one account while its credential is perfectly valid. The
    /// detail page therefore no longer marks the session rejected itself;
    /// it asks for this single check and the profile endpoint arbitrates:
    /// one attempt, no retry burst, and only an authentication failure of
    /// the profile check marks the session needsReauth. Any other error
    /// (network, 5xx, decode) leaves the session exactly as it was.
    /// No-ops when there is no stored token, when the session is already
    /// marked needsReauth (327 leaves recovery to manual re-login / cold
    /// launch), or when a check for the same token is already in flight.
    func revalidateCredential() {
        guard let token = (activeToken ?? readToken()).flatMap({ $0.isEmpty ? nil : $0 }) else { return }
        guard sessionStatus != .needsReauth else { return }
        if let inFlight = revalidation, inFlight.token == token { return }
        let generation = epoch
        let task = Task { [weak self] in
            guard let self else { return }
            defer { if self.revalidation?.token == token { self.revalidation = nil } }
            do {
                let user = try await self.fetchProfile()
                guard !Task.isCancelled, self.epoch == generation, self.readToken() == token else { return }
                self.save(user, token: token)
                self.currentUser = user; self.isLoggedIn = true; self.sessionStatus = .validated
            } catch {
                guard !Task.isCancelled, self.epoch == generation, self.readToken() == token else { return }
                if JavDBError.isAuthenticationFailure(error) {
                    self.markNeedsReauth()
                }
            }
        }
        revalidation = (token: token, task: task)
    }

    func restoreLogin() {
        let token = readToken().flatMap { $0.isEmpty ? nil : $0 }
        if token != activeToken {
            restoreTask?.cancel(); restoreTask = nil; epoch = UUID()
            activeToken = token; currentUser = nil
            if let token, let data = defaults.data(forKey: key(token)) {
                currentUser = try? JSONDecoder().decode(User.self, from: data)
            }
            sessionStatus = currentUser == nil ? .restoring : .cached
        }
        guard token != nil else {
            currentUser = nil; isLoggedIn = false; sessionStatus = .signedOut; return
        }
        isLoggedIn = sessionStatus != .needsReauth
        resumeValidation()
    }

    func resumeValidation() {
        guard readToken() == activeToken else { restoreLogin(); return }
        guard let token = activeToken, restoreTask == nil,
              sessionStatus != .needsReauth else { return }
        let generation = epoch
        restoreTask = Task { [weak self] in
            guard let self else { return }
            defer { if self.epoch == generation { self.restoreTask = nil } }
            // One bounded burst; a new foreground/network recovery starts another.
            for attempt in 0..<4 {
                do {
                    if attempt > 0 { try await self.pause(UInt64([2, 5, 15][attempt - 1]) * 1_000_000_000) }
                    try Task.checkCancellation()
                    let user = try await self.fetchProfile()
                    guard !Task.isCancelled, self.epoch == generation, self.readToken() == token else { return }
                    self.save(user, token: token)
                    self.currentUser = user; self.isLoggedIn = true; self.sessionStatus = .validated
                    return
                } catch {
                    guard !Task.isCancelled, self.epoch == generation, self.readToken() == token else { return }
                    if case JavDBError.httpError(401, _) = error {
                        self.defaults.removeObject(forKey: self.key(token))
                        self.currentUser = nil; self.isLoggedIn = false; self.sessionStatus = .needsReauth
                        // Retain the credential under the existing explicit-logout policy,
                        // but never present it as valid or retry a known 401 automatically.
                        return
                    }
                    self.sessionStatus = self.currentUser == nil ? .unavailable : .cached
                }
            }
        }
    }
}
