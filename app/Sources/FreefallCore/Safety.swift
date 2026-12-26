import Foundation

/// Monotonic session clock in seconds; starts at 0 on `session.create`.
public final class SessionClock: @unchecked Sendable {
    private let start: UInt64
    public init() { start = DispatchTime.now().uptimeNanoseconds }
    public init(startNanos: UInt64) { start = startNanos }
    public func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds &- start) / 1e9 }
    public func ms(since t: Double) -> Double { (now() - t) * 1000 }
    /// A host-time instant (mach_absolute_time ticks, as ScreenCaptureKit's
    /// displayTime) on this clock; nil before the clock started.
    public func at(hostTicks: UInt64) -> Double? {
        var tb = mach_timebase_info_data_t()
        guard mach_timebase_info(&tb) == 0, tb.denom != 0 else { return nil }
        let nanos = UInt64((Double(hostTicks) * Double(tb.numer) / Double(tb.denom)).rounded())
        return at(uptimeNanos: nanos)
    }
    /// An uptime instant in nanoseconds (DispatchTime's) on this clock; nil before the clock started.
    public func at(uptimeNanos: UInt64) -> Double? {
        uptimeNanos >= start ? Double(uptimeNanos - start) / 1e9 : nil
    }
}

/// Esc twice within `window` seconds stops everything. Pure logic.
public struct KillSwitch: Sendable {
    public var window: Double
    public private(set) var lastEscape: Double?
    public private(set) var reason: String?
    public var stopped: Bool { reason != nil }

    public init(window: Double = 1.0) { self.window = window }

    /// Feed an Esc key-down at time `t` (seconds). True if this one triggers the stop.
    public mutating func onEscape(at t: Double) -> Bool {
        if let last = lastEscape, t - last >= 0, t - last <= window {
            trigger("Esc pressed twice")
            lastEscape = nil
            return true
        }
        lastEscape = t
        return false
    }

    public mutating func trigger(_ why: String) { if reason == nil { reason = why } }
    public mutating func reset() {
        reason = nil
        lastEscape = nil
    }
}

/// What the listen-only tap saw, reduced to what the arbiter needs.
public struct ObservedInput: Equatable, Sendable {
    public enum Kind: String, Sendable { case keyDown, keyUp, flagsChanged, mouseDown, mouseUp, mouseMove, mouseDrag, scroll }
    public var kind: Kind
    public var keyCode: UInt16?
    /// kCGEventSourceUserData of the event; Freefall tags its own events.
    public var userData: Int64
    public var time: Double
    /// Pointer location (Quartz global points) for mouse events, when known.
    public var x: Double?
    public var y: Double?
    /// Modifier state after a `flagsChanged` event (device-independent
    /// modifier bits of its CGEventFlags), when known.
    public var flags: UInt64?

    public init(kind: Kind, keyCode: UInt16? = nil, userData: Int64 = 0, time: Double, x: Double? = nil, y: Double? = nil,
                flags: UInt64? = nil) {
        self.kind = kind
        self.keyCode = keyCode
        self.userData = userData
        self.time = time
        self.x = x
        self.y = y
        self.flags = flags
    }

    public var isOurs: Bool { userData == Freefall.eventTag }
}

/// Decides what user input means for a running agent (user priority rules).
///
/// - Agent-tagged events are ignored.
/// - Esc twice within 1 s: `.killAll` (NACK scope "escape").
/// - Any other user key or mouse button/scroll while commands are in flight:
///   `.interrupt` (NACK scope "user-input").
/// - A `flagsChanged` event whose modifier state equals the last known one
///   changes nothing and is ignored. Keyboard remappers such as
///   Karabiner-Elements post such untagged events when the frontmost app
///   changes (#371). A real modifier press or release changes the state and
///   interrupts like any other key.
/// - Plain mouse motion interrupts only past `moveThreshold` events inside
///   `moveWindow` seconds, so a bumped trackpad does not stop a task, and,
///   when `minTravel` is above 0, only once that motion covers `minTravel`
///   points in a straight line (the pointer tolerance, `PointerTolerance`).
public struct InputArbiter: Sendable {
    public enum Decision: Equatable, Sendable { case ignore, interrupt, killAll }

