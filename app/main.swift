import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement

// MARK: - Idle-sleep prevention (same mechanism as caffeinate / KeepingYouAwake)

final class AwakeController {
    private var systemAssertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private(set) var endDate: Date?
    var onExpire: (() -> Void)?

    var isActive: Bool { systemAssertion != 0 }
    var neverSleeps: Bool { isActive && endDate == nil }

    /// Keeps the Mac awake until `until`, or with no end when it's nil.
    func start(until end: Date?) {
        if !isActive {
            let reason = "Zzz: keep awake" as CFString
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &systemAssertion)
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &displayAssertion)
        }
        timer?.invalidate()
        timer = nil
        endDate = end
        guard let end else { return }
        // App Nap can hold a timer back for minutes in a windowless app, which would leave
        // the countdown stuck at 0m. This opts out of App Nap without blocking sleep.
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Zzz: Sleep After timer")
        }
        let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.expireIfDue() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Adds hours to a running timer, or starts one from now.
    func extend(hours: Int) {
        let base = endDate.map { max($0, Date()) } ?? Date()
        start(until: base.addingTimeInterval(TimeInterval(hours * 3600)))
    }

    /// Timers don't advance while the Mac sleeps, so the end date is also checked on wake
    /// and on every refresh.
    func expireIfDue() {
        guard let end = endDate, end <= Date() else { return }
        stop()
        onExpire?()
    }

    func stop() {
        if systemAssertion != 0 { IOPMAssertionRelease(systemAssertion); systemAssertion = 0 }
        if displayAssertion != 0 { IOPMAssertionRelease(displayAssertion); displayAssertion = 0 }
        timer?.invalidate()
        timer = nil
        endDate = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }
}

// MARK: - Lid helper (root daemon that runs pmset, approved once in Login Items)

enum LidHelper {
    static let service = SMAppService.daemon(plistName: "\(HelperID.helper).plist")

    static var isEnabled: Bool { service.status == .enabled }
    static var needsApproval: Bool { service.status == .requiresApproval }

    /// Registers the helper from a signed build in /Applications. An ad-hoc build's helper
    /// can't check who calls it, and a build in build/ would leave launchd pointing at a
    /// bundle that `make clean` deletes. Returns a line for the log when it registers.
    static func registerIfPossible() -> String? {
        guard !isEnabled, !needsApproval,
              codeSigningTeamID() != nil,
              Bundle.main.bundlePath.hasPrefix("/Applications/")
        else { return nil }
        do {
            try service.register()
            return "Lid helper registered"
        } catch {
            // register() reports approval as an error, but the status says what happened.
            if needsApproval { return "Lid helper added · waiting for approval in Login Items" }
            return "Lid helper could not register: \(error.localizedDescription)"
        }
    }

    static func setSleepDisabled(_ disabled: Bool) -> Bool {
        guard isEnabled, let teamID = codeSigningTeamID() else { return false }
        let connection = NSXPCConnection(machServiceName: HelperID.helper, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: LidHelperProtocol.self)
        connection.setCodeSigningRequirement(HelperID.requirement(identifier: HelperID.helper, teamID: teamID))
        connection.resume()
        defer { connection.invalidate() }
        var ok = false
        let proxy = connection.synchronousRemoteObjectProxyWithErrorHandler { _ in } as? LidHelperProtocol
        proxy?.setSleepDisabled(disabled) { ok = $0 }
        return ok
    }
}

// MARK: - System sleep settings via pmset

enum PowerSettings {
    // IOPMAssertions cannot stop clamshell sleep; only the SleepDisabled flag can,
    // so lid behaviour is read and written through pmset.
    struct Snapshot {
        var sleepDisabled = false
        var idleSleepMinutes = 0  // 0 = never
        var canSetWithoutPassword = false
    }

