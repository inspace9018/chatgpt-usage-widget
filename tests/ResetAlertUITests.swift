import AppKit

@main struct AlertUITests {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "ResetAlertTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let alerts = ResetAlerts(defaults: defaults)
        var unread = false
        alerts.badgeChanged = { unread = $0 }
        let item = alerts.menuItem()
        let menu = item.submenu!
        func select(_ title: String) {
            alerts.menuNeedsUpdate(menu)
            let index = menu.indexOfItem(withTitle: title)
            precondition(index >= 0, title)
            menu.update()
            menu.performActionForItem(at: index)
        }
        func visible() -> [NSWindow] { app.windows.filter { $0.isVisible && $0 is NSPanel } }
        select("테스트 알림 보기")
        precondition(visible().count == 1 && !unread)
        alerts.closeBanner()
        let notice = ResetNotice(topic: 1389643, published: Date(), quote: "테스트용 예시입니다. 실제 공지가 아닙니다.", banked: false)
        let report = FeedReport(feedsOK: 3, notices: [notice])
        alerts.accept(report)
        precondition(unread && visible().count == 1)
        let buttons = visible()[0].contentView!.subviews.compactMap { $0 as? NSButton }
        precondition(buttons.map { $0.title } == ["닫기","원문 열기"])
        buttons[0].performClick(nil)
        precondition(visible().isEmpty && unread)
        alerts.accept(report)
        precondition(visible().isEmpty)
        select("읽음으로 표시")
        precondition(!unread && alerts.activeNotice?.stripTitle == "비정기 리셋 예고")
        let timed = ResetNotice(topic:2,published:Date(),quote:"한국 12/31 23:59까지 · Example",banked:false)
        precondition(timed.stripTitle == "리셋 예고 12/31 23:59까지")
        let reply = ResetNotice(topic:3,published:Date(timeIntervalSince1970:1798505885),
            quote:"한국 12/29~12/30 · 시각 미정 (미 서부 12/29) · Example",banked:false,
            fromX:true,evidence:"@user We will reset again tomorrow")
        precondition(reply.stripTitle == "리셋 예고 12/29~12/30")
        precondition(reply.evidenceSource == "X · @thsottiaux · 12/29 09:58 KST 게시")
        precondition(reply.evidenceText.contains("시각 미정") && reply.evidenceText.contains("@user We will reset again tomorrow"))
        precondition(reply.link.absoluteString == "https://x.com/thsottiaux/status/3")
        precondition(notice.evidenceText.contains(notice.quote))
        var saved = try! JSONDecoder().decode(ResetInbox.self,from:defaults.data(forKey:"resetInbox")!)
        precondition(saved.latest != nil && !saved.unread)
        _ = saved.receive([],now:notice.validUntil)
        precondition(saved.latest == nil)
        select("사전 예고 알림 받기")
        precondition(alerts.activeNotice == nil)
        alerts.menuNeedsUpdate(menu)
        precondition(defaults.bool(forKey: "resetAlertsOff") && menu.items.count == 1)
        defaults.set(false,forKey:"resetAlertsOff")
        let now=Date().timeIntervalSince1970
        let current=ResetNotice(topic:9,published:Date(timeIntervalSince1970:now-600),quote:"We will reset again",banked:false,fromX:true)
        alerts.accept(FeedReport(feedsOK:3,notices:[current]))
        let rows=[UsageSample(at:now-240,resetsAt:now+500000,usedPercent:5),
                  UsageSample(at:now-180,resetsAt:now+604620,usedPercent:0)]
        alerts.observe(rows)
        precondition(alerts.activeNotice?.topic==9 && unread)
        alerts.observe(rows+[UsageSample(at:now-10,resetsAt:now+604620,usedPercent:0)])
        precondition(alerts.activeNotice==nil && !unread && visible().isEmpty)
        alerts.accept(FeedReport(feedsOK:3,notices:[current]))
        let history=alerts.historyItem().submenu!
        precondition(history.items[1].title.contains("5% → 0%") && history.items[1].representedObject as? URL == current.link)
        precondition(alerts.activeNotice==nil && !unread)
        let future=ResetNotice(topic:10,published:Date(),quote:"Another reset tomorrow",banked:false)
        alerts.accept(FeedReport(feedsOK:3,notices:[future]))
        precondition(alerts.activeNotice?.topic==10 && unread)
        alerts.closeBanner()
        print("Quota confirmation, alert removal, history, link and subsequent notice passed")
        print("Alert menu, preview, live banner path, dismiss, unread, duplicate and disable passed")
    }
}
