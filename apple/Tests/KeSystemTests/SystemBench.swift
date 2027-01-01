import EventKit
import Foundation
import KeEventKit
import Testing

@testable import KeCore

#if !targetEnvironment(simulator)
    #error("只能在模拟器里跑：这些测试会读写系统日历。")
#endif

/// 行为测试的场地：模拟器里的系统日历。每个测试新建两个日历，用完删掉。
struct Bench: Sendable {
    /// 随机改动试几组。
    static let seeds: UInt64 = 40
    let store: any CalendarStore = EventKitCalendarStore()
    let outside: any CalendarStore = EventKitCalendarStore()
    let calendar: String
    let other: String
    let readOnly: String
    /// 本地日历不记忙闲。
    let availability = Availability.notSupported

    static func open(zone: String) async throws -> Bench {
        NSTimeZone.default = TimeZone(identifier: zone) ?? .gmt
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw CalendarError.noAccess(.denied) }
        // 刚开机的模拟器，默认日历和只读日历会有一小会儿读不到，要换新的 store 再看。
        var found: (setup: EKEventStore, source: EKSource, readOnly: EKCalendar)?
        for _ in 0..<100 where found == nil {
            let setup = EKEventStore()
            if let source = setup.defaultCalendarForNewEvents?.source,
                let readOnly = setup.calendars(for: .event).first(where: { !$0.allowsContentModifications })
            {
                found = (setup, source, readOnly)
            } else {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        let (setup, source, readOnly) = try #require(found, "等了十秒，还没有默认日历或者只读日历")
        func make(_ title: String) throws -> String {
            let calendar = EKCalendar(for: .event, eventStore: setup)
            calendar.title = title
            calendar.source = source
            try setup.saveCalendar(calendar, commit: true)
            return calendar.calendarIdentifier
        }
        return Bench(calendar: try make("测试一"), other: try make("测试二"), readOnly: readOnly.calendarIdentifier)
    }

    func setZone(_ zone: String) async { NSTimeZone.default = TimeZone(identifier: zone) ?? .gmt }

    func close() async throws {
        let setup = EKEventStore()
        for id in [calendar, other] {
            if let calendar = setup.calendar(withIdentifier: id) { try setup.removeCalendar(calendar, commit: true) }
        }
    }
}

/// 只有系统日历才有的情况。
@Suite(.serialized) struct SystemOnlyTests {
    /// 每次改动都要把整个日历里的重复日程看几遍。真实的日历里有几十组，不能让人等。
    @Test func 一个日历里有四十组没有尽头的重复_改一次和撤销都不用等() async throws {
        let bench = try await Bench.open(zone: "Asia/Shanghai")
        let calendar = bench.calendar
        let start = CalendarDay(year: 2027, month: 1, day: 4).start(in: .gmt)
        try await bench.store.perform { store in
            for index in 0..<40 {
                let from = start + Double(index % 5) * 86400 + Double(index) * 900
                _ = try store.insert(
                    EventFields(
                        title: "第 \(index) 组", time: .timed(from, from + 1800, .gmt), calendar: calendar,
                        availability: bench.availability, recurrence: Recurrence(.weekly)))
            }
        }
        let editor = CalendarEditor(store: bench.store)
        let events = try await bench.store.events(in: DateInterval(start: start, duration: 86400))
            .filter { $0.fields.calendar == calendar }
        let event = try #require(events.first)
        // 只读一遍、只存一次各要多久，用来看时间花在哪里。
        let range = CalendarChange.range(around: start, in: .gmt)
        let reading = try await ContinuousClock().measure {
            _ = try await bench.store.perform { try $0.events(in: range, calendar: calendar).count }
        }
        let writing = try await ContinuousClock().measure {
            try await bench.store.perform { store in
                var renamed = event.fields
                renamed.title = "换个名字"
                let new = try store.update(event, to: renamed, scope: .thisOnly)
                _ = try store.update(new, to: event.fields, scope: .thisOnly)
            }
        }
        var times: [Duration] = []
        // 单独改过的那组，再改整组要先问，所以两种改法各用一组。挪 5 分钟，不和别的组撞上同一个钟点。
        for (event, scope) in zip(events, [EditScope.thisOnly, .thisAndFuture]) {
            var moved = event.fields
            moved.time = moved.time.moved(minutes: 5, seenIn: .gmt)
            times.append(try await ContinuousClock().measure { try await editor.update(event, to: moved, scope: scope) })
            times.append(try await ContinuousClock().measure { try await editor.undo() })
        }
        Attachment.record("读一遍 \(reading)，存两次 \(writing)，改和撤销 \(times)", named: "改和撤销用了多久.txt")
        try await bench.close()
        #expect(times.count == 4)
        #expect(times.allSatisfy { $0 < .seconds(5) }, "\(times)")
    }
}
