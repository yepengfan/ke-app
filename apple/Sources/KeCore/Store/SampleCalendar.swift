import Foundation

extension InMemoryCalendarStore {
    /// 虚构的一周，给预览和 Mac 上的日常运行用。
    public static func sample(
        now: Date = Date(), zone: TimeZone = .current, access: CalendarAccess = .full, answer: CalendarAccess = .full
    ) async -> InMemoryCalendarStore {
        let store = InMemoryCalendarStore(
            calendars: [
                CalendarInfo(id: "work", title: "工作", account: "示例", color: [0.20, 0.45, 0.85], isDefault: true),
                CalendarInfo(id: "me", title: "个人", account: "示例", color: [0.25, 0.60, 0.40]),
                CalendarInfo(id: "home", title: "家人", account: "示例", color: [0.80, 0.45, 0.20]),
                CalendarInfo(id: "holidays", title: "节假日", account: "示例", color: [0.60, 0.35, 0.65], isWritable: false),
            ], zone: zone, access: access, answer: answer)
        let monday = Week(containing: now, in: zone).monday
        func timed(
            _ calendar: String, _ day: Int, _ start: Int, _ minutes: Int, _ title: String, _ place: String? = nil,
            _ rule: Recurrence? = nil
        ) -> EventFields {
            let from = WallTime(day: monday.adding(days: day), hour: 0, minute: 0).adding(minutes: start)
            return EventFields(
                title: title, time: .timed(from.date(in: zone), from.adding(minutes: minutes).date(in: zone), zone),
                calendar: calendar, place: place.map { Place($0) }, recurrence: rule)
        }
        func allDay(_ calendar: String, _ day: Int, _ days: Int, _ title: String) -> EventFields {
            let first = monday.adding(days: day)
            return EventFields(title: title, time: .allDay(first: first, last: first.adding(days: days - 1)), calendar: calendar)
        }
        let weekdays = Recurrence(.weekly, weekdays: [.init(1), .init(2), .init(3), .init(4), .init(5)])
        let events = [
            timed("work", 0, 570, 30, "站会", nil, weekdays), timed("work", 0, 600, 60, "和设计对图标稿", "小会议室"),
            timed("work", 1, 900, 120, "写年终总结"), timed("work", 1, 930, 30, "和法务对条款"),
            timed("me", 1, 780, 60, "牙医复诊", "仁和口腔 2 楼"), timed("work", 2, 600, 45, "版本评审", "三楼会议室"),
            timed("me", 2, 1110, 90, "羽毛球", "江湾体育中心"), timed("home", 3, 1140, 330, "跨年晚饭", "爸妈家"),
            allDay("home", 1, 3, "小林来上海"), allDay("holidays", 4, 1, "元旦"),
        ]
        for fields in events { _ = await store.seed(fields) }
        _ = await store.seed(
            timed("work", 3, 660, 45, "年终复盘", "三楼会议室"),
            attendees: [Attendee(name: "阿哲", status: .accepted, isOrganizer: true), Attendee(name: "我", isMe: true)])
        return store
    }
}
