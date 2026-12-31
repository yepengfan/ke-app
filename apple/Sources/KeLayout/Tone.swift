import Foundation

public nonisolated struct RGB: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(_ red: Double, _ green: Double, _ blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }
}

/// 一个日历在画面上的颜色：左边的色条、底色、字。浅色和深色各一套。
///
/// 系统日历的颜色很艳，也可能是任何颜色，不能直接用。定稿时手调过四种颜色，这里记下它们的色相、深浅和浓淡，
/// 别的颜色按色相落在哪两种中间来取。所以谁和谁都还分得开，放在一起又是一套。
public nonisolated struct ToneColors: Hashable, Sendable {
    public struct Look: Hashable, Sendable {
        public let bar: RGB
        public let back: RGB
        public let text: RGB
    }
    public let light: Look
    public let dark: Look

    public init(calendar color: [Double]) {
        let own = color.count == 3 ? Shade(RGB(color[0], color[1], color[2])) : Shade(lightness: 0.6, chroma: 0, hue: 0)
        // 灰的日历还是灰的。
        let strength = min(1, own.chroma / 0.06)
        let shades = (0..<6).map { part in Self.between(part, hue: own.hue, strength: strength).rgb }
        light = Look(bar: shades[0], back: shades[2], text: shades[4])
        dark = Look(bar: shades[1], back: shades[3], text: shades[5])
    }

    /// 定稿的四种：家人、个人、工作、出行。依次是浅色条、深色条、浅底、深底、浅字、深字。
    private static let samples: [[Shade]] = [
        [0xc0903f, 0xd0a358, 0xf6edda, 0x3a3020, 0x664710, 0xeed6a8],
        [0x6f9068, 0x8bad82, 0xeaf0e5, 0x2a3327, 0x37502f, 0xc8dcc1],
        [0x5b7fa3, 0x7ba0c4, 0xe9eff4, 0x26313b, 0x2c4964, 0xc3d8ea],
        [0x93749f, 0xae8fba, 0xf1eaf2, 0x352c39, 0x5b3f66, 0xdfcbe6],
    ].map {
        $0.map { (hex: Int) in Shade(RGB(Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255)) }
    }

    private static func between(_ part: Int, hue: Double, strength: Double) -> Shade {
        let index = samples.lastIndex { $0[0].hue <= hue } ?? samples.count - 1
        let (one, two) = (samples[index], samples[(index + 1) % samples.count])
        func ahead(_ from: Double, _ to: Double) -> Double { (to - from + 360).truncatingRemainder(dividingBy: 360) }
        let far = ahead(one[0].hue, hue) / ahead(one[0].hue, two[0].hue)
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * far }
        return Shade(
            lightness: mix(one[part].lightness, two[part].lightness), chroma: mix(one[part].chroma, two[part].chroma) * strength,
            hue: one[part].hue + ahead(one[part].hue, two[part].hue) * far)
    }
}

/// OKLCH：深浅、浓淡、色相。按它混颜色，看起来深浅才一致。
private nonisolated struct Shade: Hashable, Sendable {
    var lightness: Double
    var chroma: Double
    /// 度，0 到 360。
    var hue: Double

    init(lightness: Double, chroma: Double, hue: Double) { (self.lightness, self.chroma, self.hue) = (lightness, chroma, hue) }

    init(_ color: RGB) {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let (r, g, b) = (linear(color.red), linear(color.green), linear(color.blue))
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let c = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        chroma = hypot(a, c)
        hue = (atan2(c, a) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    var rgb: RGB {
        let (a, c) = (chroma * cos(hue * .pi / 180), chroma * sin(hue * .pi / 180))
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * c, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * c, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * c, 3)
        func encoded(_ value: Double) -> Double {
            let value = max(0, min(1, value))
            return value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
        }
        return RGB(
            encoded(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            encoded(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            encoded(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
}
