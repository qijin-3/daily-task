import SwiftUI
import DailyTaskKit

/// 记录：最近 30 天各排了几条、做完几条，加一张每天完成数的折线图。只读。
struct RecordScreen: View {
    @ObservedObject var model: AppModel
    let onPickDay: (DayKey) -> Void

    private var days: [DayKey] { model.recentDays }

    /// 这 7 天做完几条。只累加做完的：顺延的任务每天都会再出现，按「排了几条」累加会重复。
    private var rangeDone: Int {
        days.reduce(0) { total, day in total + (model.progress(for: day)?.done ?? 0) }
    }

    private var hasRecords: Bool {
        model.startDay != nil
    }

    /// 再往前同样长的一段做完几条；那几天完全没记录时返回 nil，趋势句不显示。
    private var previousDone: Int? {
        var sum = 0
        var any = false
        for day in model.previousRecordDays {
            if let progress = model.progress(for: day) {
                sum += progress.done
                any = true
            }
        }
        return any ? sum : nil
    }

    private var chartPoints: [RecordDayPoint] {
        days.map { RecordDayPoint(day: $0, done: model.progress(for: $0)?.done ?? 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !hasRecords {
                // 完全没用过时不显示「完成 0 条」，直接给入口。
                Text("还没有记录。在菜单栏清单里排上今天要做的事，这里会慢慢长出来。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.tertiary)
            } else {
                CompletionSummaryView(
                    done: rangeDone,
                    previousDone: previousDone,
                    compareLabel: "前 \(days.count) 天"
                )
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface()

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("最近 \(days.count) 天完成数")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                        Spacer()
                        Text("每天做完几条")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.tertiary)
                    }
                    RecordChartView(points: chartPoints)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface()
            }

            VStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element) { index, day in
                    row(for: day)
                    if index < days.count - 1 {
                        DashedDivider()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .cardSurface()
        }
    }

    private func row(for day: DayKey) -> some View {
        let progress = model.progress(for: day)
        let isToday = day == model.today
        // 那天完全没有记录就不让点，点了也是空的清单窗口。
        if progress == nil {
            return AnyView(rowContent(day: day, progress: nil, isToday: isToday))
        }
        return AnyView(RecordRowButton {
            onPickDay(day)
        } label: {
            rowContent(day: day, progress: progress, isToday: isToday)
        })
    }

    private func rowContent(day: DayKey, progress: (done: Int, total: Int)?, isToday: Bool) -> some View {
        HStack(spacing: 12) {
            Text(isToday ? "今天" : "\(day.shortTitle) \(day.weekdayTitle)")
                .font(.system(size: 12.5, weight: isToday ? .semibold : .regular))
                .foregroundStyle(progress == nil ? Palette.tertiary : (isToday ? Palette.ink : Palette.secondary))
                .frame(width: 92, alignment: .leading)
                .monospacedDigit()

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.hairline)
                    if let progress, progress.total > 0 {
                        Capsule()
                            .fill(Palette.ink)
                            .frame(width: geometry.size.width * min(1, Double(progress.done) / Double(progress.total)))
                    }
                }
                .frame(height: 3)
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 18)

            Text(progress.map { "\($0.done)/\($0.total)" } ?? "—")
                .font(.system(size: 11.5))
                .foregroundStyle(Palette.tertiary)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }

    /// 带 hover 底色的整行按钮。
    private struct RecordRowButton<Label: View>: View {
        let action: () -> Void
        @ViewBuilder var label: Label
        @State private var hovering = false

        var body: some View {
            Button(action: action) { label }
                .buttonStyle(.plain)
                .background(hovering ? Palette.hover : Color.clear)
                .onHover { hovering = $0 }
        }
    }
}
