import SwiftUI
import DailyTaskKit

/// 完成总结块：大号粗体数字 + 一行趋势（design.md 6.12）。
///
/// 用在两处：菜单栏小窗看过去某天的列表顶部、主窗口记录页头部。
struct CompletionSummaryView: View {
    /// 这个周期做完的条数。
    let done: Int
    /// 对比对象做完的条数；nil 表示没有可比对象，趋势句不显示。
    var previousDone: Int? = nil
    /// 对比对象的叫法（「昨天」「前一天」「前 7 天」）。
    var compareLabel: String = "前一天"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("完成 \(done) 条")
                .font(Typo.summaryHero)
                .foregroundStyle(Palette.ink)
                .monospacedDigit()

            if let line = trendLine {
                HStack(spacing: 6) {
                    if let icon = trendIcon {
                        Icon(icon: icon, size: 13, color: Palette.secondary)
                    }
                    Text(line)
                        .font(Typo.summaryTrend)
                        .foregroundStyle(Palette.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var trendIcon: PhIcon? {
        guard let previousDone else { return nil }
        if done > previousDone { return .arrowUp }
        if done < previousDone { return .arrowDown }
        return nil
    }

    private var trendLine: String? {
        guard let previousDone else { return nil }
        if done > previousDone { return "比\(compareLabel)多 \(done - previousDone) 条" }
        if done < previousDone { return "比\(compareLabel)少 \(previousDone - done) 条" }
        return "和\(compareLabel)一样多"
    }
}
