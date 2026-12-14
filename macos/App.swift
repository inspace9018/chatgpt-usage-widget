import AppKit
import CoreGraphics
import ServiceManagement

let surface=NSColor(calibratedWhite:0.13,alpha:1)
let primary=NSColor(calibratedWhite:0.88,alpha:1)
let secondary=NSColor(calibratedWhite:0.68,alpha:1)
let purple=NSColor(calibratedRed:0.65,green:0.49,blue:0.95,alpha:1)
func label(_ text:String,_ rect:CGRect,size:CGFloat=12,color:NSColor=primary,bold:Bool=false) {
    let attrs:[NSAttributedString.Key:Any]=[.font:bold ? NSFont.systemFont(ofSize:size,weight:.semibold):NSFont.systemFont(ofSize:size),.foregroundColor:color]
    (text as NSString).draw(in:rect,withAttributes:attrs)
}
func line(_ points:[CGPoint],color:NSColor,width:CGFloat=1,dashed:Bool=false) {
    guard let first=points.first else{return}
    let path=NSBezierPath();path.move(to:first);for p in points.dropFirst(){path.line(to:p)}
    path.lineWidth=width;color.setStroke();if dashed{path.setLineDash([3,3],count:2,phase:0)};path.stroke()
}
func resetText(_ end:Double) -> String {
    let formatter=DateFormatter();formatter.locale=Locale(identifier:"ko_KR");formatter.timeZone=TimeZone.current;formatter.dateFormat="M/d HH:mm"
    return formatter.string(from:Date(timeIntervalSince1970:end))
}
func countdown(_ end:Double) -> String {
    let seconds=max(0,Int(end-Date().timeIntervalSince1970))
    if seconds==0{return "초기화 확인 중"}
    if seconds>=86400{return "초기화까지 \(seconds/86400)일 \(seconds%86400/3600)시간"}
    if seconds>=3600{return "초기화까지 \(seconds/3600)시간 \(seconds%3600/60)분"}
    return "초기화까지 \(max(1,seconds/60))분"
}

