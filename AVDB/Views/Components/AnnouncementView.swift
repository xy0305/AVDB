//
//  AnnouncementView.swift
//  AVDB
//
//  官方公告（startup settings.NOTICE）+ 更新说明（UPDATE_DESCRIPTION）。
//  启动时弹窗（可「30 天内不再提醒」，公告内容变了仍显示），
//  首页「公告」按钮随时查看同一页（不带 snooze 按钮）。
//

import SwiftUI

/// 公告 snooze 存储：截止时间戳 + 当时公告内容的稳定 hash。
/// 内容一变 hash 对不上，snooze 自动失效、重新弹窗。
enum AnnouncementSnooze {
    static let untilKey = "avdb.announcement.snoozeUntil"
    static let hashKey = "avdb.announcement.snoozeHash"
    static let snoozeDays: TimeInterval = 30 * 24 * 60 * 60

    /// FNV-1a 64 位：跨启动稳定（Swift Hasher 每进程随机，不能用）。
    static func hash(_ text: String) -> String {
        var value: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            value ^= UInt64(byte)
            value &*= 0x100000001b3
        }
        return String(value, radix: 16)
    }

    static func shouldShow(notice: String?, snoozeUntil: Double, snoozeHash: String,
                           now: Date = Date()) -> Bool {
        guard let notice, !notice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        if snoozeUntil > now.timeIntervalSince1970, snoozeHash == hash(notice) {
            return false
        }
        return true
    }
}

struct AnnouncementView: View {
    let settings: StartupData.Settings?
    /// 启动弹窗为 true（显示「30 天内不再提醒」）；首页手动打开为 false。
    var showsSnoozeButton = false

    @Environment(\.dismiss) private var dismiss
    @AppStorage(AnnouncementSnooze.untilKey) private var snoozeUntil: Double = 0
    @AppStorage(AnnouncementSnooze.hashKey) private var snoozeHash = ""

    private var notice: String? { nonEmpty(settings?.notice) }
    private var updateDescription: String? { nonEmpty(settings?.updateDescription) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if let notice {
                            section(title: "公告", body: notice)
                        }
                        if let updateDescription {
                            section(title: updateTitle, body: updateDescription)
                        }
                        if notice == nil, updateDescription == nil {
                            Text("暂无公告，稍后再试。")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.top, 40)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                VStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Text("知道了").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("announcement-dismiss")
                    if showsSnoozeButton, let notice {
                        Button {
                            snoozeUntil = Date().timeIntervalSince1970 + AnnouncementSnooze.snoozeDays
                            snoozeHash = AnnouncementSnooze.hash(notice)
                            dismiss()
                        } label: {
                            Text("30 天内不再提醒").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("announcement-snooze")
                    }
                }
                .padding(16)
            }
            .navigationTitle("公告")
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityIdentifier("announcement-sheet")
    }

    /// VERSION 形如 "1.9.44|1"，只取版本号部分拼进标题。
    private var updateTitle: String {
        if let version = settings?.version?.split(separator: "|").first, !version.isEmpty {
            return "更新说明（\(version)）"
        }
        return "更新说明"
    }

    private func section(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            Text(AnnouncementHTML.attributed(body))
                .font(.subheadline)
                .textSelection(.enabled)
        }
    }

    private func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}

/// NOTICE 含 HTML：<a href> 转可点链接，<br>/<p> 转换行，其余标签剥掉，
/// 常见实体解码。纯文本（更新说明）走同一条路无副作用。
enum AnnouncementHTML {
    static func attributed(_ html: String) -> AttributedString {
        var text = html
        text = replace(#"<br\s*/?>"#, in: text, with: "\n")
        text = replace(#"</p\s*>"#, in: text, with: "\n\n")
        text = replace(#"<p(\s[^>]*)?>"#, in: text, with: "")

        var result = AttributedString()
        let linkPattern = #"<a\s[^>]*href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a\s*>"#
        guard let regex = try? NSRegularExpression(pattern: linkPattern,
                                                   options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return AttributedString(plain(text))
        }
        let nsText = text as NSString
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            if match.range.location > cursor {
                let segment = nsText.substring(with: NSRange(location: cursor,
                                                             length: match.range.location - cursor))
                result += AttributedString(plain(segment))
            }
            // href 里也可能有 &amp; 等实体，先解码再拼 URL。
            let href = plain(nsText.substring(with: match.range(at: 1)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let label = plain(nsText.substring(with: match.range(at: 2)))
            var linkText = AttributedString(label.isEmpty ? href : label)
            if let url = URL(string: href) {
                linkText.link = url
                linkText.underlineStyle = .single
            }
            result += linkText
            cursor = match.range.location + match.range.length
        }
        if cursor < nsText.length {
            result += AttributedString(plain(nsText.substring(from: cursor)))
        }
        // 首尾多余空行收掉（按字符数裁两端，保留链接属性），内部排版不动。
        let full = String(result.characters)
        let leading = full.prefix(while: { $0.isWhitespace }).count
        let trailing = full.reversed().prefix(while: { $0.isWhitespace }).count
        guard leading + trailing < full.count else { return AttributedString() }
        guard leading > 0 || trailing > 0 else { return result }
        let lower = result.index(result.startIndex, offsetByCharacters: leading)
        let upper = result.index(result.startIndex, offsetByCharacters: full.count - trailing)
        return AttributedString(result[lower..<upper])
    }

    private static func plain(_ fragment: String) -> String {
        var text = replace(#"<[^>]+>"#, in: fragment, with: "")
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "&apos;", with: "'")
        // &amp; 最后解，避免 &amp;lt; 被二次解成 <。
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        return text
    }

    private static func replace(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text
        }
        return regex.stringByReplacingMatches(in: text,
                                              range: NSRange(location: 0, length: (text as NSString).length),
                                              withTemplate: replacement)
    }
}
