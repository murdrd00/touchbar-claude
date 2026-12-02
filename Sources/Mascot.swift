import Cocoa
import QuartzCore

// The mascot is built only from rectangles (same idea as the Codrops article), in a
// 1-unit grid where the body spans x 6...100 and the feet touch the ground at y = 84.
// Everything is drawn procedurally every frame from the current mood + elapsed time.

enum Mood: String { case idle, working, waiting, done }

struct ArmPose { var dx: CGFloat = 0; var dy: CGFloat = 0; var rot: CGFloat = 0 }
enum EyeStyle { case normal, focused, happy }

struct Pose {
    var gx: CGFloat = 0, gy: CGFloat = 0
    var bodyDX: CGFloat = 0, bodyDY: CGFloat = 0, bodyRot: CGFloat = 0, bodySY: CGFloat = 1
    var eyeDX: CGFloat = 0, eyeDY: CGFloat = 0, blink: CGFloat = 1, eyes: EyeStyle = .normal
    var lArm = ArmPose(), rArm = ArmPose()
    var legRot: [CGFloat] = [0, 0, 0, 0]
    var legSY: [CGFloat] = [1, 1, 1, 1]
    var legLift: [CGFloat] = [0, 0, 0, 0]
    var rArmHidden = false
    var rArmReach: CGFloat = 0    // extra arm length out to the right (the arm stays rooted in the body)
    var legUpperDX: CGFloat = 0
    var legHipPivot = false       // walking: legs swing from the hip (and get clipped by the ground)   // two-part legs: feet stay planted, the upper part sways with the body
}

struct Scene {
    var mood: Mood
    var t: Double          // seconds since this mood started
    var title: String
    var subtitle: String
    var options: [String] = []   // choice-card answers, drawn as pills (display only)
    var sleep: Double = -1       // seconds since he started nodding off (Touch Bar dimming); < 0 awake
    var wake: Double = -1        // seconds since he woke up, during the wake-up animation; < 0 otherwise
    var seed: Int = 0            // picks which idle acts he does; new each time his mood changes
    var hour: Int = 12           // local hour, for time-of-day acts and the plant
    var tool = ""                // working: the tool Claude is running right now ("" = thinking)
    var prevTool = ""            // the one before, so he can blend from one activity to the next
    var toolT: Double = 99       // seconds since the tool changed
    var ideaIntro = false        // done: finished while thinking, so a lightbulb moment comes first
    var doneLeft: Double = 99    // done: seconds until it hands back to idle (he puts the flag away first)
    var plantSpecies = 0         // today's plant
    var plantGrowth: Double = 1  // 0 = a sprout in a pot ... 1 = in bloom
    var plantPopT: Double = 99   // seconds since it last grew a stage (a little pop)
    var hello: Double = -1       // seconds into "Hello!" (Claude just opened); < 0 otherwise
    var bye: Double = -1         // seconds into "Bye!" (Claude closed; he leaves after it); < 0 otherwise
}

/// He pops up out of the ground and waves.
let helloDuration = 2.2
/// He waves, then hops down into the ground and is gone (after finishing what he was doing:
/// see Renderer.byeLead).
let byeDuration = 1.55

/// Waving hello or goodbye: right arm up, swinging, happy eyes (like the idle wave).
private func greetPose(_ x: Double, _ k: Double, t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    p.rArm.dy = CGFloat(-24 * k); p.rArm.dx = CGFloat(5 * k)
    p.rArm.rot = CGFloat(-25 * k + 22 * k * sin(x * 11))
    p.bodyRot = CGFloat(1.5 * k * sin(x * 5.5))
    if k > 0.3 { p.eyes = .happy }
    return p
}

// MARK: - Geometry & palette

private enum G {
    // Same proportions as the reference (Codrops article): one ~11-unit "pixel" grid.
    // Outer legs line up with the body's edges; arms are leg-width blocks on each side.
    static let body = CGRect(x: 11, y: 0, width: 85, height: 60)
    // Hands are 22x22 squares centred on the body edge: at rest half is tucked inside the
    // body (11 wide showing); when an arm moves, the whole square swings out.
    static let lArm = CGRect(x: 0, y: 22, width: 22, height: 22)
    static let rArm = CGRect(x: 85, y: 22, width: 22, height: 22)
    static let lPivot = CGPoint(x: 11, y: 33)
    static let rPivot = CGPoint(x: 96, y: 33)
    static let eyeX: [CGFloat] = [20, 76]
    static let eyeY: CGFloat = 12, eyeSize: CGFloat = 11
    static let legX: [CGFloat] = [11, 32, 64, 85]
    static let legW: CGFloat = 11, hip: CGFloat = 60, ground: CGFloat = 86
    static let bodyPivot = CGPoint(x: 53.5, y: 60)
    // vertical units visible in the bar: -21 ... 89
    static let viewTop: CGFloat = -21, viewUnits: CGFloat = 110
}

private func rgb(_ v: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

private enum C {
    static let clay = rgb(0xD97757)
    static let eye = rgb(0x2A1B16)
    static let wood = rgb(0x8A5A3B)
    static let steel = rgb(0xA7AFB8)
    static let steelDark = rgb(0x7D858F)
    static let brick = rgb(0xC9B8A6)
    static let brickNew = rgb(0xF0DCC4)
    static let pole = rgb(0xD9D4CB)
    static let gold = rgb(0xF2C14E)
    static let ink = rgb(0x1E1E1E)
    static let flagDark = rgb(0x4A4A4A)   // visible on the black Touch Bar
    static let paper = rgb(0xF4F1EA)
    static let leaf = rgb(0x7CC46B)
    static let leafDark = rgb(0x4E9A45)
    static let pot = rgb(0xB46A4C)
    static let pink = rgb(0xF08FB8)
    static let potDark = rgb(0x8E4F37)
    static let leafBright = rgb(0xB5E39A)
    static let tulip = rgb(0xE0565B)
    static let tulipDark = rgb(0xB83F48)
    static let roseDark = rgb(0x9A2C38)
    static let cactus = rgb(0x5FAE7A)
    static let cactusDark = rgb(0x468E60)
    static let sage = rgb(0x8FAE8B)
    static let lav = rgb(0xB39AE8)
    static let lavDark = rgb(0x8466C9)
    static let coffee = rgb(0x6B4430)
    static let lens = rgb(0x15151A)
    static let bug = rgb(0x6FB7E8)
    static let cap = rgb(0x5B7FD6)        // nightcap
    static let capDark = rgb(0x4767B8)    // its stripe
    static let confetti: [CGColor] = [0xD97757, 0xF2C14E, 0x6FB7E8, 0x8BD17C, 0xE86FA8, 0xF4F1EA].map(rgb)
}

// MARK: - Easing / helpers (GSAP-style)

private func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp01((t - a) / (b - a)) }
private func power2Out(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
/// Overshoots a little past 1 before settling: for things that pop into place.
private func backOut(_ x: Double) -> Double { let y = x - 1; return 1 + 2.4 * y * y * y + 1.4 * y * y }
private func power2InOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
private func power3In(_ x: Double) -> Double { x * x * x }
private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func rad(_ deg: CGFloat) -> CGFloat { deg * .pi / 180 }
private func fmod(_ a: Double, _ b: Double) -> Double { let r = a.truncatingRemainder(dividingBy: b); return r < 0 ? r + b : r }

/// Tiny deterministic RNG so particles look random but stay stable frame to frame.
private struct LCG {
    var s: UInt64
    init(_ seed: Int) { s = UInt64(truncatingIfNeeded: seed &* 2654435761 &+ 1013904223) | 1 }
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double((s >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
    }
}

// MARK: - Poses per mood

private func breathe(_ p: inout Pose, _ t: Double) {
    let b = sin(t * 2 * .pi / 2.8)
    p.bodySY = 1 + 0.02 * CGFloat(b)
    p.lArm.dy -= 0.7 * CGFloat(b)
    p.rArm.dy -= 0.7 * CGFloat(b)
}

private func blink(_ p: inout Pose, _ t: Double) {
    let bt = fmod(t, 3.7)
    if bt > 3.56 || (Int(t / 3.7) % 3 == 2 && bt > 3.30 && bt < 3.42) { p.blink = 0.15 }
}

/// Lean left (k < 0) or right (k > 0): eyes, body and legs move in one beat.
private func lean(_ p: inout Pose, _ k: Double) {
    let a = CGFloat(abs(k)), s: CGFloat = k < 0 ? -1 : 1
    p.eyeDX += 3 * s * a
    p.bodyRot += 3 * s * a
    p.bodyDX += 3 * s * a
    p.bodyDY -= 5 * a
    let rot: [CGFloat] = k < 0 ? [-7, -8, -8, -9] : [9, 8, 8, 7]
    let sy: [CGFloat] = k < 0 ? [0.35, 0.3, 0.2, 0.15] : [0.15, 0.2, 0.3, 0.35]
    for i in 0..<4 { p.legRot[i] += rot[i] * a; p.legSY[i] += sy[i] * a }
}

// Idle, based on the "Walking Claude" clip: look around (lean left, lean right), look down,
// a small hop, then a crouched scuttle to the right where the lowered body pushes the legs
// into the ground clip so only stubs show. Then the same on the other side, walking back.
private let walkDistance: CGFloat = 70
private let lookDuration = 3.4     // lean L, lean R, settle, look down, hop
private let walkDuration = 1.5
private let restDuration = 0.6      // short pause before looking around (walk starts at 4 s)
private let restAfterWalk = 1.8    // breathe and blink after arriving
private let idleHalf = restDuration + lookDuration + walkDuration + restAfterWalk
private let idleLoop = idleHalf * 2

private func power3InOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
private func sineOut(_ x: Double) -> Double { sin(x * .pi / 2) }
private func power1InOut(_ x: Double) -> Double { power2InOut(x) * 0.5 + x * 0.5 }

/// One look-around-and-walk half of the idle routine, u seconds in, heading right (or back left).
private func halfPose(_ u: Double, goingBack: Bool, t: Double) -> Pose {
    var p = Pose()
    let dir: CGFloat = goingBack ? -1 : 1         // walking direction for this half
    let startX: CGFloat = goingBack ? walkDistance : 0
    p.gx = startX

    if u < restDuration {
        // Quiet moment: breathe and blink.
        breathe(&p, u)
        blink(&p, t)
        return p
    }
    let v = u - restDuration
    if v < lookDuration {
        // Lean left, hold; lean right, hold; settle with eyes down; hop.
        var k = 0.0
        if v < 1.0 { k = -power2Out(seg(v, 0, 0.35)) }
        else if v < 2.0 { k = lerp(-1, 1, power2InOut(seg(v, 1.0, 1.35))) }
        else { k = 1 - power2Out(seg(v, 2.0, 2.3)) }
        lean(&p, k)
        if v < 2.3 { blink(&p, t) }
        if v >= 2.3 { p.eyeDY = CGFloat(4 * power2Out(seg(v, 2.3, 2.45))) }  // look down
        if v >= 2.55 && v < 2.65 {                                           // crouch, gathering
            let c = power3In(seg(v, 2.55, 2.65))
            p.bodyDY = CGFloat(8 * c); p.lArm.dy = CGFloat(4 * c); p.rArm.dy = CGFloat(4 * c)
        } else if v >= 2.65 && v < 3.15 {                                    // the hop
            let h = v < 2.9 ? sineOut(seg(v, 2.65, 2.9)) : 1 - power3In(seg(v, 2.9, 3.15))
            p.gy = CGFloat(-14 * h)
            p.gx += dir * CGFloat(6 * seg(v, 2.65, 3.15))
        } else if v >= 3.15 {                                                // land low into the walk
            let c = power2Out(seg(v, 3.15, 3.4))
            p.gx += dir * 6
            p.bodyDY = CGFloat(9 * c); p.lArm.dy = CGFloat(-2 * c); p.rArm.dy = CGFloat(-2 * c)
            p.legHipPivot = true
            p.eyeDY = CGFloat(4 * (1 - c))
            p.eyeDX = 4 * dir * CGFloat(c)
        }
        return p
    }
    // Crouched scuttle: the body stays low, legs swing from the hip in alternating pairs.
    let w = v - lookDuration
    if w < walkDuration {
        let prog = power1InOut(seg(w, 0, walkDuration - 0.2))
        p.gx += dir * (6 + (walkDistance - 6) * CGFloat(prog))
        p.legHipPivot = true
        let phase = w / 0.26 * 2 * .pi
        let standUp = seg(w, walkDuration - 0.2, walkDuration)
        let low = 9 * (1 - power2Out(standUp))
        p.bodyDY = CGFloat(low + 1.5 * abs(sin(phase)) * (1 - standUp))
        p.eyeDX = 4 * dir
        for i in 0..<4 {
            let s = sin(phase + (i % 2 == 0 ? 0 : .pi)) * (1 - standUp)
            // Alternate pairs: one pair lifts clear of the ground while the other is planted.
            // (The legs reach below the ground while crouched, so lift from the crouch depth.)
            let up: CGFloat = s > 0.15 ? 7 : 0
            p.legLift[i] = CGFloat(low) + up
        }
        p.lArm.dy = CGFloat(-2 * (1 - standUp)); p.rArm.dy = p.lArm.dy
    } else {
        p.gx = startX + dir * walkDistance
        breathe(&p, w - walkDuration)
        blink(&p, t)
    }
    return p
}

// MARK: - Working activities (what he does depends on the tool Claude is running)

enum Activity { case thinking, edit, read, search, bash, web, agent, plan, tool }

func activity(for tool: String) -> Activity {
    switch tool {
    case "": return .thinking
    case "Edit", "MultiEdit", "Write", "NotebookEdit": return .edit
    case "Read": return .read
    case "Grep", "Glob", "LS", "ToolSearch": return .search
    case "Bash", "BashOutput", "KillShell": return .bash
    case "WebFetch", "WebSearch": return .web
    case "Task", "Agent": return .agent
    case "TodoWrite": return .plan
    default: return tool.hasSuffix("update_plan") ? .plan : .tool
    }
}

private func activityPose(_ a: Activity, _ t: Double) -> Pose {
    switch a {
    case .edit, .agent: return workingPose(t)
    case .thinking: return thinkPose(t)
    case .read: return readPose(t)
    case .search: return searchPose(t)
    case .bash: return bashPose(t)
    case .web: return webPose(t)
    case .plan: return planPose(t)
    case .tool: return toolboxPose(t)
    }
}

/// Hand up by his cheek, eyes up, a little scratch now and then, and an "idea!" every few seconds.
private func thinkPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    p.rArm.dy = CGFloat(-14 + sin(t * 2)); p.rArm.dx = 2; p.rArm.rot = -15
    let u = fmod(t, 5)
    if u > 1.6 && u < 2.2 { p.rArm.dy += CGFloat(2 * sin(t * 30)) }       // scratches his head
    p.eyeDX = CGFloat(3 * cos(t * 0.7)); p.eyeDY = -3
    return p
}

/// How long putting the flag away takes, at the very end of "Done!".
let flagAwayDuration = 0.9

/// The lightbulb moment that ends a think, just before "Done!".
let ideaDuration = 1.0
private func ideaPose(_ t: Double) -> Pose {
    var p = thinkPose(0.3)
    p.blink = 1.2; p.eyeDY = -4; p.eyeDX = 2                            // eyes wide: got it!
    p.gy = CGFloat(-4 * sin(.pi * seg(t, 0.05, 0.4)))                    // a little hop
    return p
}

/// Time on the Done celebration's own clock (it starts after the lightbulb moment, if any).
private func doneTime(_ sc: Scene) -> Double { sc.t - (sc.ideaIntro ? ideaDuration : 0) }

private func readPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    p.eyeDY = 3; p.eyeDX = CGFloat(3 * sin(t * 2.6))
    p.lArm.dx = -3; p.rArm.dx = 3; p.lArm.dy = 4; p.rArm.dy = 4
    return p
}

/// Sweeps a magnifying glass across, eyes following; "found it!" now and then.
private func searchPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    let sweep = sin(t * 1.6)
    p.rArm.dx = CGFloat(6 + 6 * sweep); p.rArm.dy = CGFloat(-1 + 3 * cos(t * 3.2)); p.rArm.rot = CGFloat(-12 * sweep)
    p.eyeDX = CGFloat(2 + 3 * sweep); p.eyeDY = 1
    lean(&p, 0.25 * sweep)
    if fmod(t, 4.5) > 4.0 { p.eyes = .happy }
    return p
}

/// Typing on a keyboard, eyes on the monitor beside him.
private func bashPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    p.eyes = .focused; p.eyeDX = 4; p.eyeDY = 1
    p.lArm.dy = CGFloat(12 - 3 * max(0, sin(t * 18))); p.rArm.dy = CGFloat(12 - 3 * max(0, sin(t * 18 + .pi)))
    p.lArm.dx = 4; p.rArm.dx = -4                                       // hands on the keys
    return p
}

/// Looks around through binoculars.
private func webPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    let look = sin(t * 0.9)
    lean(&p, 0.4 * look)
    p.lArm.dy = -6; p.rArm.dy = -6                                       // holding them up
    return p
}

/// Ticks boxes on a clipboard, pencil moving.
private func planPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    p.eyeDY = 3; p.eyeDX = -1
    let writing = fmod(t, 1.5) < 0.6
    p.rArm.dx = -2; p.rArm.dy = CGFloat(4 + (writing ? 2 * sin(t * 14) : 0)); p.rArm.rot = -8
    return p
}

/// Twists a wrench.
// Toolbox: reaches into a toolbox beside him, pulls out a tool (a different one each time),
// works with it for a bit, then puts it back.
let toolboxPeriod = 3.0
private func toolboxPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t); blink(&p, t)
    let u = fmod(t, toolboxPeriod)
    let reach = min(power2InOut(seg(u, 0, 0.45)), 1 - power2InOut(seg(u, 0.55, 0.85)))
              + min(power2InOut(seg(u, 2.4, 2.65)), 1 - power2InOut(seg(u, 2.75, 3.0)))
    let use = min(power2InOut(seg(u, 0.85, 1.05)), 1 - power2InOut(seg(u, 2.2, 2.4)))
    let w = CGFloat(sin((u - 0.85) * 13))
    p.rArm.dx = CGFloat(15 * reach); p.rArm.dy = CGFloat(34 * reach) - 6 * CGFloat(use)
    p.rArm.rot = CGFloat(25 * reach) + (-12 + 14 * w) * CGFloat(use)
    p.bodyRot = CGFloat(4 * reach) + 0.8 * w * CGFloat(use)
    p.eyeDX = 3; p.eyeDY = CGFloat(4 * reach)
    if use > 0.5 { p.eyes = .focused }
    return p
}

