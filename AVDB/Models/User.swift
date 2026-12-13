//
//  User.swift
//  AVDB
//
//  用户、登录、会员、钱包等数据模型。
//

import Foundation

/// 用户模型
public struct User: Codable, Identifiable, Hashable {
    public let id: Int
    public let username: String?
    public let email: String?
    public let isVip: Bool?
    public let vipExpiredAt: String?
    public let avatarURL: String?
    public let wantWatchCount: Int?
    public let watchedCount: Int?
    public let promotionCode: String?
    public let promotionDays: Int?
    public let checkinDays: Int?
    public let lastCheckinAt: String?
    public let bio: String?
    public let gender: String?
    public let level: Int?

    enum CodingKeys: String, CodingKey {
        case id, username, email, bio, gender, level
        case isVip = "is_vip"
        case vipExpiredAt = "vip_expired_at"
        case avatarURL = "avatar_url"
        case wantWatchCount = "want_watch_count"
        case watchedCount = "watched_count"
        case promotionCode = "promotion_code"
        case promotionDays = "promotion_days"
        case checkinDays = "checkin_days"
        case lastCheckinAt = "last_checkin_at"
    }

    public var displayName: String {
        return username?.isEmpty == false ? username! : "用户\(id)"
    }
}

/// 登录响应 data
public struct SessionData: Codable {
    public let token: String?
    public let user: User?
    public let followingTags: [FollowingTag]?

    enum CodingKeys: String, CodingKey {
        case token, user
        case followingTags = "following_tags"
    }
}

/// 用户信息响应 data
public struct UserData: Codable {
    public let user: User?
    public let followingTags: [FollowingTag]?
    
    enum CodingKeys: String, CodingKey {
        case user
        case followingTags = "following_tags"
    }
}

/// 启动配置响应 data
public struct StartupData: Codable {
    public struct SplashAd: Codable {
        public struct AdInfo: Codable {
            public let id: Int?
            public let mediaType: String?
            public let mediaURL: String?
            public let linkURL: String?

            enum CodingKeys: String, CodingKey {
                case id
                case mediaType = "media_type"
                case mediaURL = "media_url"
                case linkURL = "link_url"
            }
        }
        public let enabled: Bool?
        public let overtime: Int?
        public let ad: AdInfo?

        public init(enabled: Bool? = nil, overtime: Int? = nil, ad: AdInfo? = nil) {
            self.enabled = enabled
            self.overtime = overtime
            self.ad = ad
        }
    }
    /// startup 的 settings 字典（实测 2026-12-13：键为全大写）。
    /// NOTICE 为公告正文（可含 HTML 链接），UPDATE_DESCRIPTION 为
    /// 官方版本更新说明全文，VERSION 形如 "1.9.44|1"。
    public struct Settings: Codable {
        public let updateDescription: String?
        public let notice: String?
        public let version: String?
        public let installationURL: String?
        public let testflightURL: String?
        public let agentGroup: String?

        public init(updateDescription: String? = nil, notice: String? = nil,
                    version: String? = nil, installationURL: String? = nil,
                    testflightURL: String? = nil, agentGroup: String? = nil) {
            self.updateDescription = updateDescription
            self.notice = notice
            self.version = version
            self.installationURL = installationURL
            self.testflightURL = testflightURL
            self.agentGroup = agentGroup
        }

        enum CodingKeys: String, CodingKey {
            case updateDescription = "UPDATE_DESCRIPTION"
            case notice = "NOTICE"
            case version = "VERSION"
            case installationURL = "INSTALLATION_URL"
            case testflightURL = "TESTFLIGHT_URL"
            case agentGroup = "AGENT_GROUP"
        }

