import KeCore
import KeLayout
import SwiftUI

/// 定稿的颜色。先浅色，后深色。
extension Color {
    nonisolated static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        func rgb(_ hex: UInt32) -> RGB {
            RGB(Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255)
        }
        return pair(rgb(light), rgb(dark))
    }

    /// 系统会在别的线程上问现在该用哪个，所以这里不能限定在主线程。
    nonisolated static func pair(_ light: RGB, _ dark: RGB) -> Color {
        #if os(macOS)
            Color(
                nsColor: NSColor(name: nil) { @Sendable look in
                    let color = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                    return NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
                })
        #else
            Color(
                uiColor: UIColor { @Sendable look in
                    let color = look.userInterfaceStyle == .dark ? dark : light
                    return UIColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
                })
        #endif
    }

    static let ink = pair(0x2a2622, 0xece6dc)
    static let soft = pair(0x6f6860, 0xa1988c)
    static let nowRed = pair(0xb93a26, 0xef7d66)
    static let pastInk = pair(0x6f685f, 0x9d9488)
    /// 选中的那天，槽要深一点才看得见；已过的时间块。
    static let slotPicked = pair(0xe3dccf, 0x3b3630)
    static let pastBar = pair(0xbdb4a7, 0x5e574f)
    #if os(macOS)
        static let paper = pair(0xfbf9f5, 0x1d1b19)
        static let hair = pair(0xf0ede7, 0x292623)
        static let float = pair(0xfffefb, 0x2b2825)
        static let under = pair(0xf4f0e8, 0x272421)
        /// 时间条的浅槽。
        static let slot = pair(0xefebe3, 0x322e2a)
    #else
        static let paper = pair(0xfbf9f5, 0x171513)
        static let hair = pair(0xeeeae3, 0x272320)
        static let float = pair(0xfffefb, 0x262320)
        /// 日子之间的分隔线、拖到的那天、输入框。
        static let line = pair(0xdcd6cb, 0x3a3530)
        static let under = pair(0xf4f0e8, 0x221f1c)
        static let slot = pair(0xefebe3, 0x2d2926)
        static let field = pair(0xf3efe7, 0x383430)
        /// Day, week or month, whichever is chosen. In the dark the glass is brighter than paper, so this is brighter still.
        static let tabPicked = pair(0xe3dccf, 0x5f574c)
    #endif
}

/// 一块日程的三种颜色。
struct Tone {
    let bar: Color
    let back: Color
    let text: Color

    static let past = Tone(bar: .pair(0xd3ccc0, 0x4b453e), back: .pair(0xf3efe8, 0x282522), text: .pastInk)

    private init(bar: Color, back: Color, text: Color) { (self.bar, self.back, self.text) = (bar, back, text) }

    private static var known: [[Double]: Tone] = [:]

    static func of(_ calendar: CalendarInfo?) -> Tone {
        let color = calendar?.color ?? []
        if let tone = known[color] { return tone }
        let tones = ToneColors(calendar: color)
        let tone = Tone(
            bar: .pair(tones.light.bar, tones.dark.bar), back: .pair(tones.light.back, tones.dark.back),
            text: .pair(tones.light.text, tones.dark.text))
        known[color] = tone
        return tone
    }
}

/// 只有内容，按下时不变样：Mac 上按下往往是要拖，iPhone 上有自己的样子。
struct Bare: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.contentShape(.rect) }
}
