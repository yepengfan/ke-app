import Foundation

private struct Position {
    /// 这一次在整组里排第几，从 0 开始，删掉的也算。
    let index: Int
    let day: CalendarDay
    /// 这一次以后，被删掉的是哪几天。
    let removedDays: Set<CalendarDay>
    /// 整组里没有单独改过的（改了又改回原样也算改过），从这一次往后也没有单独删掉的。
    let isTidy: Bool
}

/// 改动前记下的东西。提交以后再读一遍，前后一比就是这次的改动。
struct Recording: Sendable {
    let range: DateInterval
    let isWide: Bool
    /// 这次改的几组。
    var series: Set<String>
    var before: [SeriesSnapshot] = []
}

/// 新建、改动、删除的规则。每一步都返回能撤销它的记录。
///
/// 只有整齐的重复日程，系统才给得出可靠的办法恢复原样。所以不整齐时抛出 cannotUndo，说明原因，什么都不改；
/// 先问过用户，答应了再传 withoutUndo，这时不留记录。什么算整齐，见 Position.isTidy 和 watchingOthers。
extension CalendarTransaction {
    func create(_ fields: EventFields) throws -> (Event, Recording) {
        guard fields.time.isValid else { throw CalendarError.invalidTime }
        let fields = fields.with(recurrence: fields.recurrence?.fitted(to: fields.time.ownStart.day))
        let range = CalendarChange.range(around: fields.time.interval(in: zone).start, in: zone)
        let event = try insert(fields)
        return (event, Recording(range: range, isWide: false, series: [event.id.series]))
    }

    func edit(
        _ event: Event, to fields: EventFields, scope: EditScope, withoutUndo: Bool = false
    ) throws -> (Event, Recording?) {
        guard fields.time.isValid else { throw CalendarError.invalidTime }
        var fields = fields
        if fields.recurrence != event.fields.recurrence {
            fields.recurrence = fields.recurrence?.fitted(to: fields.time.ownStart.day)
        }
        let new = fields
        let now = try check(event)
        if now.isInvitation { throw CalendarError.invitation }
        if fields.calendar != event.fields.calendar {
            if event.isRecurring { throw CalendarError.recurringCalendarChange }
            if !now.attendees.isEmpty { throw CalendarError.hasAttendees }
        }
        guard event.isRecurring else {
            return try recording(event) {
                try update(event, to: new, scope: new.recurrence == nil ? .thisOnly : .thisAndFuture)
            }
        }
        guard scope == .thisAndFuture else {
            // 只改一次时，规则属于整组，不动。
            let own = fields.with(recurrence: event.fields.recurrence)
            return try recording(event) { try update(event, to: own, scope: .thisOnly) }
        }
        let place = try place(of: event)
        let later = try later(than: now)
        // 拆开的、单独改过的几次，参会人可能留不住。
        if later.contains(where: { !$0.attendees.isEmpty && (place.index > 0 || $0.isDetached) }) {
            throw CalendarError.hasAttendees
        }
        if event.fields.recurrence?.weekStart != nil, place.index > 0 || fields.recurrence != event.fields.recurrence {
            throw CalendarError.ambiguousRecurrence
        }
        func run() throws -> Event {
            let result = try editFuture(event, to: new, place)
            try removeIfEmpty(event)
            return result
        }
        // 系统会把单独改过的那次变成两件，或者不理会改动，所以答应不能撤销也不做。
        if let last = later.filter(\.isDetached).compactMap({ $0.id.occurrence?.date(in: zone) }).max() {
            let next = later.filter { ($0.id.occurrence?.date(in: zone) ?? last) > last }
                .map { $0.fields.time.interval(in: zone).start }.min()
            throw CalendarError.hasOwnChanges(next: next.map { CalendarDay($0, in: zone) })
        }
        // 先做一遍：做不成的在这里就说了，不让用户白答应一次。
        var (result, recording, losses) = try watchingOthers(event, run)
        if !place.isTidy { losses.insert(.uneven) }
        if withoutUndo { return (result, nil) }
        guard losses.isEmpty else { throw CalendarError.cannotUndo(losses) }
        return (result, recording)
    }

