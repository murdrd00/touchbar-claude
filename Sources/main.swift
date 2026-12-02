import Cocoa
import QuartzCore

// MARK: - Private Touch Bar API (the same calls Pock / MTMR use to own the Touch Bar globally)

enum PrivateTouchBar {
    private static let dfr = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)

    static func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ on: Bool) {
        guard let sym = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier") else { return }
        typealias F = @convention(c) (CFString, Bool) -> Void
        unsafeBitCast(sym, to: F.self)(id.rawValue as CFString, on)
    }

    static func showCloseBox(_ on: Bool) {
        guard let sym = dlsym(dfr, "DFRSystemModalShowsCloseBoxWhenFrontMost") else { return }
        typealias F = @convention(c) (Bool) -> Void
        unsafeBitCast(sym, to: F.self)(on)
    }

    static func addSystemTrayItem(_ item: NSTouchBarItem) {
        let sel = NSSelectorFromString("addSystemTrayItem:")
        guard let m = class_getClassMethod(NSTouchBarItem.self, sel) else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBarItem) -> Void
        unsafeBitCast(method_getImplementation(m), to: F.self)(NSTouchBarItem.self, sel, item)
    }

    static func present(_ bar: NSTouchBar, trayId: NSTouchBarItem.Identifier) {
        let sel = NSSelectorFromString("presentSystemModalTouchBar:systemTrayItemIdentifier:")
        guard let m = class_getClassMethod(NSTouchBar.self, sel) else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBar, NSString) -> Void
        unsafeBitCast(method_getImplementation(m), to: F.self)(NSTouchBar.self, sel, bar, trayId.rawValue as NSString)
    }

    static func dismiss(_ bar: NSTouchBar) {
        let sel = NSSelectorFromString("dismissSystemModalTouchBar:")
        guard let m = class_getClassMethod(NSTouchBar.self, sel) else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
        unsafeBitCast(method_getImplementation(m), to: F.self)(NSTouchBar.self, sel, bar)
    }

    static func minimize(_ bar: NSTouchBar) {
        let sel = NSSelectorFromString("minimizeSystemModalTouchBar:")
        guard let m = class_getClassMethod(NSTouchBar.self, sel) else { return }
        typealias F = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
        unsafeBitCast(method_getImplementation(m), to: F.self)(NSTouchBar.self, sel, bar)
    }
}

// MARK: - Status model (reads the files the Claude Code hook writes)

final class StatusModel {
    struct Session { var id: String; var state: String; var since: Double; var workStart: Double; var updated: Double; var tool: String }

    static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar/sessions")
    static let minToolShow: Double = 2       // seconds a tool stays on the bar, however quick it was
    static let doneHold: Double = 12         // "Done!": celebrate and wave the flag this long, then go back to idle
    static let staleWorking: Double = 20 * 60

    private(set) var mood: Mood = .idle
    private(set) var animStart = CACurrentMediaTime()
    private(set) var sessions: [Session] = []
    private var lastPoll = 0.0
    private var preview: (mood: Mood, until: Double)?
    var onMoodChange: ((Mood) -> Void)?

    let plant = PlantTracker()

    func tick() {
        let now = CACurrentMediaTime()
        guard now - lastPoll >= 0.4 else { return }
        lastPoll = now
        plant.tick(active: idleSeconds() < 60)          // you've touched the keyboard/trackpad in the last minute
        sessions = Self.readSessions()
        ChatWatcher.shared.tick()                       // chats in the Claude app (no hooks there)
        if let chat = ChatWatcher.shared.session { sessions.append(chat) }
        var m = computeMood()
        if let p = preview {
            if now < p.until { m = p.mood } else { preview = nil }
        }
        setMood(m)
    }

    func startPreview(_ m: Mood) {
        preview = (m, CACurrentMediaTime() + (m == .done ? 20 : 12))
        mood = m == .idle ? .working : .idle   // force a change so the animation restarts
        lastPoll = 0
        tick()
    }

    /// When he last appeared (Claude opened) and when he started leaving (Claude closed).
    var helloAt: Double? {
        didSet { if let h = helloAt { animStart = h + helloDuration } }   // his routine starts after the wave
    }
    var byeAt: Double?
    /// Seconds he spends finishing up before the goodbye wave (set when it starts).
    var byeLead = 0.0

    private var idleSeed = Int.random(in: 0..<1_000_000)
    private var ideaIntro = false

    private func setMood(_ m: Mood) {
        guard m != mood else { return }
        mood = m
        idleSeed = Int.random(in: 0..<1_000_000)       // a different mix of idle acts each time
        ideaIntro = m == .done && currentTool == ""     // finished while thinking: lightbulb, then celebrate
        if m != .working { toolQueue = [] }
        animStart = CACurrentMediaTime()
        onMoodChange?(m)
    }

