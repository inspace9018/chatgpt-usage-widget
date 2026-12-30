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
    var resetNotice: ResetNotice?
    var recentReset: QuotaReset?
    var openEvidence: (() -> Void)?
    private var pressedTopic: Int?
    var evidenceHeight: CGFloat {
        guard expanded, let notice=resetNotice, notice.validUntil > Date() else { return 0 }
        return 88
    }
    var evidenceLink: CGRect { CGRect(x:bounds.width-108,y:39,width:90,height:26) }
    private func drawEvidence(_ notice: ResetNotice) {
        let panel=CGRect(x:15,y:39,width:bounds.width-30,height:82)
        NSColor(calibratedRed:0.19,green:0.16,blue:0.125,alpha:1).setFill()
        NSBezierPath(roundedRect:panel,xRadius:8,yRadius:8).fill()
        let amber=NSColor(calibratedRed:1,green:0.82,blue:0.54,alpha:1)
        label(notice.evidenceSource,CGRect(x:26,y:46,width:panel.width-108,height:17),size:11,color:amber,bold:true)
        label("원문 열기 ↗",CGRect(x:evidenceLink.minX+21,y:46,width:69,height:17),size:11,color:amber,bold:true)
        let style=NSMutableParagraphStyle()
        style.lineBreakMode = .byWordWrapping
        style.maximumLineHeight=16
        (notice.evidenceText as NSString).draw(with:CGRect(x:26,y:65,width:panel.width-22,height:50),
            options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],
            attributes:[.font:NSFont.systemFont(ofSize:12),.foregroundColor:primary,.paragraphStyle:style])
    }
    private func drawReset(_ notice:ResetNotice, right:CGFloat, y:CGFloat) {
        let font = NSFont.systemFont(ofSize:11,weight:.semibold)
        let text = notice.stripTitle as NSString
        let attrs: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:NSColor(calibratedRed:1,green:0.82,blue:0.54,alpha:1)]
        let size = text.size(withAttributes:attrs)
        let width = ceil(size.width)+14
        let rect = CGRect(x:right-width,y:y,width:width,height:18)
        NSColor(calibratedRed:0.25,green:0.18,blue:0.08,alpha:1).setFill()
        NSBezierPath(roundedRect:rect,xRadius:7,yRadius:7).fill()
        text.draw(at:CGPoint(x:rect.minX+7,y:floor(rect.midY-size.height/2)),withAttributes:attrs)
    }
    var expanded=false,demoMode=false,errorMessage:String?,hover:((Bool)->Void)?,close:(()->Void)?,moved:((CGPoint)->Void)?
    var compactWidth=270.0
    var interactionBegan:(()->Void)?,resized:((CGPoint,Bool,Bool)->Void)?,interactionEnded:((Bool)->Void)?,widthChanged:((Double)->Void)?
    private var tracking:NSTrackingArea?
    private var dragPoint:CGPoint?,dragOrigin:CGPoint?
    private var resizing=false,wholeResize=false,leftResize=false
    var isDragging=false
    override var isFlipped:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    init(store:UsageStore){self.store=store;super.init(frame:CGRect(x:0,y:0,width:270,height:20));setAccessibilityElement(true);setAccessibilityRole(.button);setAccessibilityLabel("주간 사용량. 드래그로 이동, 양쪽 끝 또는 Control+스크롤로 막대 길이 조절. 최소 240 곱하기 20 픽셀")}
    required init?(coder:NSCoder){fatalError("Not implemented")}
    override func updateTrackingAreas(){super.updateTrackingAreas();if let tracking=tracking{removeTrackingArea(tracking)};let area=NSTrackingArea(rect:bounds,options:[.mouseEnteredAndExited,.mouseMoved,.activeAlways,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(area);tracking=area}
    override func mouseEntered(with event:NSEvent){if expanded{hover?(true)}else{mouseMoved(with:event)}}
    override func mouseMoved(with event:NSEvent){guard !expanded,!isDragging else{return};let p=convert(event.locationInWindow,from:nil);hover?(p.x>=12 && p.x<=bounds.width-12)}
    override func mouseExited(with event:NSEvent){hover?(false)}
    override func resetCursorRects(){addCursorRect(bounds,cursor:.openHand);if expanded{if evidenceHeight>0 {addCursorRect(evidenceLink,cursor:.pointingHand)};addCursorRect(CGRect(x:bounds.width-22,y:bounds.height-22,width:22,height:22),cursor:.crosshair)}else{addCursorRect(CGRect(x:0,y:0,width:12,height:bounds.height),cursor:.resizeLeftRight);addCursorRect(CGRect(x:bounds.width-12,y:0,width:12,height:bounds.height),cursor:.resizeLeftRight)}}
    override func scrollWheel(with event:NSEvent){if event.modifierFlags.contains(.control){if abs(event.scrollingDeltaY)>0.1{widthChanged?(event.scrollingDeltaY>0 ? 20:-20)}}else{super.scrollWheel(with:event)}}
    override func keyDown(with event:NSEvent){if event.keyCode==53{hover?(false)}else if event.keyCode==36 || event.keyCode==49{hover?(!expanded)}else{super.keyDown(with:event)}}
    override func mouseDown(with event:NSEvent){
        let p=convert(event.locationInWindow,from:nil)
        pressedTopic=nil
        if evidenceHeight>0 && evidenceLink.contains(p) { pressedTopic=resetNotice?.topic; return }
        if expanded && p.x>bounds.width-38 && p.y<38 {close?();return}
        window?.makeFirstResponder(self)
        dragPoint=NSEvent.mouseLocation;dragOrigin=window?.frame.origin;isDragging=true
        wholeResize=expanded;leftResize = !expanded && p.x<12;resizing=expanded ? (p.x>bounds.width-22 && p.y>bounds.height-22):(leftResize || p.x>bounds.width-12)
        interactionBegan?()
    }
    override func mouseDragged(with event:NSEvent){guard let start=dragPoint,let origin=dragOrigin else{return};let p=NSEvent.mouseLocation;if resizing{resized?(CGPoint(x:p.x-start.x,y:p.y-start.y),wholeResize,leftResize)}else{window?.setFrameOrigin(CGPoint(x:origin.x+p.x-start.x,y:origin.y+p.y-start.y))}}
    override func mouseUp(with event:NSEvent){
        if let topic=pressedTopic {
            pressedTopic=nil
            if topic==resetNotice?.topic && evidenceHeight>0 && evidenceLink.contains(convert(event.locationInWindow,from:nil)) { openEvidence?() }
            return
        }
        guard isDragging else {return}
        isDragging=false
        if !resizing,let start=dragPoint{let now=NSEvent.mouseLocation;moved?(CGPoint(x:now.x-start.x,y:now.y-start.y))}
        dragPoint=nil;dragOrigin=nil;interactionEnded?(resizing)
    }
    override func draw(_ dirtyRect:NSRect){
        NSColor.clear.setFill();bounds.fill(using:.copy)
        let now=Date().timeIntervalSince1970,stored=store.stored
        let stale=errorMessage != nil || (stored.map{now-$0.updatedAt>150} ?? true)
        let active = resetNotice.flatMap { $0.validUntil.timeIntervalSince1970 > now ? $0 : nil }
        guard expanded else {
            NSGraphicsContext.saveGraphicsState()
            let track=max(40,bounds.width-166)
            NSColor(calibratedWhite:0.25,alpha:1).setFill();NSBezierPath(roundedRect:CGRect(x:0,y:8,width:track,height:4),xRadius:2,yRadius:2).fill()
            if let quota=stored?.quota {
                (stale ? NSColor.systemOrange:purple).setFill();NSBezierPath(roundedRect:CGRect(x:0,y:8,width:track*quota.usedPercent/100,height:4),xRadius:2,yRadius:2).fill()
                let recommended=bounded(1-(quota.resetsAt-now)/weekSeconds)
                line([CGPoint(x:bounded(track*recommended,1,track-1),y:5),CGPoint(x:bounded(track*recommended,1,track-1),y:15)],color:primary,width:1.5)
            }
            if let notice = active {
                drawReset(notice,right:bounds.width-7,y:1)
            } else {
                let text = stored.map { (stale ? "연결 확인 · ":"")+countdown($0.quota.resetsAt) } ?? "사용량 연결 중"
                label(text,CGRect(x:track+14,y:2,width:145,height:17),size:11)
            }
            NSGraphicsContext.restoreGraphicsState()
            return
        }
        NSGraphicsContext.saveGraphicsState()
        let w=bounds.width
        var h=bounds.height
        surface.setFill();NSBezierPath(roundedRect:CGRect(x:0.5,y:0.5,width:w-1,height:h-1),xRadius:12,yRadius:12).fill()
        NSColor(calibratedWhite:0.24,alpha:1).setStroke();NSBezierPath(roundedRect:CGRect(x:0.5,y:0.5,width:w-1,height:h-1),xRadius:12,yRadius:12).stroke()
        line([CGPoint(x:w-15,y:h-7),CGPoint(x:w-7,y:h-15)],color:secondary);line([CGPoint(x:w-10,y:h-7),CGPoint(x:w-7,y:h-10)],color:secondary)
        if let notice = active { drawReset(notice,right:w-45,y:10) }
        else if let event=recentReset {
            label("최근 리셋 "+event.title,CGRect(x:w-245,y:14,width:205,height:18),size:11,color:secondary)
        }
        label("주간 사용 흐름",CGRect(x:15,y:14,width:300,height:20),color:secondary)
        line([CGPoint(x:w-29,y:15),CGPoint(x:w-20,y:24)],color:secondary);line([CGPoint(x:w-20,y:15),CGPoint(x:w-29,y:24)],color:secondary)
        if let notice=active {
            drawEvidence(notice)
            let offset=evidenceHeight
            h-=offset
            NSGraphicsContext.current?.cgContext.translateBy(x:0,y:offset)
        }
        guard let state=stored else {
            label(errorMessage ?? "사용량을 연결하고 있습니다.",CGRect(x:15,y:75,width:w-30,height:70),color:secondary)
            label("메뉴 막대에서 로그인 또는 실행 파일 선택",CGRect(x:15,y:h-52,width:w-30,height:30),size:11,color:secondary)
            NSGraphicsContext.restoreGraphicsState();return
        }
        let quota=state.quota,chart=chartModel(samples:store.samples,quota:quota,now:state.updatedAt)
        label(String(format:"%.0f%%",quota.usedPercent),CGRect(x:15,y:42,width:86,height:35),size:25,bold:true)
        label(String(format:"사용 · %.0f%% 남음",100-quota.usedPercent),CGRect(x:93,y:54,width:160,height:20),color:secondary)
        let delta=quota.usedPercent-chart.baselineNow
        label(stale ? "마지막 조회 기준 · 재연결 중":String(format:"기준보다 %.1f%%p %@ 사용",abs(delta),delta>0 ? "더":"덜"),CGRect(x:w-186,y:54,width:173,height:20),size:11,color:secondary)
        line([CGPoint(x:15,y:86),CGPoint(x:29,y:86)],color:purple,width:2);label("현재 사용량",CGRect(x:35,y:79,width:94,height:20),size:11,color:secondary)
        line([CGPoint(x:125,y:86),CGPoint(x:139,y:86)],color:secondary);label(chart.label,CGRect(x:145,y:79,width:130,height:20),size:11,color:secondary)
        let plot=CGRect(x:49,y:113,width:max(100,w-84),height:max(20,h-192))
        for value in [0.0,50,100] {let y=plot.maxY-plot.height*value/100;line([CGPoint(x:plot.minX,y:y),CGPoint(x:plot.maxX,y:y)],color:NSColor(calibratedWhite:0.22,alpha:1));label(String(format:"%.0f%%",value),CGRect(x:15,y:y-7,width:32,height:16),size:10,color:secondary)}
        label("주간 한도",CGRect(x:15,y:97,width:70,height:16),size:9,color:secondary)
        func drawSteps(_ values:[ChartPoint],_ color:NSColor,_ width:CGFloat) {
            var points:[CGPoint]=[];var last:CGFloat?
            for row in values {let x=plot.minX+plot.width*row.progress,y=plot.maxY-plot.height*row.used/100;if let last=last{points.append(CGPoint(x:x,y:last))};points.append(CGPoint(x:x,y:y));last=y}
            line(points,color:color,width:width)
        }
        drawSteps(chart.baseline,secondary,1.3);drawSteps(chart.actual,purple,2)
        let progress=bounded((state.updatedAt-quota.resetsAt+weekSeconds)/weekSeconds),x=plot.minX+plot.width*progress,y=plot.maxY-plot.height*quota.usedPercent/100
        line([CGPoint(x:x,y:106),CGPoint(x:x,y:plot.maxY)],color:NSColor(calibratedWhite:0.4,alpha:1),dashed:true)
        purple.setFill();NSBezierPath(ovalIn:CGRect(x:x-3,y:y-3,width:6,height:6)).fill()
        label(stale ? "마지막 조회":"현재",CGRect(x:min(x-10,w-80),y:95,width:65,height:16),size:10)
        label(String(format:"%.0f%%",quota.usedPercent),CGRect(x:min(x+7,w-72),y:y-18,width:44,height:18),size:11,color:purple)
        let date=DateFormatter();date.dateFormat="M/d"
        for fraction in [0.0,0.5,1.0] {label(date.string(from:Date(timeIntervalSince1970:quota.resetsAt-weekSeconds+fraction*weekSeconds)),CGRect(x:min(plot.minX-8+fraction*plot.width,w-44),y:plot.maxY+14,width:43,height:18),size:10,color:secondary)}
        label(demoMode ? "데모 데이터 · 실제 계정 기록 아님":chart.note,CGRect(x:15,y:h-39,width:w-30,height:18),size:11,color:secondary)
        date.dateFormat="HH:mm:ss"
        label((stale ? "연결 확인 · ":"1분마다 갱신 · ")+date.string(from:Date(timeIntervalSince1970:state.updatedAt)),CGRect(x:15,y:h-17,width:w-160,height:16),size:10,color:secondary)
        label("주간 초기화 "+resetText(quota.resetsAt),CGRect(x:w-146,y:h-17,width:136,height:16),size:10,color:secondary)
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class WidgetPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
}
final class AppDelegate:NSObject,NSApplicationDelegate,NSMenuDelegate {
    let store:UsageStore
    let client=CLIClient()
    @MainActor lazy var alerts=ResetAlerts()
    var status:NSStatusItem!,panel:NSPanel!,view:WidgetView!,timer:Timer?,dismiss:Timer?
    var anchor=DockAnchor(edge:"top",position:0.75),host:CGRect?,hostNumber:Int?,compact=CGRect.zero,expanded=false,suppressed:Int?
    var lastOrder:Int?,dragging=false
    var layout=WidgetLayout(),resizeLayout=WidgetLayout(),resizeFrame=CGRect.zero,resizeCompact=CGRect.zero,menuOpen=false
    var hoverPoint:CGPoint?
    var expandedAnchor:CGPoint?
    init(store:UsageStore){self.store=store;super.init();if let data=UserDefaults.standard.data(forKey:"dock"),let saved=try? JSONDecoder().decode(DockAnchor.self,from:data){anchor=saved};if let data=UserDefaults.standard.data(forKey:"layout"),let saved=try? JSONDecoder().decode(WidgetLayout.self,from:data){layout=saved};layout.validate()}
    func applicationDidFinishLaunching(_ note:Notification){
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"gauge.with.dots.needle.33percent",accessibilityDescription:"ChatGPT Usage Widget")
        if status.button?.image == nil {status.button?.title="Usage"}
        status.button?.toolTip="ChatGPT Usage Widget"
        alerts.badgeChanged={ [weak self] unread in
            self?.view?.resetNotice = self?.alerts.activeNotice
            self?.view?.recentReset = self?.alerts.recentReset
            self?.view?.needsDisplay = true
            let symbol = unread ? "bell.badge.fill" : "gauge.with.dots.needle.33percent"
            self?.status.button?.image=NSImage(systemSymbolName:symbol,accessibilityDescription:unread ? "새 Codex 리셋 예고":"ChatGPT Usage Widget")
        }
        buildMenu()
        panel=WidgetPanel(contentRect:CGRect(x:0,y:0,width:270,height:20),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque=false;panel.backgroundColor = .clear;panel.hasShadow=false;panel.level = .normal;panel.hidesOnDeactivate=false
        panel.isFloatingPanel=false;panel.collectionBehavior=[.fullScreenAuxiliary,.moveToActiveSpace]
        panel.acceptsMouseMovedEvents=true;panel.contentMinSize=CGSize(width:240,height:20)
        view=WidgetView(store:store);panel.contentView=view
        view.openEvidence={ [weak self] in self?.alerts.openPost() }
        view.hover={ [weak self] value in self?.hover(value) }
        view.close={ [weak self] in guard let self=self else{return};self.suppressed=self.hostNumber;self.panel.orderOut(nil);self.expanded=false;self.view.expanded=false }
        view.moved={ [weak self] delta in guard let self=self,let host=self.host else{return};self.hoverPoint=nil;if self.expanded{let work=self.panel.screen?.visibleFrame ?? host;self.expandedAnchor=WidgetPlacement.relative(host:host.intersection(work),widget:self.panel.frame,gap:0)}else{self.expandedAnchor=nil};let small=self.compact.offsetBy(dx:delta.x,dy:delta.y);let p=WidgetPlacement.relative(host:host,widget:small);self.layout.free=true;self.layout.relativeX=p.x;self.layout.relativeY=p.y;self.saveLayout();self.position() }
        view.interactionBegan={ [weak self] in guard let self=self else{return};self.dismiss?.invalidate();self.resizeLayout=self.layout;self.resizeFrame=self.panel.frame;self.resizeCompact=self.compact }
        view.resized={ [weak self] delta,whole,left in self?.resize(delta,whole:whole,left:left) }
        view.interactionEnded={ [weak self] resized in guard let self=self else{return};if resized && self.expanded,let host=self.host{let work=self.panel.screen?.visibleFrame ?? host;self.expandedAnchor=WidgetPlacement.relative(host:host.intersection(work),widget:self.panel.frame,gap:0);self.hoverPoint=nil};self.saveLayout();self.position();if !self.panel.frame.contains(NSEvent.mouseLocation){self.hover(false)} }
        view.widthChanged={ [weak self] delta in guard let self=self else{return};self.setWidth(self.layout.compactWidth+delta) }
        alerts.start(samples:store.samples)
        view.menu=layoutMenu()
        view.menu?.addItem(.separator());view.menu?.addItem(alerts.menuItem())
        view.menu?.addItem(alerts.historyItem())
        saveLayout()
        client.onQuota={ [weak self] quota in
            guard let self=self else {return}
            self.store.accept(quota)
            self.alerts.observe(self.store.samples,current:self.store.stored)
            self.view.errorMessage=nil;self.view.needsDisplay=true
            self.view.setAccessibilityValue(String(format:"주간 %.0f%% 사용, %.0f%% 남음",quota.usedPercent,100-quota.usedPercent))
            self.status.button?.toolTip=String(format:"주간 %.0f%% 사용",quota.usedPercent)
        }
        client.onError={ [weak self] message in self?.view.errorMessage=message;self?.view.needsDisplay=true;self?.status.button?.toolTip=message }
        client.start()
        let update=Timer(timeInterval:0.3,repeats:true){[weak self] _ in self?.position()};timer=update;RunLoop.main.add(update,forMode:.common)
        if !UserDefaults.standard.bool(forKey:"welcomed") {UserDefaults.standard.set(true,forKey:"welcomed");let alert=NSAlert();alert.messageText="ChatGPT Usage Widget";alert.informativeText="ChatGPT 또는 Codex 창을 열면 작은 사용량 표시가 붙습니다. 메뉴 막대의 게이지 아이콘에서 로그인과 자동 시작을 관리할 수 있습니다.";alert.addButton(withTitle:"확인");alert.runModal()}
    }
    @MainActor func buildMenu(){
        let menu=NSMenu()
        func item(_ title:String,_ action:Selector)->NSMenuItem {let value=NSMenuItem(title:title,action:action,keyEquivalent:"");value.target=self;menu.addItem(value);return value}
        _=item("ChatGPT / Codex 열기",#selector(openHost));_=item("위젯 다시 표시",#selector(showWidget));_=item("사용량 새로고침",#selector(refresh));menu.addItem(.separator())
        menu.addItem(alerts.menuItem())
        menu.addItem(alerts.historyItem())
        let layoutItem=NSMenuItem(title:"크기와 위치",action:nil,keyEquivalent:"");layoutItem.submenu=layoutMenu();menu.addItem(layoutItem)
        _=item("ChatGPT 계정 로그인…",#selector(login));_=item("Codex 실행 파일 선택…",#selector(chooseCLI))
        if #available(macOS 13.0,*) {let value=item("로그인 시 시작",#selector(toggleLogin));value.state=SMAppService.mainApp.status == .enabled ? .on:.off}
        menu.addItem(.separator());_=item("종료",#selector(quit));status.menu=menu
    }
    @objc func openHost(){let paths=["/Applications/ChatGPT.app","/Applications/Codex.app",FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/ChatGPT.app").path];if let path=paths.first(where:{FileManager.default.fileExists(atPath:$0)}){NSWorkspace.shared.open(URL(fileURLWithPath:path))}else{NSWorkspace.shared.open(URL(string:"https://chatgpt.com/download/")!)}}
    @objc func showWidget(){suppressed=nil;position()}
    @objc func refresh(){client.refresh()}
    @objc func login(){client.login()}
    @objc func chooseCLI(){let picker=NSOpenPanel();picker.title="Codex 실행 파일 선택";picker.canChooseDirectories=false;picker.canChooseFiles=true;picker.showsHiddenFiles=true;picker.treatsFilePackagesAsDirectories=true;if picker.runModal() == .OK,let url=picker.url{UserDefaults.standard.set(url.path,forKey:"codexPath");client.start()}}
    @MainActor @objc func toggleLogin(){if #available(macOS 13.0,*){do{if SMAppService.mainApp.status == .enabled{try SMAppService.mainApp.unregister()}else{try SMAppService.mainApp.register()};buildMenu()}catch{let a=NSAlert();a.messageText="자동 시작 설정을 확인해 주세요";a.informativeText=error.localizedDescription;a.runModal();SMAppService.openSystemSettingsLoginItems()}}}
    @objc func quit(){NSApplication.shared.terminate(nil)}
    func applicationWillTerminate(_ note:Notification){timer?.invalidate();client.stop()}
    func saveLayout(){layout.validate();if let data=try? JSONEncoder().encode(layout){UserDefaults.standard.set(data,forKey:"layout")};if let data=try? JSONEncoder().encode(anchor){UserDefaults.standard.set(data,forKey:"dock")}}
    func layoutMenu() -> NSMenu {
        let menu=NSMenu();menu.delegate=self
        for (width,title) in [(240,"최소 크기 (240 × 20)"),(270,"기본 (270px)"),(360,"넓게 (360px)"),(480,"480px"),(640,"최대 (640px)")]{let item=NSMenuItem(title:title,action:#selector(selectWidth(_:)),keyEquivalent:"");item.tag=width;item.target=self;menu.addItem(item)}
        menu.addItem(.separator())
        for (index,title) in ["왼쪽에 붙이기","오른쪽에 붙이기","위에 붙이기","아래에 붙이기"].enumerated(){let item=NSMenuItem(title:title,action:#selector(selectEdge(_:)),keyEquivalent:"");item.tag=index;item.target=self;menu.addItem(item)}
        menu.addItem(.separator());let reset=NSMenuItem(title:"크기와 위치 초기화",action:#selector(resetLayout),keyEquivalent:"");reset.target=self;menu.addItem(reset);return menu
    }
    func menuWillOpen(_ menu:NSMenu){menuOpen=true;dismiss?.invalidate()}
    func menuDidClose(_ menu:NSMenu){menuOpen=false;hover(false)}
    func setWidth(_ value:Double,preset:Bool=false){let next=bounded(value,240,640);layout.expandedWidth=preset ? (next==240 ? 420:next+210):layout.expandedWidth+next-layout.compactWidth;layout.compactWidth=next;if preset{layout.expandedHeight=292;expandedAnchor=nil};layout.validate();saveLayout();position()}
    @objc func selectWidth(_ item:NSMenuItem){setWidth(Double(item.tag),preset:true)}
    @objc func selectEdge(_ item:NSMenuItem){layout.free=false;anchor=DockAnchor(edge:["left","right","top","bottom"][item.tag],position:0.5);saveLayout();position()}
    @objc func resetLayout(){layout=WidgetLayout();expandedAnchor=nil;anchor=DockAnchor(edge:"top",position:0.9);saveLayout();position()}
    func resize(_ delta:CGPoint,whole:Bool,left:Bool=false){
        if whole {layout.expandedWidth=resizeFrame.width+delta.x;layout.expandedHeight=resizeFrame.height-view.evidenceHeight-delta.y;layout.compactWidth=resizeLayout.compactWidth+delta.x}else{layout.compactWidth=resizeLayout.compactWidth+(left ? -delta.x:delta.x)}
        layout.validate()
        let size=expanded ? CGSize(width:layout.expandedWidth,height:layout.expandedHeight+view.evidenceHeight):CGSize(width:layout.compactWidth,height:20)
        var frame=CGRect(x:left && !whole ? resizeFrame.maxX-size.width:resizeFrame.minX,y:resizeFrame.maxY-size.height,width:size.width,height:size.height)
        if let host=host{frame=WidgetPlacement.fit(frame,in:host)}
        panel.setFrame(frame,display:true)
        view.compactWidth=layout.compactWidth;view.needsDisplay=true
        if let host=host{let small=whole ? CGRect(x:resizeCompact.minX,y:resizeCompact.maxY-20,width:layout.compactWidth,height:20):frame;let p=WidgetPlacement.relative(host:host,widget:small);layout.free=true;layout.relativeX=p.x;layout.relativeY=p.y}
    }
    func hover(_ value:Bool){dismiss?.invalidate();guard !view.isDragging,!menuOpen else{return};let t=Timer(timeInterval:value ? 0.18:0.28,repeats:false){[weak self] _ in guard let self=self,!self.view.isDragging,!self.menuOpen else{return};if value && !self.expanded{self.hoverPoint=NSEvent.mouseLocation;self.expandedAnchor=nil};if !value{self.hoverPoint=nil;self.expandedAnchor=nil};self.expanded=value;self.view.expanded=value;self.position()};dismiss=t;RunLoop.main.add(t,forMode:.common)}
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
        let size=CGSize(width:min(box.width,layout.compactWidth),height:min(box.height,20))
        compact=layout.free ? WidgetPlacement.free(host:box,size:size,x:layout.relativeX,y:layout.relativeY):WidgetPlacement.dock(host:box,size:size,anchor:anchor)
        if layout.free{anchor=WidgetPlacement.infer(host:box,widget:compact)}
        let screen=NSScreen.screens.first(where:{$0.frame.intersects(compact)}) ?? NSScreen.main
        let work=screen?.visibleFrame ?? box
        compact=WidgetPlacement.fit(compact,in:box.intersection(work))
        var frame=expanded ? WidgetPlacement.hover(host:box,work:work,widget:compact,edge:anchor.edge,size:CGSize(width:layout.expandedWidth,height:layout.expandedHeight+view.evidenceHeight),pointer:hoverPoint):compact
        if expanded,let point=expandedAnchor{frame=WidgetPlacement.free(host:box.intersection(work),size:frame.size,x:point.x,y:point.y,gap:0)}
        panel.contentMinSize=CGSize(width:min(expanded ? 420:240,box.width),height:min(expanded ? 292:20,box.height))
        if panel.frame != frame {panel.setFrame(frame,display:true)}
        view.compactWidth=layout.compactWidth;view.frame=CGRect(origin:.zero,size:frame.size);view.needsDisplay=true;panel.invalidateCursorRects(for:view)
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
    let cases:[(String,Bool,CGSize)]=[("macos-reset",false,CGSize(width:240,height:20)),("macos-reset-hover",true,CGSize(width:420,height:292)),("macos-compact",false,CGSize(width:270,height:20)),("macos-hover",true,CGSize(width:480,height:292)),("macos-minimum",false,CGSize(width:240,height:20)),("macos-wide",false,CGSize(width:640,height:20)),("macos-hover-minimum",true,CGSize(width:420,height:292)),("macos-hover-wide",true,CGSize(width:720,height:438))]
    for (name,expanded,size) in cases {
        let view=WidgetView(store:store);view.expanded=expanded;view.demoMode=true;view.frame=CGRect(origin:.zero,size:size)
        if name.hasPrefix("macos-reset") {
            view.resetNotice = ResetNotice(topic:1,published:Date(),quote:"한국 12/31 23:59까지 · Demo",banked:false,fromX:true)
            view.frame.size.height += view.evidenceHeight
        }
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{throw NSError(domain:"Preview",code:1)}
        view.cacheDisplay(in:view.bounds,to:bitmap)
        guard let png=bitmap.representation(using:.png,properties:[:]) else{throw NSError(domain:"Preview",code:2)}
        try png.write(to:directory.appendingPathComponent(name+".png"))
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
        if args.contains("--register-login") || args.contains("--login-status") {
            guard #available(macOS 13.0,*) else { fputs("Login items require macOS 13 or later.\n",stderr);exit(1) }
            let service=SMAppService.mainApp
            if args.contains("--register-login") && (service.status == .notRegistered || service.status == .notFound) {
                do {try service.register()} catch {fputs("Login registration failed: \(error.localizedDescription)\n",stderr);exit(1)}
            }
            switch service.status {
            case .enabled: print("enabled")
            case .requiresApproval: print("requiresApproval")
            case .notRegistered: print("notRegistered")
            case .notFound: print("notFound")
            @unknown default: print("unknown")
            }
            return
        }
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        if let index=args.firstIndex(of:"--icon-output"),args.count>index+1{do{try renderAppIcon(to:URL(fileURLWithPath:args[index+1]))}catch{fputs("Icon failed: \(error)\n",stderr);exit(1)};return}
        if let index=args.firstIndex(of:"--smoke-output"),args.count>index+1{do{try renderSmokePreviews(to:URL(fileURLWithPath:args[index+1]));print("macOS previews rendered")}catch{fputs("Preview failed: \(error)\n",stderr);exit(1)};return}
        if NSWorkspace.shared.runningApplications.contains(where:{$0.bundleIdentifier==Bundle.main.bundleIdentifier && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier}){return}
        let directory=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ChatGPTUsageWidget")
        let delegate=AppDelegate(store:UsageStore(directory:directory));app.delegate=delegate;withExtendedLifetime(delegate){app.run()}
    }
}