    func delete(_ event: Event, scope: EditScope, withoutUndo: Bool = false) throws -> Recording? {
        let now = try check(event)
        func run() throws {
            try remove(event, scope: scope)
            try removeIfEmpty(event)
        }
        if withoutUndo {
            try run()
            return nil
        }
        // 原因可能不止一个，全部找齐再问，用户才知道会失去什么。
        var found: Set<CalendarError.Loss> = []
        // 撤销时后面几次会跟着重建，所以它们有参会人也算。
        if try !now.attendees.isEmpty || later(than: now).contains(where: { !$0.attendees.isEmpty }) { found.insert(.attendees) }
        guard event.isRecurring else {
            guard found.isEmpty else { throw CalendarError.cannotUndo(found) }
            return try recording(event, run).1
        }
        if now.fields.recurrence?.weekStart != nil { found.insert(.rule) }
        if try !place(of: event).isTidy { found.insert(.uneven) }
        let (_, recording, losses) = try watchingOthers(event, run)
        found.formUnion(losses)
        guard found.isEmpty else { throw CalendarError.cannotUndo(found) }
        return recording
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
        let later = times.dropFirst(index)
        let removed = Set(later.map(\.ownStart.day)).subtracting(leftDays)
        return Position(
            index: index, day: later.first?.ownStart.day ?? CalendarDay(date, in: zone), removedDays: removed,
            isTidy: removed.isEmpty && !first.isDetached && !left.contains(where: \.isDetached))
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
            if shifted != rule, rule.weekStart != nil { throw CalendarError.ambiguousRecurrence }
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
        let range = CalendarChange.range(around: new.fields.time.interval(in: zone).start, in: zone)
        let first = try first(ofSeries: new.id.series).orThrow(.eventNotFound)
        for occurrence in try occurrences(of: first, in: range) where occurrence.id != new.id {
            guard let day = occurrence.id.occurrence?.wall(in: new.fields.time, seenIn: zone).day else { continue }
            if removed.contains(day) { try remove(occurrence, scope: .thisOnly) }
        }
        return new
    }

    // MARK: 检查和记录

    /// 返回现在的样子：参会人可能刚在别处加上，手里这份还不知道。
    private func check(_ event: Event) throws -> Event {
        let now = try current(event).orThrow(.eventNotFound)
        guard now.fields == event.fields else { throw CalendarError.changedElsewhere }
        let calendar = try calendars().first { $0.id == event.fields.calendar }.orThrow(.calendarNotFound)
        guard calendar.isWritable else { throw CalendarError.calendarReadOnly }
        return now
    }

    /// 同一组里这一次和以后的每一次。单件日程没有。
    private func later(than event: Event) throws -> [Event] {
        guard let start = event.id.occurrence?.date(in: zone) else { return [] }
        return try occurrences(of: event, in: CalendarChange.range(around: start, in: zone)).filter {
            $0.id.occurrence.map { $0.date(in: zone) >= start } ?? false
        }
    }

    private func recording<T>(_ event: Event, isWide: Bool = false, _ body: () throws -> T) throws -> (T, Recording) {
        let date = event.id.occurrence?.date(in: zone) ?? event.fields.time.interval(in: zone).start
        let range = CalendarChange.range(around: date, in: zone)
        var recording = Recording(range: range, isWide: isWide, series: [event.id.series])
        recording.before = try [snapshot(of: event.id.series, in: range)].compactMap { $0 }
        let result = try body()
        if let event = result as? Event { recording.series.insert(event.id.series) }
        return (result, recording)
    }

