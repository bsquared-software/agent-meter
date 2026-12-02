import AppKit
import MeterCore
import ServiceManagement
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    enum Source {
        case live(Meter)
        /// Made-up accounts, for screenshots. Nothing is read or written.
        case demo
    }

    private let source: Source
    private var statusItem: NSStatusItem!
    private var snapshot = Snapshot()
    private var timer: Timer?

    /// The file is small and local, so looking often costs nothing and keeps
    /// the menu bar within a few seconds of Claude Code.
    private static let refreshSeconds: TimeInterval = 5
    /// One colour per account, assigned in order and kept for good.
    private static let accountColors: [NSColor] = [
        .systemGreen, .systemBlue, .systemOrange, .systemPurple, .systemPink, .systemTeal, .systemYellow, .systemIndigo,
    ]

    init(source: Source) {
        self.source = source
        if case .demo = source { snapshot = Demo.snapshot() }
    }

    private var meter: Meter? {
        if case .live(let meter) = source { return meter }
        return nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
            NSApp.terminate(nil)
            return
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refresh()
        guard meter != nil else { return }
        // Asked once, so the app can say when a limit is close.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    // MARK: - Refresh and render

    private func refresh() {
        if let meter {
            snapshot = meter.refresh()
            warnIfClose()
        }
        render()
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Warnings already given, so each is raised once per reset period.
    private var warned: Set<String> = []

    private func warnIfClose() {
        for warning in LimitWarning.due(for: snapshot) where warned.insert(warning.key).inserted {
            let reset = warning.resetsAt.map { " It resets \($0.formatted(.dateTime.weekday(.abbreviated).hour().minute()))." } ?? ""
            notify("\(warning.accountLabel) is at \(warning.percent)%", "Close to its \(warning.window) limit.\(reset)")
        }
    }

    private func color(for account: Account) -> NSColor {
        Self.accountColors[account.colorIndex % Self.accountColors.count]
    }

    /// The menu bar text. `plain` is the colour of ordinary text: nil in the
    /// menu bar itself, which picks its own for light and dark.
    private func title(plain: NSColor? = nil, muted: NSColor = .secondaryLabelColor) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small) + 1, weight: .medium)
        let title = NSMutableAttributedString()
        if let account = snapshot.active {
            title.append(NSAttributedString(string: "● ", attributes: [.font: font, .foregroundColor: color(for: account)]))
        }
        for segment in MenuTitle.segments(for: snapshot) {
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            switch segment.level {
            case .normal: if let plain { attributes[.foregroundColor] = plain }
            case .muted: attributes[.foregroundColor] = muted
            case .warning: attributes[.foregroundColor] = NSColor.systemOrange
            case .critical: attributes[.foregroundColor] = NSColor.systemRed
            }
            title.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        return title
    }

    private func render() {
        statusItem.button?.attributedTitle = title()
        statusItem.button?.toolTip = snapshot.active?.email
    }

    /// Draws the menu bar text to a PNG with a clear background, for the README.
    func renderTitle(to url: URL) -> Bool {
        let text = title(plain: .white, muted: NSColor(white: 1, alpha: 0.55))
        let size = text.size()
        let scale: CGFloat = 4
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width) * scale), pixelsHigh: Int(ceil(size.height) * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return false }
        bitmap.size = NSSize(width: ceil(size.width), height: ceil(size.height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { text.draw(at: .zero) }
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }

    // MARK: - Menu

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // 1. Who Claude Code is signed in as, and how fresh the figures are.
        var headerWidths: [CGFloat] = []
        if let account = snapshot.active {
            let title = account.email.isEmpty ? account.label : account.email
            let detail = [account.plan, Self.age(account.usageAt)].filter { !$0.isEmpty }.joined(separator: " · ")
            let item = info(title)
            if #available(macOS 14.4, *), !detail.isEmpty {
                item.subtitle = detail
                menu.addItem(item)
            } else {
                menu.addItem(item)
                if !detail.isEmpty { menu.addItem(caption(detail)) }
            }
            headerWidths = [Self.width(title, Self.menuFont), Self.width(detail, Self.captionFont)]
        } else {
            let item = info("No figures yet")
            let detail = snapshot.isSetUp ? "They appear when Claude Code is next used" : "Set up the statusline to start"
            if #available(macOS 14.4, *) { item.subtitle = detail }
            menu.addItem(item)
            headerWidths = [Self.width(detail, Self.menuFont)]
        }
        menu.addItem(.separator())

        // 2. Every account, as a table: name, then one right-aligned column
        // per window, with the last column on the menu's right edge.
        if !snapshot.accounts.isEmpty {
            let showSession = snapshot.accounts.contains { $0.usage?.session != nil }
            let resets = Dictionary(uniqueKeysWithValues: snapshot.accounts.map { ($0.id, Self.resetLine($0)) })
            let style = columnStyle(showSession: showSession, otherWidths: headerWidths + resets.values.map { Self.width($0, Self.captionFont) })
            let header = NSMutableAttributedString(
                string: "Accounts" + (showSession ? "\t5h" : "") + "\t7d",
                attributes: [.font: Self.captionFont, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]
            )
            menu.addItem(info(header))
            for account in snapshot.accounts {
                // The rows are for reading. They carry an action only so that
                // AppKit draws them at full strength instead of greyed out.
                let item = NSMenuItem(title: "", action: #selector(rowChosen), keyEquivalent: "")
                item.target = self
                item.state = account.id == snapshot.activeID ? .on : .off
                item.attributedTitle = accountRow(account, showSession: showSession, style: style)
                item.toolTip = rowToolTip(account)
                if #available(macOS 14.4, *) { item.subtitle = resets[account.id] }
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        // 3. Housekeeping.
        // No submenu and no shortcut glyph below: either one makes AppKit hold
        // back a column on the right of every row, which pushes the figures
        // off the menu's edge.
        if !snapshot.isSetUp { menu.addItem(action("Set Up…", #selector(setUp))) }
        if !snapshot.accounts.isEmpty { menu.addItem(action("Manage Accounts…", #selector(manageAccounts))) }
        let login = action("Open at Login", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Agent Meter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
    }

    private static let rowFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular)
    private static let captionFont = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
    private static let menuFont = NSFont.menuFont(ofSize: 0)
    /// Room for "100%" plus a gap.
    private static let columnWidth: CGFloat = 48
    private static let nameGap: CGFloat = 20

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// "updated 3 minutes ago". The figures arrive when Claude Code is in use,
    /// so their age is worth a glance.
    private static func age(_ date: Date?) -> String {
        guard let date else { return "" }
        if Date().timeIntervalSince(date) < 60 { return "updated just now" }
        return "updated " + RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
    }

    /// Tab stops that put the figures in the same place on every row, however
    /// long the names are. The menu is as wide as its widest line, so the last
    /// column is placed at that width and the figures sit on the right edge.
    private func columnStyle(showSession: Bool, otherWidths: [CGFloat]) -> NSParagraphStyle {
        let columns = showSession ? 2 : 1
        let names = snapshot.accounts.map { Self.width("● " + $0.label, Self.rowFont) } + [Self.width("Accounts", Self.captionFont)]
        let table = (names.max() ?? 0) + Self.nameGap + Self.columnWidth * CGFloat(columns)
        let edge = max(table, otherWidths.max() ?? 0, 200)
        let style = NSMutableParagraphStyle()
        style.tabStops = (0..<columns).map {
            NSTextTab(textAlignment: .right, location: edge - Self.columnWidth * CGFloat(columns - 1 - $0))
        }
        return style
    }

    private func accountRow(_ account: Account, showSession: Bool, style: NSParagraphStyle) -> NSAttributedString {
        let row = NSMutableAttributedString(string: "● ", attributes: [.font: Self.rowFont, .foregroundColor: color(for: account)])
        row.append(NSAttributedString(string: account.label, attributes: [.font: Self.rowFont]))
        for window in (showSession ? [account.usage?.session] : []) + [account.usage?.weekly] {
            // A figure read before the window last reset is shown as the
            // fresh window it now is, greyed because it is an expectation.
            let stale = window?.hasReset(by: Date()) ?? false
            let color: NSColor
            switch stale ? nil : window.map({ MenuTitle.level($0.percent) }) {
            case .critical: color = .systemRed
            case .warning: color = .systemOrange
            case .normal: color = .labelColor
            default: color = .tertiaryLabelColor
            }
            let text = window.map { MenuTitle.percentText($0.expectedPercent(at: Date())) } ?? "–"
            row.append(NSAttributedString(string: "\t" + text, attributes: [.font: Self.rowFont, .foregroundColor: color]))
        }
        row.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: row.length))
        return row
    }

    /// When each of the account's windows resets, as the row's quiet second
    /// line. A window that has already reset since the figures were read is
    /// left out: its next reset is not known yet.
    private static func resetLine(_ account: Account) -> String {
        guard let usage = account.usage else { return "No figures yet" }
        let parts = [("5h", usage.session), ("7d", usage.weekly)].compactMap { name, window -> String? in
            guard let window, !window.hasReset(by: Date()) else { return nil }
            return MenuTitle.resetText(window.resetsAt).map { "\(name) \($0)" }
        }
        return parts.isEmpty ? "Limits have reset" : parts.joined(separator: " · ")
    }

    /// The detail that would crowd the row: who it is, how old the figures
    /// are, the clock time of each reset, and the pace.
    private func rowToolTip(_ account: Account) -> String {
        var lines = [[account.email, account.plan].filter { !$0.isEmpty }.joined(separator: " · ")]
        if let at = account.usageAt {
            lines.append("Figures from \(RelativeDateTimeFormatter().localizedString(for: at, relativeTo: Date()))")
        }
        let clock = Date.FormatStyle().weekday(.abbreviated).hour().minute()
        let windows = [("5h", account.usage?.session, Pace.sessionLength), ("7d", account.usage?.weekly, Pace.weeklyLength)]
        for (name, window, length) in windows {
            guard let window, let resetsAt = window.resetsAt, resetsAt > Date() else { continue }
            lines.append("\(name) resets \(resetsAt.formatted(clock))")
            // Only the account in use is being drawn down, so only it has a pace.
            if account.id == snapshot.activeID, let at = account.usageAt,
               let full = Pace.fullAt(window, length: length, measuredAt: at), full > Date() {
                lines.append("At this rate, \(name) full by about \(full.formatted(clock))")
            }
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// A small, quiet line of supporting text.
    private func caption(_ text: String) -> NSMenuItem {
        info(NSAttributedString(string: text, attributes: [.font: Self.captionFont, .foregroundColor: NSColor.secondaryLabelColor]))
    }

    private func info(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func info(_ text: NSAttributedString) -> NSMenuItem {
        let item = info(text.string)
        item.attributedTitle = text
        return item
    }

    private func action(_ title: String, _ selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func rowChosen() {}

    /// The line Claude Code needs in its settings, pointing at the script inside this app.
    private var statuslineSetting: String {
        let script = Bundle.main.resourceURL?.appendingPathComponent("statusline.sh").path
            ?? "/Applications/Agent Meter.app/Contents/Resources/statusline.sh"
        return "\"statusLine\": {\"type\": \"command\", \"command\": \"bash '\(script)'\"}"
    }

    @objc private func setUp() {
        let alert = NSAlert()
        alert.messageText = "Set up Agent Meter"
        alert.informativeText = """
        Agent Meter shows the usage figures that Claude Code gives to its statusline. It never reads your login.

        1. Copy the setting below.
        2. Paste it into ~/.claude/settings.json, inside the outer braces.
        3. Send a message in Claude Code. The figures appear here within a few seconds.

        \(statuslineSetting)

        Already have a statusline? The README shows how to keep it.
        """
        alert.addButton(withTitle: "Copy Setting")
        alert.addButton(withTitle: "Close")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(statuslineSetting, forType: .string)
        }
    }

    /// One small dialog for the rare jobs: rename or reorder an account, or forget one.
    @objc private func manageAccounts() {
        guard !snapshot.accounts.isEmpty else { return }
        let form = ManageForm(accounts: snapshot.accounts) { [weak self] account in
            self?.color(for: account) ?? .labelColor
        }
        let alert = NSAlert()
        alert.messageText = "Manage Accounts"
        alert.informativeText = "Drag accounts into the order you want. Select one to rename it."
        alert.accessoryView = form.view
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Remove…").hasDestructiveAction = true
        alert.window.initialFirstResponder = form.name
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        guard let meter else { return }
        if response == .alertFirstButtonReturn {
            meter.setOrder(form.edits.map(\.id))
            let refused = form.edits.filter { !meter.rename($0.id, to: $0.label) }
            if let edit = refused.first {
                self.alert("\u{201C}\(edit.label)\u{201D} is already in use", "Two accounts can't share a name, because the menu bar shows only the name. That account's name was left as it was; everything else was saved.")
            }
        } else if response == .alertThirdButtonReturn, let id = form.selectedID {
            removeAccount(id)
        }
        refresh()
    }

    private func removeAccount(_ id: String) {
        guard let meter, let account = snapshot.accounts.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Remove \(account.label)?"
        alert.informativeText = "Agent Meter will forget this account and its figures. It comes back if Claude Code is signed in to it again."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        meter.remove(id)
    }

    @objc private func toggleLoginItem() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            alert("Couldn't change Open at Login", error.localizedDescription)
        }
    }

    private func alert(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
