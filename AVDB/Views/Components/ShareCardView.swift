//
//  ShareCardView.swift
//  AVDB
//
//  分享卡片（官方「生成卡片」）：影片卡 + 短评卡，10 套模板，
//  底部模板横滑选择 + 开关 + 保存到相册（ImageRenderer scale=3）。
//  入口按钮自带 sheet 状态，详情页只需插入按钮、传影片上下文。
//

import SwiftUI
import Photos
import UIKit

// MARK: - 模板

enum ShareCardTemplate: String, CaseIterable, Identifiable {
    case midnight   // 暗夜鎏金
    case paper      // 素笺
    case ticket     // 票根
    case bold       // 撞色
    case tweetLight // 推文·浅色
    case tweetDark  // 推文·深色
    case glass      // 毛玻璃
    case window     // 视窗
    case brutal     // 粗野
    case poster     // 海报

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .midnight: return "暗夜鎏金"
        case .paper: return "素笺"
        case .ticket: return "票根"
        case .bold: return "撞色"
        case .tweetLight: return "推文·浅色"
        case .tweetDark: return "推文·深色"
        case .glass: return "毛玻璃"
        case .window: return "视窗"
        case .brutal: return "粗野"
        case .poster: return "海报"
        }
    }

    var palette: ShareCardPalette {
        switch self {
        case .midnight:
            return .init(background: [Color(scHex: 0x0C0C0F), Color(scHex: 0x1D1810)],
                         card: Color(scHex: 0x17171C), primary: .white,
                         secondary: Color(scHex: 0xA79E8D), accent: Color(scHex: 0xC9A45C),
                         badgeBackground: Color(scHex: 0xC9A45C), badgeForeground: .black,
                         outerRadius: 18, cardRadius: 16, border: Color(scHex: 0xC9A45C).opacity(0.35),
                         borderWidth: 1, outerPadding: 22)
        case .paper:
            return .init(background: [Color(scHex: 0xEFE3CB), Color(scHex: 0xF6EEDC)],
                         card: Color(scHex: 0xFBF6EA), primary: Color(scHex: 0x2B2620),
                         secondary: Color(scHex: 0x8A7F6D), accent: Color(scHex: 0xC0392B),
                         badgeBackground: Color(scHex: 0xC0392B), badgeForeground: .white,
                         outerRadius: 6, cardRadius: 8, border: nil,
                         borderWidth: 0, outerPadding: 18)
        case .ticket:
            return .init(background: [Color(scHex: 0x241C16), Color(scHex: 0x171310)],
                         card: Color(scHex: 0xFFF8EC), primary: Color(scHex: 0x2E241A),
                         secondary: Color(scHex: 0x97826B), accent: Color(scHex: 0xD3542A),
                         badgeBackground: Color(scHex: 0xD3542A), badgeForeground: .white,
                         outerRadius: 12, cardRadius: 12, border: nil,
                         borderWidth: 0, outerPadding: 20)
        case .bold:
            return .init(background: [Color(scHex: 0x4F46E5), Color(scHex: 0x9333EA)],
                         card: .white, primary: Color(scHex: 0x1E1B2E),
                         secondary: Color(scHex: 0x6D6884), accent: Color(scHex: 0x6D28D9),
                         badgeBackground: Color(scHex: 0x6D28D9), badgeForeground: .white,
                         outerRadius: 18, cardRadius: 18, border: nil,
                         borderWidth: 0, outerPadding: 26)
        case .tweetLight:
            return .init(background: [Color(scHex: 0xFBCFE8), Color(scHex: 0xC7D2FE), Color(scHex: 0xA5C8F5)],
                         card: .white, primary: Color(scHex: 0x0F1419),
                         secondary: Color(scHex: 0x536471), accent: Color(scHex: 0x1D9BF0),
                         badgeBackground: Color(scHex: 0x1D9BF0), badgeForeground: .white,
                         outerRadius: 0, cardRadius: 20, border: nil,
                         borderWidth: 0, outerPadding: 28)
        case .tweetDark:
            return .init(background: [Color(scHex: 0x0B1622), Color(scHex: 0x15202B)],
                         card: Color(scHex: 0x1B2A3A), primary: .white,
                         secondary: Color(scHex: 0x8B98A5), accent: Color(scHex: 0x1D9BF0),
                         badgeBackground: Color(scHex: 0x1D9BF0), badgeForeground: .white,
                         outerRadius: 0, cardRadius: 20, border: Color.white.opacity(0.08),
                         borderWidth: 1, outerPadding: 28)
        case .glass:
            return .init(background: [Color(scHex: 0xD946EF), Color(scHex: 0x7C3AED), Color(scHex: 0x2563EB)],
                         card: Color.white.opacity(0.20), primary: .white,
                         secondary: Color.white.opacity(0.78), accent: .white,
                         badgeBackground: Color.white.opacity(0.9), badgeForeground: Color(scHex: 0x6D28D9),
                         outerRadius: 18, cardRadius: 20, border: Color.white.opacity(0.4),
                         borderWidth: 1, outerPadding: 26)
        case .window:
            return .init(background: [Color(scHex: 0xF97316), Color(scHex: 0xEC4899)],
                         card: Color(scHex: 0x1C1C22), primary: .white,
                         secondary: Color(scHex: 0xA1A1AA), accent: Color(scHex: 0x34D399),
                         badgeBackground: Color(scHex: 0x34D399), badgeForeground: .black,
                         outerRadius: 18, cardRadius: 14, border: Color.white.opacity(0.14),
                         borderWidth: 1, outerPadding: 24)
        case .brutal:
            return .init(background: [Color(scHex: 0xF5D90A), Color(scHex: 0xF5D90A)],
                         card: .white, primary: .black,
                         secondary: Color(scHex: 0x444444), accent: Color(scHex: 0xE11D48),
                         badgeBackground: .black, badgeForeground: Color(scHex: 0xF5D90A),
                         outerRadius: 0, cardRadius: 0, border: .black,
                         borderWidth: 3, outerPadding: 24)
        case .poster:
            return .init(background: [Color(scHex: 0x111114), Color(scHex: 0x23232B)],
                         card: Color.black.opacity(0.45), primary: .white,
                         secondary: Color.white.opacity(0.78), accent: Color(scHex: 0xE8C87E),
                         badgeBackground: .white, badgeForeground: .black,
                         outerRadius: 18, cardRadius: 18, border: nil,
                         borderWidth: 0, outerPadding: 16)
        }
    }
}

