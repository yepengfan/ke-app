import Foundation

/// 一件日程，或者一组重复日程，在某一刻的完整样子。撤销就是把日历恢复成这个样子。
struct SeriesSnapshot: Hashable, Sendable {
    var id: String
    /// 单件日程的内容；重复日程是第一次的内容，带着规则。
    let first: EventFields
    /// 重复日程在记录范围里的每一次，包括单独改过的。被删掉的不在里面。
    let occurrences: [OccurrenceKey: EventFields]
    /// 哪几次有参会人，单件日程记成 nil。app 写不了参会人，所以恢复时只能核对，少了就不算恢复。
    /// 不记是谁、答应没有：别人随时会答复，那不算改过日程。
    let guests: Set<OccurrenceKey?>
}

/// 一次改动前后，受影响的每一组日程。反过来就是撤销。
struct CalendarChange: Sendable {
    /// 记录范围。没有尽头的重复日程不可能全记下来：往前一年，往后三年。
    let range: DateInterval
    /// 恢复时要不要改动整组。改整组时，系统可能连带改到从它拆出去的别的组，所以要核对。
    let isWide: Bool
    var before: [SeriesSnapshot]
    var after: [SeriesSnapshot]

    static func range(around date: Date, in zone: TimeZone) -> DateInterval {
        let calendar = Calendar.ke(zone)
        let start = calendar.date(byAdding: .year, value: -1, to: date) ?? date
        let end = calendar.date(byAdding: .year, value: 3, to: date) ?? date
        return DateInterval(start: start, end: end)
    }

    /// 恢复出来的日程可能有了新的编号，之前记下的要跟着换。
    mutating func rename(_ ids: [String: String]) {
        for index in before.indices { before[index].id = ids[before[index].id] ?? before[index].id }
        for index in after.indices { after[index].id = ids[after[index].id] ?? after[index].id }
    }
}

extension CalendarTransaction {
    func snapshot(of series: String, in range: DateInterval) throws -> SeriesSnapshot? {
        guard let first = try first(ofSeries: series) else { return nil }
        let events = first.isRecurring ? try occurrences(of: first, in: range) : []
        return SeriesSnapshot(first: first, events)
    }

    /// 这几个日历里，除了 own 以外的重复日程。改其中一组，系统可能连带改动从它拆出去的另一组，所以全部记下来再比较。
    func others(than own: Set<String>, in calendars: Set<String>, _ range: DateInterval) throws -> [String: SeriesSnapshot] {
        var result: [String: SeriesSnapshot] = [:]
        for calendar in calendars {
            let events = try events(in: range, calendar: calendar).filter { $0.isRecurring && !own.contains($0.id.series) }
            for (series, events) in Dictionary(grouping: events, by: \.id.series) {
                guard let first = try first(ofSeries: series) else { continue }
                result[series] = SeriesSnapshot(first: first, events)
            }
        }
        return result
    }

    /// 现在排在第一次的那件，可能单独改过。first(ofSeries:) 给的是整组共用的内容，看不准它改没改过。
    func firstOccurrence(of first: Event, in range: DateInterval) throws -> Event? {
        try occurrences(of: first, in: range).first { $0.id == first.id }
    }

    func occurrences(of first: Event, in range: DateInterval) throws -> [Event] {
        try occurrences(ofSeries: first.id.series, calendar: first.fields.calendar, in: range)
    }
}

extension SeriesSnapshot {
    fileprivate init(first: Event, _ events: [Event]) {
        id = first.id.series
        self.first = first.fields
        occurrences = Dictionary(
            events.compactMap { event in event.id.occurrence.map { ($0, event.fields.with(recurrence: nil)) } },
            uniquingKeysWith: { first, _ in first })
        guests = Set((first.isRecurring ? events : [first]).filter { !$0.attendees.isEmpty }.map(\.id.occurrence))
    }

    /// 用户看到的是不是一样。删掉末尾几次时，系统有时顺手把“共 3 次”改成“共 2 次”，
    /// 剩下的每一次都相同，就不算不同。没有尽头的重复、或者结尾在记录范围外的，规则必须完全相同。
    func looksSame(as other: SeriesSnapshot, in range: DateInterval, _ zone: TimeZone) -> Bool {
        if self == other { return true }
        guard id == other.id, occurrences == other.occurrences, !occurrences.isEmpty, guests == other.guests,
            isWhole(in: range, zone), other.isWhole(in: range, zone), var rule = first.recurrence
        else { return false }
        rule.end = other.first.recurrence?.end ?? .never
        return first.with(recurrence: rule) == other.first
    }

    /// 重复的每一次是不是都在记录范围里。
    private func isWhole(in range: DateInterval, _ zone: TimeZone) -> Bool {
        guard let rule = first.recurrence, first.time.interval(in: zone).start >= range.start else { return false }
        return rule.isFinished(from: first.time, before: range.end, seenIn: zone)
    }
}

