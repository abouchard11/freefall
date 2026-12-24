import Foundation
import FreefallCore
import ScreenCaptureKit

enum CaptureInterruption: Equatable {
    case display, silent, system, ended

    /// Unknown errors, stops from the sharing menu and permission failures
    /// require the user to reconnect. Never parse localized error strings.
    static func streamError(_ error: Error) -> Self {
        let e = error as NSError
        guard e.domain == SCStreamError.errorDomain else { return .ended }
        if #available(macOS 15, *), e.code == SCStreamError.Code.systemStoppedStream.rawValue { return .system }
        switch SCStreamError.Code(rawValue: e.code) {
        case .noCaptureSource, .noDisplayList, .internalError, .failedApplicationConnectionInterrupted: return .system
        default: return .ended
        }
    }
}

/// Session state on the main queue. A stream that repeatedly starts and
/// dies after one frame must still exhaust the retry budget.
struct CaptureRecovery {
    var waitingSince: Double?
    var invalidThrough: UInt32?
    private var retireDeadline: Double?
    var requiredProcess: ProcessIdentity?
    var previousDisplay: UInt32?
    private(set) var due: Double?
    private(set) var attempts = 0
    private var healthySince: Double?

    mutating func interrupt(_ reason: CaptureInterruption, at now: Double, through seq: UInt32) {
        waitingSince = waitingSince ?? now
        invalidThrough = seq
        healthySince = nil
        due = reason != .ended && attempts < 3 ? now + [0.5, 1, 2][attempts] : nil
        retireDeadline = due == nil ? nil : now + 10
    }

    /// On a stuck stop, ask for a reconnect. Never run two streams.
    mutating func timedOut(at now: Double) -> Bool {
        guard let retireDeadline, now >= retireDeadline else { return false }
        self.retireDeadline = nil
        due = nil
        return true
    }

    mutating func takeRetry(at now: Double) -> Bool {
        guard let due, now >= due else { return false }
        self.due = nil
        retireDeadline = nil
        attempts += 1
        return true
    }

    mutating func received(at now: Double) {
        waitingSince = nil
        due = nil
        retireDeadline = nil
        healthySince = healthySince ?? now
        if let healthySince, now - healthySince >= 10 { attempts = 0 }
    }

    func rejects(_ seq: UInt32?) -> Bool {
        guard let invalidThrough else { return false }
        return waitingSince != nil || (seq ?? 0) <= invalidThrough
    }

    /// Keep a live source even if the pointer has moved since capture
    /// started. Only an unpinned screen session may choose a new display.
    func selectDisplay(_ displays: [DisplayGeometry], pointer: CGPoint) -> UInt32? {
        displays.first { $0.id == previousDisplay }?.id ??
            displays.first { $0.contains(pointer.x, pointer.y) }?.id ?? displays.first?.id
    }
}

extension ClientSession {
    /// Discard work and element references anchored in the old coordinate space.
    func invalidateCapture() {
        recovery.invalidThrough = lastFrameSeq
        halt(nack: .permission)
        frames.removeAll()
        history = FrameHistory(staleMs: history.staleMs, capacity: history.capacity)
        latest = nil
        tables.removeAll()
        lastTable = nil
        pendingElements = nil
    }

    func captureInterrupted(_ c: ScreenCapturer, reason: CaptureInterruption) {
        guard capturer === c else { return }
        if let bound = c.bound { recovery.requiredProcess = bound }
        recovery.previousDisplay = c.fullDisplay.id
        recovery.interrupt(reason, at: clock.now(), through: lastFrameSeq)
        invalidateCapture()
        if !retiringCapture {
            retiringCapture = true
            c.retire { [weak self] in self?.retiringCapture = false }
        }
        if recovery.due == nil {
            reportCaptureStop()
        } else {
            events.log("capture interrupted, waiting to reopen the stream")
        }
        if connection.isOpen { publishState(force: true) }
    }

    func reportCaptureStop() {
        let message = "Screen capture stopped. Reconnect to share again."
        events.error(ErrorEvent(code: "capture_stopped", message: message))
        overlay?.model.showError(message)
    }

    /// The existing state timer drives retries. No detached retry can
    /// outlive the session or start a second stream during teardown.
    func retryCaptureIfDue() {
        guard !stopped, connection.isOpen, mayTalk, recovery.due != nil else { return }
        if startingCapture || retiringCapture {
            if recovery.timedOut(at: clock.now()) { reportCaptureStop() }
            return
        }
        guard recovery.takeRetry(at: clock.now()) else { return }
        guard ScreenCapturer.hasPermission else {
            reportCaptureStop()
            return
        }
        startCapture()
    }
}
