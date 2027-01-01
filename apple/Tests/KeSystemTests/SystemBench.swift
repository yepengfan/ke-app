import EventKit
import Foundation
import KeCore
import KeEventKit

#if !targetEnvironment(simulator)
    #error("只能在模拟器里跑：这些测试会读写系统日历。")
#endif

/// 行为测试的场地：模拟器里的系统日历。每个测试新建两个日历，用完删掉。
struct Bench: Sendable {
    /// 随机改动试几组。
    static let seeds: UInt64 = 10
    let store: any CalendarStore = EventKitCalendarStore()
    let outside: any CalendarStore = EventKitCalendarStore()
    let calendar: String
    let other: String
    let readOnly: String
    /// 本地日历不记忙闲。
    let availability = Availability.notSupported

    static func open(zone: String) async throws -> Bench {
        NSTimeZone.default = TimeZone(identifier: zone) ?? .gmt
        let setup = EKEventStore()
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess,
            let source = setup.defaultCalendarForNewEvents?.source,
            let readOnly = setup.calendars(for: .event).first(where: { !$0.allowsContentModifications })
        else { throw CalendarError.noAccess(.denied) }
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
