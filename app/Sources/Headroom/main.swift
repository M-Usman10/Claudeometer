import AppKit
import ServiceManagement
import UserNotifications

// Headroom — Claude Code usage in the menu bar.
// One data source: a Claude Code statusline hook saves Claude Code's own 5h/7d numbers
// to ~/.claude/headroom-usage.json, and this app reads that file. No API, no token, no
// rate limits, no permission prompts. The hook is wired automatically on first launch.
// See Hook.swift.

// MARK: - CLI harnesses (verify with real output, VISION §0.5)

if CommandLine.arguments.contains("--install-hook") {
    switch HookInstaller.install() {
    case .enabled:   print("Live data enabled — Headroom reads your Claude Code usage from disk.")
    case .chained:   print("Live data enabled — your existing Claude Code status line was preserved.")
    case .alreadyOn: print("Already enabled — nothing to do.")
    case .failed(let why): FileHandle.standardError.write("headroom: \(why)\n".data(using: .utf8)!); exit(1)
    }
    exit(0)
}

if CommandLine.arguments.contains("--print") {
    guard let (usage, at) = HookUsage.read() else {
        FileHandle.standardError.write(
            "headroom: no usage data yet — make sure the hook is installed (--install-hook) and use Claude Code once.\n"
                .data(using: .utf8)!)
        exit(1)
    }
    print("captured: \(ISO8601DateFormatter().string(from: at))")
    print("parsed: session(5h)=\(usage.fiveHour.utilization)% week(7d)=\(usage.sevenDay.utilization)%")
    if let ctx = usage.contextUsed { print("parsed: context=\(ctx)%") }
    if let model = usage.modelName { print("parsed: model=\(model)") }
    if let cost = usage.sessionCost { print("parsed: cost=$\(String(format: "%.2f", cost))") }
    let d = Render.decide(usage)
    print("render: title=\"\(d.title)\" tone=\(d.tone.rawValue)")
    print("render: session=\"\(d.session.map { Render.line($0, windowDuration: Render.sessionWindowDuration) } ?? "— (window reset — open Claude Code)")\"")
    print("render: week=\"\(d.week.map { Render.line($0, windowDuration: Render.weekWindowDuration) } ?? "— (window reset — open Claude Code)")\"")
    if let ctx = d.context { print("render: context=\"\(Render.percent(ctx))\"") }
    if let model = d.modelName { print("render: model=\"\(model)\"") }
    if let cost = d.sessionCost { print("render: cost=\"\(Render.cost(cost))\"") }
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > i + 1 {
    let path = CommandLine.arguments[i + 1]
    _ = NSApplication.shared  // AppKit context for offscreen drawing
    guard let (usage, _) = HookUsage.read() else {
        FileHandle.standardError.write("headroom: no usage data yet — use Claude Code once, then retry.\n".data(using: .utf8)!)
        exit(1)
    }
    do {
        try Snapshot.write(usage: usage, to: path)
        print("wrote \(path) — session \(usage.fiveHour.utilization)% week \(usage.sevenDay.utilization)%")
        exit(0)
    } catch {
        FileHandle.standardError.write("headroom: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

// MARK: - Menu bar app

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let sessionMeter = MeterMenuView(label: "Session (5h)")
    private let weeklyMeter = MeterMenuView(label: "Week (7d)")
    private var timer: Timer?
    private var notifiedKeys: Set<String> = []
    private let compactTitle = true

    private static let titleFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize, weight: .regular)

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "CC —%"

        let menu = NSMenu()
        menu.delegate = self
        for meter in [sessionMeter, weeklyMeter] {
            let item = NSMenuItem()
            item.view = meter
            item.isEnabled = false
            menu.addItem(item)
        }
        menu.addItem(.separator())
        // Quit must target NSApp — terminate: lives on NSApplication, so pointing the
        // item at the delegate (which doesn't respond to it) leaves it auto-disabled.
        let quit = NSMenuItem(title: "Quit Headroom", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        statusItem.menu = menu

        // Launch at login is kept enabled by default (the toggle item was removed).
        // SMAppService only works from a real .app bundle (not a bare swift-build binary).
        if Bundle.main.bundleIdentifier != nil, SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }

        // Wire the statusline hook automatically — no dialog, no permission, non-destructive
        // (it backs up settings.json and chains any existing status line). If already wired,
        // just refresh the script from current code so app upgrades take effect.
        if HookInstaller.isWired() { HookInstaller.refreshScript() } else { HookInstaller.install() }

        refresh()
        // Ask once for permission to post threshold notifications. macOS remembers the choice.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        // The hook updates the file as you use Claude Code; a light poll keeps the menu bar
        // and the reset countdowns current. Reading a tiny local file — no network.
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        render(HookUsage.read())
    }

    private func render(_ reading: (usage: Usage, capturedAt: Date)?) {
        guard let (usage, _) = reading else {
            // No data captured yet — the hook writes the file the next time Claude Code
            // is active. Honest, not broken: tell the user what unlocks the number.
            setTitle("CC —%", color: nil)
            let note = "Open Claude Code to see your usage"
            sessionMeter.awaiting(note)
            weeklyMeter.awaiting(note)
            return
        }

        // One shared display decision (Render.decide). Rolled-over windows come back nil → "—".
        let d = Render.decide(usage, compact: compactTitle)
        if let five = d.session { sessionMeter.update(five, windowDuration: Render.sessionWindowDuration) } else { sessionMeter.awaiting("window reset — open Claude Code") }
        if let seven = d.week { weeklyMeter.update(seven, windowDuration: Render.weekWindowDuration) } else { weeklyMeter.awaiting("window reset — open Claude Code") }

        // Menu bar shows ONLY the live 5-hour session %; weekly lives in the dropdown.
        // Auto-refreshes via the 15s timer and on menu open (menuWillOpen).
        if let five = d.session {
            setTitle("CC \(Render.percent(five.utilization))", color: Tone(utilization: five.utilization).color)
        } else {
            setTitle("CC —%", color: nil)
        }

        checkNotifications(d)
    }

    private func checkNotifications(_ d: Render.Decision) {
        let prefs = Prefs.load()
        func check(meter: String, window: Usage.Window?, threshold: Double, windowLabel: String, windowDuration: String) {
            let key = "\(meter).\(Int(threshold))"
            guard let window else { notifiedKeys.remove(key); return }
            if window.utilization >= threshold {
                guard !notifiedKeys.contains(key) else { return }
                notifiedKeys.insert(key)
                let pct = Int(window.utilization.rounded())
                let timeNote = window.resetsAt.map { "Resets in \(Render.countdown(from: Date(), to: $0))." } ?? ""
                let lvl = threshold >= prefs.sessionCritAt && meter == "session" ? "critical"
                        : threshold >= prefs.weekCritAt    && meter == "week"    ? "critical"
                        : "warning"
                sendNotification(
                    id: key,
                    title: "\(windowLabel) at \(pct)% — \(lvl)",
                    body: "Your \(windowDuration) Claude Code window is \(pct)% full. \(timeNote)".trimmingCharacters(in: .whitespaces)
                )
            } else {
                notifiedKeys.remove(key)
            }
        }

        check(meter: "session", window: d.session, threshold: prefs.sessionWarnAt, windowLabel: "Session", windowDuration: "5-hour")
        check(meter: "session", window: d.session, threshold: prefs.sessionCritAt, windowLabel: "Session", windowDuration: "5-hour")
        check(meter: "week",    window: d.week,    threshold: prefs.weekWarnAt,    windowLabel: "Weekly",  windowDuration: "7-day")
        check(meter: "week",    window: d.week,    threshold: prefs.weekCritAt,    windowLabel: "Weekly",  windowDuration: "7-day")
    }

    private func sendNotification(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    /// Re-render countdowns and re-read the file the moment the menu opens.
    func menuWillOpen(_ menu: NSMenu) {
        refresh()
    }

    private func setTitle(_ title: String, color: NSColor?) {
        guard let button = statusItem.button else { return }
        var attributes: [NSAttributedString.Key: Any] = [.font: Self.titleFont]
        if let color { attributes[.foregroundColor] = color }
        button.attributedTitle = NSAttributedString(string: title, attributes: attributes)
    }

}

let app = NSApplication.shared
// .accessory = menu bar only, no Dock icon (LSUIElement once bundled).
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
