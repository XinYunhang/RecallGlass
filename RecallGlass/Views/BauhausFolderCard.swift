import SwiftUI
import UIKit

// MARK: - Bauhaus 4-Color System (Palette 3 · Modern Swiss Bauhaus)

enum BauhausPocketTheme: String, CaseIterable, Identifiable {
    case persimmon
    case klein
    case matcha
    case graphite
    case vermilion
    case ochre
    case teal
    case plum
    case terracotta
    case slate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .persimmon: return "国际柿子橙"
        case .klein: return "克莱因蓝"
        case .matcha: return "鲜抹茶青"
        case .graphite: return "极夜黑"
        case .vermilion: return "瑞士朱红"
        case .ochre: return "包豪斯姜黄"
        case .teal: return "深湖青"
        case .plum: return "勃艮第梅紫"
        case .terracotta: return "陶土焦糖"
        case .slate: return "建筑冷灰"
        }
    }

    var storageHex: String {
        switch self {
        case .persimmon: return "#EE642E"
        case .klein: return "#295BF0"
        case .matcha: return "#BAD83E"
        case .graphite: return "#22272D"
        case .vermilion: return "#E03A2D"
        case .ochre: return "#F0B429"
        case .teal: return "#0E9B8C"
        case .plum: return "#6D35D9"
        case .terracotta: return "#C2602D"
        case .slate: return "#526071"
        }
    }

    var topColor: Color {
        switch self {
        case .persimmon: return Color(bauhausHex: 0xEE642E)
        case .klein: return Color(bauhausHex: 0x295BF0)
        case .matcha: return Color(bauhausHex: 0xBAD83E)
        case .graphite: return Color(bauhausHex: 0x22272D)
        case .vermilion: return Color(bauhausHex: 0xE03A2D)
        case .ochre: return Color(bauhausHex: 0xF0B429)
        case .teal: return Color(bauhausHex: 0x0E9B8C)
        case .plum: return Color(bauhausHex: 0x6D35D9)
        case .terracotta: return Color(bauhausHex: 0xC2602D)
        case .slate: return Color(bauhausHex: 0x526071)
        }
    }

    var bottomColor: Color {
        switch self {
        case .persimmon: return Color(bauhausHex: 0xDF511D)
        case .klein: return Color(bauhausHex: 0x1E4AD4)
        case .matcha: return Color(bauhausHex: 0xA5C52B)
        case .graphite: return Color(bauhausHex: 0x14171B)
        case .vermilion: return Color(bauhausHex: 0xC6281E)
        case .ochre: return Color(bauhausHex: 0xDA9A16)
        case .teal: return Color(bauhausHex: 0x0A7E72)
        case .plum: return Color(bauhausHex: 0x5623BA)
        case .terracotta: return Color(bauhausHex: 0xA54B1D)
        case .slate: return Color(bauhausHex: 0x3E4A59)
        }
    }

    var backColor: Color {
        switch self {
        case .persimmon: return Color(bauhausHex: 0xD14615)
        case .klein: return Color(bauhausHex: 0x173BB5)
        case .matcha: return Color(bauhausHex: 0x92B11F)
        case .graphite: return Color(bauhausHex: 0x0E1114)
        case .vermilion: return Color(bauhausHex: 0xA81E15)
        case .ochre: return Color(bauhausHex: 0xBD820C)
        case .teal: return Color(bauhausHex: 0x08655B)
        case .plum: return Color(bauhausHex: 0x441899)
        case .terracotta: return Color(bauhausHex: 0x893C14)
        case .slate: return Color(bauhausHex: 0x2F3946)
        }
    }

    var primaryTextColor: Color {
        (self == .matcha || self == .ochre) ? Color(bauhausHex: 0x14171B) : .white
    }

    var secondaryTextOpacity: Double {
        switch self {
        case .persimmon, .vermilion, .teal, .plum: return 0.84
        case .klein, .terracotta, .slate: return 0.82
        case .matcha, .ochre: return 0.72
        case .graphite: return 0.74
        }
    }

    var indexStrokeOpacity: Double {
        (self == .matcha || self == .ochre || self == .graphite) ? 0.45 : 0.55
    }

    var topHighlightOpacity: Double {
        (self == .matcha || self == .ochre) ? 0.50 : (self == .graphite ? 0.26 : 0.34)
    }

    var shadowColor: Color {
        switch self {
        case .persimmon: return Color(red: 186 / 255, green: 62 / 255, blue: 18 / 255)
        case .klein: return Color(red: 26 / 255, green: 64 / 255, blue: 196 / 255)
        case .matcha: return Color(red: 116 / 255, green: 144 / 255, blue: 20 / 255)
        case .graphite: return Color.black
        case .vermilion: return Color(red: 168 / 255, green: 30 / 255, blue: 21 / 255)
        case .ochre: return Color(red: 180 / 255, green: 122 / 255, blue: 12 / 255)
        case .teal: return Color(red: 10 / 255, green: 105 / 255, blue: 95 / 255)
        case .plum: return Color(red: 78 / 255, green: 28 / 255, blue: 168 / 255)
        case .terracotta: return Color(red: 145 / 255, green: 62 / 255, blue: 22 / 255)
        case .slate: return Color(red: 45 / 255, green: 55 / 255, blue: 68 / 255)
        }
    }

    var accentDotColor: Color? {
        self == .graphite ? Color(bauhausHex: 0xEE642E) : nil
    }

    static func resolve(colorHex: String, fallbackIndex: Int) -> BauhausPocketTheme {
        let normalized = colorHex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for theme in allCases {
            if theme.storageHex.uppercased() == normalized {
                return theme
            }
        }
        switch normalized {
        case "#DF511D": return .persimmon
        case "#1E4AD4": return .klein
        case "#A5C52B": return .matcha
        case "#14171B": return .graphite
        default:
            let count = allCases.count
            let idx = ((fallbackIndex % count) + count) % count
            return allCases[idx]
        }
    }
}

