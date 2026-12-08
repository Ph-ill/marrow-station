/// Ownership of the three independent slice controls. Touch identifiers are supplied by the UI;
/// this type has no dependency on UIKit and can be reset on Down, wake, or restart.
public struct SliceTouchControls<ID: Hashable> {
    public enum Region { case walk, aim, repair, none }

    public private(set) var walk: ID?
    public private(set) var aim: ID?
    public private(set) var repair: ID?
    public private(set) var repairing = false
    public private(set) var isEnabled = true

    public init() {}

    @discardableResult
    public mutating func begin(_ id: ID, in region: Region) -> Bool {
        guard isEnabled, id != walk, id != aim, id != repair else { return false }
        switch region {
        case .walk:
            guard walk == nil else { return false }
            walk = id
        case .aim:
            guard aim == nil else { return false }
            aim = id
        case .repair:
            guard repair == nil else { return false }
            repair = id; repairing = true
        case .none:
            return false
        }
        return true
    }

    public mutating func move(_ id: ID, insideRepair: Bool) {
        if id == repair { repairing = insideRepair }
    }

    public mutating func end(_ id: ID) {
        if id == walk { walk = nil }
        if id == aim { aim = nil }
        if id == repair { repair = nil; repairing = false }
    }

    public mutating func reset() {
        walk = nil; aim = nil; repair = nil; repairing = false
    }

    /// Down/end disable input; wake/restart enable it. Neither transition keeps held fingers.
    /// The caller uses the return value to clear the stick vector and knob as well.
    @discardableResult
    public mutating func setEnabled(_ enabled: Bool) -> Bool {
        guard enabled != isEnabled else { return false }
        reset()
        isEnabled = enabled
        return true
    }
}