struct ShareCardPalette {
    let background: [Color]
    let card: Color
    let primary: Color
    let secondary: Color
    let accent: Color
    let badgeBackground: Color
    let badgeForeground: Color
    let outerRadius: CGFloat
    let cardRadius: CGFloat
    let border: Color?
    let borderWidth: CGFloat
    let outerPadding: CGFloat
}

extension Color {
    fileprivate init(scHex: UInt32) {
        self.init(red: Double((scHex >> 16) & 0xFF) / 255,
                  green: Double((scHex >> 8) & 0xFF) / 255,
                  blue: Double(scHex & 0xFF) / 255)
    }
}

// MARK: - 卡片数据

struct MovieShareCardData {
    let number: String
    let title: String
    let releaseDate: String?
    let durationText: String?
    let director: String?
    let maker: String?
    let score: Double?
    let ratingCount: Int?
    let actors: [Actor]

    init(movie: Movie, useOriginalTitle: Bool = false) {
        number = movie.displayNumber
        // Build 371 (official 1.9.46): share cards can use the original title.
        let original = movie.originTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        title = (useOriginalTitle && original?.isEmpty == false) ? original! : movie.displayTitle
        releaseDate = movie.releaseDate.flatMap { $0.isEmpty ? nil : String($0.prefix(10)) }
        durationText = (movie.duration ?? 0) > 0 ? "\(movie.duration ?? 0) 分钟" : nil
        director = movie.directorName.flatMap { $0.isEmpty ? nil : $0 }
        maker = movie.makerName.flatMap { $0.isEmpty ? nil : $0 }
        score = (movie.score ?? 0) > 0 ? movie.score : nil
        let count = movie.reviewsCount ?? movie.commentsCount ?? 0
        ratingCount = count > 0 ? count : nil
        actors = Array((movie.actors ?? []).prefix(5))
    }
}

