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
        private static var reach: Int { 60 }

        var body: some View {
            let middle = middle ?? current
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    // Every place has its real width from the start, as a lazy stack guesses the ones it has not made and
                    // then loses the page when an iPad turns. What is on a page is only made next to the one shown.
                    HStack(spacing: 0) {
                        ForEach(middle - Self.reach...middle + Self.reach, id: \.self) { index in
                            ZStack {
                                if index == current || abs(index - (shown ?? current)) < 2 { page(index) }
                            }
                            .frame(width: width)
                            // The neighbours can only be seen while they are pulled in.
                            .accessibilityHidden(index != current)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $shown, anchor: .leading)
                .scrollDisabled(isStill)
                .onScrollPhaseChange { _, new in isPulled = new.isScrolling && new != .animating }
                // Once the pages have their new width. Until then the scroll view keeps its old distance.
                .onChange(of: width) { Task { proxy.scrollTo(current, anchor: .leading) } }
            }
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
