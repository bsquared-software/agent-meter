import Foundation

/// "You are close to a limit": one warning per window, per reset period.
public struct LimitWarning: Sendable, Equatable {
    public static let threshold = 90.0

    /// Stable for one account, window and reset period, so it is only raised once.
    public var key: String
    public var accountLabel: String
    /// "session" or "weekly".
    public var window: String
    public var percent: Int
    public var resetsAt: Date?

    /// Windows of the active account that are at or past the threshold but
    /// not yet full. A full window speaks for itself in the menu bar.
    public static func due(for snapshot: Snapshot) -> [LimitWarning] {
        guard let account = snapshot.active, let usage = account.usage else { return [] }
        return [("session", usage.session), ("weekly", usage.weekly)].compactMap { name, window in
            guard let window else { return nil }
            let shown = window.percent.rounded()
            guard shown >= threshold, shown < 100 else { return nil }
            let period = window.resetsAt.map { String(Int($0.timeIntervalSince1970 / 3600)) } ?? "unknown"
            return LimitWarning(key: "\(account.id)|\(name)|\(period)", accountLabel: account.label, window: name, percent: Int(shown), resetsAt: window.resetsAt)
        }
    }
}
