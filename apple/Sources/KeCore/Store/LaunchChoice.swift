import Foundation

/// 启动时用哪个日历。Mac 的开发版默认不碰系统日历：忘了写参数，也只会看到虚构的数据。
public enum LaunchChoice: Hashable, Sendable {
    case sample(SampleOptions)
    /// only：只读写叫这个名字的日历。
    case system(only: String?)

    /// 这一份是不是 Mac 开发版。
    public static var isMacDevelopment: Bool {
        #if os(macOS) && DEBUG
            true
        #else
            false
        #endif
    }

    /// - isGuarded: Mac 开发版。必须点名一个日历才会用系统日历，而且只碰那一个。
    public init(arguments: [String], isGuarded: Bool = isMacDevelopment) {
        func value(_ name: String) -> String? {
            arguments.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        let only = value("--only-calendar")
        guard arguments.contains("--sample-data") || (isGuarded && only == nil) else {
            self = .system(only: only)
            return
        }
        var options = SampleOptions()
        options.week = value("--sample-week").flatMap(SampleWeek.init) ?? .trial
        options.now = value("--sample-now").flatMap(SampleOptions.wall)
        options.isTicking = arguments.contains("--sample-ticks")
        options.view = value("--sample-view").flatMap(Page.Kind.init) ?? .day
        options.isLocked = arguments.contains("--sample-locked")
        options.isDark = ["light": false, "dark": true][value("--sample-look") ?? ""]
        options.access =
            switch value("--sample-access") {
            case "notDetermined": .notDetermined
            case "denied": .denied
            case "restricted": .restricted
            case "writeOnly": .writeOnly
            default: .full
            }
        self = .sample(options)
    }
}

/// 示例数据长什么样，和“现在”是几点。
public struct SampleOptions: Hashable, Sendable {
    public var week = SampleWeek.trial
    public var access = CalendarAccess.full
    /// 固定的“现在”，截图和比对用。不写就用真的时间。
    public var now: WallTime?
    /// 从固定的“现在”往后走，不停在那一刻。
    public var isTicking = false
    /// What the page shows at first. Sample runs remember nothing, so it is said here.
    public var view = Page.Kind.day
    /// None of the calendars can be written to.
    public var isLocked = false
    /// Light or dark whatever the system is. Only on the Mac: a simulator can be switched itself.
    public var isDark: Bool?

    public init() {}

    /// 这份示例用的钟。
    public func clock(in zone: TimeZone) -> @Sendable () -> Date {
        guard let now = now?.date(in: zone) else { return { Date() } }
        guard isTicking else { return { now } }
        let opened = Date()
        return { now.addingTimeInterval(Date().timeIntervalSince(opened)) }
    }

    /// “2026-12-30T10:20”。
    static func wall(_ text: String) -> WallTime? {
        let parts = text.split { "-T:".contains($0) }.compactMap { Int($0) }
        guard parts.count == 5 else { return nil }
        return WallTime(day: CalendarDay(year: parts[0], month: parts[1], day: parts[2]), hour: parts[3], minute: parts[4])
    }
}