// MARK: - Thumb-Notch Archival Pocket Geometry (320 : 176 Ratio)

struct ThumbNotchPocketShape: Shape {
    var cornerRadius: CGFloat = 9
    var notchRadiusRatio: CGFloat = 27.5 / 320.0

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let r = min(cornerRadius, min(w, h) * 0.2)
        let notchR = w * notchRadiusRatio
        let cx = w * 0.5
        let shoulder = notchR * 0.42

        var p = Path()
        p.move(to: CGPoint(x: r, y: 0))
        p.addLine(to: CGPoint(x: cx - notchR - shoulder, y: 0))
        p.addCurve(
            to: CGPoint(x: cx - notchR, y: notchR * 0.28),
            control1: CGPoint(x: cx - notchR - shoulder * 0.45, y: 0),
            control2: CGPoint(x: cx - notchR - shoulder * 0.12, y: notchR * 0.08)
        )
        p.addArc(
            center: CGPoint(x: cx, y: notchR * 0.18),
            radius: notchR,
            startAngle: .degrees(174),
            endAngle: .degrees(6),
            clockwise: true
        )
        p.addCurve(
            to: CGPoint(x: cx + notchR + shoulder, y: 0),
            control1: CGPoint(x: cx + notchR + shoulder * 0.12, y: notchR * 0.08),
            control2: CGPoint(x: cx + notchR + shoulder * 0.45, y: 0)
        )
        p.addLine(to: CGPoint(x: w - r, y: 0))
        p.addQuadCurve(to: CGPoint(x: w, y: r), control: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: h - r))
        p.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: r, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - r), control: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: 0, y: 0))
        p.closeSubpath()
        return p
    }
}

struct ThumbNotchTopHighlightShape: Shape {
    var cornerRadius: CGFloat = 9
    var notchRadiusRatio: CGFloat = 27.5 / 320.0
    var inset: CGFloat = 1.2

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let r = min(cornerRadius, rect.height * 0.2)
        let notchR = w * notchRadiusRatio + 0.8
        let cx = w * 0.5
        let shoulder = notchR * 0.40

        var p = Path()
        p.move(to: CGPoint(x: inset, y: r))
        p.addQuadCurve(to: CGPoint(x: r, y: inset), control: CGPoint(x: inset, y: inset))
        p.addLine(to: CGPoint(x: cx - notchR - shoulder, y: inset))
        p.addCurve(
            to: CGPoint(x: cx - notchR, y: notchR * 0.28 + inset * 0.5),
            control1: CGPoint(x: cx - notchR - shoulder * 0.45, y: inset),
            control2: CGPoint(x: cx - notchR - shoulder * 0.12, y: notchR * 0.08 + inset)
        )
        p.addArc(
            center: CGPoint(x: cx, y: notchR * 0.18 + inset * 0.5),
            radius: notchR,
            startAngle: .degrees(174),
            endAngle: .degrees(6),
            clockwise: true
        )
        p.addCurve(
            to: CGPoint(x: cx + notchR + shoulder, y: inset),
            control1: CGPoint(x: cx + notchR + shoulder * 0.12, y: notchR * 0.08 + inset),
            control2: CGPoint(x: cx + notchR + shoulder * 0.45, y: inset)
        )
        p.addLine(to: CGPoint(x: w - r, y: inset))
        p.addQuadCurve(to: CGPoint(x: w - inset, y: r), control: CGPoint(x: w - inset, y: inset))
        return p
    }
}

// MARK: - Non-Scrolling-Blocking Press Style

struct BauhausPocketButtonStyle: ButtonStyle {
    var onPressChanged: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                onPressChanged(pressed)
            }
    }
}

// MARK: - Main Bauhaus Archival Folder Card

struct BauhausFolderCard: View {
    enum DisplayStyle {
        case shelf
        case featured
    }

    let index: Int
    let folder: CollectionFolder
    let items: [CollectedItem]
    var style: DisplayStyle = .shelf
    var isDropTargeted: Bool = false
    var isPressed: Bool = false
    var peekAmount: CGFloat = 0

    @Environment(\.colorScheme) private var colorScheme

    private var theme: BauhausPocketTheme {
        BauhausPocketTheme.resolve(colorHex: folder.colorHex, fallbackIndex: index)
    }

    private var previewItems: [CollectedItem] {
        let sorted = items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
        return Array(sorted.prefix(3))
    }

    private var expandProgress: CGFloat {
        if isDropTargeted { return 1.0 }
        if isPressed { return 0.72 }
        return 0.0
    }

    private var scaleFactor: CGFloat {
        style == .featured ? 1.0 : 0.76
    }

    private var topBreathingPadding: CGFloat {
        style == .featured ? 40 : 34
    }

    private var subtitleText: String {
        if items.isEmpty {
            return "空收藏夹"
        }
        let latest = items.map(\.createdAt).max() ?? folder.createdAt
        let year = Calendar.current.component(.year, from: latest)
        return "\(items.count) 条 · \(year)"
    }

