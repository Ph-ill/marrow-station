/// Tracks admitted command buffers through the measurement deadline. Completion order is arbitrary.
/// Closing admission never discards a late failure. A missing completion invalidates the result.
public struct VisionBenchDrain {
    public private(set) var pending: Set<Int> = []
    public private(set) var closedAt: Double?
    public private(set) var timedOut = false
    public init() {}
    public mutating func admit(_ id: Int) -> Bool {
        guard closedAt == nil else { return false }
        return pending.insert(id).inserted
    }
    public mutating func complete(_ id: Int) -> Bool { pending.remove(id) != nil }
    public mutating func close(at now: Double) { if closedAt == nil { closedAt = now } }
    public mutating func ready(at now: Double, timeout: Double = 5) -> Bool {
        guard let closedAt else { return false }
        if pending.isEmpty { return true }
        if now - closedAt >= timeout { timedOut = true; return true }
        return false
    }
}