    public var killSwitch = KillSwitch()
    public var moveThreshold = 3
    public var moveWindow = 0.25
    /// Straight-line travel (points) from the oldest motion event inside the
    /// window to the newest one before motion counts; 0 = any distance.
    /// Without locations on the events the count alone decides.
    public var minTravel = 0.0
    private var moves: [(time: Double, x: Double?, y: Double?)] = []
    public private(set) var lastUserInput: Double?
    /// Modifier state from the last untagged `flagsChanged` event that
    /// carried one; nothing held at start.
    public private(set) var lastFlags: UInt64 = 0

    public init() {}

    public init(tolerance: PointerTolerance) {
        apply(tolerance)
    }

    /// Use the motion rule of `t`. `.standard` is the rule above with its
    /// defaults (3 events in 0.25 s, any distance).
    public mutating func apply(_ t: PointerTolerance) {
        moveThreshold = t.moveThreshold
        moveWindow = t.moveWindow
        minTravel = t.minTravel
        moves.removeAll()
    }

    public mutating func observe(_ e: ObservedInput, agentBusy: Bool) -> Decision {
        if e.isOurs { return .ignore }
        if e.kind == .flagsChanged, let f = e.flags {
            let unchanged = f == lastFlags
            lastFlags = f
            if unchanged { return .ignore }
        }
        if e.kind == .keyDown, e.keyCode == Keys.escapeKeyCode {
            lastUserInput = e.time
            if killSwitch.onEscape(at: e.time) { return .killAll }
            return agentBusy ? .interrupt : .ignore
        }
        lastUserInput = e.time
        guard agentBusy else { return .ignore }
        switch e.kind {
        case .keyDown, .mouseDown, .scroll, .mouseDrag, .flagsChanged:
            return .interrupt
        case .mouseMove:
            moves = moves.filter { e.time - $0.time <= moveWindow } + [(e.time, e.x, e.y)]
            guard moves.count >= moveThreshold else { return .ignore }
            guard minTravel > 0, let a = moves.first, let ax = a.x, let ay = a.y, let bx = e.x, let by = e.y else {
                return .interrupt
            }
            return hypot(bx - ax, by - ay) >= minTravel ? .interrupt : .ignore
        case .keyUp, .mouseUp:
            return .ignore
        }
    }

    public func idleFor(now: Double) -> Double { lastUserInput.map { now - $0 } ?? .infinity }
}

/// How much pointer motion counts as "you took control" (Settings > Safety).
/// Gamepad and assistive pointers (head pointers, joysticks, eye trackers)
/// drift and jitter by themselves, which Standard can read as a takeover.
///
/// - `standard` (default): 3 motion events within 0.25 s, any distance:
///   exactly the rule before this setting existed.
/// - `sensitive`: 2 motion events within 0.25 s.
/// - `assistive`: 3 motion events within 0.5 s that also travel at least
///   48 points in a straight line, so drift and jitter in place never stop a
///   task while a deliberate move (about 100 points a second or faster) does.
///
/// Only motion changes: a click, key, scroll or drag by the user interrupts
/// in every tolerance, and Esc twice always stops everything. Drive and
/// Dry-run use the chosen tolerance; Background keeps Standard
/// (`effective(for:)`).
public enum PointerTolerance: String, CaseIterable, Codable, Sendable {
    case sensitive, standard, assistive

    public var moveThreshold: Int { self == .sensitive ? 2 : 3 }
    public var moveWindow: Double { self == .assistive ? 0.5 : 0.25 }
    public var minTravel: Double { self == .assistive ? 48 : 0 }

    public var title: String {
        switch self {
        case .sensitive: return "Sensitive"
        case .standard: return "Standard"
        case .assistive: return "Assistive"
        }
    }

