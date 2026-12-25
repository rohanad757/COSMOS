import Foundation

/// Something that shows a chosen moment, controlled by `TimeControlBar`.
@MainActor protocol TimeControlled: AnyObject {
    var clock: SimulationClock { get }
    var speeds: [SimulationClock.Speed] { get }
    func setRate(_ rate: Double)
    func setDate(_ date: Date)
    func returnToNow()
}
