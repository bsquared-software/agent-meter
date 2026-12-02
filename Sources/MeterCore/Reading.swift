import Foundation

/// What the statusline script last wrote: the figures Claude Code handed it,
/// and which account Claude Code said it was signed in to at that moment.
///
/// This file is the app's only source of data. The app never reads a login,
/// a token or the keychain, and never talks to Anthropic.
public struct Reading: Sendable, Equatable {
    public var updated: Date
    public var session: Window?
    public var weekly: Window?
    public var email = ""
    public var accountUUID = ""
    public var organizationUUID = ""
    public var organizationName = ""
    public var plan = ""

    /// Both halves when Claude Code gives them, since one person can belong to
    /// several organisations. Otherwise the email, otherwise one shared entry.
    public var accountID: String {
        if !accountUUID.isEmpty, !organizationUUID.isEmpty { return "\(accountUUID):\(organizationUUID)" }
        return email.isEmpty ? "claude-code" : email.lowercased()
    }

    /// Plain `key=value` lines. Unknown keys are ignored, so the script can
    /// grow without breaking an older app.
    public static func parse(_ text: String) -> Reading? {
        var fields: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            fields[String(parts[0])] = String(parts[1]).trimmingCharacters(in: .whitespaces)
        }
        guard let stamp = fields["updated"].flatMap(Double.init), stamp > 0 else { return nil }
        func window(_ name: String) -> Window? {
            guard let percent = fields[name].flatMap(Double.init), percent.isFinite else { return nil }
            let reset = fields["\(name)_reset"].flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
            return Window(percent: min(max(percent, 0), 999), resetsAt: reset)
        }
        var reading = Reading(updated: Date(timeIntervalSince1970: stamp), session: window("session"), weekly: window("weekly"))
        guard reading.session != nil || reading.weekly != nil else { return nil }
        reading.email = fields["email"] ?? ""
        reading.accountUUID = fields["account_uuid"] ?? ""
        reading.organizationUUID = fields["org_uuid"] ?? ""
        reading.organizationName = fields["org_name"] ?? ""
        reading.plan = fields["plan"] ?? ""
        return reading
    }
}
