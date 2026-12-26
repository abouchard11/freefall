import AppKit
import CoreVideo
@testable import FreefallCore
@testable import FreefallClient

// Linked against each revision's debug modules. No network, UI automation or real input.
@main struct Probe {
    @MainActor static func main() async {
        _ = NSApplication.shared
        if CommandLine.arguments[1] == "2890" { await clicks() } else { masks() }
    }

    /// One click at (640, 400) through the real client in dry run. Frame 2 changed `rects`.
    /// The Gmail cases use the frame pixels from the report in #3212.
    @MainActor static func click(_ name: String, _ rects: [[Int]], frame: UInt32 = 1, at: String = "640 400") async -> Int {
        var config = SessionConfig()
        config.mode = .dryRun
        config.captureEnabled = false
        let s = ClientSession(config: config, overlay: OverlayController())
        let area = DisplayGeometry(id: 1, x: 0, y: 0, widthPt: 1512, heightPt: 982, scale: 1)
        let mapping = Mapping(shotW: 1512, shotH: 982, display: area)
        s.latest = mapping
        s.frames[1] = mapping
        s.frames[2] = mapping
        let now = s.clock.now()
        let x0 = rects.map { $0[0] }.min()!, y0 = rects.map { $0[1] }.min()!
        let x1 = rects.map { $0[0] + $0[2] }.max()!, y1 = rects.map { $0[1] + $0[3] }.max()!
        s.history.record(seq: 1, ts: now - 2, changedRect: nil)
        s.history.record(seq: 2, ts: now - 1, changedRect: [x0, y0, x1 - x0, y1 - y0], changedRects: rects)
        var results = [ExecOutcome]()
        s.events.commandDone = { _, out in results.append(out) }
        s.queue = [WireCommand(cmdID: name, line: "click \(at)", frameSeq: frame, mode: "dry-run")]
        s.pump()
        for _ in 0..<600 where results.isEmpty { try? await Task.sleep(nanoseconds: 5_000_000) }
        precondition(results.count == 1)
        print(name, results[0].ok ? "planned" : results[0].error ?? "unknown")
        return s.executor.postedCount
    }

    @MainActor static func clicks() async {
        let corner = [1240, 760, 20, 20]
        var posted = await click("corners", [[10, 10, 20, 20], corner])
        posted += await click("gmail", [[1230, 40, 30, 30], [200, 430, 20, 12]], at: "1170 410")
        posted += await click("light", [[105, 73, 5, 7], [1180, 700, 40, 12]], at: "126 95")
        posted += await click("same_row", [[10, 390, 20, 20], corner])
        posted += await click("same_column", [[630, 10, 20, 20], corner])
        posted += await click("target", [[630, 390, 20, 20], corner])
        posted += await click("beside", [[680, 440, 5, 5]])
        posted += await click("fresh", [[10, 10, 20, 20], corner], frame: 2)
        precondition(posted == 0)
        print("posted", posted)
    }

    static func white(_ w: Int, _ h: Int) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &buffer)
        let pb = buffer!
        CVPixelBufferLockBaseAddress(pb, [])
        memset(CVPixelBufferGetBaseAddress(pb), 255, CVPixelBufferGetBytesPerRow(pb) * h)
        CVPixelBufferUnlockBaseAddress(pb, [])
        return pb
    }

    @MainActor static func masks() {
        var frames: [CapturedFrame] = []
        let c = ScreenCapturer(options: CaptureOptions(), clock: SessionClock()) { frames.append($0) }
        c.secureFields = { _ in .mask([]) }
        let area = DisplayGeometry(id: 1, x: -240, y: 40, widthPt: 80, heightPt: 60, scale: 2)
        let pb = white(160, 120)
        let vault = CGRect(x: -220, y: 45, width: 20, height: 12)
        for visible in [false, true, true, false, false, false] {
            c.passwordManagerWindows = { visible ? [vault] : [] }
            c.emit(pb, width: 160, height: 120, changed: [], area: area)
        }
        precondition(frames.count == 6)
        var h = FrameHistory()
        for (i, f) in frames.enumerated() {
            h.record(seq: f.seq, ts: Double(i), changedRect: f.changedRect, changedRects: f.changedRects)
            try! f.jpeg.write(to: URL(fileURLWithPath: "frame-\(i).jpg"))
            let r = f.changedRect.map { $0.isEmpty ? "none" : $0.map(String.init).joined(separator: ",") } ?? "unknown"
            print("frame-\(i)", r)
            if i == 1 {
                print("inside", h.isStale(seq: frames[0].seq, now: 2, point: (60, 20)) ? "stale_target" : "allowed")
                print("outside", h.isStale(seq: frames[0].seq, now: 2, point: (150, 100)) ? "stale_target" : "allowed")
            }
        }
        // The captured frame shrinks from 320 to 160 px wide. The old click was planned at x = 300.
        var sized: [CapturedFrame] = []
        let d = ScreenCapturer(options: CaptureOptions(), clock: SessionClock()) { sized.append($0) }
        d.secureFields = { _ in .mask([]) }
        d.passwordManagerWindows = { [] }
        let wide = DisplayGeometry(id: 1, x: -240, y: 40, widthPt: 160, heightPt: 60, scale: 2)
        d.emit(white(320, 120), width: 320, height: 120, changed: nil, area: wide)
        d.emit(pb, width: 160, height: 120, changed: nil, area: area)
        precondition(sized.count == 2)
        var g = FrameHistory()
        for f in sized { g.record(seq: f.seq, ts: 0, changedRect: f.changedRect, changedRects: f.changedRects) }
        print("shrunk", g.isStale(seq: sized[0].seq, now: 2, point: (300, 60)) ? "stale_target" : "allowed")
    }
}
