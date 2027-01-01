import Foundation
import Testing

@testable import KeCore

/// 行为测试共用的小工具。
struct Desk: Sendable {
    let bench: Bench
    let zone: TimeZone
    let editor: CalendarEditor

    init(bench: Bench, zone: TimeZone) {
        self.bench = bench
        self.zone = zone
        editor = CalendarEditor(store: bench.store)
    }

    var store: any CalendarStore { bench.store }
    var calendar: String { bench.calendar }

    func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0, year: Int = 2027) -> Date {
        WallTime(day: CalendarDay(year: year, month: month, day: day), hour: hour, minute: minute).date(in: zone)
    }

    func hour(_ event: Event) -> Int { WallTime(event.fields.time.interval(in: zone).start, in: zone).hour }

    func fields(_ title: String, _ start: Date, hours: Double) -> EventFields {
        let end = Calendar.ke(zone).date(byAdding: .minute, value: Int(hours * 60), to: start) ?? start
        return EventFields(title: title, time: .timed(start, end, zone), calendar: calendar, availability: bench.availability)
    }

    @discardableResult
    func add(_ title: String, _ start: Date, hours: Double) async throws -> Event {
        try await editor.create(fields(title, start, hours: hours))
    }

    /// 从 1 月 4 日周一起，每天 9 点，一共几次。
    @discardableResult
    func daily(_ count: Int) async throws -> [Event] {
        var fields = fields("每天", at(1, 4, 9), hours: 1)
        fields.recurrence = Recurrence(.daily, end: .count(count))
        let id = try await editor.create(fields).id.series
        let events = try await series().filter { $0.id.series == id }
        try #require(events.count == count)
        return events
    }

    /// 1 月里的日程，按原本排的日子排好。
    func series() async throws -> [Event] {
        try await events(in: DateInterval(start: at(1, 1, 0), end: at(2, 1, 0)))
            .sorted { (key($0), $0.fields.title) < (key($1), $1.fields.title) }
    }

    private func key(_ event: Event) -> Date {
        event.id.occurrence?.date(in: zone) ?? event.fields.time.interval(in: zone).start
    }

    func titles() async throws -> [String] { try await series().map { "\($0.fields.title) \(hour($0))" } }

    func expect(titles expected: [String], _ location: SourceLocation = #_sourceLocation) async throws {
        let found = try await titles()
        #expect(found == expected, sourceLocation: location)
    }

    func week(_ month: Int, _ day: Int) async throws -> [Event] {
        let week = Week(containing: CalendarDay(year: 2027, month: month, day: day))
        return try await events(in: week.interval(in: zone)).sorted(by: Event.inOrder(in: zone))
    }

    /// 只看测试日历。模拟器里还有系统自带的生日和节假日。
    func events(in range: DateInterval) async throws -> [Event] {
        try await store.events(in: range).filter { [bench.calendar, bench.other].contains($0.fields.calendar) }
    }

    /// 两个测试日历里的全部内容，不看编号。用来比较“和原来一模一样”。
    struct Line: Hashable {
        let fields: EventFields
        let occurrence: OccurrenceKey?
    }

    static func difference(_ found: [Line: Int], _ expected: [Line: Int]) -> String {
        func text(_ line: Line) -> String {
            "\(line.fields.title) \(line.fields.time.ownStart.wall.formatted(.iso8601)) \(String(describing: line.fields.recurrence?.end))"
        }
        let extra = found.filter { expected[$0.key] != $0.value }.keys.map(text).sorted()
        let missing = expected.filter { found[$0.key] != $0.value }.keys.map(text).sorted()
        return "多了 \(extra) 少了 \(missing)"
    }

    func everything() async throws -> [Line: Int] {
        let range = DateInterval(start: at(1, 1, 0, year: 2026), end: at(6, 1, 0, year: 2029))
        let events = try await events(in: range)
        let lines = events.map { event in
            // 有尽头的重复不比“共几次”：每一次都在比较范围里，已经逐个比过了。
            var fields = event.fields
            if let end = fields.recurrence?.end, end != .never { fields.recurrence?.end = .count(0) }
            return Line(fields: fields, occurrence: event.id.occurrence)
        }
        return Dictionary(grouping: lines, by: { $0 }).mapValues(\.count)
    }

    /// 做一次改动，撤销要回到原样，重做要回到改动后，再撤销还能回到原样。
    func checkUndo(_ body: () async throws -> Void) async throws {
        let before = try await everything()
        try await body()
        let after = try await everything()
        #expect(before != after)
        for _ in 0..<2 {
            #expect(try await editor.undo() != nil)
            #expect(try await everything() == before)
            #expect(try await editor.redo() != nil)
            #expect(try await everything() == after)
        }
        try await editor.undo()
        #expect(try await everything() == before)
    }
}

extension Desk {
    /// 不整齐的改动：先不做，说不能撤销；答应以后才做，做完之前的记录也清空。body 的参数是 withoutUndo。
    func checkNoUndo(_ body: (Bool) async throws -> Void) async throws {
        let before = try await everything()
        let history = await editor.history
        let error = await #expect(throws: CalendarError.self) { try await body(false) }
        #expect(error?.losses != nil)
        #expect(try await everything() == before)
        #expect(await editor.history == history)
        try await body(true)
        #expect(try await everything() != before)
        #expect(await editor.history == EditHistory())
    }
}

extension CalendarError {
    /// 不能撤销的原因。不是这种错误就是 nil。
    var losses: Set<Loss>? { if case .cannotUndo(let losses) = self { losses } else { nil } }

    /// 系统做不好，所以不让做。
    var isRefusal: Bool {
        switch self {
        case .ambiguousRecurrence, .hasOwnChanges: true
        default: false
        }
    }
}

/// 每次结果都一样的随机数。
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
