import CoreGraphics
import CoreVideo
import Foundation
import Testing
@testable import FreefallClient
@testable import FreefallCore

/// Account for changes applied after the raw pixel grid is sampled.
struct MaskHistoryTests {
    @Test func aMaskOnlyChangeInvalidatesJustTheAffectedHeartbeat() throws {
        var frames: [CapturedFrame] = []
        let c = ScreenCapturer(options: CaptureOptions(), clock: SessionClock()) { frames.append($0) }
        c.secureFields = { _ in .mask([]) }
        let pb = try SecureFieldMaskTests.white()
        func heartbeat(_ vaults: [CGRect]) {
            c.passwordManagerWindows = { vaults }
            c.emit(pb, width: 160, height: 120, changed: [], area: SecureFieldMaskTests.area)
        }
        let vault = PasswordManagerMaskTests.vault
        heartbeat([])
        heartbeat([vault])
        heartbeat([vault]) // previous + current covers the same pixels twice
        heartbeat([])      // the previous window is still covered for one frame
        heartbeat([])
        heartbeat([])
        try #require(frames.count == 6)
        #expect(MaskTests.luma(frames[1].jpeg).px[20 * 160 + 60] < 10)
        #expect(MaskTests.luma(frames[4].jpeg).px[20 * 160 + 60] > 240)
        let covered = [38, 8, 44, 28]  // includes the 2 px margin
        #expect(frames.map { $0.changedRect } == [[], covered, [], [], covered, []])
    }

    @Test func movingAPrivateWindowInvalidatesHistoryOnlyAfterASend() throws {
        let (c, box) = try DisplayMoveTests().capturer()
        c.passwordManagerWindows = { [] }
        let pb = try SecureFieldMaskTests.white()
        func heartbeat() { c.emit(pb, width: 160, height: 120, changed: [], area: c.display) }
        heartbeat()
        box.windows = []
        heartbeat()
        #expect(box.frames.count == 1)
        box.windows = [(-200, 50, 30, 30)]
        heartbeat()
        heartbeat()
        try #require(box.frames.count == 3)
        #expect(box.frames[1].changedRect == [20, 20, 120, 60])
        #expect(box.frames[2].changedRect == [])
    }
}