    var body: some View {
        ZStack {
            // Layer 1: Backplate peeking above top rim
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.backColor)
                .overlay(alignment: .top) {
                    LinearGradient(
                        colors: [.black.opacity(0.22), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 16)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(.horizontal, 3)
                .padding(.bottom, 4)
                .offset(y: style == .featured ? -8 : -7)

            // Layer 2: Up to 3 white-bordered archival prints
            printsFanLayer

            // Layer 3: 100% opaque front pocket with true thumb-notch cutout
            frontPocketLayer
                .rotation3DEffect(
                    .degrees(expandProgress > 0 ? -7.0 * expandProgress : 0),
                    axis: (x: 1, y: 0, z: 0),
                    anchor: .bottom,
                    perspective: 0.5
                )
                .offset(y: expandProgress > 0 ? 2.0 * expandProgress : 0)
                .animation(.spring(response: 0.30, dampingFraction: 0.76), value: expandProgress)
        }
        .aspectRatio(320.0 / 176.0, contentMode: .fit)
        .padding(.top, topBreathingPadding)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var printsFanLayer: some View {
        let previews = previewItems
        let peekShift = max(0, min(peekAmount, 1)) * (style == .featured ? 12 : 8)
        let cardW: CGFloat = (style == .featured ? 116 : 90)
        let cardH: CGFloat = (style == .featured ? 110 : 86)

        ZStack {
            if previews.count > 1 {
                archivalPrintCard(for: previews[1], width: cardW, height: cardH)
                    .offset(
                        x: (-16 - expandProgress * 42) * scaleFactor,
                        y: (3 - expandProgress * 35 - peekShift * 0.6) * scaleFactor
                    )
                    .rotationEffect(.degrees(-1.5 - expandProgress * 6.0))
                    .scaleEffect(0.94 + expandProgress * 0.06)
                    .animation(.spring(response: 0.34, dampingFraction: 0.72).delay(0.025), value: expandProgress)
                    .animation(.easeOut(duration: 0.2), value: peekShift)
            }

            if previews.count > 2 {
                archivalPrintCard(for: previews[2], width: cardW, height: cardH)
                    .overlay(alignment: .topTrailing) {
                        if items.count > 3 && expandProgress > 0.25 {
                            Text("+\(items.count - 3)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(.black.opacity(0.75), in: Capsule())
                                .padding(4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .offset(
                        x: (16 + expandProgress * 42) * scaleFactor,
                        y: (4 - expandProgress * 31 - peekShift * 0.5) * scaleFactor
                    )
                    .rotationEffect(.degrees(1.5 + expandProgress * 6.0))
                    .scaleEffect(0.94 + expandProgress * 0.06)
                    .animation(.spring(response: 0.34, dampingFraction: 0.72).delay(0.045), value: expandProgress)
                    .animation(.easeOut(duration: 0.2), value: peekShift)
            }

            if let hero = previews.first {
                archivalPrintCard(for: hero, width: cardW, height: cardH)
                    .offset(
                        x: 0,
                        y: (-1 - expandProgress * 42 - peekShift) * scaleFactor
                    )
                    .scaleEffect(0.98 + expandProgress * 0.07)
                    .animation(.spring(response: 0.34, dampingFraction: 0.72), value: expandProgress)
                    .animation(.easeOut(duration: 0.2), value: peekShift)
            }
        }
    }

    @ViewBuilder
    private func archivalPrintCard(for item: CollectedItem, width: CGFloat, height: CGFloat) -> some View {
        let localCover = item.coverLocalPath ?? item.mediaItems.first?.localImagePath
        let remoteCover = item.coverRemoteURL ?? item.mediaItems.first?.remoteImageURL
        let hasVisualCover = localCover != nil || remoteCover != nil

        Group {
            if hasVisualCover {
                CachedLocalImage(
                    localPath: localCover,
                    remoteURL: remoteCover,
                    contentMode: .fill,
                    maxPixelSize: 320
                )
            } else {
                miniatureSwissTextCard(for: item)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .padding(3.5)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        .shadow(color: .black.opacity(0.24), radius: 7, x: 0, y: 4)
    }

    private func miniatureSwissTextCard(for item: CollectedItem) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle()
                    .fill(theme.topColor)
                    .frame(width: 5, height: 5)
                Text(item.platform.displayName.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(bauhausHex: 0x14171B).opacity(0.65))
                Spacer()
            }
            Text(item.displayExcerpt)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(bauhausHex: 0x14171B))
                .lineLimit(4)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(bauhausHex: 0xFAFBFA))
    }

    private var frontPocketLayer: some View {
        ZStack(alignment: .topLeading) {
            ThumbNotchPocketShape()
                .fill(
                    LinearGradient(
                        colors: [theme.topColor, theme.bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    ThumbNotchTopHighlightShape()
                        .stroke(.white.opacity(theme.topHighlightOpacity), lineWidth: 1.25)
                )
                .overlay {
                    if colorScheme == .dark && theme == .graphite {
                        ThumbNotchPocketShape()
                            .stroke(.white.opacity(0.16), lineWidth: 0.75)
                    }
                }
                .overlay {
                    if isDropTargeted {
                        ThumbNotchPocketShape()
                            .stroke(.white.opacity(0.9), lineWidth: 2.2)
                    }
                }
                .shadow(
                    color: theme.shadowColor.opacity(expandProgress > 0 ? 0.34 : 0.24),
                    radius: expandProgress > 0 ? 16 : 10,
                    x: 0,
                    y: expandProgress > 0 ? 12 : 7
                )

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Text(String(format: "%02d", index + 1))
                        .font(.system(size: style == .featured ? 11 : 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.primaryTextColor.opacity(0.95))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(theme.primaryTextColor.opacity(theme.indexStrokeOpacity), lineWidth: 1)
                        )

                    if let dot = theme.accentDotColor {
                        Circle()
                            .fill(dot)
                            .frame(width: 6, height: 6)
                    }

                    Spacer()

                    if isDropTargeted {
                        Text("松手归档")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(theme.primaryTextColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(theme.primaryTextColor.opacity(0.18), in: Capsule())
                    }
                }

                Spacer()

                Text(folder.name)
                    .font(.system(size: style == .featured ? 17 : 15, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(theme.primaryTextColor)
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.system(size: style == .featured ? 12 : 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(theme.primaryTextColor.opacity(theme.secondaryTextOpacity))
                    .padding(.top, 2)
            }
            .padding(style == .featured ? 16 : 13)
        }
    }
}

// MARK: - Image 2 Tabbed Folder Shape & Side-Pull Folder Row Card

struct FolderTabShape: Shape {
    var cornerRadius: CGFloat = 14
    var tabHeight: CGFloat = 13

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let r = min(cornerRadius, min(w, h) * 0.16)
        let tabRight = w * 0.36
        let stepWidth: CGFloat = 20

        var p = Path()
        p.move(to: CGPoint(x: r, y: 0))
        p.addLine(to: CGPoint(x: tabRight, y: 0))
        p.addCurve(
            to: CGPoint(x: tabRight + stepWidth, y: tabHeight),
            control1: CGPoint(x: tabRight + stepWidth * 0.45, y: 0),
            control2: CGPoint(x: tabRight + stepWidth * 0.55, y: tabHeight)
        )
        p.addLine(to: CGPoint(x: w - r, y: tabHeight))
        p.addQuadCurve(to: CGPoint(x: w, y: tabHeight + r), control: CGPoint(x: w, y: tabHeight))
        p.addLine(to: CGPoint(x: w, y: h - r))
        p.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: r, y: h))
        p.addQuadCurve(to: CGPoint(x: 0, y: h - r), control: CGPoint(x: 0, y: h))
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: 0, y: 0))
        p.closeSubpath()
        return p
    }
}

struct BauhausSidePullFolderCard: View {
    let index: Int
    let title: String
    let subtitle: String
    let badgeText: String?
    let theme: BauhausPocketTheme
    let items: [CollectedItem]
    var isPressed: Bool = false

    private var previewItems: [CollectedItem] {
        let sorted = items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
        return Array(sorted.prefix(3))
    }

    var body: some View {
        GeometryReader { geo in
            let folderWidth = geo.size.width * 0.62
            let printsZoneWidth = geo.size.width * 0.44

            ZStack(alignment: .leading) {
                // Right-fanned archival prints emerging behind right edge of folder (matching Image 2)
                sidePrintsStack(zoneWidth: printsZoneWidth, folderHeight: geo.size.height)
                    .frame(width: printsZoneWidth, height: geo.size.height, alignment: .trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 4)

                // Back folder flap peeking behind tab
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.backColor)
                    .frame(width: folderWidth - 6, height: geo.size.height - 16)
                    .offset(x: 4, y: 2)

                // Matte opaque Bauhaus Tabbed Folder Body (front)
                ZStack(alignment: .topLeading) {
                    FolderTabShape(cornerRadius: 14, tabHeight: 13)
                        .fill(
                            LinearGradient(
                                colors: [theme.topColor, theme.bottomColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            FolderTabShape(cornerRadius: 14, tabHeight: 13)
                                .stroke(.white.opacity(theme.topHighlightOpacity * 0.7), lineWidth: 1)
                        )
                        .shadow(color: theme.shadowColor.opacity(0.24), radius: 10, x: 0, y: 6)

                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(String(format: "%02d", index + 1))
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.bottomColor)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3.5)
                                .background(Color.white, in: Capsule())

                            if let badgeText, !badgeText.isEmpty {
                                Text(badgeText)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.primaryTextColor.opacity(0.92))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(theme.primaryTextColor.opacity(0.16), in: Capsule())
                            }
                        }
                        .padding(.top, 16)

                        Spacer()

                        Text(title)
                            .font(.system(size: 17, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(theme.primaryTextColor)
                            .lineLimit(1)

                        Text(subtitle)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.primaryTextColor.opacity(theme.secondaryTextOpacity))
                            .padding(.top, 2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
                .frame(width: folderWidth, height: geo.size.height)
                .scaleEffect(isPressed ? 0.975 : 1.0, anchor: .leading)
                .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isPressed)
            }
        }
        .frame(height: 132)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func sidePrintsStack(zoneWidth: CGFloat, folderHeight: CGFloat) -> some View {
        let previews = previewItems
        let cardW: CGFloat = min(90, zoneWidth * 0.56)
        let cardH: CGFloat = folderHeight * 0.74
        let spread: CGFloat = isPressed ? 10 : 0

        ZStack {
            if previews.count > 2 {
                sidePrintCard(for: previews[2], width: cardW, height: cardH)
                    .rotationEffect(.degrees(10 + Double(spread) * 0.35))
                    .offset(x: 6 + spread * 0.6, y: 5)
            }
            if previews.count > 1 {
                sidePrintCard(for: previews[1], width: cardW, height: cardH)
                    .rotationEffect(.degrees(4 + Double(spread) * 0.2))
                    .offset(x: -14 + spread * 0.3, y: 2)
            }
            if let first = previews.first {
                sidePrintCard(for: first, width: cardW, height: cardH)
                    .rotationEffect(.degrees(-2))
                    .offset(x: -36, y: 0)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isPressed)
    }

    @ViewBuilder
    private func sidePrintCard(for item: CollectedItem, width: CGFloat, height: CGFloat) -> some View {
        let localCover = item.coverLocalPath ?? item.mediaItems.first?.localImagePath
        let remoteCover = item.coverRemoteURL ?? item.mediaItems.first?.remoteImageURL
        let hasVisualCover = localCover != nil || remoteCover != nil

        Group {
            if hasVisualCover {
                CachedLocalImage(
                    localPath: localCover,
                    remoteURL: remoteCover,
                    contentMode: .fill,
                    maxPixelSize: 320
                )
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.platform.displayName.uppercased())
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.topColor)
                    Text(item.title.isEmpty ? item.displayExcerpt : item.title)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color(bauhausHex: 0x14171B))
                        .lineLimit(4)
                    Spacer(minLength: 0)
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(bauhausHex: 0xFAFBFA))
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
        .padding(3.5)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 6, x: 1, y: 3)
    }
}

// MARK: - Dashed New Folder Card

struct BauhausNewFolderCard: View {
    var compact: Bool = true