struct ReviewShareCardData {
    let userName: String
    let watchedCount: Int?
    let score: Int?
    let content: String
    let number: String?
    let title: String?
    let date: String?
    let likeCount: Int?

    init(review: Review, movie: Movie?, useOriginalTitle: Bool = false) {
        userName = review.userName ?? "匿名"
        watchedCount = review.userWatchedCount
        score = review.score
        content = review.content ?? ""
        // 详情页内借当前影片上下文；hotly 等列表场景用接口带回的 movie 摘要。
        number = movie?.displayNumber ?? review.movie?.number
        let original = movie?.originTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        title = (useOriginalTitle && original?.isEmpty == false)
            ? original : (movie?.displayTitle ?? review.movie?.title)
        date = review.createdAt.flatMap { $0.isEmpty ? nil : String($0.prefix(10)) }
        likeCount = review.likeCount
    }
}

// MARK: - 通用小件

private struct ShareCardStars: View {
    let value: Double // 0...5
    let color: Color
    let dimColor: Color
    var size: CGFloat = 15

    var body: some View {
        let spacing: CGFloat = 2
        let total = size * 5 + spacing * 4
        let fraction = min(max(value / 5, 0), 1)
        ZStack(alignment: .leading) {
            row.foregroundStyle(dimColor)
            row.foregroundStyle(color)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: total * fraction)
                }
        }
        .frame(width: total, alignment: .leading)
    }

    private var row: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { _ in
                Image(systemName: "star.fill").font(.system(size: size))
            }
        }
    }
}

private struct ShareCardDashedLine: View {
    let color: Color
    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: geo.size.width, y: 0.5))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .frame(height: 1)
    }
}

private struct ShareCardBadge: View {
    let number: String
    let palette: ShareCardPalette
    let template: ShareCardTemplate

    var body: some View {
        Text(number)
            .font(.system(size: 14, weight: .heavy, design: template == .brutal ? .monospaced : .default))
            .foregroundStyle(palette.badgeForeground)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.badgeBackground, in: RoundedRectangle(cornerRadius: template == .brutal ? 0 : 6))
            .overlay {
                if template == .brutal {
                    RoundedRectangle(cornerRadius: 0).strokeBorder(Color.black, lineWidth: 2)
                }
            }
            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
    }
}

private struct ShareCardWindowBar: View {
    let number: String?
    let palette: ShareCardPalette

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(Color(scHex: 0xFF5F57)).frame(width: 11, height: 11)
            Circle().fill(Color(scHex: 0xFEBC2E)).frame(width: 11, height: 11)
            Circle().fill(Color(scHex: 0x28C840)).frame(width: 11, height: 11)
            if let number, !number.isEmpty {
                Text(number)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.secondary)
                    .padding(.leading, 6)
            }
            Spacer()
        }
    }
}

/// 卡片外框：渐变底 + 内卡 + 右下 AVDB 水印。
private struct ShareCardShell<Content: View>: View {
    let template: ShareCardTemplate
    var coverBackground: UIImage? = nil // poster 模板：封面铺底
    var blurCoverBackground = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        let p = template.palette
        VStack(spacing: 10) {
            content()
            HStack {
                Spacer()
                Text("AVDB")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(template == .paper || template == .ticket || template == .brutal
                                     ? p.secondary : Color.white.opacity(0.85))
            }
        }
        .padding(p.outerPadding)
        .background {
            ZStack {
                LinearGradient(colors: p.background, startPoint: .topLeading, endPoint: .bottomTrailing)
                if let coverBackground {
                    Color.clear.overlay {
                        Image(uiImage: coverBackground)
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(blurCoverBackground ? 1.1 : 1.02)
                            .blur(radius: blurCoverBackground ? 18 : 6)
                    }
                    Color.black.opacity(0.45)
                }
            }
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: p.outerRadius, style: .continuous))
        .shadow(color: template == .brutal ? .black : .black.opacity(0.35),
                radius: template == .brutal ? 0 : 16,
                x: template == .brutal ? 8 : 0,
                y: template == .brutal ? 8 : 8)
    }
}

