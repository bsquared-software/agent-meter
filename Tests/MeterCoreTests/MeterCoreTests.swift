import XCTest
@testable import MeterCore

private func temporaryFolder() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-meter-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ text: String, to folder: URL, _ name: String = "reading") {
    try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
}

private func reading(at stamp: Int, email: String = "sam@northwind.example", session: String = "42", weekly: String = "61.4") -> String {
    """
    updated=\(stamp)
    session=\(session)
    session_reset=1800003600
    weekly=\(weekly)
    weekly_reset=1800500000
    email=\(email)
    account_uuid=acc-\(email)
    org_uuid=org-\(email)
    org_name=Sam's Organization = Northwind
    plan=Max

    """
}

// MARK: - The script's file

final class ReadingTests: XCTestCase {
    func testParsesEveryField() throws {
        let parsed = try XCTUnwrap(Reading.parse(reading(at: 1_800_000_000)))
        XCTAssertEqual(parsed.updated, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(parsed.session, Window(percent: 42, resetsAt: Date(timeIntervalSince1970: 1_800_003_600)))
        XCTAssertEqual(parsed.weekly?.percent, 61.4)
        XCTAssertEqual(parsed.email, "sam@northwind.example")
        XCTAssertEqual(parsed.organizationName, "Sam's Organization = Northwind", "only the first = splits a line")
        XCTAssertEqual(parsed.accountID, "acc-sam@northwind.example:org-sam@northwind.example")
    }

    func testAPlanWithoutASessionWindow() throws {
        let parsed = try XCTUnwrap(Reading.parse("updated=1800000000\nsession=\nsession_reset=\nweekly=7\nweekly_reset=\nemail=Sam@Example.com\n"))
        XCTAssertNil(parsed.session)
        XCTAssertEqual(parsed.weekly, Window(percent: 7))
        XCTAssertEqual(parsed.accountID, "sam@example.com", "without ids the email identifies the account")
    }

    func testRejectsWhatItCannotUse() {
        XCTAssertNil(Reading.parse(""))
        XCTAssertNil(Reading.parse("session=42\nweekly=10\n"), "no time")
        XCTAssertNil(Reading.parse("updated=1800000000\nsession=\nweekly=\n"), "no figures")
        XCTAssertNil(Reading.parse("updated=1800000000\nsession=nan\nweekly=abc\n"))
        XCTAssertEqual(Reading.parse("updated=1800000000\nweekly=5\n")?.accountID, "claude-code")
    }
}

// MARK: - The account list

final class MeterTests: XCTestCase {
    func testNothingUntilTheScriptHasReported() {
        let meter = Meter(directory: temporaryFolder())
        let snapshot = meter.refresh()
        XCTAssertFalse(snapshot.isSetUp)
        XCTAssertNil(snapshot.active)
        XCTAssertEqual(MenuTitle.text(for: snapshot), "Agent Meter")
    }