    private static func readSessions() -> [Session] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
        let now = Date().timeIntervalSince1970
        var out: [Session] = []
        for f in files where !f.hasPrefix(".") {
            let url = dir.appendingPathComponent(f)
            guard let s = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let parts = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").map(String.init)
            guard parts.count >= 4, let since = Double(parts[1]), let ws = Double(parts[2]), let up = Double(parts[3]) else { continue }
            if now - up > 12 * 3600 { try? fm.removeItem(at: url); continue }   // abandoned session
            // A finished tool still shows for a couple of seconds from its start (reads and searches
            // often take a few milliseconds: too quick to see). "-" = no tool.
            var tool = parts.count > 4 && parts[4] != "-" ? parts[4] : ""
            let start = parts.count > 5 ? Double(parts[5]) ?? 0 : 0, end = parts.count > 6 ? Double(parts[6]) ?? 0 : 0
            if end > 0, now - max(end, start + Self.minToolShow) > 0 { tool = "" }
            out.append(Session(id: f, state: parts[0], since: since, workStart: ws, updated: up, tool: tool))
        }
        return out
    }

    /// Any Claude Code session going (from a terminal, an editor or the Claude app)?
    static var anySessions: Bool { !readSessions().isEmpty }

    var working: [Session] {
        let now = Date().timeIntervalSince1970
        return sessions.filter { $0.state == "working" && !Self.asksUser($0) && now - $0.updated < Self.staleWorking }
    }
    // A choice card (AskUserQuestion) means Claude is waiting for you from the moment it opens.
    // Claude Code's own "waiting" notification for it can arrive seconds later, so don't wait for that.
    var waiting: [Session] { sessions.filter { $0.state == "waiting" || Self.asksUser($0) } }
    private static func asksUser(_ s: Session) -> Bool { s.state == "working" && s.tool == "AskUserQuestion" }
    var done: [Session] {
        let now = Date().timeIntervalSince1970
        return sessions.filter { $0.state == "done" && now - $0.since < Self.doneHold }
    }

    private func computeMood() -> Mood {
        if !waiting.isEmpty { return .waiting }
        if !working.isEmpty { return .working }
        if !done.isEmpty { return .done }
        return .idle
    }

    // MARK: Details (shown when you tap the mascot)

    private let reader = TranscriptReader()
    private var detailCache: (at: Double, details: SessionDetails?, limits: Limits?)?

    /// The session the bar is currently about: the one driving the mood, else the most recent.
    var focusSession: Session? {
        let group: [Session]
        switch mood {
        case .waiting: group = waiting
        case .working: group = working
        case .done: group = done
        case .idle: group = sessions
        }
        return (group.isEmpty ? sessions : group).max { $0.updated < $1.updated }
    }

    func detailInfo() -> (SessionDetails?, Limits?) {
        let now = CACurrentMediaTime()
        if let c = detailCache, now - c.at < 1 { return (c.details, c.limits) }
        var d: SessionDetails?
        let sid = focusSession?.id
        if let sid {
            let meta = Self.dir.deletingLastPathComponent().appendingPathComponent("meta/\(sid)")
            if let lines = try? String(contentsOf: meta, encoding: .utf8).split(separator: "\n").map(String.init),
               let path = lines.first {
                d = reader.details(transcript: path, cwd: lines.count > 1 ? lines[1] : "")
            }
        }
        let l = Limits.read(sessionId: sid)
        detailCache = (now, d, l)
        return (d, l)
    }

    // MARK: Jump to the session (tap)

    /// Brings the app running the focus session to the front (Terminal, iTerm, VS Code, Claude...).
    /// True when the app running the focus session (normally Claude) is the active app *and* has a
    /// window on screen. A minimized app can stay "active" with nothing showing, which doesn't count.
    func focusAppIsFrontmost() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let (target, bundleId) = focusApp()
        let isFocusApp = target.map { $0.processIdentifier == front.processIdentifier }
            ?? (front.bundleIdentifier == (bundleId ?? "com.anthropic.claudefordesktop"))
        return isFocusApp && Self.hasWindowOnScreen(front.processIdentifier)
    }

    /// Any normal (layer 0) window of this app currently on screen? Owner and layer need no permission.
    private static func hasWindowOnScreen(_ pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return true }    // can't tell: keep the old behaviour
        return list.contains {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
        }
    }

    private func focusApp() -> (NSRunningApplication?, String?) {
        var target: NSRunningApplication?
        var bundleId: String?
        if let sid = focusSession?.id {
            let meta = Self.dir.deletingLastPathComponent().appendingPathComponent("meta/\(sid)")
            let lines = (try? String(contentsOf: meta, encoding: .utf8))?
                .components(separatedBy: "\n") ?? []
            let pids = (lines.count > 3 ? lines[3] : "").split(separator: " ").compactMap { pid_t($0) }
            if let live = pids.first(where: { kill($0, 0) == 0 }) { target = Self.guiApp(above: live) }
            if lines.count > 2, !lines[2].isEmpty { bundleId = lines[2] }
        }
        return (target, bundleId)
    }

    func activateFocusApp() {
        var target: NSRunningApplication?
        var bundleId: String?
        if let sid = focusSession?.id {
            let meta = Self.dir.deletingLastPathComponent().appendingPathComponent("meta/\(sid)")
            let lines = (try? String(contentsOf: meta, encoding: .utf8))?
                .components(separatedBy: "\n") ?? []
            // Walk up from the first ancestor still alive to the GUI app that owns it.
            let pids = (lines.count > 3 ? lines[3] : "").split(separator: " ").compactMap { pid_t($0) }
            if let live = pids.first(where: { kill($0, 0) == 0 }) { target = Self.guiApp(above: live) }
            if lines.count > 2, !lines[2].isEmpty { bundleId = lines[2] }
        }
        // Like clicking the app's Dock icon: brings it forward, restores minimized or closed
        // windows (the "reopen" event), and launches it if it isn't running at all.
        let id = bundleId ?? "com.anthropic.claudefordesktop"
        guard let url = target?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, err in
            if let err { NSLog("TouchbarClaude tap: %@", err.localizedDescription) }
        }
    }

    private static func guiApp(above pid: pid_t) -> NSRunningApplication? {
        var p = pid
        for _ in 0..<20 where p > 1 {
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { return app }
            p = parentPid(p)
        }
        return nil
    }

    private static func parentPid(_ pid: pid_t) -> pid_t {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }

    // MARK: Text for the bar

    // MARK: Sleep

    /// The Touch Bar dims after 60 s without keyboard/trackpad input and goes black at ~75 s
    /// (measured), so he starts nodding off just before the dim. Override for testing:
    /// defaults write com.touchbarclaude.app sleepAfter -float 5
    private var sleepAfter: Double {
        let v = UserDefaults.standard.double(forKey: "sleepAfter")
        return v > 0 ? v : 59.5
    }
    private var sleepBeganAt: Double?         // when he started nodding off
    private var wokeAt: Double = -100
    private var idleCache: (at: Double, idle: Double) = (-1, 0)

    private func idleSeconds() -> Double {
        let now = CACurrentMediaTime()
        if now - idleCache.at > 0.2 {
            RealInput.shared.start()                    // no-op once running (or without Accessibility)
            idleCache = (now, RealInput.shared.idleSeconds)
        }
        return idleCache.idle
    }

    /// Which kind of input was most recent, and which app is in front (for the sleep log).
    private static func whatWoke() -> String {
        let kinds: [(String, CGEventType)] = [("key", .keyDown), ("modifier key", .flagsChanged), ("mouse move", .mouseMoved),
            ("click", .leftMouseDown), ("right click", .rightMouseDown), ("scroll/trackpad", .scrollWheel),
            ("drag", .leftMouseDragged), ("system key (brightness/volume/Touch Bar)", CGEventType(rawValue: 14)!),
            ("gesture", CGEventType(rawValue: 29)!)]
        let ages = kinds.map { ($0.0, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0.1)) }
        let newest = ages.min { $0.1 < $1.1 }!
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
        return String(format: "%@ %.1f s ago; front app %@", newest.0, newest.1, front)
    }

    /// A short record of falling asleep and waking (no keystrokes, just the kind of input).
    static func sleepLog(_ line: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar/sleep-log.txt")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp)  \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: url) }
    }

    /// The Touch Bar's display is off (it powers down ~75 s after the last keyboard/trackpad input).
    var touchBarIsOff: Bool { preview == nil && idleSeconds() >= 77 }

    private func updateSleep() {
        let now = CACurrentMediaTime()
        if preview == nil, idleSeconds() >= sleepAfter {
            if sleepBeganAt == nil {
                sleepBeganAt = now - (idleSeconds() - sleepAfter)
                Self.sleepLog("asleep (idle \(Int(idleSeconds())) s, mood \(mood))")
            }
        } else if let began = sleepBeganAt {
            sleepBeganAt = nil
            wokeAt = now
            Self.sleepLog("woke after \(Int(now - began)) s asleep: \(Self.whatWoke())")
            // Idle: he walked home to sleep, so start his routine fresh from there.
            // Other moods: resume the animation where it paused.
            // Working: he kept working through the dim (lamp off), so his clock never paused.
            if mood == .idle { animStart = now }
            else if mood != .working { animStart = min(now, animStart + (now - began)) }
            idleSeed = Int.random(in: 0..<1_000_000)
        }
    }

    private var hourCache: (at: Double, hour: Int) = (-100, 12)
    private func currentHour() -> Int {
        let now = CACurrentMediaTime()
        if now - hourCache.at > 60 { hourCache = (now, Calendar.current.component(.hour, from: Date())) }
        return hourCache.hour
    }

    func scene() -> Scene {
        updateSleep()
        var sc = awakeScene()
        sc.seed = idleSeed
        sc.plantSpecies = plant.species
        sc.plantGrowth = plant.growth
        sc.plantPopT = CACurrentMediaTime() - plant.stageChangedAt
        sc.ideaIntro = mood == .done && ideaIntro && preview == nil
        sc.hour = currentHour()
        let now = CACurrentMediaTime()
        if let began = sleepBeganAt { sc.sleep = now - began }
        else if now - wokeAt < sleepWakeDuration { sc.wake = now - wokeAt }
        if let b = byeAt {
            sc.bye = now - b; sc.sleep = -1; sc.wake = -1
            sc.title = ""; sc.subtitle = ""; sc.options = []          // just the wave
        } else if let h = helloAt, now - h < helloDuration {
            sc.hello = now - h
            sc.title = ""; sc.subtitle = ""; sc.options = []
        }
        return sc
    }

    private var currentTool = "", prevTool = "", toolChangedAt: Double = -100

    /// Each activity he acts out gets some airtime before the next one, so a quick
    /// thinking → tool → editing run doesn't just flash the toolbox. Changes wait in a short
    /// queue; quick "thinking" gaps between two tools are skipped, and if Claude gets far ahead
    /// he skips the middle ones so he never lags more than a couple of activities behind.
    static let airtime: Double = 2.2, thinkingAirtime: Double = 0.8
    private var toolQueue: [String] = []

    private func noteTool(_ tool: String) {
        let now = CACurrentMediaTime()
        let last = toolQueue.last ?? currentTool
        if activity(for: tool) == activity(for: last) {
            if toolQueue.isEmpty { currentTool = tool } else { toolQueue[toolQueue.count - 1] = tool }
        } else {
            if let q = toolQueue.last, q == "", tool != "" { toolQueue.removeLast() }   // skip a blip of thinking
            if activity(for: tool) != activity(for: toolQueue.last ?? currentTool) { toolQueue.append(tool) }
            if toolQueue.count > 2 { toolQueue.removeFirst(toolQueue.count - 2) }
        }
        guard let next = toolQueue.first else { return }
        let hold = currentTool == "" ? Self.thinkingAirtime : Self.airtime
        guard now - toolChangedAt >= hold else { return }
        toolQueue.removeFirst()
        prevTool = currentTool; currentTool = next; toolChangedAt = now
    }

    private func awakeScene() -> Scene {
        // While asleep the animation clock is paused at the moment he dozed off.
        // (Except while working: he keeps working with the lamp off.)
        let t = max(0, (mood == .working ? nil : sleepBeganAt.map { max(0, $0 - animStart) }) ?? (CACurrentMediaTime() - animStart))   // 0 during the hello wave
        let now = Date().timeIntervalSince1970
        let isPreview = preview != nil
        switch mood {
        case .idle:
            if !isPreview, let next = detailInfo().0?.nextStep, !next.isEmpty {
                return Scene(mood: .idle, t: t, title: "", subtitle: "", options: next)   // the buttons say it all
            }
            // Nothing going on: no text, just him hanging out.
            return Scene(mood: .idle, t: t, title: isPreview ? "Ready" : "", subtitle: "")
        case .waiting:
            let n = waiting.count
            if n == 1, !isPreview, let p = detailInfo().0?.pending.last {
                // Pills only when one tap answers the whole card; otherwise say where to finish it.
                if p.tool == "AskUserQuestion", p.questionCount > 1 {
                    return Scene(mood: .waiting, t: t, title: "Needs you", subtitle: "\(p.questionCount) questions in Claude")
                }
                if p.tool == "AskUserQuestion", p.multiSelect {
                    return Scene(mood: .waiting, t: t, title: "Needs you", subtitle: "Pick any that apply in Claude")
                }
                return Scene(mood: .waiting, t: t, title: "Needs you",
                             subtitle: p.options.isEmpty ? p.summary : "", options: p.options)
            }
            return Scene(mood: .waiting, t: t, title: "Needs you",
                         subtitle: n > 1 ? "\(n) sessions are asking for permission" : "Claude is asking for permission")
        case .working:
            let dots = String(repeating: ".", count: Int(t * 2.5) % 4)
            let w = working.sorted { $0.updated > $1.updated }
            // The hook records each tool the instant it starts, and clears it the instant it
            // finishes (nothing running = Claude is thinking), so this keeps up in real time.
            let tool = isPreview ? "Edit" : (w.first?.tool ?? "")
            noteTool(tool)
            let shown = isPreview ? tool : currentTool
            var sub: String
            if let s = w.first, !isPreview {
                sub = "\(Self.describe(tool, Self.nowDetails(s.id))) · \(Self.duration(now - s.workStart))"
                if w.count > 1 { sub += " · \(w.count) sessions" }
            } else {
                sub = "Editing files · \(Self.duration(t))"
            }
            // A new spinner verb every few seconds, starting somewhere different each prompt.
            let seed = Int(working.first?.workStart ?? 0) % SpinnerVerbs.all.count
            let verb = SpinnerVerbs.all[(seed + Int(t / 3.2) * 11) % SpinnerVerbs.all.count]  // 11 is coprime with the count, so every verb comes up
            // He acts out what Claude is doing, so no spinner verb: just what and how long.
            var sc = Scene(mood: .working, t: t, title: isPreview ? verb + dots : "", subtitle: sub)
            sc.tool = shown; sc.prevTool = prevTool; sc.toolT = CACurrentMediaTime() - toolChangedAt
            return sc
        case .done:
            var sub = "All finished"
            if let s = done.max(by: { $0.since < $1.since }), !isPreview, s.workStart > 0, s.since > s.workStart {
                sub = "Finished in \(Self.duration(s.since - s.workStart))"
            }
            // Seconds until Done hands back to idle, so he can put the flag away first.
            // Once the last one runs out, Done can still be showing for a moment until the next poll:
            // that's 0 left (flag already away), not "plenty left", or the flag pops back out.
            let left = done.map { Self.doneHold - (now - $0.since) }.max() ?? (isPreview ? 99 : 0)
            if !isPreview, let next = detailInfo().0?.nextStep, !next.isEmpty {
                // No "Done!" next to buttons: the label vanishing later would slide them under your finger.
                var sc = Scene(mood: .done, t: t, title: "", subtitle: "", options: next); sc.doneLeft = left
                return sc
            }
            var sc = Scene(mood: .done, t: t, title: "Done!", subtitle: sub); sc.doneLeft = left
            return sc
        }
    }

    /// What the hook saved about the running tool: name, then description, file_path, notebook_path,
    /// pattern, path, url, query (one per line). Empty if nothing is running.
    private static var nowCache: (at: Double, sid: String, lines: [String]) = (-1, "", [])
    static func nowDetails(_ sid: String) -> [String] {
        let now = CACurrentMediaTime()
        if nowCache.sid == sid, now - nowCache.at < 0.25 { return nowCache.lines }
        let url = dir.deletingLastPathComponent().appendingPathComponent("now/\(sid)")
        let lines = (try? String(contentsOf: url, encoding: .utf8))?.components(separatedBy: "\n") ?? []
        nowCache = (now, sid, lines)
        return lines
    }

    /// Text like the app shows: the command's own description, "Reading Mascot.swift", "Searching for x"...
    static func describe(_ tool: String, _ d: [String]) -> String {
        guard d.first == tool, !tool.isEmpty else { return label(for: tool) }
        func v(_ i: Int) -> String { d.count > i ? d[i].trimmingCharacters(in: .whitespaces) : "" }
        let file = (v(2).isEmpty ? v(3) : v(2)).split(separator: "/").last.map(String.init) ?? ""
        switch tool {
        case "Read": if !file.isEmpty { return "Reading \(file)" }
        case "Edit", "MultiEdit", "Write", "NotebookEdit": if !file.isEmpty { return "Editing \(file)" }
        case "Grep": if !v(4).isEmpty { return "Searching for \(v(4))" }
        case "Glob": if !v(4).isEmpty { return "Finding \(v(4))" }
        case "WebFetch": if let host = URL(string: v(6))?.host { return "Reading \(host)" }
        case "WebSearch": if !v(7).isEmpty { return "Searching the web for \(v(7))" }
        default: if !v(1).isEmpty { return v(1) }             // commands, subagents, tools: their description
        }
        return label(for: tool)
    }

    static func label(for tool: String) -> String {
        switch tool {
        case "": return "Thinking"
        case "Bash", "BashOutput", "KillShell": return "Running a command"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Editing files"
        case "Read": return "Reading files"
        case "Grep", "Glob", "LS": return "Searching the code"
        case "WebFetch", "WebSearch": return "Browsing the web"
        case "Task", "Agent": return "Running a subagent"
        case "TodoWrite": return "Planning"
        case "ToolSearch": return "Searching the code"
        default:
            if tool.hasSuffix("update_plan") { return "Planning" }
            return tool.hasPrefix("mcp__") ? "Using a tool" : tool
        }
    }

    static func duration(_ s: Double) -> String {
        let s = Int(max(0, s))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s % 3600 / 60)m"
    }
}

