import FreefallCore
import Testing
@testable import FreefallClient

struct FrameGateDriftTests {
    @Test func reportsGradualChangesAgainstTheLastChangedFrame() {
        var gate = FrameGate(threshold: 6)
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        let changedCell = 10 * FrameGate.cols + 9
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 1280, 800])

        grid[changedCell] = 84
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
        grid[changedCell] = 88
        #expect(gate.feed(grid, width: 1280, height: 800) == [45, 50, 5, 5])
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
    }

    @Test func reportsSeparateChangesSeparately() {
        var gate = FrameGate(threshold: 6)
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        _ = gate.feed(grid, width: 1280, height: 800)
        #expect(gate.changedRects == nil)  // first frame: everything may have changed
        grid[2 * FrameGate.cols + 3] = 200
        grid[150 * FrameGate.cols + 240] = 200
        grid[150 * FrameGate.cols + 241] = 200
        #expect(gate.feed(grid, width: 1280, height: 800) == [15, 10, 1195, 745])
        #expect(gate.changedRects == [[15, 10, 5, 5], [1200, 750, 10, 5]])
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
        #expect(gate.changedRects == [])
    }

    @Test func aChangeElsewhereDoesNotHideASlowFade() {
        var gate = FrameGate(threshold: 6)
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        _ = gate.feed(grid, width: 1280, height: 800)
        let fading = 80 * FrameGate.cols + 128
        grid[fading] = 84
        grid[0] = 200
        _ = gate.feed(grid, width: 1280, height: 800)
        #expect(gate.changedRects == [[0, 0, 5, 5]])
        grid[fading] = 88
        _ = gate.feed(grid, width: 1280, height: 800)
        #expect(gate.changedRects == [[640, 400, 5, 5]])
    }

    @Test func aReversalBetweenReportedFramesMakesTheTargetStale() {
        var gate = FrameGate(threshold: 6)
        var history = FrameHistory(staleMs: 1500)
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        let center = 80 * FrameGate.cols + 128
        // Both later pictures are sent because the corner changes. The center
        // moves by 10 between them, even though each value is within 6 of 80.
        for (i, value) in [UInt8(80), 85, 75].enumerated() {
            grid[0] = i == 1 ? 200 : 80
            grid[center] = value
            let rect = gate.feed(grid, width: 1280, height: 800)
            #expect(rect != nil)
            history.record(seq: UInt32(i + 1), ts: Double(i), changedRect: rect, changedRects: gate.changedRects)
        }
        #expect(history.isStale(seq: 2, now: 3, point: (640, 400)))
        #expect(!history.isStale(seq: 2, now: 3, point: (320, 200)))
    }

    @Test func scatteredChangesFallBackAndResetForTheNextFrame() {
        var gate = FrameGate()
        var grid = [UInt8](repeating: 80, count: FrameGate.cols * FrameGate.rows)
        _ = gate.feed(grid, width: 1280, height: 800)
        for i in grid.indices where (i / FrameGate.cols + i % FrameGate.cols).isMultiple(of: 2) {
            grid[i] = 100
        }
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 1280, 800])
        #expect(gate.changedRects == nil)
        #expect(gate.feed(grid, width: 1280, height: 800) == nil)
        grid[0] = 80
        grid[FrameGate.cols] = 100
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 5, 10])
        #expect(gate.changedRects == [[0, 0, 5, 10]])
        gate.reset()
        #expect(gate.feed(grid, width: 1280, height: 800) == [0, 0, 1280, 800])
        #expect(gate.changedRects == nil)
    }
}