// MARK: - Idle acts
//
// The idle routine alternates "act slots" with look-and-walk halves:
//   [slot at left] [walk right] [slot at right] [walk back] ...
// In a slot he usually does an act (or just breathes); some walks are swapped for a moonwalk,
// a butterfly chase or a ball kick, which end where a normal walk would. Everything is a pure
// function of time, like the rest of his animation, so it stays smooth and repeatable.

enum IdleAct { case stretch, wave, dance, jumpingJacks, watch, coffee, juggle, sneeze, bubblegum, bubbles, shades, nightYawn, water }
enum IdleWalk { case normal, hops, chaseBug, kickBall }

private let actSlot = 4.6
private let idleCycleHalf = actSlot + idleHalf
private let variantDuration = lookDuration + walkDuration     // a fancy walk replaces look + walk

private func actDuration(_ a: IdleAct) -> Double {
    switch a {
    case .stretch: return 2.8
    case .wave: return 2.6
    case .dance: return 3.6
    case .jumpingJacks: return 3.4
    case .watch: return 2.8
    case .coffee: return 3.8
    case .juggle: return 4.2
    case .sneeze: return 2.4
    case .bubblegum: return 4.0
    case .bubbles: return 4.4
    case .shades: return 4.0
    case .nightYawn: return 3.2
    case .water: return 3.6
    }
}

/// The act for slot n, before the "no repeats" rule.
private func rawAct(_ n: Int, seed: Int, hour: Int, roll: inout LCG) -> IdleAct? {
    guard n > 0, roll.next() < 0.75 else { return nil }       // first slot after a change stays calm
    var pool: [(IdleAct, Double)] = [
        (.stretch, 1), (.wave, 1), (.dance, 1), (.jumpingJacks, 0.7), (.watch, 1), (.bubbles, 1),
        (.juggle, 1), (.sneeze, 0.6), (.bubblegum, 0.8)]
    if hour >= 5 && hour < 11 { pool.append((.coffee, 2.5)) }      // morning coffee
    if hour >= 12 && hour < 17 { pool.append((.shades, 1.5)) }     // afternoon shades
    if hour >= 23 || hour < 5 { pool.append((.nightYawn, 2.5)) }   // late-night yawns
    if n % 2 == 1 { pool.append((.water, 1.2)) }                    // the plant is at the right end
    let total = pool.reduce(0) { $0 + $1.1 }
    var pick = roll.next() * total
    for (a, w) in pool { pick -= w; if pick <= 0 { return a } }
    return pool.last?.0
}

private struct IdlePlan { var act: IdleAct?; var walk: IdleWalk }

/// For previews (and checking the drawings): force an act or a walk. nil = normal random routine.
var idlePreviewAct: IdleAct?
var idlePreviewWalk: IdleWalk?

private func idlePlan(_ n: Int, seed: Int, hour: Int) -> IdlePlan {
    if idlePreviewAct != nil || idlePreviewWalk != nil {
        return IdlePlan(act: idlePreviewAct, walk: idlePreviewWalk ?? .normal)
    }
    var roll = LCG(seed &* 31 &+ n &* 977)
    var act = rawAct(n, seed: seed, hour: hour, roll: &roll)
    if n > 0, act != nil {
        var prev = LCG(seed &* 31 &+ (n - 1) &* 977)
        if rawAct(n - 1, seed: seed, hour: hour, roll: &prev) == act { act = rawAct(n, seed: seed, hour: hour, roll: &roll) }
    }
    let w = roll.next()
    var walk = IdleWalk.normal
    if n % 2 == 1 { if w < 0.18 { walk = .hops } else if w < 0.32 { walk = .chaseBug } }       // walking back
    else if n > 0 { if w < 0.16 { walk = .kickBall } else if w < 0.30 { walk = .chaseBug } }   // walking out
    return IdlePlan(act: act, walk: walk)
}

/// Everything the renderer needs for one idle frame.
private struct IdleFrame {
    var pose = Pose()
    var act: IdleAct?
    var actT = 0.0
    var walk = IdleWalk.normal
    var walkT = 0.0
    var startX: CGFloat = 0
    var dir: CGFloat = 1
}

private func idleFrame(_ t: Double, seed: Int, hour: Int) -> IdleFrame {
    let n = Int(floor(max(0, t) / idleCycleHalf))
    let u = max(0, t) - Double(n) * idleCycleHalf
    let goingBack = n % 2 == 1
    var f = IdleFrame()
    f.startX = goingBack ? walkDistance : 0
    f.dir = goingBack ? -1 : 1
    let plan = idlePlan(n, seed: seed, hour: hour)
    if u < actSlot {
        if let a = plan.act, u < actDuration(a) {
            f.act = a; f.actT = u
            f.pose = actPose(a, u, t: t)
        } else {
            breathe(&f.pose, u); blink(&f.pose, t)
        }
        f.pose.gx += f.startX
        return f
    }
    let v = u - actSlot
    if plan.walk != .normal, v >= restDuration, v < restDuration + variantDuration {
        f.walk = plan.walk; f.walkT = v - restDuration
        f.pose = walkVariantPose(plan.walk, f.walkT, from: f.startX, dir: f.dir, t: t)
        return f
    }
    f.pose = halfPose(v, goingBack: goingBack, t: t)
    return f
}

/// 0 → 1 over [0, inEnd], holds, then 1 → 0 over [outStart, outEnd], eased.
private func env(_ x: Double, _ inEnd: Double, _ outStart: Double, _ outEnd: Double) -> Double {
    min(power2InOut(seg(x, 0, inEnd)), 1 - power2InOut(seg(x, outStart, outEnd)))
}

private func actPose(_ a: IdleAct, _ x: Double, t: Double) -> Pose {
    var p = Pose()
    breathe(&p, x)
    blink(&p, t)
    switch a {
    case .stretch:                                    // arms up high, a wiggle, eyes squeezed
        let k = env(x, 0.6, 1.9, 2.5)
        p.lArm.dy = CGFloat(-12 * k); p.rArm.dy = p.lArm.dy
        p.lArm.rot = CGFloat(38 * k); p.rArm.rot = CGFloat(-38 * k)
        let wig = CGFloat(3 * k * sin(x * 16))
        p.lArm.dx = -wig; p.rArm.dx = wig
        p.bodySY = 1 + CGFloat(0.06 * k); p.bodyDY = CGFloat(-2 * k)
        p.blink = CGFloat(lerp(1, 0.15, k))
    case .wave:                                       // faces you, waves one arm, happy eyes
        let k = env(x, 0.4, 2.1, 2.6)
        p.rArm.dy = CGFloat(-24 * k); p.rArm.dx = CGFloat(5 * k)
        p.rArm.rot = CGFloat(-25 * k + 22 * k * sin(x * 11))
        p.bodyRot = CGFloat(1.5 * k * sin(x * 5.5))
        if x > 0.5 && x < 2.1 { p.eyes = .happy }
    case .dance:                                      // side-steps, bounce, arms on the beat
        let e = env(x, 0.3, 3.2, 3.6)
        let b = x * 2 * .pi * 1.5
        p.gy = CGFloat(-4 * abs(sin(b)) * e)
        p.gx = CGFloat(4 * sin(b / 2) * e)
        p.bodyDX = CGFloat(4 * sin(b / 2) * e)
        p.bodyRot = CGFloat(4 * sin(b / 2) * e)
        p.lArm.dy = CGFloat(-12 * max(0, sin(b)) * e); p.rArm.dy = CGFloat(-12 * max(0, -sin(b)) * e)
        if e > 0.3 { p.eyes = .happy }
    case .jumpingJacks:                               // three jumping jacks: arms up and legs out at the top
        let e = env(x, 0.25, 3.0, 3.4)
        let air = max(0, sin(x * 2 * .pi * 1.0 - 0.4)) * e
        p.gy = CGFloat(-10 * air)
        p.bodyDY = CGFloat(3 * (e - air) * 0.6)            // a little dip on each landing
        p.lArm.dy = CGFloat(-18 * air); p.rArm.dy = p.lArm.dy
        p.lArm.rot = CGFloat(40 * air); p.rArm.rot = CGFloat(-40 * air)
        p.legHipPivot = true
        let spread: [CGFloat] = [12, 6, -6, -12]
        for i in 0..<4 { p.legRot[i] = spread[i] * CGFloat(air) }
        if e > 0.5 { p.eyes = .happy }
    case .watch:                                      // raises his wrist, looks, nods, "oh!"
        let k = env(x, 0.45, 2.2, 2.8)
        p.rArm.dy = CGFloat(-12 * k); p.rArm.dx = CGFloat(4 * k); p.rArm.rot = CGFloat(-30 * k)
        p.eyeDX = CGFloat(4 * k); p.eyeDY = CGFloat(2 * k)
        if x > 1.3 && x < 1.55 { p.bodyDY += 2 }
        if x > 1.6 && x < 2.1 { p.blink = 1; p.eyeDY = CGFloat(-1 * k) }
    case .coffee:                                     // mug held in front of his face, lifted to sip
        let hold = env(x, 0.4, 3.3, 3.8)
        let sip = x > 1.0 && x < 2.3 ? sin(.pi * seg(x, 1.0, 2.3)) : 0
        p.lArm.dx = CGFloat(4 * hold); p.rArm.dx = CGFloat(-4 * hold)          // hands round the mug
        p.lArm.dy = CGFloat(8 * hold - 5 * sip); p.rArm.dy = p.lArm.dy
        p.bodyDY += CGFloat(-1.5 * sip); p.bodyRot = CGFloat(-1.5 * sip)       // tips back a touch
        if sip > 0.3 { p.blink = 0.15 }
        if x > 2.3 && x < 3.2 { p.eyes = .happy }
    case .juggle:                                     // hands bob in turn, eyes on the balls
        let e = env(x, 0.3, 3.9, 4.2)
        let b = x * 2 * .pi * 1.8
        p.lArm.dy = CGFloat((-6 * max(0, sin(b)) - 4) * e); p.rArm.dy = CGFloat((-6 * max(0, -sin(b)) - 4) * e)
        p.lArm.dx = CGFloat(-3 * e); p.rArm.dx = CGFloat(3 * e)
        p.eyeDY = CGFloat(-3 * e); p.eyeDX = CGFloat(3 * sin(x * 2 * .pi * 0.9) * e)
    case .bubbles:                                    // holds the wand up to his mouth and blows, twice
        let k = env(x, 0.4, 3.8, 4.4)
        p.rArm.dy = CGFloat(-6 * k); p.rArm.dx = CGFloat(-4 * k)
        let blow = (x > 0.7 && x < 1.3) || (x > 2.2 && x < 2.8)
        if blow { p.eyes = .focused; p.bodyRot = 2; p.bodyDX = 1.5 }
        else { p.eyeDX = CGFloat(4 * k); p.eyeDY = CGFloat(-3 * k) }          // watching them float
    case .sneeze:                                     // wind-up... ACHOO, then shakes it off
        let wind = power2InOut(seg(x, 0.1, 1.0))
        var rot = 0.0
        if x < 1.0 { rot = -4 * wind }
        else if x < 1.18 { rot = lerp(-4, 5, power2Out(seg(x, 1.0, 1.1))) }
        else {                                            // springs back with a little wobble
            let k = seg(x, 1.18, 2.0)
            rot = 5 * (1 - power2Out(k)) * cos(k * 2.6 * .pi)
        }
        p.bodyRot = CGFloat(rot)
        p.bodyDX = CGFloat(rot * 0.25)                     // mostly a nod forward, barely a shove
        p.bodyDY += CGFloat(x >= 1.0 && x < 1.3 ? 2 * sin(.pi * seg(x, 1.0, 1.3)) : 0)
        p.bodyDY = CGFloat(-abs(rot) * 0.3 + (x < 1.0 ? 0.8 * sin(x * 30) * wind : 0))
        if x < 1.0 { p.blink = CGFloat(lerp(1, 0.25, wind)) } else if x < 1.5 { p.blink = 0.1 } else { p.blink = 1 }
    case .bubblegum:                                  // concentrates, the bubble grows... pop
        if x < 2.7 { p.eyes = .focused; p.eyeDY = -1 }
        if x >= 2.7 && x < 3.0 { p.blink = 1.25 }
        if x >= 2.7 { p.bodyDY += CGFloat(-3 * sin(.pi * seg(x, 2.7, 3.1))) }
    case .shades:                                     // puts on sunglasses, cool lean and bob
        let k = env(x, 0.4, 3.4, 4.0)
        lean(&p, 0.35 * k)
        p.gy = CGFloat(-1.5 * abs(sin(x * 2 * .pi * 1.2)) * k)
    case .nightYawn:                                  // a big late-night yawn, then shakes it off
        let yk = seg(x, 0.5, 1.8)
        let yawn = yk > 0 && yk < 1 ? sin(.pi * yk) : 0
        p.bodySY = 1 + CGFloat(0.08 * yawn); p.bodyDY = CGFloat(-4 * yawn)
        p.lArm.dy = CGFloat(-7 * yawn); p.rArm.dy = p.lArm.dy
        p.lArm.rot = CGFloat(25 * yawn); p.rArm.rot = CGFloat(-25 * yawn)
        if x < 0.5 { p.blink = CGFloat(lerp(1, 0.5, seg(x, 0, 0.5))) }
        else if x < 1.8 { p.blink = 0.12 }
        else { p.blink = CGFloat(lerp(0.5, 1, seg(x, 2.4, 3.0))) }
        if x > 2.0 && x < 2.6 { p.bodyRot = CGFloat(3 * sin((x - 2.0) * 25)) }
    case .water:                                      // tips a watering can over the plant
        let k = env(x, 0.5, 3.0, 3.6)
        let pour = x > 1.0 && x < 2.7 ? power2InOut(seg(x, 1.0, 1.3)) * (1 - power2InOut(seg(x, 2.4, 2.7))) : 0
        p.rArm.dx = CGFloat(6 * k); p.rArm.dy = CGFloat(-6 * k)
        p.rArm.rot = CGFloat(-10 * k + 28 * pour)
        p.eyeDX = CGFloat(4 * k); p.eyeDY = CGFloat(2 * pour)
        if x > 2.8 && x < 3.4 { p.eyes = .happy }
    }
    return p
}

/// Alternating steps, like his normal walk, faded in and out by `ease`.
private func stepLegs(_ p: inout Pose, _ w: Double, ease: Double) {
    p.legHipPivot = true
    let phase = w / 0.26 * 2 * .pi
    p.bodyDY += CGFloat(1.5 * abs(sin(phase)) * ease)
    for i in 0..<4 {
        let up = sin(phase + (i % 2 == 0 ? 0 : .pi)) > 0.15 ? 6.0 : 0.0
        p.legLift[i] = CGFloat(up * ease)
    }
}

private func walkVariantPose(_ v: IdleWalk, _ w: Double, from x0: CGFloat, dir: CGFloat, t: Double) -> Pose {
    var p = Pose()
    let D = variantDuration
    switch v {
    case .normal:
        break
    case .hops:                                       // crosses in three bouncy hops
        p.gx = x0
        for i in 0..<3 {
            let h0 = 0.45 + Double(i) * 1.35
            let u = w - h0
            if u >= 0.95 { p.gx += dir * walkDistance / 3; continue }
            guard u >= 0 else { break }
            if u < 0.15 { p.bodyDY = CGFloat(5 * power2Out(seg(u, 0, 0.15))) }          // crouch
            else if u < 0.75 {                                                            // jump
                let v = seg(u, 0.15, 0.75)
                p.gy = CGFloat(-14 * sin(.pi * v))
                p.gx += dir * walkDistance / 3 * CGFloat(power1InOut(v))
                p.legHipPivot = true
                for j in 0..<4 { p.legLift[j] = CGFloat(5 * sin(.pi * v)) }
            } else {                                                                       // land
                p.gx += dir * walkDistance / 3
                p.bodyDY = CGFloat(5 * (1 - power2Out(seg(u, 0.75, 0.95))))
            }
            break
        }
        p.eyeDX = 4 * dir
        if w > D - 0.6 { p.eyes = .happy }
        blink(&p, t)
    case .chaseBug:                                   // watches a butterfly, then follows it
        p.gx = x0 + dir * walkDistance * CGFloat(power1InOut(seg(w, 0.9, D - 0.4)))
        stepLegs(&p, w, ease: min(seg(w, 0.9, 1.1), 1 - seg(w, D - 0.6, D - 0.4)))
        p.eyeDY = -3; p.eyeDX = 4 * dir
        blink(&p, t)
    case .kickBall:                                   // wind-up, boot, then trots after it
        if w < 0.5 { p.bodyRot = -4 * dir * CGFloat(power2Out(seg(w, 0.1, 0.5))) }
        else if w < 0.8 {
            let k = sin(.pi * seg(w, 0.5, 0.8))
            p.bodyRot = 5 * dir * CGFloat(k)
            p.legHipPivot = true
            p.legRot[dir > 0 ? 3 : 0] = -35 * dir * CGFloat(k)
        }
        p.gx = x0 + dir * walkDistance * CGFloat(power1InOut(seg(w, 0.9, D - 0.4)))
        if w >= 0.9 { stepLegs(&p, w, ease: min(seg(w, 0.9, 1.1), 1 - seg(w, D - 0.6, D - 0.4))) }
        p.eyeDX = 4 * dir
        if w > 0.8 && w < 1.6 { p.eyes = .happy }
        blink(&p, t)
    }
    return p
}

private let hammerPeriod = 0.72
private let hammerImpact = 0.58