    static func read() -> Snapshot {
        var snap = Snapshot()
        for line in run("/usr/bin/pmset", ["-g"]).output.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            if parts[0] == "SleepDisabled" { snap.sleepDisabled = parts[1] == "1" }
            if parts[0] == "sleep" { snap.idleSleepMinutes = Int(parts[1]) ?? 0 }
        }
        snap.canSetWithoutPassword = canSetWithoutPassword
        return snap
    }

    /// True when the lid helper or a sudoers rule lets us change the flag without prompting.
    static var canSetWithoutPassword: Bool {
        LidHelper.isEnabled
            || run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"], dryRun: true).status == 0
    }

    /// `prompt: false` is used when the lid may be closed, where a password dialog would just hang.
    @discardableResult
    static func setSleepDisabled(_ disabled: Bool, prompt: Bool = true) -> Bool {
        if LidHelper.setSleepDisabled(disabled) { return true }
        // Without the helper, fall back to a sudoers rule (`make sudoers`), then a password.
        let value = disabled ? "1" : "0"
        if run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", value]).status == 0 {
            return true
        }
        guard prompt else { return false }
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"/usr/bin/pmset -a disablesleep \(value)\" with administrator privileges")?
            .executeAndReturnError(&error)
        return error == nil
    }

    static func sleepNow() {
        _ = run("/usr/bin/pmset", ["sleepnow"])
    }

    private static func run(_ path: String, _ args: [String], dryRun: Bool = false) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        // `sudo -l <cmd>` checks permission without running the command.
        p.arguments = dryRun ? [args[0], "-l"] + args.dropFirst() : args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

// MARK: - Temperature (private IOHID sensor API; no public API exposes °C on Apple Silicon)

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: AnyObject, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: AnyObject) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: AnyObject, _ key: CFString) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: AnyObject, _ type: Int64, _ a: Int32, _ b: Int64) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: AnyObject, _ field: Int32) -> Double

final class Thermometer {
    struct Reading {
        var soc: Double?
        var battery: Double?
        var state: ProcessInfo.ThermalState

        // Thresholds where a Mac shut in a bag is worth worrying about.
        var isHot: Bool {
            state.rawValue >= ProcessInfo.ThermalState.serious.rawValue
                || (soc ?? 0) >= 85 || (battery ?? 0) >= 40
        }
    }

    private static let temperatureEvent: Int64 = 15
    private let client: AnyObject?

    init() {
        client = IOHIDEventSystemClientCreate(kCFAllocatorDefault)?.takeRetainedValue()
        if let client {
            // Apple vendor page 0xff00, usage 5 = temperature sensors.
            _ = IOHIDEventSystemClientSetMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        }
    }

    func read() -> Reading {
        var reading = Reading(soc: nil, battery: nil, state: ProcessInfo.processInfo.thermalState)
        guard let client,
              let services = IOHIDEventSystemClientCopyServices(client)?.takeRetainedValue() as? [AnyObject]
        else { return reading }
        for service in services {
            guard let name = IOHIDServiceClientCopyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  let event = IOHIDServiceClientCopyEvent(service, Self.temperatureEvent, 0, 0)?.takeRetainedValue()
            else { continue }
            let value = IOHIDEventGetFloatValue(event, Int32(Self.temperatureEvent << 16))
            guard value > 0, value < 150 else { continue }
            // "tdie" sensors sit on the SoC die; the hottest one is what throttles.
            if name.contains("tdie") { reading.soc = max(reading.soc ?? 0, value) }
            if name.contains("battery") { reading.battery = max(reading.battery ?? 0, value) }
        }
        return reading
    }
}

// MARK: - Battery

enum Battery {
    struct Reading {
        var percent: Int
        var onBattery: Bool
    }

    static func read() -> Reading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int,
                  let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let state = desc[kIOPSPowerSourceStateKey] as? String
            return Reading(percent: current * 100 / max, onBattery: state == kIOPSBatteryPowerValue)
        }
        return nil
    }
}

// MARK: - Event log

enum EventLog {
    static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Zzz")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("zzz.log")
    }()

    private static let maxBytes = 1_000_000
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func write(_ message: String) {
        let line = "\(formatter.string(from: Date()))  \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            if size > maxBytes { trim() }
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    // Keep the newest half so the file never grows without bound.
    private static func trim() {
        guard let data = try? Data(contentsOf: url) else { return }
        try? data.suffix(maxBytes / 2).write(to: url)
    }
}

// MARK: - Lid state

enum Lid {
    static func isClosed() -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? Bool
    }
}

// MARK: - Status header (custom view: macOS greys out disabled items and hides item images)

final class StatusHeaderView: NSView {
    // Where macOS starts menu item titles, measured from a screenshot of this macOS's menus;
    // the big icon hangs in the checkmark gutter so the text lines up with the items below.
    static let titleInset: CGFloat = 30

