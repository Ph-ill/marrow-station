/// Attachment-local frame time. Time spent in another scene never becomes simulation time.
public struct FrameClock {
    private var last: Double?
    public init() {}
    public mutating func reset() { last = nil }
    public mutating func advance(to now: Double) -> Double {
        defer { last = now }
        return last.map { max(0, now - $0) } ?? 0
    }
}