private func hammerAngle(_ u: Double) -> Double {
    if u < 0.34 { return lerp(95, -35, power2Out(u / 0.34)) }               // wind up
    if u < 0.48 { return -35 - 5 * sin(.pi * (u - 0.34) / 0.14) }           // anticipation
    if u < hammerImpact { return lerp(-35, 95, power3In((u - 0.48) / 0.10)) } // strike
    return 95 - 10 * sin(.pi * (u - hammerImpact) / (hammerPeriod - hammerImpact)) // rebound
}

private func workingPose(_ t: Double) -> Pose {
    var p = Pose()
    let u = fmod(t, hammerPeriod)
    let ang = hammerAngle(u)
    p.rArm.rot = CGFloat(ang)
    p.bodyRot = CGFloat((ang - 30) / 65 * 2.5)
    p.bodyDX = CGFloat((ang - 30) / 65 * 1.5)
    if u >= hammerImpact {
        let k = 1 - (u - hammerImpact) / (hammerPeriod - hammerImpact)
        p.bodySY = 1 - 0.05 * CGFloat(k)
        p.lArm.dy = 2 * CGFloat(k)
    }
    p.eyes = .normal                 // eyes fully open while working
    p.eyeDX = 3
    p.rArmReach = 11                 // hammer arm is longer: reaches a full square out of the body
    for i in 0..<4 { p.legRot[i] = p.bodyRot * 0.8 }
    return p
}

private func waitingPose(_ t: Double) -> Pose {
    var p = Pose()
    breathe(&p, t)
    blink(&p, t)
    p.eyeDY = -2
    // Shrug: both hands fully out (whole 22x22 squares, touching the body). They pop up with
    // the shoulders, hang there a beat, then drop with a little overshoot bounce and rest.
    let u = fmod(t, 1.6)
    var lift = 0.0                                   // + = up
    if u < 0.14 { lift = power2Out(u / 0.14) }                                    // quick pop up
    else if u < 0.55 { lift = 1 }                                                 // hold the shrug
    else if u < 0.68 { lift = lerp(1, -0.45, power3In(seg(u, 0.55, 0.68))) }      // drop
    else if u < 0.84 { lift = lerp(-0.45, 0.15, power2Out(seg(u, 0.68, 0.84))) }  // bounce back up
    else if u < 0.96 { lift = lerp(0.15, 0, power2InOut(seg(u, 0.84, 0.96))) }    // settle
    p.lArm.dx = -11
    p.rArm.dx = 11
    let handsLower: CGFloat = 9                      // whole shrug sits lower on the body
    p.lArm.dy += handsLower - CGFloat(8 * lift)
    p.rArm.dy += handsLower - CGFloat(8 * lift)
    p.bodyDY -= CGFloat(3 * max(0, lift))            // shoulders come up with the hands
    p.eyeDY -= CGFloat(1 * max(0, lift))
    return p
}

private let celebrateDuration = 3.0   // three full stomp cycles (24 frames x 125 ms)
private let stompFrame = 0.125

private func stompPose(_ f: Int) -> Pose {
    var p = Pose()
    p.eyes = .happy
    let m: CGFloat = f >= 4 ? -1 : 1     // frames 4...7 mirror 0...3
    switch f % 4 {
    case 0:
        p.bodyRot = -6 * m; p.bodyDX = -3 * m
        if m > 0 { p.lArm.rot = 70; p.rArm.rot = 10; p.legLift = [0, 0, 6, 6] }
        else { p.rArm.rot = -70; p.lArm.rot = -10; p.legLift = [6, 6, 0, 0] }
    case 1:
        p.gy = -11; p.bodySY = 1.04; p.lArm.rot = 78; p.rArm.rot = -78
    case 2:
        p.gy = -4; p.lArm.rot = 50; p.rArm.rot = -50
    default:
        p.bodySY = 0.92; p.lArm.rot = 20; p.rArm.rot = -20
    }
    return p
}

// Flag waver, matched to the reference clip: the pole always stays vertical and the flag is
// a sequence of drawn poses (edge-on, streaming right, streaming left, up-left), one per
// 80 ms. The hand pulls against the flag, the body sways opposite to it (feet planted), and
// the low left hand drops when the body shifts left. The first three poses (the flag rising)
// play once, then the loop repeats.
private let flagFrame = 0.08
private enum FlagShape { case limp, half, edge, right, left, leftHigh }
private struct FlagKey { let shape: FlagShape; let sway: CGFloat; let hand: CGFloat; let lhand: CGFloat }
private let flagRise: [FlagKey] = [
    FlagKey(shape: .limp, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .half, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .edge, sway: -2, hand: -1, lhand: 0),
]
private let flagLoop: [FlagKey] = [
    FlagKey(shape: .right, sway: -5, hand: -3, lhand: 4),
    FlagKey(shape: .right, sway: -5, hand: -4, lhand: 4),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
    FlagKey(shape: .left, sway: 4, hand: 3, lhand: 0),
    FlagKey(shape: .left, sway: 4, hand: 4, lhand: 0),
    FlagKey(shape: .leftHigh, sway: 4, hand: 5, lhand: 0),
    FlagKey(shape: .leftHigh, sway: 0, hand: 5, lhand: 0),
    FlagKey(shape: .edge, sway: 0, hand: 0, lhand: 0),
]

private func flagKey(_ tf: Double) -> FlagKey {
    let step = Int(tf / flagFrame)
    return step < flagRise.count ? flagRise[step] : flagLoop[(step - flagRise.count) % flagLoop.count]
}

private func flagPose(_ tf: Double) -> Pose {
    var p = Pose()
    let k = flagKey(tf)
    p.eyes = .happy
    p.rArmHidden = true
    p.bodyDX = k.sway
    p.legUpperDX = k.sway
    p.lArm.dx = -11                            // left hand fully out: the whole 22x22 square
    p.lArm.dy = 10 + k.lhand
    return p
}

/// Flag cells for a pose as (column, row): column 0 is the pole, negative is left;
/// row 0 is level with the top of the pole and rows grow downwards. Outlines traced from
/// the reference clip (cells are ~0.4 of a leg wide, the flag ~11 cells across).
private func flagCells(_ shape: FlagShape) -> [(Int, Int)] {
    var cells: [(Int, Int)] = []
    func column(_ c: Int, _ top: Int, _ bottom: Int, ragged: Bool = false) {
        guard bottom >= top else { return }
        for r in top...bottom where !(ragged && (r - top) % 2 == 1) { cells.append((c, r)) }
    }
    switch shape {
    case .limp:                                    // hanging down the pole
        column(1, 0, 4)
        column(2, 1, 5, ragged: true)
    case .half:                                    // lifting out to the right, still drooping
        for c in 1...5 { column(c, c / 2, c / 2 + 3, ragged: c == 5) }
    case .edge:                                    // turning through: a stub left, bulk right
        column(-1, 0, 3)
        for c in 1...4 { column(c, c / 3, 5 - c / 2, ragged: c == 4) }
    case .right:                                   // streaming right, sloping down to the tip
        for c in 1...7 { let top = max(0, (c - 2) / 2); column(c, top, top + 3, ragged: c == 7) }
    case .left:                                    // streaming left, the far end curling down
        for c in 1...6 {
            let top = c <= 4 ? 0 : c - 4
            let bottom = c <= 3 ? 3 : c
            column(-c, top, bottom, ragged: c == 6)
        }
    case .leftHigh:                                // whipped up-left, far end flicked up a row
        for c in 1...7 {
            let top = c >= 4 ? -1 : 0
            let bottom = c <= 3 ? 4 : 3
            column(-c, top, bottom, ragged: c == 7)
        }
    }
    return cells
}

/// How far up the view reaches: zooms out for the flag so the pole fits in the 30 pt bar.
private let sleepTop: CGFloat = -63     // room above his head for the nightcap (and the yawn stretch)

private func viewTop(_ sc: Scene) -> CGFloat {
    let awake = awakeTop(sc)
    if sc.sleep >= 0 {
        // Zoom out for the cap only once he's walked home.
        let walk = sc.mood == .idle ? walkHomeDuration(idleFrame(sc.t, seed: sc.seed, hour: sc.hour).pose.gx) : 0
        return CGFloat(lerp(Double(awake), Double(min(awake, sleepTop)), power2InOut(seg(sc.sleep - walk, 0.1, 0.8))))
    }
    if sc.wake >= 0 { return CGFloat(lerp(Double(min(awake, sleepTop)), Double(awake), power2InOut(seg(sc.wake, 0.85, sleepWakeDuration)))) }
    return awake
}

private func awakeTop(_ sc: Scene) -> CGFloat {
    guard sc.mood == .done else { return G.viewTop }
    let celebrateTop: CGFloat = -80     // room for the reaching hand and the confetti
    let dt = doneTime(sc)
    if dt < 0 { return CGFloat(lerp(Double(G.viewTop), Double(celebrateTop), power2InOut(seg(dt, -0.25, 0)))) }
    if dt <= celebrateDuration { return celebrateTop }
    let waving = lerp(Double(celebrateTop), -38, power2InOut(seg(dt - celebrateDuration, 0, 0.35)))
    let away = power2InOut(seg(flagAwayDuration - sc.doneLeft, 0, flagAwayDuration))
    return CGFloat(lerp(waving, Double(G.viewTop), away))          // zoom back as the flag goes away
}

// MARK: - Sleep (the Touch Bar dims after a minute without input, then goes black)

let sleepWakeDuration = 1.3     // long enough to pull the lamp chain on the way back

/// Blends two poses (k: 0 → a, 1 → b), so falling asleep and waking glide instead of cutting.
private func mixPose(_ a: Pose, _ b: Pose, _ k: Double) -> Pose {
    if k <= 0 { return a }
    if k >= 1 { return b }
    let f = CGFloat(k)
    func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * f }
    func arm(_ x: ArmPose, _ y: ArmPose) -> ArmPose { ArmPose(dx: m(x.dx, y.dx), dy: m(x.dy, y.dy), rot: m(x.rot, y.rot)) }
    func arr(_ x: [CGFloat], _ y: [CGFloat]) -> [CGFloat] { zip(x, y).map { m($0, $1) } }
    var p = k < 0.5 ? a : b                  // on/off details come from whichever pose is nearer
    p.gx = m(a.gx, b.gx); p.gy = m(a.gy, b.gy)
    p.bodyDX = m(a.bodyDX, b.bodyDX); p.bodyDY = m(a.bodyDY, b.bodyDY)
    p.bodyRot = m(a.bodyRot, b.bodyRot); p.bodySY = m(a.bodySY, b.bodySY)
    p.eyeDX = m(a.eyeDX, b.eyeDX); p.eyeDY = m(a.eyeDY, b.eyeDY); p.blink = m(a.blink, b.blink)
    p.lArm = arm(a.lArm, b.lArm); p.rArm = arm(a.rArm, b.rArm)
    p.legRot = arr(a.legRot, b.legRot); p.legSY = arr(a.legSY, b.legSY); p.legLift = arr(a.legLift, b.legLift)
    p.rArmReach = m(a.rArmReach, b.rArmReach); p.legUpperDX = m(a.legUpperDX, b.legUpperDX)
    return p
}

/// How long the walk home takes from `gx` (0 = already home, no walk).
func walkHomeDuration(_ gx: CGFloat) -> Double { gx > 1 ? 0.35 + 0.012 * Double(gx) : 0 }

/// Shuffling back to his spot on the left (same alternating steps as his idle walk), w seconds in.
private func walkHomePose(_ w: Double, from gx: CGFloat) -> Pose {
    var p = Pose()
    let d = walkHomeDuration(gx)
    p.gx = gx * CGFloat(1 - power1InOut(seg(w, 0, d)))
    p.legHipPivot = true
    let phase = w / 0.26 * 2 * .pi
    let ease = min(seg(w, 0, 0.15), 1 - seg(w, d - 0.15, d))      // steps start and stop gently
    p.bodyDY = CGFloat(1.5 * abs(sin(phase)) * ease)
    p.eyeDX = -4 * CGFloat(ease)                                  // looking where he's going
    for i in 0..<4 {
        let lift = sin(phase + (i % 2 == 0 ? 0 : .pi)) > 0.15 ? 6.0 : 0.0
        p.legLift[i] = CGFloat(lift * ease)
    }
    return p
}

/// Heavy eyes → big yawn-stretch → slump → slow sleepy breathing.
private func sleepPose(_ s: Double) -> Pose {
    var p = Pose()
    let settle = power2InOut(seg(s, 0, 0.7))
    let yk = seg(s, 0.8, 1.9)
    let yawn = yk > 0 && yk < 1 ? sin(.pi * yk) : 0
    let slump = power2InOut(seg(s, 1.9, 2.6))
    p.bodyDY = CGFloat(2 * settle + 4 * slump - 4 * yawn)
    p.bodySY = 1 + CGFloat(0.08 * yawn)
    p.lArm.dy = CGFloat(-7 * yawn + 2 * slump); p.rArm.dy = p.lArm.dy
    p.lArm.rot = CGFloat(25 * yawn); p.rArm.rot = CGFloat(-25 * yawn)
    p.bodyRot = CGFloat(-3 * slump)
    p.eyeDY = CGFloat(2 * slump)
    if s < 0.8 { p.blink = CGFloat(lerp(1, 0.45, settle)) }                       // heavy-lidded
    else if s < 1.9 { p.blink = CGFloat(lerp(0.45, 0.1, power2Out(seg(s, 0.8, 1.1)))) }  // squeezed shut
    else { p.blink = 0.12 }                                                       // closed
    if s >= 2.6 {
        let b = sin((s - 2.6) * 2 * .pi / 3.6)                                     // slow, deep breaths
        p.bodySY = 1 + 0.03 * CGFloat(b)
        p.bodyDY = 6 - 1.5 * CGFloat(b)
        p.lArm.dy = 2 - CGFloat(b); p.rArm.dy = p.lArm.dy
    }
    return p
}

// MARK: - Renderer

enum Renderer {
    /// Draws the scene into `bounds` of a flipped view.
    /// Where he was standing in idle, and the idle → something-else change, so he can walk home
    /// instead of teleporting when Claude starts working (or asks, or finishes) while he's off to the side.
    private static var lastIdleGX: CGFloat = 0
    // Idle timing, for tools/make-readme-gifs.
    static let idleHalfCycle = idleCycleHalf
    static let walkVariantStart = actSlot + restDuration
    static let walkVariantLength = variantDuration

    private static var lastMood: Mood = .idle
    private static var walkFromGX: CGFloat = 0

    static func draw(_ c: CGContext, bounds: CGRect, scene: Scene, compact: Bool) {
        // Pokes only show on the full bar, and not while he's asleep, arriving or leaving.
        pokeEnabled = !compact && scene.sleep < 0 && scene.wake < 0 && scene.bye < 0
            && !(scene.hello >= 0 && scene.hello < helloDuration)
        if !compact && scene.mood != lastMood {
            walkFromGX = lastMood == .idle ? lastIdleGX : 0
            lastMood = scene.mood
        }
        let s0 = bounds.height / G.viewUnits
        let top = viewTop(scene)
        let s = bounds.height / (G.ground + 3 - top)
        let keepCentre = G.body.midX * (s0 - s)     // zooming keeps the mascot centred where it was
        // Minimized: centred in the little button. Full bar: his usual spot on the left.
        let x0: CGFloat = compact ? bounds.midX - G.body.midX * s : bounds.minX + 8 + 22 * s0 + keepCentre

        if !compact {
            drawText(scene, x: bounds.minX + 8 + 22 * s0 + 206 * s0 + 10, maxX: bounds.maxX - 6, bounds: bounds)
        }

        c.saveGState()
        c.clip(to: bounds)
        c.translateBy(x: x0, y: bounds.minY - top * s)
        c.scaleBy(x: s, y: s)
        drawStage(c, scene, compact: compact)
        c.restoreGState()
    }

    private static func drawStage(_ c: CGContext, _ sc: Scene, compact: Bool) {
        if !compact && sc.mood != .idle && walkFromGX > 1 && sc.sleep < 0 && sc.wake < 0 {
            let walk = walkHomeDuration(walkFromGX)
            if sc.t < walk {                              // just left idle off to the side: walk home first
                drawMascot(c, walkHomePose(sc.t, from: walkFromGX))
                return
            }
        }
        if sc.bye >= 0 { drawBye(c, sc, compact: compact); return }
        if sc.hello >= 0 && sc.hello < helloDuration { drawGreeting(c, sc.hello, leaving: false); return }
        if sc.sleep >= 0 || sc.wake >= 0 {
            // Working when the Touch Bar dims: he switches the lamp off and keeps going.
            if sc.mood == .working { drawLampOff(c, sc, compact: compact) } else { drawSleepy(c, sc, compact: compact) }
            return
        }
        let t = sc.t
        switch sc.mood {
        case .idle:
            if compact { drawCompactIdle(c, t, seed: sc.seed); break }
            drawIdle(c, idleFrame(t, seed: sc.seed, hour: sc.hour), sc, compact: compact)

        case .waiting:
            let p = waitingPose(t)
            drawMascot(c, p)
            drawBubble(c, t)

        case .working:
            drawWorking(c, sc, compact: compact)

        case .done:
            let dt = doneTime(sc)
            if dt < 0 {                                   // 💡 first, then celebrate
                drawMascot(c, ideaPose(t))
                if !compact { drawBulb(c, t) }
                return
            }
            drawConfetti(c, dt)      // behind the mascot
            if dt < celebrateDuration {
                drawStompSprite(c, Int(dt / stompFrame) % 8)
            } else {
                let tf = dt - celebrateDuration
                let away = power2InOut(seg(flagAwayDuration - sc.doneLeft, 0, flagAwayDuration))   // 0 → 1 at the very end
                if away <= 0 {
                    drawMascot(c, flagPose(tf), bodyProp: { c in drawFlag(c, tf) })
                } else {
                    var rest = Pose(); breathe(&rest, tf)               // what idle starts with
                    let p = mixPose(flagPose(tf), rest, away)
                    drawMascot(c, p, bodyProp: { c in
                        guard away < 1 else { return }
                        c.saveGState()                                   // flag lowers and tucks away
                        c.translateBy(x: CGFloat(18 * away), y: CGFloat(34 * away))   // drops away to his right
                        c.setAlpha(CGFloat(max(0, 1 - away * 1.7)))
                        drawFlag(c, tf)
                        c.restoreGState()
                    })
                }
            }
        }
    }

