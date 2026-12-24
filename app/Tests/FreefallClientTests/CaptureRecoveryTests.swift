import CoreGraphics
import CoreVideo
import ScreenCaptureKit
import Testing
@testable import FreefallClient
@testable import FreefallCore

/// Synthetic buffers only. No stream, permission prompt, desktop or input.
struct CaptureRecoveryTests {
    @Test func aHungSnapshotCannotKeepADeadStreamAlive() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 2, answer: false)
        c.quietTick()
        #expect(c.snapshotPending && box.asked == 1)
        c.lastCallback = -20
        c.lastSent = -20
        c.quietTick()
        #expect(c.stopped)
        box.pending?(try SecureFieldMaskTests.white())
        c.queue.sync {}
        #expect(box.frames.isEmpty)
    }

    @Test func unchangedOrHeldImagesProveTheStreamIsAlive() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 20)
        let pb = try SecureFieldMaskTests.white()
        c.secureFields = { _ in .hold(.focusedUnknown) }
        c.process(pb, status: .complete, displayTime: nil, captured: nil)
        #expect(c.lastCallback >= 0)
        c.quietTick()
        #expect(!c.stopped && box.frames.isEmpty && box.asked == 0)
        c.lastCallback = -20
        c.process(pb, status: .idle, displayTime: nil, captured: nil)
        #expect(c.lastCallback >= 0 && box.frames.isEmpty)
        c.secureFields = { _ in .mask([]) }
        c.process(pb, status: .complete, displayTime: nil, captured: nil)
        #expect(box.frames.count == 1 && !c.stopped)
    }
}

