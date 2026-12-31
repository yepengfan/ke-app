import KeCore

/// 画面上的一块：哪一件，画在哪一天里。跨过零点的、跨周的，一件会有好几块。
public struct BlockID: Hashable, Sendable {
    public let event: EventID
    /// 按这一页的 `DayRuler` 数。
    public let day: Int
    /// 在“还有几件”打开的那张纸上。
    public var isListed = false

    public init(event: EventID, day: Int, isListed: Bool = false) {
        (self.event, self.day, self.isListed) = (event, day, isListed)
    }
}
