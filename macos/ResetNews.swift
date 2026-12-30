import Foundation

struct ResetNotice: Codable {
    let topic: Int
    let published: Date
    let quote: String
    let banked: Bool
    var fromX: Bool? = nil
    var expires: Date? = nil
    var evidence: String? = nil
    var starts: Date? = nil
    func matches(_ event: QuotaReset) -> Bool {
        let legacyTomorrow = fromX == true && quote.lowercased().contains("tomorrow")
        let start = starts ?? (legacyTomorrow ? validUntil.addingTimeInterval(-86400) : published)
        return !banked && event.date >= max(published,start) && event.date <= validUntil.addingTimeInterval(3600)
    }
    var evidenceText: String {
        let parts = quote.components(separatedBy: " · ")
        let timed = quote.hasPrefix("한국 ") && parts.count > 1
        let excerpt = evidence ?? (timed ? parts.last! : quote)
        let timing = timed ? parts.dropLast().joined(separator:" · ") : "시각 미정"
        return timing + "\n“" + excerpt + "”"
    }
    var evidenceSource: String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier:"ko_KR")
        stamp.timeZone = TimeZone(identifier:"Asia/Seoul")
        stamp.dateFormat = "M/d HH:mm"
        return "\(source) · \(stamp.string(from:published)) KST 게시"
    }
    var validUntil: Date { expires ?? published.addingTimeInterval(86400) }
    var stripTitle: String {
        // Display a date range for a day-only announcement, never its expiry.
        let kind = banked ? "리셋권 예고" : "리셋 예고"
        guard let prefix = quote.components(separatedBy: " · ").first,
              prefix.matches(#"^한국 \d{1,2}/\d{1,2}( \d{2}:\d{2}(까지|경)?|~\d{1,2}/\d{1,2})$"#) else {
            return banked ? "리셋권 지급 예고" : "비정기 리셋 예고"
        }
        return kind + " " + prefix.dropFirst(3)
    }
    var source: String { fromX == true ? "X · @thsottiaux" : "커뮤니티" }
    var heading: String { banked ? "Codex 무료 리셋권 지급 예고" : "Codex 비정기 한도 리셋 예고" }
    var link: URL {
        if fromX == true { return URL(string:"https://x.com/thsottiaux/status/\(topic)")! }
        return URL(string: "https://community.openai.com/t/\(topic)")! }
}

