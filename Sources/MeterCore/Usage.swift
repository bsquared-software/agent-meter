import Foundation

/// One rate-limit window: how much is used and when it resets.
public struct Window: Codable, Sendable, Equatable {
    public var percent: Double
    public var resetsAt: Date?

    public init(percent: Double, resetsAt: Date? = nil) {
        self.percent = percent
        self.resetsAt = resetsAt
    }

    /// True when the figure was read before this window last reset, so it no
    /// longer describes the window that is running now.
    public func hasReset(by date: Date) -> Bool {
        resetsAt.map { $0 <= date } ?? false
    }

    /// The figure to act on: nothing used yet once the window has reset.
    public func expectedPercent(at date: Date) -> Double {
        hasReset(by: date) ? 0 : percent
    }
}

/// The two numbers the app exists to show. Either can be absent: some plans
/// have no five-hour window at all.
public struct Usage: Codable, Sendable, Equatable {
    public var session: Window?
    public var weekly: Window?

    public init(session: Window? = nil, weekly: Window? = nil) {
        self.session = session
        self.weekly = weekly
    }
}

/// A Claude account that Claude Code has been signed in to on this Mac, with
/// the last figures seen for it. No login is kept: only what to show.
public struct Account: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var email: String
    public var organizationName: String
    public var plan: String
    /// Short name shown in the menu bar. The person can change it.
    public var label: String
    /// Index into the app's fixed colour list, so each account keeps its colour.
    public var colorIndex: Int
    public var usage: Usage?
    public var usageAt: Date?

    public init(
        id: String, email: String = "", organizationName: String = "", plan: String = "",
        label: String, colorIndex: Int = 0, usage: Usage? = nil, usageAt: Date? = nil
    ) {
        self.id = id
        self.email = email
        self.organizationName = organizationName
        self.plan = plan
        self.label = label
        self.colorIndex = colorIndex
        self.usage = usage
        self.usageAt = usageAt
    }

    /// Only `id` is required, so a list written by an older or newer version
    /// still loads. Give every new field a default here.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        email = try values.decodeIfPresent(String.self, forKey: .email) ?? ""
        organizationName = try values.decodeIfPresent(String.self, forKey: .organizationName) ?? ""
        plan = try values.decodeIfPresent(String.self, forKey: .plan) ?? ""
        label = try values.decodeIfPresent(String.self, forKey: .label) ?? "Account"
        colorIndex = try values.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
        usage = try values.decodeIfPresent(Usage.self, forKey: .usage)
        usageAt = try values.decodeIfPresent(Date.self, forKey: .usageAt)
    }
}

/// Everything the menu bar and the dropdown draw from.
public struct Snapshot: Sendable, Equatable {
    public var accounts: [Account] = []
    /// The account Claude Code was last seen using.
    public var activeID: String?
    /// False until the statusline script has reported once.
    public var isSetUp = true

    public var active: Account? { accounts.first { $0.id == activeID } }
    public init() {}
}
