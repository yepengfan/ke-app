import Foundation

/// 一件日程，或者一组重复日程，在某一刻的完整样子。撤销就是把日历恢复成这个样子。
struct SeriesSnapshot: Hashable, Sendable {
    var id: String
    /// 单件日程的内容；重复日程是第一次的内容，带着规则。
    let first: EventFields
    /// 重复日程在记录范围里的每一次，包括单独改过的。被删掉的不在里面。
    let occurrences: [OccurrenceKey: EventFields]
}

/// 撤销或重做一步的结果。
struct Reverted: Sendable {
    /// 反过来的改动，下次用它再反回来。
    var inverse: CalendarChange
    /// 换了编号的日程。
    var renamed: [String: String]
    /// 不该再有的。
    var gone: Set<String>
    /// 没有参与、应该原样不动的重复日程。
    var others: [SeriesSnapshot]

    mutating func rename(_ ids: [String: String]) {
        inverse.rename(ids)
        for index in others.indices { others[index].id = ids[others[index].id] ?? others[index].id }
        renamed = renamed.mapValues { ids[$0] ?? $0 }.merging(ids) { old, _ in old }
        gone.formUnion(ids.keys)
    }
}

/// 一次改动前后，受影响的每一组日程。反过来就是撤销。
struct CalendarChange: Sendable {
    /// 记录范围。没有尽头的重复日程不可能全记下来：往前一年，往后三年。
    let range: DateInterval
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

    /// 这个日历里所有的重复日程。改其中一组，系统可能连带改动从它拆出去的另一组，所以全部记下来再比较。
    func snapshotsOfRecurring(in calendar: String, _ range: DateInterval) throws -> [String: SeriesSnapshot] {
        let events = try events(in: range, calendar: calendar).filter(\.isRecurring)
        var result: [String: SeriesSnapshot] = [:]
        for (series, events) in Dictionary(grouping: events, by: \.id.series) {
            guard let first = try first(ofSeries: series) else { continue }
            result[series] = SeriesSnapshot(first: first, events)
        }
        return result
    }

    func occurrences(of first: Event, in range: DateInterval) throws -> [Event] {
        try events(in: range, calendar: first.fields.calendar).filter { $0.id.series == first.id.series }
    }
}

extension SeriesSnapshot {
    fileprivate init(first: Event, _ events: [Event]) {
        id = first.id.series
        self.first = first.fields
        occurrences = Dictionary(
            events.compactMap { event in event.id.occurrence.map { ($0, event.fields.with(recurrence: nil)) } },
            uniquingKeysWith: { first, _ in first })
    }
}