    func testAReadingBecomesTheActiveAccount() {
        let folder = temporaryFolder()
        let meter = Meter(directory: folder)
        write(reading(at: 1_800_000_000), to: folder)
        let snapshot = meter.refresh()
        XCTAssertTrue(snapshot.isSetUp)
        XCTAssertEqual(snapshot.active?.label, "northwind")
        XCTAssertEqual(snapshot.active?.plan, "Max")
        XCTAssertEqual(snapshot.active?.usage?.session?.percent, 42)
        XCTAssertEqual(snapshot.active?.usageAt, Date(timeIntervalSince1970: 1_800_000_000))
        // The script is told what to call this account.
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("account"), encoding: .utf8), "label=northwind\ncolor=0\n")
    }

    func testEachAccountKeepsItsOwnFiguresAndTheNewestIsActive() {
        let folder = temporaryFolder()
        let meter = Meter(directory: folder)
        write(reading(at: 1_800_000_000), to: folder)
        meter.refresh()
        write(reading(at: 1_800_000_060, email: "sam@gmail.com", session: "5", weekly: "90"), to: folder)
        let snapshot = meter.refresh()
        XCTAssertEqual(snapshot.accounts.map(\.label), ["northwind", "sam"])
        XCTAssertEqual(snapshot.accounts.map(\.colorIndex), [0, 1])
        XCTAssertEqual(snapshot.active?.label, "sam")
        XCTAssertEqual(snapshot.accounts[0].usage?.session?.percent, 42, "the first account's figures are left alone")
    }

    func testAnOlderOrRepeatedReadingChangesNothing() {
        let folder = temporaryFolder()
        let meter = Meter(directory: folder)
        write(reading(at: 1_800_000_060), to: folder)
        meter.refresh()
        write(reading(at: 1_800_000_000, session: "99"), to: folder)
        XCTAssertEqual(meter.refresh().active?.usage?.session?.percent, 42)
    }

    func testAWindowLeftOutKeepsItsLastFigure() {
        let folder = temporaryFolder()
        let meter = Meter(directory: folder)
        write(reading(at: 1_800_000_000), to: folder)
        meter.refresh()
        write(reading(at: 1_800_010_000, session: "", weekly: "70"), to: folder)
        let usage = meter.refresh().active?.usage
        XCTAssertEqual(usage?.weekly?.percent, 70)
        let session = usage?.session
        XCTAssertEqual(session?.percent, 42)
        // Its reset time has passed, so it is shown as the fresh window it now is.
        XCTAssertEqual(session?.expectedPercent(at: Date(timeIntervalSince1970: 1_800_010_000)), 0)
    }

    func testTheListSurvivesARestart() {
        let folder = temporaryFolder()
        var meter = Meter(directory: folder)
        write(reading(at: 1_800_000_000), to: folder)
        meter.refresh()
        XCTAssertTrue(meter.rename(meter.snapshot().accounts[0].id, to: "  Work "))
        meter = Meter(directory: folder)
        let snapshot = meter.snapshot()
        XCTAssertTrue(snapshot.isSetUp)
        XCTAssertEqual(snapshot.active?.label, "Work")
        XCTAssertEqual(snapshot.active?.usage?.weekly?.percent, 61.4)
    }

    func testNamesAreUniqueOrderIsKeptAndRemovalForgets() throws {
        let folder = temporaryFolder()
        let meter = Meter(directory: folder)
        write(reading(at: 1_800_000_000, email: "sam@gmail.com"), to: folder)
        meter.refresh()
        write(reading(at: 1_800_000_001, email: "sam@outlook.com"), to: folder)
        var snapshot = meter.refresh()
        XCTAssertEqual(snapshot.accounts.map(\.label), ["sam", "sam 2"], "a default name already in use gets a number")
        let (first, second) = (snapshot.accounts[0].id, snapshot.accounts[1].id)
        XCTAssertFalse(meter.rename(second, to: "SAM"))
        XCTAssertTrue(meter.rename(second, to: "sam 2"), "an account may keep its own name")
        meter.setOrder([second, "gone"])
        XCTAssertEqual(meter.snapshot().accounts.map(\.id), [second, first])
        meter.remove(second)
        snapshot = meter.snapshot()
        XCTAssertEqual(snapshot.accounts.map(\.id), [first])
        XCTAssertNil(snapshot.active)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("account").path))
    }

    func testANameCannotAddALineToTheFileTheScriptReads() {
        XCTAssertEqual(Meter.oneLine("Wo\nrk\u{7}"), "Work")
    }
}

// MARK: - Menu bar text