private extension String {
    func matches(_ expression: String) -> Bool {
        range(of: expression, options: [.regularExpression, .caseInsensitive]) != nil
    }
    var plain: String {
        replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ResetNews {
    static let feeds = ["/c/codex/37.rss", "/tag/announcement.rss", "/tag/rate-limit.rss"]
    static let origin = "https://community.openai.com"

    // RSS can contain reposts and ordinary support questions. Only use IDs from
    // Discourse, then verify the original post and its author on the same host.
    static func candidates(_ data: Data, now: Date) throws -> Set<Int> {
        let rss = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
        let items = try rss.nodes(forXPath: "/rss/channel/item").compactMap { $0 as? XMLElement }
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        var result = Set<Int>()
        var recognized = false
        for item in items {
            func value(_ key: String) -> String { item.elements(forName: key).first?.stringValue ?? "" }
            let prefix = "community.openai.com-topic-"
            let guid = value("guid")
            guard guid.hasPrefix(prefix), let id = Int(guid.dropFirst(prefix.count)), id > 0,
                  let published = date.date(from: value("pubDate")) else { continue }
            recognized = true
            guard (-300...86400).contains(now.timeIntervalSince(published)) else { continue }
            let text = value("title") + " " + value("description")
            if text.matches(#"\breset(s|ting)?\b"#) { result.insert(id) }
        }
        guard recognized else { throw URLError(.cannotParseResponse) }
        return result
    }

    struct Topic: Decodable {
        struct Stream: Decodable {
            struct Post: Decodable {
                let post_number: Int
                let staff: Bool
                let cooked: String
                let created_at: String
            }
            let posts: [Post]
        }
        let id: Int
        let category_id: Int
        let title: String
        let post_stream: Stream
    }

    static func notice(_ data: Data, id: Int, now: Date) throws -> ResetNotice? {
        let topic = try JSONDecoder().decode(Topic.self, from: data)
        guard topic.id == id, let first = topic.post_stream.posts.first, first.post_number == 1 else {
            throw URLError(.cannotParseResponse)
        }
        guard first.staff else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let published = iso.date(from: first.created_at) ?? ISO8601DateFormatter().date(from: first.created_at)
        else { throw URLError(.cannotParseResponse) }
        return classify(id: id, title: topic.title, body: first.cooked, codex: topic.category_id == 37,
                        published: published, now: now)
    }

    static func classify(id: Int, title: String, body: String, codex: Bool, published: Date, now: Date) -> ResetNotice? {
        let age = now.timeIntervalSince(published)
        guard (-300...86400).contains(age) else { return nil }
        let cleanBody = body.replacingOccurrences(of: #"<a [^>]*>\s*(?:x\.com|twitter\.com)/[^<]*</a>"#, with: "", options: .regularExpression)
        let text = title + "\n" + cleanBody.replacingOccurrences(of: #"</(?:p|div|span|h[1-6])>|<br\s*/?>"#, with: "\n", options: .regularExpression)
        let context = text.plain
        guard codex || context.matches(#"\bcodex\b"#),
              context.matches(#"\b(usage|allowances?|quotas?|limits?|banked|global reset|paid (users|plans)|all (codex )?users|free reset|codex reset|reset codex)\b"#)
        else { return nil }
        // Require forward-looking wording in the same sentence as the reset.
        // A post may describe an earlier grant and announce a second one.
        let future = #"\b(will|we'll|i'll|going to|plan to|planning to|scheduled for|announced for|coming|incoming|upcoming|rolling out|later this|in [0-9]+ (minutes?|hours?|days?)|later today|tomorrow|tonight|in the next|next (week|monday|tuesday|wednesday|thursday|friday|saturday|sunday))\b"#
        let exclude = #"\b(regular(ly)?|usual|every (week|day|monday)|each week|your (next |weekly |normal )?reset|your (weekly |5.hour )?(limits?|usage) (will|resets?)|5.hour (window|reset)|automatic weekly|not|won't|might|could|maybe|rumou?rs?|hope|wish|if|would|already reset|have reset|has reset|was reset|yesterday|expired|cancelled|canceled|api (rate )?limits?|password|context (window|reset)|referrals?|redeem|manually)\b"#
        let lines = text.components(separatedBy: "\n").map { $0.plain }.joined(separator: "\n")
        for part in lines.components(separatedBy: CharacterSet(charactersIn: ".!\n")) {
            let line = part.plain
            guard !line.contains("?"), line.matches(#"\breset(s|ting)?\b"#), line.matches(future),
                  !line.matches(exclude),
                  !line.matches(#"\b(weekly|5.hour|monthly)\b"#) || line.matches(#"\b(all|everyone|extra|bonus|one.time|global|banked)\b"#)
            else { continue }
            let banked = line.matches(#"\b(banked|bankable|reset token|reset credit)\b"#)
                || (title.matches(#"\bbanked\b"#) && !line.matches(#"\b(global|automatic)\b"#))
            guard banked || line.matches(#"\b(limits?|usage|allowances?|quotas?|codex|everyone|global|paid users|all users|another|extra|bonus|one.time|next reset|do a reset|reset for all)\b"#) else { continue }
            if age > 7200 && !line.matches(#"\b(tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next week)\b"#) { continue }
            return ResetNotice(topic: id, published: published, quote: String(line.prefix(300)), banked: banked)
        }
        return nil
    }
}

struct FeedReport {
    var feedsOK = 0
    var x = XReport()
    var errors = [String]()
    var notices = [ResetNotice]()
}

final class ResetFeedClient {
    private let session: URLSession
    private let xClient = XReset()
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 22
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config)
    }
    private func fetch(_ path: String) async throws -> Data {
        let url = URL(string: ResetNews.origin + path)!
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url?.host == url.host, http.url?.scheme == "https", data.count <= 4_000_000
        else { throw URLError(.badServerResponse) }
        return data
    }
    func scan() async -> FeedReport {
        var report = FeedReport()
        async let social = xClient.scan()
        var topics = Set<Int>()
        for path in ResetNews.feeds {
            if Task.isCancelled { return report }
            do {
                let data = try await fetch(path)
                topics.formUnion(try ResetNews.candidates(data, now: Date()))
                report.feedsOK += 1
            } catch { report.errors.append(path) }
        }
        for id in topics.sorted(by: >) {
            if Task.isCancelled { break }
            do {
                let data = try await fetch("/t/\(id).json")
                if let notice = try ResetNews.notice(data, id: id, now: Date()) { report.notices.append(notice) }
            } catch { report.errors.append("글 \(id)") }
        }
        report.x = await social
        report.errors += report.x.errors
        report.notices += report.x.notices
        return report
    }
}

struct QuotaReset: Codable, Equatable {
    let at: Int64
    let before: Double
    let after: Double
    var date: Date { Date(timeIntervalSince1970:Double(at)/1000) }
    var title: String {
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"ko_KR")
        formatter.timeZone=TimeZone(identifier:"Asia/Seoul")
        formatter.dateFormat="M/d HH:mm"
        return formatter.string(from:date)+String(format:" · %.0f%% → %.0f%%",before,after)
    }
}

struct ResetInbox: Codable {
    var seen = [Int: Date]()
    var latest: ResetNotice?
    var unread = false
    // Optional so existing inboxes retain their read state during migration.
    var history: [QuotaReset]?
    var notices: [ResetNotice]?
    mutating func record(_ events: [QuotaReset], now: Date) {
        var combined = history ?? []
        for event in events where event.date <= now && !combined.contains(where:{abs($0.at-event.at)<3600000}) {
            combined.append(event)
        }
        history = Array(combined.sorted{$0.at > $1.at}.prefix(30))
        _ = receive([], now:now)
    }
    func applied(_ notice: ResetNotice) -> Bool {
        history?.contains(where:notice.matches) == true
    }
    mutating func receive(_ items: [ResetNotice], now: Date) -> ResetNotice? {
        seen = seen.filter { now.timeIntervalSince($0.value) < 7 * 86400 }
        var saved = notices ?? []
        for item in [latest].compactMap({$0}) + items {
            saved.removeAll{$0.topic == item.topic}
            saved.append(item)
        }
        notices = Array(saved.sorted{$0.published > $1.published}.prefix(60))
        if let previous = latest, now >= previous.validUntil || applied(previous) {
            latest = nil
            unread = false
        }
        var fresh: ResetNotice?
        if let previous = latest, previous.evidence == nil,
           let update = items.first(where:{ $0.topic == previous.topic && $0.evidence != nil && $0.validUntil > now }) {
            latest = update
        }
        for item in items.sorted(by: { $0.published < $1.published }) where item.validUntil > now && seen[item.topic] == nil {
            seen[item.topic] = now
            if applied(item) { continue }
            fresh = item
        }
        if let fresh = fresh { latest = fresh; unread = true }
        return fresh
    }
}
