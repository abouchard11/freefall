import AppKit
import ScreenCaptureKit
import AVFoundation
// Rec <out.mp4>: records the built-in display only, until SIGTERM. Prints the start time.
class D: NSObject, SCRecordingOutputDelegate {
  func recordingOutputDidStartRecording(_ r: SCRecordingOutput) { print(String(format: "start %.3f", Date().timeIntervalSince1970)); fflush(stdout) }
  func recordingOutputDidFinishRecording(_ r: SCRecordingOutput) { exit(0) }
  func recordingOutput(_ r: SCRecordingOutput, didFailWithError e: Error) { print(e); exit(3) } }
let d = D(); var st: SCStream?
_ = NSApplication.shared
signal(SIGTERM, SIG_IGN); let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
src.setEventHandler { Task { try? await st?.stopCapture(); try? await Task.sleep(nanoseconds: 3_000_000_000); exit(4) } }; src.resume()
Task { do {
  let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
  let disp = c.displays.first { $0.displayID == 1 }!
  let cfg = SCStreamConfiguration(); cfg.width = 1920; cfg.height = Int(1920.0 * 878 / 1352 / 2) * 2; cfg.showsCursor = false; cfg.capturesAudio = false; cfg.minimumFrameInterval = CMTime(value: 1, timescale: 30)
  let s = SCStream(filter: SCContentFilter(display: disp, excludingWindows: []), configuration: cfg, delegate: nil)
  let rc = SCRecordingOutputConfiguration(); rc.outputURL = URL(fileURLWithPath: CommandLine.arguments[1]); rc.videoCodecType = .h264; rc.outputFileType = .mp4
  try s.addRecordingOutput(SCRecordingOutput(configuration: rc, delegate: d)); try await s.startCapture(); st = s
} catch { print(error); exit(1) } }
RunLoop.main.run()
