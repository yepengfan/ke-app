import CoreLocation
import EventKit
import Foundation
import KeCore

/// 系统日历。EKEventStore 不能跨线程用，所以全部关在这个 actor 里。
public actor EventKitCalendarStore: CalendarStore {
    private let onlyCalendar: String?
    private var store = EKEventStore()
    private var storeAccess: CalendarAccess?

    /// onlyCalendar：只读写叫这个名字的日历，别的日历当作不存在。在真实的 Mac 上验证时用。
    public init(onlyCalendar: String? = nil) {
        self.onlyCalendar = onlyCalendar
    }

    public func access() -> CalendarAccess { Self.access }

    private static var access: CalendarAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        case .writeOnly: .writeOnly
        case .fullAccess: .full
        @unknown default: .denied
        }
    }

    public func requestAccess() async throws -> CalendarAccess {
        // 结果以系统记的状态为准，返回值只说这一次点了什么。
        // 用一直留着的 store 去问。临时建一个，用户还没回答它就被释放，回答永远等不到。
        let problem: String? = await withCheckedContinuation { continuation in
            store.requestFullAccessToEvents { _, error in continuation.resume(returning: error?.localizedDescription) }
        }
        if let problem, Self.access == .notDetermined { throw CalendarError.saveFailed(problem) }
        return Self.access
    }

    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        // 权限变化后 store 会换新的，所以不限定是哪一个发的。
        let task = Task {
            for await _ in NotificationCenter.default.notifications(named: .EKEventStoreChanged).map({ _ in }) {
                continuation.yield()
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func perform<T: Sendable>(_ body: @Sendable (any CalendarTransaction) throws -> T) throws -> T {
        let access = Self.access
        guard access == .full else {
            storeAccess = access
            throw CalendarError.noAccess(access)
        }
        // 没有权限时建的 store 里是空的，拿到权限后要换一个。
        if storeAccess != .full { store = EKEventStore() }
        storeAccess = access
        // 每次都丢掉缓存，从日历里重新读。缓存可能是别处改动之前的，也可能带着上次没提交的改动。
        store.reset()
        let transaction = EventKitTransaction(store: store, onlyCalendar: onlyCalendar)
        do {
            let result = try body(transaction)
            if transaction.didWrite { try store.commit() }
            return result
        } catch {
            // 没提交的改动不会留下：下一次开始时会全部丢掉。
            throw EventKitTransaction.translate(error)
        }
    }
}

private final class EventKitTransaction: CalendarTransaction {
    private let store: EKEventStore
    private let onlyCalendar: String?
    private(set) var didWrite = false

    init(store: EKEventStore, onlyCalendar: String?) {
        self.store = store
        self.onlyCalendar = onlyCalendar
    }

    /// 全天和浮动日程，EventKit 按这个时区给出时刻，换算时必须用同一个。
    let zone = NSTimeZone.default

    // MARK: 读

    private var visible: [EKCalendar] {
        store.calendars(for: .event).filter { onlyCalendar == nil || $0.title == onlyCalendar }
    }

    func calendars() -> [CalendarInfo] {
        let main = store.defaultCalendarForNewEvents?.calendarIdentifier
        return visible.map { calendar in
            let color = calendar.cgColor.flatMap {
                $0.converted(
                    to: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent,
                    options: nil)
            }
            return CalendarInfo(
                id: calendar.calendarIdentifier, title: calendar.title, account: calendar.source?.title ?? "",
                color: color?.components?.prefix(3).map(Double.init) ?? [0.5, 0.5, 0.5],
                isWritable: calendar.allowsContentModifications, isDefault: calendar.calendarIdentifier == main)
        }
        .sorted { ($0.account, $0.title, $0.id) < ($1.account, $1.title, $1.id) }
    }

    func events(in range: DateInterval, calendar: String?) -> [Event] {
        events(in: range, calendar: calendar) { _ in true }
    }

    func occurrences(ofSeries series: String, calendar: String, in range: DateInterval) -> [Event] {
        events(in: range, calendar: calendar) { Self.series($0) == series }
    }

    private func events(in range: DateInterval, calendar: String?, where isWanted: (EKEvent) -> Bool) -> [Event] {
        let calendars = visible.filter { calendar == nil || $0.calendarIdentifier == calendar }
        guard !calendars.isEmpty else { return [] }
        var rules: [String: Recurrence?] = [:]
        return found(in: range, calendars).filter(isWanted).compactMap { read($0, &rules) }
            .filter { $0.fields.time.overlaps(range, in: zone) }
    }

    private func found(in range: DateInterval, _ calendars: [EKCalendar]) -> [EKEvent] {
        // 没有长度的日程正好在边界上时，系统不一定给，多查一秒，再由 overlaps 决定。
        store.events(
            matching: store.predicateForEvents(withStart: range.start - 1, end: range.end + 1, calendars: calendars))
    }

    func first(ofSeries series: String) -> Event? {
        var rules: [String: Recurrence?] = [:]
        guard let event = master(series), let first = read(event, &rules) else { return nil }
        guard event.isDetached, let key = first.id.occurrence else { return first }
        // 第一次被单独改过，系统给的就是改过的那份。从后面没改过的一次里找整组共用的内容。
        let start = key.date(in: zone)
        let end = Calendar.ke(zone).date(byAdding: .year, value: 3, to: start) ?? start
        let range = DateInterval(start: start, end: end)
        guard
            let plain = events(in: range, calendar: first.fields.calendar).first(where: {
                $0.id.series == series && !$0.isDetached
            })
        else { return first }
        var fields = plain.fields
        fields.time = fields.time.starting(at: key.wall(in: fields.time, seenIn: zone))
        return Event(id: first.id, fields: fields, attendees: first.attendees, isDetached: true)
    }

    private func master(_ series: String) -> EKEvent? {
        guard let event = store.event(withIdentifier: series) ?? leftover(series), let calendar = event.calendar,
            visible.contains(where: { $0.calendarIdentifier == calendar.calendarIdentifier })
        else { return nil }
        return event
    }

    /// 整组没了以后留下的那一件，按编号不一定拿得到。编号里有它原来的时间，在那前后找。
    private func leftover(_ id: String) -> EKEvent? {
        guard let mark = id.range(of: "/RID="), let seconds = TimeInterval(id[mark.upperBound...]) else { return nil }
        // 它可能被挪到了别的日子，前后各找一年。
        let day = Date(timeIntervalSinceReferenceDate: seconds)
        let calendar = Calendar.ke(zone)
        let start = calendar.date(byAdding: .year, value: -1, to: day) ?? day
        let end = calendar.date(byAdding: .year, value: 1, to: day) ?? day
        return found(in: DateInterval(start: start, end: end), visible).first { $0.eventIdentifier == id }
    }

    /// 单独改过的那几次，编号是“整组的编号/RID=原来的时间”。文档没写，模拟器里的行为测试会盯着它。
    private static func series(_ event: EKEvent) -> String? {
        guard let id = event.eventIdentifier else { return nil }
        guard let mark = id.range(of: "/RID=") else { return id }
        return String(id[..<mark.lowerBound])
    }

    private func read(_ event: EKEvent, _ rules: inout [String: Recurrence?]) -> Event? {
        guard var series = Self.series(event), let start = event.startDate, let end = event.endDate,
            let calendar = event.calendar
        else { return nil }
        var recurrence = event.recurrenceRules?.first.map(Recurrence.init)
        if event.isDetached {
            if rules[series] == nil {
                rules[series] = .some(store.event(withIdentifier: series)?.recurrenceRules?.first.map(Recurrence.init))
            }
            recurrence = rules[series] ?? nil
        }
        // 整组已经没了，只剩单独改过的这一次：系统不再标它是单独的，编号却还带着那组的。它自己算一件，用完整的编号。
        if recurrence == nil { series = event.eventIdentifier ?? series }
        let time = Self.time(start, end, allDay: event.isAllDay, event.timeZone, zone)
        let fields = EventFields(
            title: event.title ?? "", time: time, calendar: calendar.calendarIdentifier,
            place: event.structuredLocation.map(Place.init) ?? event.location.flatMap { $0.isEmpty ? nil : Place($0) },
            notes: event.notes.flatMap { $0.isEmpty ? nil : $0 }, url: event.url,
            alarms: (event.alarms ?? []).map(Alarm.init).sorted(by: Alarm.inOrder),
            availability: Availability(event.availability),
            recurrence: recurrence)
        var occurrence: OccurrenceKey?
        if recurrence != nil, let date = event.occurrenceDate {
            occurrence =
                Self.time(date, date, allDay: event.isAllDay, event.timeZone, zone).isZoned
                ? .instant(EventTime.timed(date, date, zone).interval(in: zone).start) : .wall(WallTime(date, in: zone))
        }
        return Event(
            id: EventID(series: series, occurrence: occurrence), fields: fields, attendees: Self.attendees(event),
            isDetached: event.isDetached && recurrence != nil)
    }

    private static func time(_ start: Date, _ end: Date, allDay: Bool, _ own: TimeZone?, _ zone: TimeZone) -> EventTime {
        if allDay {
            // 系统给的结束是最后一天的 23:59:59，有的账号给的是第二天零点，两种都算到最后那天。
            let last = max(start, end.addingTimeInterval(-1))
            return .allDay(first: CalendarDay(start, in: zone), last: CalendarDay(last, in: zone))
        }
        guard let own else { return .floating(start: WallTime(start, in: zone), end: WallTime(end, in: zone)) }
        return .timed(start, end, own)
    }

    private static func attendees(_ event: EKEvent) -> [Attendee] {
        guard event.hasAttendees else { return [] }
        let organizer = event.organizer?.url
        return (event.attendees ?? []).map { person in
            let status: Attendee.Status =
                switch person.participantStatus {
                case .accepted: .accepted
                case .declined: .declined
                case .tentative: .tentative
                case .pending: .pending
                default: .unknown
                }
            return Attendee(
                name: person.name ?? person.url.absoluteString, status: status, isMe: person.isCurrentUser,
                isOrganizer: person.url == organizer)
        }
            + (event.organizer.map { organizer in
                (event.attendees ?? []).contains { $0.url == organizer.url }
                    ? [] : [Attendee(name: organizer.name ?? "", isMe: organizer.isCurrentUser, isOrganizer: true)]
            } ?? [])
    }

    // MARK: 写

    func insert(_ fields: EventFields) throws -> Event {
        let event = EKEvent(eventStore: store)
        event.calendar = try calendar(fields.calendar)
        event.title = fields.title
        write(fields.time, to: event)
        event.structuredLocation = fields.place.map(EKStructuredLocation.init)
        event.notes = fields.notes
        event.url = fields.url
        event.alarms = fields.alarms.map(EKAlarm.init)
        write(fields.availability, to: event)
        event.recurrenceRules = fields.recurrence.map { [EKRecurrenceRule($0)] }
        try save(event, .futureEvents)
        return try result(event)
    }

    func update(_ event: Event, to fields: EventFields, scope: EditScope) throws -> Event {
        let target = try find(event)
        let old = event.fields
        if fields.calendar != old.calendar { target.calendar = try calendar(fields.calendar) }
        if fields.title != old.title { target.title = fields.title }
        if fields.time != old.time { write(fields.time, to: target) }
        if fields.place != old.place { target.structuredLocation = fields.place.map(EKStructuredLocation.init) }
        if fields.notes != old.notes { target.notes = fields.notes }
        if fields.url != old.url { target.url = fields.url }
        if fields.alarms != old.alarms { target.alarms = fields.alarms.map(EKAlarm.init) }
        if fields.availability != old.availability { write(fields.availability, to: target) }
        if fields.recurrence != old.recurrence, scope == .thisAndFuture {
            target.recurrenceRules = fields.recurrence.map { [EKRecurrenceRule($0)] }
        }
        try save(target, scope == .thisOnly ? .thisEvent : .futureEvents)
        return try result(target)
    }

    func remove(_ event: Event, scope: EditScope) throws {
        didWrite = true
        try store.remove(find(event), span: scope == .thisOnly ? .thisEvent : .futureEvents, commit: false)
    }

    func remove(series: String) throws {
        // 直接“删这次及以后”，系统会把从同一组拆出去的后面几段也删掉，所以先去掉规则，变成单件再删。
        // 第一次被单独改过时，它和整组的原件是两份，删掉一份才看得到另一份，所以删到没有为止。
        for _ in 0..<8 {
            guard let event = master(series) else { return }
            if event.hasRecurrenceRules {
                event.recurrenceRules = nil
                try save(event, .futureEvents)
            }
            didWrite = true
            try store.remove(event, span: .thisEvent, commit: false)
        }
    }

    private func save(_ event: EKEvent, _ span: EKSpan) throws {
        didWrite = true
        try store.save(event, span: span, commit: false)
    }

    private func result(_ event: EKEvent) throws -> Event {
        var rules: [String: Recurrence?] = [:]
        guard let event = read(event, &rules) else { throw CalendarError.eventNotFound }
        return event
    }

    private func find(_ event: Event) throws -> EKEvent {
        let id = event.id
        if id.occurrence == nil, let single = master(id.series) { return single }
        // 先按时间找到这一次。按编号取第一次，拿到的可能是整组的原件，在它上面“只改这一次”会盖掉以前单独改过的内容。
        let own = event.fields.time.interval(in: zone)
        var rules: [String: Recurrence?] = [:]
        let range = DateInterval(start: own.start, end: max(own.end, own.start + 1))
        if let found = found(in: range, visible).first(where: { read($0, &rules)?.id == id }) { return found }
        // 第一次已经被删掉，或者要改的是整组的原件，只能按编号拿。
        guard let first = master(id.series), read(first, &rules)?.id == id else { throw CalendarError.eventNotFound }
        return first
    }

    private func calendar(_ id: String) throws -> EKCalendar {
        guard let calendar = visible.first(where: { $0.calendarIdentifier == id }) else {
            throw CalendarError.calendarNotFound
        }
        guard calendar.allowsContentModifications else { throw CalendarError.calendarReadOnly }
        return calendar
    }

    private func write(_ time: EventTime, to event: EKEvent) {
        let interval = time.interval(in: zone)
        event.isAllDay = time.isAllDay
        switch time {
        case .zoned(_, _, let own):
            event.timeZone = own
            event.startDate = interval.start
            event.endDate = interval.end
        case .floating:
            event.timeZone = nil
            event.startDate = interval.start
            event.endDate = interval.end
        case .allDay(let first, let last):
            event.timeZone = nil
            event.startDate = first.start(in: zone)
            // 结束写成最后一天的开始，系统会补到那天结束；写成第二天零点会多出一天。
            event.endDate = last.start(in: zone)
        }
    }

    private func write(_ availability: Availability, to event: EKEvent) {
        guard event.availability != .notSupported, let value = EKEventAvailability(availability) else { return }
        event.availability = value
    }

    static func translate(_ error: any Error) -> any Error {
        if error is CalendarError { return error }
        let error = error as NSError
        guard error.domain == EKErrorDomain, let code = EKError.Code(rawValue: error.code) else {
            return CalendarError.saveFailed(error.localizedDescription)
        }
        return switch code {
        case .eventStoreNotAuthorized: CalendarError.noAccess(.denied)
        case .calendarReadOnly, .calendarIsImmutable, .eventNotMutable: CalendarError.calendarReadOnly
        case .datesInverted, .noStartDate, .noEndDate: CalendarError.invalidTime
        case .noCalendar: CalendarError.calendarNotFound
        default: CalendarError.saveFailed(error.localizedDescription)
        }
    }
}

extension EventTime {
    fileprivate var isZoned: Bool {
        if case .zoned = self { true } else { false }
    }
}