// MARK: 撤销

extension CalendarTransaction {
    /// 把日历从 change.after 恢复成 change.before，返回反过来的改动，和换了编号的日程。
    /// 做不到就抛错，由事务整个退回去。只有整齐的改动才会记下来（见 CalendarEdits），所以这里不用应付别的情况。
    func revert(_ change: CalendarChange) throws -> (inverse: CalendarChange, renamed: [String: String]) {
        for snapshot in change.after {
            guard let now = try self.snapshot(of: snapshot.id, in: change.range) else { throw CalendarError.eventNotFound }
            guard now.looksSame(as: snapshot, in: change.range, zone) else { throw CalendarError.changedElsewhere }
        }
        let all = change.before + change.after
        let calendars = change.isWide ? Set(all.map(\.first.calendar)) : []
        var own = Set(all.map(\.id))
        let others = try others(than: own, in: calendars, change.range)

        let wanted = Set(change.before.map(\.id))
        for snapshot in change.after where !wanted.contains(snapshot.id) { try remove(series: snapshot.id) }
        var renamed: [String: String] = [:]
        for target in change.before {
            let id = try restore(target, in: change.range)
            if id != target.id { renamed[target.id] = id }
        }
        var inverse = CalendarChange(range: change.range, isWide: change.isWide, before: change.after, after: change.before)
        inverse.rename(renamed)
        // 和原来有任何出入都算失败。没有参与的重复日程一件都不能动，也不能多出来。
        own.formUnion(renamed.values)
        guard try isNow(inverse), try self.others(than: own, in: calendars, change.range) == others else {
            throw CalendarError.cannotRestore
        }
        return (inverse, renamed)
    }

    /// 日历现在是不是 change.after 的样子：该在的都一样，该没有的都没有了。
    func isNow(_ change: CalendarChange) throws -> Bool {
        let left = Set(change.after.map(\.id))
        for gone in change.before where !left.contains(gone.id) {
            if try first(ofSeries: gone.id) != nil { return false }
        }
        return try change.after.allSatisfy { target in
            try snapshot(of: target.id, in: change.range)?.looksSame(as: target, in: change.range, zone) == true
        }
    }

    /// 返回恢复后的编号。重新建的会换编号。
    private func restore(_ target: SeriesSnapshot, in range: DateInterval) throws -> String {
        guard let first = try first(ofSeries: target.id) else { return try recreate(target, in: range) }
        // 第一次后来单独改过（改回原样也算），系统就不认对整组的改动，恢复不了。
        func checkFirst() throws {
            if try firstOccurrence(of: first, in: range)?.isDetached ?? first.isDetached { throw CalendarError.cannotRestore }
        }
        if first.fields != target.first {
            try checkFirst()
            _ = try update(first, to: target.first, scope: .thisAndFuture)
        }
        guard target.first.recurrence != nil, let missing = try correct(target.id, to: target, in: range) else {
            return target.id
        }
        // 系统没有“恢复删掉的那一次”。先把整组截短到它之前，再放回原来的长度，删过的记录就清掉了。
        guard missing > target.first.time.interval(in: zone).start else {
            // 删掉的是第一次，截不短，只能整组重新建。删除前说过有的内容补不回来。
            try remove(series: target.id)
            return try recreate(target, in: range)
        }
        try checkFirst()
        var short = target.first
        short.recurrence?.end = .until(missing - 1)
        let whole = try self.first(ofSeries: target.id).orThrow(.cannotRestore)
        let cut = try update(whole, to: short, scope: .thisAndFuture)
        _ = try update(cut, to: target.first, scope: .thisAndFuture)
        return target.id
    }

    private func recreate(_ target: SeriesSnapshot, in range: DateInterval) throws -> String {
        // 重建出来的没有参会人，不能冒充恢复好了。
        guard target.guests.isEmpty else { throw CalendarError.cannotRestore }
        let id = try insert(target.first).id.series
        if target.first.recurrence != nil { _ = try correct(id, to: target, in: range) }
        return id
    }

    /// 多出来的删掉，不一样的改回去。返回缺的第一次是什么时候，不缺就是 nil。
    private func correct(_ series: String, to target: SeriesSnapshot, in range: DateInterval) throws -> Date? {
        let first = try first(ofSeries: series).orThrow(.cannotRestore)
        var missing = Set(target.occurrences.keys)
        for event in try occurrences(of: first, in: range) {
            guard let key = event.id.occurrence, let wanted = target.occurrences[key] else {
                try remove(event, scope: .thisOnly)
                continue
            }
            missing.remove(key)
            let fields = wanted.with(recurrence: event.fields.recurrence)
            if event.fields != fields { _ = try update(event, to: fields, scope: .thisOnly) }
        }
        return missing.map { $0.date(in: zone) }.min()
    }
}