    var body: some View {
        ZStack {
            ThumbNotchPocketShape()
                .fill(SwissEditorialPalette.cardSurface.opacity(0.76))
                .overlay(
                    ThumbNotchPocketShape()
                        .stroke(
                            Color.primary.opacity(0.24),
                            style: StrokeStyle(lineWidth: 1.3, dash: [6, 5])
                        )
                )

            VStack(spacing: 6) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: compact ? 20 : 24, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.78))
                Text("新建收藏夹")
                    .font(.system(size: compact ? 13 : 14.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                if !compact {
                    Text("自动匹配现代包豪斯四色档案袋")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
        .aspectRatio(320.0 / 176.0, contentMode: .fit)
        .padding(.top, compact ? 34 : 14)
        .contentShape(Rectangle())
    }
}

// MARK: - Notion 2.2 Architectural Dot-Grid Canvas Backdrop

struct BauhausDotGridBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            (colorScheme == .dark ? Color(bauhausHex: 0x101317) : Color(bauhausHex: 0xFAFBFA))
                .ignoresSafeArea()

            Canvas { context, size in
                let step: CGFloat = 20
                let dotColor = colorScheme == .dark
                    ? Color.white.opacity(0.08)
                    : Color(bauhausHex: 0x14171B).opacity(0.095)

                var y: CGFloat = 10
                while y < size.height {
                    var x: CGFloat = 10
                    while x < size.width {
                        let rect = CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)
                        context.fill(Path(ellipseIn: rect), with: .color(dotColor))
                        x += step
                    }
                    y += step
                }
            }
            .ignoresSafeArea()
        }
    }
}