    /// Before waving goodbye he finishes the act he's in (watering, juggling...) and walks back
    /// to his spot: this long, counted from the moment Claude closed.
    static func byeLead(_ sc: Scene) -> Double {
        let p = byePlan(sc, at: sc.t)
        return p.actLeft + walkHomeDuration(p.gx)
    }

    private static func byePlan(_ sc: Scene, at t0: Double) -> (actLeft: Double, gx: CGFloat) {
        guard sc.mood == .idle else { return (0, 0) }
        let f = idleFrame(t0, seed: sc.seed, hour: sc.hour)
        guard let a = f.act else { return (0, f.pose.gx) }
        let left = max(0, actDuration(a) - f.actT)
        return (left, f.pose.gx)                       // acts happen in place
    }

    private static func drawBye(_ c: CGContext, _ sc: Scene, compact: Bool) {
        let t0 = sc.t - sc.bye                            // where he was when Claude closed
        let plan = byePlan(sc, at: t0)
        let walk = walkHomeDuration(plan.gx)
        if sc.mood == .idle && !compact {
            if sc.bye < plan.actLeft + walk {
                drawPlant(c, species: sc.plantSpecies, growth: sc.plantGrowth, popT: 99, sparkle: -1)
            }
            if sc.bye < plan.actLeft {                    // let him finish
                drawIdle(c, idleFrame(sc.t, seed: sc.seed, hour: sc.hour), sc, compact: false)
                return
            }
            if sc.bye < plan.actLeft + walk {             // then back to his spot
                drawMascot(c, walkHomePose(sc.bye - plan.actLeft, from: plan.gx))
                return
            }
            // The plant sinks into the ground just ahead of him.
            let d = seg(sc.bye - plan.actLeft - walk, 1.1, 1.35)
            if d < 1 {
                c.saveGState()
                c.clip(to: CGRect(x: -1000, y: -1000, width: 3000, height: 1000 + G.ground))
                c.translateBy(x: 0, y: CGFloat(d * d * 100))
                drawPlant(c, species: sc.plantSpecies, growth: sc.plantGrowth, popT: 99, sparkle: -1)
                c.restoreGState()
            }
        } else if sc.mood == .idle && compact && sc.bye < plan.actLeft + walk {
            drawCompactIdle(c, sc.t, seed: sc.seed)
            return
        }
        drawGreeting(c, sc.bye - plan.actLeft - walk, leaving: true)
    }

    /// Hello: up out of the ground (a little overshoot, like the props), then a wave.
    /// Bye: a wave, a crouch, and down into the ground.
    private static func drawGreeting(_ c: CGContext, _ x: Double, leaving: Bool) {
        let drop: Double, k: Double
        if leaving {
            k = env(x, 0.3, 0.95, 1.15)
            let d = seg(x, 1.2, 1.45)
            drop = d * d * 100
        } else {
            drop = 100 * (1 - backOut(seg(x, 0, 0.45)))
            k = env(max(0, x - 0.45), 0.3, 1.4, 1.75)
        }
        var p = greetPose(x, k, t: x)
        if leaving, x > 1.05 && x < 1.25 {                    // crouches before he drops
            let q = sin(.pi * seg(x, 1.05, 1.25))
            p.bodySY = CGFloat(1 - 0.08 * q); p.bodyDY = CGFloat(4 * q)
        }
        guard drop < 99 else { return }
        c.saveGState()
        c.clip(to: CGRect(x: -1000, y: -1000, width: 3000, height: 1000 + G.ground))
        c.translateBy(x: 0, y: CGFloat(drop))
        drawMascot(c, p)
        c.restoreGState()
    }

    // MARK: Mascot

