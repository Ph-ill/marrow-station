/// Presentation cues produced by one DarkSlice tick. Positions are offsets from the player in
/// map axes (x east, y south), captured when the sound occurs. Loop state is refreshed each tick
/// for ambience and the unwatched Visitor; all other cases are transitions or one-shot sounds.
public enum DarkSliceSoundEvent: Equatable, Sendable {
    case stationAmbience
    case duskSiren
    case lampSnuffed(dx: Double, dy: Double)
    case relayBroken(dx: Double, dy: Double)
    case relayFixed(dx: Double, dy: Double)
    case cascadeWave(dx: Double, dy: Double)
    case repairStarted(dx: Double, dy: Double)
    case repairStopped
    case lampRelit(dx: Double, dy: Double)
    case visitorApproaching(dx: Double, dy: Double)
    case visitorSilent
    case taken(dx: Double, dy: Double)
    case wakeGasp
}
