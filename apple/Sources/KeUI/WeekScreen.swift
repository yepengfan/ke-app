import KeCore
import SwiftUI

/// 打开 app 看到的画面：有权限就是这一周，没有就说清楚原因。
public struct WeekScreen: View {
    @Bindable private var desk: Desk
    @Environment(\.scenePhase) private var phase

    public init(desk: Desk) { self.desk = desk }

    private var model: WeekModel { desk.model }

    public var body: some View {
        content
            .sheet(item: $desk.editing) { EventEditor(desk: desk, editing: $0) }
            .modifier(Questions(desk: desk, isActive: desk.editing == nil))
            .task { await model.run() }
            .task { await SongFont.shared.load() }
            .onChange(of: phase) {
                guard phase == .active else { return }
                Task {
                    await model.clockChanged()
                    await model.load()
                    await SongFont.shared.load()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                NSTimeZone.resetSystemTimeZone()
                Task { await model.zoneChanged(to: .current) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in
                Task { await model.clockChanged() }
            }
    }

    @ViewBuilder private var content: some View {
        switch model.access {
        case .full? where SongFont.shared.isSettled:
            #if os(macOS)
                MacWeekPage(desk: desk)
            #else
                PhoneWeekPage(desk: desk)
            #endif
        case .notDetermined?, .denied?, .restricted?, .writeOnly?: AccessPage(model: model)
        // 刚打开、还没读完。只要一眨眼，不转圈。
        default: Color.paper.ignoresSafeArea()
        }
    }
}
