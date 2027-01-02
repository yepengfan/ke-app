#if os(iOS)
    import KeCore
    import KeLayout
    import SwiftUI

    /// iPhone 的画面：平常看当天，周和月用来浏览。日、周、月和加号总在底下同一个位置。
    struct PhonePage: View {
        @Bindable var desk: Desk
        @ScaledMetric(relativeTo: .body) private var body17: CGFloat = 17
        @State private var detail: DayItem?
        /// 细节关掉以后再做的事。
        @State private var afterDetail: (() -> Void)?

        private var model: CalendarModel { desk.model }

        var body: some View {
            // 比默认小的字不跟着缩：半小时的块已经是 13 点。最大到 2.4 倍，约是辅助功能的第三档。
            let scale = min(2.4, max(1, body17 / 17))
            Group {
                switch model.page {
                case .day: PhoneDay(desk: desk, scale: scale, show: show)
                case .week: PhoneWeek(desk: desk, scale: scale, show: show)
                case .month: PhoneMonth(desk: desk, scale: scale, show: show)
                }
            }
            .background { Color.paper.ignoresSafeArea() }
            .onChange(of: model.page) { detail = nil }
            // The name being written is where the keys go.
            .background { ShakeToUndo(desk: desk, isActive: !isCovered && desk.sketch == nil) }
            .sheet(item: $detail, onDismiss: finishDetail) { PhoneDetail(desk: desk, item: $0, after: $afterDetail) }
            .sheet(isPresented: $desk.isAsking) { AskSheet(desk: desk) }
        }

        private var isCovered: Bool { detail != nil || desk.isAsking || desk.editing != nil }

        /// 最上面那行说的事，用的是今天那一周的尺子。
        private func show(_ item: DayItem) { detail = model.ruler.item(item.event) }

        private func finishDetail() {
            let next = afterDetail
            afterDetail = nil
            next?()
        }
    }
#endif