// MARK: - Spinner verbs (the playful words Claude Code shows while it works)

enum SpinnerVerbs {
    // Only words of similar width (about 65-86 pt at the title font), so the subtitle column
    // stays tight: no gap left by one very long word, no tiny ones that look lost.
    static let all = [
        "Forging", "Herding", "Stewing", "Brewing", "Ideating", "Crafting", "Honking",
        "Hustling", "Whirring", "Thinking", "Clauding", "Doodling", "Noodling", "Hatching",
        "Finagling", "Churning", "Shucking", "Puttering", "Tinkering", "Moseying", "Conjuring",
        "Mustering", "Wrangling", "Pondering", "Crunching", "Cogitating", "Marinating", "Simmering",
    ]
}

// MARK: - Views

final class MascotView: NSView {
    let model: StatusModel
    let compact: Bool
    var onTap: (() -> Void)?
    var onPill: ((String) -> Void)?      // a choice-card pill was tapped (full bar only)
    var onJump: (() -> Void)?            // bring Claude forward (mascot tapped while pills show)
    var onLongPress: (() -> Void)?
    private var swallowTap = false
    /// Full bar only: show model / context / usage instead of the status text.
    var detailsUntil: Double = 0
    /// Opened by a tap/hold: stays up until Clawd's status changes (e.g. "Thinking...", "Done!").
    private var stickyMood: Mood?
    var showingDetails: Bool {
        guard !compact else { return false }
        // "Done!" fading back to "Ready" isn't news, so treat those two as the same state.
        func phase(_ m: Mood) -> Int { m == .done || m == .idle ? 0 : m == .working ? 1 : 2 }
        if let m = stickyMood { if phase(m) == phase(model.mood) { return true } else { stickyMood = nil } }
        return CACurrentMediaTime() < detailsUntil
    }
    func toggleDetails() {
        if showingDetails { stickyMood = nil; detailsUntil = 0 } else { stickyMood = model.mood }
    }

