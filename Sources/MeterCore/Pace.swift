import Foundation

/// "At this rate it fills before it resets": a straight line through what
/// has been used so far in the window that is running.
public enum Pace {
    public static let sessionLength: TimeInterval = 5 * 3600
    public static let weeklyLength: TimeInterval = 7 * 86400

    /// When the window reaches 100% at the average rate so far, or nil when it
    /// would reset first, is already full, or it is too early to say.
    ///
    /// `measuredAt` is when the figure was read. The window is taken to have
    /// started `length` before its reset.
    public static func fullAt(_ window: Window, length: TimeInterval, measuredAt: Date) -> Date? {
        guard let resetsAt = window.resetsAt, window.percent >= 1, window.percent.rounded() < 100 else { return nil }
        let start = resetsAt.addingTimeInterval(-length)
        let elapsed = measuredAt.timeIntervalSince(start)
        // The first tenth of a window says little about the rest of it.
        guard elapsed >= length / 10, elapsed < length else { return nil }
        let full = start.addingTimeInterval(elapsed * 100 / window.percent)
        return full < resetsAt ? full : nil
    }
}
