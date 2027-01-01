import Foundation

/// 内存里的日历。测试、预览和 Mac 上的日常运行都用它，不碰系统日历。
/// 重复日程的行为照着 EventKit 实测的结果写，包括它不方便的地方。
public actor InMemoryCalendarStore: CalendarStore {
    private var status: CalendarAccess
    private let answer: CalendarAccess
    private var state: MemoryState
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var failure: CalendarError?
    private var readFailure: CalendarError?
    private var spoiled = 0

    public init(
        calendars: [CalendarInfo], zone: TimeZone, access: CalendarAccess = .full, answer: CalendarAccess = .full
    ) {
        status = access
        self.answer = answer
        state = MemoryState(zone: zone, calendars: calendars)
    }

    public func access() -> CalendarAccess { status }

    public func requestAccess() -> CalendarAccess {
        if status == .notDetermined || status == .writeOnly { setAccess(answer) }
        return status
    }

    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { _ in Task { await self.stopListening(id) } }
        return stream
    }

    public func perform<T: Sendable>(_ body: @Sendable (any CalendarTransaction) throws -> T) throws -> T {
        guard status == .full else { throw CalendarError.noAccess(status) }
        if let readFailure {
            self.readFailure = nil
            throw readFailure
        }
        let transaction = MemoryTransaction(state)
        let result = try body(transaction)
        guard transaction.didWrite else { return result }
        if let failure {
            self.failure = nil
            throw failure
        }
        let old = state
        state = transaction.state
        if spoiled > 0 {
            spoiled -= 1
            for (id, series) in state.series where old.series[id]?.fields != series.fields {
                state.series[id]?.fields.title = "存错了"
            }
        }
        notify()
        return result
    }

    // MARK: 测试和预览用来制造情况

    public func setAccess(_ access: CalendarAccess) {
        status = access
        notify()
    }

    public func setZone(_ zone: TimeZone) {
        state.zone = zone
        notify()
    }

    /// 下一次保存时失败。
    public func failNextSave(_ error: CalendarError) { failure = error }

    /// 下一次读写就失败。
    public func failNextRead(_ error: CalendarError) { readFailure = error }

    /// 接下来几次保存，报告成功，存下来的却不对。
    public func spoilNextSaves(_ count: Int) { spoiled = count }

    public func removeCalendar(_ id: String) {
        state.calendars.removeAll { $0.id == id }
        state.series = state.series.filter { $0.value.fields.calendar != id }
        notify()
    }

    /// 参会人只能由系统写进来，所以单独放一个入口。
    public func seed(_ fields: EventFields, attendees: [Attendee] = []) -> EventID {
        let id = state.add(fields, attendees: attendees)
        notify()
        return id
    }

    /// 别处给一件日程，或者重复日程里的一次，加上参会人。
    public func invite(_ attendees: [Attendee], to event: Event) {
        if let key = event.id.occurrence {
            state.series[event.id.series]?.detached[key] = event.fields.with(recurrence: nil)
            state.series[event.id.series]?.guests[key] = attendees
        } else {
            state.series[event.id.series]?.attendees = attendees
        }
        notify()
    }

    private func notify() { for listener in listeners.values { listener.yield() } }
    private func stopListening(_ id: UUID) { listeners[id] = nil }
}

struct MemoryState: Sendable {
    /// 一件日程，或者一组重复日程。
    struct Series: Sendable {
        var fields: EventFields
        var attendees: [Attendee] = []
        /// 单独改过的那几次。
        var detached: [OccurrenceKey: EventFields] = [:]
        var removed: Set<OccurrenceKey> = []
        /// 单独加过参会人的那几次。
        var guests: [OccurrenceKey: [Attendee]] = [:]
        /// 从同一组拆出来的几段共用一个。
        var lineage: String
    }

    var zone: TimeZone
    var calendars: [CalendarInfo]
    var series: [String: Series] = [:]
    private var count = 0

    init(zone: TimeZone, calendars: [CalendarInfo]) {
        self.zone = zone
        self.calendars = calendars
    }

    mutating func add(_ fields: EventFields, attendees: [Attendee] = [], lineage: String? = nil) -> EventID {
        count += 1
        let id = "memory-\(count)"
        series[id] = Series(fields: fields, attendees: attendees, lineage: lineage ?? id)
        return EventID(series: id, occurrence: fields.recurrence == nil ? nil : fields.time.key)
    }
}

private final class MemoryTransaction: CalendarTransaction {
    private(set) var state: MemoryState
    private(set) var didWrite = false
    private typealias Series = MemoryState.Series

    init(_ state: MemoryState) { self.state = state }

    var zone: TimeZone { state.zone }

    func calendars() -> [CalendarInfo] { state.calendars }

    func events(in range: DateInterval, calendar: String?) -> [Event] {
        state.series.filter { calendar == nil || $0.value.fields.calendar == calendar }
            .flatMap { occurrences(of: $0.key, $0.value, before: range.end) }
            .filter { $0.fields.time.overlaps(range, in: zone) }
    }

