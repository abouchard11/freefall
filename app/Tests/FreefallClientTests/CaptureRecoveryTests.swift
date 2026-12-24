import CoreGraphics
import CoreVideo
import ScreenCaptureKit
import Testing
@testable import FreefallClient
@testable import FreefallCore

/// Uses only synthetic buffers and dry-run commands.
struct CaptureRecoveryTests {
    @Test func aHungSnapshotCannotKeepADeadStreamAlive() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 2, answer: false)
        var stops = 0
        c.onStop = { _ in stops += 1 }
        c.quietTick()
        #expect(c.snapshotPending && box.asked == 1)
        c.lastCallback = -20
        c.lastSent = -20
        c.quietTick()
        #expect(stops == 1)
        box.pending?(try SecureFieldMaskTests.white())
        c.queue.sync {}
        #expect(box.frames.isEmpty)
    }

    @Test func disappearingDisplayWithoutAStopCallback() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 2)
        var stops = 0
        c.onStop = { _ in stops += 1 }
        c.displays = { [] }
        c.quietTick()
        c.queue.sync {}
        #expect(stops == 1 && box.asked == 0 && box.frames.isEmpty)
    }

    @MainActor @Test func oldCommandsAndElementsCannotCrossARecovery() async throws {
        let (s, _) = FlightDispatchTests().session()
        defer { s.close() }
        let c = s.newCapturer()
        s.capturer = c
        s.lastFrameSeq = 1
        s.history.record(seq: 1, ts: s.clock.now(), changedRect: nil)
        var info = AXElementInfo(role: "AXButton", title: "Send", x: 880, y: 490, w: 40, h: 20)
        info.n = 1
        let snap = ElementSnapshot(role: "AXButton", name: "Send", frame: [880, 490, 40, 20], enabled: true, pid: 1)
        let table = s.tables.add([ElementEntry(info: info, actionable: true, snapshot: snap, ref: AXNode.application(pid: 1))])
        s.queue = [WireCommand(cmdID: "queued", line: "click 100 80", frameSeq: 1, mode: "dry-run")]
        s.captureStopped(c)
        #expect(s.queue.isEmpty && s.latest == nil && s.frames.isEmpty && s.history.entries.isEmpty)
        #expect(s.tables.lookup(table: table, n: 1) == nil)
        s.cancelCaptureRestart()
        s.capturer = s.newCapturer()
        s.captureRecovered()
        s.latest = Displays.mapping(for: FlightDispatchTests.display)
        s.frames[2] = s.latest
        var results: [ExecOutcome] = []
        s.events.commandDone = { _, out in results.append(out) }
        s.queue = [
            WireCommand(cmdID: "old", line: "click 100 80", frameSeq: 1, mode: "dry-run"),
            WireCommand(cmdID: "drag", line: "drag 10 10 100 80", frameSeq: 1, mode: "dry-run"),
            WireCommand(cmdID: "element", line: "press #1", frameSeq: 1, mode: "dry-run",
                        element: .init(table: table, n: 1)),
            WireCommand(cmdID: "fresh", line: "click 100 80", frameSeq: 2, mode: "dry-run"),
        ]
        s.pump()
        await FlightDispatchTests().waitUntil { results.count == 4 }
        try #require(results.count == 4)
        #expect(results[0].error == "stale_target" && results[1].error == "stale_target")
        #expect(results[2].error == "stale_target")
        #expect(results[3].ok && results[3].via == "dry-run" && s.executor.postedCount == 0)
    }

    @Test func unchangedOrHeldImagesProveTheStreamIsAlive() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 20)
        let pb = try SecureFieldMaskTests.white()
        c.secureFields = { _ in .hold(.focusedUnknown) }
        c.process(pb, status: .complete, displayTime: nil, captured: nil)
        #expect(c.lastCallback >= 0)
        c.quietTick()
        #expect(c.canSendFrames && box.frames.isEmpty && box.asked == 0)
        c.lastCallback = -20
        c.process(pb, status: .idle, displayTime: nil, captured: nil)
        #expect(c.lastCallback >= 0 && box.frames.isEmpty)
        c.secureFields = { _ in .mask([]) }
        c.process(pb, status: .complete, displayTime: nil, captured: nil)
        #expect(box.frames.count == 1 && c.canSendFrames)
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
        #expect(!c.canSendFrames && box.asked == 1)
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
        #expect(!c.canSendFrames && box.frames.isEmpty)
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
        #expect(c.canSendFrames && box.frames.count == 5 && box.asked == 1)
    }

    @Test func aLostFilterUpdateCannotBlockAllFutureCapture() throws {
        let (c, box) = try QuietStreamTests().capturer(quiet: 1)
        c.regionPending = true
        c.regionBegan = -20
        c.quietTick()
        #expect(!c.canSendFrames && box.asked == 0)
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
        s.captureStopped(c)
        let new = s.newCapturer()
        #expect(new.options.guardsFrames && new.options.targetApp == "Fixture" && new.seq == 4107)
        #expect(new.acceptsProcess(id))
        #expect(!new.acceptsProcess(ProcessIdentity(pid: id.pid, startSec: 101, startUsec: 2)))
        s.cancelCaptureRestart()
        s.capturer = new
        s.captureStopped(c, error: CaptureRestartTests.userStopped)
        #expect(!new.stopped && !s.sharingStoppedByUser && s.captureRestart == nil)
        s.close()
        #expect(s.captureRestart == nil)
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
        old.streamStopped(CaptureInterruption.display)
        // Drain both queued callbacks in order. Polling can resume after
        // the one-second restart has already run on a busy test machine.
        await withCheckedContinuation { wait in
            DispatchQueue.main.async {
                #expect(s.recovery.waitingSince != nil && s.lastScreenFrameAt == nil)
                #expect(s.captureRestart != nil && s.restartsCapture(old))
                s.cancelCaptureRestart()
                wait.resume()
            }
        }
        let replacement = s.newCapturer()
        s.capturer = replacement
        old.onFrame(f)
        old.streamStopped(CaptureRestartTests.userStopped)
        await withCheckedContinuation { wait in DispatchQueue.main.async { wait.resume() } }
        #expect(s.lastScreenFrameAt == nil && s.lastFrameSeq == 10)
        #expect(s.captureRestart == nil && s.recovery.rejects(11))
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
        s.captureStopped(c, error: CaptureInterruption.silent)
        #expect(holds.last == true && s.recovery.rejects(20))
        #expect(s.captureRestart != nil && s.restartsCapture(c))
        s.cancelCaptureRestart()
        let replacement = s.newCapturer()
        s.capturer = replacement
        let f = CapturedFrame(jpeg: Data([1]), seq: replacement.seq + 1, ts: 1, width: 160, height: 120,
                              display: SecureFieldMaskTests.area, changedRect: nil)
        s.sendFrame(f)
        #expect(holds.last == false && s.connection.sentFrames == 1)
        #expect(s.lastFrameSeq == 20 && !s.recovery.rejects(20) && s.recovery.rejects(19))
        #expect(s.captureRestart == nil)
        s.publishTable(seq: 19, mapping: f.mapping, entries: [], truncated: false)
        #expect(s.tables.latest == nil)
        s.publishTable(seq: 20, mapping: f.mapping, entries: [], truncated: false)
        #expect(s.tables.latest != nil)
    }

    @MainActor @Test func aFailedOrTimedOutTeardownNeverReopensSharing() {
        let s = ClientSession(config: SessionConfig())
        defer { s.close() }
        let c = s.newCapturer()
        s.capturer = c
        var errors: [String] = []
        s.events.error = { errors.append($0.code) }
        s.recovery.retirement = .waiting
        s.finishRetirement(of: c, reason: .silent, stopped: false)
        s.finishRetirement(of: c, reason: .silent, stopped: true)
        s.captureStopped(c)
        s.screensWoke()
        #expect(errors == ["capture_stopped"] && s.captureRestart == nil)
    }

    @MainActor @Test func userStopWinsWhileAStalledStreamIsRetiring() {
        let s = ClientSession(config: SessionConfig())
        defer { s.close() }
        let c = s.newCapturer()
        s.capturer = c
        s.recovery.retirement = .waiting
        s.captureStopped(c, error: CaptureRestartTests.userStopped)
        s.finishRetirement(of: c, reason: .display, stopped: true)
        s.screensWoke()
        #expect(s.sharingStoppedByUser && c.stopped && s.captureRestart == nil)
    }
}
