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
        let zone = TimeZone.current
        switch LaunchChoice(arguments: arguments) {
        case .sample(let options):
            let clock = options.clock(in: zone)
            let store = await InMemoryCalendarStore.sample(options.week, now: clock(), zone: zone, access: options.access)
            return Desk(model: CalendarModel(store: store, zone: zone, opening: .week, clock: clock), isSample: true)
        case .system(let only):
            return Desk(model: CalendarModel(store: EventKitCalendarStore(onlyCalendar: only), zone: zone, opening: .week))
        }
    }
}
