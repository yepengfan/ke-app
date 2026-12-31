import Foundation
import Testing

@testable import KeCore

/// 每种 CalendarStore 都必须通过的行为。内存实现在 swift test 里跑，EventKit 实现在模拟器里跑，用的是同一份文件。
/// 日期都在 2027 年，1 月 4 日是周一。
@Suite(.serialized)
struct StoreContractTests {
    // MARK: 单件日程

    @Test func 新建后能读到_改了也能读到_删了就没有() async throws {
        try await run { desk in
            var event = try await desk.add("站会", desk.at(1, 5, 9), hours: 1)
            #expect(try await desk.week(1, 5).map(\.fields) == [event.fields])
            var fields = event.fields
            fields.title = "评审"
            fields.time = fields.time.moved(days: 1, minutes: 90, seenIn: desk.zone)
            event = try await desk.editor.update(event, to: fields)
            #expect(try await desk.week(1, 5).map(\.fields) == [fields])
            try await desk.editor.delete(event)
            #expect(try await desk.week(1, 5).isEmpty)
        }
    }

    @Test func 每个字段写进去再读出来都一样() async throws {
        try await run { desk in
            let place = Place("人民广场", latitude: 31.25, longitude: 121.5, radius: 200)
            var fields = desk.fields("看牙", desk.at(1, 5, 13), hours: 1)
            fields.place = place
            fields.notes = "带上次的片子\n第二行"
            fields.url = URL(string: "https://example.com/a?b=1")
            fields.alarms = [.relative(-900), .absolute(desk.at(1, 4, 20))]
            fields.recurrence = Recurrence(.monthly, interval: 2, end: .count(5), weekdays: [.init(2, ordinal: 1)])
            let event = try await desk.editor.create(fields)
            #expect(event.fields == fields)
            let found = try #require(try await desk.week(1, 5).first?.fields)
            #expect(
                found == fields,
                "\(found.alarms) \(String(describing: found.place)) \(found.availability) \(String(describing: found.url))")
            // 删掉再撤销，也要一样不少。
            let before = try await desk.everything()
            try await desk.editor.delete(event, scope: .thisAndFuture)
            #expect(try await desk.week(1, 5).isEmpty)
            try await desk.editor.undo()
            #expect(try await desk.everything() == before)
        }
    }

    @Test func 全天_多天_跨年() async throws {
        try await run { desk in
            let trip = EventTime.allDay(first: .init(year: 2027, month: 12, day: 30), last: .init(year: 2028, month: 1, day: 2))
            let one = EventTime.allDay(first: .init(year: 2027, month: 1, day: 5), last: .init(year: 2027, month: 1, day: 5))
            for time in [trip, one] {
                let event = try await desk.editor.create(EventFields(title: "出行", time: time, calendar: desk.calendar))
                #expect(event.fields.time == time)
            }
            #expect(try await desk.week(1, 5).map(\.fields.time) == [one])
            // 2027 年最后一周和 2028 年第一周都看得到。
            #expect(try await desk.week(12, 30).map(\.fields.time) == [trip])
            #expect(try await desk.week(12, 27).map(\.fields.time) == [trip])
            #expect(try await desk.week(12, 20).isEmpty)
        }
    }

    @Test func 全天和有钟点互相转换() async throws {
        try await run { desk in
            var event = try await desk.add("整理", desk.at(1, 5, 9), hours: 1)
            let timed = event.fields
            var fields = timed
            fields.time = .allDay(first: .init(year: 2027, month: 1, day: 6), last: .init(year: 2027, month: 1, day: 7))
            event = try await desk.editor.update(event, to: fields)
            #expect(event.fields == fields)
            event = try await desk.editor.update(event, to: timed)
            #expect(event.fields == timed)
            try await desk.editor.undo()
            #expect(try await desk.week(1, 5).map(\.fields) == [fields])
        }
    }

    @Test func 边界上的日程不重复算() async throws {
        try await run { desk in
            try await desk.add("跨零点", desk.at(1, 5, 22), hours: 4)
            try await desk.add("零点结束", desk.at(1, 7, 23), hours: 1)
            try await desk.add("没有长度", desk.at(1, 9, 0), hours: 0)
            func titles(_ day: Int) async throws -> [String] {
                let day = CalendarDay(year: 2027, month: 1, day: day)
                let range = DateInterval(start: day.start(in: desk.zone), end: day.adding(days: 1).start(in: desk.zone))
                return try await desk.events(in: range).map(\.fields.title)
            }
            var found: [[String]] = []
            for day in 5...9 { found.append(try await titles(day)) }
            #expect(found == [["跨零点"], ["跨零点"], ["零点结束"], [], ["没有长度"]])
        }
    }

    // MARK: 时区

    @Test func 换时区后_全天和浮动不动_有时区的换钟点() async throws {
        try await run { desk in
            let floating = EventTime.floating(
                start: .init(day: .init(year: 2027, month: 1, day: 5), hour: 9, minute: 0),
                end: .init(day: .init(year: 2027, month: 1, day: 5), hour: 10, minute: 0))
            let allDay = EventTime.allDay(first: .init(year: 2027, month: 1, day: 6), last: .init(year: 2027, month: 1, day: 6))
            let zoned = EventTime.timed(desk.at(1, 7, 9), desk.at(1, 7, 10), desk.zone)
            for time in [floating, allDay, zoned] {
                try await desk.editor.create(EventFields(title: "事", time: time, calendar: desk.calendar))
            }
            await desk.bench.setZone("America/New_York")
            let newYork = try #require(TimeZone(identifier: "America/New_York"))
            let events = try await desk.events(in: Week(containing: .init(year: 2027, month: 1, day: 5)).interval(in: newYork))
            #expect(Set(events.map(\.fields.time)) == [floating, allDay, zoned])
            // 换了时区以后撤销，不能误认为别处改过。
            for _ in 0..<3 { try await desk.editor.undo() }
            #expect(try await desk.everything().isEmpty)
        }
    }

    @Test func 别的时区里的日程保留自己的时区() async throws {
        try await run { desk in
            let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
            var fields = desk.fields("东京电话会", desk.at(1, 5, 9), hours: 1)
            fields.time = .timed(desk.at(1, 5, 9), desk.at(1, 5, 10), tokyo)
            let event = try await desk.editor.create(fields)
            fields.time = fields.time.moved(days: 1, seenIn: desk.zone)
            let moved = try await desk.editor.update(event, to: fields)
            #expect(moved.fields.time == .timed(desk.at(1, 6, 9), desk.at(1, 6, 10), tokyo))
        }
    }

    // MARK: 重复规则

    static let rules: [(Recurrence, day: Int)] = [
        (Recurrence(.daily, interval: 3, end: .count(20)), 4),
        (Recurrence(.weekly, end: .count(30), weekdays: [.init(1), .init(3), .init(5)]), 4),
        (Recurrence(.weekly, interval: 2), 5),
        (Recurrence(.monthly, daysOfMonth: [31]), 31),
        (Recurrence(.monthly).fitted(to: CalendarDay(year: 2027, month: 1, day: 31)), 31),
        (Recurrence(.monthly).fitted(to: CalendarDay(year: 2027, month: 1, day: 30)), 30),
        (Recurrence(.monthly, weekdays: [.init(2, ordinal: 2)]), 12),
        (Recurrence(.monthly, weekdays: [.init(5, ordinal: -1)]), 29),
        (Recurrence(.monthly, weekdays: (1...5).map { .init($0) }, positions: [-1]), 29),
        (Recurrence(.yearly), 4),
        (Recurrence(.yearly, weekdays: [.init(1, ordinal: 1)], months: [1]), 4),
    ]

    @Test(arguments: rules.indices) func 重复规则推算出来的每一次都对得上(_ index: Int) async throws {
        let (rule, day) = Self.rules[index]
        try await run { desk in
            var fields = desk.fields("重复", desk.at(1, day, 9), hours: 1)
            fields.recurrence = rule
            let event = try await desk.editor.create(fields)
            #expect(event.fields.recurrence == rule)
            let range = DateInterval(start: desk.at(1, 1, 0), end: desk.at(1, 1, 0, year: 2029))
            let found = try await desk.events(in: range).map(\.fields.time.ownStart).sorted()
            let expected = RecurrenceExpander.times(of: fields.time, rule, before: range.end, seenIn: desk.zone)
            #expect(found == expected.map(\.ownStart))
            #expect(found.count > 1)
        }
    }

    @Test func 夏令时前后钟点不变() async throws {
        // 纽约 2027 年 3 月 14 日拨快，2:00 到 3:00 不存在；11 月 7 日拨慢，1:00 到 2:00 有两遍。
        for (month, day, hour) in [(3, 11, 9), (3, 11, 2), (11, 4, 1), (11, 4, 9)] {
            try await run(zone: "America/New_York") { desk in
                var fields = desk.fields("早课", desk.at(month, day, hour, 30), hours: 1)
                fields.recurrence = Recurrence(.daily, end: .count(6))
                try await desk.editor.create(fields)
                let range = DateInterval(start: desk.at(month, day, 0), end: desk.at(month, day + 7, 0))
                let events = try await desk.events(in: range)
                let expected = RecurrenceExpander.times(
                    of: fields.time, try #require(fields.recurrence), before: range.end, seenIn: desk.zone)
                // 重复的那一小时，系统取第二遍，我们推算取第一遍。钟面上是同一个钟点。
                #expect(Set(events.map(\.fields.time.ownStart)) == Set(expected.map(\.ownStart)))
                #expect(events.count == 6)
                let clocks = Set(events.map { WallTime($0.fields.time.interval(in: desk.zone).start, in: desk.zone).hour })
                #expect(clocks == (month == 3 && hour == 2 ? [2, 3] : [hour]))
            }
        }
    }

    // MARK: 重复日程的两种改法

    @Test(arguments: [0, 2, 5]) func 只改这一次(_ index: Int) async throws {
        try await run { desk in
            let days = try await desk.daily(6)
            try await desk.checkUndo {
                var fields = days[index].fields
                fields.title = "改过"
                fields.time = fields.time.moved(minutes: 120, seenIn: desk.zone)
                let event = try await desk.editor.update(days[index], to: fields, scope: .thisOnly)
                #expect(event.isDetached)
                var expected = Array(repeating: "每天 9", count: 6)
                expected[index] = "改过 11"
                try await desk.expect(titles: expected)
            }
        }
    }

    @Test(arguments: [0, 2, 5]) func 只删这一次(_ index: Int) async throws {
        try await run { desk in
            let days = try await desk.daily(6)
            try await desk.checkUndo {
                try await desk.editor.delete(days[index], scope: .thisOnly)
                #expect(try await desk.series().count == 5)
            }
        }
    }

    @Test(arguments: [0, 2, 5]) func 改这次及以后(_ index: Int) async throws {
        try await run { desk in
            let days = try await desk.daily(6)
            try await desk.checkUndo {
                var fields = days[index].fields
                fields.title = "改过"
                fields.time = fields.time.moved(minutes: 120, seenIn: desk.zone)
                try await desk.editor.update(days[index], to: fields, scope: .thisAndFuture)
                let expected = (0..<6).map { $0 < index ? "每天 9" : "改过 11" }
                try await desk.expect(titles: expected)
            }
        }
    }

    @Test(arguments: [0, 2, 5]) func 删这次及以后(_ index: Int) async throws {
        try await run { desk in
            let days = try await desk.daily(6)
            try await desk.checkUndo {
                try await desk.editor.delete(days[index], scope: .thisAndFuture)
                #expect(try await desk.series().count == index)
            }
        }
    }

    @Test func 没有尽头的重复也能拆开再撤销() async throws {
        try await run { desk in
            var fields = desk.fields("每天", desk.at(1, 4, 9), hours: 1)
            fields.recurrence = Recurrence(.daily)
            try await desk.editor.create(fields)
            let day = try #require(try await desk.week(1, 11).first)
            try await desk.checkUndo {
                var later = day.fields
                later.time = later.time.moved(minutes: 60, seenIn: desk.zone)
                try await desk.editor.update(day, to: later, scope: .thisAndFuture)
                #expect(try await desk.week(1, 4).allSatisfy { desk.hour($0) == 9 })
                #expect(try await desk.week(1, 11).allSatisfy { desk.hour($0) == 10 })
                #expect(try await desk.week(1, 11).count == 7)
            }
        }
    }

    @Test func 改以后各次时_删掉的不会回来_单独改过的还在() async throws {
        try await run { desk in
            var days = try await desk.daily(8)
            try await desk.editor.delete(days[5], scope: .thisOnly)
            var own = days[6].fields
            own.title = "单独改过"
            try await desk.editor.update(days[6], to: own, scope: .thisOnly)
            days = try await desk.series()
            try await desk.checkUndo {
                var fields = days[3].fields
                fields.time = fields.time.moved(minutes: 60, seenIn: desk.zone)
                try await desk.editor.update(days[3], to: fields, scope: .thisAndFuture)
                let expected = ["每天 9", "每天 9", "每天 9", "每天 10", "每天 10", "单独改过 10", "每天 10"]
                try await desk.expect(titles: expected)
            }
        }
    }

    @Test func 从单独改过的一次开始改以后() async throws {
        try await run { desk in
            var days = try await desk.daily(5)
            var own = days[2].fields
            own.time = own.time.moved(minutes: 300, seenIn: desk.zone)
            try await desk.editor.update(days[2], to: own, scope: .thisOnly)
            days = try await desk.series()
            try await desk.checkUndo {
                var fields = days[2].fields
                fields.title = "以后"
                try await desk.editor.update(days[2], to: fields, scope: .thisAndFuture)
                try await desk.expect(titles: ["每天 9", "每天 9", "以后 14", "以后 9", "以后 9"])
            }
        }
    }

    @Test func 挪到别的星期几_以后每次都跟着挪() async throws {
        for end in [Recurrence.End.count(6), .never] {
            try await run { desk in
                var fields = desk.fields("周会", desk.at(1, 5, 9), hours: 1)
                fields.recurrence = Recurrence(.weekly, end: end, weekdays: [.init(2)])
                try await desk.editor.create(fields)
                let third = try #require(try await desk.week(1, 19).first)
                try await desk.checkUndo {
                    var moved = third.fields
                    moved.time = moved.time.moved(days: 1, seenIn: desk.zone)
                    try await desk.editor.update(third, to: moved, scope: .thisAndFuture)
                    let range = DateInterval(start: desk.at(1, 1, 0), end: desk.at(3, 1, 0))
                    let days = try await desk.events(in: range).map(\.fields.time.ownStart.day.weekday)
                    #expect(days.count == (end == .never ? 8 : 6))
                    #expect(days.filter { $0 == 2 }.count == 2)
                    #expect(days.filter { $0 == 3 }.count == days.count - 2)
                }
            }
        }
    }

    @Test func 从中间开始不再重复() async throws {
        try await run { desk in
            let days = try await desk.daily(5)
            try await desk.checkUndo {
                var fields = days[2].fields
                fields.recurrence = nil
                try await desk.editor.update(days[2], to: fields, scope: .thisAndFuture)
                try await desk.expect(titles: ["每天 9", "每天 9", "每天 9"])
                #expect(try await desk.series().map(\.isRecurring) == [true, true, false])
            }
        }
    }

    @Test func 从中间开始换一种重复() async throws {
        try await run { desk in
            let days = try await desk.daily(5)
            try await desk.checkUndo {
                var fields = days[2].fields
                fields.recurrence = Recurrence(.daily, interval: 2, end: .count(3))
                try await desk.editor.update(days[2], to: fields, scope: .thisAndFuture)
                let found = try await desk.series().map(\.fields.time.ownStart.day.day)
                #expect(found == [4, 5, 6, 8, 10])
            }
        }
    }

    @Test func 单件变成重复再撤销() async throws {
        try await run { desk in
            let event = try await desk.add("晨跑", desk.at(1, 4, 7), hours: 1)
            try await desk.checkUndo {
                var fields = event.fields
                fields.recurrence = Recurrence(.daily, end: .count(3))
                try await desk.editor.update(event, to: fields)
                #expect(try await desk.series().count == 3)
            }
        }
    }

    @Test func 拆开后再从前面删_后面那段一起删_也能撤销() async throws {
        try await run { desk in
            var days = try await desk.daily(8)
            var fields = days[4].fields
            fields.title = "后半"
            try await desk.editor.update(days[4], to: fields, scope: .thisAndFuture)
            days = try await desk.series()
            try await desk.checkUndo {
                try await desk.editor.delete(days[1], scope: .thisAndFuture)
                try await desk.expect(titles: ["每天 9"])
            }
        }
    }

    @Test func 撤销前面的拆分_不会带走后面拆出去的那段() async throws {
        try await run { desk in
            var days = try await desk.daily(8)
            for (index, title) in [(5, "后段"), (2, "中段")] {
                var fields = days[index].fields
                fields.title = title
                try await desk.editor.update(days[index], to: fields, scope: .thisAndFuture)
                days = try await desk.series()
            }
            #expect(try await desk.titles().map { $0.prefix(2) } == ["每天", "每天", "中段", "中段", "中段", "后段", "后段", "后段"])
            try await desk.editor.undo()
            #expect(try await desk.titles().map { $0.prefix(2) } == ["每天", "每天", "每天", "每天", "每天", "后段", "后段", "后段"])
            try await desk.editor.undo()
            try await desk.expect(titles: Array(repeating: "每天 9", count: 8))
        }
    }

    // MARK: 换日历

    @Test func 单件可以换日历_重复的整组不动() async throws {
        try await run { desk in
            let event = try await desk.add("晚饭", desk.at(1, 5, 19), hours: 2)
            try await desk.checkUndo {
                var fields = event.fields
                fields.calendar = desk.bench.other
                let moved = try await desk.editor.update(event, to: fields)
                #expect(moved.fields.calendar == desk.bench.other)
            }
            // 系统会把整组都搬走，哪怕只说改这一次。所以不让这么改。
            let days = try await desk.daily(4)
            let before = try await desk.everything()
            var fields = days[1].fields
            fields.calendar = desk.bench.other
            for scope in [EditScope.thisOnly, .thisAndFuture] {
                await #expect(throws: CalendarError.recurringCalendarChange) {
                    try await desk.editor.update(days[1], to: fields, scope: scope)
                }
            }
            #expect(try await desk.everything() == before)
        }
    }

    // MARK: 出错

    @Test func 只读日历不能写() async throws {
        try await run { desk in
            var fields = desk.fields("元旦", desk.at(1, 5, 9), hours: 1)
            fields.calendar = desk.bench.readOnly
            await #expect(throws: CalendarError.calendarReadOnly) { try await desk.editor.create(fields) }
            fields.calendar = "没有这个日历"
            await #expect(throws: CalendarError.calendarNotFound) { try await desk.editor.create(fields) }
            let calendars = try await desk.store.calendars()
            #expect(calendars.first { $0.id == desk.bench.readOnly }?.isWritable == false)
            #expect(await desk.editor.history == EditHistory())
        }
    }

    @Test func 结束早于开始不能存() async throws {
        try await run { desk in
            let event = try await desk.add("会", desk.at(1, 5, 9), hours: 1)
            var fields = event.fields
            fields.time = .timed(desk.at(1, 5, 9), desk.at(1, 5, 8), desk.zone)
            await #expect(throws: CalendarError.invalidTime) { try await desk.editor.update(event, to: fields) }
            #expect(try await desk.week(1, 5).map(\.fields) == [event.fields])
        }
    }

    @Test func 中途出错时前面的改动也不算数() async throws {
        try await run { desk in
            let event = try await desk.add("会", desk.at(1, 5, 9), hours: 1)
            let before = try await desk.everything()
            let extra = desk.fields("多出来的", desk.at(1, 6, 9), hours: 1)
            await #expect(throws: CalendarError.cannotRestore) {
                try await desk.store.perform { transaction in
                    _ = try transaction.insert(extra)
                    try transaction.remove(event, scope: .thisOnly)
                    throw CalendarError.cannotRestore
                }
            }
            #expect(try await desk.everything() == before)
        }
    }

    // MARK: 别处也在改

    @Test func 别处改了会通知() async throws {
        try await run { desk in
            let changes = await desk.store.changes()
            let fields = desk.fields("别处加的", desk.at(1, 5, 9), hours: 1)
            try await Task.sleep(for: .milliseconds(50))
            _ = try await desk.bench.outside.perform { try $0.insert(fields) }
            let told = await withTaskGroup(of: Bool.self) { group in
                group.addTask { await changes.first { _ in true } != nil }
                group.addTask {
                    try? await Task.sleep(for: .seconds(5))
                    return false
                }
                let first = await group.next() ?? false
                group.cancelAll()
                return first
            }
            #expect(told)
            #expect(try await desk.week(1, 5).map(\.fields) == [fields])
        }
    }

    @Test func 别处删了_再改就说不在了() async throws {
        try await run { desk in
            let event = try await desk.add("会", desk.at(1, 5, 9), hours: 1)
            let days = try await desk.daily(4)
            try await desk.bench.outside.perform { transaction in
                try transaction.remove(event, scope: .thisOnly)
                try transaction.remove(days[2], scope: .thisOnly)
            }
            for gone in [event, days[2]] {
                var fields = gone.fields
                fields.title = "新名字"
                await #expect(throws: CalendarError.eventNotFound) { try await desk.editor.update(gone, to: fields) }
                await #expect(throws: CalendarError.eventNotFound) { try await desk.editor.delete(gone) }
            }
        }
    }

    @Test func 别处改过_撤销不覆盖它_还能继续撤销更早的() async throws {
        try await run { desk in
            let first = try await desk.add("先加的", desk.at(1, 5, 9), hours: 1)
            let second = try await desk.add("后加的", desk.at(1, 6, 9), hours: 1)
            var fields = second.fields
            fields.title = "别处改的名字"
            let outside = fields
            _ = try await desk.bench.outside.perform { try $0.update(second, to: outside, scope: .thisOnly) }
            await #expect(throws: CalendarError.changedElsewhere) { try await desk.editor.delete(second) }
            let label = EditLabel(kind: .create, title: "后加的")
            await #expect(throws: UndoError(label: label, isRedo: false, reason: .changedElsewhere)) {
                try await desk.editor.undo()
            }
            #expect(try await desk.week(1, 5).map(\.fields.title).sorted() == ["先加的", "别处改的名字"].sorted())
            let undone = try await desk.editor.undo()
            #expect(undone?.title == first.fields.title)
            #expect(try await desk.week(1, 5).map(\.fields.title) == ["别处改的名字"])
        }
    }

    @Test(arguments: [0, 2]) func 同一次单独改两回_前一回的不丢(_ index: Int) async throws {
        try await run { desk in
            let events = try await desk.daily(4)
            var moved = events[index].fields
            moved.time = moved.time.moved(minutes: 45, seenIn: desk.zone)
            let first = try await desk.editor.update(events[index], to: moved)
            try await desk.checkUndo {
                var renamed = first.fields
                renamed.title = "改过两回"
                try await desk.editor.update(first, to: renamed)
                let now = try #require(try await desk.series().dropFirst(index).first)
                #expect(now.fields == renamed)
                #expect(try await desk.series().filter(\.isDetached).count == 1)
            }
            // 再把名字改回和整组一样，时间还是单独改过的。
            #expect(try await desk.series()[index].fields.time == moved.time)
        }
    }

    // MARK: 一长串改动

    /// 随便改一串，全部撤销要回到最初，全部重做要回到最后。
    @Test(arguments: 1...Bench.seeds) func 一长串改动全部撤销再全部重做(_ seed: UInt64) async throws {
        try await run { desk in
            var random = Seeded(state: seed)
            var log: [String] = []
            var states = [try await desk.everything()]
            try await desk.daily(7)
            states.append(try await desk.everything())
            try await desk.add("单件", desk.at(1, 6, 15), hours: 1)
            states.append(try await desk.everything())
            for step in 0..<8 {
                guard let event = try await desk.series().randomElement(using: &random) else { break }
                let scope: EditScope = event.isRecurring && Bool.random(using: &random) ? .thisAndFuture : .thisOnly
                var fields = event.fields
                let what = "\(fields.title) \(fields.time.ownStart.wall.formatted(.iso8601)) \(scope)"
                switch Int.random(in: 0..<4, using: &random) {
                case 0:
                    log.append("删 \(what)")
                    try await desk.editor.delete(event, scope: scope)
                case 1:
                    log.append("改名 \(what)")
                    fields.title = "第 \(step) 步"
                    try await desk.editor.update(event, to: fields, scope: scope)
                default:
                    let minutes = Int.random(in: 1...8, using: &random) * 15
                    log.append("挪 \(minutes) 分钟 \(what)")
                    fields.time = fields.time.moved(minutes: minutes, seenIn: desk.zone)
                    try await desk.editor.update(event, to: fields, scope: scope)
                }
                states.append(try await desk.everything())
            }
            func step(_ undo: Bool, _ expected: [Desk.Line: Int], _ index: Int) async throws {
                do {
                    _ = undo ? try await desk.editor.undo() : try await desk.editor.redo()
                } catch {
                    Issue.record(error, "第 \(index) 步 \(undo ? "撤销" : "重做") \(log)")
                    throw error
                }
                let found = try await desk.everything()
                try #require(
                    found == expected, "第 \(index) 步 \(undo ? "撤销" : "重做") \(log) \(Desk.difference(found, expected))")
            }
            for index in states.indices.dropLast().reversed() { try await step(true, states[index], index) }
            #expect(await desk.editor.history.undo == nil)
            for index in states.indices.dropFirst() { try await step(false, states[index], index) }
        }
    }

    private func run(zone: String = "Asia/Shanghai", _ body: (Desk) async throws -> Void) async throws {
        let bench = try await Bench.open(zone: zone)
        do {
            try await body(Desk(bench: bench, zone: try #require(TimeZone(identifier: zone))))
        } catch {
            try? await bench.close()
            throw error
        }
        try await bench.close()
    }
}
