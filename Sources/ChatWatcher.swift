import Cocoa
import ApplicationServices

/// Watches the Claude desktop app for work that runs no Claude Code hooks on this Mac:
///  - regular chats: while Claude is writing a reply, the app shows a stop button;
///  - Code sessions running somewhere else (another computer through Remote Control, or the
///    cloud): the Code tab's sidebar labels each session, e.g. "Fix the build Running Remote
///    Control · Connected".
/// Clawd finds both through Accessibility (the same permission tap-to-answer uses). Reads only
/// button and sidebar labels, never the conversation. Without Accessibility it does nothing.
final class ChatWatcher {
    static let shared = ChatWatcher()
    static let bundleID = "com.anthropic.claudefordesktop"

    /// What a chat looks like to StatusModel: replying now, or finished at `doneAt`.
    private(set) var replying = false
    private(set) var startedAt = 0.0
    private(set) var doneAt = 0.0

    /// Sessions running elsewhere, by title: when they started, and when they finished.
    private var remoteRunning: [String: Double] = [:]
    private var remoteDone: [String: (start: Double, end: Double)] = [:]

    private let queue = DispatchQueue(label: "chat-watcher", qos: .utility)
    private var busy = false
    private var lastCheck = 0.0
    private var primed = Set<pid_t>()

    /// Called from the main loop; checks at most once a second, off the main thread.
    func tick() {
        let now = CACurrentMediaTime()
        guard !busy, now - lastCheck >= 1.0, AXIsProcessTrusted() else { return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first else {
            if replying { set(false) }
            update(running: [])
            return
        }
        lastCheck = now; busy = true
        let pid = app.processIdentifier
        queue.async {
            let (stop, running) = self.scan(pid)
            DispatchQueue.main.async {
                self.busy = false
                if stop != self.replying { self.set(stop) }
                self.update(running: running)
            }
        }
    }

    /// The chat and any sessions running elsewhere, as sessions, so they drive his moods like a
    /// Claude Code session on this Mac does.
    var sessions: [StatusModel.Session] {
        let now = Date().timeIntervalSince1970
        var out: [StatusModel.Session] = []
        if replying {
            out.append(.init(id: "claude-app-chat", state: "working", since: startedAt, workStart: startedAt, updated: now, tool: ""))
        } else if doneAt > 0, now - doneAt < StatusModel.doneHold {
            out.append(.init(id: "claude-app-chat", state: "done", since: doneAt, workStart: startedAt, updated: doneAt, tool: ""))
        }
        for (title, start) in remoteRunning {
            out.append(.init(id: Self.remotePrefix + title, state: "working", since: start, workStart: start, updated: now, tool: ""))
        }
        for (title, d) in remoteDone where now - d.end < StatusModel.doneHold {
            out.append(.init(id: Self.remotePrefix + title, state: "done", since: d.end, workStart: d.start, updated: d.end, tool: ""))
        }
        return out
    }

    static let remotePrefix = "remote:"

    private func set(_ on: Bool) {
        let now = Date().timeIntervalSince1970
        replying = on
        if on { startedAt = now } else { doneAt = now }
    }

    private func update(running: [String]) {
        let now = Date().timeIntervalSince1970
        for t in running where remoteRunning[t] == nil { remoteRunning[t] = now; remoteDone[t] = nil }
        for (t, start) in remoteRunning where !running.contains(t) {
            remoteRunning[t] = nil
            remoteDone[t] = (start, now)
        }
        remoteDone = remoteDone.filter { now - $0.value.end < StatusModel.doneHold }
    }

    /// Labels Claude uses for the stop button while a reply is coming in.
    static func isStop(_ label: String) -> Bool {
        let l = label.lowercased()
        return l == "stop" || l.hasPrefix("stop response") || l.hasPrefix("stop generating")
    }

    /// A Code tab sidebar link, e.g. "Fix the build Running Remote Control · Connected": the
    /// title of a session running away from this Mac, or nil. Sessions on this Mac have no place
    /// after their name, and their hooks already cover them.
    static func remoteRunningTitle(_ label: String) -> String? {
        var rest = label
        if let r = rest.range(of: " Remote Control", options: .backwards) { rest = String(rest[..<r.lowerBound]) }
        else if rest.hasSuffix(" Cloud") { rest = String(rest.dropLast(6)) }
        else { return nil }
        guard rest.hasSuffix(" Running") else { return nil }
        return String(rest.dropLast(8))
    }

    private func scan(_ pid: pid_t) -> (stop: Bool, running: [String]) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if !primed.contains(pid) {
            // Electron builds its web page's accessibility tree only once something asks for it.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            primed.insert(pid)
        }
        var stop = false, running: [String] = []
        for web in AX.webAreas(app) {
            let title = AX.attr(web, kAXTitleAttribute) as? String ?? ""
            if title.hasSuffix("Claude Code") {
                for link in AX.search(web, "AXLinkSearchKey") {
                    if let t = AX.label(link).flatMap(Self.remoteRunningTitle), !running.contains(t) { running.append(t) }
                }
            } else if AX.search(web, "AXButtonSearchKey").contains(where: { AX.label($0).map(Self.isStop) ?? false }) {
                stop = true
            }
        }
        return (stop, running)
    }
}

/// Small Accessibility helpers shared by the app watchers.
enum AX {
    static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    static func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    static func role(_ e: AXUIElement) -> String { attr(e, kAXRoleAttribute) as? String ?? "" }
    static func label(_ e: AXUIElement) -> String? {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute] {
            if let s = attr(e, key) as? String, !s.isEmpty { return s }
        }
        return nil
    }

    /// The web pages inside an Electron app's windows (they sit a few levels down).
    static func webAreas(_ app: AXUIElement) -> [AXUIElement] {
        var out: [AXUIElement] = []
        var level = (attr(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for _ in 0..<20 where !level.isEmpty {
            var next: [AXUIElement] = []
            for e in level {
                if role(e) == "AXWebArea" { out.append(e) } else { next += children(e) }
            }
            level = next
        }
        return out
    }

    /// Asks the page for its buttons or links directly (fast, like VoiceOver's rotor).
    static func search(_ web: AXUIElement, _ key: String) -> [AXUIElement] {
        let pred: [String: Any] = ["AXSearchKey": key, "AXResultsLimit": 600,
                                   "AXDirection": "AXDirectionNext", "AXImmediateDescendantsOnly": false]
        var v: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(web, "AXUIElementsForSearchPredicate" as CFString,
                                                         pred as CFDictionary, &v) == .success else { return [] }
        return v as? [AXUIElement] ?? []
    }
}
