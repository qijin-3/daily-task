import SwiftUI
import Charts
import DailyTaskKit

/// 记录页的一天：折线图的一个点。
struct RecordDayPoint: Identifiable {
    let day: DayKey
    let done: Int

    var id: String { day.rawValue }

    var date: Date {
        let numbers = day.rawValue.split(separator: "-").compactMap { Int($0) }
        var components = DateComponents()
        components.year = numbers.first
        components.month = numbers.count > 1 ? numbers[1] : nil
        components.day = numbers.count > 2 ? numbers[2] : nil
        components.hour = 12
        return Calendar.current.date(from: components) ?? Date()
    }
}

/// 每天做完几条的折线图。只画已经过去和今天的完成数。
struct RecordChartView: View {
    let points: [RecordDayPoint]

    private var top: Int { max(points.map(\.done).max() ?? 0, 1) }
    private var tickDates: [Date] {
        Array(stride(from: 0, to: points.count, by: 7))
            .filter { $0 < points.count - 2 }
            .map { points[$0].date }
    }

    var body: some View {
        Chart(points) { point in
            LineMark(
                x: .value("日期", point.date),
                y: .value("完成", point.done)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(Palette.ink)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

            PointMark(
                x: .value("日期", point.date),
                y: .value("完成", point.done)
            )
            .symbolSize(point.id == points.last?.id ? 24 : 7)
            .foregroundStyle(point.id == points.last?.id ? Palette.accent : Palette.ink)
        }
        .chartYScale(domain: 0...top)
        .chartLegend(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine()
                AxisValueLabel()
            }
        }
        .chartXAxis {
            AxisMarks(values: tickDates) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.twoDigits).day(.twoDigits))
            }
        }
        .frame(height: 150)
        .accessibilityLabel("最近 \(points.count) 天每天完成数折线图")
    }
}
