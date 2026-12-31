import KeCore
import KeEventKit
import KeUI
import SwiftUI

@main
struct KeApp: App {
    @State private var opening = Opening()

    #if os(macOS)
        var body: some Scene { MacScene(opening: opening) { page } }
    #else
        var body: some Scene { WindowGroup { page } }
    #endif

    private var page: some View {
        Group {
            if let desk = opening.desk { CalendarScreen(desk: desk) } else { Color.clear }
        }
        .task { if opening.desk == nil { opening.desk = await Launch.desk(ProcessInfo.processInfo.arguments) } }
    }
}

/// 按启动参数选日历。规则在 LaunchChoice 里，有测试。
private enum Launch {
    @MainActor static func desk(_ arguments: [String]) async -> Desk {
        #if os(macOS) && DEBUG
            let choice = LaunchChoice(arguments: arguments, isGuarded: true)
        #else
            let choice = LaunchChoice(arguments: arguments, isGuarded: false)
        #endif
        let zone = TimeZone.current
        switch choice {
        case .sample(let options):
            let clock = options.clock(in: zone)
            let store = await InMemoryCalendarStore.sample(options.week, now: clock(), zone: zone, access: options.access)
            return Desk(model: CalendarModel(store: store, zone: zone, clock: clock), isSample: true)
        case .system(let only):
            return Desk(model: CalendarModel(store: EventKitCalendarStore(onlyCalendar: only), zone: zone))
        }
    }
}
