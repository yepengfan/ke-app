import Foundation

public enum CalendarAccess: Hashable, Sendable {
    case notDetermined
    /// 用户拒绝了。
    case denied
    /// 被家长控制或公司管理限制，用户自己改不了。
    case restricted
    /// 只能添加，读不到已有的日程。
    case writeOnly
    case full
}

public enum EditScope: Hashable, Sendable {
    case thisOnly
    case thisAndFuture
}

public enum CalendarError: Error, Hashable, Sendable {
    case noAccess(CalendarAccess)
    case calendarNotFound
    case calendarReadOnly
    /// 日程已经不在了，多半是在别处删掉的。
    case eventNotFound
    /// 日程在别处改过，和手里这份对不上。
    case changedElsewhere
    /// 别人发来的邀请，时间由组织者定。
    case invitation
    /// 有参会人，拆开后参会人补不回来，所以不改。
    case hasAttendees
    /// 重复日程换日历，系统只会整组搬走。
    case recurringCalendarChange
    /// 从这一次往后有单独改过的，系统会把那次变成两件，所以不改。next 是最早能开始一起改的那天，没有就是 nil。
    case hasOwnChanges(next: CalendarDay?)
    /// 说不准重复规则该怎么跟着改。
    case ambiguousRecurrence
    case invalidTime
    /// 这一步做了就不能撤销，还没有做。把原因全部告诉用户，答应了再做。
    case cannotUndo(Set<Loss>)
    /// 没法恢复成原样，比如后来单独改过第一次。什么都没改，更早的也不能再撤销。
    case cannotRestore
    /// 保存了，但重新读出来的和要的不一样。
    case savedDifferently
    /// 系统日历不让保存，附带系统给的原因。
    case saveFailed(String)

    /// 为什么不能撤销，可能不止一个。
    public enum Loss: Hashable, Sendable {
        /// 要删的里面有参会人，补不回来。
        case attendees
        /// 会连带删掉以前拆出去的后面一段。
        case laterPart
        /// 连带删掉的那段里，单独改过的会留下来。
        case leftover
        /// 有单独改过的、删过的，或者以前拆开过，系统没有可靠的办法恢复。
        case uneven
        /// 重复规则 app 写不回去。
        case rule
    }
}

/// 日历存取的边界。真正的实现用 EventKit，测试和预览用内存。
public protocol CalendarStore: Sendable {
    func access() async -> CalendarAccess
    /// 没问过才会弹出系统的询问；问过的直接返回现在的状态。
    func requestAccess() async throws -> CalendarAccess
    /// 系统日历有变化时发一次，不管是谁改的。
    func changes() async -> AsyncStream<Void>
    /// 一组读写，要么全部成功，要么什么都没发生。
    func perform<T: Sendable>(_ body: @Sendable (any CalendarTransaction) throws -> T) async throws -> T
}

extension CalendarStore {
    public func calendars() async throws -> [CalendarInfo] {
        try await perform { $0.calendars() }
    }

    public func events(in range: DateInterval) async throws -> [Event] {
        try await perform { try $0.events(in: range, calendar: nil) }
    }
}

/// 只在 perform 里面能用。行为照着 EventKit，只做最基本的读写；规则和撤销在 CalendarEditor 里。
public protocol CalendarTransaction {
    /// 人现在所在的时区。
    var zone: TimeZone { get }
    func calendars() -> [CalendarInfo]
    func events(in range: DateInterval, calendar: String?) throws -> [Event]
    /// 一组重复日程在这段时间里的每一次。只读这一组，不用把整个日历都换算一遍。
    func occurrences(ofSeries series: String, calendar: String, in range: DateInterval) throws -> [Event]
    /// 单件日程，或者一组重复日程的第一次，内容是整组共用的那份。第一次被删掉、被单独改过，也照样给原来的。
    /// 第一次被单独改过时 isDetached 是 true。
    func first(ofSeries series: String) throws -> Event?
    func insert(_ fields: EventFields) throws -> Event
    /// 只写有变化的字段。
    func update(_ event: Event, to fields: EventFields, scope: EditScope) throws -> Event
    func remove(_ event: Event, scope: EditScope) throws
    /// 删掉一整组，或者一件单件，包括单独改过的几次。不连带从同一组拆出去的别的组。已经没有了就什么都不做。
    func remove(series: String) throws
}

extension CalendarTransaction {
    /// 现在的样子。被删掉或挪走了就是 nil。
    func current(_ event: Event) throws -> Event? {
        guard event.isRecurring else {
            let found = try first(ofSeries: event.id.series)
            return found?.isRecurring == false ? found : nil
        }
        let own = event.fields.time.interval(in: zone)
        let around = DateInterval(start: own.start, end: max(own.end, own.start + 1))
        return try events(in: around, calendar: event.fields.calendar).first { $0.id == event.id }
    }
}