    func occurrences(ofSeries series: String, calendar: String, in range: DateInterval) -> [Event] {
        events(in: range, calendar: calendar).filter { $0.id.series == series }
    }

    func first(ofSeries id: String) -> Event? {
        guard let series = state.series[id] else { return nil }
        let key = series.fields.recurrence == nil ? nil : series.fields.time.key
        return Event(
            id: EventID(series: id, occurrence: key), fields: series.fields, attendees: series.attendees,
            isDetached: key.map { series.detached[$0] != nil } ?? false)
    }

    func insert(_ fields: EventFields) throws -> Event {
        try checkWritable(fields.calendar)
        didWrite = true
        let fields = fields.with(recurrence: fields.recurrence?.written)
        let id = state.add(fields)
        return Event(id: id, fields: fields)
    }

    func update(_ event: Event, to fields: EventFields, scope: EditScope) throws -> Event {
        var series = try writable(event)
        try checkWritable(fields.calendar)
        didWrite = true
        var fields = fields
        if fields.recurrence != event.fields.recurrence { fields.recurrence = fields.recurrence?.written }
        let id = event.id.series
        guard let key = event.id.occurrence else {
            series.fields = fields
            state.series[id] = series
            return try found(EventID(series: id, occurrence: fields.recurrence == nil ? nil : fields.time.key))
        }
        if scope == .thisOnly {
            series.detached[key] = fields.with(recurrence: nil)
            state.series[id] = series
            return try found(event.id)
        }
        // 从同一组拆出去的后面几段，原来一样的内容也会连带改掉，自己改过的留着。
        // 系统挪了有尽头的那段以后还会弄丢它的最后一次，这里不学。
        for (other, _) in later(than: key, series.lineage, except: id) {
            guard var part = state.series[other] else { continue }
            func copy(_ old: EventFields) -> EventFields {
                var copied = old
                func carry<Value: Equatable>(_ field: WritableKeyPath<EventFields, Value>) {
                    if old[keyPath: field] == event.fields[keyPath: field] { copied[keyPath: field] = fields[keyPath: field] }
                }
                carry(\.title)
                carry(\.place)
                carry(\.notes)
                carry(\.url)
                carry(\.alarms)
                carry(\.availability)
                // 钟点和长度都一样的，也跟着挪。
                let (from, to) = (event.fields.time.ownStart, fields.time.ownStart)
                let start = old.time.ownStart
                if from != to, event.fields.time.hasSameClock(as: old.time) {
                    copied.time = fields.time.starting(
                        at: to.adding(days: from.day.days(to: start.day)))
                }
                return copied
            }
            part.fields = copy(part.fields)
            part.detached = part.detached.mapValues(copy)
            state.series[other] = part
        }
        let index = keys(series).firstIndex(of: key) ?? 0
        // 第一次单独改过（改回原样也算），系统就不认对整组规则的改动，也不报错。
        if index == 0, series.detached[key] != nil { fields.recurrence = event.fields.recurrence }
        var later = changed(series, from: index, key, event.fields, to: fields)
        guard index > 0 else {
            state.series[id] = later
            return try found(EventID(series: id, occurrence: later.fields.recurrence == nil ? nil : later.fields.time.key))
        }
        // 从这一次拆成两组。
        cut(&series, at: index, key)
        state.series[id] = series
        if case .count(let total) = fields.recurrence?.end, fields.recurrence == event.fields.recurrence {
            later.fields.recurrence?.end = .count(total - index)
        }
        let new = state.add(later.fields, attendees: later.attendees, lineage: series.lineage)
        state.series[new.series]?.detached = later.detached
        state.series[new.series]?.removed = later.removed
        return try found(new)
    }

    func remove(_ event: Event, scope: EditScope) throws {
        var series = try writable(event)
        didWrite = true
        let id = event.id.series
        guard let key = event.id.occurrence else {
            state.series[id] = nil
            return
        }
        if scope == .thisOnly {
            series.detached[key] = nil
            series.guests[key] = nil
            series.removed.insert(key)
            state.series[id] = series
            return
        }
        let index = keys(series).firstIndex(of: key) ?? 0
        if index == 0 {
            state.series[id] = nil
        } else {
            cut(&series, at: index, key)
            state.series[id] = series
        }
        // 从同一组拆出去的后面几段也一起删。
        // 那里面单独改过的会留下，变成单件。
        for (other, part) in later(than: key, series.lineage, except: id) {
            state.series[other] = nil
            for (key, fields) in part.detached {
                let left = state.add(fields.with(recurrence: nil), attendees: part.guests[key] ?? part.attendees)
                state.series[left.series]?.lineage = left.series
            }
        }
    }

    private func later(than key: OccurrenceKey, _ lineage: String, except id: String) -> [String: Series] {
        let date = key.date(in: zone)
        return state.series.filter {
            $0.key != id && $0.value.lineage == lineage && $0.value.fields.time.key.date(in: zone) > date
        }
    }

