//
//  LoginView.swift
//  AVDB
//
//  登录页。
//

import SwiftUI
import UIKit

struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var username = ""
    @State private var password = ""
    @State private var captchaText = ""
    @State private var captchaKey: String?
    @State private var captchaImage: UIImage?
    @State private var captchaExpiresAt: Date?
    @State private var isLoadingCaptcha = false
    @State private var captchaError: String?
    @State private var captchaGeneration = 0
    @State private var token = ""
    @State private var loginMethod: LoginMethod = .credentials
    @State private var isLoading = false
    @State private var errorMessage: String?

    enum LoginMethod {
        case credentials
        case token
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 1)
                                .frame(width: 88, height: 88)
                            Image(systemName: "person.crop.circle.fill.badge.checkmark")
                                .font(.system(size: 42, weight: .light))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 72, height: 72)
                                .liquidGlassCircle(tint: Color.accentColor.opacity(0.22))
                        }
                        Text("登录 AVDB")
                            .font(.title2.weight(.bold))
                        Text("同步关注、收藏与观看记录")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 18)
                    .staggerAppear(index: 0)

                    VStack(spacing: 14) {
                        Picker("登录方式", selection: $loginMethod) {
                            Text("账号密码").tag(LoginMethod.credentials)
                            Text("Token").tag(LoginMethod.token)
                        }
                        .pickerStyle(.segmented)

                        if loginMethod == .credentials {
                            VStack(spacing: 10) {
                                glassField("用户名", text: $username, secure: false)
                                glassField("密码", text: $password, secure: true)
                                glassField("验证码", text: $captchaText, secure: false, keyboard: .asciiCapable)
                                HStack(spacing: 12) {
                                    Button {
                                        GlassHaptic.tap()
                                        Task { await refreshCaptcha() }
                                    } label: {
                                        Group {
                                            if let captchaImage {
                                                Image(uiImage: captchaImage)
                                                    .resizable()
                                                    .scaledToFit()
                                            } else if isLoadingCaptcha {
                                                ProgressView()
                                            } else {
                                                Image(systemName: "photo")
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(width: 150, height: 52)
                                        .background(Color.white)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isLoadingCaptcha)
                                    .accessibilityLabel("验证码图片，点击刷新")

                                    Button {
                                        GlassHaptic.tap()
                                        Task { await refreshCaptcha() }
                                    } label: {
                                        Label("刷新", systemImage: "arrow.clockwise")
                                            .font(.subheadline)
                                    }
                                    .disabled(isLoadingCaptcha)

                                    Spacer()
                                }
                                if let captchaError {
                                    HStack(spacing: 8) {
                                        Text(captchaError)
                                            .font(.caption)
                                            .foregroundStyle(.red)
                                        Button("重试") {
                                            Task { await refreshCaptcha() }
                                        }
                                        .font(.caption.weight(.semibold))
                                        .disabled(isLoadingCaptcha)
                                        Spacer()
                                    }
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                glassField("粘贴 Token", text: $token, secure: false, multiline: true)
                                Text("从官方 App 或其他客户端获取登录 Token，格式通常为 Bearer eyJ... 或直接 eyJ...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            GlassHaptic.tap()
                            Task { await login() }
                        } label: {
                            if isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            } else {
                                Text("登录")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                        }
                        .avdbGlassButton(prominent: true)
                        .pressableGlass(scale: 0.97)
                        .disabled(isLoginDisabled || isLoading)

                        if let error = errorMessage {
                            ErrorBanner(message: error, retry: nil)
                        }
                    }
                    .padding(18)
                    .glassSurface(
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous),
                        tint: .blue,
                        tintStrength: 0.08,
                        elevation: 0.7
                    )
                    .staggerAppear(index: 1)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .background { LiquidGlassBackground() }
            .task {
                if captchaKey == nil || isCaptchaExpired {
                    await refreshCaptcha()
                }
            }
            .onChange(of: loginMethod) { _, newValue in
                if newValue == .credentials, captchaKey == nil || isCaptchaExpired {
                    Task { await refreshCaptcha() }
                }
            }
            .navigationTitle("登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func glassField(
        _ placeholder: String,
        text: Binding<String>,
        secure: Bool,
        multiline: Bool = false,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        Group {
            if secure {
                SecureField(placeholder, text: text)
            } else if multiline {
                TextField(placeholder, text: text, axis: .vertical)
                    .lineLimit(3...6)
            } else {
                TextField(placeholder, text: text)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(keyboard)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: multiline ? 88 : nil, alignment: .topLeading)
        .glassSurface(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            elevation: 0.35
        )
    }

    private var isCaptchaExpired: Bool {
        guard let captchaExpiresAt else { return true }
        return Date() >= captchaExpiresAt
    }

    private var isLoginDisabled: Bool {
        if loginMethod == .credentials {
            return username.isEmpty || password.isEmpty
                || captchaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || captchaKey == nil
        } else {
            return token.isEmpty
        }
    }

    /// 拉一张新验证码（旧 key 作废）。generation 防并发刷新时旧响应覆盖新图。
    private func refreshCaptcha() async {
        captchaGeneration += 1
        let generation = captchaGeneration
        isLoadingCaptcha = true
        captchaError = nil
        do {
            let captcha = try await JavDBSDK.shared.fetchCaptcha()
            guard generation == captchaGeneration else { return }
            guard let image = UIImage(data: captcha.imageData) else {
                throw JavDBError.decodeError("验证码图片无法解码")
            }
            captchaKey = captcha.key
            captchaImage = image
            captchaExpiresAt = Date().addingTimeInterval(TimeInterval(captcha.expiresIn))
            captchaText = ""
        } catch {
            guard generation == captchaGeneration else { return }
            captchaKey = nil
            captchaImage = nil
            captchaExpiresAt = nil
            captchaError = "验证码加载失败：\(error.localizedDescription)"
        }
        isLoadingCaptcha = false
    }

    private func login() async {
        let method = loginMethod
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if method == .credentials {
                guard let captchaKey, !isCaptchaExpired else {
                    errorMessage = "验证码已过期，请重新输入"
                    await refreshCaptcha()
                    return
                }
                let user = try await JavDBSDK.shared.login(
                    username: username,
                    password: password,
                    captcha: captchaText.trimmingCharacters(in: .whitespacesAndNewlines),
                    captchaKey: captchaKey
                )
                appState.acceptLogin(user)
            } else {
                // Token 登录
                var cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
                // 移除各种可能的前缀
                for prefix in ["AUTHORIZATION=Bearer ", "Bearer ", "AUTHORIZATION="] {
                    if cleanToken.hasPrefix(prefix) {
                        cleanToken = String(cleanToken.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                        break
                    }
                }
                JavDBSDK.shared.setToken(cleanToken)
                appState.restoreLogin()
                // AppState owns the sole validation task and token epoch.
                await appState.restoreTask?.value
                guard appState.sessionStatus == .validated else {
                    throw JavDBError.apiError(action: nil, message: appState.sessionStatus == .needsReauth
                        ? "服务器已拒绝凭证，请检查 Token"
                        : "暂时无法验证账户，系统会在网络恢复或回到前台后自动重试")
                }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            if method == .credentials {
                // 验证码一次性：登录失败（尤其 InvalidCaptcha）后换新图并清空输入。
                captchaText = ""
                await refreshCaptcha()
            }
        }
    }
}
