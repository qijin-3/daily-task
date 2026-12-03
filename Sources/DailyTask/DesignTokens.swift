import SwiftUI
import DailyTaskKit

// Swift 标准库里有个 TaskGroup（并发用的），这里显式指回本项目的分组类型。
typealias TaskGroup = DailyTaskKit.TaskGroup

/// 视觉参数见 design.md。白底、近黑字、一个红点；不画卡片、不用渐变。
enum Palette {
    static func hex(_ value: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }

    static func adaptive(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    static let ink = adaptive(hex(0x111112), hex(0xF2F2F4))
    static let secondary = adaptive(hex(0x8A8A8E), hex(0x9B9BA0))
    static let tertiary = adaptive(hex(0xB0B0B5), hex(0x6E6E74))
    static let hairline = adaptive(hex(0xE4E4E6), hex(0x2C2C2E))
    static let dashed = adaptive(hex(0xD9D9DC), hex(0x3A3A3D))
    static let paper = adaptive(hex(0xFFFFFF), hex(0x131315))
    static let field = adaptive(hex(0xFFFFFF), hex(0x1C1C1F))
    static let accent = adaptive(hex(0xFF3B30), hex(0xFF453A))
    static let accentTint = adaptive(hex(0xFF3B30, alpha: 0.12), hex(0xFF453A, alpha: 0.20))
    static let hover = adaptive(hex(0x111112, alpha: 0.03), hex(0xF2F2F4, alpha: 0.05))
    /// 主窗口页签的浅灰轨道底。
    static let tabTrack = adaptive(hex(0x111112, alpha: 0.05), hex(0xF2F2F4, alpha: 0.08))
    static let toastBackground = adaptive(hex(0x111112, alpha: 0.94), hex(0x2C2C2E, alpha: 0.96))
    /// 只给「同步成功」这种极小提示用，任务不用绿色。
    static let success = adaptive(hex(0x2F7D5B), hex(0x4FA37C))
    /// 实心勾圈里的对勾，深浅都用白色。
    static let checkMark = Color.white
}

enum Metrics {
    static let panelWidth: CGFloat = 380
    static let headerInset: CGFloat = 16
    static let listInset: CGFloat = 16
    static let listMaxHeight: CGFloat = 420
    static let checkbox: CGFloat = 16
    /// 实心圈里的对勾大小（约占圈直径 55%）。
    static let checkGlyph: CGFloat = 9
    /// 圆圈和标题之间的距离（2026-12-03 用户要求收紧）。
    static let checkGap: CGFloat = 8
    static let rowGap: CGFloat = 12
    static let dot: CGFloat = 6
    static let inputRadius: CGFloat = 10
}

enum Typo {
    static let hero = Font.system(size: 26, weight: .semibold)
    static let dateSmall = Font.system(size: 11.5)
    static let groupLabel = Font.system(size: 11, weight: .semibold)
    static let groupCount = Font.system(size: 11).monospacedDigit()
    static let rowTitle = Font.system(size: 14.5)
    static let rowMeta = Font.system(size: 11.5)
    static let listBar = Font.system(size: 11.5)
    static let input = Font.system(size: 13.5)
    static let hint = Font.system(size: 11.5)
    static let button = Font.system(size: 12)
    static let toast = Font.system(size: 12.5)
    static let windowTitle = Font.system(size: 15, weight: .semibold)
    /// 完成总结块的大数字和趋势行（design.md 6.12）。
    static let summaryHero = Font.system(size: 26, weight: .bold)
    static let summaryTrend = Font.system(size: 12)
}

extension View {
    /// 主窗口卡片底：白底、细描边、12pt 圆角、无阴影（design.md 6.11）。
    func cardSurface() -> some View {
        background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Palette.paper)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )
        )
    }
}

/// 虚线分隔：一行一条，横跨列表宽度。
struct DashedDivider: View {
    var inset: CGFloat = 0

    var body: some View {
        DashedLineShape()
            .stroke(Palette.dashed, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            .frame(height: 1)
            .padding(.leading, inset)
            .accessibilityHidden(true)
    }
}

struct DashedLineShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// 圆形勾选：未完成是细圈，完成是实心灰圆 + 白色对勾（2026-12-02 按 Todoist 截图改）。
struct CircleCheck: View {
    let isDone: Bool
    var isHovering: Bool = false

    var body: some View {
        ZStack {
            if isDone {
                Circle().fill(Palette.secondary)
                Icon(icon: .check, size: Metrics.checkGlyph, color: Palette.checkMark)
            } else {
                Circle()
                    .strokeBorder(isHovering ? Palette.accent : Palette.hairline, lineWidth: 1.5)
            }
        }
        .frame(width: Metrics.checkbox, height: Metrics.checkbox)
    }
}

/// 只读状态下的圆圈（过去那天的记录）。
struct PastCircle: View {
    enum Kind { case done, carried, deleted }
    let kind: Kind

    var body: some View {
        ZStack {
            switch kind {
            case .done:
                Circle().fill(Palette.secondary)
                Icon(icon: .check, size: Metrics.checkGlyph, color: Palette.checkMark)
            case .carried:
                Circle().strokeBorder(Palette.hairline, lineWidth: 1.5)
                Icon(icon: .arrowRight, size: 8, color: Palette.tertiary)
            case .deleted:
                Circle().strokeBorder(Palette.hairline, lineWidth: 1.5)
                Icon(icon: .minus, size: 9, color: Palette.tertiary)
            }
        }
        .frame(width: Metrics.checkbox, height: Metrics.checkbox)
    }
}

/// 按内容高度撑开的滚动区。
///
/// 为什么要这个：SwiftUI 的 ScrollView 没有内容高度，MenuBarExtra 按内容的
/// 「理想高度」定窗口大小，结果列表被压成 0 高——用户点开只看到标题和输入框。
/// 这里把内容真实高度量出来，给滚动区一个确定的高度。
struct AutoSizedScroll<Content: View>: View {
    var maxHeight: CGFloat = Metrics.listMaxHeight
    @ViewBuilder var content: Content

    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
                    }
                )
        }
        .frame(height: min(max(contentHeight, 1), maxHeight))
        .onPreferenceChange(ContentHeightKey.self) { height in
            if abs(height - contentHeight) > 0.5 {
                contentHeight = height
            }
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
