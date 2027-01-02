import CoreGraphics
import KeCore

/// What is written beside the day on the Mac, level with each event: where it is, and its notes.
/// When they are close together the next one moves down, and then says which event it is about.
public struct SideNote: Identifiable, Equatable {
    public let item: DayItem
    public let y: CGFloat
    /// Only when it is not clear from the position.
    public let name: String
    public let lines: [String]
    public var id: EventID { item.id }

    public static let line: CGFloat = 17, font: CGFloat = 12
    /// From the events to the notes, and how wide a note gets.
    public static let gap: CGFloat = 24, most: CGFloat = 420

    public static func notes(_ blocks: [ColumnLayout.Block], width: CGFloat) -> [SideNote] {
        var out: [SideNote] = []
        var free: CGFloat = 0
        for block in blocks.sorted(by: { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }) {
            let (place, notes) = words(block.item)
            guard !place.isEmpty || !notes.isEmpty else { continue }
            let level = block.frame.minY + block.top + (block.line - line) / 2
            let y = max(level, free)
            let name = !block.isAlone || y > level + 6 ? Words.fit(Say.title(block.item), font, 108) : ""
            // The name stands in front of the first line only.
            let room = width - (name.isEmpty ? 0 : Words.width(name, font) + 8)
            var lines = place.isEmpty ? [] : [Words.fit(place, font, room)]
            if !notes.isEmpty {
                let space = lines.isEmpty ? room : width
                lines += Words.cut(Words.rows(notes, font, space), to: 2, font, space)
            }
            out.append(SideNote(item: block.item, y: y, name: name, lines: lines))
            free = y + CGFloat(lines.count) * line + 3
        }
        return out
    }

    /// On one line, for an event without hours.
    public static func line(_ item: DayItem) -> String {
        let (place, notes) = words(item)
        return [place, notes].filter { !$0.isEmpty }.joined(separator: "，")
    }

    private static func words(_ item: DayItem) -> (place: String, notes: String) {
        func flat(_ text: String) -> String {
            text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        return (flat(item.place), flat(item.event.fields.notes ?? ""))
    }
}
