import Foundation
import FreefallCore

/// A watchdog failure uses the same restart scheduling as a reported stop.
enum CaptureInterruption: Error { case display, silent }

struct CaptureRecovery {
    enum Retirement { case ready, waiting, failed }
    var retirement = Retirement.ready
    var retiring: Bool { retirement != .ready }
    var waitingSince: Double?
    var invalidThrough: UInt32?
    var requiredProcess: ProcessIdentity?
    var previousDisplay: UInt32?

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

    func retireStalledCapture(_ source: ScreenCapturer, reason: CaptureInterruption) {
        recovery.retirement = .waiting
        source.retire { [weak self, weak source] stopped in
            guard let self, let source else { return }
            self.finishRetirement(of: source, reason: reason, stopped: stopped)
        }
        guard recovery.retirement == .waiting else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self, weak source] in
            guard let self, let source else { return }
            self.finishRetirement(of: source, reason: reason, stopped: false)
        }
    }

    /// The timeout and the completion race on the main queue. A late
    /// completion after timeout cannot restart sharing.
    func finishRetirement(of source: ScreenCapturer, reason: CaptureInterruption, stopped: Bool) {
        guard restartsCapture(source), recovery.retirement == .waiting else { return }
        guard stopped else {
            recovery.retirement = .failed
            let message = "Screen capture stopped. Reconnect to share again."
            events.error(ErrorEvent(code: "capture_stopped", message: message))
            overlay?.model.showError(message)
            return
        }
        recovery.retirement = .ready
        let why = reason == .display ? "capture: display changed" : "capture: no usable frames"
        scheduleCaptureRestart(of: source, why: why)
    }
}