extension CaptureRecoveryTests {
    @Test func aSingleGoodCallbackDuringAHungRequestDoesNotDisableRecovery() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 2, answer: false)
        c.quietTick()
        c.process(try SecureFieldMaskTests.white(), status: .complete, displayTime: nil, captured: nil)
        #expect(c.snapshotPending && box.frames.count == 1)
        c.lastCallback = -20
        c.quietTick()
        #expect(c.stopped && box.asked == 1)
    }

    @Test func invalidSamplesAndFailedSnapshotsCannotFakeProgress() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 2)
        c.snapshot = { _, done in done(nil) }
        c.quietTick()
        c.queue.sync {}
        c.lastCallback = -20
        c.regionSince = 100
        let pb = try SecureFieldMaskTests.white()
        c.process(pb, status: .complete, displayTime: 50, captured: nil)
        #expect(c.lastCallback == -20)
        c.quietTick()
        #expect(c.stopped && box.frames.isEmpty)
    }

    @Test func aFreshSnapshotAndAStillStreamBothCount() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 2)
        c.quietTick()
        c.queue.sync {}
        #expect(box.frames.count == 1 && c.lastCallback >= 0)
        let pb = try SecureFieldMaskTests.white()
        for _ in 0..<4 {
            c.lastCallback = -20
            c.lastSent = -20
            c.process(pb, status: .idle, displayTime: nil, captured: nil)
            c.quietTick()
        }
        #expect(!c.stopped && box.frames.count == 5 && box.asked == 1)
    }

    @Test func aLostFilterUpdateCannotBlockAllFutureCapture() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 1)
        c.regionPending = true
        c.regionBegan = -20
        c.quietTick()
        #expect(c.stopped && box.asked == 0)
    }

    @Test func displayRemovalAndStreamFailureOnlyRequestOneRestart() throws {
        let (c, _) = try QuietStreamTests().capturer(quiet: 1)
        var calls: [CaptureInterruption] = []
        c.onInterruption = { calls.append($0) }
        let original = c.fullDisplay
        c.displays = { [original] }
        c.checkDisplay()
        #expect(calls.isEmpty)
        c.displays = { [] }
        c.checkDisplay()
        c.interrupt(.system)
        c.checkDisplay()
        #expect(c.stopped && calls == [.display])
    }

    @Test func explicitStopsAndDeniedPermissionsNeverRetry() {
        func classify(_ code: SCStreamError.Code) -> CaptureInterruption {
            CaptureInterruption.streamError(NSError(domain: SCStreamError.errorDomain, code: code.rawValue))
        }
        #expect(classify(.userStopped) == .ended)
        #expect(classify(.userDeclined) == .ended)
        #expect(classify(.missingEntitlements) == .ended)
        #expect(classify(.noCaptureSource) == .system)
        if #available(macOS 15, *) { #expect(classify(.systemStoppedStream) == .system) }
        #expect(CaptureInterruption.streamError(NSError(domain: "other", code: -3815)) == .ended)
        var recovery = CaptureRecovery()
        recovery.interrupt(.system, at: 0, through: 9)
        recovery.interrupt(.ended, at: 0.1, through: 9)
        let ended = !recovery.takeRetry(at: 20) && recovery.rejects(9)
        #expect(ended)
    }

    @Test func retriesAreBoundedEvenIfEachAttemptProducesOneFrame() {
        var recovery = CaptureRecovery()
        for (i, delay) in [0.5, 1, 2].enumerated() {
            let time = Double(i * 3)
            recovery.interrupt(.silent, at: time, through: 5)
            let tooSoon = !recovery.takeRetry(at: time + delay - 0.1)
            #expect(tooSoon)
            let didRetry = recovery.takeRetry(at: time + delay)
            #expect(didRetry)
            let noDuplicate = !recovery.takeRetry(at: time + delay)
            #expect(noDuplicate)
            recovery.received(at: time + delay)
        }
        recovery.interrupt(.system, at: 10, through: 8)
        let exhausted = recovery.due == nil && !recovery.takeRetry(at: 100)
        #expect(exhausted)
    }

    @Test func stableCaptureRestoresTheRetryBudgetAndAHungStopFailsClosed() {
        var recovery = CaptureRecovery()
        recovery.interrupt(.display, at: 0, through: 8)
        let retry = recovery.takeRetry(at: 0.5)
        #expect(retry)
        recovery.received(at: 1)
        recovery.received(at: 12)
        #expect(recovery.attempts == 0)
        recovery.interrupt(.display, at: 15, through: 9)
        let timeout = !recovery.timedOut(at: 16) && recovery.timedOut(at: 26)
        #expect(timeout)
        let stayedStopped = !recovery.takeRetry(at: 27) && !recovery.timedOut(at: 28)
        #expect(stayedStopped)
    }

    @Test func chooseASurvivingDisplayOnlyWhenNecessary() {
        var recovery = CaptureRecovery()
        let old = SecureFieldMaskTests.area
        let other = DisplayGeometry(id: 99, x: 0, y: 0, widthPt: 800, heightPt: 600, scale: 1)
        recovery.previousDisplay = old.id
        #expect(recovery.selectDisplay([old, other], pointer: .zero) == old.id)
        #expect(recovery.selectDisplay([other], pointer: .zero) == other.id)
        #expect(recovery.selectDisplay([], pointer: .zero) == nil)
        var cfg = SessionConfig()
        cfg.capture.displayID = 9999
        let session = ClientSession(config: cfg)
        session.recovery = recovery
        #expect(session.configCapture().displayID == 9999)
    }

    @MainActor @Test func privateRetryKeepsTheOriginalProcessAndSequence() {
        var cfg = SessionConfig()
        cfg.captureMode = .app
        cfg.targetApp = "Fixture"
        let s = ClientSession(config: cfg)
        let c = s.newCapturer()
        let id = ProcessIdentity(pid: 88, startSec: 100, startUsec: 2)
        c.bound = id
        s.capturer = c
        s.lastFrameSeq = 4107
        s.captureInterrupted(c, reason: .system)
        let new = s.newCapturer()
        #expect(new.options.guardsFrames && new.options.targetApp == "Fixture" && new.seq == 4107)
        #expect(new.acceptsProcess(id))
        #expect(!new.acceptsProcess(ProcessIdentity(pid: id.pid, startSec: 101, startUsec: 2)))
        s.capturer = new
        s.captureInterrupted(c, reason: .ended)
        #expect(!new.stopped && s.recovery.due != nil)
        s.close()
        #expect(s.recovery.due == nil)
    }

    @MainActor @Test func evenARecentClickAndAnOldDragCannotCrossDisplays() async throws {
        let (s, _) = FlightDispatchTests().session()
        let c = s.newCapturer()
        s.capturer = c
        s.lastFrameSeq = 1
        s.history.record(seq: 1, ts: s.clock.now(), changedRect: nil)
        s.queue = [WireCommand(cmdID: "queued", line: "click 100 80", frameSeq: 1, mode: "dry-run")]
        s.captureInterrupted(c, reason: .display)
        #expect(s.queue.isEmpty && s.latest == nil && s.frames.isEmpty && s.history.entries.isEmpty)
        #expect(s.recovery.rejects(nil) && s.recovery.rejects(2))
        s.capturer = s.newCapturer()
        s.recovery.received(at: 1)
        s.latest = Displays.mapping(for: FlightDispatchTests.display)
        s.frames[2] = s.latest
        var results: [ExecOutcome] = []
        s.events.commandDone = { _, out in results.append(out) }
        s.queue = [
            WireCommand(cmdID: "old", line: "click 100 80", frameSeq: 1, mode: "dry-run"),
            WireCommand(cmdID: "drag", line: "drag 10 10 100 80", frameSeq: 1, mode: "dry-run"),
            WireCommand(cmdID: "fresh", line: "click 100 80", frameSeq: 2, mode: "dry-run"),
        ]
        s.pump()
        await FlightDispatchTests().waitUntil { results.count == 3 }
        try #require(results.count == 3)
        #expect(results[0].error == "stale_target" && results[1].error == "stale_target")
        #expect(results[2].ok && results[2].via == "dry-run" && s.executor.postedCount == 0)
        s.close()
    }
}