        /// 单字段类型漂移不能拖垮整包，逐字段容错。
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            updateDescription = try? c.decode(String.self, forKey: .updateDescription)
            notice = try? c.decode(String.self, forKey: .notice)
            version = try? c.decode(String.self, forKey: .version)
            installationURL = try? c.decode(String.self, forKey: .installationURL)
            testflightURL = try? c.decode(String.self, forKey: .testflightURL)
            agentGroup = try? c.decode(String.self, forKey: .agentGroup)
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(updateDescription, forKey: .updateDescription)
            try c.encodeIfPresent(notice, forKey: .notice)
            try c.encodeIfPresent(version, forKey: .version)
            try c.encodeIfPresent(installationURL, forKey: .installationURL)
            try c.encodeIfPresent(testflightURL, forKey: .testflightURL)
            try c.encodeIfPresent(agentGroup, forKey: .agentGroup)
        }
    }
    public let splashAd: SplashAd?
    public let user: User?
    public let backupDomainsData: String?
    public let recentKeywords: [String]?
    public let recentMagnetKeywords: [String]?
    public let settings: Settings?

    public init(
        splashAd: SplashAd? = nil,
        user: User? = nil,
        backupDomainsData: String? = nil,
        recentKeywords: [String]? = nil,
        recentMagnetKeywords: [String]? = nil,
        settings: Settings? = nil
    ) {
        self.splashAd = splashAd
        self.user = user
        self.backupDomainsData = backupDomainsData
        self.recentKeywords = recentKeywords
        self.recentMagnetKeywords = recentMagnetKeywords
        self.settings = settings
    }

    enum CodingKeys: String, CodingKey {
        case user, settings
        case splashAd = "splash_ad"
        case backupDomainsData = "backup_domains_data"
        case recentKeywords = "recent_keywords"
        case recentMagnetKeywords = "recent_magnet_keywords"
    }

    /// startup 的 user 经常只有 promotion_code，没有 id；不能拖垮整包解码。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        splashAd = try? c.decode(SplashAd.self, forKey: .splashAd)
        user = try? c.decode(User.self, forKey: .user)
        backupDomainsData = try? c.decode(String.self, forKey: .backupDomainsData)
        recentKeywords = try? c.decode([String].self, forKey: .recentKeywords)
        recentMagnetKeywords = try? c.decode([String].self, forKey: .recentMagnetKeywords)
        settings = try? c.decode(Settings.self, forKey: .settings)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(splashAd, forKey: .splashAd)
        try c.encodeIfPresent(user, forKey: .user)
        try c.encodeIfPresent(backupDomainsData, forKey: .backupDomainsData)
        try c.encodeIfPresent(recentKeywords, forKey: .recentKeywords)
        try c.encodeIfPresent(recentMagnetKeywords, forKey: .recentMagnetKeywords)
        try c.encodeIfPresent(settings, forKey: .settings)
    }
}

/// 会员计划
public struct Plan: Codable, Identifiable {
    public let id: Int?
    public let name: String?
    public let title: String?
    public let price: Double?
    public let originalPrice: Double?
    public let days: Int?
    public let description: String?
    public let isActive: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, title, price, days, description
        case originalPrice = "original_price"
        case isActive = "is_active"
    }
}

/// 钱包
public struct Wallet: Codable {
    public let balance: Double?
    public let coin: Double?
    public let totalIncome: Double?
    public let pendingIncome: Double?

    public init(
        balance: Double? = nil,
        coin: Double? = nil,
        totalIncome: Double? = nil,
        pendingIncome: Double? = nil
    ) {
        self.balance = balance
        self.coin = coin
        self.totalIncome = totalIncome
        self.pendingIncome = pendingIncome
    }

    enum CodingKeys: String, CodingKey {
        case balance, coin
        case totalIncome = "total_income"
        case pendingIncome = "pending_income"
    }
}

/// 关注的标签
public struct FollowingTag: Codable, Identifiable {
    public let id: Int
    public let name: String?
    public let value: String?
    public var priority: Double?

