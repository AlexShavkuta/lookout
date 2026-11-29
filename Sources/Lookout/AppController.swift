import AppKit
import LookoutCore
import Security

/// Wires sensors → arbiter → delivery → feedback. Owns the menu-bar item.
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let preferredPort: UInt16 = 47821
    let supportDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Lookout")
    var shimURL: URL { supportDir.appendingPathComponent("bin/lookout-hook") }

    private var store: Store!
    private var arbiter = Arbiter()
    private var server: IngestServer?
    private let overlay = OverlayController()
    private let speaker = Speaker()
    private let hotkeys = Hotkeys()
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var events: [UUID: AgentEvent] = [:]

    /// The alert currently on screen and when it appeared (feedback timing is a learning signal).
    private var shown: (events: [AgentEvent], at: Date)?
    private var lastRules: [SuppressionRule] = []
    private var pausedUntil: Date?
    private var serverError: String?

    private var paused: Bool { pausedUntil.map { $0 > Date() } ?? false }
    private var voiceOnSpeakers: Bool {
        get { UserDefaults.standard.object(forKey: "voiceOnSpeakers") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "voiceOnSpeakers"); arbiter.settings.voiceOnSpeakers = newValue }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            store = try Store(url: supportDir.appendingPathComponent("lookout.sqlite"))
        } catch {
            fatalError("Cannot open the Lookout database: \(error)")
        }
        arbiter.rules = store.loadRules()
        arbiter.settings.voiceOnSpeakers = voiceOnSpeakers

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateStatusItem()

        startServer()
        wireOverlay()
        hotkeys.register { [weak self] in self?.hotkey($0) }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: Ingest

    private func startServer() {
        let token = loadOrCreateToken()
        let server = IngestServer(token: token) { [weak self] data in
            guard let envelope = try? JSONDecoder().decode(HookEnvelope.self, from: data),
                  let event = Normalizer.normalize(envelope) else { return }
            Task { @MainActor in self?.receive(event) }
        }
        do {
            let port = try server.start(preferredPort: Self.preferredPort)
            try "\(port)".write(to: supportDir.appendingPathComponent("port"), atomically: true, encoding: .utf8)
            self.server = server
        } catch {
            serverError = "Could not listen on localhost: \(error.localizedDescription)"
        }
    }

    private func loadOrCreateToken() -> String {
        let url = supportDir.appendingPathComponent("token")
        if let t = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), t.count >= 32 {
            return t
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        try? token.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return token
    }

    func receive(_ event: AgentEvent) {
        store.log(event: event)
        let context = ContextSensor.snapshot(paused: paused)
        let decision = arbiter.handle(event, context: context)
        events[event.id] = event
        if decision.action == .drop {
            store.log(drop: decision.reason, event: event, context: context)
        } else {
            store.log(decision: decision, context: context)
        }
        apply(decision)
    }

    private func tick() {
        if let until = pausedUntil, until <= Date() { pausedUntil = nil }
        let context = ContextSensor.snapshot(paused: paused)
        for decision in arbiter.tick(context: context) {
            store.log(decision: decision, context: context)
            apply(decision)
        }
        arbiter.pruneHistory()
        // Forget events nothing refers to any more.
        let openIDs = Set(arbiter.open.map(\.id)).union(shown?.events.map(\.id) ?? [])
        if events.count > 200 { events = events.filter { openIDs.contains($0.key) } }
        updateStatusItem()
    }

    // MARK: Delivery

    private func apply(_ decision: Decision) {
        switch decision.action {
        case .drop:
            break
        case .resolve(let keys):
            if let shown, shown.events.allSatisfy({ keys.contains($0.entityKey) || !isOpen($0) }) {
                overlay.hide()
                self.shown = nil
            }
        case .deliver(let delivery, let ids):
            let delivered = ids.compactMap { id in events[id] ?? arbiter.open.first { $0.id == id } }
            guard !delivered.isEmpty, delivery != .ambient, let utterance = decision.utterance else { break }
            let urgency: OverlayModel.Urgency =
                delivered.contains { $0.kind.isBlocking } ? .blocking : delivered.contains { $0.kind == .failed } ? .error : .info
            overlay.show(OverlayModel(utterance: utterance, urgency: urgency, count: delivered.count,
                                      detailIsCode: delivered.count == 1 && delivered[0].toolDetail != nil),
                         autoHideAfter: urgency == .info ? 8 : nil)
            shown = (delivered, Date())
            if delivery == .voice { speaker.say(utterance.spoken) }
        }
        updateStatusItem()
    }

    private func isOpen(_ event: AgentEvent) -> Bool { arbiter.open.contains { $0.entityKey == event.entityKey } }

    // MARK: Feedback

    private func wireOverlay() {
        overlay.state.onOpen = { [weak self] in self?.feedback(.opened) }
        overlay.state.onDismiss = { [weak self] in self?.feedback(.dismiss) }
        overlay.state.onLessLikeThis = { [weak self] in self?.feedback(.lessLikeThis) }
        overlay.state.onMuteProject = { [weak self] in self?.feedback(.muteProject) }
        overlay.state.onUndo = { [weak self] in self?.undoLastRules() }
    }

    private func hotkey(_ action: Hotkeys.Action) {
        guard overlay.isShowing, overlay.state.model?.confirmation == nil else { return }
        switch action {
        case .open: feedback(.opened)
        case .dismiss: feedback(.dismiss)
        case .lessLikeThis: feedback(.lessLikeThis)
        case .muteProject: feedback(.muteProject)
        }
    }

    private func feedback(_ kind: Feedback) {
        guard let shown else { return }
        let seconds = Date().timeIntervalSince(shown.at)
        speaker.stop()
        var rules: [SuppressionRule] = []
        for event in shown.events {
            store.log(feedback: kind, eventID: event.id, secondsAfterDelivery: seconds)
            if let rule = arbiter.feedback(kind, on: event) {
                // One rule per project is enough for a batch.
                if !rules.contains(where: { $0.project == rule.project && $0.kind == rule.kind }) {
                    rules.append(rule)
                    store.save(rule: rule)
                } else {
                    arbiter.rules.removeAll { $0.id == rule.id }
                }
            }
        }
        if kind == .opened { ContextSensor.focus(shown.events.first?.host) }
        self.shown = nil

        if rules.isEmpty {
            overlay.hide()
        } else {
            lastRules = rules
            let text = rules.count == 1 ? "Muted \(rules[0].label)" : "Muted \(rules.count) projects"
            var model = overlay.state.model
            model?.confirmation = text
            if let model { overlay.show(model, autoHideAfter: 5) }
            overlay.relayout()
        }
        updateStatusItem()
    }

    private func undoLastRules() {
        for rule in lastRules {
            arbiter.rules.removeAll { $0.id == rule.id }
            store.delete(rule: rule.id)
        }
        lastRules = []
        overlay.hide()
        updateStatusItem()
    }

    // MARK: Menu bar

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let count = arbiter.open.count
        let symbol = paused ? "eye.slash" : "eye"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Lookout")
        button.imagePosition = .imageLeading
        button.title = count > 0 && !paused ? " \(count)" : ""
        button.toolTip = paused ? "Lookout is paused" : count == 0 ? "Nothing needs you" : "\(count) open"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = arbiter.open
        if let serverError { menu.addItem(disabled(serverError)) }
        if paused, let until = pausedUntil {
            menu.addItem(disabled("Paused until \(until.formatted(date: .omitted, time: .shortened))"))
        } else {
            menu.addItem(disabled(open.isEmpty ? "Nothing needs you" : open.count == 1 ? "1 agent needs you" : "\(open.count) agents need you"))
        }
        for event in open.reversed().prefix(8) {
            let item = NSMenuItem(title: Phrasing.utterance(for: event).title, action: #selector(openEvent(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = event.id
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let audio = AudioMonitor.current()
        let voiceStatus: String
        if audio.micInUse { voiceStatus = "Voice off: microphone in use" }
        else if audio.muted { voiceStatus = "Voice off: output muted" }
        else if (audio.volume ?? 1) < 0.05 { voiceStatus = "Voice off: volume at zero" }
        else if audio.outputIsHeadphones { voiceStatus = "Voice on: \(audio.outputName)" }
        else if voiceOnSpeakers { voiceStatus = "Voice on: \(audio.outputName)" }
        else { voiceStatus = "Voice off: not on headphones" }
        menu.addItem(disabled(voiceStatus))
        menu.addItem(item("Speak on speakers too", #selector(toggleSpeakers), checked: voiceOnSpeakers))
        menu.addItem(paused ? item("Resume", #selector(resume)) : item("Pause for an hour", #selector(pause)))
        menu.addItem(.separator())

        let rulesItem = NSMenuItem(title: "Muted", action: nil, keyEquivalent: "")
        let rulesMenu = NSMenu()
        if arbiter.rules.isEmpty { rulesMenu.addItem(disabled("Nothing muted")) }
        for rule in arbiter.rules {
            let r = NSMenuItem(title: rule.label, action: #selector(removeRule(_:)), keyEquivalent: "")
            r.target = self
            r.representedObject = rule.id
            r.toolTip = "Click to unmute"
            rulesMenu.addItem(r)
        }
        rulesItem.submenu = rulesMenu
        menu.addItem(rulesItem)
        menu.addItem(item("Send a test alert", #selector(testAlert)))
        menu.addItem(HookInstaller.isInstalled()
            ? item("Remove agent hooks…", #selector(uninstallHooks))
            : item("Connect Claude Code, Codex and Cursor…", #selector(installHooks)))
        menu.addItem(item("Show data folder", #selector(openFolder)))
        menu.addItem(.separator())
        menu.addItem(item("Quit Lookout", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func item(_ title: String, _ action: Selector, checked: Bool = false, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = target ?? self
        i.state = checked ? .on : .off
        return i
    }

    @objc private func openEvent(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let event = arbiter.open.first(where: { $0.id == id }) else { return }
        ContextSensor.focus(event.host)
    }

    @objc private func toggleSpeakers() { voiceOnSpeakers.toggle() }
    @objc private func pause() { pausedUntil = Date().addingTimeInterval(3600); overlay.hide(); speaker.stop(); updateStatusItem() }
    @objc private func resume() { pausedUntil = nil; updateStatusItem() }

    @objc private func removeRule(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        arbiter.rules.removeAll { $0.id == id }
        store.delete(rule: id)
    }

    @objc private func testAlert() {
        receive(AgentEvent(source: .test, kind: .needsPermission, hookEvent: "test", sessionID: "test-\(UUID().uuidString.prefix(6))",
                           cwd: "/demo/payments-api", toolName: "Bash", toolDetail: "npm run migrate -- --env staging"))
    }

    @objc private func installHooks() {
        let alert = NSAlert()
        alert.messageText = "Connect your coding agents?"
        alert.informativeText = """
        Lookout adds its hook next to your existing hooks in:
        ~/.claude/settings.json
        ~/.codex/hooks.json
        ~/.cursor/hooks.json

        Each file is backed up once as *.before-lookout. The hook only reports events to Lookout and never blocks an agent. Codex asks you to trust new hooks with /hooks.
        """
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        showReport(HookInstaller.install(shim: shimURL))
    }

    @objc private func uninstallHooks() { showReport(HookInstaller.uninstall()) }

    private func showReport(_ lines: [String]) {
        let alert = NSAlert()
        alert.messageText = "Agent hooks"
        alert.informativeText = lines.joined(separator: "\n") + "\n\nRestart running agent sessions to pick up the change."
        NSApp.activate()
        alert.runModal()
    }

    @objc private func openFolder() { NSWorkspace.shared.open(supportDir) }
}
