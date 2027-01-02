import SwiftUI

/// 设置页卡片：白底、细描边、圆角，无阴影（2026-12-02 用户明确要求）。
struct SettingsCard<Content: View>: View {
    let title: String
    private let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.secondary)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// 细进度条。填充用 ink，不用彩色。
struct ProgressBar: View {
    let done: Int
    let total: Int

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(done) / Double(total)))
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hairline)
                Capsule()
                    .fill(Palette.ink)
                    .frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 3)
        .accessibilityLabel("完成进度 \(done) / \(total)")
    }
}

/// 分组标题：一个小圆点 + 组名 + 收起三角，条数右对齐（参考截图 `Inbox    4`）。
struct GroupHeaderView: View {
    let title: String
    let dotColor: Color
    let count: Int
    var isCollapsed: Bool = false
    var onToggle: (() -> Void)?

    init(group: TaskGroup, count: Int, isCollapsed: Bool = false, onToggle: (() -> Void)? = nil) {
        self.title = group.displayName
        switch group {
        case .important: self.dotColor = Palette.accent
        case .normal: self.dotColor = Palette.secondary
        case .watching: self.dotColor = Palette.tertiary
        }
        self.count = count
        self.isCollapsed = isCollapsed
        self.onToggle = onToggle
    }

    /// 回看用的自定义标题（完成 / 未完成），没有折叠交互。
    init(title: String, dotColor: Color, count: Int) {
        self.title = title
        self.dotColor = dotColor
        self.count = count
    }

    var body: some View {
        Button {
            onToggle?()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(self.dotColor)
                    .frame(width: Metrics.dot, height: Metrics.dot)
                Text(title)
                    .font(Typo.groupLabel)
                    .tracking(1)
                    .foregroundStyle(Palette.secondary)
                if onToggle != nil {
                    Icon(icon: isCollapsed ? .caretRight : .caretDown, size: 9, color: Palette.tertiary)
                }
                Spacer(minLength: 0)
                Text("\(count)")
                    .font(Typo.groupCount)
                    .foregroundStyle(Palette.secondary)
            }
            .padding(.top, 16)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isCollapsed ? "展开「\(title)」" : "收起「\(title)」")
    }
}

/// 空态。写清楚下一步该干什么，不给空白页。
struct EmptyStateView: View {
    enum Kind {
        case todayEmpty(() -> Void)
        case futureEmpty
        case noRecord(startText: String?)
        case allDone(doneCount: Int)
    }

    let kind: Kind
    var onShowDone: (() -> Void)?

    var body: some View {
        VStack(spacing: 5) {
            switch kind {
            case .todayEmpty(let plan):
                title("今天还没安排")
                Button("安排今天", action: plan)
                    .buttonStyle(.plain)
                    .font(Typo.input)
                    .foregroundStyle(Palette.pen)
                    .padding(.vertical, 4)
            case .futureEmpty:
                title("这天还没排事情")
                line("直接输入，提前把要做的事排进来。")
                line("到那天它会出现在清单里。")
            case .noRecord(let startText):
                title("这天没有记录")
                line(startText ?? "从开始用的那天起，每天都会留一份。")
                line("记录只记排了几条、做完几条。")
            case .allDone(let doneCount):
                title("都做完了")

                if doneCount > 0 {
                    Button("显示已完成的 \(doneCount) 条") { onShowDone?() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.pen)
                        .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 16)
        .multilineTextAlignment(.center)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundStyle(Palette.secondary)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Palette.tertiary)
    }
}

/// 底部输入框左边的分组开关：点一下切换 正常 → 重点 → 关注 → 正常。
struct GroupToggle: View {
    @Binding var selected: TaskGroup

    var body: some View {
        Button {
            selected = selected.next
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: Metrics.dot, height: Metrics.dot)
                Text(selected.displayName)
                    .font(.system(size: 12, weight: selected == .important ? .semibold : .regular))
                    .foregroundStyle(textColor)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(selected == .important ? Palette.accentTint : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(
                        selected == .important ? Palette.accent.opacity(0.45) : Palette.hairline,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .help("点一下切换：正常 → 重点 → 关注")
        .accessibilityLabel("分组：\(selected.displayName)。点一下切到下一档")
    }

    private var dotColor: Color {
        switch selected {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }

    private var textColor: Color {
        switch selected {
        case .important: return Palette.accent
        case .normal: return Palette.secondary
        case .watching: return Palette.tertiary
        }
    }
}