final class MenuTitleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(_ usage: Usage?) -> Snapshot {
        var snapshot = Snapshot()
        snapshot.accounts = [Account(id: "a", label: "Work", usage: usage)]
        snapshot.activeID = "a"
        return snapshot
    }

    func testEveryFigureIsTheSameWidth() {
        for percent in [0.0, 7, 42, 100] {
            XCTAssertEqual(MenuTitle.figure(Window(percent: percent), now: now).text.count, 4)
        }
        XCTAssertEqual(MenuTitle.figure(nil).text.count, 4)
    }

    func testLayoutAndLevels() {
        let both = snapshot(Usage(session: Window(percent: 42), weekly: Window(percent: 96)))
        XCTAssertEqual(MenuTitle.text(for: both, now: now), "Work  5h \u{2007}42%  7d \u{2007}96%")
        XCTAssertEqual(MenuTitle.segments(for: both, now: now).last?.level, .critical)
        XCTAssertEqual(MenuTitle.level(79.4), .normal)
        XCTAssertEqual(MenuTitle.level(79.5), .warning, "coloured by the figure as displayed")
        // A plan with no five-hour window leaves it out.
        XCTAssertEqual(MenuTitle.text(for: snapshot(Usage(weekly: Window(percent: 7))), now: now), "Work  7d \u{2007}\u{2007}7%")
    }

    func testAtALimitItCountsDownAndAfterTheResetItShowsAFreshWindow() {
        let full = snapshot(Usage(session: Window(percent: 100, resetsAt: now.addingTimeInterval(125 * 60)), weekly: Window(percent: 20)))
        XCTAssertTrue(MenuTitle.text(for: full, now: now).hasSuffix("  resets 2h 05m"))
        let later = now.addingTimeInterval(126 * 60)
        XCTAssertEqual(MenuTitle.text(for: full, now: later), "Work  5h \u{2007}\u{2007}0%  7d \u{2007}20%")
        XCTAssertEqual(MenuTitle.segments(for: full, now: later)[2].level, .muted, "an expectation, not a reading")
    }

    func testResetText() {
        XCTAssertEqual(MenuTitle.resetText(now.addingTimeInterval(3 * 86400 + 4 * 3600 + 60), now: now), "resets in 3d 4h")
        XCTAssertEqual(MenuTitle.resetText(now.addingTimeInterval(12 * 60), now: now), "resets in 12m")
        XCTAssertEqual(MenuTitle.resetText(now.addingTimeInterval(-5), now: now), "resets soon")
        XCTAssertNil(MenuTitle.resetText(nil, now: now))
    }
}

// MARK: - Warnings and pace

final class WarningAndPaceTests: XCTestCase {
    func testWarnsOncePerWindowBetweenNinetyAndFull() {
        let reset = Date(timeIntervalSince1970: 1_800_000_000)
        var snapshot = Snapshot()
        let read = reset.addingTimeInterval(-3600)
        snapshot.accounts = [Account(id: "a", label: "Work", usage: Usage(session: Window(percent: 91, resetsAt: reset), weekly: Window(percent: 100, resetsAt: reset)), usageAt: read)]
        snapshot.activeID = "a"
        let due = LimitWarning.due(for: snapshot, now: read)
        XCTAssertEqual(due.map(\.window), ["session"], "a full window speaks for itself")
        XCTAssertEqual(due.first?.percent, 91)
        XCTAssertEqual(due.first?.key, LimitWarning.due(for: snapshot, now: read.addingTimeInterval(60)).first?.key, "stable, so it is raised once")
        // Old figures say nothing about now: not after a quiet spell, and not after the reset.
        XCTAssertTrue(LimitWarning.due(for: snapshot, now: read.addingTimeInterval(11 * 60)).isEmpty)
        snapshot.accounts[0].usageAt = reset.addingTimeInterval(10)
        XCTAssertTrue(LimitWarning.due(for: snapshot, now: reset.addingTimeInterval(20)).isEmpty)
        snapshot.accounts[0].usageAt = read
        snapshot.accounts[0].usage?.session?.percent = 89
        XCTAssertTrue(LimitWarning.due(for: snapshot, now: read).isEmpty)
    }

