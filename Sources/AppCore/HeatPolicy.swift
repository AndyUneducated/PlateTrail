import Foundation

/// How hard recognition works at each of the phone's heat levels.
///
/// Until 2026-12-20 a hot phone read one plate a frame and paused 120 ms after every frame. On a half-hour drive the phone
/// was hot for a third of it and fell to about four frames a second, in the busiest traffic; and frames a second are
/// plates recorded (one set of rules: 40% at ten, 53% at fifteen). Finding plates is nine tenths of a frame's cost on the
/// phone, reading one tenth, so when hot the search is made smaller and frames keep coming. Only when the system says
/// the heat is critical does the app also pause, to protect the phone.
public struct HeatPolicy: Equatable, Sendable {
    /// Detector runs to aim for per frame, and known plates followed on the frames between full searches.
    public var runBudget: Int
    public var followedBetween: Int
    /// Plates read per frame.
    public var readsPerFrame: Int
    /// Pause after each frame.
    public var pauseMilliseconds: Int
    /// Whether extra work (state lookups, picture checks) is skipped.
    public var sparing: Bool

    public static let normal = HeatPolicy(runBudget: 5, followedBetween: 4, readsPerFrame: 8, pauseMilliseconds: 0, sparing: false)
    /// Reads per frame are left as when cool (see `forState`): replayed at the same ten frames a second, the smaller search
    /// alone cost 2 plates of 92 in "As many as possible" and 2 of 67 in Steady; reading two plates a frame as well cost
    /// 3 and 11. Steady needs several agreeing frames of each plate, and reading is a tenth of a frame's time.
    public static let hot = HeatPolicy(runBudget: 3, followedBetween: 2, readsPerFrame: 8, pauseMilliseconds: 0, sparing: true)
    public static let critical = HeatPolicy(runBudget: 2, followedBetween: 1, readsPerFrame: 1, pauseMilliseconds: 120, sparing: true)

    /// The policy for a thermal state. `normal` is what the app runs with when cool (its own reads per frame, say).
    public static func forState(_ state: ProcessInfo.ThermalState, normal: HeatPolicy = .normal) -> HeatPolicy {
        switch state {
        case .nominal, .fair: normal
        case .serious: HeatPolicy(runBudget: hot.runBudget, followedBetween: hot.followedBetween, readsPerFrame: normal.readsPerFrame,
                                  pauseMilliseconds: hot.pauseMilliseconds, sparing: hot.sparing)
        case .critical: critical
        @unknown default: hot
        }
    }
}
