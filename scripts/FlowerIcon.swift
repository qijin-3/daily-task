// swiftc Sources/DailyTask/FlowerMark.swift scripts/FlowerIcon.swift -o .build/flower-icon
// .build/flower-icon && iconutil -c icns .build/AppIcon.iconset -o Support/Resources/AppIcon.icns
import AppKit

@main enum FlowerIcon {
    static func main() throws {
        let dir = URL(fileURLWithPath: ".build/AppIcon.iconset")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for side in [16, 32, 128, 256, 512] {
            for scale in 1...2 {
                let size = side * scale
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                let cg = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
                let unit = CGFloat(size) / 1024
                cg.scaleBy(x: unit, y: unit)
                cg.saveGState()
                cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 20, color: NSColor.black.withAlphaComponent(0.22).cgColor)
                cg.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                                  cornerWidth: 185, cornerHeight: 185, transform: nil))
                cg.setFillColor(NSColor(srgbRed: 0.985, green: 0.97, blue: 0.95, alpha: 1).cgColor)
                cg.fillPath()
                cg.restoreGState()
                cg.translateBy(x: 512, y: 512)
                cg.rotate(by: -0.09)
                cg.scaleBy(x: 14, y: -13)
                cg.translateBy(x: -16, y: -24)
                cg.setStrokeColor(NSColor(srgbRed: 0.22, green: 0.2, blue: 0.75, alpha: 1).cgColor)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.setLineWidth(size <= 32 ? 4 : 3)
                cg.addPath(FlowerMark.stem.cgPath)
                cg.addPath(FlowerMark.petals.cgPath)
                cg.strokePath()
                cg.setFillColor(NSColor(srgbRed: 0.95, green: 0.36, blue: 0.26, alpha: 1).cgColor)
                cg.fillEllipse(in: CGRect(x: 12.5, y: 11, width: 7, height: 7))
                let name = "icon_\(side)x\(side)\(scale == 2 ? "@2x" : "").png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
            }
        }
    }
}