    var onClick: (() -> Void)?
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private var symbolName = ""

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 44))
        icon.symbolConfiguration = .init(pointSize: 17, weight: .semibold)
        icon.imageAlignment = .alignCenter
        title.font = .menuFont(ofSize: 0).bold
        title.textColor = .labelColor
        subtitle.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitle.textColor = .secondaryLabelColor

        for view in [icon, title, subtitle] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: leadingAnchor, constant: Self.titleInset / 2 + 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 24),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.titleInset),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            title.bottomAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            subtitle.topAnchor.constraint(equalTo: centerYAnchor, constant: 2),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseUp(with event: NSEvent) {
        enclosingMenuItem?.menu?.cancelTracking()
        onClick?()
    }

    // Assign only on change: re-setting views every tick makes an open menu flicker.
    func update(title: String, subtitle: String, symbol: String, color: NSColor,
                titleColor: NSColor, subtitleColor: NSColor) {
        if self.title.stringValue != title { self.title.stringValue = title }
        if self.title.textColor != titleColor { self.title.textColor = titleColor }
        if self.subtitle.stringValue != subtitle { self.subtitle.stringValue = subtitle }
        if self.subtitle.textColor != subtitleColor { self.subtitle.textColor = subtitleColor }
        if symbolName != symbol {
            symbolName = symbol
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        if icon.contentTintColor != color { icon.contentTintColor = color }
    }
}

