import Foundation
import KeCore

/// The two things Ke keeps for the next launch: which view was used last, and a new event whose name was being written.
/// Everything else lives in the system's calendar.
public final class Memory {
    private enum Key { static let view = "last-view", sketch = "unfinished-event" }

    private let defaults: UserDefaults?

    /// - defaults: nil forgets when the app quits, for sample data and tests.
    public init(_ defaults: UserDefaults?) {
        self.defaults = defaults
        // No record, as after coming from a version that kept none: the day.
        view = defaults?.string(forKey: Key.view).flatMap(Page.Kind.init) ?? .day
        sketch = defaults?.data(forKey: Key.sketch).flatMap { try? JSONDecoder().decode(Sketch.self, from: $0) }
    }

    public var view: Page.Kind {
        didSet { if view != oldValue { defaults?.set(view.rawValue, forKey: Key.view) } }
    }

    /// Only one with a name. Nothing is lost when an empty one goes.
    var sketch: Sketch? {
        didSet {
            guard sketch != oldValue else { return }
            if let sketch, let data = try? JSONEncoder().encode(sketch) {
                defaults?.set(data, forKey: Key.sketch)
            } else {
                defaults?.removeObject(forKey: Key.sketch)
            }
        }
    }
}
