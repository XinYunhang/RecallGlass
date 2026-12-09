import SwiftUI
import UIKit

// MARK: - Bauhaus 4-Color System (Palette 3 · Modern Swiss Bauhaus)

enum BauhausPocketTheme: String, CaseIterable, Identifiable {
    case persimmon
    case klein
    case matcha
    case graphite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .persimmon: return "国际柿子橙"
        case .klein: return "克莱因蓝"
        case .matcha: return "鲜抹茶青"
        case .graphite: return "极夜黑"
        }
    }

    var storageHex: String {
        switch self {
        case .persimmon: return "#EE642E"
        case .klein: return "#295BF0"
        case .matcha: return "#BAD83E"
        case .graphite: return "#22272D"
        }
    }

    var topColor: Color {
        switch self {
        case .persimmon: return Color(bauhausHex: 0xEE642E)
        case .klein: return Color(bauhausHex: 0x295BF0)
        case .matcha: return Color(bauhausHex: 0xBAD83E)
        case .graphite: return Color(bauhausHex: 0x22272D)
        }
    }

    var bottomColor: Color {
        switch self {
        case .persimmon: return Color(bauhausHex: 0xDF511D)
        case .klein: return Color(bauhausHex: 0x1E4AD4)
        case .matcha: return Color(bauhausHex: 0xA5C52B)
        case .graphite: return Color(bauhausHex: 0x14171B)
        }
    }

    var backColor: Color {
        switch self {
        case .persimmon: return Color(bauhausHex: 0xD14615)
        case .klein: return Color(bauhausHex: 0x173BB5)
        case .matcha: return Color(bauhausHex: 0x92B11F)
        case .graphite: return Color(bauhausHex: 0x0E1114)
        }
    }

    var primaryTextColor: Color {
        self == .matcha ? Color(bauhausHex: 0x14171B) : .white
    }

    var secondaryTextOpacity: Double {
        switch self {
        case .persimmon: return 0.82
        case .klein: return 0.80
        case .matcha: return 0.70
        case .graphite: return 0.72
        }
    }

    var indexStrokeOpacity: Double {
        switch self {
        case .persimmon, .klein: return 0.55
        case .matcha, .graphite: return 0.45
        }
    }

    var topHighlightOpacity: Double {
        switch self {
        case .persimmon: return 0.36
        case .klein: return 0.34
        case .matcha: return 0.52
        case .graphite: return 0.26
        }
    }

    var shadowColor: Color {
        switch self {
        case .persimmon: return Color(red: 186 / 255, green: 62 / 255, blue: 18 / 255)
        case .klein: return Color(red: 26 / 255, green: 64 / 255, blue: 196 / 255)
        case .matcha: return Color(red: 116 / 255, green: 144 / 255, blue: 20 / 255)
        case .graphite: return Color.black
        }
    }

    var accentDotColor: Color? {
        self == .graphite ? Color(bauhausHex: 0xEE642E) : nil
    }

    static func resolve(colorHex: String, fallbackIndex: Int) -> BauhausPocketTheme {
        let normalized = colorHex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch normalized {
        case "#EE642E", "#DF511D": return .persimmon
        case "#295BF0", "#1E4AD4": return .klein
        case "#BAD83E", "#A5C52B": return .matcha
        case "#22272D", "#14171B": return .graphite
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
                    contentMode: .fill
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

// MARK: - Dashed New Folder Card

struct BauhausNewFolderCard: View {
    var compact: Bool = true

    var body: some View {
        ZStack {
            ThumbNotchPocketShape()
                .fill(.ultraThinMaterial)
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