private extension View {
    /// 内卡底：填充 + 圆角 + 可选描边（粗野/毛玻璃/视窗等）。
    func shareCardSurface(_ template: ShareCardTemplate) -> some View {
        let p = template.palette
        return self
            .background(p.card, in: RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous))
            .overlay {
                if let border = p.border, p.borderWidth > 0 {
                    RoundedRectangle(cornerRadius: p.cardRadius, style: .continuous)
                        .strokeBorder(border, lineWidth: p.borderWidth)
                }
            }
            .shadow(color: template == .brutal ? .black : .black.opacity(0.18),
                    radius: template == .brutal ? 0 : 10,
                    x: template == .brutal ? 6 : 0,
                    y: template == .brutal ? 6 : 4)
    }
}

// MARK: - 影片卡

struct MovieShareCardView: View {
    let data: MovieShareCardData
    let cover: UIImage?
    let actorImages: [String: UIImage]
    let template: ShareCardTemplate
    let blurCover: Bool

    var body: some View {
        if template == .poster {
            posterBody
        } else {
            ShareCardShell(template: template) {
                cardContent
                    .padding(20)
                    .shareCardSurface(template)
            }
        }
    }

    private var palette: ShareCardPalette { template.palette }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if template == .window {
                ShareCardWindowBar(number: data.number, palette: palette)
            }
            coverBlock
            Text(data.title)
                .font(.system(size: 20, weight: template == .brutal ? .black : .semibold,
                              design: template == .paper ? .serif : .default))
                .foregroundStyle(palette.primary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            ShareCardDashedLine(color: palette.secondary.opacity(0.55))
            infoRows
            if !data.actors.isEmpty {
                actorsRow
            }
            if let score = data.score {
                ratingRow(score)
            }
            if template == .ticket {
                barcode
            }
        }
    }

    private var coverBlock: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let cover {
                    Color.clear
                        .overlay {
                            Image(uiImage: cover)
                                .resizable()
                                .scaledToFill()
                                .scaleEffect(blurCover ? 1.1 : 1)
                                .blur(radius: blurCover ? 16 : 0)
                        }
                        .overlay {
                            if blurCover { Color.black.opacity(0.08) }
                        }
                } else {
                    // 拿不到封面时降级无图占位，卡片照常生成。
                    ZStack {
                        LinearGradient(colors: [palette.accent.opacity(0.55), palette.accent.opacity(0.25)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                        VStack(spacing: 8) {
                            Image(systemName: "film")
                                .font(.system(size: 34))
                            Text(data.number)
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                        }
                        .foregroundStyle(palette.primary.opacity(0.85))
                    }
                }
            }
            .frame(height: 205)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: template == .brutal ? 0 : 10, style: .continuous))
            .overlay {
                if template == .paper {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white, lineWidth: 5)
                } else if template == .brutal {
                    Rectangle().strokeBorder(Color.black, lineWidth: 3)
                }
            }
            ShareCardBadge(number: data.number, palette: palette, template: template)
                .offset(x: -10, y: 12)
        }
        .padding(.bottom, 8)
    }

    private var infoRows: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let releaseDate = data.releaseDate { infoRow("发行", releaseDate) }
            if let durationText = data.durationText { infoRow("时长", durationText) }
            if let director = data.director { infoRow("导演", director) }
            if let maker = data.maker { infoRow("片商", maker) }
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(palette.secondary)
                .frame(width: 34, alignment: .leading)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(palette.primary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private var actorsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(data.actors) { actor in
                VStack(spacing: 5) {
                    Group {
                        if let image = actorImages[actor.id] {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            ZStack {
                                palette.accent.opacity(0.22)
                                Text(String(actor.displayName.prefix(1)))
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(palette.primary)
                            }
                        }
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(Circle())
                    .overlay {
                        Circle().strokeBorder(template == .brutal ? Color.black : palette.secondary.opacity(0.35),
                                              lineWidth: template == .brutal ? 2 : 1)
                    }
                    Text(actor.displayName)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(width: 54)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func ratingRow(_ score: Double) -> some View {
        HStack(spacing: 8) {
            ShareCardStars(value: score, color: Color(scHex: 0xF59E0B),
                           dimColor: palette.secondary.opacity(0.4))
            Text(String(format: "%.2f", score))
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(palette.primary)
            if let ratingCount = data.ratingCount {
                Text("(\(ratingCount) 人评价)")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    /// 票根模板底部条码装饰（确定性条宽，渲染稳定）。
    private var barcode: some View {
        VStack(spacing: 14) {
            ShareCardDashedLine(color: palette.secondary.opacity(0.55))
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 2) {
                    ForEach(Array([3, 1, 2, 1, 4, 1, 1, 3, 2, 1, 4, 2, 1, 3, 1, 2, 4, 1, 2, 3].enumerated()),
                            id: \.offset) { _, width in
                        Rectangle()
                            .fill(palette.primary.opacity(0.85))
                            .frame(width: CGFloat(width), height: 30)
                    }
                }
                Spacer()
                Text(data.number)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.secondary)
            }
        }
    }

    /// 海报模板：封面全幅铺底，信息压在底部渐变上。
    private var posterBody: some View {
        ShareCardShell(template: template, coverBackground: cover, blurCoverBackground: blurCover) {
            VStack(alignment: .leading, spacing: 12) {
                Spacer(minLength: 230)
                ShareCardBadge(number: data.number, palette: palette, template: template)
                Text(data.title)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.6), radius: 6, y: 2)
                posterMetaLine
                if !data.actors.isEmpty {
                    actorsRow
                }
                if let score = data.score {
                    ratingRow(score)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.55), .black.opacity(0.82)],
                               startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
            )
        }
    }

    private var posterMetaLine: some View {
        let parts = [data.releaseDate, data.durationText, data.director, data.maker]
            .compactMap { $0 }
        return Group {
            if !parts.isEmpty {
                Text(parts.joined(separator: " · "))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(2)
            }
        }
    }
}

