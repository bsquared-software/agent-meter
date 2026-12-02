import Foundation

/// "You are close to a limit": one warning per window, per reset period.
public struct LimitWarning: Sendable, Equatable {
    public static let threshold = 90.0
    static let freshFor: TimeInterval = 600

    /// Stable for one account, window and reset period, so it is only raised once.
    public var key: String
    public var accountLabel: String
    /// "session" or "weekly".
    public var window: String
    public var percent: Int
    public var resetsAt: Date?

    /// Windows of the active account that are at or past the threshold but
    /// not yet full. A full window speaks for itself in the menu bar.
    ///
    /// Only on figures that are still true: read in the last few minutes, for
    /// a window that has not reset since. Figures kept from last week must
    /// not raise a warning when the app starts.
    public static func due(for snapshot: Snapshot, now: Date = Date()) -> [LimitWarning] {
        guard let account = snapshot.active, let usage = account.usage,
              let at = account.usageAt, now.timeIntervalSince(at) <= freshFor else { return [] }
        return [("session", usage.session), ("weekly", usage.weekly)].compactMap { name, window in
            guard let window, !window.hasReset(by: now) else { return nil }
            let shown = window.percent.rounded()
            guard shown >= threshold, shown < 100 else { return nil }
            let period = window.resetsAt.map { String(Int($0.timeIntervalSince1970 / 3600)) } ?? "unknown"
            return LimitWarning(key: "\(account.id)|\(name)|\(period)", accountLabel: account.label, window: name, percent: Int(shown), resetsAt: window.resetsAt)
        }
    }
}