    func testPaceForecastsWhenAWindowFillsBeforeItResets() {
        let reset = Date(timeIntervalSince1970: 1_800_000_000)
        let start = reset.addingTimeInterval(-Pace.sessionLength)
        func full(_ percent: Double, after hours: Double) -> Date? {
            Pace.fullAt(Window(percent: percent, resetsAt: reset), length: Pace.sessionLength, measuredAt: start.addingTimeInterval(hours * 3600))
        }
        XCTAssertEqual(full(50, after: 2), start.addingTimeInterval(4 * 3600), "half used in two hours: full after four")
        XCTAssertNil(full(30, after: 2), "resets first")
        XCTAssertNil(full(50, after: 0.25), "too early to say")
        XCTAssertNil(full(100, after: 2))
        XCTAssertNil(Pace.fullAt(Window(percent: 50), length: Pace.sessionLength, measuredAt: start))
    }
}

// MARK: - The statusline script, run for real

final class StatuslineScriptTests: XCTestCase {
    private let script = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/statusline.sh")

    /// Runs the script with a made-up home folder, so nothing of the person's is read or written.
    private func run(_ input: String, home: URL, arguments: [String] = []) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path] + arguments
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "AGENT_METER_DIR": home.appendingPathComponent("meter").path]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = Pipe()
        try process.run()
        stdin.fileHandleForWriting.write(Data(input.utf8))
        stdin.fileHandleForWriting.closeFile()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // Without the colour codes.
        return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
    }

    private let input = """
    {"model":{"id":"x","display_name":"Opus"},"workspace":{"current_dir":"/tmp/project"},
     "context_window":{"context_window_size":200000,"current_usage":{"input_tokens":1000,"cache_creation_input_tokens":20000,"cache_read_input_tokens":39000}},
     "rate_limits":{"five_hour":{"used_percentage":42.4,"resets_at":4102444800},"seven_day":{"used_percentage":96,"resets_at":4102444800}}}
    """

    func testRecordsTheFiguresAndTheAccountAndTheAppReadsThem() throws {
        let home = temporaryFolder()
        write(#"{"numStartups":3,"oauthAccount":{"accountUuid":"acc-1","ccOnboardingFlags":{},"emailAddress":"sam@northwind.example","organizationUuid":"org-1","organizationName":"Northwind","planDisplayName":"Max"},"projects":{}}"#, to: home, ".claude.json")
        let shown = try run(input, home: home)
        XCTAssertTrue(shown.hasPrefix("project   Opus   ctx ━━────── 30%"), shown)
        XCTAssertTrue(shown.contains("5h ━━━───── 42%"), shown)
        XCTAssertTrue(shown.contains("7d ━━━━━━━━ 96%"), shown)

        let meter = Meter(directory: home.appendingPathComponent("meter"))
        let snapshot = meter.refresh()
        XCTAssertEqual(snapshot.active?.id, "acc-1:org-1")
        XCTAssertEqual(snapshot.active?.email, "sam@northwind.example")
        XCTAssertEqual(snapshot.active?.organizationName, "Northwind")
        XCTAssertEqual(snapshot.active?.plan, "Max")
        XCTAssertEqual(snapshot.active?.usage?.session, Window(percent: 42.4, resetsAt: Date(timeIntervalSince1970: 4_102_444_800)))
        XCTAssertEqual(snapshot.active?.usage?.weekly?.percent, 96)

        // Now the app has named the account, the script shows it.
        XCTAssertTrue(try run(input, home: home).contains("● northwind"))
    }

    func testRecordOnlyPrintsNothing() throws {
        let home = temporaryFolder()
        XCTAssertEqual(try run(input, home: home, arguments: ["--record-only"]), "")
        XCTAssertNotNil(Meter(directory: home.appendingPathComponent("meter")).refresh().active, "no config file: still recorded, as one unnamed account")
    }

    func testWithoutLimitsNothingIsRecorded() throws {
        let home = temporaryFolder()
        let shown = try run(#"{"model":{"display_name":"Opus"},"workspace":{"current_dir":"/tmp/project"}}"#, home: home)
        XCTAssertEqual(shown, "project   Opus")
        XCTAssertFalse(FileManager.default.fileExists(atPath: home.appendingPathComponent("meter/reading").path))
    }
}
