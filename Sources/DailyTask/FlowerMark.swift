import SwiftUI

enum FlowerMark {
    static let stem = Path { p in
        p.move(to: CGPoint(x: 16, y: 24))
        p.addQuadCurve(to: CGPoint(x: 17, y: 46), control: CGPoint(x: 15, y: 36))
        p.addCurve(to: CGPoint(x: 5, y: 31), control1: CGPoint(x: 16, y: 36), control2: CGPoint(x: 3, y: 26))
        p.addQuadCurve(to: CGPoint(x: 16, y: 39), control: CGPoint(x: 6, y: 36))
        p.addCurve(to: CGPoint(x: 28, y: 28), control1: CGPoint(x: 18, y: 31), control2: CGPoint(x: 29, y: 24))
        p.addQuadCurve(to: CGPoint(x: 16, y: 36), control: CGPoint(x: 26, y: 34))
    }
    static let petals = Path { p in
        p.move(to: CGPoint(x: 11, y: 7))
        for (x, y, cx, cy): (CGFloat, CGFloat, CGFloat, CGFloat) in [
            (21, 7, 17, -5), (25, 15, 35, 3), (20, 22, 35, 26),
            (11, 22, 15, 32), (7, 15, -2, 26), (11, 7, -3, 3)
        ] {
            p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
        }
    }
}