    private static func applyArm(_ c: CGContext, _ a: ArmPose, pivot: CGPoint) {
        c.translateBy(x: a.dx, y: a.dy)
        c.translateBy(x: pivot.x, y: pivot.y)
        c.rotate(by: rad(a.rot))
        c.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private static func applyBody(_ c: CGContext, _ p: Pose) {
        c.translateBy(x: p.bodyDX, y: p.bodyDY)
        c.translateBy(x: G.bodyPivot.x, y: G.bodyPivot.y)
        c.rotate(by: rad(p.bodyRot))
        c.scaleBy(x: 1, y: p.bodySY)
        c.translateBy(x: -G.bodyPivot.x, y: -G.bodyPivot.y)
    }

    static func drawMascot(_ c: CGContext, _ p: Pose, prop: ((CGContext) -> Void)? = nil,
                           bodyProp: ((CGContext) -> Void)? = nil) {
        var p = p
        let poke = pokeFrame()
        if let e = poke?.eyes { p.eyes = e }
        c.saveGState()
        c.translateBy(x: p.gx, y: p.gy)
        if let poke { applyPoke(c, poke) }

        // Legs pivot at the feet and are clipped at the ground so stretching never pokes through.
        c.saveGState()
        c.clip(to: CGRect(x: -60, y: -80, width: 300, height: 80 + G.ground))
        c.setFillColor(C.clay)
        for i in 0..<4 {
            c.saveGState()
            if p.legHipPivot {
                c.translateBy(x: G.legX[i] + G.legW / 2, y: G.hip + p.bodyDY)
                c.rotate(by: rad(p.legRot[i]))
                let len = G.ground - G.hip - p.legLift[i]
                c.fill(CGRect(x: -G.legW / 2, y: -6, width: G.legW, height: len + 6))
                c.restoreGState()
                continue
            }
            c.translateBy(x: G.legX[i] + G.legW / 2, y: G.ground)
            c.rotate(by: rad(p.legRot[i]))
            c.scaleBy(x: 1, y: p.legSY[i])
            let full = G.ground - G.hip + 6
            if p.legUpperDX != 0 {
                let foot: CGFloat = 9
                c.fill(CGRect(x: -G.legW / 2, y: -foot, width: G.legW, height: foot))
                c.fill(CGRect(x: -G.legW / 2 + p.legUpperDX, y: -full, width: G.legW, height: full - foot + 0.5))
            } else {
                c.fill(CGRect(x: -G.legW / 2, y: -full, width: G.legW, height: full - p.legLift[i]))
            }
            c.restoreGState()
        }
        c.restoreGState()

        c.saveGState()
        applyBody(c, p)
        c.setFillColor(C.clay)
        var arms = [(p.lArm, G.lArm, G.lPivot)]
        if !p.rArmHidden {
            var r = G.rArm; r.size.width += p.rArmReach
            arms.append((p.rArm, r, G.rPivot))
        }
        for (arm, rect, pivot) in arms {
            c.saveGState(); applyArm(c, arm, pivot: pivot); c.fill(rect); c.restoreGState()
        }
        c.fill(G.body)
        drawEyes(c, p)
        bodyProp?(c)
        if let prop {
            c.saveGState(); applyArm(c, p.rArm, pivot: G.rPivot); prop(c); c.restoreGState()
        }
        c.restoreGState()
        if let poke { drawPokeFX(c, poke) }
        c.restoreGState()
    }

    private static func drawEyes(_ c: CGContext, _ p: Pose) {
        c.setFillColor(C.eye)
        c.setStrokeColor(C.eye)
        for ex in G.eyeX {
            let x = ex + p.eyeDX, y = G.eyeY + p.eyeDY
            switch p.eyes {
            case .normal:
                let h = G.eyeSize * p.blink
                c.fill(CGRect(x: x, y: y + (G.eyeSize - h) / 2, width: G.eyeSize, height: h))
            case .focused:
                c.fill(CGRect(x: x, y: y + 3, width: G.eyeSize, height: 6))
            case .happy:
                // Pixel ^ made of 6-unit blocks: a bar with a block under each end.
                // Nudged slightly towards the middle of the face.
                // Centred 22 units either side of the middle of the face.
                let cx = (ex < G.body.midX ? G.body.midX - 24 : G.body.midX + 24) + p.eyeDX
                let topGap: CGFloat = 8.5
                let hy = G.body.minY + topGap + p.eyeDY
                c.fill(CGRect(x: cx - 6, y: hy, width: 12, height: 6))
                c.fill(CGRect(x: cx - 12, y: hy + 6, width: 6, height: 6))
                c.fill(CGRect(x: cx + 6, y: hy + 6, width: 6, height: 6))
            }
        }
    }

    // MARK: Sleep

    // MARK: Lamp (working while the Touch Bar dims)
    //
    // 0.0–0.6  a lamp lowers in above him, lit       1.1–1.35  tug, click: light off
    // 0.6–1.1  he reaches up for the pull-chain      1.35–1.9  back to work, in the dark
    // Wake: the lamp clicks back on (0–0.3) and rises away (0.3–0.9).

    /// The lamp routine on one clock, shared by working and bedtime.
    /// s: seconds since he started on the lamp (dimming); w: seconds since you came back (< 0 if not).
    private struct LampState { var drop: CGFloat; var lit: Bool; var dark: CGFloat; var reach: Double; var tug: CGFloat }
    static let lampDuration = 1.9
    private static let sleepLampDrop: CGFloat = 0.74     // how far the lamp hangs once he's in bed

    /// lead: how long before he reaches for the chain on the way back (time to wake up first).
    private static func lampState(s: Double, w: Double, lead: Double = 0) -> LampState {
        if w >= 0 {                                            // back: he pulls the chain, light on, lamp rises
            let x = w - lead
            let reach = min(power2InOut(seg(x, 0, 0.2)), 1 - power2InOut(seg(x, 0.35, 0.6)))
            let tug: CGFloat = x > 0.2 && x < 0.35 ? CGFloat(sin(.pi * seg(x, 0.2, 0.35))) : 0
            return LampState(drop: CGFloat(1 - power2InOut(seg(x, 0.7, 1.2))), lit: x > 0.3,
                             dark: CGFloat(0.42 * (1 - seg(x, 0.3, 0.45))), reach: reach, tug: tug)
        }
        let reach = min(power2InOut(seg(s, 0.6, 1.1)), 1 - power2InOut(seg(s, 1.35, 1.9)))
        let tug: CGFloat = s > 1.1 && s < 1.35 ? CGFloat(sin(.pi * seg(s, 1.1, 1.35))) : 0
        return LampState(drop: CGFloat(power2Out(seg(s, 0.25, 0.7))), lit: s < 1.3,
                         dark: CGFloat(0.42 * power2Out(seg(s, 1.3, 1.6))), reach: reach, tug: tug)
    }

    /// Raised to the pull-chain (blended in by `k`), tugging it down by `tug`.
    private static func reachPose(from base: Pose, _ k: Double, tug: CGFloat) -> Pose {
        var up = Pose()
        up.gx = base.gx
        up.rArm.dy = -40 + 6 * tug; up.rArm.dx = -4; up.rArm.rot = -6
        up.eyeDY = -4; up.eyeDX = 2
        return mixPose(base, up, k)
    }

    private static func darken(_ c: CGContext, _ amount: CGFloat, gx: CGFloat) {
        guard amount > 0 else { return }
        c.setFillColor(CGColor(gray: 0, alpha: amount))
        c.fill(CGRect(x: gx - 40, y: -90, width: 290, height: 190))      // includes the plant
    }

    /// Working when the bar dims: lamp off, then he keeps working in the dark.
    private static func drawLampOff(_ c: CGContext, _ sc: Scene, compact: Bool) {
        let L = lampState(s: max(0, sc.sleep), w: sc.sleep >= 0 ? -1 : sc.wake)
        if !compact { drawLamp(c, drop: L.drop, lit: L.lit, tug: L.tug) }
        // Still working the whole time: the monitor, keyboard, wall etc. stay; only his arm goes up for the chain.
        if L.reach > 0.05 {
            drawWorking(c, sc, compact: compact, poseTweak: { reachPose(from: $0, L.reach, tug: L.tug) })
        } else {
            drawWorking(c, sc, compact: compact)
        }
        darken(c, L.dark, gx: 0)
    }

    /// Hanging lamp above him (world space), its pull-chain right where his raised hand goes.
    /// drop: 0 above the view → 1 hanging; tug pulls the chain down.
    private static func drawLamp(_ c: CGContext, drop: CGFloat, lit: Bool, tug: CGFloat) {
        guard drop > 0 else { return }
        let y0 = -110 + 66 * drop                               // shade top
        if lit {                                                // warm glow underneath, only once the lamp is in view
            c.setFillColor(C.gold.copy(alpha: 0.16 * CGFloat(seg(Double(drop), 0.85, 1)))!)
            let step: CGFloat = 5                                   // stepped, like the rest of him
            var y = ((y0 + 12) / step).rounded() * step
            while y < G.ground {
                let k = (y - (y0 + 12)) / (G.ground - (y0 + 12))
                let l = ((56 - 50 * k) / step).rounded() * step, r = ((94 + 46 * k) / step).rounded() * step
                c.fill(CGRect(x: l, y: y, width: r - l, height: min(step, G.ground - y)))
                y += step
            }
        }
        fill(c, C.steel, CGRect(x: 74, y: -120, width: 2, height: y0 + 120))       // cord
        fill(c, C.steelDark, CGRect(x: 65, y: y0, width: 20, height: 5))            // shade
        fill(c, C.steelDark, CGRect(x: 58, y: y0 + 5, width: 34, height: 7))
        fill(c, lit ? C.gold : C.steel, CGRect(x: 69, y: y0 + 12, width: 12, height: 5))   // bulb
        let chainEnd = y0 + 24 + 6 * tug
        fill(c, C.steel, CGRect(x: 91, y: y0 + 10, width: 1.5, height: chainEnd - y0 - 10))   // pull-chain
        fill(c, C.gold, CGRect(x: 89, y: chainEnd, width: 5, height: 5))                       // knob
    }

    /// The pose he'd have right now if awake (the clock is paused while asleep, so this is where he dozed off).
    private static func livePose(_ sc: Scene, compact: Bool) -> Pose {
        var p: Pose
        switch sc.mood {
        case .idle: p = idleFrame(sc.t, seed: sc.seed, hour: sc.hour).pose
        case .waiting: p = waitingPose(sc.t)
        case .working: p = activityPose(activity(for: sc.tool), sc.t)
        case .done: p = doneTime(sc) < 0 ? ideaPose(sc.t) : flagPose(max(0, doneTime(sc) - celebrateDuration))
        }
        if compact { p.gx = 0 }
        return p
    }

    private static func drawSleepy(_ c: CGContext, _ sc: Scene, compact: Bool) {
        if sc.mood == .idle && !compact { drawPlant(c, species: sc.plantSpecies, growth: sc.plantGrowth, popT: 99, sparkle: -1) }
        let live = livePose(sc, compact: compact)
        if sc.sleep >= 0 {
            // Off to one side? Walk home first so the lamp, cap and Z's have room.
            let walk = walkHomeDuration(live.gx)
            if sc.sleep < walk {
                let w = sc.sleep
                drawMascot(c, mixPose(live, walkHomePose(w, from: live.gx), power2InOut(seg(w, 0, 0.2))))
                return
            }
            let ls = sc.sleep - walk                        // on the lamp's clock
            let L = lampState(s: ls, w: -1)
            // Once it's off, the lamp slides up out of the nightcap's way (still just in view).
            let lampDrop = ls > 1.7 ? CGFloat(lerp(1, Double(sleepLampDrop), power2InOut(seg(ls, 1.7, 2.3)))) : L.drop
            if !compact { drawLamp(c, drop: lampDrop, lit: L.lit, tug: L.tug) }
            let standing = mixPose(walk > 0 ? Pose() : live, Pose(), power2InOut(seg(ls, 0, 0.4)))
            if ls < lampDuration {                          // light off first...
                drawMascot(c, reachPose(from: standing, L.reach, tug: L.tug))
                darken(c, L.dark, gx: 0)
                return
            }
            let s = ls - lampDuration                       // ...then bedtime, in the dark
            let p = mixPose(Pose(), sleepPose(s), power2InOut(seg(s, 0, 0.6)))
            let drop = CGFloat(-50 * (1 - power2Out(seg(s, 0.35, 0.9))))     // the cap falls onto his head
            drawMascot(c, p, bodyProp: { c in if s > 0.35 { drawNightcap(c, dy: drop, alpha: 1) } })
            darken(c, L.dark, gx: 0)
            if s > 2.6 && !compact { drawSnores(c, s - 2.6, gx: p.gx) }     // Z's glow in the dark
        } else {
            let w = sc.wake
            let lead = 0.3                                  // wake up and get the cap off, then the chain
            let L = lampState(s: 0, w: w, lead: lead)
            // The lamp had slid up out of the cap's way: bring it back within reach first.
            let lampDrop = w < lead + 0.7 ? CGFloat(lerp(Double(sleepLampDrop), 1, power2Out(seg(w, 0.05, lead)))) : L.drop
            if !compact { drawLamp(c, drop: lampDrop, lit: L.lit, tug: L.tug) }
            var startle = sleepPose(10)                     // he went to sleep at home (gx 0)
            startle.blink = 1                                               // eyes pop open
            startle.gy = CGFloat(-9 * sin(.pi * seg(w, 0, 0.3)))            // a little startled hop
            startle.bodyDY = CGFloat(lerp(6, 0, power2Out(seg(w, 0, 0.3))))
            var p = mixPose(startle, live, power2InOut(seg(w, 0.85, sleepWakeDuration)))
            p = reachPose(from: p, L.reach, tug: L.tug)                     // ...and pulls the chain
            let fly = seg(w, 0, 0.35)                                       // the cap flies off and fades
            drawMascot(c, p, bodyProp: { c in
                if fly < 1 { drawNightcap(c, dy: CGFloat(-55 * power2InOut(fly)), alpha: CGFloat(1 - fly)) }
            })
            darken(c, L.dark, gx: 0)
        }
    }

    /// Floppy pixel nightcap in body space: cuff on his head, a cone leaning right that flops over
    /// and hangs down beside his head, and a pompom on the end.
    private static func drawNightcap(_ c: CGContext, dy: CGFloat, alpha: CGFloat) {
        c.saveGState()
        c.translateBy(x: 0, y: dy)
        c.setAlpha(alpha)
        c.setFillColor(C.cap)
        c.fill(CGRect(x: 14, y: -15, width: 79, height: 9))      // cone, leaning right as it rises
        c.fill(CGRect(x: 25, y: -24, width: 64, height: 10))
        c.fill(CGRect(x: 39, y: -33, width: 48, height: 10))
        c.fill(CGRect(x: 54, y: -41, width: 34, height: 9))
        c.fill(CGRect(x: 72, y: -48, width: 30, height: 8))      // the tip flops over the top...
        c.fill(CGRect(x: 96, y: -42, width: 11, height: 14))     // ...and hangs down the right side
        c.setFillColor(C.capDark)
        c.fill(CGRect(x: 21, y: -20, width: 71, height: 3))      // stripes
        c.fill(CGRect(x: 49, y: -36, width: 38, height: 3))
        c.setFillColor(C.paper)
        c.fill(CGRect(x: 8, y: -7, width: 91, height: 8))        // fluffy cuff
        c.fill(CGRect(x: 94, y: -30, width: 16, height: 15))     // pompom
        c.restoreGState()
    }

    /// Pixel Z's that drift up from beside his head, grow, and fade: two at a time, half a cycle apart.
    private static func drawSnores(_ c: CGContext, _ s: Double, gx: CGFloat) {
        let glyph = ["#####", "...#.", "..#..", ".#...", "#####"]
        let period = 3.4
        for i in 0..<2 {
            let local = s - Double(i) * period / 2
            guard local >= 0 else { continue }
            let u = fmod(local, period) / period
            let px = CGFloat(2.4 + 1.6 * u)                      // grows as it rises
            let x = gx + 114 + CGFloat(30 * u)
            let y = CGFloat(10 - 58 * u)
            c.setFillColor(C.paper.copy(alpha: CGFloat(min(1, 1.6 * sin(.pi * u))))!)
            for (r, row) in glyph.enumerated() {
                for (col, ch) in row.enumerated() where ch == "#" {
                    c.fill(CGRect(x: x + CGFloat(col) * px, y: y + CGFloat(r) * px, width: px, height: px))
                }
            }
        }
    }

    // MARK: Working activities

    /// poseTweak: adjust his pose (e.g. reaching for the lamp chain) while keeping the whole scene.
    private static func drawWorking(_ c: CGContext, _ sc: Scene, compact: Bool, poseTweak: ((Pose) -> Pose)? = nil) {
        let t = sc.t
        let now = activity(for: sc.tool)
        var p = activityPose(now, t)
        let k = power2InOut(seg(sc.toolT, 0, 0.35))                      // blend from the last activity
        if k < 1 { p = mixPose(activityPose(activity(for: sc.prevTool), t), p, k) }
        if let poseTweak { p = poseTweak(p) }
        let prev = activity(for: sc.prevTool)
        let shown = k < 0.5 ? prev : now                                 // props switch halfway through
        // The old props go away over the first half of the switch and the new ones arrive over
        // the second, so nothing just blinks in. Starting to work brings them in too.
        var a = prev == now ? 1 : (k < 0.5 ? 1 - seg(sc.toolT, 0, 0.175) : seg(sc.toolT, 0.175, 0.5))
        a = min(a, seg(t, 0, 0.35))
        let hand = CGPoint(x: 100, y: 30), front = CGPoint(x: 53, y: 44)
        switch shown {
        case .edit, .agent:
            // Subagent: the mini Clawd stands where the hammer comes down and builds the wall
            // himself, getting bonked on the head every strike.
            let helper = shown == .agent && !compact
            if helper { dropIn(c, a) { c in drawHelper(c, t) } }
            else if !compact { riseIn(c, a) { c in drawWall(c, t) } }
            drawMascot(c, p, prop: { c in popIn(c, a, at: hand, drawHammer) })
            if a >= 1 { drawSparks(c, t) }
        case .thinking:
            drawMascot(c, p)
            if !compact { drawThought(c, t) }
        case .read: drawMascot(c, p, bodyProp: { c in popIn(c, a, at: front) { c in drawBookLoop(c, t) } })
        case .search: drawMascot(c, p, prop: { c in popIn(c, a, at: hand) { c in drawGlass(c) } })
        case .bash:
            if !compact { riseIn(c, a) { c in drawMonitor(c, t) } }        // it stands on the floor
            drawMascot(c, p, bodyProp: { c in popIn(c, a, at: CGPoint(x: 53, y: 55)) { c in drawKeyboard(c, t) } })
        case .web: drawMascot(c, p, bodyProp: { c in popIn(c, a, at: CGPoint(x: 53, y: 18)) { c in drawBinoculars(c, p, t) } })
        case .plan: drawMascot(c, p, prop: { c in popIn(c, a, at: hand) { c in drawPencil(c) } },
                               bodyProp: { c in popIn(c, a, at: front) { c in drawClipboard(c, t) } })
        case .tool:                                              // a different tool from the box each round
            let u = fmod(t, toolboxPeriod), kind = Int(t / toolboxPeriod) % 3
            let holding = u > 0.5 && u < 2.75                        // out of the box
            drawMascot(c, p, prop: { c in guard holding else { return }; popIn(c, a, at: hand) { c in drawHandTool(c, kind) } })
            if !compact { riseIn(c, a) { c in drawToolbox(c) } }       // in front, so his hand goes in
        }
    }

    // How props arrive and leave (a: 0 gone ... 1 in place; run it backwards to leave).

    /// Grows out of a point with a little overshoot: things in his hands or in front of him.
    private static func popIn(_ c: CGContext, _ a: Double, at o: CGPoint, _ draw: (CGContext) -> Void) {
        guard a > 0.01 else { return }
        if a >= 1 { draw(c); return }
        let s = CGFloat(max(0, backOut(a)))
        c.saveGState()
        c.translateBy(x: o.x, y: o.y); c.scaleBy(x: s, y: s); c.translateBy(x: -o.x, y: -o.y)
        draw(c)
        c.restoreGState()
    }

    /// Lowers in from above the bar, like the lamp: the little helper.
    private static func dropIn(_ c: CGContext, _ a: Double, _ draw: (CGContext) -> Void) {
        guard a > 0.01 else { return }
        if a >= 1 { draw(c); return }
        c.saveGState()
        c.translateBy(x: 0, y: -130 * CGFloat(1 - power2Out(a)))
        draw(c)
        c.restoreGState()
    }

    /// Comes up out of the floor: things that stand on it (the wall, the monitor).
    private static func riseIn(_ c: CGContext, _ a: Double, _ draw: (CGContext) -> Void) {
        guard a > 0.01 else { return }
        if a >= 1 { draw(c); return }
        c.saveGState()
        c.clip(to: CGRect(x: -1000, y: -1000, width: 3000, height: 1000 + G.ground))
        c.translateBy(x: 0, y: 100 * CGFloat(1 - power2Out(a)))
        draw(c)
        c.restoreGState()
    }

    /// Thinking: little pixel dots float up from beside his head and fade, like his snoring Z's.
    private static func drawThought(_ c: CGContext, _ t: Double) {
        let period = 2.4
        for i in 0..<3 {
            let local = t - Double(i) * 0.8
            guard local >= 0 else { continue }
            let u = fmod(local, period) / period
            let px = CGFloat(5 + 3 * u)                          // grows as it rises, like the Z's
            let x = 104 + CGFloat(26 * u) + (i % 2 == 0 ? 0 : 3)
            let y = CGFloat(12 - 32 * u)
            c.setFillColor(C.paper.copy(alpha: CGFloat(min(1, 1.6 * sin(.pi * u))) * 0.9)!)
            c.fill(CGRect(x: x, y: y, width: px, height: px))
        }
    }

    /// The lightbulb: pops in, glows, fades, all within the one-second idea moment.
    private static func drawBulb(_ c: CGContext, _ t: Double) {
        let a = CGFloat(min(seg(t, 0, 0.15), 1 - seg(t, 0.8, 1.0)))
        let pop = CGFloat(1 + 0.25 * sin(.pi * seg(t, 0, 0.3)))
        c.saveGState()
        c.translateBy(x: 122, y: -8); c.scaleBy(x: pop, y: pop); c.translateBy(x: -122, y: 8)
        c.setFillColor(C.gold.copy(alpha: a)!)
        c.fill(CGRect(x: 114, y: -17, width: 17, height: 13))
        c.fill(CGRect(x: 117, y: -20, width: 11, height: 19))
        c.setFillColor(C.steel.copy(alpha: a)!)
        c.fill(CGRect(x: 118, y: -1, width: 9, height: 5))
        c.setFillColor(C.paper.copy(alpha: a * 0.9)!)
        c.fill(CGRect(x: 105, y: -12, width: 6, height: 3)); c.fill(CGRect(x: 134, y: -12, width: 6, height: 3))
        c.fill(CGRect(x: 108, y: -20, width: 4, height: 3)); c.fill(CGRect(x: 133, y: -20, width: 4, height: 3))
        c.restoreGState()
    }

    private static func drawBookLoop(_ c: CGContext, _ t: Double) { drawBook(c, t) }

    // Magnifying glass in the right hand (arm space).
    private static func drawGlass(_ c: CGContext) {
        fill(c, C.wood, CGRect(x: 104, y: 20, width: 4, height: 14))       // handle
        pixelDisc(c, C.bug.copy(alpha: 0.4)!, cx: 107, cy: 7, r: 11, cell: 3)            // lens
        pixelDisc(c, C.steel, cx: 107, cy: 7, r: 12.5, cell: 3, ring: 3.2)                 // rim
        fill(c, C.paper, CGRect(x: 101, y: 1, width: 3, height: 3))        // glint
    }

    /// Keyboard in front of him (body space), keys lighting up as he types.
    private static func drawKeyboard(_ c: CGContext, _ t: Double) {
        fill(c, C.steelDark, CGRect(x: 14, y: 50, width: 80, height: 9))
        let tick = Int(t * 18)
        for row in 0..<2 {
            for col in 0..<9 {
                var r = LCG(tick &* 7 &+ row &* 31 &+ col)
                let pressed = r.next() < 0.12
                fill(c, pressed ? C.paper : C.steel, CGRect(x: 17 + CGFloat(col) * 8.4, y: 51.5 + CGFloat(row) * 3.6, width: 6.4, height: 2.4))
            }
        }
    }

    /// A monitor on a stand beside him (world space), green terminal text scrolling.
    private static func drawMonitor(_ c: CGContext, _ t: Double) {
        fill(c, C.steelDark, CGRect(x: 133, y: 44, width: 5, height: 38))          // stand
        fill(c, C.steelDark, CGRect(x: 123, y: 81, width: 25, height: 5))          // base
        fill(c, C.steelDark, CGRect(x: 114, y: 10, width: 43, height: 34))         // frame
        fill(c, C.lens, CGRect(x: 117, y: 13, width: 37, height: 28))              // screen
        let scroll = Int(t * 3)
        for i in 0..<5 {
            var r = LCG(scroll + i)
            fill(c, C.leaf, CGRect(x: 120, y: 16 + CGFloat(i) * 4.6, width: CGFloat(6 + r.next() * 26), height: 2.2))
        }
        if fmod(t, 0.8) < 0.45 { fill(c, C.leaf, CGRect(x: 120, y: 37, width: 4, height: 2.2)) }   // cursor
    }

    private static func drawBinoculars(_ c: CGContext, _ p: Pose, _ t: Double) {
        c.saveGState(); c.translateBy(x: p.eyeDX, y: p.eyeDY)
        for ex in G.eyeX {
            fill(c, C.steelDark, CGRect(x: ex - 5, y: G.eyeY - 5, width: 21, height: 19))
            fill(c, C.lens, CGRect(x: ex - 2, y: G.eyeY - 2, width: 15, height: 13))
            let g = CGFloat(4 * sin(t * 0.9))
            fill(c, C.paper, CGRect(x: ex + 1 + g, y: G.eyeY, width: 4, height: 3))   // glint follows the look
        }
        fill(c, C.steelDark, CGRect(x: G.eyeX[0] + 16, y: G.eyeY + 2, width: G.eyeX[1] - G.eyeX[0] - 21, height: 6))
        c.restoreGState()
    }

    private static func drawPencil(_ c: CGContext) {
        fill(c, C.gold, CGRect(x: 92, y: 28, width: 4, height: 16))
        fill(c, C.ink, CGRect(x: 92, y: 44, width: 4, height: 3))
    }

    private static func drawClipboard(_ c: CGContext, _ t: Double) {
        fill(c, C.wood, CGRect(x: 26, y: 24, width: 54, height: 34))
        fill(c, C.paper, CGRect(x: 29, y: 28, width: 48, height: 28))
        fill(c, C.steel, CGRect(x: 46, y: 21, width: 14, height: 5))        // clip
        let u = fmod(t, 4.5)
        for i in 0..<3 {
            let y = 31 + CGFloat(i) * 8
            c.setStrokeColor(C.steelDark); c.setLineWidth(1.2)
            c.stroke(CGRect(x: 32, y: y, width: 5, height: 5))
            fill(c, C.steel, CGRect(x: 41, y: y + 2, width: 30, height: 1.5))
            if u > 0.6 + Double(i) * 1.2 {                                   // tick!
                fill(c, C.leafDark, CGRect(x: 32, y: y + 2, width: 2, height: 2))
                fill(c, C.leafDark, CGRect(x: 34, y: y + 3, width: 2, height: 2))
                fill(c, C.leafDark, CGRect(x: 36, y: y - 1, width: 2, height: 4))
            }
        }
    }

    /// Red toolbox on the floor to his right (world space).
    private static func drawToolbox(_ c: CGContext) {
        fill(c, C.steelDark, CGRect(x: 119, y: 62, width: 3, height: 9))          // handle
        fill(c, C.steelDark, CGRect(x: 131, y: 62, width: 3, height: 9))
        fill(c, C.steelDark, CGRect(x: 119, y: 62, width: 15, height: 3))
        fill(c, C.tulip, CGRect(x: 109, y: 70, width: 35, height: 16))           // box
        fill(c, C.tulipDark, CGRect(x: 109, y: 70, width: 35, height: 4))        // lid
        fill(c, C.steel, CGRect(x: 124, y: 76, width: 5, height: 3))             // latch
    }

    /// The tool he pulled out (arm space, held up in his right hand): wrench, screwdriver or pliers.
    private static func drawHandTool(_ c: CGContext, _ kind: Int) {
        switch kind {
        case 0:                                                                 // wrench
            fill(c, C.steel, CGRect(x: 104, y: 9, width: 5, height: 24))
            fill(c, C.steel, CGRect(x: 98, y: -3, width: 17, height: 12))
            fill(c, C.ink, CGRect(x: 103, y: -3, width: 7, height: 6))             // open jaw
        case 1:                                                                 // screwdriver
            fill(c, C.gold, CGRect(x: 101, y: 17, width: 11, height: 16))
            fill(c, C.wood, CGRect(x: 101, y: 21, width: 11, height: 2))
            fill(c, C.steel, CGRect(x: 105, y: 0, width: 3, height: 17))
            fill(c, C.steelDark, CGRect(x: 105, y: -2, width: 3, height: 2))
        default:                                                                // pliers
            fill(c, C.tulip, CGRect(x: 99, y: 18, width: 4, height: 15))
            fill(c, C.tulip, CGRect(x: 110, y: 18, width: 4, height: 15))
            fill(c, C.steel, CGRect(x: 101, y: 12, width: 11, height: 6))
            fill(c, C.steel, CGRect(x: 103, y: 0, width: 3, height: 12))
            fill(c, C.steel, CGRect(x: 107, y: 0, width: 3, height: 12))
        }
    }

    /// A mini Clawd (the subagent), right under the big hammer, building his own little wall
    /// half a beat out of step. Each big strike squashes him and makes him wince.
    private static func drawHelper(_ c: CGContext, _ t: Double) {
        let s: CGFloat = 0.45
        let ht = t + hammerPeriod / 2
        let since = t < hammerImpact ? 99 : fmod(t - hammerImpact, hammerPeriod)
        let bonk = CGFloat(max(0, 1 - since / 0.22))
        let x0 = 133 - G.bodyPivot.x * s                          // his head's centre is where the hammer lands
        drawWall(c, ht, at: x0 + 135 * s - 3, cols: 3)                // full-size bricks, at the end of his hammer
        c.saveGState()
        c.translateBy(x: x0, y: G.ground)
        c.scaleBy(x: 1, y: 1 - 0.22 * bonk * bonk)               // squashed into the floor
        c.translateBy(x: 0, y: -G.ground * s)
        c.scaleBy(x: s, y: s)
        var p = workingPose(ht)
        if bonk > 0.2 { p.eyes = .happy; p.eyeDX = 0 }          // eyes squeezed shut
        drawMascot(c, p, prop: drawHammer)
        drawSparks(c, ht)
        c.restoreGState()
    }

    // MARK: Idle acts

    /// Minimized to a single button: he stays put. Mostly breathing and blinking, and about every
    /// 18 seconds one small act that doesn't move him around.
    private static func drawCompactIdle(_ c: CGContext, _ t: Double, seed: Int) {
        let period = 18.0
        let n = Int(floor(max(0, t) / period))
        let u = max(0, t) - Double(n) * period - 6       // the act starts 6 s into each period
        let calm: [IdleAct] = [.watch, .nightYawn, .sneeze, .bubblegum, .bubbles, .stretch, .shades]
        var roll = LCG(seed &* 17 &+ n &* 131)
        let act = calm[Int(roll.next() * Double(calm.count)) % calm.count]
        guard n > 0 || t > 6, u >= 0, u < actDuration(act) else {
            var p = Pose(); breathe(&p, t); blink(&p, t)
            drawMascot(c, p); return
        }
        var p = actPose(act, u, t: t)
        p.gx = 0; p.gy = min(0, p.gy)                     // never wander off
        var bodyProp: ((CGContext) -> Void)?
        var armProp: ((CGContext) -> Void)?
        let a = env(u, 0.3, actDuration(act) - 0.3, actDuration(act))      // props pop in and out
        switch act {
        case .watch: armProp = { c in popIn(c, a, at: CGPoint(x: 99, y: 37), drawWatch) }
        case .bubbles: armProp = { c in popIn(c, a, at: CGPoint(x: 96, y: 35), drawWand) }
        case .bubblegum: bodyProp = { c in drawGum(c, u) }
        case .shades: bodyProp = { c in drawShades(c, u, p) }
        default: break
        }
        drawMascot(c, p, prop: armProp, bodyProp: bodyProp)
    }

    private static func drawIdle(_ c: CGContext, _ f: IdleFrame, _ sc: Scene, compact: Bool) {
        var p = f.pose
        if compact { p.gx = 0 } else { lastIdleGX = p.gx }
        let x = f.actT
        if !compact { drawPlant(c, species: sc.plantSpecies, growth: sc.plantGrowth, popT: sc.plantPopT, sparkle: f.act == .water ? x : -1) }
        var armProp: ((CGContext) -> Void)?
        var bodyProp: ((CGContext) -> Void)?
        let hand = CGPoint(x: 100, y: 30)
        let a = f.act.map { env(x, 0.3, actDuration($0) - 0.3, actDuration($0)) } ?? 1     // props pop in and out
        switch f.act {
        case .coffee?: bodyProp = { c in drawMug(c, x) }
        case .bubbles?: armProp = { c in popIn(c, a, at: CGPoint(x: 96, y: 35), drawWand) }
        case .watch?: armProp = { c in popIn(c, a, at: CGPoint(x: 99, y: 37), drawWatch) }
        case .water?: armProp = { c in popIn(c, a, at: hand, drawCan) }
        case .shades?: bodyProp = { c in drawShades(c, x, p) }
        case .bubblegum?: bodyProp = { c in drawGum(c, x) }
        default: break
        }
        drawMascot(c, p, prop: armProp, bodyProp: bodyProp)
        guard !compact else { return }
        c.saveGState()
        c.translateBy(x: p.gx, y: 0)
        switch f.act {
        case .juggle?: drawJuggleBalls(c, x)
        case .sneeze?: drawSneeze(c, x)
        case .water?: drawDrops(c, x)
        case .bubbles?: drawBubbles(c, x)
        default: break
        }
        c.restoreGState()
        switch f.walk {
        case .chaseBug: drawButterfly(c, f.walkT, gx: p.gx, dir: f.dir)
        case .kickBall: drawBall(c, f.walkT, from: f.startX, dir: f.dir)
        default: break
        }
    }

    private static func fill(_ c: CGContext, _ col: CGColor, _ r: CGRect) { c.setFillColor(col); c.fill(r) }

    /// A disc (or, with `ring`, just its outline) built from square cells, so round things match his
    /// blocky look. The centre snaps to the cell grid, so moving ones step like pixel art too.
    private static func pixelDisc(_ c: CGContext, _ col: CGColor, cx: CGFloat, cy: CGFloat, r: CGFloat,
                                  cell: CGFloat, ring: CGFloat = 0) {
        let x0 = (cx / cell).rounded() * cell, y0 = (cy / cell).rounded() * cell
        let n = Int(ceil(r / cell))
        c.setFillColor(col)
        for gy in -n..<n {
            for gx in -n..<n {
                let px = (CGFloat(gx) + 0.5) * cell, py = (CGFloat(gy) + 0.5) * cell
                let d = (px * px + py * py).squareRoot()
                guard d <= r, ring == 0 || d >= r - ring else { continue }
                c.fill(CGRect(x: x0 + CGFloat(gx) * cell, y: y0 + CGFloat(gy) * cell, width: cell, height: cell))
            }
        }
    }

    private static var plantDrawnAt: Double = -100, plantShownAt: Double = -100
    /// Off for still renders (README pictures), where every frame is a "first" frame.
    static var animatePlantIn = true

    /// Today's plant, in a pot past the right end of his walk. `growth` 0...1: a sprout, then leaves,
    /// a bud at 0.7 and the bloom at 1. Each species is drawn on a 3-unit pixel grid.
    private static func drawPlant(_ c: CGContext, species: Int, growth g: Double, popT: Double, sparkle: Double) {
        let cx: CGFloat = 207, ground = G.ground, soil = ground - 13, cell: CGFloat = 3
        let stage = PlantTracker.stage(for: g)
        // Back on screen after Done/working: the plant pops up out of its pot instead of blinking in.
        let now = CACurrentMediaTime()
        if now - plantDrawnAt > 0.3 && animatePlantIn { plantShownAt = now }
        plantDrawnAt = now
        let appear = seg(now - plantShownAt, 0, 0.25)      // quick: a pop, not a grow
        let bud = stage >= 4, bloom = stage >= 5
        // b(color, x, y, w, h): cells, x from the stem's column, y up from the soil
        func b(_ col: CGColor, _ x: Int, _ y: Int, _ w: Int = 1, _ h: Int = 1) {
            fill(c, col, CGRect(x: cx - cell / 2 + CGFloat(x) * cell, y: soil - CGFloat(y + h) * cell,
                                width: CGFloat(w) * cell, height: CGFloat(h) * cell))
        }
        func height(_ full: Int) -> Int {
            let k = min(1, g / 0.7)
            return max(2, Int((Double(full) * (0.3 + 0.7 * k)).rounded()))
        }
        var top = 2                                   // highest cell, for the sparkles

        c.saveGState()
        if appear < 1 {                               // grows with the pot, from the floor
            let s = CGFloat(max(0, backOut(appear)))
            c.translateBy(x: cx, y: ground); c.scaleBy(x: s, y: s); c.translateBy(x: -cx, y: -ground)
        }
        if popT < 0.45 {                              // a little pop when it grows a stage
            let s = 1 + 0.18 * CGFloat(sin(.pi * popT / 0.45))
            c.translateBy(x: cx, y: soil); c.scaleBy(x: s, y: s); c.translateBy(x: -cx, y: -soil)
        }
        if stage == 0 && species != 7 {               // everyone starts as the same sprout
            b(C.leafDark, 0, 0); b(C.leaf, -1, 1); b(C.leaf, 1, 1)
        } else {
            switch species {
            case 0: // sunflower
                let h = height(12); top = h + 5
                b(C.leafDark, 0, 0, 1, h)
                for (i, y) in stride(from: 2, to: h - 1, by: 3).enumerated() {
                    if i % 2 == 0 { b(C.leaf, -2, y, 2, 1); b(C.leaf, -2, y + 1) } else { b(C.leaf, 1, y, 2, 1); b(C.leaf, 2, y + 1) }
                }
                if bloom {
                    b(C.gold, -1, h, 3, 1); b(C.gold, -2, h + 1, 5, 3); b(C.gold, -1, h + 4, 3, 1)
                    b(C.gold, -3, h + 2); b(C.gold, 3, h + 2); b(C.gold, 0, h + 5)
                    b(C.coffee, -1, h + 1, 3, 3); b(C.wood, 0, h + 2)
                } else if bud { b(C.leafDark, -1, h, 3, 2); b(C.gold, 0, h + 2) ; top = h + 2 }
            case 1: // tulip
                let h = height(8); top = h + 3
                b(C.leafDark, 0, 0, 1, h)
                b(C.leaf, -1, 0, 1, 2); b(C.leaf, -2, 1, 1, 3); b(C.leaf, 1, 0, 1, 2)
                if stage >= 2 { b(C.leaf, 2, 1, 1, 2) }
                if bloom {
                    b(C.tulip, -1, h, 3, 3); b(C.tulip, -1, h + 3); b(C.tulip, 1, h + 3)
                    b(C.tulipDark, 0, h, 1, 2)
                } else if bud { b(C.tulip, 0, h, 1, 2); b(C.leaf, -1, h); b(C.leaf, 1, h); top = h + 1 }
            case 2: // cactus
                let h = height(7); top = h + 1
                b(C.cactus, -1, 0, 3, h - 1); b(C.cactus, 0, h - 1)
                b(C.cactusDark, 0, 0, 1, h - 1)
                if stage >= 2 { let y = max(1, h / 2 - 1); b(C.cactus, 2, y); b(C.cactus, 3, y, 1, 3) }
                if stage >= 3 { let y = max(1, h / 2); b(C.cactus, -2, y); b(C.cactus, -3, y, 1, 2) }
                for (sx, sy) in [(-1, 1), (1, 3), (-1, 4), (1, 6)] where sy < h - 1 { b(C.paper.copy(alpha: 0.7)!, sx, sy) }
                if bloom {
                    b(C.pink, -1, h, 3, 1); b(C.pink, 0, h + 1); b(C.gold, 0, h)
                } else if bud { b(C.pink, 0, h) }
            case 3: // fern
                let h = height(7); top = h + 1
                b(C.leafDark, 0, 0, 1, h)
                for y in stride(from: 1, to: h, by: 2) { b(C.leaf, -1, y); b(C.leaf, 1, y + 1) }
                let reach = min(5, 1 + stage)
                for side in [-1, 1] {                             // arching side fronds
                    for i in 1...reach {
                        let y = min(i, 4) - (i > 4 ? 1 : 0)
                        b(C.leafDark, side * (i + 1), y)
                        b(C.leaf, side * (i + 1), y + 1)
                    }
                }
                if bloom { b(C.leafBright, 0, h, 1, 1); b(C.leafBright, 1, h + 1); b(C.leafBright, -6, 4); b(C.leafBright, 6, 4) }
                else if bud { b(C.leaf, 0, h); b(C.leaf, 1, h + 1) }
            case 4: // rose
                let h = height(10); top = h + 4
                b(C.leafDark, 0, 0, 1, h)
                for (i, y) in stride(from: 2, to: h - 1, by: 3).enumerated() {
                    b(C.leaf, i % 2 == 0 ? -1 : 1, y); b(C.leaf, i % 2 == 0 ? -2 : 2, y + 1)
                }
                if bloom {
                    b(C.tulip, -1, h, 3, 1); b(C.tulip, -2, h + 1, 5, 2); b(C.tulip, -1, h + 3, 3, 1)
                    b(C.roseDark, 0, h + 1); b(C.roseDark, 1, h + 2); b(C.roseDark, -1, h + 2)
                    b(C.leaf, -2, h); b(C.leaf, 2, h)
                } else if bud { b(C.tulip, 0, h, 1, 2); b(C.leaf, -1, h); b(C.leaf, 1, h); top = h + 1 }
            case 5: // lavender
                let h = height(9); top = h
                b(C.sage, -1, 0, 1, 2); b(C.sage, 1, 0, 1, 2); b(C.sage, -2, 1); b(C.sage, 2, 1)
                for (x, dh) in [(-2, 2), (0, 0), (2, 1)] {
                    let sh = max(2, h - dh)
                    b(C.sage, x, 0, 1, sh)
                    if bloom {
                        for k in 0..<4 { b(k % 2 == 0 ? C.lav : C.lavDark, x, sh - 1 - k); b(C.lav, x + (k % 2 == 0 ? -1 : 1), sh - 1 - k) }
                        b(C.lav, x, sh)
                    } else if bud { b(C.lavDark, x, sh - 1); b(C.lavDark, x, sh - 3) }
                }
            case 6: // daisies
                let h = height(6); top = h + 2
                b(C.leaf, -1, 0); b(C.leaf, 1, 0); b(C.leaf, -2, 1); b(C.leaf, 2, 1)
                for (x, dh) in [(-3, 2), (0, 0), (3, 1)] where stage >= 2 || x == 0 {
                    let sh = max(1, h - dh)
                    b(C.leafDark, x, 0, 1, sh)
                    if bloom {
                        b(C.paper, x - 1, sh + 1, 3, 1); b(C.paper, x, sh, 1, 3); b(C.gold, x, sh + 1)
                    } else if bud { b(C.paper, x, sh) }
                }
            case 7: // mushrooms
                let s = min(1, g / 0.7)
                let hs = 1 + Int(3 * s)
                b(C.paper, 0, 0, 1, hs)
                if bloom {
                    b(C.tulip, -3, hs, 7, 1); b(C.tulip, -2, hs + 1, 5, 1); b(C.tulip, -1, hs + 2, 3, 1)
                    b(C.paper, -2, hs); b(C.paper, 1, hs + 1); b(C.paper, 2, hs)
                    top = hs + 2
                } else if stage >= 1 {
                    b(C.tulip, -2, hs, 5, 1); b(C.tulip, -1, hs + 1, 3, 1); b(C.paper, 1, hs)
                    top = hs + 1
                } else { b(C.tulip, -1, hs, 3, 1); top = hs }
                if stage >= 2 { b(C.paper, -4, 0); b(C.tulip, -5, 1, 3, 1); b(C.tulip, -4, 2) }
                if stage >= 3 { b(C.paper, 4, 0); b(C.tulip, 3, 1, 3, 1); b(C.paper, 3, 1) }
            default: // bonsai
                let h = height(6); top = h + 2
                let trunk = [0, 0, 1, 1, 0, -1, -1]
                for y in 0..<h { b(C.wood, trunk[min(y, trunk.count - 1)], y) }
                b(C.wood, -1, 0); b(C.wood, 1, 0)                     // roots
                let tx = trunk[min(h - 1, trunk.count - 1)]
                b(C.leafDark, tx - 2, h, 5, 2); b(C.leaf, tx - 1, h + 1, 3, 1)
                if stage >= 2 { b(C.wood, 2, 3); b(C.leafDark, 2, 4, 3, 1); b(C.leaf, 3, 4) }
                if stage >= 3 { b(C.wood, -1, 2); b(C.leafDark, -4, 2, 3, 1); b(C.leaf, -3, 2) }
                if bloom {
                    for (x, y) in [(tx - 2, h + 1), (tx + 1, h), (tx + 2, h + 1), (4, 4), (-4, 2), (tx, h + 1)] { b(C.pink, x, y) }
                } else if bud { b(C.pink.copy(alpha: 0.6)!, tx + 1, h + 1); b(C.pink.copy(alpha: 0.6)!, 3, 4) }
            }
        }
        c.restoreGState()

        popIn(c, appear, at: CGPoint(x: cx, y: ground)) { c in
            fill(c, C.pot, CGRect(x: 194, y: ground - 13, width: 25, height: 4))     // rim
            fill(c, C.pot, CGRect(x: 197, y: ground - 9, width: 19, height: 9))
            fill(c, C.potDark, CGRect(x: 197, y: ground - 9, width: 19, height: 2))  // under the rim
        }

        let topY = soil - CGFloat(top + 1) * cell
        if popT < 0.6 {                                                           // pop sparkles
            let u = CGFloat(popT / 0.6)
            c.setFillColor(C.gold.copy(alpha: 1 - u)!)
            for (dx, dy) in [(-1.0, -1.0), (1.0, -1.0), (-1.3, 0.3), (1.3, 0.3)] {
                let px = cx + CGFloat(dx) * (8 + 10 * u), py = topY + 6 + CGFloat(dy) * (6 + 8 * u)
                c.fill(CGRect(x: (px / 3).rounded() * 3, y: (py / 3).rounded() * 3, width: 3, height: 3))
            }
        }
        if sparkle > 2.6 && sparkle < 3.4 {                                       // freshly watered
            let a = CGFloat(sin(.pi * seg(sparkle, 2.6, 3.4)))
            c.setFillColor(C.paper.copy(alpha: a)!)
            for (dx, dy) in [(-15.0, 6.0), (11.0, -2.0), (-3.0, -8.0)] {
                c.fill(CGRect(x: cx + CGFloat(dx), y: topY + CGFloat(dy), width: 3, height: 3))
            }
        }
    }

    // Right-hand props (right-arm space: the hand square is x 85...107, y 22...44).

    /// Mug in front of his face (body space). He has no mouth, so it rises to just under his eyes.
    private static func drawMug(_ c: CGContext, _ x: Double) {
        let hold = CGFloat(env(x, 0.4, 3.3, 3.8))
        let sip = CGFloat(x > 1.0 && x < 2.3 ? sin(.pi * seg(x, 1.0, 2.3)) : 0)
        guard hold > 0.02 else { return }
        c.saveGState()
        c.setAlpha(min(1, hold * 1.6))
        let y = 40 - 14 * sip                                   // held low, lifted under his eyes
        c.translateBy(x: 53, y: y); c.rotate(by: rad(-8 * sip)); c.translateBy(x: -53, y: -y)
        fill(c, C.paper, CGRect(x: 45, y: y - 8, width: 16, height: 17))         // mug
        fill(c, C.paper, CGRect(x: 61, y: y - 4, width: 4, height: 9))           // handle
        fill(c, C.coffee, CGRect(x: 46, y: y - 8, width: 14, height: 3))         // coffee
        fill(c, C.steel, CGRect(x: 45, y: y + 3, width: 16, height: 2))          // a stripe
        c.restoreGState()
        for i in 0..<3 {                                        // steam
            let u = fmod(x * 0.8 + Double(i) / 3, 1)
            c.setFillColor(C.paper.copy(alpha: 0.6 * CGFloat(sin(.pi * u)) * hold)!)
            c.fill(CGRect(x: 48 + CGFloat(i) * 4 + CGFloat(2 * sin(u * 9)), y: y - 12 - CGFloat(16 * u), width: 2, height: 4))
        }
    }

    /// Bubble wand in the right hand (arm space).
    /// Arm space: the stick runs from his hand across to the hoop, which sits in front of his mouth.
    private static func drawWand(_ c: CGContext) {
        fill(c, C.gold, CGRect(x: 65, y: 34, width: 34, height: 3))
        pixelDisc(c, C.gold, cx: 58, cy: 35.5, r: 8, cell: 2.5, ring: 2.6)
    }

    /// Soap bubbles from two blows: drift up and to the right, wobble, then pop.
    private static func drawBubbles(_ c: CGContext, _ x: Double) {
        let starts: [Double] = [0.75, 0.95, 1.15, 2.25, 2.45, 2.7]
        for (i, t0) in starts.enumerated() {
            let u = (x - t0) / 1.5
            guard u >= 0, u <= 1.08 else { continue }
            var r = LCG(i * 17 + 3)
            // Out of the hoop at his mouth, off to the right past his eye, then up and away.
            let bx = 54 + CGFloat(80 * u) + CGFloat(4 * sin(u * 9 + Double(i)) * u) + CGFloat(r.next() * 8 * u)
            let by = 30 - CGFloat(40 * pow(u, 1.6)) + CGFloat((r.next() - 0.5) * 8 * u)
            if u > 1 {                                          // pop
                c.setFillColor(C.paper.copy(alpha: 0.8)!)
                for (dx, dy) in [(-4.0, 0.0), (4.0, 0.0), (0.0, -4.0), (0.0, 4.0)] {
                    c.fill(CGRect(x: bx + CGFloat(dx) - 1, y: by + CGFloat(dy) - 1, width: 2, height: 2))
                }
                continue
            }
            let rad = CGFloat(4.5 + 3 * u + r.next() * 2)
            pixelDisc(c, C.bug.copy(alpha: 0.8)!, cx: bx, cy: by, r: rad, cell: 2, ring: 2.1)
            fill(c, C.paper.copy(alpha: 0.8)!, CGRect(x: ((bx - rad * 0.5) / 2).rounded() * 2, y: ((by - rad * 0.5) / 2).rounded() * 2, width: 2, height: 2))   // shine
        }
    }

    private static func drawWatch(_ c: CGContext) {
        fill(c, C.ink, CGRect(x: 86, y: 36, width: 20, height: 4))      // strap
        fill(c, C.gold, CGRect(x: 95, y: 33, width: 9, height: 9))      // face
        fill(c, C.paper, CGRect(x: 97, y: 35, width: 5, height: 5))
        fill(c, C.ink, CGRect(x: 99, y: 35, width: 1, height: 3))
    }

    private static func drawCan(_ c: CGContext) {
        fill(c, C.steel, CGRect(x: 100, y: 20, width: 18, height: 15))
        fill(c, C.steelDark, CGRect(x: 102, y: 15, width: 13, height: 3))   // handle
        fill(c, C.steel, CGRect(x: 117, y: 22, width: 12, height: 3))       // spout
        fill(c, C.steel, CGRect(x: 127, y: 19, width: 4, height: 6))
    }

    // Body props (body space: the body is x 11...96, y 0...60; eyes around y 12...23).

    /// The book from our side: the back of its covers and the spine, with a thin strip of page
    /// edges along the top. (He's the one reading the pages.)
    private static func drawBook(_ c: CGContext, _ x: Double) {
        fill(c, C.paper, CGRect(x: 29, y: 28, width: 49, height: 3))             // page edges peeking over the top
        fill(c, C.capDark, CGRect(x: 27, y: 30, width: 26, height: 20))          // left cover
        fill(c, C.capDark, CGRect(x: 54, y: 30, width: 26, height: 20))          // right cover
        fill(c, C.cap, CGRect(x: 29, y: 32, width: 22, height: 2))               // a little cover trim
        fill(c, C.cap, CGRect(x: 56, y: 32, width: 22, height: 2))
        fill(c, C.ink, CGRect(x: 52, y: 29, width: 3, height: 22))               // spine
        fill(c, C.gold, CGRect(x: 60, y: 40, width: 12, height: 3))              // title band
        let u = fmod(x, 3.2)                                                    // now and then a page flicks over the top
        if u > 2.6 {
            let v = seg(u, 2.6, 3.05)
            let px = 74 - CGFloat(40 * v)
            fill(c, C.paper, CGRect(x: px, y: 25 - CGFloat(4 * sin(.pi * v)), width: 8, height: 3))
        }
    }

    private static func drawShades(_ c: CGContext, _ x: Double, _ p: Pose) {
        var dy: CGFloat = 0
        if x < 0.8 { dy = CGFloat(-26 * (1 - power2Out(seg(x, 0.3, 0.8)))) }
        if x > 3.4 { dy = CGFloat(-26 * power2InOut(seg(x, 3.4, 3.9))) }
        guard x > 0.3 else { return }
        c.saveGState(); c.translateBy(x: p.eyeDX, y: p.eyeDY + dy)
        c.setAlpha(x > 3.4 ? CGFloat(1 - seg(x, 3.6, 3.9)) : 1)
        for ex in G.eyeX {
            fill(c, C.lens, CGRect(x: ex - 5, y: G.eyeY - 3, width: 21, height: 15))
            fill(c, C.paper, CGRect(x: ex - 2, y: G.eyeY, width: 4, height: 3))   // glint
        }
        fill(c, C.lens, CGRect(x: G.eyeX[0] + 16, y: G.eyeY, width: G.eyeX[1] - G.eyeX[0] - 21, height: 3))   // bridge
        c.restoreGState()
    }

    private static func drawGum(_ c: CGContext, _ x: Double) {
        if x < 2.7 {
            guard x > 0.4 else { return }
            let r = CGFloat(2 + 13 * power2Out(seg(x, 0.4, 2.6)) + 0.8 * sin(x * 14))
            pixelDisc(c, C.pink, cx: 54, cy: 39, r: r, cell: 3)
            fill(c, C.paper, CGRect(x: ((53.5 - r * 0.5) / 3).rounded() * 3, y: ((40 - r * 0.6) / 3).rounded() * 3, width: 3, height: 3))
        } else if x < 3.9 {                                                  // pop: gum on his face
            c.setFillColor(C.pink.copy(alpha: CGFloat(1 - seg(x, 3.2, 3.9)))!)
            for r in [CGRect(x: 22, y: 22, width: 22, height: 9), CGRect(x: 58, y: 20, width: 24, height: 10),
                      CGRect(x: 36, y: 33, width: 34, height: 9), CGRect(x: 30, y: 29, width: 8, height: 6)] { c.fill(r) }
        }
    }

    // World-space extras (relative to where he stands).

    private static func drawJuggleBalls(_ c: CGContext, _ x: Double) {
        let e = CGFloat(env(x, 0.3, 3.9, 4.2))
        for i in 0..<3 {
            let u = fmod(x * 0.9 + Double(i) / 3, 1)            // up from one hand, over his head, into the other
            let bx = CGFloat(lerp(108, -2, u))
            let by = 26 - 38 * CGFloat(sin(.pi * u))
            c.setFillColor([C.gold, C.bug, C.pink][i].copy(alpha: e)!)     // not his own orange
            c.fill(CGRect(x: bx - 5, y: by - 5, width: 10, height: 10))
        }
    }

    private static func drawSneeze(_ c: CGContext, _ x: Double) {
        guard x > 1.0 && x < 1.7 else { return }
        let u = seg(x, 1.0, 1.7)
        c.setFillColor(C.paper.copy(alpha: CGFloat(1 - u))!)
        for i in 0..<6 {
            let f = 1 + Double(i) * 0.25
            c.fill(CGRect(x: 108 + CGFloat(34 * u * f), y: 24 + CGFloat(10 * u * f) + CGFloat(i % 3 - 1) * 5, width: 3, height: 3))
        }
    }

    private static func drawDrops(_ c: CGContext, _ x: Double) {
        guard x > 1.2 && x < 2.6 else { return }
        c.setFillColor(C.bug)
        for i in 0..<4 {
            let u = fmod((x - 1.2) * 1.6 + Double(i) / 4, 1)
            c.fill(CGRect(x: 133 + CGFloat(i % 2) * 3, y: 24 + CGFloat(46 * u), width: 2, height: 4))
        }
    }

    private static func drawButterfly(_ c: CGContext, _ w: Double, gx: CGFloat, dir: CGFloat) {
        let D = variantDuration
        let leave = seg(w, D - 0.7, D)
        let bx = gx + 53 + dir * 44 + CGFloat(8 * sin(w * 5)) + dir * CGFloat(30 * leave)
        let by = -4 + CGFloat(6 * sin(w * 6.5)) - CGFloat(30 * power2InOut(leave))
        let a = CGFloat(min(seg(w, 0, 0.3), 1 - leave))
        let flap = CGFloat(5 + 11 * abs(cos(w * 18)))                       // never fully edge-on
        c.setFillColor(C.bug.copy(alpha: a)!)
        c.fill(CGRect(x: bx - flap - 2, y: by - 11, width: flap, height: 13))     // upper wings
        c.fill(CGRect(x: bx + 2, y: by - 11, width: flap, height: 13))
        c.setFillColor(C.pink.copy(alpha: a)!)
        c.fill(CGRect(x: bx - flap * 0.7 - 2, y: by + 2, width: flap * 0.7, height: 9))   // lower wings
        c.fill(CGRect(x: bx + 2, y: by + 2, width: flap * 0.7, height: 9))
        c.setFillColor(C.ink.copy(alpha: a)!)
        c.fill(CGRect(x: bx - 2, y: by - 12, width: 4, height: 22))
    }

    private static func drawBall(_ c: CGContext, _ w: Double, from x0: CGFloat, dir: CGFloat) {
        let D = variantDuration
        let start = x0 + (dir > 0 ? 112 : -10)
        let tx = power2Out(seg(w, 0.6, 1.9))
        let bx = start + dir * (walkDistance - 14) * CGFloat(tx)       // stops just short of the plant
        let by = G.ground - 13 - CGFloat(16 * abs(sin(tx * .pi * 2)) * (1 - tx))
        let a = CGFloat(1 - seg(w, D - 0.5, D))
        let sprite = [".###.", "##o##", "#ooo#", "##o##", ".###."]               // a pixel soccer ball
        let cell: CGFloat = 2.6
        let sx = (bx / cell).rounded() * cell, sy = (by / cell).rounded() * cell
        for (row, line) in sprite.enumerated() {
            for (col, ch) in line.enumerated() where ch != "." {
                c.setFillColor((ch == "o" ? C.ink : C.paper).copy(alpha: a)!)
                c.fill(CGRect(x: sx + CGFloat(col) * cell, y: sy + CGFloat(row) * cell, width: cell, height: cell))
            }
        }
    }

    // MARK: Props (drawn in right-arm space; hand is around x 98...116, y 26...42)

    private static func drawHammer(_ c: CGContext) {
        // Drawn for the long (reaching) arm: the hand end is at x 107...118.
        c.setFillColor(C.wood)
        c.fill(CGRect(x: 110, y: 4, width: 5, height: 30))
        c.setFillColor(C.steel)
        c.fill(CGRect(x: 101, y: -4, width: 23, height: 11))
        c.setFillColor(C.steelDark)
        c.fill(CGRect(x: 119, y: -4, width: 5, height: 11))
        // The whole arm is drawn again on top, from inside the body to the hand, so it stays
        // joined to the body however far it swings (no gap at the shoulder).
        c.setFillColor(C.clay)
        c.fill(CGRect(x: G.rArm.minX, y: G.rArm.minY, width: G.rArm.width + 11, height: G.rArm.height))
    }

    /// Drawn in body space: raised hand on the body's top-right corner, a vertical pole, and
    /// the flag as 5-unit checker cells (white and grey, since the Touch Bar is black).
    private static func drawFlag(_ c: CGContext, _ tf: Double) {
        let k = flagKey(tf)
        let g: CGFloat = 6.5                     // big flag cells, fewer of them
        // Hand sticks out of the body's right side at arm height, gripping the pole.
        let handTop: CGFloat = G.rArm.minY
        let hx = G.rArm.minX + k.hand
        c.setFillColor(C.clay)
        c.fill(CGRect(x: hx, y: handTop, width: G.rArm.width, height: G.rArm.height))

        // When the flag whips up-left, the top of the pole kicks one cell out to the right of
        // the part in the hand, leaving a step in the pole (as in the reference).
        let poleX = hx + 15
        let topShift: CGFloat = k.shape == .leftHigh ? g : 0
        let poleTopY: CGFloat = handTop - 7 * g
        for (col, row) in flagCells(k.shape) {
            c.setFillColor((row + col) % 2 == 0 ? C.paper : C.flagDark)
            c.fill(CGRect(x: poleX + topShift + CGFloat(col) * g, y: poleTopY + CGFloat(row) * g,
                          width: g, height: g))
        }
        c.setFillColor(rgb(0xFFFFFF))   // white pole
        var y = poleTopY
        while y < handTop {
            let lower = y >= handTop - 3 * g
            c.fill(CGRect(x: lower ? poleX : poleX + topShift, y: y, width: g, height: g + 0.3))
            y += g
        }
    }

    // MARK: World effects

    private static func drawWall(_ c: CGContext, _ t: Double, at left: CGFloat = 135, cols: Int = 4) {
        // A brick lands every second hammer strike; the wall resets once it's 4 rows high.
        let strikes = t < hammerImpact ? 0 : Int((t - hammerImpact) / hammerPeriod) + 1
        let n = (strikes / 2) % (4 * cols + 1)
        for i in 0..<n {
            let row = i / cols, col = i % cols
            var y = G.ground - CGFloat(row + 1) * 8 + 1
            let x = left + CGFloat(col) * 13 + (row % 2 == 1 ? 6 : 0)
            var color = C.brick
            if i == n - 1 {
                let landed = hammerImpact + Double(2 * n - 1) * hammerPeriod
                let k = clamp01((t - landed) / 0.16)
                y -= CGFloat(14 * (1 - k) * (1 - k))
                if t - landed < 0.5 { color = C.brickNew }
            }
            c.setFillColor(color)
            c.fill(CGRect(x: x, y: y, width: 12, height: 7))
        }
    }

    private static func drawSparks(_ c: CGContext, _ t: Double) {
        guard t >= hammerImpact else { return }
        let k = Int((t - hammerImpact) / hammerPeriod)
        let age = t - (hammerImpact + Double(k) * hammerPeriod)
        guard age < 0.26 else { return }
        var rng = LCG(k)
        for i in 0..<6 {
            let ang = -Double.pi * (0.15 + 0.7 * rng.next())
            let v = 90 + 80 * rng.next()
            let x = 133 + cos(ang) * v * age
            let y = 52 + sin(ang) * v * age + 260 * age * age
            c.setFillColor(i % 2 == 0 ? C.gold : C.paper)
            let sz: CGFloat = age < 0.15 ? 4 : 3
            c.fill(CGRect(x: (x / 2).rounded() * 2, y: (y / 2).rounded() * 2, width: sz, height: sz))
        }
    }

    // MARK: Celebration (sprite frames measured from the reference clip)

    /// One stomp frame. Drawn on the reference's pixel grid: P = one leg width, x in pixels
    /// from the body's left edge, y in pixels up from the ground. Frames: 0 squat, 1-3 reach
    /// up-right (the tilt is drawn as half-pixel steps, not a rotation), 4 squat, 5-7 mirrored.
    private static func drawStompSprite(_ c: CGContext, _ frame: Int) {
        let P: CGFloat = G.legW
        let mirrored = frame >= 5
        let f = frame >= 4 ? frame - 4 : frame
        func px(_ x: CGFloat) -> CGFloat { mirrored ? 8 - x : x }
        // Pieces are collected and filled as one shape, so touching columns have no seams.
        var rects: [CGRect] = []
        func cell(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
            let a = px(x0), b = px(x1)
            rects.append(CGRect(x: G.body.minX + min(a, b) * P, y: G.ground - y1 * P,
                                width: abs(b - a) * P, height: (y1 - y0) * P))
        }
        var eyes: [(CGFloat, CGFloat)] = []
        if f == 0 {
            // Squat: low body, both hands straight out as full squares, stubby legs.
            for lx in [0, 2, 5, 7] as [CGFloat] { cell(lx, 0, lx + 1, 1.5) }
            cell(0, 1, 8, 6.75)
            cell(-2, 1.75, 0, 3.75)
            cell(8, 1.75, 10, 3.75)
            eyes = [(0.9, 3.75), (5.9, 3.75)]
        } else {
            let reachHigh = f == 2
            let lift: CGFloat = f == 3 ? 0.3 : (f == 2 ? 0.3 : 0)   // stomp: far legs leave the ground
            let drop: CGFloat = reachHigh ? -0.25 : 0
            // Legs: near pair planted, far pair (under the raised hand) a little shorter.
            cell(0, 0, 1, 2.6); cell(2, 0, 3, 2.6)
            cell(5, lift, 6, 3.1); cell(7, lift, 8, 3.1)
            // Body columns step up towards the raised hand.
            cell(0, 2.33 + drop, 2, 8.5 + drop)
            cell(2, 2.33 + drop, 4, 9.0 + drop)
            cell(4, 2.8 + drop, 8, 9.5 + drop)
            // Raised hand: a tall block on the top corner; angled further out when reaching high.
            if reachHigh {
                cell(7.5, 8.2, 8, 9.6)
                cell(7.9, 8.25, 9.5, 10.45)
                cell(8, 7.9, 9.0, 8.3)
                cell(8, 7.6, 8.5, 7.95)
            } else {
                cell(7.75, 7.5, 9.75, 10.4)
            }
            // Other hand sticks straight out (lower on the high reach).
            if reachHigh { cell(-2, 2.9, 0, 4.9) } else { cell(-2, 4.25, 0, 6.3) }
            eyes = [(0.9, 6.45 + drop), (6.0, 7.5 + drop)]
        }
        c.setFillColor(C.clay)
        c.beginPath(); c.addRects(rects); c.fillPath()
        rects.removeAll()
        for (ex, ey) in eyes { cell(ex, ey, ex + 1, ey + 1) }
        c.setFillColor(C.eye)
        c.beginPath(); c.addRects(rects); c.fillPath()
    }

    /// Confetti burst sprite, transcribed from the reference's 8 frames. Each frame is a fixed
    /// scatter of 12 px squares (pairs make the bars and diagonals) in a 235 px cell: a tight
    /// cluster that spreads, drifts down and thins out to one dot. The whole cell moves through
    /// the air with the article's particleYOffsets. 0 = orange, 1 = pink, 2 = blue.
    private static let burstY: [CGFloat] = [-65, -72, -76, -70, -58, -42, -22, 0]
    private static let burstFrames: [[(CGFloat, CGFloat, Int)]] = [
        [(43, 39, 0), (55, 39, 0), (103, 44, 1), (91, 56, 1), (18, 72, 2), (18, 84, 2),
         (56, 72, 1), (56, 84, 1), (103, 86, 0), (91, 98, 0), (30, 109, 2), (42, 121, 2),
         (113, 119, 2), (101, 131, 2)],
        [(67, 20, 0), (79, 20, 0), (135, 20, 1), (147, 20, 1), (67, 46, 1), (79, 58, 1),
         (19, 51, 2), (31, 63, 2), (114, 85, 0), (126, 85, 0), (54, 109, 2), (66, 109, 2),
         (149, 121, 2), (161, 133, 2)],
        [(81, 21, 0), (69, 33, 0), (149, 32, 1), (161, 44, 1), (69, 65, 1), (81, 65, 1),
         (12, 78, 2), (24, 78, 2), (116, 86, 0), (128, 98, 0), (55, 109, 2), (43, 121, 2),
         (163, 127, 2), (163, 139, 2)],
        [(73, 26, 0), (73, 38, 0), (204, 34, 1), (204, 46, 1), (67, 66, 1), (55, 78, 1),
         (17, 92, 2), (140, 92, 0), (152, 92, 0), (37, 119, 2), (37, 131, 2),
         (198, 136, 2), (186, 148, 2)],
        [(70, 56, 0), (82, 68, 0), (204, 88, 1), (70, 109, 1), (17, 120, 2), (157, 127, 0),
         (32, 154, 2), (198, 172, 2), (186, 184, 2)],
        [(59, 99, 0), (189, 127, 1), (17, 193, 2), (177, 222, 2)],
        [(17, 149, 0), (147, 176, 1)],
        [(17, 203, 1)],
    ]
    private static let confettiColors: [CGColor] = [rgb(0xD97757), rgb(0xC46686), rgb(0x6A9BCC)]

    private static func drawConfetti(_ c: CGContext, _ t: Double) {
        // Burst 1 fires one frame in, when the right hand is up; burst 2 (mirrored, from the
        // left) fires six frames in, at the opposite stomp. Each repeats every 8 frames.
        let cycle = 8 * stompFrame
        let k: CGFloat = 0.42                      // reference px -> mascot units (square ~ half a leg)
        let cellW = 235 * k
        let sq = 12 * k
        for (delay, mirrored) in [(stompFrame, false), (6 * stompFrame, true)] {
            guard t >= delay else { continue }
            let n = floor((t - delay) / cycle)
            let start = delay + n * cycle
            guard start < celebrateDuration else { continue }
            let frame = Int((t - start) / stompFrame)
            guard frame < 8 else { continue }
            let cellX = mirrored ? G.body.midX + 15 - cellW : G.body.midX - 15
            let cellY: CGFloat = -40 + burstY[frame] * 0.6
            for (x, y, col) in burstFrames[frame] {
                let lx = mirrored ? cellW - x * k - sq : x * k      // scale(-1, 1) for burst 2
                c.setFillColor(confettiColors[col])
                c.fill(CGRect(x: cellX + lx, y: cellY + y * k, width: sq, height: sq))
            }
        }
    }

    /// Pixel "?" in the mascot's orange, synced to the shrug: it pops up and tips over as the
    /// hands go up, wobbles while the shrug is held, and lands with a little bounce.
    private static let questionGlyph = [
        ".###.",
        "#...#",
        "....#",
        "..##.",
        "..#..",
        ".....",
        "..#..",
    ]
    private static func drawBubble(_ c: CGContext, _ t: Double) {
        let u = fmod(t, 1.6)
        var hop = 0.0, tilt = 0.0
        if u < 0.16 { hop = sin(u / 0.16 * .pi / 2) }                                  // pop up
        else if u < 0.55 { hop = 1; tilt = 12 * sin((u - 0.16) / 0.39 * 2 * .pi) }    // wobble
        else if u < 0.7 { hop = 1 - power3In(seg(u, 0.55, 0.7)) * 1.25 }               // drop
        else if u < 0.86 { hop = lerp(-0.25, 0, power2Out(seg(u, 0.7, 0.86))) }       // bounce
        let px: CGFloat = 4
        let w = px * 5, h = px * 7
        let origin = CGPoint(x: 114, y: -12 - CGFloat(hop) * 5)
        c.saveGState()
        c.translateBy(x: origin.x + w / 2, y: origin.y + h)          // tip from the bottom dot
        c.rotate(by: rad(CGFloat(tilt)))
        c.translateBy(x: -w / 2, y: -h)
        c.setFillColor(C.clay)
        var rects: [CGRect] = []
        for (r, row) in questionGlyph.enumerated() {
            for (col, ch) in row.enumerated() where ch == "#" {
                rects.append(CGRect(x: CGFloat(col) * px, y: CGFloat(r) * px, width: px, height: px))
            }
        }
        c.beginPath(); c.addRects(rects); c.fillPath()
        c.restoreGState()
    }

    // MARK: Text

    static var workingTitleWidth: CGFloat = 82

    /// Where each choice pill was last drawn on the full bar (view coordinates), for tap hit-testing.
    static var pillRects: [(rect: NSRect, label: String)] = [] {
        didSet {   // note when the buttons appear, move, or change, for the tap safety pause
            let a = oldValue.map { "\($0.label)@\(Int($0.rect.minX))" }, b = pillRects.map { "\($0.label)@\(Int($0.rect.minX))" }
            if a != b, !b.isEmpty { pillsChangedAt = CACurrentMediaTime() }
        }
    }
    static var pillsChangedAt: Double = 0

    /// Left edge of the text column on the full bar; anything left of it is the mascot.
    static var textStartX: CGFloat = 0

    /// Built text, reused while the strings don't change (rebuilding it 30 times a second adds up).
    private static var textCache: (title: String, sub: String, t: NSAttributedString, s: NSAttributedString, tw: CGFloat, th: CGFloat, sw: CGFloat, sh: CGFloat)?

    private static func drawText(_ sc: Scene, x: CGFloat, maxX: CGFloat, bounds: CGRect) {
        if sc.options.isEmpty { pillRects = [] }
        textStartX = x
        if textCache == nil || textCache!.title != sc.title || textCache!.sub != sc.subtitle {
            let ti = NSAttributedString(string: sc.title, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
                .foregroundColor: NSColor.white,
            ])
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byTruncatingTail
            let su = NSAttributedString(string: sc.subtitle, attributes: [
                .paragraphStyle: para,
                .font: NSFont.systemFont(ofSize: 12, weight: .regular),
                .foregroundColor: NSColor(white: 1, alpha: 0.6),
            ])
            let ts = ti.size(), ss = su.size()
            textCache = (sc.title, sc.subtitle, ti, su, ts.width, ts.height, ss.width, ss.height)
        }
        let title = textCache!.t, sub = textCache!.s
        let th = textCache!.th
        let y = bounds.midY - th / 2
        // While working, the subtitle sits after a fixed column (wide enough for the longest
        // spinner verb plus "..."), so it doesn't jump as the words and dots change.
        // No title: the grey text starts right where the title would have.
        let titleCol: CGFloat = sc.title.isEmpty ? -10 : (sc.mood == .working ? workingTitleWidth : textCache!.tw)
        let subX = x + titleCol + 10
        let sh = textCache!.sh
        // Typesetting every frame is the priciest thing we draw, so the text is kept as a picture
        // and redrawn only when it (or where it goes) changes.
        // whole points, so the 2x picture lands exactly on pixels and is copied, not resampled
        let area = CGRect(x: x.rounded(.down), y: 0, width: max(0, maxX - x).rounded(.up), height: bounds.height.rounded(.up))
        let key = "\(sc.title)|\(sc.subtitle)|\(area)|\(subX)|\(sc.options.count)"
        if textImage?.key != key {
            textImage = (key, picture(area.size) {
                title.draw(at: NSPoint(x: x - area.minX, y: y - area.minY))
                if sc.options.isEmpty {
                    sub.draw(with: NSRect(x: subX - area.minX, y: y + (th - sh) / 2 + 0.5, width: max(0, maxX - subX), height: sh),
                             options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
                }
            })
        }
        if let img = textImage?.img, let c = NSGraphicsContext.current?.cgContext {
            c.saveGState()
            c.translateBy(x: area.minX, y: area.maxY); c.scaleBy(x: 1, y: -1)
            c.interpolationQuality = .none
            c.draw(img, in: CGRect(x: 0, y: 0, width: CGFloat(img.width) / 2, height: CGFloat(img.height) / 2))
            c.restoreGState()
        }
        if !sc.options.isEmpty { drawPills(sc.options, x: subX, maxX: maxX, bounds: bounds) }
    }
    private static var textImage: (key: String, img: CGImage?)?

    /// Draws into a 2x bitmap (flipped, in points) and returns it as an image.
    private static func picture(_ size: CGSize, _ draw: () -> Void) -> CGImage? {
        let s: CGFloat = 2, w = Int(ceil(size.width * s)), h = Int(ceil(size.height * s))
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: s, y: -s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage()
    }

    /// Choice-card answers styled like the app's buttons: the first one light, the rest dark.
    /// Display only: tapping anywhere still jumps to Claude, where you answer.
    private static func drawPills(_ options: [String], x: CGFloat, maxX: CGFloat, bounds: CGRect) {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let h: CGFloat = 20, padX: CGFloat = 9, gap: CGFloat = 6
        var px = x
        var rects: [(rect: NSRect, label: String)] = []
        defer { pillRects = rects }            // saved once per frame, so "changed" means really changed
        for (i, raw) in options.enumerated() {
            let label = raw.count > 22 ? String(raw.prefix(21)) + "…" : raw
            let first = i == 0
            let str = NSAttributedString(string: label, attributes: [
                .font: font, .foregroundColor: first ? NSColor.black : NSColor.white])
            let w = ceil(str.size().width) + padX * 2
            if px + w > maxX {                      // out of room: say how many are hidden
                let more = NSAttributedString(string: "+\(options.count - i)", attributes: [
                    .font: font, .foregroundColor: NSColor(white: 1, alpha: 0.5)])
                if px + more.size().width <= maxX { more.draw(at: NSPoint(x: px, y: bounds.midY - more.size().height / 2)) }
                break
            }
            let r = NSRect(x: px, y: bounds.midY - h / 2, width: w, height: h)
            let path = NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6)
            (first ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.18, alpha: 1)).setFill()
            path.fill()
            if !first { NSColor(white: 1, alpha: 0.22).setStroke(); path.lineWidth = 1; path.stroke() }
            str.draw(at: NSPoint(x: r.minX + padX, y: r.midY - str.size().height / 2))
            rects.append((r.insetBy(dx: -gap / 2, dy: -6), raw))   // a little extra room for fingers
            px += w + gap
        }
    }
}