extension SeriesSnapshot {
    /// 用户看到的是不是一样。删掉末尾几次时，系统有时顺手把“共 3 次”改成“共 2 次”，
    /// 剩下的每一次都相同，就不算不同。没有尽头的重复、或者结尾在记录范围外的，规则必须完全相同。
    func looksSame(as other: SeriesSnapshot, in range: DateInterval, _ zone: TimeZone) -> Bool {
        if self == other { return true }
        guard id == other.id, occurrences == other.occurrences, !occurrences.isEmpty,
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
    /// 把日历从 change.after 恢复成 change.before。做不到就抛错，由事务整个退回去。
    func revert(_ change: CalendarChange) throws -> Reverted {
        for snapshot in change.after {
            guard let now = try self.snapshot(of: snapshot.id, in: change.range) else { throw CalendarError.eventNotFound }
            guard now.looksSame(as: snapshot, in: change.range, zone) else { throw CalendarError.changedElsewhere }
        }
        let involved = Set((change.before + change.after).map(\.id))
        let calendars = Array(Set((change.before + change.after).map(\.first.calendar)))
        let others = try calendars.map { try snapshotsOfRecurring(in: $0, change.range).filter { !involved.contains($0.key) } }
        let wanted = Set(change.before.map(\.id))
        for snapshot in change.after where !wanted.contains(snapshot.id) { try remove(series: snapshot.id) }
        var renamed: [String: String] = [:]
        var restored: [SeriesSnapshot] = []
        for target in change.before {
            let id = try restore(target, in: change.range)
            if id != target.id { renamed[target.id] = id }
            var expected = target
            expected.id = id
            restored.append(expected)
        }
        // 最后再核对一遍。和原来有任何出入都算失败。
        for expected in restored {
            guard let now = try snapshot(of: expected.id, in: change.range), now.looksSame(as: expected, in: change.range, zone)
            else { throw CalendarError.cannotRestore }
        }
        // 没有参与的重复日程一件都不能动，也不能多出来。
        let ours = involved.union(restored.map(\.id))
        for (calendar, before) in zip(calendars, others) {
            let now = try snapshotsOfRecurring(in: calendar, change.range).filter { !ours.contains($0.key) }
            guard now == before else { throw CalendarError.cannotRestore }
        }
        var inverse = CalendarChange(range: change.range, before: change.after, after: restored)
        inverse.rename(renamed)
        return Reverted(
            inverse: inverse, renamed: renamed, gone: involved.union(renamed.keys).subtracting(restored.map(\.id)),
            others: others.flatMap(\.values))
    }

    /// 提交以后重新读一遍：该在的和预期一样，该没有的真的没有。不对就补上，返回这一遍是不是本来就都对。
    func settle(_ reverted: inout Reverted) throws -> Bool {
        let range = reverted.inverse.range
        var isSettled = true
        for id in reverted.gone where try first(ofSeries: id) != nil {
            isSettled = false
            try remove(series: id)
        }
        var renamed: [String: String] = [:]
        for target in reverted.inverse.after + reverted.others {
            if try snapshot(of: target.id, in: range)?.looksSame(as: target, in: range, zone) == true { continue }
            isSettled = false
            let id = try restore(target, in: range)
            if id != target.id { renamed[target.id] = id }
        }
        reverted.rename(renamed)
        return isSettled
    }

    private func restore(_ target: SeriesSnapshot, in range: DateInterval) throws -> String {
        guard let first = try first(ofSeries: target.id) else { return try recreate(target, in: range) }
        // 第一次被单独改过时，系统不给改整组内容的办法。
        let needsSeriesEdit = first.fields != target.first
        let isFirstDetached =
            try first.isDetached || occurrences(of: first, in: range).contains { $0.id == first.id && $0.isDetached }
        if !needsSeriesEdit || !isFirstDetached, try restoreInPlace(first, isFirstDetached, target, in: range) {
            return target.id
        }
        // 只能整组重建。前提是整组都在记录范围里，而且没有补不回来的参会人。
        guard first.attendees.isEmpty, target.first.time.interval(in: zone).start >= range.start else {
            throw CalendarError.cannotRestore
        }
        try remove(series: target.id)
        return try recreate(target, in: range)
    }

    /// 保留原来的编号恢复。做不到就返回 false。
    private func restoreInPlace(
        _ first: Event, _ isFirstDetached: Bool, _ target: SeriesSnapshot, in range: DateInterval
    ) throws -> Bool {
        if first.fields != target.first { _ = try update(first, to: target.first, scope: .thisAndFuture) }
        guard target.first.recurrence != nil else { return try snapshot(of: target.id, in: range) == target }
        let missing = try reconcile(target.id, with: target, in: range)
        // 系统没有“恢复删掉的那一次”。先把整组截短到它之前，再放回原来的长度，删过的记录就清掉了。
        if let earliest = missing.map({ $0.date(in: zone) }).min() {
            guard let first = try self.first(ofSeries: target.id), !isFirstDetached,
                earliest > first.fields.time.interval(in: zone).start
            else { return false }
            var short = target.first
            short.recurrence?.end = .until(earliest - 1)
            let cut = try update(first, to: short, scope: .thisAndFuture)
            _ = try update(cut, to: target.first, scope: .thisAndFuture)
            _ = try reconcile(target.id, with: target, in: range)
        }
        return try snapshot(of: target.id, in: range)?.looksSame(as: target, in: range, zone) ?? false
    }

    private func recreate(_ target: SeriesSnapshot, in range: DateInterval) throws -> String {
        let id = try insert(target.first).id.series
        if target.first.recurrence != nil, try !reconcile(id, with: target, in: range).isEmpty {
            throw CalendarError.cannotRestore
        }
        return id
    }

    /// 多出来的删掉，不一样的改回去，返回还缺哪几次。
    private func reconcile(
        _ series: String, with target: SeriesSnapshot, in range: DateInterval
    ) throws -> Set<OccurrenceKey> {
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
        return missing
    }
}
