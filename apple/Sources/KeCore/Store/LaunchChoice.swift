import Foundation

/// 启动时用哪个日历。Mac 的开发版默认不碰系统日历：忘了写参数，也只会看到虚构的数据。
public enum LaunchChoice: Hashable, Sendable {
    case sample(CalendarAccess)
    /// only：只读写叫这个名字的日历。
    case system(only: String?)

    /// - isGuarded: Mac 开发版。必须点名一个日历才会用系统日历，而且只碰那一个。
    public init(arguments: [String], isGuarded: Bool) {
        func value(_ name: String) -> String? {
            arguments.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        let only = value("--only-calendar")
        if arguments.contains("--sample-data") || (isGuarded && only == nil) {
            let access: CalendarAccess =
                switch value("--sample-access") {
                case "notDetermined": .notDetermined
                case "denied": .denied
                case "restricted": .restricted
                case "writeOnly": .writeOnly
                default: .full
                }
            self = .sample(access)
        } else {
            self = .system(only: only)
        }
    }
}