// MARK: - Poke (tap the mascot to play)
//
// Tap him and he hops. Keep tapping quickly and he giggles with hearts; five quick taps
// make him dizzy, with stars circling his head. Drawn on top of whatever he's doing, so it
// works in every mood (his feet leave the ground, props in his hands come along).

struct PokeFrame {
    var kind: Int                 // 0 hop, 1 giggle, 2 dizzy
    var u: Double                 // seconds into the reaction
    var dur: Double
    var lift: CGFloat = 0         // units up off the ground
    var rot: CGFloat = 0          // degrees, around his feet
    var sx: CGFloat = 1, sy: CGFloat = 1
    var eyes: EyeStyle?
}

extension Renderer {
    private static let pokeWindow = 1.0          // taps closer together than this count as a combo
    private static let pokeDurations = [0.5, 0.9, 2.2]
    static var pokeEnabled = false
    static var pokeClock: () -> Double = { CACurrentMediaTime() }   // swappable for offline rendering
    private static var pokeAt = -10.0
    private static var pokeCombo = 0

    private static func pokeKind(_ combo: Int) -> Int { combo >= 5 ? 2 : combo >= 3 ? 1 : 0 }

    /// Called when the mascot is tapped.
    static func poke() {
        let now = pokeClock(), since = now - pokeAt
        if pokeKind(pokeCombo) == 2 && since < pokeDurations[2] { return }   // let him recover first
        pokeCombo = since < pokeWindow && pokeCombo < 5 ? pokeCombo + 1 : 1
        pokeAt = now
    }

