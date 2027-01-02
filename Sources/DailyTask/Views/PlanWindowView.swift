import SwiftUI
import AppKit
import DailyTaskKit

/// 每天先安排的两列窗口：左边排今天，右边是总清单。
struct PlanWindowView: View {
    @ObservedObject var model: AppModel
    let onEnterToday: () -> Void
    var backlogSearch: String = ""

    var body: some View {
        HStack(spacing: 0) {
            PlanLeftColumn(model: model, onEnterToday: onEnterToday)
                .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
            Rectangle()
                .fill(Palette.hairline)
                .frame(width: 1)
            PlanBacklogColumn(model: model, initialSearch: backlogSearch)
                .frame(width: 380)
        }
        .id(model.store.paths.root)
        .frame(minWidth: 900, minHeight: 560)
        .background(Palette.paper)
        .overlay(alignment: .bottom) { PanelToast(model: model) }
    }
}