    func remove(series id: String) throws {
        guard let series = state.series[id] else { return }
        try checkWritable(series.fields.calendar)
        didWrite = true
        state.series[id] = nil
    }

    // MARK: 重复

    private func occurrences(of id: String, _ series: Series, before end: Date) -> [Event] {
        guard let rule = series.fields.recurrence else {
            return [Event(id: EventID(series: id), fields: series.fields, attendees: series.attendees)]
        }
        let own = RecurrenceExpander.times(of: series.fields.time, rule, before: end, seenIn: zone)
            .filter { !series.removed.contains($0.key) && series.detached[$0.key] == nil }
            .map { time in
                var fields = series.fields
                fields.time = time
                return Event(id: EventID(series: id, occurrence: time.key), fields: fields, attendees: series.attendees)
            }
        return own
            + series.detached.map { key, fields in
                Event(
                    id: EventID(series: id, occurrence: key), fields: fields.with(recurrence: rule),
                    attendees: series.guests[key] ?? series.attendees, isDetached: true)
            }
    }

    private func keys(_ series: Series) -> [OccurrenceKey] {
        guard let rule = series.fields.recurrence else { return [] }
        let last = series.detached.keys.map { $0.date(in: zone) }.max() ?? .distantPast
        let far = Calendar.ke(zone).date(byAdding: .year, value: 10, to: max(last, series.fields.time.interval(in: zone).start))
        return RecurrenceExpander.times(of: series.fields.time, rule, before: far ?? .distantFuture, seenIn: zone).map(\.key)
    }

    /// 截断。截掉的部分里，删过的和单独改过的记录也没有了，和 EventKit 一样。
    private func cut(_ series: inout Series, at index: Int, _ key: OccurrenceKey) {
        if case .count = series.fields.recurrence?.end {
            series.fields.recurrence?.end = .count(index)
        } else {
            series.fields.recurrence?.end = .until(key.date(in: zone) - 1)
        }
        prune(&series)
    }

    private func prune(_ series: inout Series) {
        let left = Set(keys(series))
        series.removed.formIntersection(left)
        series.detached = series.detached.filter { left.contains($0.key) }
        series.guests = series.guests.filter { left.contains($0.key) }
    }

    /// 从第 index 次开始，把有变化的字段写给后面每一次。单独改过的几次，只有没单独改过的字段才跟着变。
    private func changed(
        _ series: Series, from index: Int, _ key: OccurrenceKey, _ old: EventFields, to new: EventFields
    ) -> Series {
        var base = series.fields
        base.time = base.time.starting(at: start(key, base.time))
        var result = series
        result.fields = base.applying(new, since: old)
        let times = zip(keys(series).dropFirst(index), keys(result))
        let moved = Dictionary(times, uniquingKeysWith: { first, _ in first })
        result.detached = [:]
        for (oldKey, fields) in series.detached {
            guard let newKey = moved[oldKey] else { continue }
            if oldKey == key {
                result.detached[newKey] = fields.applying(new, since: old).with(recurrence: nil)
                continue
            }
            var before = base
            before.time = base.time.starting(at: start(oldKey, base.time))
            var after = result.fields
            after.time = after.time.starting(at: start(newKey, after.time))
            // 单独改过的字段和原来那次不同，保留；其余的换成新的。
            result.detached[newKey] = after.applying(fields, since: before).with(recurrence: nil)
        }
        // 整组一挪时间，EventKit 就不记得删过哪几次了，删过的会重新出现。整天地挪也一样。
        result.removed = moved[key] == key ? series.removed.intersection(keys(result)) : []
        prune(&result)
        return result
    }

    private func start(_ key: OccurrenceKey, _ time: EventTime) -> WallTime { key.wall(in: time, seenIn: zone) }

    // MARK: 检查

    private func found(_ id: EventID) throws -> Event {
        guard let series = state.series[id.series] else { throw CalendarError.eventNotFound }
        guard let key = id.occurrence else { return try first(ofSeries: id.series).orThrow(.eventNotFound) }
        if let fields = series.detached[key] {
            return Event(
                id: id, fields: fields.with(recurrence: series.fields.recurrence),
                attendees: series.guests[key] ?? series.attendees, isDetached: true)
        }
        var fields = series.fields
        fields.time = fields.time.starting(at: start(key, fields.time))
        return Event(id: id, fields: fields, attendees: series.attendees)
    }

    private func writable(_ event: Event) throws -> Series {
        let series = try state.series[event.id.series].orThrow(.eventNotFound)
        try checkWritable(series.fields.calendar)
        return series
    }

    private func checkWritable(_ calendar: String) throws {
        let info = try state.calendars.first { $0.id == calendar }.orThrow(.calendarNotFound)
        guard info.isWritable else { throw CalendarError.calendarReadOnly }
    }
}

extension Optional {
    func orThrow(_ error: CalendarError) throws -> Wrapped {
        guard let self else { throw error }
        return self
    }
}
