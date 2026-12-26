import AppKit
import ScreenCaptureKit
import AVFoundation

let id = CommandLine.arguments[1]
let isClick = id == "2890"
let env = ProcessInfo.processInfo.environment
let mainSha = env["MAIN_SHA"]!, sha = env["PR_SHA"]!
let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
let test = isClick ? "theAvatarAndTheInboxCountDoNotMakeOtherTargetsStale" : "aMaskOnlyChangeInvalidatesJustTheAffectedHeartbeat"
func color(_ n:Int) -> NSColor { NSColor(srgbRed:CGFloat(n >> 16)/255,green:CGFloat(n >> 8 & 255)/255,blue:CGFloat(n & 255)/255,alpha:1) }
let bg=color(0x101923), pane=color(0x192837), dim=color(0xacc2d2), ink=color(0xf5f8fc), teal=color(0x6aefd1), amber=color(0xffaf86)
func paintPanel(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ col:NSColor,_ rad:Int=8) {
    col.setFill()
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:CGFloat(rad),yRadius:CGFloat(rad)).fill()
}
func label(_ str:String,_ x:Int,_ y:Int,_ size:CGFloat,_ col:NSColor = ink,_ mono:Bool=false,_ heavy:Bool=false) {
    let w:NSFont.Weight = heavy ? .bold : .medium
    let font=mono ? NSFont.monospacedSystemFont(ofSize:size,weight:w) : NSFont.systemFont(ofSize:size,weight:w)
    (str as NSString).draw(at:CGPoint(x:x,y:y),withAttributes:[.font:font,.foregroundColor:col])
}
class View:NSView {
    override var isFlipped:Bool {true}
    var records=[[String:String](),[String:String]()]
    var results=["",""]
    var extra=["",""]
    var active = -1
    var folder=["main-"+id,id+"-"+id]
    var phase="Setting up the offline fixture"
    var start=Date()
    override func draw(_ dirtyRect:NSRect) {
        paintPanel(0,0,960,540,bg,0)
        label("FREEFALL   /   #"+id+"   /   MAC CLIENT",30,22,14,teal,true,true)
        label("macOS 26.7.4   ·   Apple M4   ·   Swift 6.3.3",554,22,14,dim,true)
        label(isClick ? "The button never moved. Why was the click refused?" : "One corner was masked. Is the whole screen stale?",28,52,31,ink,false,true)
        label(isClick ? "Something else changed after the screenshot. The same clicks on both builds, eight situations." : "A synthetic password window appears on a white frame. Then the captured frame shrinks.",30,101,17,dim)
        for i in 0...1 {
            let x = 30+458*i
            let data=records[i]
            let accent = i==0 ? amber:teal
            paintPanel(x,142,442,267,pane,13)
            label(i==0 ? "Before   /   main" : "After   /   #"+id,x+19,158,20,ink,false,true)
            label(i==0 ? mainSha : sha,x+342,162,15,dim,true)
            if data.isEmpty {
                label(active==i ? "Running FreefallClient…" : "Waiting for run",x+19,255,19,dim)
            } else {
                if isClick {
                    let rows = [("corners", "Only far corners changed", "planned"),
                                ("gmail", "Gmail: avatar and Inbox count", "planned"),
                                ("same_row", "Same row changed", "stale_target"),
                                ("same_column", "Same column changed", "stale_target"), ("target", "Button itself changed", "stale_target"),
                                ("beside", "5x5 change 40 px away", "stale_target"), ("light", "Gmail: light beside Compose", "stale_target"),
                                ("fresh", "Fresh screenshot", "planned")]
                    for (n, row) in rows.enumerated() {
                        let y = 185 + 18 * n
                        let status = data[row.0]!
                        label(row.1, x+19, y, 14, dim)
                        label(status, x+295, y, 15, status == row.2 ? teal : amber, true, true)
                    }
                    label("OS events posted   "+data["posted"]!, x+19, 329, 12, dim, true)
                } else {
                    for j in 0...1 {
                        let p = root.appendingPathComponent("evidence/"+folder[i]+"/frame-\(j).jpg")
                        let img=NSImage(contentsOf:p)!
                        img.draw(in:NSRect(x:x+20+115*j,y:201,width:100,height:75),from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
                        label(j==0 ? "JPEG 1":"JPEG 2",x+20+115*j,281,13,dim,true)
                    }
                    label("Old click under the mask",x+254,197,14,dim)
                    label(data["inside"]!,x+254,215,17,data["inside"]=="stale_target" ? teal:amber,true,true)
                    label("Old click far from it",x+254,243,14,dim)
                    label(data["outside"]!,x+254,261,17,data["outside"]=="allowed" ? teal:amber,true,true)
                    label("Reported change   "+data["frame-1"]!+"  of 160x120",x+19,300,14,accent,true)
                    label("Frame shrank, old click off its edge",x+19,322,14,dim)
                    label(data["shrunk"]!,x+285,320,17,data["shrunk"]=="stale_target" ? teal:amber,true,true)
                }
                paintPanel(x+18,350,406,1,color(0x395265),0)
                label(results[i].isEmpty ? "Swift test pending" : results[i],x+19,366,15,results[i].isEmpty ? dim : accent,true,true)
            }
        }
        label(phase,30,430,19,ink,false,true)
        label("swift test --skip-build --filter "+test,30,468,14,dim,true)
        label(isClick ? "Live dry run   ·   Real client code, synthetic screen changes, no input sent" : "Live offline test   ·   Synthetic pixels   ·   JPEGs written by each build",30,507,14,dim)
        label(String(format:"%05.2f",Date().timeIntervalSince(start))+" s",840,505,14,teal,true)
    }
}
func pause(_ seconds:Double) async {try! await Task.sleep(nanoseconds:UInt64(seconds*1e9))}
func run(_ exec:String,_ args:[String],_ rel:String,_ log:String) async -> (Int32,String) {
    await Task.detached {
        let p=Process(), pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:exec)
        p.arguments=args
        p.currentDirectoryURL=root.appendingPathComponent(rel)
        p.standardOutput=pipe;p.standardError=pipe
        try! p.run()
        let raw=pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        try! raw.write(to:root.appendingPathComponent("evidence/"+log))
        return (p.terminationStatus, String(decoding:raw,as:UTF8.self))
    }.value
}
class Delegate:NSObject,SCRecordingOutputDelegate {
    func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput) {
        print("Recording complete",recordingOutput.recordedFileSize); exit(0)
    }
    func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:Error){print(error);exit(3)}
}
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let view=View(frame:NSRect(x:0,y:0,width:960,height:540))
// Always 1920x1080 real pixels, whatever the display's scale, so the clip fills the frame.
let zoom = 2 / (NSScreen.main?.backingScaleFactor ?? 2)
view.setFrameSize(NSSize(width: 960 * zoom, height: 540 * zoom))
view.setBoundsSize(NSSize(width: 960, height: 540))
let win=NSPanel(contentRect:view.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
win.contentView=view;win.title="Freefall private test "+id;win.ignoresMouseEvents=true;win.hasShadow=false
win.center();win.orderFrontRegardless()
let delegate=Delegate()
let timer=Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){_ in view.needsDisplay=true}
Task { @MainActor in
  do {
    await pause(0.5)
    let content=try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
    guard let w=content.windows.first(where:{$0.windowID == CGWindowID(win.windowNumber) && $0.owningApplication?.processID == getpid()}) else {print("Own window unavailable");exit(2)}
    let filter=SCContentFilter(desktopIndependentWindow:w)
    let c=SCStreamConfiguration()
    c.width=1920;c.height=1080;c.showsCursor=false;c.capturesAudio=false;c.captureMicrophone=false
    c.ignoreShadowsSingleWindow=true;c.minimumFrameInterval=CMTime(value:1,timescale:15)
    let stream=SCStream(filter:filter,configuration:c,delegate:nil)
    let rc=SCRecordingOutputConfiguration()
    rc.outputURL=root.appendingPathComponent("clips/"+id+".mp4");rc.videoCodecType = .h264;rc.outputFileType = .mp4
    let rec=SCRecordingOutput(configuration:rc,delegate:delegate)
    try stream.addRecordingOutput(rec)
    try await stream.startCapture()
    view.start=Date()
    await pause(2.6)
    for (i,v) in ["main",id].enumerated() {
        view.active=i
        view.phase = i==0 ? "01    Running the upstream build" : "02    Running the PR with exactly the same inputs"
        await pause(0.6)
        let (rc,output)=await run(root.appendingPathComponent("runs/"+v+"/probe").path,[id],"evidence/"+view.folder[i],view.folder[i]+"/live.txt")
        guard rc==0 else {exit(4)}
        for row in output.split(separator:"\n") {
            let fields=row.split(separator:" ").map(String.init)
            if fields.count>=2 {view.records[i][fields[0]]=fields[1]}
        }
        await pause(2.6)
        view.phase="Running the regression test on "+(i==0 ? "main":"#"+id)
        let (code,result)=await run("/usr/bin/swift",["test","--skip-build","--filter",test],"runs/"+v+"/app","live-"+v+"-"+id+".log")
        guard let line=result.components(separatedBy:"\n").first(where:{$0.contains("Test run with 1 test in 1 suite")}), (code==0 && line.contains("passed")) || (code==1 && line.contains("failed")) else { print("Unexpected result",result.suffix(300));exit(5) }
        view.results[i]=String(line.drop(while:{$0 != "T"}).components(separatedBy:" after ").first!)
        view.phase=i==0 ? (isClick ? "Main refuses good clicks: anything in the box around all the changes counts." : "Main blocks the distant click, and lets the off-edge one through.") : (isClick ? "The good clicks go through. Every risky one is still refused." : "Only the masked area goes stale. The off-edge click is refused.")
        await pause(i==0 ? 3.8:5.6)
    }
    try await stream.stopCapture()
    await pause(4)
    print("No finish callback");exit(6)
  } catch {print(error);exit(1)}
}
app.run()
