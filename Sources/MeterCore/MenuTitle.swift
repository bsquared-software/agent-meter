import Foundation

/// The menu bar text, built so both numbers always sit in the same place:
/// `● label  5h  42%  7d  61%`. Each figure is padded to a fixed width.
public enum MenuTitle {
    public enum Level: Sendable, Equatable { case normal, warning, critical, muted }

    public struct Segment: Sendable, Equatable {
        public var text: String
        public var level: Level
    }

    public static let warningAt = 80.0
    public static let criticalAt = 95.0
    /// Same width as a digit in a monospaced-digit font, unlike a normal space.
    static let figureSpace = "\u{2007}"

    public static func segments(for snapshot: Snapshot, now: Date = Date()) -> [Segment] {
        guard let account = snapshot.active else {
            return [Segment(text: "Agent Meter", level: .muted)]
        }
        // A window the plan doesn't have is left out. Within one account the
        // layout never changes, which is what keeps it readable at a glance.
        var segments = [Segment(text: account.label, level: .normal)]
        // A figure read before its window reset is shown as the fresh window it now is.
        if let session = account.usage?.session {
            segments += [Segment(text: "  5h ", level: .muted), figure(session, now: now)]
        }
        if let weekly = account.usage?.weekly {
            segments += [Segment(text: "  7d ", level: .muted), figure(weekly, now: now)]
        }
        // At a limit, the useful number is how long until it lifts. With two
        // windows full, that is the later of the two.
        let lifts = [account.usage?.session, account.usage?.weekly]
            .compactMap { $0 }
            .filter { $0.expectedPercent(at: now).rounded() >= 100 }
            .compactMap(\.resetsAt)
            .max()
        if let lifts, let wait = countdown(to: lifts, now: now) {
            segments.append(Segment(text: "  resets \(wait)", level: .muted))
        }
        return segments
    }

    public static func text(for snapshot: Snapshot, now: Date = Date()) -> String {
        segments(for: snapshot, now: now).map(\.text).joined()
    }

    /// Always four characters wide: `  7%`, ` 42%`, `100%`, or `   –` when the plan has no such window.
    public static func figure(_ window: Window?, now: Date = Date()) -> Segment {
        guard let window else {
            return Segment(text: String(repeating: figureSpace, count: 3) + "–", level: .muted)
        }
        let value = percentText(window.expectedPercent(at: now))
        let padding = String(repeating: figureSpace, count: max(0, 4 - value.count))
        return Segment(text: padding + value, level: window.hasReset(by: now) ? .muted : level(window.percent))
    }

    public static func percentText(_ percent: Double) -> String {
        "\(Int(min(max(percent, 0), 999).rounded()))%"
    }

    public static func level(_ percent: Double) -> Level {
        // Colour by the figure as displayed, so "80%" is never left uncoloured.
        let shown = percent.rounded()
        if shown >= criticalAt { return .critical }
        if shown >= warningAt { return .warning }
        return .normal
    }

    /// "resets in 2h 05m" / "resets in 3d 4h" / "resets soon".
    public static func resetText(_ date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        return countdown(to: date, now: now).map { "resets in \($0)" } ?? "resets soon"
    }

    /// "2h 05m" / "3d 4h" / "12m", or nil once the time has passed.
    public static func countdown(to date: Date, now: Date = Date()) -> String? {
        let minutes = Int(date.timeIntervalSince(now) / 60)
        guard minutes > 0 else { return nil }
        let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(String(format: "%02d", mins))m" }
        return "\(mins)m"
    }
}
