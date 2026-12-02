import Foundation
import MeterCore

/// Made-up accounts for screenshots and for trying the app before setting it up.
enum Demo {
    static func snapshot(now: Date = Date()) -> Snapshot {
        func window(_ percent: Double, hours: Double) -> Window {
            Window(percent: percent, resetsAt: now.addingTimeInterval(hours * 3600))
        }
        var snapshot = Snapshot()
        snapshot.accounts = [
            Account(id: "work", email: "sam@northwind.example", organizationName: "Northwind", plan: "Max", label: "Work", colorIndex: 0,
                    usage: Usage(session: window(42, hours: 2.1), weekly: window(61, hours: 57)), usageAt: now.addingTimeInterval(-40)),
            Account(id: "personal", email: "sam@example.com", organizationName: "", plan: "Pro", label: "Personal", colorIndex: 1,
                    usage: Usage(session: window(8, hours: 4.4), weekly: window(92, hours: 19)), usageAt: now.addingTimeInterval(-5400)),
            Account(id: "studio", email: "sam@studio.example", organizationName: "Studio", plan: "Max", label: "Studio", colorIndex: 2,
                    usage: Usage(session: window(100, hours: 0.6), weekly: window(34, hours: 110)), usageAt: now.addingTimeInterval(-9000)),
        ]
        snapshot.activeID = "work"
        return snapshot
    }
}
