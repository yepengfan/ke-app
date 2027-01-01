import Foundation
import KeCore

/// 行为测试的场地：内存实现。
struct Bench: Sendable {
    /// 随机改动试几组。
    static let seeds: UInt64 = 200
    let store: any CalendarStore
    /// 另一个连接，模拟别的 app 在改同一个日历。
    let outside: any CalendarStore
    let calendar = "work"
    let other = "home"
    let readOnly = "holidays"
    let availability = Availability.busy
    private let memory: InMemoryCalendarStore

    static func open(zone: String) async throws -> Bench {
        let zone = TimeZone(identifier: zone) ?? .gmt
        return Bench(
            memory: InMemoryCalendarStore(
                calendars: [
                    CalendarInfo(id: "work", title: "工作", isDefault: true), CalendarInfo(id: "home", title: "家人"),
                    CalendarInfo(id: "holidays", title: "节假日", isWritable: false),
                ], zone: zone))
    }

    private init(memory: InMemoryCalendarStore) {
        self.memory = memory
        store = memory
        outside = memory
    }

    func setZone(_ zone: String) async { await memory.setZone(TimeZone(identifier: zone) ?? .gmt) }
    func close() async throws {}
}