    /// 改整组时，系统可能连带改到以前从同一组拆出去的别的组，那边不保证恢复得了。
    /// 返回因此不能撤销的原因；系统会弄坏的，答应了不能撤销也不做，直接抛错。
    private func watchingOthers<T>(
        _ event: Event, _ body: () throws -> T
    ) throws -> (T, Recording, Set<CalendarError.Loss>) {
        let date = event.id.occurrence?.date(in: zone) ?? event.fields.time.interval(in: zone).start
        let range = CalendarChange.range(around: date, in: zone)
        let calendars: Set<String> = [event.fields.calendar]
        let before = try others(than: [event.id.series], in: calendars, range)
        let own = Set(
            try events(in: range, calendar: event.fields.calendar).filter { $0.isRecurring && $0.isDetached }.map(\.id.series))
        let (result, recording) = try recording(event, isWide: true, body)
        let new = result as? Event
        let after = try others(than: [event.id.series, new?.id.series ?? event.id.series], in: calendars, range)
        let changed = before.values.filter { after[$0.id] != $0 }
        let hasGuests = changed.contains { !$0.guests.isEmpty }
        let hasOwn = changed.contains { own.contains($0.id) }
        guard let new else {
            var losses: Set<CalendarError.Loss> = after == before ? [] : [.laterPart]
            if hasGuests { losses.insert(.attendees) }
            if hasOwn { losses.insert(.leftover) }
            return (result, recording, losses)
        }
        // 有尽头的那段被连带挪了时间，系统会弄丢它的最后一次。
        let isCut = changed.contains { old in
            old.first.recurrence?.end != .never && after[old.id].map { $0.first.time != old.first.time } ?? false
        }
        if isCut { throw CalendarError.ambiguousRecurrence }
        if hasOwn { throw CalendarError.hasOwnChanges(next: nil) }
        if hasGuests { throw CalendarError.hasAttendees }
        // 后面那段有一项正好和新写的一样：撤销时改回这一项，系统会把它也连带改掉。
        let isShared = after.values.contains {
            $0.first.time.interval(in: zone).start > date && $0.first.shares(new.fields, changedFrom: event.fields)
        }
        return (result, recording, after != before || isShared ? [.uneven] : [])
    }

    /// 改动后的样子。要在提交以后再读：同一个事务里读到的，和真正存下来的可能不一样。
    func change(from recording: Recording) throws -> CalendarChange {
        let after = try recording.series.compactMap { try snapshot(of: $0, in: recording.range) }
        // 新拆出来的那件，保存后找不到了：换了编号。硬记下来，撤销时会多出一份。
        let known = Set((recording.before + after).map(\.id))
        guard recording.series.isSubset(of: known) else { throw CalendarError.savedDifferently }
        return CalendarChange(range: recording.range, isWide: recording.isWide, before: recording.before, after: after)
    }

    /// 每一次都删光了的重复日程，看不见却还占着位置，以后会被系统连带删掉。所以当场清掉。
    private func removeIfEmpty(_ event: Event) throws {
        let range = CalendarChange.range(around: event.fields.time.interval(in: zone).start, in: zone)
        guard let first = try first(ofSeries: event.id.series), let rule = first.fields.recurrence,
            first.fields.time.interval(in: zone).start >= range.start, try occurrences(of: first, in: range).isEmpty
        else { return }
        if rule.isFinished(from: first.fields.time, before: range.end, seenIn: zone) { try remove(series: event.id.series) }
    }
}

extension EventFields {
    /// 从 old 改成 new 的几项里，有没有一项正好和自己的一样。时间只看钟点和长度，规则系统不会连带改。
    fileprivate func shares(_ new: EventFields, changedFrom old: EventFields) -> Bool {
        func isShared<Value: Equatable>(_ field: KeyPath<EventFields, Value>) -> Bool {
            new[keyPath: field] != old[keyPath: field] && self[keyPath: field] == new[keyPath: field]
        }
        return isShared(\.title) || isShared(\.place) || isShared(\.notes) || isShared(\.url) || isShared(\.alarms)
            || isShared(\.availability) || (time.hasSameClock(as: new.time) && !time.hasSameClock(as: old.time))
    }
}
