import AppKit
import JavaScriptCore

@MainActor final class ResetAlerts: NSObject, NSMenuDelegate {
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init()
    }
    private let client = ResetFeedClient()
    private var timer: Timer?
    private var scanning: Task<Void, Never>?
    private var inbox = ResetInbox()
    var recentReset: QuotaReset? { inbox.history?.first }
    private lazy var detector: JSContext? = {
        guard let url=Bundle.main.url(forResource:"reset-x",withExtension:"js"),
              let script=try? String(contentsOf:url,encoding:.utf8), let js=JSContext() else { return nil }
        js.evaluateScript(script)
        js.evaluateScript("function detectQuota(json){return JSON.stringify(quotaResets(JSON.parse(json)))}")
        return js
    }()
    private var banner: NSPanel?
    private var dismissal: Timer?
    private var message = "첫 확인 대기 중"
    private var sourceStatus = "X · @thsottiaux 및 OpenAI 커뮤니티"
    private var errors = [String]()
    private var enabled: Bool { !defaults.bool(forKey: "resetAlertsOff") }
    var activeNotice: ResetNotice? {
        guard enabled, let notice = inbox.latest, Date() < notice.validUntil else { return nil }
        return notice
    }
    var badgeChanged: ((Bool) -> Void)?

    func start(samples: [UsageSample] = []) {
        if let data = defaults.data(forKey: "resetInbox"),
           let restored = try? JSONDecoder().decode(ResetInbox.self, from: data) { inbox = restored }
        observe(samples)
        _ = inbox.receive([], now: Date())
        persist()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake(_:)),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        schedule()
    }

    func observe(_ samples:[UsageSample], current:StoredUsage? = nil) {
        var rows=samples
        if let state=current, state.updatedAt > (rows.last?.at ?? 0) {
            rows.append(UsageSample(at:state.updatedAt,resetsAt:state.quota.resetsAt,usedPercent:state.quota.usedPercent))
        }
        guard !rows.isEmpty, let data=try? JSONEncoder().encode(rows),
              let result=detector?.objectForKeyedSubscript("detectQuota")?.call(withArguments:[String(decoding:data,as:UTF8.self)])?.toString(),
              let events=try? JSONDecoder().decode([QuotaReset].self,from:Data(result.utf8)) else { return }
        let old=inbox.history, topic=inbox.latest?.topic
        inbox.record(events,now:Date())
        if topic != inbox.latest?.topic {
            closeBanner()
            if let topic=topic, let item=inbox.notices?.first(where:{$0.topic==topic}), inbox.applied(item) {
                message="리셋 적용 확인 · 5분 간격"
                defaults.set(message,forKey:"resetScanStatus")
            }
        }
        if old != inbox.history || topic != inbox.latest?.topic { persist() }
    }

    @objc private func wake(_ note: Notification) { check() }

    private func schedule() {
        timer?.invalidate()
        scanning?.cancel()
        scanning = nil
        if enabled {
            check()
            timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.check() }
            }
        } else {
            closeBanner()
            inbox.unread = false
            persist()
        }
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(inbox), forKey: "resetInbox")
        badgeChanged?(enabled && inbox.unread)
    }

    @objc private func check() {
        guard enabled, scanning == nil else { return }
        scanning = Task { [weak self, client] in
            let result = await client.scan()
            guard let self = self, !Task.isCancelled, self.enabled else { return }
            self.scanning = nil
            self.accept(result)
        }
    }

    func accept(_ report: FeedReport) {
        let now = Date()
        let oldTopic=inbox.latest?.topic
        let fresh = inbox.receive(report.notices, now: now)
        if oldTopic != inbox.latest?.topic { closeBanner() }
        errors = report.errors
        let status = activeNotice != nil ? "예고 확인" : (report.notices.contains(where:inbox.applied) ? "리셋 적용 확인" : "새 예고 없음")
        let summary = errors.isEmpty ? status :
            (report.feedsOK + report.x.indexes == 0 ? "연결 실패" : "일부 확인 실패")
        message = "\(resetText(now.timeIntervalSince1970)) · \(summary) · 5분 간격"
        sourceStatus = "X \(report.x.indexes)/2 · 원문 \(report.x.verified)건 · 커뮤니티 \(report.feedsOK)/3"
        defaults.set(sourceStatus, forKey:"resetSourceStatus")
        defaults.set(message, forKey: "resetScanStatus")
        persist()
        if let item = fresh { showBanner(item) }
    }

    @objc private func toggle() {
        defaults.set(enabled, forKey: "resetAlertsOff")
        schedule()
    }

    func menuItem() -> NSMenuItem {
        let root = NSMenuItem(title: "비정기 리셋 알림", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        menu.delegate = self
        root.submenu = menu
        menuNeedsUpdate(menu)
        return root
    }

    func historyItem() -> NSMenuItem {
        let item=NSMenuItem(title:"리셋 히스토리",action:nil,keyEquivalent:"")
        let menu=NSMenu()
        menu.identifier=NSUserInterfaceItemIdentifier("resetHistory")
        menu.delegate=self
        item.submenu=menu
        menuNeedsUpdate(menu)
        return item
    }
    @objc private func openHistoryPost(_ sender:NSMenuItem) {
        if let url=sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }
    private func populateHistory(_ menu:NSMenu) {
        func row(_ title:String, _ notice:ResetNotice?=nil) {
            let item=NSMenuItem(title:title+(notice == nil ? "" : " ↗"),action:notice == nil ? nil : #selector(openHistoryPost(_:)),keyEquivalent:"")
            item.target=self
            if let notice=notice {
                item.representedObject=notice.link
                item.toolTip=notice.evidenceSource+"\n"+notice.evidenceText
            }
            menu.addItem(item)
        }
        let notices=inbox.notices ?? []
        if let notice=activeNotice { row("예정 · "+notice.stripTitle,notice);menu.addItem(.separator()) }
        row("비정기 리셋 · 사용량 관측 시각 (KST)")
        let events=inbox.history ?? []
        if events.isEmpty { row("확인된 리셋 없음") }
        for event in events {
            let source=notices.first(where:{$0.matches(event)})
            row(event.title+(source.map{" · 예고 "+resetText($0.published.timeIntervalSince1970)} ?? ""),source)
        }
        let expired=notices.filter{!inbox.applied($0) && $0.validUntil<=Date()}.prefix(5)
        if !expired.isEmpty {
            menu.addItem(.separator())
            row("적용 미확인 · 예고 게시 시각")
            for item in expired { row(resetText(item.published.timeIntervalSince1970)+" · "+item.stripTitle,item) }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu.identifier?.rawValue == "resetHistory" { populateHistory(menu);return }
        @discardableResult func add(_ title: String, _ action: Selector? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            return item
        }
        add("사전 예고 알림 받기", #selector(toggle)).state = enabled ? .on : .off
        if enabled {
            add(sourceStatus)
            add(scanning != nil ? "공지 확인 중…" : message).toolTip = errors.joined(separator: ", ")
            if let notice = activeNotice {
                menu.addItem(.separator())
                add("\(inbox.unread ? "● " : "")\(notice.heading) ↗", #selector(openPost)).toolTip = notice.quote
                add("\(notice.source) · \(resetText(notice.published.timeIntervalSince1970))")
                if notice.fromX == true { add(String(notice.quote.prefix(44)), #selector(openPost)).toolTip = notice.quote }
                if inbox.unread { add("읽음으로 표시", #selector(markRead)) }
            }
            menu.addItem(.separator())
            if scanning == nil { add("지금 확인", #selector(check)) }
            add("테스트 알림 보기", #selector(testBanner))
        }
    }

    @objc func openPost() {
        if let url = activeNotice?.link, NSWorkspace.shared.open(url) { markRead() }
    }
    @objc private func markRead() {
        inbox.unread = false
        persist()
        closeBanner()
    }
    @objc func testBanner() { showBanner(nil) }
    @objc func closeBanner() {
        dismissal?.invalidate()
        banner?.orderOut(nil)
        banner = nil
    }

    // Nonactivating so even a full-screen editor retains keyboard focus.
    private func showBanner(_ notice: ResetNotice?) {
        closeBanner()
        guard let area = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame else { return }
        let frame = CGRect(x: area.maxX-392, y: area.maxY-174, width: 376, height: 158)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let card = NSVisualEffectView(frame: CGRect(origin: .zero, size: frame.size))
        card.material = .popover
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 18
        card.layer?.masksToBounds = true
        panel.contentView = card
        func label(_ text: String, y: CGFloat, height: CGFloat, size: CGFloat, bold: Bool = false) {
            let field = NSTextField(wrappingLabelWithString: text)
            field.frame = CGRect(x: 18, y: y, width: 340, height: height)
            field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            field.textColor = bold ? .labelColor : .secondaryLabelColor
            field.maximumNumberOfLines = bold ? 1 : 3
            field.lineBreakMode = bold ? .byTruncatingTail : .byWordWrapping
            field.toolTip = text
            card.addSubview(field)
        }
        label(notice?.heading ?? "테스트 · Codex 비정기 리셋 알림", y: 118, height: 22, size: 15, bold: true)
        label(notice?.quote ?? "실제 리셋 예고가 아닙니다. 새 예고가 올라오면 이곳에서 공지 원문을 열 수 있어요.", y: 59, height: 53, size: 13)
        label(notice.map { "\($0.source) · \(resetText($0.published.timeIntervalSince1970))" } ?? "위젯 알림 미리보기", y: 19, height: 17, size: 11)
        func button(_ title: String, x: CGFloat, width: CGFloat, action: Selector) {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.frame = CGRect(x: x, y: 11, width: width, height: 32)
            card.addSubview(button)
        }
        button("닫기", x: notice == nil ? 289 : 202, width: 72, action: #selector(closeBanner))
        if notice != nil { button("원문 열기", x: 274, width: 88, action: #selector(openPost)) }
        banner = panel
        panel.orderFrontRegardless()
        dismissal = Timer.scheduledTimer(withTimeInterval: notice == nil ? 6 : 30, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.closeBanner() }
        }
    }
}
