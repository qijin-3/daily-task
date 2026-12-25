import WidgetKit
import SwiftUI
import DailyTaskKit

/// 桌面小组件入口：只做小号与中号，永远只显示今天。
@main
struct ZenDayWidgetBundle: WidgetBundle {
    var body: some Widget {
        ZenDayWidget()
    }
}

struct ZenDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DailyTaskCrossProcess.widgetKind, provider: ZenDayProvider()) { entry in
            ZenDayWidgetView(entry: entry)
        }
        .configurationDisplayName("今日清单")
        .description("看今天要做的事，点一下直接勾掉。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
