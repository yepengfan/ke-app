import Foundation

public struct EventID: Hashable, Sendable {
    /// 一件日程，或者一整组重复日程。
    public let series: String
    /// 重复日程里的哪一次；不重复的没有。
    public let occurrence: OccurrenceKey?

    public init(series: String, occurrence: OccurrenceKey? = nil) {
        self.series = series
        self.occurrence = occurrence
    }
}

public struct Event: Identifiable, Hashable, Sendable {
    public let id: EventID
    public let fields: EventFields
    /// 参会人只能读：系统不允许第三方 app 改。
    public let attendees: [Attendee]
    /// 重复日程里被单独改过的一次。
    public let isDetached: Bool

    public init(id: EventID, fields: EventFields, attendees: [Attendee] = [], isDetached: Bool = false) {
        self.id = id
        self.fields = fields
        self.attendees = attendees
        self.isDetached = isDetached
    }

    public var isRecurring: Bool { id.occurrence != nil }

    /// 别人发来的邀请。时间由组织者定。
    public var isInvitation: Bool { attendees.contains { $0.isOrganizer && !$0.isMe } }

    /// 先看开始，再把长的放前面，最后按名字，保证每次顺序一样。
    static func inOrder(in zone: TimeZone) -> (Event, Event) -> Bool {
        { left, right in
            let (one, two) = (left.fields.time.interval(in: zone), right.fields.time.interval(in: zone))
            if one.start != two.start { return one.start < two.start }
            if one.end != two.end { return one.end > two.end }
            return (left.fields.title, left.id.series) < (right.fields.title, right.id.series)
        }
    }
}

/// 一件日程里能改的全部内容。新建、改动和撤销都用它。
public struct EventFields: Hashable, Sendable {
    public var title: String
    public var time: EventTime
    public var calendar: String
    public var place: Place?
    public var notes: String?
    public var url: URL?
    public var alarms: [Alarm]
    public var availability: Availability
    public var recurrence: Recurrence?

    public init(
        title: String, time: EventTime, calendar: String, place: Place? = nil, notes: String? = nil, url: URL? = nil,
        alarms: [Alarm] = [], availability: Availability = .busy, recurrence: Recurrence? = nil
    ) {
        self.title = title
        self.time = time
        self.calendar = calendar
        self.place = place
        self.notes = notes
        self.url = url
        self.alarms = alarms
        self.availability = availability
        self.recurrence = recurrence
    }

    /// 只带上从 old 到 new 之间变了的字段，其余保持自己的。
    func applying(_ new: EventFields, since old: EventFields) -> EventFields {
        var result = self
        func carry<Value: Equatable>(_ field: WritableKeyPath<EventFields, Value>) {
            if new[keyPath: field] != old[keyPath: field] { result[keyPath: field] = new[keyPath: field] }
        }
        carry(\.title)
        carry(\.time)
        carry(\.calendar)
        carry(\.place)
        carry(\.notes)
        carry(\.url)
        carry(\.alarms)
        carry(\.availability)
        carry(\.recurrence)
        return result
    }

    func with(recurrence: Recurrence?) -> EventFields {
        var copy = self
        copy.recurrence = recurrence
        return copy
    }
}

public struct Place: Hashable, Sendable {
    public var name: String
    public var latitude: Double?
    public var longitude: Double?
    public var radius: Double

    public init(_ name: String, latitude: Double? = nil, longitude: Double? = nil, radius: Double = 0) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
    }
}

public enum Alarm: Hashable, Sendable {
    /// 相对开始的秒数，负数是提前。
    case relative(TimeInterval)
    case absolute(Date)
    case arriving(Place)
    case leaving(Place)

    /// 系统给出的顺序每次不一定一样。排好序，才不会误认为改过。
    public static func inOrder(_ left: Alarm, _ right: Alarm) -> Bool { left.rank < right.rank }

    private var rank: (Int, Double, String) {
        switch self {
        case .relative(let offset): (0, offset, "")
        case .absolute(let date): (1, date.timeIntervalSinceReferenceDate, "")
        case .arriving(let place): (2, 0, place.name)
        case .leaving(let place): (3, 0, place.name)
        }
    }
}

public enum Availability: Hashable, Sendable {
    /// 这个日历不记忙闲。
    case notSupported
    case busy, free, tentative, unavailable
}

public struct Attendee: Hashable, Sendable {
    public enum Status: Hashable, Sendable { case unknown, pending, accepted, declined, tentative }
    public let name: String
    public let status: Status
    public let isMe: Bool
    public let isOrganizer: Bool

    public init(name: String, status: Status = .unknown, isMe: Bool = false, isOrganizer: Bool = false) {
        self.name = name
        self.status = status
        self.isMe = isMe
        self.isOrganizer = isOrganizer
    }
}

public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let account: String
    /// 红、绿、蓝，0 到 1。
    public let color: [Double]
    public let isWritable: Bool
    public let isDefault: Bool

    public init(
        id: String, title: String, account: String = "", color: [Double] = [0.5, 0.5, 0.5], isWritable: Bool = true,
        isDefault: Bool = false
    ) {
        self.id = id
        self.title = title
        self.account = account
        self.color = color
        self.isWritable = isWritable
        self.isDefault = isDefault
    }
}
