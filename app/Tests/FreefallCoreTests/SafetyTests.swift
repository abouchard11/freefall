import Foundation
import Testing
@testable import FreefallCore

@Suite struct SafetyTests {
    @Test func sessionClockPlacesHostTimesOnItsOwnClock() throws {
        // ScreenCaptureKit's displayTime is in host ticks; the brain compares
        // it with a command's `at`, which is this clock.
        let start = DispatchTime.now().uptimeNanoseconds
        let clock = SessionClock(startNanos: start)
        #expect(clock.at(uptimeNanos: start + 1_500_000_000) == 1.5)
        #expect(clock.at(uptimeNanos: start - 1) == nil)
        let before = clock.now()
        let captured = try #require(clock.at(hostTicks: mach_absolute_time()))
        let after = clock.now()
        #expect(captured >= before - 0.001 && captured <= after + 0.001)
    }

    @Test func escapeTwiceWithinOneSecond() {
        var k = KillSwitch()
        let first = k.onEscape(at: 1.0)
        let second = k.onEscape(at: 1.8)
        #expect(!first)
        #expect(second)
        #expect(k.stopped)
        var k2 = KillSwitch()
        let a = k2.onEscape(at: 1.0)
        let b = k2.onEscape(at: 2.5)
        #expect(!a && !b)
        #expect(!k2.stopped)
    }

    /// Feed a sequence of inputs, return the decisions.
    func run(_ a: inout InputArbiter, _ events: [(ObservedInput, Bool)]) -> [InputArbiter.Decision] {
        events.map { a.observe($0.0, agentBusy: $0.1) }
    }

    @Test func arbiterIgnoresOwnTaggedEvents() {
        var a = InputArbiter()
        let d = run(&a, [(ObservedInput(kind: .mouseDown, userData: Freefall.eventTag, time: 1), true)])
        #expect(d == [.ignore])
        #expect(a.lastUserInput == nil)
    }

