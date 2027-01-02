#if os(iOS)
    import SwiftUI

    /// Page after page, side by side, following the finger. The day, the week, the month and the dates all turn with it.
    /// Pages are numbered, so the one before is always one less.
    struct Pager<Page: View>: View {
        let current: Int
        let width: CGFloat
        var isStill = false
        /// Turned by hand to another page. False when it has to stay.
        let turn: (Int) -> Bool
        @ViewBuilder let page: (Int) -> Page

        @Environment(\.accessibilityReduceMotion) private var isCalm
        @State private var shown: Int?
        @State private var isPulled = false
        /// Pages exist this far around the middle. Farther away the middle moves, which nobody sees.
        @State private var middle: Int?
        private static var reach: Int { 200 }

        var body: some View {
            let middle = middle ?? current
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(middle - Self.reach...middle + Self.reach, id: \.self) { index in
                        // The neighbours can only be seen while they are pulled in.
                        page(index).frame(width: width).accessibilityHidden(index != current)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $shown, anchor: .leading)
            .scrollDisabled(isStill)
            .onScrollPhaseChange { _, new in isPulled = new.isScrolling && new != .animating }
            .onAppear { (self.middle, shown) = (current, current) }
            // Only what the finger turned. Pages passed on the way to somewhere else do not count.
            .onChange(of: shown) {
                guard isPulled, let shown, shown != current else { return }
                if !turn(shown) { withAnimation { self.shown = current } }
            }
            .onChange(of: current) { old, new in
                if abs(new - middle) > Self.reach - 3 { self.middle = new }
                guard shown != new else { return }
                withAnimation(!isCalm && abs(new - old) == 1 ? .smooth(duration: 0.3) : nil) { shown = new }
            }
        }
    }
#endif