extension CaptureRecoveryTests {
    @MainActor @Test func aReplacedStreamCannotClearTheHoldOrPublishALateFrame() async {
        var config = SessionConfig()
        config.mode = .dryRun
        let s = ClientSession(config: config)
        let old = s.newCapturer()
        s.capturer = old
        s.lastFrameSeq = 10
        let f = CapturedFrame(jpeg: Data([1]), seq: 11, ts: 1, width: 160, height: 120,
                              display: SecureFieldMaskTests.area, changedRect: nil)
        old.onFrame(f)
        old.interrupt(.display)
        await FlightDispatchTests().waitUntil { s.recovery.waitingSince != nil }
        #expect(s.recovery.waitingSince != nil && s.lastScreenFrameAt == nil)
        let replacement = s.newCapturer()
        s.capturer = replacement
        old.onFrame(f)
        old.interrupt(.ended)
        await withCheckedContinuation { wait in DispatchQueue.main.async { wait.resume() } }
        #expect(s.lastScreenFrameAt == nil && s.lastFrameSeq == 10)
        #expect(s.recovery.due != nil && s.recovery.rejects(11))
        s.close()
    }

    @MainActor @Test func aReleasedFrameClearsTheHoldBeforeTheImageIsSent() {
        var config = SessionConfig()
        config.mode = .dryRun
        config.inputTap = false
        let s = ClientSession(config: config)
        // The delegate just flips the transport's open flag. Never resume the task.
        let local = URLSession(configuration: .ephemeral)
        s.connection.urlSession(local, webSocketTask: local.webSocketTask(with: config.brainURL), didOpenWithProtocol: nil)
        defer { s.close(); local.invalidateAndCancel() }
        var holds: [Bool] = []
        s.connection.sentTap = { e in
            if e.type == EventType.clientState, let state = try? e.payload(ClientState.self) {
                holds.append(state.frames_held != nil)
            }
        }
        let c = s.newCapturer()
        s.capturer = c
        s.lastFrameSeq = 19
        s.captureInterrupted(c, reason: .silent)
        #expect(holds.last == true && s.recovery.rejects(20))
        let replacement = s.newCapturer()
        s.capturer = replacement
        let f = CapturedFrame(jpeg: Data([1]), seq: replacement.seq + 1, ts: 1, width: 160, height: 120,
                              display: SecureFieldMaskTests.area, changedRect: nil)
        s.sendFrame(f)
        #expect(holds.last == false && s.connection.sentFrames == 1)
        #expect(s.lastFrameSeq == 20 && !s.recovery.rejects(20) && s.recovery.rejects(19))
        #expect(s.recovery.due == nil)
    }
}