fileprivate extension Color {
    init(bauhausHex: UInt32) {
        self.init(
            red: Double((bauhausHex >> 16) & 0xFF) / 255.0,
            green: Double((bauhausHex >> 8) & 0xFF) / 255.0,
            blue: Double(bauhausHex & 0xFF) / 255.0
        )
    }
}

// MARK: - Slanted Tapered Cabinet Geometry & Resting Tier View (v2.3)

enum SlantedCabinetMetrics {
    static let tierStep: CGFloat = 104
    static let tierHeight: CGFloat = 154
    static let lipTop: CGFloat = 84
    static let lipHeight: CGFloat = 72
    static let pocketBottom: CGFloat = 150
    static let uClear: CGFloat = 0.36
    static let horizontalPadding: CGFloat = 16
    static let cardSpacing: CGFloat = 10

    struct RestSlot {
        let xFraction: CGFloat
        let yLocal: CGFloat
        let scale: CGFloat
    }

    static let visibleRestSlots: [RestSlot] = [
        RestSlot(xFraction: 28.0 / 358.0, yLocal: 34, scale: 0.72),
        RestSlot(xFraction: 128.0 / 358.0, yLocal: 42, scale: 0.74),
        RestSlot(xFraction: 226.0 / 358.0, yLocal: 50, scale: 0.76)
    ]

    static let hiddenXLaneFractions: [CGFloat] = [
        40.0 / 358.0,
        130.0 / 358.0,
        220.0 / 358.0
    ]

    static func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        min(max(v, lo), hi)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    static func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        guard edge1 != edge0 else { return x >= edge1 ? 1 : 0 }
        let t = clamp((x - edge0) / (edge1 - edge0), 0, 1)
        return t * t * (3 - 2 * t)
    }

    static func bellSpeed(_ u: CGFloat) -> CGFloat {
        let clamped = clamp(u, 0, 1)
        return 4 * clamped * (1 - clamped)
    }

    static func tabWidth(for tierWidth: CGFloat, title: String = "", itemCount: Int = 0) -> CGFloat {
        if title.isEmpty {
            return clamp(tierWidth * 0.35, 118, 140)
        }
        var cjk: CGFloat = 0
        var ascii: CGFloat = 0
        for ch in title {
            if ch.isASCII {
                ascii += 1
            } else {
                cjk += 1
            }
        }
        let countLen = CGFloat("共\(itemCount)条".count)
        let est = cjk * 13.0 + ascii * 7.6 + countLen * 8.5 + 36
        return clamp(est, 128, min(tierWidth * 0.62, 224))
    }

    static func tabStartX(tabPos: Int, tierWidth: CGFloat, tabWidth: CGFloat? = nil) -> CGFloat {
        let slot = ((tabPos % 5) + 5) % 5
        let tabW = tabWidth ?? self.tabWidth(for: tierWidth)
        let minX: CGFloat = 10
        let maxX = max(minX, tierWidth - 10 - tabW)
        return minX + (maxX - minX) * (CGFloat(slot) / 4.0)
    }

    static func restSlot(
        index: Int,
        visibleCount: Int,
        tierWidth: CGFloat,
        colWidth: CGFloat
    ) -> (xLocal: CGFloat, yLocal: CGFloat, scale: CGFloat) {
        if index >= 3 {
            return (
                xLocal: tierWidth * hiddenXLaneFractions[index % hiddenXLaneFractions.count],
                yLocal: lipTop + 12,
                scale: 0.72
            )
        }
        if visibleCount <= 1 {
            let scale: CGFloat = 0.76
            let centeredX = max(16, (tierWidth - colWidth * scale) * 0.5)
            return (xLocal: centeredX, yLocal: 40, scale: scale)
        }
        if visibleCount == 2 {
            let xFrac: CGFloat = (index == 0) ? 0.14 : 0.54
            let yLocal: CGFloat = (index == 0) ? 38 : 46
            let scale: CGFloat = (index == 0) ? 0.74 : 0.76
            return (xLocal: tierWidth * xFrac, yLocal: yLocal, scale: scale)
        }
        let slot = visibleRestSlots[index]
        return (xLocal: tierWidth * slot.xFraction, yLocal: slot.yLocal, scale: slot.scale)
    }

    static func masonryCardWidth(for screenWidth: CGFloat) -> CGFloat {
        let gridWidth = max(screenWidth - horizontalPadding * 2, 240)
        return (gridWidth - cardSpacing) * 0.5
    }

    static func estimatedCardHeight(for item: CollectedItem, colWidth: CGFloat) -> CGFloat {
        let hasCover = item.coverLocalPath != nil
            || item.coverRemoteURL != nil
            || item.mediaItems.first?.localImagePath != nil
            || item.mediaItems.first?.remoteImageURL != nil
        if hasCover {
            return colWidth / max(item.coverAspectRatio, 0.45) + 84
        }
        return 132
    }
}

