import Foundation

private struct Position {
    /// 这一次在整组里排第几，从 0 开始，删掉的也算。
    let index: Int
    let day: CalendarDay
    /// 这一次以后，被删掉的是哪几天。
    let removedDays: Set<CalendarDay>
    /// 单独改过、但时间没单独改的，是哪几天。整组挪时间时它们也要跟着挪。
    let followingDays: Set<CalendarDay>
}

/// 改动前记下的东西。提交以后再读一遍，前后一比就是这次的改动。
struct Recording: Sendable {
    let range: DateInterval
    let calendar: String
    /// 要不要看整个日历里的重复日程。
    let isWide: Bool
    /// 一定要看的几组。
    var series: Set<String>
    var before: [String: SeriesSnapshot] = [:]
}

/// 新建、改动、删除的规则。每一步都返回能撤销它的记录；不能保证撤销的改动直接拒绝，除非用户说了不用撤销。
extension CalendarTransaction {
    func create(_ fields: EventFields) throws -> (Event, Recording) {
        guard fields.time.isValid else { throw CalendarError.invalidTime }
        let fields = fields.with(recurrence: fields.recurrence?.fitted(to: fields.time.ownStart.day))
        let range = CalendarChange.range(around: fields.time.interval(in: zone).start, in: zone)
        let event = try insert(fields)
        return (event, Recording(range: range, calendar: fields.calendar, isWide: false, series: [event.id.series]))
    }

    func edit(_ event: Event, to fields: EventFields, scope: EditScope) throws -> (Event, Recording) {
        guard fields.time.isValid else { throw CalendarError.invalidTime }
        var fields = fields
        if fields.recurrence != event.fields.recurrence {
            fields.recurrence = fields.recurrence?.fitted(to: fields.time.ownStart.day)
        }
        let new = fields
        try check(event)
        if event.isInvitation { throw CalendarError.invitation }
        if fields.calendar != event.fields.calendar {
            if event.isRecurring { throw CalendarError.recurringCalendarChange }
            if !event.attendees.isEmpty { throw CalendarError.hasAttendees }
        }
        guard event.isRecurring || fields.recurrence != nil else {
            return try recording(event, recurring: false) { try update(event, to: new, scope: .thisOnly) }
        }
        guard event.isRecurring, scope == .thisAndFuture else {
            // 只改一次时，规则属于整组，不动。
            let own = event.isRecurring ? fields.with(recurrence: event.fields.recurrence) : fields
            return try recording(event) { try update(event, to: own, scope: event.isRecurring ? .thisOnly : .thisAndFuture) }
        }
        let place = try place(of: event)
        if place.index > 0, !event.attendees.isEmpty { throw CalendarError.hasAttendees }
        return try recording(event) { try editFuture(event, to: new, place) }
    }

    func delete(_ event: Event, scope: EditScope) throws -> Recording {
        try check(event)
        if !event.attendees.isEmpty { throw CalendarError.hasAttendees }
        return try recording(event, recurring: event.isRecurring) { try remove(event, scope: scope) }.1
    }

    /// 删掉就没了，不留记录。
    func deleteForGood(_ event: Event, scope: EditScope) throws {
        try check(event)
        _ = try recording(event, recurring: event.isRecurring) { try remove(event, scope: scope) }
    }

    // MARK: 这次及以后

    private func place(of event: Event) throws -> Position {
        let first = try first(ofSeries: event.id.series).orThrow(.eventNotFound)
        let key = try event.id.occurrence.orThrow(.eventNotFound)
        let rule = try first.fields.recurrence.orThrow(.eventNotFound)
        let date = key.date(in: zone)
        let range = CalendarChange.range(around: date, in: zone)
        let times = RecurrenceExpander.times(of: first.fields.time, rule, before: range.end, seenIn: zone)
        // 按哪一天来对，不按时刻：夏令时那天重复的钟点，系统取第二遍，这里推算的是第一遍。
        func day(_ key: OccurrenceKey) -> CalendarDay { key.wall(in: first.fields.time, seenIn: zone).day }
        let index = times.firstIndex { $0.ownStart.day >= day(key) } ?? times.count
        let left = try occurrences(of: first, in: range)
        let leftDays = Set(left.compactMap { $0.id.occurrence.map(day) })
        let following = left.filter { event in
            guard event.isDetached, let key = event.id.occurrence else { return false }
            return event.fields.time == first.fields.time.starting(at: key.wall(in: first.fields.time, seenIn: zone))
        }
        let later = times.dropFirst(index)
        return Position(
            index: index, day: later.first?.ownStart.day ?? CalendarDay(date, in: zone),
            removedDays: Set(later.map(\.ownStart.day)).subtracting(leftDays),
            followingDays: Set(following.compactMap { $0.id.occurrence.map(day) }))
    }

