import SwiftUI

/// 在 32 × 48 的画布上画一朵略不对称的花。小尺寸也只描一遍线。
struct Wildflower: View {
    var color: Color = Palette.pen

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 32, y: size.height / 48)
            let stroke = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
            context.stroke(FlowerMark.stem, with: .color(Palette.pen), style: stroke)
            context.stroke(FlowerMark.petals, with: .color(color), style: stroke)
            context.fill(Path(ellipseIn: CGRect(x: 13, y: 11, width: 6, height: 7)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

/// 每次只摆一下。快速连续勾选时取消上一段，不积压动画。
struct GreetingFlower: View {
    let done: Int
    let today: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = 0
    @State private var angle = 0.0

    var body: some View {
        Wildflower()
            .frame(width: 16, height: 22)
            .rotationEffect(.degrees(reduceMotion ? 0 : angle), anchor: .bottom)
            .contentShape(Rectangle())
            .onHover { if $0 { pulse += 1 } }
            .onChange(of: done) { old, new in
                if today && new > old { pulse += 1 }
            }
            .onChange(of: today) { _, active in if active { pulse += 1 } }
            .task(id: pulse) {
                guard !reduceMotion, today || pulse > 0 else { return }
                for value in [-11.0, 7, -3, 0] {
                    guard !Swift.Task.isCancelled else { return }
                    withAnimation(.easeInOut(duration: 0.13)) { angle = value }
                    try? await Swift.Task.sleep(for: .milliseconds(130))
                }
            }
    }
}
