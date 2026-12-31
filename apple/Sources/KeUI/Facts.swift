import KeCore
import KeLayout
import SwiftUI

/// 细节里除了名字和时间，还要说的几句。Mac 的弹出框和 iPhone 的细节页共用。
struct Facts: View {
    let desk: Desk
    let item: WeekItem

    private var event: Event { item.event }
    private var calendar: CalendarInfo? { desk.model.calendar(event.fields.calendar) }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.gap) {
            if event.isRecurring || !item.place.isEmpty || !notes.isEmpty || event.fields.url != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if event.isRecurring {
                        Text(event.fields.recurrence.map(Wording.repeats) ?? String(localized: "重复日程")).foregroundStyle(
                            Color.soft)
                    }
                    if !item.place.isEmpty { Text(item.place) }
                    if !notes.isEmpty { note }
                    if let url = event.fields.url { Link(url.absoluteString, destination: url).lineLimit(2).tint(.nowRed) }
                }
            }
            if !event.attendees.isEmpty { Text(people) }
            HStack(spacing: 7) {
                desk.tone(item).bar.frame(width: 8, height: 8).clipShape(.rect(cornerRadius: 2))
                Text(calendar?.title ?? "").foregroundStyle(Color.soft)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("日历：\(calendar?.title ?? "")")
            if let why = desk.model.whyFixed(event) { Text(Wording.fixed(why)).foregroundStyle(Color.soft) }
        }
    }

    private var notes: String { event.fields.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    @ViewBuilder private var note: some View {
        #if os(macOS)
            // 弹出框不能比窗口还高：很长的备注在自己的地方滚。
            if Words.rows(notes, 13, 220).count > 14 {
                ScrollView { Text(notes).frame(maxWidth: .infinity, alignment: .leading) }.frame(height: 270)
            } else {
                Text(notes)
            }
        #else
            Text(notes)
        #endif
    }

    private var people: String {
        let names = event.attendees.map(\.name).prefix(8).joined(separator: "、")
        let count = event.attendees.count
        return count > 8 ? String(localized: "参会人：\(names)等 \(String(count)) 人") : String(localized: "参会人：\(names)")
    }

    #if os(macOS)
        private static let gap: CGFloat = 8
    #else
        private static let gap: CGFloat = 12
    #endif
}