    @Test func arbiterInterruptsOnUserInputOnlyWhenBusy() {
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .keyDown, keyCode: 0, time: 1), false),
            (ObservedInput(kind: .keyDown, keyCode: 0, time: 2), true),
            (ObservedInput(kind: .mouseDown, time: 3), true),
            (ObservedInput(kind: .scroll, time: 4), true),
            (ObservedInput(kind: .keyUp, keyCode: 0, time: 5), true),
        ])
        #expect(d == [.ignore, .interrupt, .interrupt, .interrupt, .ignore])
        #expect(a.idleFor(now: 6) == 1)
    }

    // Karabiner-Elements posts untagged flagsChanged events that repeat the
    // current modifier state when the frontmost app changes (#371).
    @Test func flagsChangedWithoutAStateChangeDoesNotInterrupt() {
        let shift: UInt64 = 0x20000
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .flagsChanged, time: 1, flags: 0), true),
            (ObservedInput(kind: .flagsChanged, time: 1.1, flags: 0), true),
            (ObservedInput(kind: .flagsChanged, time: 2, flags: shift), false),
            (ObservedInput(kind: .flagsChanged, time: 3, flags: shift), true),
        ])
        #expect(d == [.ignore, .ignore, .ignore, .ignore])
        #expect(a.idleFor(now: 3) == 1)
        // A real key still takes over after the noise.
        #expect(a.observe(ObservedInput(kind: .keyDown, keyCode: 0, time: 4), agentBusy: true) == .interrupt)
    }

    @Test func realModifierPressOrReleaseStillTakesOver() {
        let shift: UInt64 = 0x20000, command: UInt64 = 0x100000
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .flagsChanged, time: 1, flags: shift), true),          // press shift
            (ObservedInput(kind: .flagsChanged, time: 2, flags: shift | command), true), // add command while holding shift
            (ObservedInput(kind: .flagsChanged, time: 3, flags: shift), true),          // release command
            (ObservedInput(kind: .flagsChanged, time: 4, flags: 0), true),              // release shift
        ])
        #expect(d == [.interrupt, .interrupt, .interrupt, .interrupt])
    }

    @Test func modifierHeldBeforeTheRunThenReleasedTakesOver() {
        let option: UInt64 = 0x80000
        var a = InputArbiter()
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 1, flags: option), agentBusy: false) == .ignore)
        // A remapper repeating the held state mid-run is not a takeover.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 2, flags: option), agentBusy: true) == .ignore)
        // Letting go of the key is.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 3, flags: 0), agentBusy: true) == .interrupt)
    }

    @Test func ownTaggedModifierEventsDoNotMoveTheKnownState() {
        let command: UInt64 = 0x100000
        var a = InputArbiter()
        #expect(a.observe(ObservedInput(kind: .flagsChanged, userData: Freefall.eventTag, time: 1, flags: command), agentBusy: true) == .ignore)
        #expect(a.lastFlags == 0)
        // An untagged event that repeats the state before ours is still no change.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 2, flags: 0), agentBusy: true) == .ignore)
        // The user pressing command is a change.
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 3, flags: command), agentBusy: true) == .interrupt)
    }

    @Test func flagsChangedWithoutKnownStateStillInterrupts() {
        var a = InputArbiter()
        #expect(a.observe(ObservedInput(kind: .flagsChanged, time: 1), agentBusy: true) == .interrupt)
    }

    @Test func smallMouseJitterDoesNotInterrupt() {
        var a = InputArbiter()
        let d = run(&a, [
            (ObservedInput(kind: .mouseMove, time: 1.0), true),
            (ObservedInput(kind: .mouseMove, time: 1.5), true),
            (ObservedInput(kind: .mouseMove, time: 1.55), true),
            (ObservedInput(kind: .mouseMove, time: 1.6), true),
        ])
        #expect(d == [.ignore, .ignore, .ignore, .interrupt])
    }

    @Test func escapeTwiceKillsEvenWhenIdle() {
        var a = InputArbiter()
        let esc = Keys.escapeKeyCode
        let d = run(&a, [
            (ObservedInput(kind: .keyDown, keyCode: esc, time: 1.0), false),
            (ObservedInput(kind: .keyDown, keyCode: esc, time: 1.4), false),
        ])
        #expect(d == [.ignore, .killAll])
    }

    @Test func staleTargets() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil)
        h.record(seq: 2, ts: 1.0, changedRect: [0, 0, 100, 100])
        // young command: never stale
        #expect(!h.isStale(seq: 1, now: 1.0))
        // old, and the screen changed since: stale
        #expect(h.isStale(seq: 1, now: 2.0))
        // old, but the change is far from the target: still fresh
        #expect(!h.isStale(seq: 1, now: 2.0, point: (900, 700)))
        #expect(h.isStale(seq: 1, now: 2.0, point: (120, 120)))
        // newest frame, nothing changed since
        #expect(!h.isStale(seq: 2, now: 9.0))
        // unknown seq or none: keep
        #expect(!h.isStale(seq: 99, now: 9.0))
        #expect(!h.isStale(seq: nil, now: 9.0))
    }

    @Test func changesAlignedWithTheTargetKeepTheBoundingBoxGuard() {
        for rects in [
            [[620, 0, 40, 40], [620, 760, 40, 40]],  // column
            [[0, 352, 40, 40], [1240, 448, 40, 40]],  // row, including radius boundary
            [[0, 0, 40, 40], [1240, 760, 40, 40], [950, 400, 40, 40]],
            [[0, 0, 20, 20], [1200]],  // malformed detail
            [],  // incomplete detail for a nonempty change
        ] {
            var h = FrameHistory()
            h.record(seq: 1, ts: 0, changedRect: nil)
            h.record(seq: 2, ts: 1, changedRect: [0, 0, 1280, 800], changedRects: rects)
            #expect(h.isStale(seq: 1, now: 2, point: (640, 400)))
        }
    }

    @Test func farApartChangesDoNotMakeTheSpaceBetweenThemStale() {
        // Only the target, its row or its column makes it stale (#3212).
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil)
        h.record(seq: 2, ts: 1.0, changedRect: [0, 0, 1280, 800], changedRects: [[0, 0, 40, 40], [1240, 760, 40, 40]])
        #expect(!h.isStale(seq: 1, now: 2.0, point: (640, 400)))
        #expect(h.isStale(seq: 1, now: 2.0, point: (60, 60)))
        #expect(h.isStale(seq: 1, now: 2.0, point: (1220, 740)))
        #expect(h.isStale(seq: 1, now: 2.0))
    }

    /// A click planned on frame 1, then one frame in which `areas` changed.
    /// `box` is the box around them unless given.
    func stale(_ point: (x: Int, y: Int), _ areas: [[Int]], box: [Int]? = nil) -> Bool {
        let x = areas.map { $0[0] }.min()!, y = areas.map { $0[1] }.min()!
        let around = [x, y, areas.map { $0[0] + $0[2] }.max()! - x, areas.map { $0[1] + $0[3] }.max()! - y]
        var h = FrameHistory()
        h.record(seq: 1, ts: 0, changedRect: nil)
        h.record(seq: 2, ts: 1, changedRect: box ?? around, changedRects: areas)
        return h.isStale(seq: 1, now: 9, point: point)
    }

    static let farClock = [1180, 700, 40, 12]

    /// The cases from the review of #2890. Main refuses all of them.
    @Test func changesBesideTheTargetOrItsRowAndColumnMakeItStale() {
        #expect(stale((100, 100), [[115, 115, 10, 10]]))
        #expect(stale((100, 100), [[115, 115, 9, 9]]))
        #expect(stale((100, 100), [[140, 140, 5, 5]]))
        #expect(stale((100, 100), [[140, 140, 5, 5], Self.farClock]))
        let corners = [[0, 0, 40, 40], [1240, 760, 40, 40]]
        #expect(!stale((640, 400), corners))
        for change in [[940, 413, 160, 12], [940, 416, 160, 12], [940, 376, 160, 12], [652, 100, 12, 20]] {
            #expect(stale((640, 400), corners + [change]), "\(change)")
        }
    }

    @Test func areasThatDoNotFillTheBoxLeaveTheDecisionToTheBox() {
        #expect(stale((640, 400), [[0, 0, 40, 40], [1240, 0, 40, 40]], box: [0, 0, 1280, 800]))
        #expect(stale((640, 400), [[600, 360, 5, 5]], box: [600, 360, 80, 80]))
    }

    /// Frame pixels from the report in #3212: Gmail's dark theme blinks a 5x7
    /// light 16 px left of and 15 px above Compose. Without a record of it
    /// blinking before the planned frame, it is a change like any other.
    @Test func aLightNotSeenBlinkingBeforeMakesTheTargetStale() {
        #expect(stale((126, 95), [[105, 73, 5, 7]]))
        #expect(stale((126, 95), [[105, 73, 5, 7], Self.farClock]))
    }

    /// A 1280x800 screen that records every frame the way the capturer does.
    struct Screen: CustomStringConvertible {
        var description: String { "frame \(seq)" }  // a failed check would print every sample
        var history = FrameHistory()
        var luma = [UInt8](repeating: 30, count: 256 * 160)
        var seq: UInt32 = 0
        var ts = 0.0

        /// One frame, `after` seconds later, in which each area took a new brightness.
        mutating func frame(_ changes: [(area: [Int], value: UInt8)], box: [Int]? = nil, after: Double = 0.5) {
            for (a, value) in changes {
                for row in (a[1] / 5)...((a[1] + a[3] - 1) / 5) {
                    for col in (a[0] / 5)...((a[0] + a[2] - 1) / 5) { luma[row * 256 + col] = value }
                }
            }
            let areas = changes.map(\.area)
            let x = areas.map { $0[0] }.min()!, y = areas.map { $0[1] }.min()!
            seq += 1
            ts += after
            history.record(seq: seq, ts: ts,
                           changedRect: box ?? [x, y, areas.map { $0[0] + $0[2] }.max()! - x, areas.map { $0[1] + $0[3] }.max()! - y],
                           changedRects: areas,
                           samples: FrameSamples(cols: 256, rows: 160, width: 1280, height: 800, luma: luma))
        }

        /// The light goes on and off, `times` frames in all, ending dark.
        mutating func blink(_ light: [Int], times: Int = 6, every: Double = 0.5) {
            for i in 0..<times { frame([(light, i.isMultiple(of: 2) ? 200 : 60)], after: every) }
        }

        /// The check at the last frame, 5 s on.
        func stale(_ point: (x: Int, y: Int), plannedOn seq: UInt32) -> Bool {
            history.isStale(seq: seq, now: ts + 5, point: point)
        }
    }

    static let light = [105, 73, 5, 7], compose = (x: 126, y: 95)

    /// The dark-theme click from #3212.
    @Test func aLightThatWasAlreadyBlinkingDoesNotMakeTheTargetStale() {
        var s = Screen()
        s.blink(Self.light)
        let planned = s.seq
        s.frame([(Self.light, 200)])
        #expect(!s.stale(Self.compose, plannedOn: planned))
        s.frame([(Self.light, 60)])
        s.history.record(seq: 9, ts: s.ts + 0.5, changedRect: [])  // heartbeat
        #expect(!s.stale(Self.compose, plannedOn: planned))
        // Planned while the light was on.
        #expect(!s.stale(Self.compose, plannedOn: planned + 1))
        // The avatar far away changes in the same frame as the light.
        s.seq = 9
        s.frame([(Self.light, 200), ([1230, 40, 30, 30], 120)])
        #expect(!s.stale(Self.compose, plannedOn: planned))
    }

    @Test func aRealChangeWhereTheLightBlinksMakesTheTargetStale() {
        var s = Screen()
        s.blink(Self.light)
        let planned = s.seq
        s.frame([(Self.light, 120)])  // neither on nor off
        #expect(s.stale(Self.compose, plannedOn: planned))
        // It stays stale when the light goes on blinking afterwards.
        s.frame([(Self.light, 200)])
        s.frame([(Self.light, 60)])
        #expect(s.stale(Self.compose, plannedOn: planned))
        // Seen once before, but not as part of the blink.
        var once = Screen()
        once.frame([(Self.light, 120)])
        once.blink(Self.light)
        let after = once.seq
        once.frame([(Self.light, 120)])
        #expect(once.stale(Self.compose, plannedOn: after))
    }

    @Test func aNewChangeBesideABlinkingLightMakesTheTargetStale() {
        for change in [[110, 73, 5, 7], [115, 110, 5, 5], [140, 140, 5, 5], [600, 95, 40, 12], [126, 600, 12, 20], [120, 90, 10, 10]] {
            for together in [true, false] {
                var s = Screen()
                s.blink(Self.light)
                let planned = s.seq
                if together {
                    s.frame([(Self.light, 200), (change, 140)])
                } else {
                    s.frame([(Self.light, 200)])
                    s.frame([(change, 140)])
                }
                #expect(s.stale(Self.compose, plannedOn: planned), "\(change), together: \(together)")
            }
        }
    }

    /// The eight cases from the second review of #2890, each beside a light
    /// that was already blinking 16 px from the target.
    @Test func theReviewCasesStayStaleBesideABlinkingLight() {
        let corners = [[0, 0, 40, 40], [1240, 760, 40, 40]]
        let cases: [(target: (x: Int, y: Int), areas: [[Int]], box: [Int]?)] = [
            ((100, 100), [[115, 115, 9, 9]], nil),
            ((100, 100), [[140, 140, 5, 5]], nil),
            ((640, 400), corners + [[940, 413, 160, 12]], nil),
            ((640, 400), corners + [[940, 416, 160, 12]], nil),
            ((640, 400), corners + [[940, 376, 160, 12]], nil),
            ((640, 400), corners + [[652, 100, 12, 20]], nil),
            ((640, 400), [[0, 0, 40, 40], [1240, 0, 40, 40]], [0, 0, 1280, 800]),
            ((640, 400), [[600, 360, 5, 5]], [600, 360, 80, 80]),
        ]
        for c in cases {
            let light = [c.target.x - 21, c.target.y - 22, 5, 7]
            var s = Screen()
            s.blink(light)
            let planned = s.seq
            s.frame([(light, 200)])
            #expect(!s.stale(c.target, plannedOn: planned))
            s.frame(c.areas.map { ($0, 140) }, box: c.box)
            #expect(s.stale(c.target, plannedOn: planned), "\(c.areas)")
        }
    }

    /// A label or a row that keeps flipping is not a light. Both pictures are
    /// known, but the click was planned on one of them.
    @Test func aLabelThatFlipsBetweenTwoNamesMakesTheTargetStale() {
        for area in [[330, 394, 200, 12], [310, 380, 500, 40], [320, 370, 15, 15], [330, 394, 15, 10]] {
            var s = Screen()
            s.blink(area)
            let planned = s.seq
            s.frame([(area, 200)])
            #expect(s.stale((300, 400), plannedOn: planned), "\(area)")
        }
        // Two small lights that together are as wide as a label.
        var two = Screen()
        let pair = [Self.light, [145, 73, 5, 7]]
        for i in 0..<7 { two.frame(pair.map { ($0, i.isMultiple(of: 2) ? 200 : 60) }) }
        #expect(two.stale(Self.compose, plannedOn: 6))
    }

    @Test func aLightRightBesideThePointMakesTheTargetStale() {
        for (gap, stale) in [(1, true), (5, true), (8, true), (9, false)] {
            var s = Screen()
            let area = [640 + gap, 395, 5, 10]
            s.blink(area)
            let planned = s.seq
            s.frame([(area, 200)])
            #expect(s.stale((640, 400), plannedOn: planned) == stale, "\(gap) px")
        }
    }

    @Test func aBlinkCountsOnlyWhenItIsWellKnownAndNotTheTarget() {
        // It covers the target itself.
        var target = Screen()
        target.blink([120, 90, 10, 10])
        target.frame([([120, 90, 10, 10], 200)])
        #expect(target.stale(Self.compose, plannedOn: 6))
        // Too few turns before the planned frame; those after it do not help.
        var young = Screen()
        young.blink(Self.light, times: 4)
        young.blink(Self.light, times: 8)
        #expect(young.stale(Self.compose, plannedOn: 4))
        // Two pictures taking turns every 4 s, such as a carousel.
        var slow = Screen()
        slow.blink(Self.light, times: 12, every: 4)
        slow.frame([(Self.light, 200)])
        #expect(slow.stale(Self.compose, plannedOn: 12))
        // An unknown change just before the planned frame, such as new masks.
        var masked = Screen()
        masked.blink(Self.light)
        masked.history.record(seq: 7, ts: masked.ts + 0.1, changedRect: [0, 0, 1280, 800])
        masked.seq = 7
        masked.frame([(Self.light, 200)])
        #expect(masked.stale(Self.compose, plannedOn: 7))
    }

    /// The Gmail case from the review: the avatar and the Inbox count
    /// change, and the click is on Compose or on the message body. The review
    /// gave no coordinates; these are examples.
    @Test func theAvatarAndTheInboxCountDoNotMakeOtherTargetsStale() {
        let avatar = [1230, 40, 30, 30], count = [200, 430, 20, 12]
        #expect(!stale((126, 95), [avatar, count]))
        #expect(!stale((1170, 410), [avatar, count]))
        #expect(stale((1240, 410), [avatar, count]))  // under the avatar
        #expect(stale((1170, 436), [avatar, count]))  // level with the count
    }

    @Test func aChangedControlOrAScrolledRowMakesTheTargetStale() {
        #expect(stale((300, 400), [[292, 392, 16, 16], Self.farClock]))  // the checkbox itself
        #expect(stale((300, 400), [[330, 394, 200, 12], Self.farClock]))  // its label, after the list moved
        #expect(stale((300, 400), [[200, 380, 600, 40], Self.farClock]))  // the whole row
    }

    /// Known limit: cards reflow, the switch at the bottom right looks the
    /// same, and only the title and text at the top left changed.
    @Test func aLabelFarFromItsControlIsNotCheckedForTheClick() {
        let cards = [[416, 316, 70, 14], [416, 340, 180, 12], [416, 516, 70, 14], [840, 316, 70, 14]]
        #expect(!stale((770, 436), cards))
        #expect(stale((770, 346), cards))  // a switch level with its label
    }

    @Test func withoutSeparateRectsTheBoundingBoxStillDecides() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: nil)
        h.record(seq: 2, ts: 1.0, changedRect: [0, 0, 1280, 800])
        #expect(h.isStale(seq: 1, now: 2.0, point: (640, 400)))
    }

    @Test func heartbeatsNeverMakeACommandStale() {
        var h = FrameHistory(staleMs: 1500)
        h.record(seq: 1, ts: 0.0, changedRect: [0, 0, 872, 576])
        h.record(seq: 2, ts: 1.0, changedRect: [])  // heartbeat: same picture
        h.record(seq: 3, ts: 2.0, changedRect: [])
        #expect(!h.isStale(seq: 1, now: 3.0, point: (100, 100)))
        h.record(seq: 4, ts: 2.5, changedRect: nil)  // unknown region still counts
        #expect(h.isStale(seq: 1, now: 3.0, point: (100, 100)))
    }
}
