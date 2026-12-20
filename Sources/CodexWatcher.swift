import Cocoa
import ApplicationServices

/// Watches the Codex app (ChatGPT's desktop app, wherever its agent actually runs) so Codex's
/// little buddy can work alongside Clawd. While Codex is working, the app shows a Stop button
/// in the chat; it reads only that, through Accessibility.
final class CodexWatcher {
    static let shared = CodexWatcher()
    static let bundleID = "com.openai.codex"

    enum Mood: Int { case idle, working, done }
    struct State { var mood: Mood; var since: Double; var shownAt: Double }

    /// nil while the app isn't open. Times are CACurrentMediaTime().
    private(set) var state: State?
    /// When the app closed, so he can sink away instead of vanishing.
    private(set) var goneAt: Double?
    static let doneHold = Renderer.codexDoneHold

    private let queue = DispatchQueue(label: "codex-watcher", qos: .utility)
    private var busy = false
    private var lastCheck = 0.0
    private var primed = Set<pid_t>()
    private var working = false

    func tick() {
        let now = CACurrentMediaTime()
        guard !busy, now - lastCheck >= 1.0 else { return }
        lastCheck = now
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first else {
            if state != nil { state = nil; goneAt = now; working = false }
            return
        }
        if state == nil { state = State(mood: .idle, since: now, shownAt: now); goneAt = nil }
        if state!.mood == .done, now - state!.since > Self.doneHold { state!.mood = .idle; state!.since = now }
        guard AXIsProcessTrusted() else { return }
        busy = true
        let pid = app.processIdentifier
        queue.async {
            let on = self.stopButtonShowing(pid)
            DispatchQueue.main.async {
                self.busy = false
                guard on != self.working, self.state != nil else { return }
                self.working = on
                self.state!.mood = on ? .working : .done
                self.state!.since = CACurrentMediaTime()
            }
        }
    }

    private func stopButtonShowing(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if !primed.contains(pid) {
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            primed.insert(pid)
        }
        for web in AX.webAreas(app) {
            // Exactly "Stop": the app also has "Stop all background terminals", which isn't this.
            if AX.search(web, "AXButtonSearchKey").contains(where: { AX.label($0)?.lowercased() == "stop" }) { return true }
        }
        return false
    }
}