    public var note: String {
        switch self {
        case .sensitive: return "The smallest pointer move stops a task."
        case .standard: return "A short pointer move stops a task."
        case .assistive: return "For gamepad, head and other assistive pointers: drift is ignored, a deliberate move still stops a task."
        }
    }

    /// The tolerance takeover detection uses in `mode`: the chosen one in
    /// Drive and Dry-run, Standard in Background.
    public func effective(for mode: InputMode) -> PointerTolerance {
        mode == .background ? .standard : self
    }
}

/// The brightness samples one frame was checked with: `cols` x `rows` points
/// spread evenly over a `width` x `height` frame, row by row.
public struct FrameSamples: Equatable, Sendable {
    public var cols: Int, rows: Int
    public var width: Int, height: Int
    public var luma: [UInt8]

    public init(cols: Int, rows: Int, width: Int, height: Int, luma: [UInt8]) {
        self.cols = cols
        self.rows = rows
        self.width = width
        self.height = height
        self.luma = luma
    }

    /// The samples inside `rects` (`[x, y, w, h]` in frame pixels), or nil
    /// when a rect is malformed or has no sample.
    func look(at rects: [[Int]]) -> [UInt8]? {
        guard cols > 0, rows > 0, width > 0, height > 0, luma.count == cols * rows else { return nil }
        var out: [UInt8] = []
        for r in rects {
            guard r.count == 4, r[0] >= 0, r[1] >= 0, r[2] > 0, r[3] > 0,
                  r[0] + r[2] <= width, r[1] + r[3] <= height else { return nil }
            // Every cell the rect reaches into, also partly.
            for row in (r[1] * rows / height)...(((r[1] + r[3]) * rows - 1) / height) {
                for col in (r[0] * cols / width)...(((r[0] + r[2]) * cols - 1) / width) { out.append(luma[row * cols + col]) }
            }
        }
        return out.isEmpty ? nil : out
    }
}

/// Stale-target check (PROTOCOL.md "Ordering and freshness"): drop a command
/// whose frame is older than `staleMs` when the screen changed since.
public struct FrameHistory: Sendable {
    public struct Entry: Equatable, Sendable {
        public var seq: UInt32
        public var ts: Double
        public var changedRect: [Int]?
        /// The separate areas that changed, when the capturer knows them.
        /// `changedRect` is only the box around them.
        public var changedRects: [[Int]]?
        /// What the capturer compared to find `changedRects`; nil when unknown.
        public var samples: FrameSamples?
    }

    public var staleMs: Double
    public var capacity: Int
    public private(set) var entries: [Entry] = []

    public init(staleMs: Double = 1500, capacity: Int = 64) {
        self.staleMs = staleMs
        self.capacity = capacity
    }