struct SlantedCabinetBackplateShape: Shape {
    var tabPos: Int
    var customTabWidth: CGFloat? = nil

    var animatableData: Double {
        get { Double(tabPos) }
        set { tabPos = Int(newValue.rounded()) }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let tabW = customTabWidth ?? SlantedCabinetMetrics.tabWidth(for: w)
        let tx = SlantedCabinetMetrics.tabStartX(tabPos: tabPos, tierWidth: w, tabWidth: tabW)
        let txEnd = min(w - 10, tx + tabW)

        var p = Path()
        if tx <= 38 {
            p.move(to: CGPoint(x: 4, y: 38))
            p.addLine(to: CGPoint(x: 4, y: 14))
            p.addCurve(to: CGPoint(x: 18, y: 2), control1: CGPoint(x: 4, y: 6), control2: CGPoint(x: 9, y: 2))
            p.addLine(to: CGPoint(x: txEnd - 10, y: 2))
            if txEnd < w - 38 {
                p.addCurve(
                    to: CGPoint(x: txEnd + 8, y: 18),
                    control1: CGPoint(x: txEnd - 2, y: 2),
                    control2: CGPoint(x: txEnd + 2, y: 8)
                )
                p.addCurve(
                    to: CGPoint(x: txEnd + 21, y: 25),
                    control1: CGPoint(x: txEnd + 11, y: 23),
                    control2: CGPoint(x: txEnd + 15, y: 25)
                )
            }
        } else {
            p.move(to: CGPoint(x: 4, y: 38))
            p.addCurve(to: CGPoint(x: 20, y: 25), control1: CGPoint(x: 4, y: 29), control2: CGPoint(x: 10, y: 25))
            p.addLine(to: CGPoint(x: tx - 21, y: 25))
            p.addCurve(
                to: CGPoint(x: tx - 8, y: 18),
                control1: CGPoint(x: tx - 15, y: 25),
                control2: CGPoint(x: tx - 11, y: 23)
            )
            p.addCurve(
                to: CGPoint(x: tx + 10, y: 2),
                control1: CGPoint(x: tx - 2, y: 8),
                control2: CGPoint(x: tx + 2, y: 2)
            )
            p.addLine(to: CGPoint(x: txEnd - 10, y: 2))
            if txEnd < w - 38 {
                p.addCurve(
                    to: CGPoint(x: txEnd + 8, y: 18),
                    control1: CGPoint(x: txEnd - 2, y: 2),
                    control2: CGPoint(x: txEnd + 2, y: 8)
                )
                p.addCurve(
                    to: CGPoint(x: txEnd + 21, y: 25),
                    control1: CGPoint(x: txEnd + 11, y: 23),
                    control2: CGPoint(x: txEnd + 15, y: 25)
                )
            }
        }

        if txEnd >= w - 38 {
            p.addLine(to: CGPoint(x: w - 18, y: 2))
            p.addCurve(to: CGPoint(x: w - 4, y: 14), control1: CGPoint(x: w - 9, y: 2), control2: CGPoint(x: w - 4, y: 6))
            p.addLine(to: CGPoint(x: w - 4, y: 38))
        } else {
            p.addLine(to: CGPoint(x: w - 20, y: 25))
            p.addCurve(to: CGPoint(x: w - 4, y: 38), control1: CGPoint(x: w - 10, y: 25), control2: CGPoint(x: w - 4, y: 29))
        }

        p.addLine(to: CGPoint(x: w - 12, y: h - 12))
        p.addCurve(to: CGPoint(x: w - 25, y: h - 3), control1: CGPoint(x: w - 13, y: h - 6), control2: CGPoint(x: w - 18, y: h - 3))
        p.addLine(to: CGPoint(x: 25, y: h - 3))
        p.addCurve(to: CGPoint(x: 12, y: h - 12), control1: CGPoint(x: 18, y: h - 3), control2: CGPoint(x: 13, y: h - 6))
        p.closeSubpath()
        return p
    }
}

struct SlantedCabinetFrontLipShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: 5, y: 11))
        p.addCurve(to: CGPoint(x: 18, y: 0), control1: CGPoint(x: 4, y: 4), control2: CGPoint(x: 9, y: 0))
        p.addLine(to: CGPoint(x: w - 18, y: 0))
        p.addCurve(to: CGPoint(x: w - 5, y: 11), control1: CGPoint(x: w - 9, y: 0), control2: CGPoint(x: w - 4, y: 4))
        p.addLine(to: CGPoint(x: w - 12, y: h - 13))
        p.addCurve(to: CGPoint(x: w - 25, y: h - 4), control1: CGPoint(x: w - 13, y: h - 7), control2: CGPoint(x: w - 18, y: h - 4))
        p.addLine(to: CGPoint(x: 25, y: h - 4))
        p.addCurve(to: CGPoint(x: 12, y: h - 13), control1: CGPoint(x: 18, y: h - 4), control2: CGPoint(x: 13, y: h - 7))
        p.closeSubpath()
        return p
    }
}

struct SlantedCabinetBackplateView: View {
    let tabPos: Int
    let title: String
    let itemCount: Int
    let theme: BauhausPocketTheme
    let tierWidth: CGFloat

