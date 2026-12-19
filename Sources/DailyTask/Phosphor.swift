import Foundation
import CoreText
import SwiftUI

/// 图标统一用 Phosphor（https://phosphoricons.com），和网页预览同一套。
///
/// 字体随 App 打包（`Support/Resources/Phosphor.ttf`），启动时注册。
enum PhIcon: String {
    case folderSimple = "\u{e25a}"
    case chartBar = "\u{e150}"
    case gear = "\u{e270}"
    case caretLeft = "\u{e138}"
    case caretRight = "\u{e13a}"
    case caretDown = "\u{e136}"
    case arrowRight = "\u{e06c}"
    case minus = "\u{e32a}"
    case checkCircle = "\u{e184}"
    /// 实心圈里的白色对勾。
    case check = "\u{e182}"
    /// 完成总结块的趋势箭头。
    case arrowUp = "\u{e08e}"
    case arrowDown = "\u{e03e}"
    /// 显示 / 隐藏已完成。
    case eye = "\u{e220}"
}

enum PhosphorFont {
    static let familyName = "Phosphor"

    /// 注册字体。打好的 .app 从 Resources 读；直接用 .build 里的裸二进制跑时，
    /// 退到源码目录里的那一份，免得预览图全是方块。
    static func registerIfNeeded() {
        let candidates: [URL] = [
            Bundle.main.url(forResource: "Phosphor", withExtension: "ttf"),
            Bundle.main.bundleURL.appendingPathComponent("Resources/Phosphor.ttf"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Support/Resources/Phosphor.ttf"),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("../Support/Resources/Phosphor.ttf"),
        ].compactMap { $0 }

        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) {
                return
            }
            // 已经注册过也算可用。
            let font = CTFontCreateWithName(familyName as CFString, 12, nil)
            let postScript = CTFontCopyPostScriptName(font) as String
            if postScript.lowercased().contains("phosphor") { return }
        }
    }
}

/// 一个小图标。所有界面图标都走这里，别混用 SF Symbols。
struct Icon: View {
    let icon: PhIcon
    var size: CGFloat = 13
    var color: Color = Palette.secondary

    var body: some View {
        Text(icon.rawValue)
            .font(.custom(PhosphorFont.familyName, size: size))
            .foregroundStyle(color)
            .accessibilityHidden(true)
    }
}