    static func pokeFrame() -> PokeFrame? {
        guard pokeEnabled else { return nil }
        return tapFrame() ?? petFrame()
    }

    // MARK: Petting: slide a finger back and forth over him

    private static var petLast = -10.0           // last time the finger moved over him
    private static var petStart = -10.0          // when this petting session began
    private static var petX: CGFloat = 0         // finger position over him, -1 (left) ... 1 (right)
    private static let petLinger = 0.9           // seconds he stays happy after the finger leaves

    /// Called while a finger slides over the mascot. `x` is -1 (his left edge) ... 1 (his right).
    static func pet(x: CGFloat) {
        let now = pokeClock()
        if now - petLast > petLinger { petStart = now }
        petLast = now
        petX = max(-1, min(1, x))
    }

    private static func petFrame() -> PokeFrame? {
        let now = pokeClock(), since = now - petLast
        guard since < petLinger else { return nil }
        let u = now - petStart
        let on = CGFloat(seg(u, 0, 0.2) * (1 - power2InOut(seg(since, 0.3, petLinger))))   // ease in and out
        var f = PokeFrame(kind: 3, u: u, dur: .infinity)
        f.rot = -petX * 5 * on                                                   // leans into your finger
        let bob = CGFloat(sin(u * 2 * .pi * 1.8))                                // contented purr bob
        f.sy = 1 - 0.04 * on * (1 + bob) / 2; f.sx = 1 + 0.03 * on * (1 + bob) / 2
        f.eyes = on > 0.3 ? .happy : nil
        return f
    }

