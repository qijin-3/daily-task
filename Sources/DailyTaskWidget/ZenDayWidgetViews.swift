import SwiftUI
import WidgetKit
import DailyTaskKit

/// 小组件的颜色与字号跟随 design.md：白底、近黑字、一个红点；深色单独取值。
struct ZenDayWidgetTheme {
    let paper: Color
    let ink: Color
    let secondary: Color
    let tertiary: Color
    let accent: Color

    init(_ scheme: ColorScheme) {
        if scheme == .dark {
            paper = Color(red: 0x13 / 255, green: 0x13 / 255, blue: 0x15 / 255)
            ink = Color(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF4 / 255)
            secondary = Color(red: 0x9B / 255, green: 0x9B / 255, blue: 0xA0 / 255)
            tertiary = Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x74 / 255)
            accent = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
        } else {
            paper = .white
            ink = Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x12 / 255)
            secondary = Color(red: 0x8A / 255, green: 0x8A / 255, blue: 0x8E / 255)
            tertiary = Color(red: 0xB0 / 255, green: 0xB0 / 255, blue: 0xB5 / 255)
            accent = Color(red: 0xFF / 255, green: 0x3B / 255, blue: 0x30 / 255)
        }
    }
}

struct ZenDayWidgetView: View {
    let entry: ZenDayEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    private var theme: ZenDayWidgetTheme { ZenDayWidgetTheme(colorScheme) }
    private var maxRows: Int {
        switch family {
        case .systemSmall: return 3
        case .systemLarge: return 12
        default: return 6
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 6)
            if entry.tasks.isEmpty {
                emptyState
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(entry.tasks.prefix(maxRows))) { task in
                        ZenDayWidgetRow(task: task, theme: theme)
                    }
                }
                Spacer(minLength: 0)
                if entry.tasks.count > maxRows {
                    Text("还有 \(entry.tasks.count - maxRows) 条")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.tertiary)
                        .padding(.top, 3)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { theme.paper }
        .widgetURL(nil)
    }

    private var header: some View {
        HStack(spacing: 6) {
            // 点「今天」直接打开 App 的今日完整清单；任务圈仍是独立的勾选按钮。
            Link(destination: DailyTaskCrossProcess.openTodayURL) {
                HStack(spacing: 4) {
                    Circle()
                        .fill(theme.accent)
                        .frame(width: 5, height: 5)
                    Text("今天")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开今日清单")

            Spacer(minLength: 2)
            if entry.total > 0 {
                Text("完成 \(entry.done)/\(entry.total)")
                    .font(.system(size: 11, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(theme.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            Text("今天还没安排")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.secondary)
            Text("在今日清单里挑几条")
                .font(.system(size: 11))
                .foregroundStyle(theme.tertiary)
            Spacer(minLength: 0)
        }
    }
}

/// 一条：圆圈是可点的，点一下在完成 / 未完成之间切。
private struct ZenDayWidgetRow: View {
    let task: Task
    let theme: ZenDayWidgetTheme

    var body: some View {
        HStack(spacing: 7) {
            Button(intent: ToggleTaskIntent(taskID: task.id)) {
                ZStack {
                    if task.isDone {
                        Circle().fill(theme.secondary)
                        // 用普通文字画对勾：不依赖字体文件或系统符号，小组件快照里最稳。
                        Text("✓")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.white)
                    } else {
                        Circle().strokeBorder(theme.secondary.opacity(0.7), lineWidth: 1.4)
                    }
                }
                .frame(width: 15, height: 15)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(task.isDone ? "取消完成 \(task.title)" : "完成 \(task.title)")

            Text(task.title)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .frame(height: 21)
    }
}