    init(model: StatusModel, compact: Bool) {
        self.model = model
        self.compact = compact
        super.init(frame: NSRect(x: 0, y: 0, width: compact ? 46 : MascotView.fullWidth, height: 30))
        wantsLayer = true
        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.allowedTouchTypes = .direct
        addGestureRecognizer(tap)
        let hold = NSPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.allowedTouchTypes = .direct
        hold.minimumPressDuration = 0.45
        addGestureRecognizer(hold)
        let pan = NSPanGestureRecognizer(target: self, action: #selector(panned(_:)))   // petting
        pan.allowedTouchTypes = .direct
        addGestureRecognizer(pan)
    }
    required init?(coder: NSCoder) { fatalError() }

    static let fullWidth: CGFloat = 540
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: compact ? 46 : Self.fullWidth, height: 30) }

    @objc private func tapped(_ g: NSClickGestureRecognizer) {
        if swallowTap { swallowTap = false; return }   // the finger-up that ended a long press
        if !compact, !showingDetails, let onPill {
            let p = g.location(in: self)
            let hit = Renderer.pillRects.first(where: { $0.rect.contains(p) })
            Answerer.log(String(format: "tap at x=%.0f y=%.0f (view %.0f wide) → %@; pills: ", p.x, p.y, bounds.width, hit?.label ?? "no pill")
                + Renderer.pillRects.map { String(format: "%@ x %.0f–%.0f", $0.label, $0.rect.minX, $0.rect.maxX) }.joined(separator: ", "))
            // Buttons just moved or changed: ignore the tap rather than risk hitting the wrong one.
            if CACurrentMediaTime() - Renderer.pillsChangedAt < 0.5 {
                Answerer.log("tap ignored: buttons changed \(String(format: "%.2f", CACurrentMediaTime() - Renderer.pillsChangedAt))s ago")
                return
            }
            if let hit { onPill(hit.label); return }
            if !Renderer.pillRects.isEmpty {
                // Buttons are showing: a tap that misses them was probably meant for one, so ignore it.
                // Tapping the mascot itself still jumps to Claude (never the details view).
                if p.x < Renderer.textStartX { onJump?() }
                return
            }
            // Tapping the mascot itself pokes him; tapping the text does the usual jump / details.
            if p.x < Renderer.textStartX { Renderer.poke(); return }
        }
        onTap?()
    }

    /// Sliding a finger over the mascot pets him (full bar only, not over answer buttons or details).
    private var petting = false
    @objc private func panned(_ g: NSPanGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            petting = !compact && !showingDetails && Renderer.pillRects.isEmpty && p.x < Renderer.textStartX
        case .changed where petting:
            let mid = Renderer.textStartX * 0.45, half = Renderer.textStartX * 0.4
            Renderer.pet(x: (p.x - mid) / half)
        default:
            if g.state != .changed { petting = false }
        }
    }

    @objc private func held(_ g: NSPressGestureRecognizer) {
        guard g.state == .began else { return }
        swallowTap = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.swallowTap = false }
        onLongPress?()
    }

    // Each frame is drawn into an off-screen bitmap and only handed to the Touch Bar when a pixel
    // changed. Most frames of the pixel-art idle are identical, and pushing a frame through
    // AppKit/Core Animation to the Touch Bar costs far more than drawing it.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { renderFrame(force: true) }
    private var ctx: CGContext?
    private var lastPixels: [UInt8] = []

    func renderFrame(force: Bool = false) {
        guard let layer, bounds.width > 0 else { return }
        let scale = window?.backingScaleFactor ?? 2
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        if ctx == nil || ctx!.width != w || ctx!.height != h {
            ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            // the Touch Bar's own color space, so Core Animation doesn't convert every frame
                            space: window?.colorSpace?.cgColorSpace ?? CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            lastPixels = []
        }
        guard let c = ctx, let data = c.data else { return }
        c.saveGState()
        c.clear(CGRect(x: 0, y: 0, width: w, height: h))
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale)      // flipped, in points
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        drawContent(c)
        NSGraphicsContext.restoreGraphicsState()
        c.restoreGState()
        let n = w * h * 4
        let same = !force && lastPixels.count == n && memcmp(lastPixels, data, n) == 0
        guard !same else { return }
        lastPixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: n))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.contentsScale = scale
        layer.contents = c.makeImage()
        CATransaction.commit()
    }

    /// The grey of the system's control-strip buttons (brightness, volume...). Without it the
    /// minimized button shows the darker strip behind them. macOS color-converts what we hand
    /// the Touch Bar, which lifts greys (70 came out as 88), so this is the value that comes out
    /// as the buttons' 70; measured with a Touch Bar screenshot (`screencapture -b`).
    static let buttonGrey = CGColor(srgbRed: 54 / 255, green: 54 / 255, blue: 54 / 255, alpha: 1)

    private func drawContent(_ c: CGContext) {
        if compact { c.setFillColor(Self.buttonGrey); c.fill(bounds) }
        let scene = model.scene()
        guard !compact, showingDetails else { Renderer.draw(c, bounds: bounds, scene: scene, compact: compact); return }
        Renderer.pillRects = []                                   // no pills while the details view is up
        // Drawn where he stands on the full bar, so opening details doesn't move him.
        let home = bounds.minX + 8 + 75.5 * bounds.height / 110
        Renderer.draw(c, bounds: NSRect(x: home - 23, y: 0, width: 46, height: bounds.height), scene: scene, compact: true)
        let (d, l) = model.detailInfo()
        DetailsRenderer.draw(c, bounds: bounds, details: d, limits: l)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSTouchBarDelegate, NSMenuDelegate {
    let model = StatusModel()
    let trayId = NSTouchBarItem.Identifier("com.touchbarclaude.tray")
    let mainId = NSTouchBarItem.Identifier("com.touchbarclaude.main")
    var bar: NSTouchBar!
    var trayView: MascotView!
    var fullView: MascotView!
    var statusItem: NSStatusItem!
    var timer: Timer?
    let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    /// Bring the bar back on every status change, Ready included. Closing it with ✕ (or Hide)
    /// still works: it stays closed until Claude's status next changes.
    var keepShowing: Bool {
        get { UserDefaults.standard.object(forKey: "keepShowing") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "keepShowing") }
    }
    let keepItem = NSMenuItem(title: "Keep on Touch Bar", action: nil, keyEquivalent: "")
    /// While any screenshot UI is on screen (⌘⇧3 thumbnail, ⌘⇧4 crosshair, ⌘⇧5 toolbar, ⌘⇧6),
    /// the bar steps aside so the Touch Bar shows the screenshot controls (Cancel, Options...).
    private var steppedAside = false
    private var lastScreenshotCheck = 0.0
    private static let spotlightApps: Set<String> = ["com.apple.Spotlight", "com.apple.campo"]
    private static let screenshotApps: Set<String> = ["com.apple.screencaptureui", "com.apple.screencapture", "com.apple.Screenshot"]

    /// Checks window owners only (no window titles or contents, so no Screen Recording permission).
    private static func systemUIOnScreen() -> (screenshot: Bool, spotlight: Bool) {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return (false, false) }
        var shot = false, spot = false
        for w in list {
            let name = (w[kCGWindowOwnerName as String] as? String ?? "").lowercased()
            if name == "spotlight" || name == "siri" { spot = true; continue }   // macOS 26+: Spotlight's window is Siri's
            if name.contains("screencapture") || name == "screenshot" { shot = true; continue }
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { continue }
            if screenshotApps.contains(id) { shot = true }
            if spotlightApps.contains(id) { spot = true }
        }
        return (shot, spot)
    }

    /// While Spotlight (⌘Space) is open, macOS hides every third-party Touch Bar item, his
    /// control-strip button included, and nothing brings them back until it closes. So he just
    /// makes sure he's back the moment it closes.
    private var spotlightUp = false
    private func spotlightChanged(_ up: Bool) {
        guard up != spotlightUp else { return }
        spotlightUp = up
        guard !up, keepShowing, !steppedAside else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.showBar() }
    }

    private func checkScreenshot() {
        let now = CACurrentMediaTime()
        guard now - lastScreenshotCheck > 0.5 else { return }   // listing windows isn't free
        lastScreenshotCheck = now
        let ui = Self.systemUIOnScreen()
        spotlightChanged(ui.spotlight)
        let on = ui.screenshot
        if on, !steppedAside {
            steppedAside = true
            PrivateTouchBar.minimize(bar)
        } else if !on, steppedAside {
            steppedAside = false
            if keepShowing { showBar() }
        }
    }

    var autoShow: Bool {
        get { UserDefaults.standard.object(forKey: "autoShow") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoShow") }
    }

    @objc func refreshLimits() { UsageFetcher.shared.retry() }

    func applicationWillTerminate(_ n: Notification) { model.plant.save() }

    func applicationDidFinishLaunching(_ n: Notification) {
        // Plan limits straight from Anthropic (same as /usage), so they work without a terminal session.
        UsageFetcher.shared.start()
        Answerer.logTrust()
        SetupStatus.start()
        for (name, up) in [(NSWorkspace.didActivateApplicationNotification, true), (NSWorkspace.didDeactivateApplicationNotification, false)] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if Self.spotlightApps.contains(app?.bundleIdentifier ?? "") { self?.spotlightChanged(up) }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { _ in UsageFetcher.shared.fetch() }
        let titleFont = NSFont.systemFont(ofSize: 14, weight: .semibold)
        Renderer.workingTitleWidth = SpinnerVerbs.all
            .map { NSAttributedString(string: $0 + "...", attributes: [.font: titleFont]).size().width }
            .max() ?? 82
        fullView = MascotView(model: model, compact: false)
        fullView.widthAnchor.constraint(equalToConstant: MascotView.fullWidth).isActive = true
        trayView = MascotView(model: model, compact: true)
        trayView.widthAnchor.constraint(equalToConstant: 46).isActive = true
        // Tap: jump to the app running Claude. Long-press: model / context / usage details.
        trayView.onTap = { [weak self] in self?.showBar() }
        trayView.onLongPress = { [weak self] in
            self?.showBar()
            self?.fullView.detailsUntil = CACurrentMediaTime() + 15
        }
        fullView.onTap = { [weak self] in
            guard let self else { return }
            let choicesWaiting = self.model.mood == .waiting && !(self.model.detailInfo().0?.pending.last?.options.isEmpty ?? true)
            if self.fullView.showingDetails { self.fullView.toggleDetails() }          // close details
            else if !choicesWaiting && self.model.focusAppIsFrontmost() { self.fullView.toggleDetails() }
            else { self.model.activateFocusApp() }
        }
        fullView.onJump = { [weak self] in self?.model.activateFocusApp() }
        fullView.onPill = { [weak self] label in
            guard let self else { return }
            let mode: Answerer.Mode
            if self.model.mood == .waiting, let card = self.model.detailInfo().0?.pending.last, card.tool == "AskUserQuestion" {
                mode = card.questionCount == 1 && !card.multiSelect ? .cardSubmit : .cardSelect
            } else {
                mode = .button          // a next-step box button: pressing it is the whole answer
            }
            Answerer.press(label, mode: mode) { [weak self] in self?.model.activateFocusApp() }   // not finished → jump to Claude
        }
        fullView.onLongPress = { [weak self] in self?.fullView.toggleDetails() }

        bar = NSTouchBar()
        bar.delegate = self
        bar.defaultItemIdentifiers = [mainId]

        let tray = NSCustomTouchBarItem(identifier: trayId)
        tray.view = trayView
        PrivateTouchBar.addSystemTrayItem(tray)
        PrivateTouchBar.setControlStripPresence(trayId, true)
        PrivateTouchBar.showCloseBox(false)   // no ✕: hide the bar from the menu bar icon instead

        setupMenuBar()

        model.onMoodChange = { [weak self] m in
            guard let self, !self.steppedAside else { return }
            if self.keepShowing || (self.autoShow && m != .idle) { self.showBar() }
        }
        // Asleep (off the Touch Bar, no drawing) while neither the Claude app nor any Claude Code
        // session is around. macOS says when Claude opens or quits; sessions are checked now and then.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.bundleIdentifier == ChatWatcher.bundleID { self?.updateDormant() }
            }
        }
        updateDormant()
    }

    private(set) var dormant = false
    private var dormantTimer: Timer?

    private static var claudeAppOpen: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: ChatWatcher.bundleID).isEmpty
    }

    /// Wakes him onto the Touch Bar when Claude is around (saying hello), and puts him away when
    /// it isn't (after saying goodbye).
    private func updateDormant() {
        let away = !Self.claudeAppOpen && !StatusModel.anySessions
        if away, !dormant, model.byeAt == nil {
            guard timer != nil, !model.touchBarIsOff, !steppedAside else { goDormant(); return }
            model.helloAt = nil
            model.byeLead = Renderer.byeLead(model.scene())
            model.byeAt = CACurrentMediaTime()                  // finish up, wave goodbye, then go
            DispatchQueue.main.asyncAfter(deadline: .now() + model.byeLead + byeDuration + 0.15) { [weak self] in
                guard let self, self.model.byeAt != nil else { return }
                self.model.byeAt = nil
                if !Self.claudeAppOpen && !StatusModel.anySessions { self.goDormant() }
                else { self.model.helloAt = CACurrentMediaTime() }    // came straight back
            }
        } else if !away, model.byeAt != nil {                   // reopened mid-goodbye
            model.byeAt = nil
            model.helloAt = CACurrentMediaTime()
        } else if !away, dormant || timer == nil {
            dormant = false
            dormantTimer?.invalidate(); dormantTimer = nil
            PrivateTouchBar.setControlStripPresence(trayId, true)
            PrivateTouchBar.showCloseBox(false)
            model.tick()
            model.helloAt = CACurrentMediaTime()
            showBar()
            setFrameRate(20)
        }
    }

    private func goDormant() {
        dormant = true
        model.byeAt = nil
        timer?.invalidate(); timer = nil; fps = 0
        PrivateTouchBar.dismiss(bar)
        PrivateTouchBar.setControlStripPresence(trayId, false)
        model.plant.save()
        if dormantTimer == nil {                 // a Claude Code session in a terminal wakes him too
            dormantTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.updateDormant() }
        }
    }

    /// 20 fps while the Touch Bar is lit (the pixel art steps anyway, and frames that come out
    /// identical are never sent); 2 checks a second, with no drawing, once it has gone dark.
    private var fps: Double = 0
    private var frameN = 0
    private func setFrameRate(_ f: Double) {
        guard f != fps else { return }
        fps = f
        timer?.invalidate()
        timer = Timer(timeInterval: 1.0 / f, repeats: true) { [weak self] _ in self?.frame() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func frame() {
        model.tick()
        frameN += 1
        if frameN % 40 == 0, !Self.claudeAppOpen, model.sessions.isEmpty { updateDormant() }  // last session closed
        if timer == nil { return }
        checkScreenshot()
        if model.touchBarIsOff {                       // nothing on the bar to see: don't draw
            setFrameRate(2)
            return
        }
        setFrameRate(20)
        fullView.renderFrame()
        if frameN % 2 == 0 { trayView.renderFrame() }  // the minimized button is tiny: 10 fps is plenty
    }

    @objc func showBar() { PrivateTouchBar.present(bar, trayId: trayId) }
    @objc func hideBar() { PrivateTouchBar.minimize(bar) }

    @objc private func toggleKeep(_ sender: NSMenuItem) {
        keepShowing.toggle()
        sender.state = keepShowing ? .on : .off
        if keepShowing { showBar() }
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier id: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard id == mainId else { return nil }
        let item = NSCustomTouchBarItem(identifier: id)
        item.view = fullView
        return item
    }

    // MARK: Menu bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = Self.menuIcon()
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Show on Touch Bar", action: #selector(showBar), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Hide from Touch Bar", action: #selector(hideBar), keyEquivalent: "").target = self
        keepItem.action = #selector(toggleKeep(_:))
        keepItem.target = self
        keepItem.state = keepShowing ? .on : .off
        menu.addItem(keepItem)
        let auto = menu.addItem(withTitle: "Pop up when status changes", action: #selector(toggleAuto(_:)), keyEquivalent: "")
        auto.target = self
        auto.state = autoShow ? .on : .off
        menu.addItem(.separator())
        let previewMenu = NSMenu()
        for (title, m) in [("Idle", Mood.idle), ("Building", .working), ("Needs you", .waiting), ("Done + flag", .done)] {
            let it = previewMenu.addItem(withTitle: title, action: #selector(preview(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = m.rawValue
        }
        let p = menu.addItem(withTitle: "Preview animation", action: nil, keyEquivalent: "")
        menu.setSubmenu(previewMenu, for: p)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Refresh limits", action: #selector(refreshLimits), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit Touchbar Claude", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        // Hidden by default; bring it back with: defaults write com.touchbarclaude.app showMenuBarIcon -bool true
        statusItem.isVisible = UserDefaults.standard.bool(forKey: "showMenuBarIcon")
    }

    func menuWillOpen(_ menu: NSMenu) {
        let s = model.scene()
        statusLine.title = "\(s.title.trimmingCharacters(in: CharacterSet(charactersIn: "."))) — \(s.subtitle)"
    }

    @objc private func toggleAuto(_ sender: NSMenuItem) {
        autoShow.toggle()
        sender.state = autoShow ? .on : .off
    }

    @objc private func preview(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let m = Mood(rawValue: raw) else { return }
        showBar()
        model.startPreview(m)
    }

    private static func menuIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 26, height: 18), flipped: true) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            Renderer.draw(c, bounds: r.insetBy(dx: 0, dy: 0), scene: Scene(mood: .idle, t: 0, title: "", subtitle: ""), compact: true)
            return true
        }
        return img
    }
}

// `TouchbarClaude --version` style CLI flags are not needed; just run the app.
// One copy at a time (the login item and Claude Code's hook can both start him).
let me = ProcessInfo.processInfo.processIdentifier
if NSRunningApplication.runningApplications(withBundleIdentifier: "com.touchbarclaude.app")
    .contains(where: { $0.processIdentifier != me }) { exit(0) }
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
