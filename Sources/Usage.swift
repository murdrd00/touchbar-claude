import Foundation

/// Fetches account-wide plan limits (5-hour + weekly) by asking Claude Code itself:
/// `claude -p /cost` is a local command (no prompt is sent, nothing counts against your limits)
/// that prints both percentages and when they reset. Works with no terminal session open.
///
/// Clawd never touches the Keychain. Reading Claude Code's login from there made macOS ask for
/// your password again every time Claude Code renewed it (a renewal rewrites the item and
/// forgets "Always Allow"). Running `claude` also keeps that login renewed, by Claude Code.
///
/// Results are written to ~/.claude/claudebar/status/oauth-usage.json in the same shape Claude Code
/// passes to status lines, so Limits.read() picks them up like any other status file.
final class UsageFetcher {
    static let shared = UsageFetcher()

    private let interval: TimeInterval = 5 * 60

    private var timer: Timer?
    private var busy = false
    private(set) var lastError: String?
    private(set) var lastSuccess: Date?

    private var outURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/claudebar/status/oauth-usage.json")
    }

    func start() {
        fetch()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.fetch() }
    }

    /// "Refresh limits" in the menu.
    func retry() { fetch() }

    func fetch() {
        guard !busy else { return }
        guard let claude = Self.claudePath else { finish(error: "claude command not found"); return }
        busy = true
        DispatchQueue.global(qos: .utility).async {
            guard let text = Self.run(claude, ["-p", "/cost", "--no-session-persistence"]) else {
                self.finish(error: "claude -p /cost failed"); return
            }
            guard self.save(Self.parse(text)) else {
                self.finish(error: text.contains("/login") ? "no Claude Code login (run claude, then /login)"
                                                          : "no limits in claude -p /cost"); return
            }
            DispatchQueue.main.async { self.lastSuccess = Date(); self.lastError = nil }
            self.finish()
        }
    }

    private func finish(error: String? = nil) {
        DispatchQueue.main.async {
            self.busy = false
            if let error { self.lastError = error; NSLog("TouchbarClaude usage: %@", error) }
        }
    }

    // MARK: Running claude

    private static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/claudebar")
        var env = ProcessInfo.processInfo.environment
        env["CLAUDEBAR_SKIP"] = "1"                  // our hook ignores this run: it's not a session
        p.environment = env
        let pipe = Pipe()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit(); killer.cancel()
        return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }

    static var claudePath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // MARK: Parsing

    /// Reads lines like
    ///   Current session: 42% used · resets Dec 1 at 6:29pm (America/New_York)
    ///   Current week (all models): 90% used · resets Dec 3 at 11:59am (America/New_York)
    static func parse(_ text: String) -> [String: [String: Any]] {
        var limits: [String: [String: Any]] = [:]
        for line in text.split(separator: "\n").map(String.init) {
            let key: String
            if line.hasPrefix("Current session") { key = "five_hour" }
            else if line.hasPrefix("Current week (all models)") { key = "seven_day" }
            else { continue }
            guard let m = line.range(of: #"(\d+(?:\.\d+)?)% used"#, options: .regularExpression),
                  let pct = Double(line[m].dropLast(6)) else { continue }
            var w: [String: Any] = ["used_percentage": pct]
            if let r = line.range(of: "resets "), let d = parseReset(String(line[r.upperBound...])) {
                w["resets_at"] = d.timeIntervalSince1970
            }
            limits[key] = w
        }
        return limits
    }

    /// "Dec 1 at 6:29pm (America/New_York)", "Dec 3 at 12pm (…)" or just "6pm (…)" for today.
    static func parseReset(_ s: String, now: Date = Date()) -> Date? {
        var str = s.trimmingCharacters(in: .whitespaces)
        var tz = TimeZone.current
        if let open = str.firstIndex(of: "("), let close = str.firstIndex(of: ")"), open < close {
            if let z = TimeZone(identifier: String(str[str.index(after: open)..<close])) { tz = z }
            str = String(str[..<open]).trimmingCharacters(in: .whitespaces)
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = tz
        f.amSymbol = "am"; f.pmSymbol = "pm"
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        for fmt in ["MMM d 'at' h:mma", "MMM d 'at' ha", "MMM d, yyyy 'at' h:mma", "MMM d, yyyy 'at' ha"] {
            f.dateFormat = fmt
            guard let d = f.date(from: str) else { continue }
            if fmt.contains("yyyy") { return d }
            // No year given: the next such date from now (resets are always in the future).
            var c = cal.dateComponents([.month, .day, .hour, .minute], from: d)
            c.year = cal.component(.year, from: now)
            guard var out = cal.date(from: c) else { return nil }
            if out < now.addingTimeInterval(-86400) { c.year! += 1; out = cal.date(from: c) ?? out }
            return out
        }
        for fmt in ["h:mma", "ha"] {
            f.dateFormat = fmt
            guard let d = f.date(from: str) else { continue }
            let hm = cal.dateComponents([.hour, .minute], from: d)
            guard var out = cal.date(bySettingHour: hm.hour ?? 0, minute: hm.minute ?? 0, second: 0, of: now) else { return nil }
            if out < now { out = cal.date(byAdding: .day, value: 1, to: out) ?? out }
            return out
        }
        return nil
    }

    private func save(_ limits: [String: [String: Any]]) -> Bool {
        guard !limits.isEmpty else { return false }
        let doc: [String: Any] = ["rate_limits": limits, "source": "claude-cost",
                                  "fetched_at": Date().timeIntervalSince1970]
        guard let data = try? JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted]) else { return false }
        try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: outURL, options: .atomic)
        return true
    }
}
