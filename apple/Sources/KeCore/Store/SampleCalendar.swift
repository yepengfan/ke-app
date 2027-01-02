import Foundation

/// 虚构的几种日程，前后各有几个星期。人名、地点全是编的。
public enum SampleWeek: String, CaseIterable, Sendable {
    /// 很忙的一周，再加上真实日历里才有的情况：重复、只读、参会人、跨天、没有名字的。平常试用看这个。
    case trial
    /// 定稿时用的两份数据。
    case calm, busy
    /// 一个月只有几件，定稿的月视图用过。
    case sparse
    /// 每周一百件，前后各四周。
    case crowded
    case empty
}

extension InMemoryCalendarStore {
    /// 给预览、测试和 Mac 上的日常运行用。
    public static func sample(
        _ week: SampleWeek = .trial, now: Date = Date(), zone: TimeZone = .current, access: CalendarAccess = .full,
        answer: CalendarAccess = .full, isLocked: Bool = false
    ) async -> InMemoryCalendarStore {
        let store = InMemoryCalendarStore(
            calendars: [
                CalendarInfo(id: "work", title: "工作", account: "示例", color: [0.357, 0.498, 0.639], isWritable: !isLocked),
                CalendarInfo(
                    id: "me", title: "个人", account: "示例", color: [0.435, 0.565, 0.408], isWritable: !isLocked, isDefault: true),
                CalendarInfo(id: "home", title: "家人", account: "示例", color: [0.753, 0.565, 0.247], isWritable: !isLocked),
                CalendarInfo(id: "trip", title: "出行", account: "示例", color: [0.576, 0.455, 0.624], isWritable: !isLocked),
                CalendarInfo(id: "holidays", title: "节假日", account: "示例", color: [0.72, 0.36, 0.42], isWritable: false),
            ], zone: zone, access: access, answer: answer)
        let monday = Week(containing: now, in: zone).monday
        for item in Self.items(week) { _ = await store.seed(item.fields(monday, zone), attendees: item.attendees) }
        return store
    }

    private static func items(_ week: SampleWeek) -> [SampleItem] {
        switch week {
        case .calm: calm + SampleItem.calmMonth
        case .busy: busy + SampleItem.busyMonth
        case .trial: busy + SampleItem.busyMonth + odd
        case .sparse: SampleItem.sparse
        case .crowded: crowded
        case .empty: []
        }
    }

    private static let calm: [SampleItem] = [
        .init("work", 0, "10:00", "11:00", "和设计对图标稿", "小会议室"), .init("work", 0, "14:00", "15:00", "测试范围讨论"),
        .init("me", 1, "13:00", "14:00", "牙医复诊", "仁和口腔 2 楼", "带上次的片子"), .init("work", 1, "15:00", "17:00", "写年终总结"),
        .init("work", 2, "9:00", "9:30", "站会"), .init("work", 2, "10:00", "10:45", "版本评审", "三楼会议室"),
        .init("work", 2, "11:00", "11:45", "和阿哲一对一", "小会议室", "聊聊明年想做什么"),
        .init("work", 2, "14:00", "15:30", "准备评审材料"), .init("me", 2, "18:30", "20:00", "羽毛球", "江湾体育中心"),
        .init("work", 3, "11:00", "11:45", "年终复盘", "三楼会议室"), .init("home", 3, "19:00", "22:00", "跨年晚饭", "爸妈家"),
        .init("trip", 4, days: 2, "苏州两日", "平江路附近"), .init("trip", 4, "10:05", "10:40", "高铁去苏州", "上海虹桥站"),
        .init("trip", 4, "13:30", "15:30", "拙政园", "东北街 178 号"), .init("trip", 5, "17:20", "17:55", "返程高铁", "苏州站"),
    ]

    private static let busy: [SampleItem] = [
        .init("work", 0, "9:00", "9:30", "站会"), .init("work", 0, "9:30", "11:00", "年终总结评审", "三楼会议室"),
        .init("work", 0, "10:00", "11:00", "和设计对图标稿", "小会议室"), .init("work", 0, "10:00", "11:30", "候选人电话面试"),
        .init("work", 0, "13:00", "13:30", "报销签字"),
        .init(
            "work", 0, "14:00", "15:30", "第一季度路线图讨论：同步、重复日程、时区和夏令时的测试范围，以及每一块由谁负责", "三楼会议室",
            "会前把测试清单发给大家"),
        .init("work", 0, "16:00", "17:00", "客户回访"), .init("me", 0, "19:00", "20:00", "游泳", "江湾体育中心"),
        .init("home", 1, days: 3, "小林来上海", "住家里"),
        .init("work", 1, "9:30", "10:00", "站会"), .init("work", 1, "10:30", "12:00", "性能问题排查"),
        .init("me", 1, "13:00", "14:00", "牙医复诊", "仁和口腔 2 楼", "带上次的片子"), .init("work", 1, "15:00", "17:00", "写年终总结"),
        .init("work", 1, "15:30", "16:00", "和法务对条款"), .init("home", 1, "20:00", "20:30", "给妈妈打电话"),
        .init("home", 2, "8:15", "8:45", "送小满上学"), .init("work", 2, "9:30", "10:00", "站会"),
        .init("work", 2, "10:00", "11:00", "版本评审", "三楼会议室"), .init("work", 2, "10:15", "11:00", "跟进线上告警"),
        .init("work", 2, "11:00", "11:45", "和阿哲一对一", "小会议室", "聊聊明年想做什么"),
        .init("home", 2, "12:15", "13:15", "和小林吃午饭", "弄堂小馆"),
        .init("work", 2, "14:00", "16:00", "准备原型评审材料", "", "两个方向各挑三张图"), .init("home", 2, "15:00", "15:30", "等书架送货"),
        .init("work", 2, "16:30", "17:30", "供应商报价会"), .init("me", 2, "18:30", "20:00", "羽毛球", "江湾体育中心"),
        .init("work", 3, "9:30", "10:00", "站会"), .init("work", 3, "11:00", "11:45", "年终复盘", "三楼会议室"),
        .init("work", 3, "13:30", "14:30", "合同终稿确认"),
        .init("work", 3, "13:30", "15:30", "第二轮用户访谈：忙的时候怎么看日历、怎么临时改时间，以及哪些信息从来不看", "二楼访谈室"),
        .init("work", 3, "14:00", "15:00", "新人入职引导"), .init("work", 3, "16:00", "17:00", "归档旧项目"),
        .init("home", 3, "19:00", "0:30", "跨年晚饭", "爸妈家"), .init("home", 4, "10:00", "11:00", "给外婆拜年"),
        .init("me", 4, "14:00", "17:00", "看展：宋代山水", "美术馆东馆"), .init("home", 4, "18:00", "20:00", "家庭聚餐"),
        .init("me", 6, "15:00", "17:00", "读书会", "街角书店"), .init("work", 6, "20:00", "20:30", "准备周一启动会"),
    ]

