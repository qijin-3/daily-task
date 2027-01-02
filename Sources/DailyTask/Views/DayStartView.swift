import SwiftUI
import DailyTaskKit

/// 每天第一次点开菜单栏图标：只问一句，给两个出口。
struct DayStartView: View {
    let onStart: () -> Void
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button("延续昨天", action: onContinue)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.secondary)
                    .help("把昨天排过、还没做完的事再排进今天")
            }

            Spacer(minLength: 24)

            VStack(spacing: 6) {
                HStack(alignment: .bottom, spacing: 5) {
                    Wildflower(color: Palette.accent)
                        .frame(width: 25, height: 37)
                        .rotationEffect(.degrees(-17), anchor: .bottom)
                    Wildflower()
                        .frame(width: 43, height: 65)
                        .rotationEffect(.degrees(7), anchor: .bottom)
                }
                .padding(.bottom, 13)
                Text("新的一天开始了")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                Text("你想怎么安排？")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Palette.ink)
            }
            .frame(maxWidth: .infinity)

            Spacer(minLength: 24)

            Button(action: onStart) {
                Text("开始安排")
            }
            .buttonStyle(PrimaryActionStyle())
            .help("打开两列的安排窗口：左边排今天要做的，右边是全部未完成")
        }
        .padding(.horizontal, Metrics.headerInset)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(width: Metrics.panelWidth, height: 320)
        .background(Palette.paper)
    }
}