// MARK: - 短评卡

struct ReviewShareCardView: View {
    let data: ReviewShareCardData
    let cover: UIImage?
    let template: ShareCardTemplate
    let showCover: Bool

    var body: some View {
        ShareCardShell(template: template,
                       coverBackground: template == .poster && showCover ? cover : nil,
                       blurCoverBackground: true) {
            cardContent
                .padding(20)
                .shareCardSurface(template)
        }
    }

    private var palette: ShareCardPalette { template.palette }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if template == .window {
                ShareCardWindowBar(number: data.number, palette: palette)
            }
            header
            if !data.content.isEmpty {
                Text(data.content)
                    .font(.system(size: 17, weight: template == .brutal ? .bold : .regular,
                                  design: template == .paper ? .serif : .default))
                    .foregroundStyle(palette.primary)
                    .lineLimit(10)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if data.number != nil || data.title != nil {
                quotedMovie
            }
            if let date = data.date {
                Text(date)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.secondary)
            }
            if let likeCount = data.likeCount, likeCount > 0 {
                ShareCardDashedLine(color: palette.secondary.opacity(0.45))
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(scHex: 0xE0245E))
                    Text("\(likeCount) 人觉得有用")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.primary)
                    Spacer(minLength: 0)
                }
            }
            if template == .ticket {
                HStack(spacing: 2) {
                    ForEach(Array([2, 1, 3, 1, 1, 4, 2, 1, 3, 2, 1, 4, 1, 2].enumerated()),
                            id: \.offset) { _, width in
                        Rectangle()
                            .fill(palette.primary.opacity(0.8))
                            .frame(width: CGFloat(width), height: 24)
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(data.userName)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(palette.primary)
                    .lineLimit(1)
                if let watchedCount = data.watchedCount, watchedCount > 0 {
                    Text("看过\(watchedCount)部影片")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondary)
                }
            }
            Spacer(minLength: 0)
            if let score = data.score, score > 0 {
                ShareCardStars(value: Double(min(score, 5)), color: Color(scHex: 0xF59E0B),
                               dimColor: palette.secondary.opacity(0.4), size: 14)
            }
        }
    }

    private var quotedMovie: some View {
        HStack(alignment: .top, spacing: 12) {
            if showCover, let cover {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 54, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: template == .brutal ? 0 : 6, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                if let number = data.number, !number.isEmpty {
                    Text(number)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(palette.primary)
                }
                if let title = data.title, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(palette.secondary.opacity(template == .glass || template == .poster ? 0.16 : 0.08),
                    in: RoundedRectangle(cornerRadius: template == .brutal ? 0 : 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: template == .brutal ? 0 : 12, style: .continuous)
                .strokeBorder(template == .brutal ? Color.black : palette.secondary.opacity(0.35),
                              lineWidth: template == .brutal ? 2 : 1)
        }
    }
}

// MARK: - 生成卡片页（预览 + 模板横滑 + 开关 + 保存）

enum ShareCardKind {
    case movie(Movie, cover: UIImage?)
    case review(Review, movie: Movie?, cover: UIImage?)
}

struct ShareCardSheet: View {
    let kind: ShareCardKind

    @Environment(\.dismiss) private var dismiss
    @AppStorage("movie_card_template") private var movieTemplateRaw = ShareCardTemplate.midnight.rawValue
    @AppStorage("movie_card_blur_cover") private var blurCover = false
    @AppStorage("review_card_template") private var reviewTemplateRaw = ShareCardTemplate.tweetLight.rawValue
    @AppStorage("review_card_show_cover") private var showCover = false
    @AppStorage("share_card_use_original_title") private var useOriginalTitle = false

    @State private var cover: UIImage?
    @State private var actorImages: [String: UIImage] = [:]
    @State private var saving = false
    @State private var alertMessage: String?

    private var isMovie: Bool {
        if case .movie = kind { return true }
        return false
    }

    private var template: ShareCardTemplate {
        ShareCardTemplate(rawValue: isMovie ? movieTemplateRaw : reviewTemplateRaw)
            ?? (isMovie ? .midnight : .tweetLight)
    }

    private var toggleBinding: Binding<Bool> {
        isMovie ? $blurCover : $showCover
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.vertical, showsIndicators: false) {
                    card
                        .frame(width: 360)
                        .padding(.vertical, 20)
                        .frame(maxWidth: .infinity)
                }
                bottomPanel
            }
            .background(Color(scHex: 0x111113))
            .navigationTitle("生成卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .task { await loadImages() }
        .alert("提示", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    @ViewBuilder
    private var card: some View {
        switch kind {
        case .movie(let movie, _):
            MovieShareCardView(data: MovieShareCardData(movie: movie, useOriginalTitle: useOriginalTitle),
                               cover: cover,
                               actorImages: actorImages,
                               template: template,
                               blurCover: blurCover)
        case .review(let review, let movie, _):
            ReviewShareCardView(data: ReviewShareCardData(review: review, movie: movie, useOriginalTitle: useOriginalTitle),
                                cover: cover,
                                template: template,
                                showCover: showCover)
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("模板")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\((ShareCardTemplate.allCases.firstIndex(of: template) ?? 0) + 1) / \(ShareCardTemplate.allCases.count)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(ShareCardTemplate.allCases) { item in
                        templateThumb(item)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isMovie ? "封面模糊" : "显示封面")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("部分封面尺度较大，分享前请留意")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: toggleBinding)
                    .labelsHidden()
            }
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("使用原标题")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("卡片标题改用影片原标题（无原标题时用显示标题）")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $useOriginalTitle)
                    .labelsHidden()
                    .accessibilityIdentifier("share-card-original-title")
            }
            Button {
                Task { await saveToAlbum() }
            } label: {
                HStack(spacing: 8) {
                    if saving {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.down.to.line")
                    }
                    Text(saving ? "保存中…" : "保存到相册")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Color(scHex: 0x2F7CF6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(saving)
        }
        .padding(16)
        .background(Color(scHex: 0x1C1C1F))
    }

    private func templateThumb(_ item: ShareCardTemplate) -> some View {
        let p = item.palette
        let selected = item == template
        return Button {
            if isMovie {
                movieTemplateRaw = item.rawValue
            } else {
                reviewTemplateRaw = item.rawValue
            }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    LinearGradient(colors: p.background, startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(p.accent).frame(width: 18, height: 4)
                        Capsule().fill(p.secondary.opacity(0.8)).frame(width: 30, height: 4)
                        Capsule().fill(p.secondary.opacity(0.55)).frame(width: 24, height: 4)
                    }
                    .padding(7)
                    .frame(width: 44, height: 56, alignment: .topLeading)
                    .background(p.card, in: RoundedRectangle(cornerRadius: min(p.cardRadius, 8), style: .continuous))
                }
                .frame(width: 56, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color(scHex: 0x2F7CF6) : Color.white.opacity(0.12),
                                      lineWidth: selected ? 2.5 : 1)
                }
                Text(item.displayName)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color(scHex: 0x2F7CF6) : .secondary)
                    .lineLimit(1)
            }
            .frame(width: 62)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.displayName)
    }

    /// 封面优先用详情页已解析的 posterArtwork 图；没有再走 ImageLoader
    /// 按 cover_url/thumb_url 补拉（短评卡用影片上下文或 review.movie 摘要图）。
    /// 演员头像同理预载成 UIImage，ImageRenderer 渲染时不做异步加载。
    private func loadImages() async {
        switch kind {
        case .movie(let movie, let provided):
            cover = provided
            if cover == nil {
                cover = await ImageLoader.shared.load(movie.coverURL ?? movie.thumbURL, maxPixelSize: 1200)
            }
            for actor in MovieShareCardData(movie: movie).actors {
                guard let url = actor.avatarURL, !url.isEmpty,
                      let image = await ImageLoader.shared.load(url, maxPixelSize: 256) else { continue }
                actorImages[actor.id] = image
            }
        case .review(let review, let movie, let provided):
            cover = provided
            if cover == nil {
                let url = movie?.coverURL ?? movie?.thumbURL ?? review.movie?.thumbURL
                cover = await ImageLoader.shared.load(url, maxPixelSize: 900)
            }
        }
    }

    @MainActor
    private func saveToAlbum() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        let renderer = ImageRenderer(content: card.frame(width: 360))
        renderer.scale = 3
        guard let image = renderer.uiImage else {
            alertMessage = "卡片渲染失败，请重试"
            return
        }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            alertMessage = "没有相册写入权限，请在系统设置中允许 AVDB 添加照片"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.creationRequestForAsset(from: image)
            }
            alertMessage = "已保存到相册"
        } catch {
            alertMessage = "保存失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 入口按钮（自带 sheet 状态，详情页只插入）

/// 详情页右上菜单按钮（…），菜单含「生成卡片」。
struct MovieShareCardMenuButton: View {
    let movie: Movie?
    let cover: UIImage?
    var landscape = false

    @State private var showCard = false

    var body: some View {
        Menu {
            Button {
                showCard = true
            } label: {
                Label("生成卡片", systemImage: "photo.on.rectangle.angled")
            }
            .disabled(movie == nil)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
                .background(.black.opacity(landscape ? 0 : 0.30), in: Circle())
                .liquidGlassCircle(interactive: false)
        }
        .accessibilityLabel("更多")
        .sheet(isPresented: $showCard) {
            if let movie {
                ShareCardSheet(kind: .movie(movie, cover: cover))
            }
        }
    }
}

/// 短评行「生成卡片」入口（图标按钮）。
struct ReviewShareCardButton: View {
    let review: Review
    var movie: Movie? = nil
    var cover: UIImage? = nil

    @State private var showCard = false

    var body: some View {
        Button {
            showCard = true
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("生成卡片")
        .sheet(isPresented: $showCard) {
            ShareCardSheet(kind: .review(review, movie: movie, cover: cover))
        }
    }
}
