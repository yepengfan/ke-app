import CoreText
import Foundation
import NaturalLanguage

/// 量字和断行。每一行的字都先算好，画的时候就不会裁掉半行。
public enum Words {
    private static var fonts: [CGFloat: CTFont] = [:]
    private static var widths: [String: CGFloat] = [:]
    private static var split: [String: [String]] = [:]

    /// 系统字体、中等粗细时的宽度。宋体的汉字一样宽，也用它量。
    public static func width(_ text: String, _ size: CGFloat) -> CGFloat {
        let key = "\(size) \(text)"
        if let known = widths[key] { return known }
        let words = NSAttributedString(
            string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font(size)])
        let new = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(words), nil, nil, nil))
        // 打一句话就会量出很多半截的词，攒多了就清掉重来。
        if widths.count > 20_000 { widths = [:] }
        widths[key] = new
        return new
    }

    /// 等宽数字有多宽，按最宽的 0 算。
    static func digits(_ text: String, _ size: CGFloat) -> CGFloat {
        width(String(text.map { $0.isNumber ? "0" : $0 }), size) + 1
    }

    /// 只有一行：写不下就截短，加省略号。
    static func fit(_ text: String, _ size: CGFloat, _ room: CGFloat) -> String {
        width(text, size) <= room ? text : cut(rows(text, size, room, .byLetter), to: 1, size, room).first ?? ""
    }

    /// As many letters as fit, without an ellipsis: in a cell of the month it would take the place of a letter.
    static func trim(_ text: String, _ size: CGFloat, _ room: CGFloat) -> String {
        if width(text, size) <= room { return text }
        var out = ""
        for letter in text {
            guard width(out + String(letter), size) <= room else { break }
            out.append(letter)
        }
        return out
    }

    private static func font(_ size: CGFloat) -> CTFont {
        if let known = fonts[size] { return known }
        let plain =
            CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("PingFangSC-Medium" as CFString, size, nil)
        // 0.23 就是系统的 medium。
        let medium = [kCTFontTraitsAttribute: [kCTFontWeightTrait: 0.23]] as CFDictionary
        let new = CTFontCreateWithFontDescriptor(
            CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(plain), medium), size, nil)
        fonts[size] = new
        return new
    }

    public enum Break { case byWord, byLetter }

    /// 断成几行。没说按什么断时，窄的地方按词，宽的地方按字。
    public static func rows(_ text: String, _ size: CGFloat, _ room: CGFloat, _ mode: Break? = nil) -> [String] {
        var out: [String] = []
        var last = ""
        let mode = mode ?? (room < 100 ? .byWord : .byLetter)
        for word in mode == .byWord ? words(text) : letters(text) {
            if width(last + word, size) <= room {
                last += word
            } else if width(word, size) <= room {
                out.append(last)
                last = word
            } else {
                for letter in letters(word) {
                    if last.isEmpty || width(last + letter, size) <= room {
                        last += letter
                    } else {
                        out.append(last)
                        last = letter
                    }
                }
            }
        }
        return (out + [last]).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// 写不完时末尾加省略号。很窄时不加：省略号要占掉一个字。
    public static func cut(_ rows: [String], to count: Int, _ size: CGFloat, _ room: CGFloat) -> [String] {
        guard rows.count > count, count > 0 else { return rows }
        var last = rows[count - 1]
        // 按词断行会在行尾留空，写不完时用后面的字填满。
        for letter in rows[count] {
            guard width(last + String(letter), size) <= room else { break }
            last.append(letter)
        }
        if room >= 60 {
            while !last.isEmpty, width(last + "…", size) > room { last.removeLast() }
            last += "…"
        }
        return rows.prefix(count - 1) + [last]
    }

    // MARK: 词和字

    private static let closing = Set("，。、：；！？）”…")

    /// 按词断开，标点跟着前一个词。
    private static func words(_ text: String) -> [String] {
        if let known = split[text] { return known }
        let tokens = NLTokenizer(unit: .word)
        tokens.string = text
        tokens.setLanguage(.simplifiedChinese)
        var out: [String] = []
        var at = text.startIndex
        func add(_ part: Substring) {
            for piece in part.contains(where: closing.contains) ? part.map(String.init) : [String(part)] {
                if let first = piece.first, closing.contains(first), !out.isEmpty {
                    out[out.count - 1] += piece
                } else {
                    out.append(piece)
                }
            }
        }
        for range in tokens.tokens(for: text.startIndex..<text.endIndex) {
            if at < range.lowerBound { add(text[at..<range.lowerBound]) }
            add(text[range])
            at = range.upperBound
        }
        if at < text.endIndex { add(text[at...]) }
        if split.count > 5_000 { split = [:] }
        split[text] = out
        return out
    }

    private static func letters(_ text: String) -> [String] {
        text.reduce(into: []) { out, letter in
            if closing.contains(letter), !out.isEmpty { out[out.count - 1].append(letter) } else { out.append(String(letter)) }
        }
    }
}
