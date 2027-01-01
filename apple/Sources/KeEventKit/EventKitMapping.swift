import CoreLocation
import EventKit
import KeCore

extension Recurrence {
    init(_ rule: EKRecurrenceRule) {
        let frequency: Frequency =
            switch rule.frequency {
            case .daily: .daily
            case .weekly: .weekly
            case .monthly: .monthly
            case .yearly: .yearly
            @unknown default: .daily
            }
        var end = End.never
        if let own = rule.recurrenceEnd {
            end = own.endDate.map(End.until) ?? .count(own.occurrenceCount)
        }
        self.init(
            frequency, interval: rule.interval, end: end,
            weekdays: (rule.daysOfTheWeek ?? []).map {
                // 系统里周日是 1。
                Weekday($0.dayOfTheWeek == .sunday ? 7 : $0.dayOfTheWeek.rawValue - 1, ordinal: $0.weekNumber)
            },
            daysOfMonth: (rule.daysOfTheMonth ?? []).map(\.intValue), months: (rule.monthsOfTheYear ?? []).map(\.intValue),
            weeksOfYear: (rule.weeksOfTheYear ?? []).map(\.intValue), daysOfYear: (rule.daysOfTheYear ?? []).map(\.intValue),
            positions: (rule.setPositions ?? []).map(\.intValue),
            // 0 是没写，按周一算；系统里周日是 1。
            weekStart: rule.firstDayOfTheWeek == 0 ? 1 : (rule.firstDayOfTheWeek + 5) % 7 + 1)
    }
}

extension EKRecurrenceRule {
    convenience init(_ rule: Recurrence) {
        let frequency: EKRecurrenceFrequency =
            switch rule.frequency {
            case .daily: .daily
            case .weekly: .weekly
            case .monthly: .monthly
            case .yearly: .yearly
            }
        let end: EKRecurrenceEnd? =
            switch rule.end {
            case .never: nil
            case .count(let count): EKRecurrenceEnd(occurrenceCount: count)
            case .until(let date): EKRecurrenceEnd(end: date)
            }
        func numbers(_ list: [Int]) -> [NSNumber]? { list.isEmpty ? nil : list.map(NSNumber.init) }
        let weekdays = rule.weekdays.compactMap { day in
            EKWeekday(rawValue: day.day % 7 + 1).map { EKRecurrenceDayOfWeek($0, weekNumber: day.ordinal) }
        }
        self.init(
            recurrenceWith: frequency, interval: rule.interval, daysOfTheWeek: weekdays.isEmpty ? nil : weekdays,
            daysOfTheMonth: numbers(rule.daysOfMonth), monthsOfTheYear: numbers(rule.months),
            weeksOfTheYear: numbers(rule.weeksOfYear), daysOfTheYear: numbers(rule.daysOfYear),
            setPositions: numbers(rule.positions), end: end)
    }
}

extension Place {
    init(_ location: EKStructuredLocation) {
        self.init(
            location.title ?? "", latitude: location.geoLocation?.coordinate.latitude,
            longitude: location.geoLocation?.coordinate.longitude, radius: location.radius)
    }
}

extension EKStructuredLocation {
    convenience init(_ place: Place) {
        self.init(title: place.name)
        if let latitude = place.latitude, let longitude = place.longitude {
            geoLocation = CLLocation(latitude: latitude, longitude: longitude)
        }
        radius = place.radius
    }
}

extension Alarm {
    init(_ alarm: EKAlarm) {
        if let place = alarm.structuredLocation, alarm.proximity != .none {
            self = alarm.proximity == .enter ? .arriving(Place(place)) : .leaving(Place(place))
        } else if let date = alarm.absoluteDate {
            self = .absolute(date)
        } else {
            self = .relative(alarm.relativeOffset)
        }
    }
}

extension EKAlarm {
    convenience init(_ alarm: Alarm) {
        switch alarm {
        case .relative(let offset): self.init(relativeOffset: offset)
        case .absolute(let date): self.init(absoluteDate: date)
        case .arriving(let place), .leaving(let place):
            self.init(relativeOffset: 0)
            structuredLocation = EKStructuredLocation(place)
            if case .arriving = alarm { proximity = .enter } else { proximity = .leave }
        }
    }
}

extension Availability {
    init(_ value: EKEventAvailability) {
        self =
            switch value {
            case .notSupported: .notSupported
            case .busy: .busy
            case .free: .free
            case .tentative: .tentative
            case .unavailable: .unavailable
            @unknown default: .busy
            }
    }
}

extension EKEventAvailability {
    init?(_ value: Availability) {
        switch value {
        case .notSupported: return nil
        case .busy: self = .busy
        case .free: self = .free
        case .tentative: self = .tentative
        case .unavailable: self = .unavailable
        }
    }
}
