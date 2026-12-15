//
//  JavDBSignature.swift
//  AVDB
//
//  JAVDB 官方 App 逆向得到的签名算法。
//  每个请求的 jdsignature 头依赖当前 Unix 秒时间戳，逐请求实时计算。
//

import Foundation
import CryptoKit
import Security

/// JAVDB API 常量（逆向自官方 App v1.9.35）
public enum JavDBConstants {
    /// 生产基址（官方 iOS 抓包 2026-09-03）
    public static let baseURL = "https://apidd.spthgb.com"

    /// 测试/默认基址（Dart 代码 HttpApi.baseUrl 默认值）
    public static let stagingBaseURL = "https://staging.letidi.com"

    /// 图片/视频 CDN（加密流）。2026-12 起接口回包改用新图床 tp.mllsh.com。
    public static let imageCDNHost = "tp.mllsh.com"

    /// 旧图床（仍在线）：收藏与缓存中的旧地址继续按加密流处理，保持兼容。
    public static let legacyImageCDNHost = "tp.spfcas.com"

    /// 网页版图片 CDN（含水印）
    public static let webCDNHost = "c0.jdbstatic.com"

    /// m3u8 分段 CDN
    public static let hlsSegmentHost = "u1.029xxj.com"

    /// App 版本标识
    public static let appVersionNumber = "1.9.44"

    /// 签名常量 STR1（native libsecurity.so 解密后的固定常量）
    public static let STR1 = "71cf27bb3c0bcdf207b64abecddc970098c7421ee7203b9cdae54478478a199e7d5a6e1a57691123c1a931c057842fb73ba3b3c83bcd69c17ccf174081e3d8aa"

    /// 签名常量 STR2
    public static let STR2 = "lpw6vgqzsp"

    /// ApiSignerV2 app key id（官方 1.9.43/1.9.44 原生层同一值，2026-12-15 逆向）
    public static let apiV2KeyId = "vt4dxun2j6"

    /// ApiSignerV2 app key 两段 XOR blob（与官方原生层同一存放方式，运行时 XOR 还原）
    public static let apiV2KeyBlobA = "GptS5WC7FwDsCVTmvHV4DAnFhdkQTQsTKx3u4U3YVaiYTrPPIap0TD5NAdYVuqFgK8Dqmvm2LJh8hoZ3tYoZWw=="
    public static let apiV2KeyBlobB = "Iqtlg1eDJjGNOjbU2RRAOmynt+8iLGohTSiKg3XqY8qtfdatQpwQKVh4ZLci2cBZT6WI+Z/TH6kY4rdP07ggPQ=="

    /// 每个请求必带的 query 参数（对齐官方 iOS 抓包）
    public static let baseQuery: [String: String] = [
        "platform": "ios",
        "app_channel": "official",
        "app_version": "official",
        "app_version_number": "1.9.44",
        "system_version": "18.0",
    ]
}

/// 签名计算器
public enum JavDBSignature {
    /// 计算 jdsignature 头
    /// 格式：{timestamp}.lpw6vgqzsp.{md5(str(timestamp) + STR1)}
    public static func make(timestamp: Int = Int(Date().timeIntervalSince1970)) -> String {
        let ts = String(timestamp)
        let raw = ts + JavDBConstants.STR1
        let md5 = raw.md5Hex()
        return "\(ts).\(JavDBConstants.STR2).\(md5)"
    }

    /// 解密图片 CDN 返回的加密流（单字节 XOR）
    /// 格式：enc[0]=key(K)，enc[i]=plaintext[i-1] XOR K
    public static func decryptImage(_ enc: Data) -> Data {
        guard !enc.isEmpty, enc.count > 1 else { return Data() }
        let key = enc[enc.startIndex]
        var decrypted = Data(count: enc.count - 1)
        decrypted.withUnsafeMutableBytes { (output: UnsafeMutableRawBufferPointer) in
            enc.withUnsafeBytes { (rawInput: UnsafeRawBufferPointer) in
                let input = rawInput.bindMemory(to: UInt8.self)
                let destination = output.bindMemory(to: UInt8.self)
                for index in 1..<input.count {
                    destination[index - 1] = input[index] ^ key
                }
            }
        }
        return decrypted
    }
}

extension String {
    /// 计算字符串的 MD5 十六进制值（小写）
    func md5Hex() -> String {
        let digest = Insecure.MD5.hash(data: Data(self.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

extension Data {
    /// 计算 Data 的 MD5 十六进制值（小写）
    func md5Hex() -> String {
        let digest = Insecure.MD5.hash(data: self)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// ApiSignerV2 设备签名（2026-12-15 服务端强制；官方 1.9.43/1.9.44 同一协议）。
/// canonical = "JD2\n{METHOD}\n{apiPath}\n{query}\n{sha256(body)hex}\n{ts}\n{nonce}\n{identity}"
/// 普通请求 identity=device_id、key=utf8(device_secret)；注册 identity=keyId、key=app key。
public enum JavDBApiV2 {
    public static func appKey() -> Data {
        guard let a = Data(base64Encoded: JavDBConstants.apiV2KeyBlobA),
              let b = Data(base64Encoded: JavDBConstants.apiV2KeyBlobB),
              a.count == b.count else { return Data() }
        return Data(zip(a, b).map { $0 ^ $1 })
    }

    public static func canonical(method: String, path: String, query: String,
                                 body: Data, timestamp: Int, nonce: String,
                                 identity: String) -> String {
        let apiPath: String
        if let range = path.range(of: "/api/"), range.lowerBound != path.startIndex {
            apiPath = String(path[range.lowerBound...])
        } else {
            apiPath = path
        }
        let bodyHash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        return ["JD2", method.uppercased(), apiPath, query, bodyHash,
                String(timestamp), nonce, identity].joined(separator: "\n")
    }

    public static func sign(key: Data, canonical: String) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(canonical.utf8),
                                                  using: SymmetricKey(data: key))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    public static func makeNonce() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<24).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
    }
}

/// 设备凭证存储：device_id 与时钟偏移进 UserDefaults，device_secret 进 Keychain。
public final class JavDBDeviceStore: @unchecked Sendable {
    public static let shared = JavDBDeviceStore()
    private let lock = NSLock()
    private let deviceIdKey = "avdb.javdb.apiV2DeviceId"
    private let clockOffsetKey = "avdb.javdb.apiV2ClockOffset"
    private let keychainService = "app.avdb.javdb.deviceSecret"
    private let keychainAccount = "device_secret"

    private init() {}

    public var deviceId: String? {
        lock.lock(); defer { lock.unlock() }
        return UserDefaults.standard.string(forKey: deviceIdKey)
    }

    public var clockOffset: Int {
        lock.lock(); defer { lock.unlock() }
        return UserDefaults.standard.integer(forKey: clockOffsetKey)
    }

    public func now() -> Int {
        Int(Date().timeIntervalSince1970) + clockOffset
    }

    public func syncClock(serverTime: Int) {
        let offset = serverTime - Int(Date().timeIntervalSince1970)
        lock.lock()
        UserDefaults.standard.set(offset, forKey: clockOffsetKey)
        lock.unlock()
    }

    public func loadSecret() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func save(deviceId: String, secret: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        let attributes: [String: Any] = [kSecValueData as String: Data(secret.utf8)]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { return false }
        lock.lock()
        UserDefaults.standard.set(deviceId, forKey: deviceIdKey)
        lock.unlock()
        return true
    }

    public func clear() {
        lock.lock()
        UserDefaults.standard.removeObject(forKey: deviceIdKey)
        lock.unlock()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