    private static func tapFrame() -> PokeFrame? {
        guard pokeCombo > 0 else { return nil }
        let kind = pokeKind(pokeCombo), dur = pokeDurations[kind]
        let u = pokeClock() - pokeAt
        guard u >= 0, u < dur else { return nil }
        var f = PokeFrame(kind: kind, u: u, dur: dur)
        if kind == 2 {
            let fade = CGFloat(1 - power2InOut(seg(u, dur - 0.45, dur)))
            f.rot = CGFloat(8 * sin(u * 2 * .pi * 1.4)) * fade                 // woozy sway
            f.lift = CGFloat(2.5 * abs(sin(u * .pi * 2.8))) * fade
            f.eyes = .focused
        } else {
            // Crouch, hop, squash on landing.
            let up = 0.07, down = 0.42
            let h = seg(u, up, down)
            f.lift = CGFloat(9 * sin(.pi * h))
            let squash: Double = u < up ? 0.14 * sin(.pi * u / up)
                : u > down ? 0.14 * sin(.pi * seg(u, down, dur)) : -0.07 * sin(.pi * h)
            f.sx = CGFloat(1 + squash); f.sy = CGFloat(1 - squash)
            if kind == 1 {
                f.rot = CGFloat(9 * sin(u * 2 * .pi * 3.2) * (1 - u / dur))   // giggly wiggle
                f.eyes = .happy
            }
        }
        return f
    }

    /// Lift, squash and sway, all pivoting at the middle of his feet.
    static func applyPoke(_ c: CGContext, _ f: PokeFrame) {
        let px = G.bodyPivot.x, py = G.ground
        c.translateBy(x: px, y: py - f.lift)
        c.rotate(by: rad(f.rot))
        c.scaleBy(x: f.sx, y: f.sy)
        c.translateBy(x: -px, y: -py)
    }

    /// One pixel-art shape: rows of "#" on a grid of `cell`-unit squares.
    private static func pixels(_ c: CGContext, _ rows: [String], x: CGFloat, y: CGFloat, cell: CGFloat) {
        for (r, row) in rows.enumerated() {
            for (k, ch) in row.enumerated() where ch == "#" {
                c.fill(CGRect(x: x + CGFloat(k) * cell, y: y + CGFloat(r) * cell, width: cell, height: cell))
            }
        }
    }

    static func drawPokeFX(_ c: CGContext, _ f: PokeFrame) {
        let k = f.u / f.dur
        switch f.kind {
        case 0:                                          // a little burst on either side
            let e = power2Out(seg(f.u, 0, 0.35)), fade = 1 - seg(f.u, 0.2, 0.45)
            guard fade > 0 else { return }
            c.setFillColor(C.gold.copy(alpha: CGFloat(fade))!)
            for (i, a) in [-0.5, 0.0, 0.5].enumerated() {
                let d = CGFloat(8 + 14 * e)
                let y = 26 + CGFloat(a) * 28 * CGFloat(e) - CGFloat(i == 1 ? 4 : 0)
                c.fill(CGRect(x: G.body.minX - d - 4, y: y, width: 4, height: 4))
                c.fill(CGRect(x: G.body.maxX + d, y: y, width: 4, height: 4))
            }
        case 1:                                          // hearts float up
            let heart = [" # # ", "#####", " ### ", "  #  "]
            let alpha = CGFloat(1 - power2InOut(seg(k, 0.55, 1)))
            c.setFillColor(C.pink.copy(alpha: alpha)!)
            let rise = CGFloat(power2Out(k)) * 26
            pixels(c, heart, x: G.body.minX - 22, y: 30 - rise, cell: 2.5)
            pixels(c, heart, x: G.body.maxX + 9, y: 36 - rise * 1.15, cell: 2.5)
        case 3:                                          // petting: hearts drift up one after another
            let heart = [" # # ", "#####", " ### ", "  #  "]
            let fade = CGFloat(1 - seg(pokeClock() - petLast, 0.2, petLinger))
            for i in 0..<3 {
                let k = (f.u / 1.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)   // each loops every 1.5 s
                guard f.u > Double(i) * 0.5 else { continue }
                let a = CGFloat(sin(.pi * k)) * fade
                c.setFillColor(C.pink.copy(alpha: a)!)
                let side: CGFloat = i % 2 == 0 ? G.body.minX - 20 : G.body.maxX + 8
                pixels(c, heart, x: side + CGFloat(sin(k * 2 * .pi)) * 3, y: 34 - CGFloat(k) * 36, cell: 2.5)
            }
        default:                                         // stars circle his head
            let star = [" # ", "###", " # "]
            let alpha = CGFloat(seg(f.u, 0, 0.2) * (1 - seg(f.u, f.dur - 0.4, f.dur)))
            c.setFillColor(C.gold.copy(alpha: alpha)!)
            for i in 0..<3 {
                let a = f.u * 2 * .pi * 0.9 + Double(i) * 2 * .pi / 3
                let x = G.body.midX + CGFloat(cos(a)) * 34 - 4.5
                let y = -9 + CGFloat(sin(a)) * 5 - 4.5
                pixels(c, star, x: x, y: y, cell: 3)
            }
        }
    }
}