    private func editFuture(_ event: Event, to fields: EventFields, _ place: Position) throws -> Event {
        var fields = fields
        let keepsRule = fields.recurrence == event.fields.recurrence
        if fields.recurrence == nil, place.index > 0 {
            // 直接去掉规则，系统会把这一次也弄丢。所以先截断，再单独建一件。
            try remove(event, scope: .thisAndFuture)
            return try insert(fields)
        }
        var shift = 0
        if fields.time != event.fields.time, keepsRule, let rule = fields.recurrence {
            let day = fields.time.ownStart.day
            shift = place.day.days(to: day)
            var shifted = try rule.shifted(from: place.day, to: day).orThrow(.ambiguousRecurrence)
            // 规则没变时系统会自己减去前面的次数，变了就要我们来减。
            if shifted != rule, case .count(let total) = rule.end { shifted.end = .count(total - place.index) }
            fields.recurrence = shifted
        }
        var new = try update(event, to: fields, scope: .thisAndFuture)
        if fields.recurrence != event.fields.recurrence, new.fields.recurrence != fields.recurrence {
            // 拆开时系统会再减一遍次数，补写一次。
            new = try update(new, to: new.fields.with(recurrence: fields.recurrence), scope: .thisAndFuture)
        }
        guard keepsRule else { return new }
        // 挪动时间后，系统会让以前删掉的几次重新出现，再删一遍。
        let removed = Set(place.removedDays.map { $0.adding(days: shift) })
        let following = Set(place.followingDays.map { $0.adding(days: shift) })
        let range = CalendarChange.range(around: new.fields.time.interval(in: zone).start, in: zone)
        let first = try first(ofSeries: new.id.series).orThrow(.eventNotFound)
        let start = new.fields.time.ownStart
        for occurrence in try occurrences(of: first, in: range) where occurrence.id != new.id {
            guard let day = occurrence.id.occurrence?.wall(in: new.fields.time, seenIn: zone).day else { continue }
            if !occurrence.isDetached {
                if removed.contains(day) { try remove(occurrence, scope: .thisOnly) }
            } else if following.contains(day) {
                var fields = occurrence.fields
                fields.time = new.fields.time.starting(at: start.adding(days: start.day.days(to: day)))
                if fields != occurrence.fields { _ = try update(occurrence, to: fields, scope: .thisOnly) }
            }
        }
        return new
    }

    // MARK: 检查和记录

    private func check(_ event: Event) throws {
        let now = try current(event).orThrow(.eventNotFound)
        guard now.fields == event.fields else { throw CalendarError.changedElsewhere }
        let calendar = try calendars().first { $0.id == event.fields.calendar }.orThrow(.calendarNotFound)
        guard calendar.isWritable else { throw CalendarError.calendarReadOnly }
    }

    private func recording<T>(_ event: Event, recurring: Bool = true, _ body: () throws -> T) throws -> (T, Recording) {
        let date = event.id.occurrence?.date(in: zone) ?? event.fields.time.interval(in: zone).start
        var recording = Recording(
            range: CalendarChange.range(around: date, in: zone), calendar: event.fields.calendar, isWide: recurring,
            series: [event.id.series])
        recording.before = try capture(recording)
        let result = try body()
        try removeIfEmpty(event.id.series, in: recording.range)
        // 从重复里分出来的单件不在“重复日程”里，单独记下编号。
        if let event = result as? Event { recording.series.insert(event.id.series) }
        return (result, recording)
    }

    private func capture(_ recording: Recording) throws -> [String: SeriesSnapshot] {
        var all = recording.isWide ? try snapshotsOfRecurring(in: recording.calendar, recording.range) : [:]
        for id in recording.series { all[id] = try snapshot(of: id, in: recording.range) }
        return all
    }

    /// 改动后的样子。要在提交以后再读：同一个事务里读到的，和真正存下来的可能不一样。
    func change(from recording: Recording) throws -> CalendarChange {
        let before = recording.before
        let after = try capture(recording)
        return CalendarChange(
            range: recording.range,
            before: before.values.filter { after[$0.id] != $0 }.sorted { $0.id < $1.id },
            after: after.values.filter { before[$0.id] != $0 }.sorted { $0.id < $1.id })
    }

    /// 每一次都删光了的重复日程，看不见却还占着位置，以后会被系统连带删掉，撤销就对不上了。所以当场清掉。
    private func removeIfEmpty(_ series: String, in range: DateInterval) throws {
        guard let first = try first(ofSeries: series), let rule = first.fields.recurrence,
            first.fields.time.interval(in: zone).start >= range.start, try occurrences(of: first, in: range).isEmpty
        else { return }
        if rule.isFinished(from: first.fields.time, before: range.end, seenIn: zone) { try remove(series: series) }
    }
}