// MARK: - Menu bar UI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let awake = AwakeController()
    private let thermometer = Thermometer()
    private let menu = NSMenu()
    private var settings = PowerSettings.Snapshot()
    private var temps = Thermometer.Reading(soc: nil, battery: nil, state: .nominal)
    private var battery: Battery.Reading?
    private var lowBatteryHandled = false
    private var lidClosed: Bool?
    private var wasHot = false
    private var hasReadSystem = false
    private var tickTimer: Timer?

    // Enabled (with an action) so macOS draws it at full contrast instead of greyed out.
    private let header = StatusHeaderView()
    private let lidItem = NSMenuItem(title: "Stay Awake When Lid Closed", action: #selector(toggleLid), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let lowBatteryItem = NSMenuItem(title: "Sleep at 10% Battery", action: #selector(toggleLowBattery), keyEquivalent: "")
    private let logItem = NSMenuItem(title: "Show Log…", action: #selector(openLog), keyEquivalent: "l")
    private let resetItem = NSMenuItem(title: "Reset", action: #selector(resetTimer), keyEquivalent: "")
    private var hourItems: [NSMenuItem] = []

    private static let lowBatteryKey = "sleepAtLowBattery"
    private static let launchAtLoginOfferedKey = "launchAtLoginOffered"
    private static let helperDeclinedKey = "lidHelperDeclined"
    private static let lowBatteryPercent = 10

    // Hours add to a running timer rather than toggle, so a long job can be extended
    // without starting over. Only Reset turns the timer off.
    private let hourOptions: [(String, Int, String)] = [
        ("+1 Hour", 1, "clock"),
        ("+2 Hours", 2, "clock"),
        ("+4 Hours", 4, "clock"),
        ("Never", 0, "infinity"),
    ]

    private enum Mode { case normal, timed, neverSleep, lidAwake }
    private enum Severity { case none, warn, alert }

    // Never Sleep or lid-closed awake alone is a warning; both together, or running hot
    // while the Mac cannot sleep, is an alert.
    private var severity: Severity {
        switch mode {
        case .normal: return .none
        // A timer that will end lid-closed awake still leaves a closed Mac running until
        // then, so it warns like lid-closed awake does.
        case .timed: return settings.sleepDisabled ? (temps.isHot ? .alert : .warn) : .none
        case .neverSleep: return temps.isHot ? .alert : .warn
        case .lidAwake: return temps.isHot || awake.neverSleeps ? .alert : .warn
        }
    }

    private var mode: Mode {
        if settings.sleepDisabled {
            // A timer can only end lid-awake mode if it may change pmset without a prompt.
            return awake.endDate != nil && settings.canSetWithoutPassword ? .timed : .lidAwake
        }
        if awake.endDate != nil { return .timed }
        return awake.isActive ? .neverSleep : .normal
    }

    private var sleepAtLowBattery: Bool {
        get { UserDefaults.standard.bool(forKey: Self.lowBatteryKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.lowBatteryKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.lowBatteryKey: true])
        awake.onExpire = { [weak self] in self?.timerExpired() }

        for item in [lidItem, loginItem, lowBatteryItem, logItem, resetItem] { item.target = self }
        header.onClick = { [weak self] in self?.openLog() }
        let headerItem = NSMenuItem()
        headerItem.view = header
        lidItem.image = symbol("laptopcomputer")
        loginItem.image = symbol("power")
        lowBatteryItem.image = symbol("battery.25percent")
        logItem.image = symbol("doc.text")
        resetItem.image = symbol("arrow.counterclockwise")

        menu.delegate = self
        menu.autoenablesItems = false
        menu.addItem(headerItem)
        menu.addItem(.separator())
        menu.addItem(sectionHeader("Sleep After"))
        menu.addItem(resetItem)
        for (i, option) in hourOptions.enumerated() {
            let item = NSMenuItem(title: option.0, action: #selector(selectHours(_:)), keyEquivalent: "")
            item.tag = i
            item.target = self
            item.image = symbol(option.2)
            hourItems.append(item)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(sectionHeader("Settings"))
        menu.addItem(lidItem)
        menu.addItem(loginItem)
        menu.addItem(lowBatteryItem)
        menu.addItem(.separator())
        menu.addItem(logItem)
        let quit = NSMenuItem(title: "Quit Zzz", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        quit.image = symbol("xmark.circle")
        menu.addItem(quit)

        statusItem.menu = menu

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log("Mac going to sleep")
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log("Mac woke up")
            self?.refresh(readSystem: true)
        }

        refresh(readSystem: true)
        lidClosed = Lid.isClosed()
        log("Zzz started · \(modeDescription) · lid-closed awake \(settings.sleepDisabled ? "on" : "off")")
        enableLaunchAtLoginOnce()

        // pmset, temperature and battery all change outside the app, so poll.
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.refresh(readSystem: true)
        }
        // The lid is polled faster so open/close lands in the log at the right moment.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.checkLid()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        awake.stop()
        log("Zzz quit")
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh(readSystem: true)
        // Menus run the event-tracking run loop mode, so the countdown timer must be added there.
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        tickTimer = t
    }

    func menuDidClose(_ menu: NSMenu) {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    // MARK: Actions

    @objc private func selectHours(_ sender: NSMenuItem) {
        let option = hourOptions[sender.tag]
        if option.1 == 0 {
            guard !awake.neverSleeps else { return }
            awake.start(until: nil)
            log("Sleep After set to Never")
        } else {
            awake.extend(hours: option.1)
            log("Sleep After \(option.0) · sleep after \(shortRemaining(awake.endDate?.timeIntervalSinceNow ?? 0))")
        }
        refresh()
    }

    // Reset stays enabled even with nothing to reset, because macOS hides the image of a
    // disabled item and the icon should always show.
    @objc private func resetTimer() {
        guard awake.isActive else { return }
        awake.stop()
        log("Sleep After reset · back to normal sleep")
        refresh()
    }

    /// A menu bar app is only useful if it's running, so the first launch from /Applications
    /// turns on Launch at Login. It only happens once, so turning it off sticks.
    private func enableLaunchAtLoginOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.launchAtLoginOfferedKey),
              Bundle.main.bundlePath.hasPrefix("/Applications/")
        else { return }
        defaults.set(true, forKey: Self.launchAtLoginOfferedKey)
        do {
            try SMAppService.mainApp.register()
            log("Launch at Login turned on")
        } catch {
            log("Launch at Login could not be turned on: \(error.localizedDescription)")
        }
        refresh()
    }

    /// The helper is registered the first time it's needed, so a fresh install doesn't
    /// raise a Login Items notification for a feature the user may never use. Returns false
    /// when the user went to approve it, so the change waits until they come back.
    private func prepareLidHelper() -> Bool {
        if let message = LidHelper.registerIfPossible() { log(message) }
        guard LidHelper.needsApproval, !UserDefaults.standard.bool(forKey: Self.helperDeclinedKey) else { return true }
        let alert = NSAlert()
        alert.messageText = "Change lid-closed sleep without a password?"
        alert.informativeText = "Allow Zzz in Login Items & Extensions. You only need to do this once, and timers can then end lid-closed awake while the lid is shut."
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Use Password")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
            log("Opened Login Items to approve the lid helper")
            return false
        }
        UserDefaults.standard.set(true, forKey: Self.helperDeclinedKey)
        log("Lid helper declined · using the password prompt")
        return true
    }

    @objc private func toggleLid() {
        guard prepareLidHelper() else { return }
        let want = !settings.sleepDisabled
        if PowerSettings.setSleepDisabled(want) {
            log("Stay Awake When Lid Closed turned \(want ? "on" : "off")")
        } else {
            NSSound.beep()
            log("Stay Awake When Lid Closed: change failed or cancelled")
        }
        refresh(readSystem: true)
    }

    @objc private func toggleLowBattery() {
        sleepAtLowBattery.toggle()
        log("Sleep at 10% Battery turned \(sleepAtLowBattery ? "on" : "off")")
        refresh()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSSound.beep()
        }
        refresh()
    }

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: EventLog.url.path) { log("Log created") }
        NSWorkspace.shared.open(EventLog.url)
    }

    private func timerExpired() {
        log("Timer expired · back to normal sleep")
        // "Sleep after N hours" should hold with the lid closed too, so lift the
        // lid override when the timer ends. Only possible without a password prompt.
        if settings.sleepDisabled {
            let ok = PowerSettings.setSleepDisabled(false, prompt: false)
            log(ok ? "Stay Awake When Lid Closed turned off by timer"
                   : "Could not turn off lid-closed awake without a password (run make sudoers)")
        }
        refresh(readSystem: true)
    }

    private func checkLid() {
        guard let closed = Lid.isClosed(), closed != lidClosed else { return }
        lidClosed = closed
        temps = thermometer.read()
        battery = Battery.read()
        log("Lid \(closed ? "closed" : "opened") · \(modeDescription)")
    }

    private func checkLowBattery() {
        guard let battery, battery.onBattery, battery.percent <= Self.lowBatteryPercent else {
            lowBatteryHandled = false
            return
        }
        // Only undo what Zzz is doing: in normal mode macOS already manages sleep,
        // and forcing sleep on someone actively working would be hostile.
        guard sleepAtLowBattery, !lowBatteryHandled, mode != .normal else { return }
        lowBatteryHandled = true
        log("Battery at \(battery.percent)% · stopping keep-awake and sleeping")
        awake.stop()
        if settings.sleepDisabled { PowerSettings.setSleepDisabled(false, prompt: false) }
        settings = PowerSettings.read()
        if settings.sleepDisabled {
            log("Could not turn off lid-closed awake without a password (run make sudoers)")
        } else {
            PowerSettings.sleepNow()
        }
    }

    // Log transitions that happen outside the app, so the log explains every state change.
    private func noteChanges(old: PowerSettings.Snapshot, oldBattery: Battery.Reading?) {
        if old.sleepDisabled != settings.sleepDisabled {
            log("Lid-closed awake changed outside Zzz · now \(settings.sleepDisabled ? "on" : "off")")
        }
        if let oldBattery, let battery, oldBattery.onBattery != battery.onBattery {
            log(battery.onBattery ? "Switched to battery" : "Plugged in")
        }
        if temps.isHot != wasHot {
            wasHot = temps.isHot
            log(temps.isHot ? "Running hot" : "Temperature back to normal")
        }
    }

    // MARK: Rendering

    private func log(_ message: String) {
        EventLog.write("\(message) · \(detailText())")
    }

    private func symbol(_ name: String, color: NSColor? = nil) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        guard let color else { return image }
        return image?.withSymbolConfiguration(.init(paletteColors: [color]))
    }

    private func sectionHeader(_ title: String) -> NSMenuItem {
        if #available(macOS 14.0, *) { return .sectionHeader(title: title) }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private var modeDescription: String {
        switch mode {
        case .timed: return "sleep after \(format(awake.endDate!.timeIntervalSinceNow))"
        case .neverSleep: return "never sleep"
        case .lidAwake: return "never sleep, even with lid closed"
        case .normal: return "normal sleep"
        }
    }

    private func statusText() -> String {
        switch mode {
        case .timed: return "Status: Sleep after \(format(awake.endDate!.timeIntervalSinceNow))"
        case .neverSleep, .lidAwake: return "Status: Never Sleep"
        case .normal:
            if settings.idleSleepMinutes == 0 { return "Status: Never Idle Sleep" }
            return "Status: Sleep when idle \(settings.idleSleepMinutes)m"
        }
    }

    private func format(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s >= 3600 {
            let m = s % 3600 / 60
            return m == 0 ? "\(s / 3600)h" : "\(s / 3600)h\(String(format: "%02d", m))m"
        }
        return "\(s / 60)m\(String(format: "%02d", s % 60))s"
    }

    private func shortRemaining(_ seconds: TimeInterval) -> String {
        // Round up so "0m" never shows while time is still left.
        let minutes = Int((max(0, seconds) / 60).rounded(.up))
        if minutes < 60 { return "\(minutes)m" }
        let m = minutes % 60
        return m == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h\(String(format: "%02d", m))"
    }

    private func detailText() -> String {
        var parts: [String] = []
        if let soc = temps.soc { parts.append("Chip \(Int(soc.rounded()))°C") }
        if let battery {
            var b = "Battery \(battery.percent)%"
            if let t = temps.battery { b += " \(Int(t.rounded()))°C" }
            if !battery.onBattery { b += " charging" }
            parts.append(b)
        }
        if temps.state.rawValue >= ProcessInfo.ThermalState.fair.rawValue {
            parts.append(["", "Warm", "Throttling", "Critical"][temps.state.rawValue])
        }
        return parts.joined(separator: " · ")
    }

    private func refresh(readSystem: Bool = false) {
        awake.expireIfDue()
        if readSystem {
            let old = settings, oldBattery = battery
            settings = PowerSettings.read()
            temps = thermometer.read()
            battery = Battery.read()
            if hasReadSystem { noteChanges(old: old, oldBattery: oldBattery) }
            hasReadSystem = true
            checkLowBattery()
        }
        let mode = self.mode
        let severity = self.severity

        let (headerSymbol, headerColor): (String, NSColor) = switch (severity, mode) {
        case (.alert, _): ("exclamationmark.octagon.fill", .systemRed)
        case (.warn, _): ("exclamationmark.triangle.fill", .systemOrange)
        case (_, .timed): ("hourglass", .controlAccentColor)
        default: ("moon.zzz.fill", .secondaryLabelColor)
        }
        header.update(title: statusText(), subtitle: detailText(), symbol: headerSymbol, color: headerColor,
                      titleColor: severity == .alert ? .systemRed : .labelColor,
                      subtitleColor: temps.isHot ? .systemRed : .secondaryLabelColor)

        lidItem.state = settings.sleepDisabled ? .on : .off
        for (i, item) in hourItems.enumerated() {
            item.state = hourOptions[i].1 == 0 && awake.neverSleeps ? .on : .off
        }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        lowBatteryItem.state = sleepAtLowBattery ? .on : .off

        if let button = statusItem.button {
            button.image = statusImage(severity: severity, stayingAwake: mode != .normal)
            // A countdown makes a pending sleep obvious without opening the menu.
            if mode == .timed, let end = awake.endDate {
                button.attributedTitle = NSAttributedString(
                    string: " " + shortRemaining(end.timeIntervalSinceNow),
                    attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)])
                button.imagePosition = .imageLeading
            } else if !button.title.isEmpty {
                button.title = ""
                button.imagePosition = .imageOnly
            }
            button.toolTip = "\(statusText())\n\(detailText())"
        }
    }

    // The badge answers "will my Mac sleep?": a closed eye means macOS sleeps as normal,
    // an open eye means Zzz is keeping it awake, and a warning or alert replaces the eye
    // when that needs attention.
    private func statusImage(severity: Severity, stayingAwake: Bool) -> NSImage? {
        guard let base = NSImage(systemSymbolName: "zzz", accessibilityDescription: "Zzz")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
        else { return nil }
        let warning: (symbol: String, color: NSColor)? = switch severity {
        case .alert: ("exclamationmark.octagon.fill", .systemRed)
        case .warn: ("exclamationmark.triangle.fill", .systemOrange)
        case .none: nil
        }
        // The badge carries the state, so the zzz steps back to grey. In an alert it
        // turns red instead, so it reads from across the room.
        let glyphColor: NSColor = severity == .alert ? .systemRed : .labelColor
        let glyphAlpha: CGFloat = severity == .alert ? 1 : 0.5
        // A template image is tinted from alpha alone, so its eye must be fully opaque;
        // labelColor is slightly translucent and leaves the eye looking faded.
        let eyeColor: NSColor = warning == nil ? .black : .labelColor
        let badgeSize: CGFloat = 9
        let size = NSSize(width: base.size.width + 6, height: max(base.size.height, 18))
        let badge = warning.flatMap {
            NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: badgeSize, weight: .bold)
                    .applying(.init(paletteColors: [.white, $0.color])))
        }

        // Tint the zzz by hand at draw time so a coloured badge can sit beside it;
        // labelColor then resolves against the menu bar's light/dark appearance.
        let image = NSImage(size: size, flipped: false) { rect in
            let baseRect = NSRect(x: 0, y: (rect.height - base.size.height) / 2,
                                  width: base.size.width, height: base.size.height)
            // Tint inside a transparency layer, then fade the whole layer: tinting with a
            // translucent colour via sourceAtop keeps the symbol's full alpha.
            let cg = NSGraphicsContext.current!.cgContext
            cg.saveGState()
            cg.setAlpha(glyphAlpha)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            base.draw(in: baseRect)
            glyphColor.set()
            baseRect.fill(using: .sourceAtop)
            cg.endTransparencyLayer()
            cg.restoreGState()

            let badgeRect = NSRect(x: rect.width - badgeSize - 0.5, y: 0.5, width: badgeSize, height: badgeSize)
            // Knock out a gap around the badge so it reads against the zzz strokes.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: badgeRect.insetBy(dx: -1, dy: -1)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            if let badge {
                badge.draw(in: badgeRect)
            } else {
                // A closed eye greys out with the zzz: nothing needs attention.
                NSGraphicsContext.current!.cgContext.setAlpha(stayingAwake ? 1 : glyphAlpha)
                Self.drawEye(in: badgeRect, open: stayingAwake, color: eyeColor)
            }
            return true
        }
        // Without a coloured badge, a template image lets macOS tint and highlight it
        // like any other menu bar icon.
        image.isTemplate = warning == nil
        return image
    }

    // SF Symbols has no closed eye, so draw both eyes by hand to keep them a pair:
    // a shut lid with lashes hanging down, or an open eye with lashes standing up.
    private static func drawEye(in r: NSRect, open: Bool, color: NSColor) {
        let w = r.width, h = r.height
        let left = NSPoint(x: r.minX + w * 0.05, y: 0), right = NSPoint(x: r.maxX - w * 0.05, y: 0)
        let path = NSBezierPath()
        func lid(at y: CGFloat, bulge: CGFloat, from a: NSPoint, to b: NSPoint) {
            path.curve(to: NSPoint(x: b.x, y: y),
                       controlPoint1: NSPoint(x: a.x < b.x ? r.minX + w * 0.3 : r.maxX - w * 0.3, y: y + h * bulge),
                       controlPoint2: NSPoint(x: a.x < b.x ? r.maxX - w * 0.3 : r.minX + w * 0.3, y: y + h * bulge))
        }
        // Lashes start on the lid's curve and fan outwards; up when open, down when shut.
        func lashes(lid y: CGFloat, direction: CGFloat) {
            for (dx, length): (CGFloat, CGFloat) in [(-0.3, 0.22), (0, 0.26), (0.3, 0.22)] {
                let start = NSPoint(x: r.midX + w * dx, y: y + direction * h * (dx == 0 ? 0.34 : 0.26))
                path.move(to: start)
                path.line(to: NSPoint(x: start.x + w * dx * 0.3, y: start.y + direction * h * length))
            }
        }
        color.set()
        if open {
            let y = r.minY + h * 0.36
            path.move(to: NSPoint(x: left.x, y: y))
            lid(at: y, bulge: 0.45, from: left, to: right)
            lid(at: y, bulge: -0.4, from: right, to: left)
            lashes(lid: y, direction: 1)
            let pupil = w * 0.15
            NSBezierPath(ovalIn: NSRect(x: r.midX - pupil, y: y + h * 0.02 - pupil, width: pupil * 2, height: pupil * 2)).fill()
        } else {
            let y = r.minY + h * 0.62
            path.move(to: NSPoint(x: left.x, y: y))
            lid(at: y, bulge: -0.45, from: left, to: right)
            lashes(lid: y, direction: -1)
        }
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}

private extension NSFont {
    var bold: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask) }
}

// `make uninstall` runs this before deleting the app, so Login Items and launchd don't
// keep entries for a bundle that no longer exists.
if CommandLine.arguments.contains("--unregister") {
    try? LidHelper.service.unregister()
    try? SMAppService.mainApp.unregister()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