    /// 列表展示名：官方 name 已是「字幕」「有碼,西村妮娜」；片单 name 固定为 list。
    public var displayName: String {
        if let name, name != "list", !name.isEmpty { return name }
        if name == "list", let value, !value.isEmpty { return "片單 \(value)" }
        return value ?? "關注"
    }

    public var typeText: String? {
        if name == "list" { return "清單" }
        guard let value else { return name }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count >= 2 {
            switch parts[1] {
            case "a": return "演員"
            case "t": return "標籤"
            case "m": return "片商"
            case "s": return "系列"
            case "d": return "導演"
            case "l": return "清單"
            case "c": return "番號"
            default: break
            }
        }
        return name
    }

    public var parsedActorID: String? {
        guard let value else { return nil }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[1] == "a" else { return nil }
        let id = String(parts[2])
        return id.isEmpty ? nil : id
    }

    public var moviesFilterBy: String? {
        if let value, value.contains(":") { return value }
        if name == "list", let value, !value.isEmpty { return "0:l:\(value):" }
        return nil
    }
}

/// 磁力列表（字符串字段版本，兼容列表返回）
public struct MagnetField: Codable {
    public let key: String?
    public let value: String?
}

/// Build 356: station notification from GET /api/v1/users/notifications.
/// Endpoint existence was verified live 2026-12-05 (anonymous calls get
/// JWTVerificationError, not 404 — the route exists and is login-gated),
/// but the payload shape needs a token, so decoding is fully flexible
/// and the screen is verified on device.
public struct UserNotification: Decodable, Identifiable, Hashable {
    public let id: String
    public let title: String?
    public let content: String?
    public let createdAt: String?
    public let isRead: Bool?

    enum CodingKeys: String, CodingKey {
        case id, title, content
        case createdAt = "created_at"
        case isRead = "is_read"
        case readAt = "read_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? UUID().uuidString
        title = try? c.decode(String.self, forKey: .title)
        content = try? c.decode(String.self, forKey: .content)
        createdAt = JSONFlex.string(c, .createdAt)
        if let flag = JSONFlex.bool(c, .isRead) {
            isRead = flag
        } else if c.contains(.readAt) {
            isRead = (try? c.decode(String.self, forKey: .readAt)) != nil
        } else {
            isRead = nil
        }
    }
}

/// Build 356: one entry of the user's own feedback history
/// (GET /api/v1/feedbacks — same live-verified existence as the
/// notifications endpoint; payload shape verified on device).
public struct FeedbackThread: Decodable, Identifiable, Hashable {
    public let id: String
    public let content: String?
    public let createdAt: String?
    public let status: String?
    public let replies: [FeedbackReply]?

    enum CodingKeys: String, CodingKey {
        case id, content, status, replies
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? UUID().uuidString
        content = try? c.decode(String.self, forKey: .content)
        createdAt = JSONFlex.string(c, .createdAt)
        status = try? c.decode(String.self, forKey: .status)
        replies = try? c.decode([FeedbackReply].self, forKey: .replies)
    }
}

/// Build 356: one message inside a feedback thread; staff replies are
/// flagged when the payload carries an admin marker.
public struct FeedbackReply: Decodable, Identifiable, Hashable {
    public let id: String
    public let content: String?
    public let createdAt: String?
    public let isStaff: Bool?
    public let imageURL: String?

    enum CodingKeys: String, CodingKey {
        case id, content
        case createdAt = "created_at"
        case isStaff = "is_admin"
        case staffAlt = "is_staff"
        case imageURL = "image_url"
        case imageAlt = "image"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = JSONFlex.string(c, .id) ?? UUID().uuidString
        content = try? c.decode(String.self, forKey: .content)
        createdAt = JSONFlex.string(c, .createdAt)
        isStaff = JSONFlex.bool(c, .isStaff) ?? JSONFlex.bool(c, .staffAlt)
        imageURL = (try? c.decode(String.self, forKey: .imageURL))
            ?? (try? c.decode(String.self, forKey: .imageAlt))
    }
}
