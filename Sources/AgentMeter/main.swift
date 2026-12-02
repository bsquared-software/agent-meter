import AppKit
import MeterCore
import ServiceManagement

let arguments = CommandLine.arguments

// `--open-at-login on|off`: the same setting as the menu item.
if let flag = arguments.firstIndex(of: "--open-at-login"), arguments.indices.contains(flag + 1) {
    do {
        if arguments[flag + 1] == "on" { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        print("Open at Login: \(SMAppService.mainApp.status == .enabled ? "on" : "off")")
        exit(0)
    } catch {
        print("Couldn't change Open at Login: \(error.localizedDescription)")
        exit(1)
    }
}

// `--print`: what the menu bar shows, as text. Safe to paste into a bug report.
if arguments.contains("--print") {
    let snapshot = Meter().refresh()
    print(MenuTitle.text(for: snapshot))
    for account in snapshot.accounts {
        print("\(account.id == snapshot.activeID ? "*" : " ") \(account.label)  \(account.email)  \(account.plan)")
    }
    if !snapshot.isSetUp { print("! No figures yet. Set up the statusline: see the README.") }
    exit(0)
}

// Top-level code in main.swift runs on the main thread.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    // `--demo`: made-up accounts, for screenshots. Reads and writes nothing.
    let delegate = AppDelegate(source: arguments.contains("--demo") ? .demo : .live(Meter()))
    if let flag = arguments.firstIndex(of: "--render-menu-bar"), arguments.indices.contains(flag + 1) {
        // Draws the menu bar text to a PNG without putting anything on screen.
        exit(delegate.renderTitle(to: URL(fileURLWithPath: arguments[flag + 1])) ? 0 : 1)
    }
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
