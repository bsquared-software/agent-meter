import Foundation

/// Owns the account list. Each refresh reads the one file the statusline
/// script writes and files its figures under the account they belong to.
///
/// Everything lives in the app's own folder:
/// - `reading`: written by the script, read here.
/// - `account`: written here, read by the script (the name and colour to show).
/// - `accounts.json`: the list, with the last figures seen for each account.
public final class Meter {
    public static let defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Agent Meter")

    private struct Saved: Codable {
        var accounts: [Account] = []
        var activeID: String?
        var applied: Date?
    }

    private let directory: URL
    private var saved: Saved
    private var isSetUp: Bool

    public init(directory: URL = Meter.defaultDirectory) {
        self.directory = directory
        let file = directory.appendingPathComponent("accounts.json")
        saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
        isSetUp = !saved.accounts.isEmpty
    }

    public func snapshot() -> Snapshot {
        var snapshot = Snapshot()
        snapshot.accounts = saved.accounts
        snapshot.activeID = saved.activeID
        snapshot.isSetUp = isSetUp
        return snapshot
    }

    /// Takes in the script's latest reading, if it is newer than the last one used.
    @discardableResult
    public func refresh() -> Snapshot {
        let file = directory.appendingPathComponent("reading")
        guard let text = try? String(contentsOf: file, encoding: .utf8), let reading = Reading.parse(text) else {
            return snapshot()
        }
        isSetUp = true
        if let applied = saved.applied, reading.updated <= applied { return snapshot() }
        apply(reading)
        saved.applied = reading.updated
        persist()
        return snapshot()
    }

    private func apply(_ reading: Reading) {
        let id = reading.accountID
        if !saved.accounts.contains(where: { $0.id == id }) {
            let used = Set(saved.accounts.map(\.colorIndex))
            let color = (0...saved.accounts.count).first { !used.contains($0) } ?? saved.accounts.count
            let name = freeLabel(Self.defaultLabel(for: reading.email), for: id)
            saved.accounts.append(Account(id: id, label: name, colorIndex: color))
        }
        update(id) { account in
            if !reading.email.isEmpty { account.email = reading.email }
            if !reading.organizationName.isEmpty { account.organizationName = reading.organizationName }
            if !reading.plan.isEmpty { account.plan = reading.plan }
            // Claude Code leaves a window out once it has reset and before it
            // is used again. The last figure stays, and is shown as reset.
            var usage = account.usage ?? Usage()
            if let session = reading.session { usage.session = session }
            if let weekly = reading.weekly { usage.weekly = weekly }
            account.usage = usage
            account.usageAt = reading.updated
        }
        saved.activeID = id
    }

    static func defaultLabel(for email: String) -> String {
        let parts = email.split(separator: "@")
        guard parts.count == 2 else { return email.isEmpty ? "Claude Code" : email }
        let domain = parts[1].split(separator: ".").first.map(String.init) ?? ""
        let generic: Set<String> = ["gmail", "googlemail", "outlook", "hotmail", "live", "icloud", "me", "yahoo", "proton", "protonmail", "pm"]
        // A work domain says more at a glance than a first name does.
        let label = generic.contains(domain.lowercased()) ? String(parts[0]) : domain
        // Menu bar space is tight; the person can rename it to anything.
        return String(label.prefix(10))
    }

    // MARK: - Managing the list

    /// False when the name was left alone because another account has it:
    /// the menu bar shows only the name, so two the same can't be told apart.
    @discardableResult
    public func rename(_ id: String, to label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        guard !isTaken(trimmed, by: id) else { return false }
        update(id) { $0.label = trimmed }
        persist()
        return true
    }

    /// Puts the accounts in the given order. Any account not named keeps its place after them.
    public func setOrder(_ ids: [String]) {
        let named = ids.compactMap { id in saved.accounts.first { $0.id == id } }
        saved.accounts = named + saved.accounts.filter { !ids.contains($0.id) }
        persist()
    }

    /// Forgets an account and its figures. It comes back, with fresh figures,
    /// if Claude Code is signed in to it again.
    public func remove(_ id: String) {
        saved.accounts.removeAll { $0.id == id }
        if saved.activeID == id { saved.activeID = nil }
        persist()
    }

    private func isTaken(_ label: String, by id: String) -> Bool {
        saved.accounts.contains { $0.id != id && $0.label.caseInsensitiveCompare(label) == .orderedSame }
    }

    /// The name itself, or "Name 2", "Name 3" when another account already has it.
    private func freeLabel(_ label: String, for id: String) -> String {
        guard isTaken(label, by: id) else { return label }
        return (2...).lazy.map { "\(label) \($0)" }.first { !self.isTaken($0, by: id) } ?? label
    }

    private func update(_ id: String, _ change: (inout Account) -> Void) {
        guard let index = saved.accounts.firstIndex(where: { $0.id == id }) else { return }
        change(&saved.accounts[index])
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(saved) {
            try? data.write(to: directory.appendingPathComponent("accounts.json"), options: .atomic)
        }
        // The script shows this next to the figures. It reads it as text and never evaluates it.
        let file = directory.appendingPathComponent("account")
        guard let active = snapshot().active else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        let lines = ["label=\(Self.oneLine(active.label))", "color=\(active.colorIndex)"]
        try? Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file, options: .atomic)
    }

    /// A name can't add a line to the file the script reads.
    static func oneLine(_ label: String) -> String {
        String(label.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) })
    }
}