final class WidgetView:NSView {
    let store:UsageStore
    var expanded=false,demoMode=false,errorMessage:String?,hover:((Bool)->Void)?,close:(()->Void)?,moved:((CGPoint)->Void)?
    private var tracking:NSTrackingArea?
    private var dragPoint:CGPoint?,dragOrigin:CGPoint?
    var isDragging=false
    override var isFlipped:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    init(store:UsageStore){self.store=store;super.init(frame:CGRect(x:0,y:0,width:270,height:20));setAccessibilityElement(true);setAccessibilityRole(.button);setAccessibilityLabel("주간 사용량. 마우스를 올리거나 Enter로 상세 그래프 표시")}
    required init?(coder:NSCoder){fatalError("Not implemented")}
    override func updateTrackingAreas(){super.updateTrackingAreas();if let tracking=tracking{removeTrackingArea(tracking)};let area=NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(area);tracking=area}
    override func mouseEntered(with event:NSEvent){hover?(true)}
    override func mouseExited(with event:NSEvent){hover?(false)}
    override func keyDown(with event:NSEvent){if event.keyCode==53{hover?(false)}else if event.keyCode==36 || event.keyCode==49{hover?(!expanded)}else{super.keyDown(with:event)}}
    override func mouseDown(with event:NSEvent){
        let p=convert(event.locationInWindow,from:nil)
        if expanded && p.x>bounds.width-38 && p.y<38 {close?();return}
        window?.makeFirstResponder(self)
        dragPoint=NSEvent.mouseLocation;dragOrigin=window?.frame.origin;isDragging=true
    }
    override func mouseDragged(with event:NSEvent){guard let start=dragPoint,let origin=dragOrigin else{return};let p=NSEvent.mouseLocation;window?.setFrameOrigin(CGPoint(x:origin.x+p.x-start.x,y:origin.y+p.y-start.y))}
    override func mouseUp(with event:NSEvent){isDragging=false;if let start=dragPoint{let now=NSEvent.mouseLocation;moved?(CGPoint(x:now.x-start.x,y:now.y-start.y))};dragPoint=nil;dragOrigin=nil}
    override func draw(_ dirtyRect:NSRect){
        NSColor.clear.setFill();bounds.fill(using:.copy)
        let now=Date().timeIntervalSince1970,stored=store.stored
        let stale=errorMessage != nil || (stored.map{now-$0.updatedAt>150} ?? true)
        guard expanded else {
            NSColor(calibratedWhite:0.25,alpha:1).setFill();NSBezierPath(roundedRect:CGRect(x:0,y:8,width:104,height:4),xRadius:2,yRadius:2).fill()
            if let quota=stored?.quota {
                (stale ? NSColor.systemOrange:purple).setFill();NSBezierPath(roundedRect:CGRect(x:0,y:8,width:104*quota.usedPercent/100,height:4),xRadius:2,yRadius:2).fill()
                let recommended=bounded(1-(quota.resetsAt-now)/weekSeconds)
                line([CGPoint(x:bounded(104*recommended,1,103),y:5),CGPoint(x:bounded(104*recommended,1,103),y:15)],color:primary,width:1.5)
                label((stale ? "연결 확인 · ":"")+countdown(quota.resetsAt),CGRect(x:118,y:2,width:152,height:17),size:11)
            } else {label("사용량 연결 중",CGRect(x:118,y:2,width:152,height:17),size:11)}
            return
        }
        NSGraphicsContext.saveGraphicsState()
        let scale=min(bounds.width/480,bounds.height/292)
        let transform=NSAffineTransform();transform.scale(by:scale);transform.concat()
        surface.setFill();NSBezierPath(roundedRect:CGRect(x:0.5,y:0.5,width:479,height:291),xRadius:12,yRadius:12).fill()
        NSColor(calibratedWhite:0.24,alpha:1).setStroke();NSBezierPath(roundedRect:CGRect(x:0.5,y:0.5,width:479,height:291),xRadius:12,yRadius:12).stroke()
        label("주간 사용 흐름",CGRect(x:15,y:14,width:300,height:20),color:secondary)
        line([CGPoint(x:451,y:15),CGPoint(x:460,y:24)],color:secondary);line([CGPoint(x:460,y:15),CGPoint(x:451,y:24)],color:secondary)
        guard let state=stored else {
            label(errorMessage ?? "사용량을 연결하고 있습니다.",CGRect(x:15,y:75,width:450,height:70),color:secondary)
            label("메뉴 막대에서 로그인 또는 실행 파일 선택",CGRect(x:15,y:240,width:450,height:30),size:11,color:secondary)
            NSGraphicsContext.restoreGraphicsState();return
        }
        let quota=state.quota,chart=chartModel(samples:store.samples,quota:quota,now:state.updatedAt)
        label(String(format:"%.0f%%",quota.usedPercent),CGRect(x:15,y:42,width:86,height:35),size:25,bold:true)
        label(String(format:"사용 · %.0f%% 남음",100-quota.usedPercent),CGRect(x:93,y:54,width:160,height:20),color:secondary)
        let delta=quota.usedPercent-chart.baselineNow
        label(stale ? "마지막 조회 기준 · 재연결 중":String(format:"기준보다 %.1f%%p %@ 사용",abs(delta),delta>0 ? "더":"덜"),CGRect(x:294,y:54,width:173,height:20),size:11,color:secondary)
        line([CGPoint(x:15,y:86),CGPoint(x:29,y:86)],color:purple,width:2);label("현재 사용량",CGRect(x:35,y:79,width:94,height:20),size:11,color:secondary)
        line([CGPoint(x:125,y:86),CGPoint(x:139,y:86)],color:secondary);label(chart.label,CGRect(x:145,y:79,width:130,height:20),size:11,color:secondary)
        let plot=CGRect(x:49,y:113,width:396,height:100)
        for value in [0.0,50,100] {let y=plot.maxY-value;line([CGPoint(x:plot.minX,y:y),CGPoint(x:plot.maxX,y:y)],color:NSColor(calibratedWhite:0.22,alpha:1));label(String(format:"%.0f%%",value),CGRect(x:15,y:y-7,width:32,height:16),size:10,color:secondary)}
        label("주간 한도",CGRect(x:15,y:97,width:70,height:16),size:9,color:secondary)
        func drawSteps(_ values:[ChartPoint],_ color:NSColor,_ width:CGFloat) {
            var points:[CGPoint]=[];var last:CGFloat?
            for row in values {let x=plot.minX+plot.width*row.progress,y=plot.maxY-row.used;if let last=last{points.append(CGPoint(x:x,y:last))};points.append(CGPoint(x:x,y:y));last=y}
            line(points,color:color,width:width)
        }
        drawSteps(chart.baseline,secondary,1.3);drawSteps(chart.actual,purple,2)
        let progress=bounded((state.updatedAt-quota.resetsAt+weekSeconds)/weekSeconds),x=plot.minX+plot.width*progress,y=plot.maxY-quota.usedPercent
        line([CGPoint(x:x,y:106),CGPoint(x:x,y:213)],color:NSColor(calibratedWhite:0.4,alpha:1),dashed:true)
        purple.setFill();NSBezierPath(ovalIn:CGRect(x:x-3,y:y-3,width:6,height:6)).fill()
        label(stale ? "마지막 조회":"현재",CGRect(x:min(x-10,400),y:95,width:65,height:16),size:10)
        label(String(format:"%.0f%%",quota.usedPercent),CGRect(x:min(x+7,408),y:y-18,width:44,height:18),size:11,color:purple)
        let date=DateFormatter();date.dateFormat="M/d"
        for fraction in [0.0,0.5,1.0] {label(date.string(from:Date(timeIntervalSince1970:quota.resetsAt-weekSeconds+fraction*weekSeconds)),CGRect(x:plot.minX-8+fraction*plot.width,y:227,width:43,height:18),size:10,color:secondary)}
        label(demoMode ? "데모 데이터 · 실제 계정 기록 아님":chart.note,CGRect(x:15,y:253,width:450,height:18),size:11,color:secondary)
        date.dateFormat="HH:mm:ss"
        label((stale ? "연결 확인 · ":"1분마다 갱신 · ")+date.string(from:Date(timeIntervalSince1970:state.updatedAt)),CGRect(x:15,y:275,width:260,height:16),size:10,color:secondary)
        label("초기화 "+resetText(quota.resetsAt),CGRect(x:350,y:275,width:120,height:16),size:10,color:secondary)
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class WidgetPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
}
final class AppDelegate:NSObject,NSApplicationDelegate {
    let store:UsageStore
    let client=CLIClient()
    var status:NSStatusItem!,panel:NSPanel!,view:WidgetView!,timer:Timer?,dismiss:Timer?
    var anchor=DockAnchor(edge:"top",position:0.75),host:CGRect?,hostNumber:Int?,compact=CGRect.zero,expanded=false,suppressed:Int?
    var lastOrder:Int?,dragging=false
    init(store:UsageStore){self.store=store;super.init();if let data=UserDefaults.standard.data(forKey:"dock"),let saved=try? JSONDecoder().decode(DockAnchor.self,from:data){anchor=saved}}
    func applicationDidFinishLaunching(_ note:Notification){
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"gauge.with.dots.needle.33percent",accessibilityDescription:"ChatGPT Usage Widget")
        if status.button?.image == nil {status.button?.title="Usage"}
        status.button?.toolTip="ChatGPT Usage Widget"
        buildMenu()
        panel=WidgetPanel(contentRect:CGRect(x:0,y:0,width:270,height:20),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.level = .normal;panel.hidesOnDeactivate=false
        panel.isFloatingPanel=false;panel.collectionBehavior=[.fullScreenAuxiliary,.moveToActiveSpace]
        view=WidgetView(store:store);panel.contentView=view
        view.hover={ [weak self] value in self?.hover(value) }
        view.close={ [weak self] in guard let self=self else{return};self.suppressed=self.hostNumber;self.panel.orderOut(nil);self.expanded=false;self.view.expanded=false }
        view.moved={ [weak self] delta in guard let self=self,let host=self.host else{return};let small=self.compact.offsetBy(dx:delta.x,dy:delta.y);self.anchor=WidgetPlacement.infer(host:host,widget:small);if let data=try? JSONEncoder().encode(self.anchor){UserDefaults.standard.set(data,forKey:"dock")};self.position() }
        client.onQuota={ [weak self] quota in self?.store.accept(quota);self?.view.errorMessage=nil;self?.view.needsDisplay=true;self?.view.setAccessibilityValue(String(format:"주간 %.0f%% 사용, %.0f%% 남음",quota.usedPercent,100-quota.usedPercent));self?.status.button?.toolTip=String(format:"주간 %.0f%% 사용",quota.usedPercent) }
        client.onError={ [weak self] message in self?.view.errorMessage=message;self?.view.needsDisplay=true;self?.status.button?.toolTip=message }
        client.start()
        let update=Timer(timeInterval:0.3,repeats:true){[weak self] _ in self?.position()};timer=update;RunLoop.main.add(update,forMode:.common)
        if !UserDefaults.standard.bool(forKey:"welcomed") {UserDefaults.standard.set(true,forKey:"welcomed");let alert=NSAlert();alert.messageText="ChatGPT Usage Widget";alert.informativeText="ChatGPT 또는 Codex 창을 열면 작은 사용량 표시가 붙습니다. 메뉴 막대의 게이지 아이콘에서 로그인과 자동 시작을 관리할 수 있습니다.";alert.addButton(withTitle:"확인");alert.runModal()}
    }
    func buildMenu(){
        let menu=NSMenu()
        func item(_ title:String,_ action:Selector)->NSMenuItem {let value=NSMenuItem(title:title,action:action,keyEquivalent:"");value.target=self;menu.addItem(value);return value}
        _=item("ChatGPT / Codex 열기",#selector(openHost));_=item("위젯 다시 표시",#selector(showWidget));_=item("사용량 새로고침",#selector(refresh));menu.addItem(.separator())
        _=item("ChatGPT 계정 로그인…",#selector(login));_=item("Codex 실행 파일 선택…",#selector(chooseCLI))
        if #available(macOS 13.0,*) {let value=item("로그인 시 시작",#selector(toggleLogin));value.state=SMAppService.mainApp.status == .enabled ? .on:.off}
        menu.addItem(.separator());_=item("종료",#selector(quit));status.menu=menu
    }
    @objc func openHost(){let paths=["/Applications/ChatGPT.app","/Applications/Codex.app",FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/ChatGPT.app").path];if let path=paths.first(where:{FileManager.default.fileExists(atPath:$0)}){NSWorkspace.shared.open(URL(fileURLWithPath:path))}else{NSWorkspace.shared.open(URL(string:"https://chatgpt.com/download/")!)}}
    @objc func showWidget(){suppressed=nil;position()}
    @objc func refresh(){client.refresh()}
    @objc func login(){client.login()}
    @objc func chooseCLI(){let picker=NSOpenPanel();picker.title="Codex 실행 파일 선택";picker.canChooseDirectories=false;picker.canChooseFiles=true;picker.showsHiddenFiles=true;picker.treatsFilePackagesAsDirectories=true;if picker.runModal() == .OK,let url=picker.url{UserDefaults.standard.set(url.path,forKey:"codexPath");client.start()}}
    @objc func toggleLogin(){if #available(macOS 13.0,*){do{if SMAppService.mainApp.status == .enabled{try SMAppService.mainApp.unregister()}else{try SMAppService.mainApp.register()};buildMenu()}catch{let a=NSAlert();a.messageText="자동 시작 설정을 확인해 주세요";a.informativeText=error.localizedDescription;a.runModal();SMAppService.openSystemSettingsLoginItems()}}}
    @objc func quit(){NSApplication.shared.terminate(nil)}
    func applicationWillTerminate(_ note:Notification){timer?.invalidate();client.stop()}
    func hover(_ value:Bool){dismiss?.invalidate();if value{expanded=true;view.expanded=true;position()}else{let t=Timer(timeInterval:0.28,repeats:false){[weak self] _ in guard let self=self else{return};self.expanded=false;self.view.expanded=false;self.position()};dismiss=t;RunLoop.main.add(t,forMode:.common)}}
    func position(){
        guard !view.isDragging else{return}
        guard let values=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] else{panel.orderOut(nil);return}
        let candidates=values.filter{row in guard let pid=row[kCGWindowOwnerPID as String] as? Int32,let app=NSRunningApplication(processIdentifier:pid) else{return false};return ["chatgpt","codex"].contains((app.localizedName ?? "").lowercased()) && (row[kCGWindowLayer as String] as? Int)==0}
        guard let row=candidates.first(where:{(($0[kCGWindowBounds as String] as? [String:Any])?["Width"] as? Double ?? 0)>400}),let bounds=row[kCGWindowBounds as String] as? [String:Any],let cg=CGRect(dictionaryRepresentation:bounds as CFDictionary),let id=row[kCGWindowNumber as String] as? Int else{panel.orderOut(nil);host=nil;hostNumber=nil;suppressed=nil;return}
        // Quartz's main-display top origin becomes AppKit's bottom origin; secondary displays can be negative.
        let top=NSScreen.screens.first?.frame.maxY ?? 0
        let box=CGRect(x:cg.minX,y:top-cg.maxY,width:cg.width,height:cg.height)
        host=box;hostNumber=id
        guard suppressed != id else{panel.orderOut(nil);return}
        compact=WidgetPlacement.dock(host:box,size:CGSize(width:270,height:20),anchor:anchor)
        let screen=NSScreen.screens.first(where:{$0.frame.intersects(compact)}) ?? NSScreen.main
        let work=screen?.visibleFrame ?? box
        compact=WidgetPlacement.fit(compact,in:box.intersection(work))
        let frame=expanded ? WidgetPlacement.hover(host:box,work:work,widget:compact,edge:anchor.edge):compact
        if panel.frame != frame {panel.setFrame(frame,display:true)}
        view.frame=CGRect(origin:.zero,size:frame.size);view.needsDisplay=true
        // Public AppKit ordering at normal level, rather than an always-on-top window.
        if lastOrder != id || !panel.isVisible || NSWorkspace.shared.frontmostApplication?.processIdentifier == (row[kCGWindowOwnerPID as String] as? Int32) {
            panel.order(.above,relativeTo:id);lastOrder=id
        }
    }
}

func renderSmokePreviews(to directory:URL) throws {
    try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    let store=UsageStore(directory:directory.appendingPathComponent("demo-data")),now=Date().timeIntervalSince1970,end=now+weekSeconds/2
    store.samples=(0...10).map{UsageSample(at:now-weekSeconds/2+Double($0)*weekSeconds/20,resetsAt:end,usedPercent:Double($0)*3.5)}
    store.accept(Quota(usedPercent:35,windowDurationMins:10080,resetsAt:end),now:now)
    for expanded in [false,true] {
        let size=expanded ? CGSize(width:480,height:292):CGSize(width:270,height:20)
        let view=WidgetView(store:store);view.expanded=expanded;view.demoMode=true;view.frame=CGRect(origin:.zero,size:size)
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{throw NSError(domain:"Preview",code:1)}
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let png=bitmap.representation(using:.png,properties:[:]) else{throw NSError(domain:"Preview",code:2)}
        try png.write(to:directory.appendingPathComponent(expanded ? "macos-hover.png":"macos-compact.png"))
    }
}

func renderAppIcon(to url:URL) throws {
    let image=NSImage(size:CGSize(width:1024,height:1024))
    image.lockFocus()
    surface.setFill();NSBezierPath(roundedRect:CGRect(x:0,y:0,width:1024,height:1024),xRadius:220,yRadius:220).fill()
    let path=NSBezierPath();path.move(to:CGPoint(x:170,y:320));path.line(to:CGPoint(x:380,y:320));path.line(to:CGPoint(x:380,y:500));path.line(to:CGPoint(x:610,y:500));path.line(to:CGPoint(x:610,y:710));path.line(to:CGPoint(x:840,y:710));path.lineWidth=78;path.lineCapStyle = .round;path.lineJoinStyle = .round;purple.setStroke();path.stroke()
    primary.setFill();NSBezierPath(ovalIn:CGRect(x:790,y:660,width:100,height:100)).fill()
    image.unlockFocus()
    guard let tiff=image.tiffRepresentation,let bitmap=NSBitmapImageRep(data:tiff),let png=bitmap.representation(using:.png,properties:[:]) else{throw NSError(domain:"Icon",code:1)}
    try png.write(to:url)
}

@main struct Main {
    static func main(){
        let args=CommandLine.arguments
        if args.contains("--self-test"){runCoreTests();return}
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        if let index=args.firstIndex(of:"--icon-output"),args.count>index+1{do{try renderAppIcon(to:URL(fileURLWithPath:args[index+1]))}catch{fputs("Icon failed: \(error)\n",stderr);exit(1)};return}
        if let index=args.firstIndex(of:"--smoke-output"),args.count>index+1{do{try renderSmokePreviews(to:URL(fileURLWithPath:args[index+1]));print("macOS previews rendered")}catch{fputs("Preview failed: \(error)\n",stderr);exit(1)};return}
        if NSWorkspace.shared.runningApplications.contains(where:{$0.bundleIdentifier==Bundle.main.bundleIdentifier && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier}){return}
        let directory=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ChatGPTUsageWidget")
        let delegate=AppDelegate(store:UsageStore(directory:directory));app.delegate=delegate;withExtendedLifetime(delegate){app.run()}
    }
}