    /// 真实日历里会有、定稿数据里没有的。
    private static let odd: [SampleItem] = [
        .init("holidays", 4, days: 1, "元旦"),
        .init("me", 1, "7:00", "7:40", "晨跑", rule: Recurrence(.weekly, weekdays: [.init(2), .init(4)])),
        .init("work", 7, "10:00", "11:00", "启动会", "三楼会议室", rule: Recurrence(.weekly)),
        .init(
            "work", 4, "16:00", "17:00", "跨组同步",
            attendees: [
                Attendee(name: "阿哲", status: .accepted, isOrganizer: true), Attendee(name: "我", status: .accepted, isMe: true),
            ]),
        .init("trip", 5, "18:00", "12:00", nights: 2, "去杭州", "西湖边"), .init("me", 6, "9:00", "9:00", "", "", "没写名字，也没有长度"),
        .init("home", -1, "22:30", "1:00", "送机", "浦东机场 T2"),
        // 同一周里好几件跨天的，和一件跨了两个月、名字很长的。
        .init("work", 15, days: 3, "展台搭建"), .init("me", 15, days: 4, "请假照看小猫"), .init("home", 16, days: 2, "水管检修"),
        .init("work", 30, days: 9, "第一季度联合测试：同步、重复日程、时区和夏令时，每天换一个人值班"),
    ]

    /// 每天十四五件，长短和重叠都有。
    private static let crowded: [SampleItem] = (-4...4).flatMap { week in (0..<100).map { crowded($0, in: week) } }

    private static func crowded(_ index: Int, in week: Int) -> SampleItem {
        let titles = ["站会", "评审", "和客户对需求", "写方案", "面试", "一对一", "看数据", "改稿", "等快递", "跨组同步会议纪要确认"]
        let start = 8 * 60 + (index / 7) * 55 + (index % 3) * 15
        let calendar = ["work", "me", "home", "trip"][index % 4]
        return SampleItem(
            calendar, week * 7 + index % 7, start: start, length: [30, 45, 60, 90][index % 4],
            "\(titles[index % 10]) \(index + 1)")
    }
}

/// 示例里的一件。日子从那一周的周一数起。
struct SampleItem: Sendable {
    let calendar: String
    let day: Int
    let title: String
    let place: String
    let notes: String
    /// 全天的是占几天，其余是从那天 0:00 起的分钟数。
    let days: Int?
    let start: Int
    let length: Int
    var rule: Recurrence?
    var attendees: [Attendee] = []

    init(_ calendar: String, _ day: Int, start: Int, length: Int, _ title: String) {
        (self.calendar, self.day, self.title, self.start, self.length) = (calendar, day, title, start, length)
        (place, notes, days) = ("", "", nil)
    }

    init(_ calendar: String, _ day: Int, days: Int, _ title: String, _ place: String = "") {
        (self.calendar, self.day, self.title, self.place, self.days) = (calendar, day, title, place, days)
        (notes, start, length) = ("", 0, 0)
    }

    /// 结束比开始早的，算到第二天；nights 再多过几夜。
    init(
        _ calendar: String, _ day: Int, _ from: String, _ to: String, nights: Int = 0, _ title: String, _ place: String = "",
        _ notes: String = "", rule: Recurrence? = nil, attendees: [Attendee] = []
    ) {
        func minutes(_ text: String) -> Int { text.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
        (self.calendar, self.day, self.title, self.place, self.notes) = (calendar, day, title, place, notes)
        (self.rule, self.attendees, days, start) = (rule, attendees, nil, minutes(from))
        let same = minutes(to) - start
        length = nights > 0 ? same + nights * DayRuler.day : same < 0 ? same + DayRuler.day : same
    }

    func fields(_ monday: CalendarDay, _ zone: TimeZone) -> EventFields {
        let first = monday.adding(days: day)
        let from = WallTime(day: first, hour: 0, minute: 0).adding(minutes: start)
        let time =
            days.map { EventTime.allDay(first: first, last: first.adding(days: $0 - 1)) }
            ?? .timed(from.date(in: zone), from.adding(minutes: length).date(in: zone), zone)
        return EventFields(
            title: title, time: time, calendar: calendar, place: place.isEmpty ? nil : Place(place),
            notes: notes.isEmpty ? nil : notes, recurrence: rule)
    }
}