    var body: some View {
        let tabW = SlantedCabinetMetrics.tabWidth(for: tierWidth, title: title, itemCount: itemCount)
        let tabX = SlantedCabinetMetrics.tabStartX(tabPos: tabPos, tierWidth: tierWidth, tabWidth: tabW)

        ZStack(alignment: .topLeading) {
            SlantedCabinetBackplateShape(tabPos: tabPos, customTabWidth: tabW)
                .fill(theme.backColor)
                .overlay(
                    SlantedCabinetBackplateShape(tabPos: tabPos, customTabWidth: tabW)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1.1)
                )
                .shadow(color: .black.opacity(0.08), radius: 8, y: -2)
                .shadow(color: .black.opacity(0.08), radius: 12, y: 6)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text("共\(itemCount)条")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .opacity(0.80)
            }
            .padding(.horizontal, 10)
            .foregroundStyle(theme.primaryTextColor)
            .frame(width: tabW, height: 22)
            .offset(x: tabX, y: 5)
        }
        .frame(width: tierWidth, height: SlantedCabinetMetrics.tierHeight, alignment: .topLeading)
    }
}

struct SlantedCabinetFrontLipView: View {
    let theme: BauhausPocketTheme
    let tierWidth: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            SlantedCabinetFrontLipShape()
                .fill(
                    LinearGradient(
                        colors: [theme.topColor, theme.bottomColor],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    SlantedCabinetFrontLipShape()
                        .stroke(Color.black.opacity(0.08), lineWidth: 0.8)
                )
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(theme.topHighlightOpacity))
                        .frame(height: 1.2)
                        .padding(.horizontal, 12)
                        .padding(.top, 1)
                }
        }
        .frame(width: tierWidth, height: SlantedCabinetMetrics.lipHeight)
        .shadow(color: .black.opacity(0.14), radius: 5, y: -2)
        .shadow(color: theme.shadowColor.opacity(0.22), radius: 10, y: 6)
    }
}

struct SlantedCabinetFolderTierView: View {
    let index: Int
    let title: String
    let theme: BauhausPocketTheme
    let items: [CollectedItem]
    let tierWidth: CGFloat
    var totalCountOverride: Int? = nil
    var preSortedPreviews: [CollectedItem]? = nil

    private var previewItems: [CollectedItem] {
        if let preSortedPreviews {
            return preSortedPreviews
        }
        let sorted = items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
        return Array(sorted.prefix(3))
    }