    public mutating func record(seq: UInt32, ts: Double, changedRect: [Int]?, changedRects: [[Int]]? = nil,
                                samples: FrameSamples? = nil) {
        entries.append(Entry(seq: seq, ts: ts, changedRect: changedRect, changedRects: changedRects, samples: samples))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    public var latest: Entry? { entries.last }

    /// How far from its own row and column a target still counts as touched by
    /// a listed area, in frame pixels.
    static let bandMargin = 16

    /// Whether the separate areas account for the whole box around them.
    static func cover(_ rects: [[Int]], _ box: [Int]) -> Bool {
        guard !rects.isEmpty, rects.allSatisfy({ $0.count == 4 && $0[2] > 0 && $0[3] > 0 }) else { return false }
        let x = rects.map { $0[0] }.min()!, y = rects.map { $0[1] }.min()!
        return box == [x, y, rects.map { $0[0] + $0[2] }.max()! - x, rects.map { $0[1] + $0[3] }.max()! - y]
    }

    /// True when the command written against `seq` should be dropped. `point`
    /// is the command's target in frame pixels. Only a frame whose changes come
    /// within `radius` of the target, taken as one box, can make it stale. It
    /// does when a changed area is within `radius` of the target itself, or in
    /// the target's own row or column, unless all of that is one small light
    /// that was already blinking before frame `seq` (`wasBlinking`).
    public func isStale(seq: UInt32?, now: Double, point: (x: Int, y: Int)? = nil, radius: Int = 48) -> Bool {
        guard let seq, let base = entries.first(where: { $0.seq == seq }) else { return false }
        guard (now - base.ts) * 1000 > staleMs else { return false }
        let later = entries.filter { $0.seq > seq }
        guard !later.isEmpty else { return false }
        guard let p = point else { return true }
        var near: Set<[Int]> = []  // every area by the target or in its row or column
        var touched = false  // one of them is in a frame whose box reaches the target
        for e in later {
            guard let r = e.changedRect else { return true }  // unknown region: assume it changed
            if r.isEmpty { continue }  // heartbeat: nothing changed since the previous frame
            guard r.count == 4 else { return true }
            let reaches = p.x + radius >= r[0] && p.x - radius <= r[0] + r[2]
                && p.y + radius >= r[1] && p.y - radius <= r[1] + r[3]

            // Row and column, not only the point: a list can scroll under
            // identical checkboxes, which leaves the target's own pixels as
            // they were. Without areas that add up to the box, the box decides.
            var areas = [r]
            if let rects = e.changedRects, Self.cover(rects, r) { areas = rects } else if reaches { return true }
            for c in areas {
                let dx = max(c[0] - p.x, p.x - c[0] - c[2], 0), dy = max(c[1] - p.y, p.y - c[1] - c[3], 0)
                guard min(dx, dy) <= Self.bandMargin || max(dx, dy) <= radius else { continue }
                if max(dx, dy) <= Self.blinkGap { return true }  // the target itself
                near.insert(c)
                touched = touched || reaches
            }
        }
        guard touched else { return false }
        // Only a small light, never a label or a row that flips: that would
        // let a click land on the wrong one of two items.
        let w = near.map { $0[0] + $0[2] }.max()! - near.map { $0[0] }.min()!
        let h = near.map { $0[1] + $0[3] }.max()! - near.map { $0[1] }.min()!
        return max(w, h) > Self.blinkSize || !wasBlinking(Array(near), base: base, later: later)
    }

    /// The largest blinking light that can be let through, in frame pixels.
    /// Gmail's is 5x7, listed as up to 5x10 by where it falls on the grid.
    static let blinkSize = 12
    /// Anything this close to the target counts as the target itself.
    static let blinkGap = 8
    /// How far back from the planned frame a blink counts, in seconds. Leaves
    /// out things that take turns slowly, such as a carousel.
    static let blinkWindow = 10.0
    /// How often a look must have appeared by the planned frame.
    static let blinkVisits = 3
    /// How far apart two samples of the same look can be, as in `FrameGate`.
    static let blinkTolerance = 6

    /// Whether `areas`, taken together as one picture, only went on blinking
    /// after `base`. The picture on `base`, and every one since, must be one
    /// that had come and gone before: seen `blinkVisits` separate times in the
    /// `blinkWindow` up to `base`. Any new picture there is a real change,
    /// whatever its size, and so is anything new next to the blink.
    func wasBlinking(_ areas: [[Int]], base: Entry, later: [Entry]) -> Bool {
        func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= Self.blinkTolerance }
        }
        var looks: [[UInt8]] = []
        for e in entries where e.seq <= base.seq && base.ts - e.ts <= Self.blinkWindow {
            if e.changedRect?.isEmpty == true { continue }  // heartbeat: same picture
            guard let look = e.samples?.look(at: areas) else {
                looks = []  // unknown change: what came before proves nothing
                continue
            }
            if let last = looks.last, same(last, look) { continue }
            looks.append(look)
        }
        func known(_ look: [UInt8]) -> Bool { looks.filter { same($0, look) }.count >= Self.blinkVisits }
        guard let planned = looks.last, known(planned) else { return false }
        return later.allSatisfy { e in
            e.changedRect?.isEmpty == true || e.samples?.look(at: areas).map(known) == true
        }
    }
}
