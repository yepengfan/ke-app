import KeCore
import SwiftUI

/// 打开 app 看到的画面：有权限就是日历，没有就说清楚原因。
public struct CalendarScreen: View {
    @Bindable private var desk: Desk
    @Environment(\.scenePhase) private var phase

    public init(desk: Desk) { self.desk = desk }

    private var model: CalendarModel { desk.model }

    public var body: some View {
        content
            #if os(macOS)
                // 画面一直铺到窗口顶上，没有权限和刚打开时也一样。名字留给窗口菜单和旁白。
                .navigationTitle("刻")
                .toolbar(removing: .title)
                .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
                .containerBackground(Color.paper, for: .window)
            #endif
            #if os(iOS)
                .sheet(item: $desk.editing) { EventEditor(desk: desk, editing: $0) }
                .modifier(Questions(desk: desk, isActive: desk.editing == nil))
            #else
                .modifier(Questions(desk: desk, isActive: true))
            #endif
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
                MacPage(desk: desk)
            #else
                PhonePage(desk: desk)
            #endif
        case .notDetermined?, .denied?, .restricted?, .writeOnly?: AccessPage(model: model)
        // 刚打开、还没读完。只要一眨眼，不转圈。
        default: Color.paper.ignoresSafeArea()
        }
    }
}