    var body: some View {
        let colWidth = SlantedCabinetMetrics.masonryCardWidth(for: tierWidth + SlantedCabinetMetrics.horizontalPadding * 2)
        let displayedCount = totalCountOverride ?? items.count

        ZStack(alignment: .topLeading) {
            SlantedCabinetBackplateView(
                tabPos: index % 5,
                title: title,
                itemCount: displayedCount,
                theme: theme,
                tierWidth: tierWidth
            )
            .zIndex(1)

            ZStack(alignment: .topLeading) {
                ForEach(Array(previewItems.enumerated()), id: \.element.id) { slotIdx, item in
                    let slot = SlantedCabinetMetrics.restSlot(
                        index: slotIdx,
                        visibleCount: previewItems.count,
                        tierWidth: tierWidth,
                        colWidth: colWidth
                    )
                    CollectionCardView(item: item, fixedWidth: colWidth)
                        .frame(width: colWidth, alignment: .top)
                        .scaleEffect(slot.scale, anchor: .topLeading)
                        .offset(x: slot.xLocal, y: slot.yLocal)
                        .zIndex(Double(2 + (previewItems.count - slotIdx)))
                }
            }
            .frame(width: tierWidth, height: SlantedCabinetMetrics.pocketBottom, alignment: .topLeading)
            .clipped()
            .zIndex(2)

            SlantedCabinetFrontLipView(theme: theme, tierWidth: tierWidth)
                .offset(y: SlantedCabinetMetrics.lipTop)
                .zIndex(14)
        }
        .frame(width: tierWidth, height: SlantedCabinetMetrics.tierHeight, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

// MARK: - v2.6.0 Clean Bento Collage Collection Cards & Smart Pills

enum BentoGridMetrics {
    static let horizontalPadding: CGFloat = 16
    static let gridSpacing: CGFloat = 12
    static let cardCornerRadius: CGFloat = 20
    static let cardPadding: CGFloat = 10
    static let collageSpacing: CGFloat = 5
    static let largeSlotCornerRadius: CGFloat = 12
    static let smallSlotCornerRadius: CGFloat = 10
    static let footerTopSpacing: CGFloat = 10
    static let footerHeight: CGFloat = 22
    static let bottomPadding: CGFloat = 12

    static func cardWidth(for screenWidth: CGFloat) -> CGFloat {
        let usable = max(screenWidth - horizontalPadding * 2, 260)
        return floor((usable - gridSpacing) * 0.5)
    }

    static func collageHeight(for cardWidth: CGFloat) -> CGFloat {
        let innerW = max(cardWidth - cardPadding * 2, 100)
        return round(innerW * 0.94)
    }

    static func cardHeight(for cardWidth: CGFloat) -> CGFloat {
        cardPadding + collageHeight(for: cardWidth) + footerTopSpacing + footerHeight + bottomPadding
    }

    /// Exact local slot frames inside `BentoCollectionCardView` for 1, 2, or 3+ items.
    /// Shared identically by both the resting card UI and the 120fps CoreAnimation unfold stage!
    static func collageSlotRects(count: Int, cardWidth: CGFloat) -> [(rect: CGRect, cornerRadius: CGFloat)] {
        let pad = cardPadding
        let innerW = max(cardWidth - pad * 2, 100)
        let innerH = collageHeight(for: cardWidth)
        let gap = collageSpacing

        if count <= 0 {
            return []
        }
        if count == 1 {
            return [(CGRect(x: pad, y: pad, width: innerW, height: innerH), largeSlotCornerRadius)]
        }
        if count == 2 {
            let halfW = floor((innerW - gap) * 0.5)
            let rightW = innerW - gap - halfW
            return [
                (CGRect(x: pad, y: pad, width: halfW, height: innerH), largeSlotCornerRadius),
                (CGRect(x: pad + halfW + gap, y: pad, width: rightW, height: innerH), largeSlotCornerRadius)
            ]
        }
        // Classic 3-photo Bento collage: 1 tall left hero (~56%) + 2 stacked right squares (~44%)
        let leftW = floor((innerW - gap) * 0.56)
        let rightW = innerW - gap - leftW
        let topH = floor((innerH - gap) * 0.5)
        let bottomH = innerH - gap - topH
        return [
            (CGRect(x: pad, y: pad, width: leftW, height: innerH), largeSlotCornerRadius),
            (CGRect(x: pad + leftW + gap, y: pad, width: rightW, height: topH), smallSlotCornerRadius),
            (CGRect(x: pad + leftW + gap, y: pad + topH + gap, width: rightW, height: bottomH), smallSlotCornerRadius)
        ]
    }
}

struct BentoSmartPillView: View {
    let iconName: String
    let title: String
    let count: Int
    var isDropTargeted: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary.opacity(0.86))
                .frame(width: 20)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text("\(count)")
                .font(.system(size: 15, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(SwissEditorialPalette.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? SwissEditorialPalette.persimmon : SwissEditorialPalette.hairline,
                    lineWidth: isDropTargeted ? 1.6 : 0.6
                )
        )
        .shadow(color: .black.opacity(0.038), radius: 8, x: 0, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct BentoCollageThumbnailView: View {
    let item: CollectedItem
    let size: CGSize
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    private var localCover: String? {
        item.coverLocalPath ?? item.mediaItems.first?.localImagePath
    }

    private var remoteCover: String? {
        item.coverRemoteURL ?? item.mediaItems.first?.remoteImageURL
    }

    private var hasVisualCover: Bool {
        localCover != nil || remoteCover != nil
    }

    var body: some View {
        Group {
            if hasVisualCover {
                CachedLocalImage(
                    localPath: localCover,
                    remoteURL: remoteCover,
                    contentMode: .fill,
                    maxPixelSize: 420
                )
                .frame(width: size.width, height: size.height)
                .clipped()
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.platform.displayName)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? item.displayExcerpt : item.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.88))
                        .lineLimit(size.height > 90 ? 5 : 3)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .background(colorScheme == .dark ? Color.white.opacity(0.07) : Color(bauhausHex: 0xF3F3F0))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5)
        )
    }
}

struct BentoCollectionCardView: View {
    let title: String
    let items: [CollectedItem]
    let cardWidth: CGFloat
    var totalCountOverride: Int? = nil
    var preSortedPreviews: [CollectedItem]? = nil
    var isDropTargeted: Bool = false
    var hideCollageThumbnails: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var previewItems: [CollectedItem] {
        if let preSortedPreviews {
            return Array(preSortedPreviews.prefix(3))
        }
        let sorted = items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.createdAt > rhs.createdAt
        }
        return Array(sorted.prefix(3))
    }

    var body: some View {
        let previews = previewItems
        let displayedCount = totalCountOverride ?? items.count
        let collageH = BentoGridMetrics.collageHeight(for: cardWidth)
        let totalH = BentoGridMetrics.cardHeight(for: cardWidth)
        let slots = BentoGridMetrics.collageSlotRects(count: previews.count, cardWidth: cardWidth)

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous)
                .fill(SwissEditorialPalette.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? SwissEditorialPalette.persimmon : SwissEditorialPalette.hairline,
                            lineWidth: isDropTargeted ? 1.8 : 0.6
                        )
                )
                .shadow(color: .black.opacity(0.045), radius: 10, x: 0, y: 4)

            if !hideCollageThumbnails {
                if previews.isEmpty {
                    RoundedRectangle(cornerRadius: BentoGridMetrics.largeSlotCornerRadius, style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color(bauhausHex: 0xF3F3F0))
                        .overlay {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(width: max(cardWidth - BentoGridMetrics.cardPadding * 2, 100), height: collageH)
                        .offset(x: BentoGridMetrics.cardPadding, y: BentoGridMetrics.cardPadding)
                } else {
                    ForEach(Array(zip(previews.indices, previews)), id: \.1.id) { idx, item in
                        if idx < slots.count {
                            let slot = slots[idx]
                            BentoCollageThumbnailView(
                                item: item,
                                size: slot.rect.size,
                                cornerRadius: slot.cornerRadius
                            )
                            .offset(x: slot.rect.minX, y: slot.rect.minY)
                        }
                    }
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("\(displayedCount)")
                    .font(.system(size: 15, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, BentoGridMetrics.cardPadding + 4)
            .frame(width: cardWidth, height: BentoGridMetrics.footerHeight, alignment: .center)
            .offset(y: BentoGridMetrics.cardPadding + collageH + BentoGridMetrics.footerTopSpacing)
        }
        .frame(width: cardWidth, height: totalH, alignment: .topLeading)
        .contentShape(RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous))
    }
}

struct BentoNewFolderCardView: View {
    let cardWidth: CGFloat

    var body: some View {
        let totalH = BentoGridMetrics.cardHeight(for: cardWidth)

        ZStack {
            RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous)
                .fill(SwissEditorialPalette.cardSurface.opacity(0.72))
            RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(0.16),
                    style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])
                )

            VStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("新建收藏夹")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: cardWidth, height: totalH)
        .contentShape(RoundedRectangle(cornerRadius: BentoGridMetrics.cardCornerRadius, style: .continuous))
    }
}
