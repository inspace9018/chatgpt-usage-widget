import Foundation

@main struct ResetNewsTests {
    static func main() async throws {
        let now = Date(timeIntervalSince1970: 1798286000)
        func match(_ line: String, age: Double = 10) -> ResetNotice? {
            ResetNews.classify(id: 10, title: "Codex rate limits", body: line, codex: true, published: now.addingTimeInterval(-age), now: now)
        }
        let sample = match("We will reset Codex limits for everyone tomorrow.")!
        precondition(!sample.banked)
        precondition(match("We will grant a banked reset to everyone later today.")?.banked == true)
        precondition(match("The next rate limit reset has already been announced for Monday.", age: 60000) != nil)
        precondition(match("We will reset weekly limits for all paid users tomorrow.") != nil)
        for negative in ["I have reset usage limits for all paid users.", "Weekly usage limits will reset tomorrow.",
                         "Your limit will reset tomorrow.", "Will Codex limits reset tomorrow?",
                         "We will not reset usage limits tomorrow.", "I hope another reset is coming.",
                         "A context reset is coming.", "Tomorrow we will release an update. We reset the limits.",
                         "You will be able to redeem your banked reset.", "We might reset limits tomorrow.",
                         "The password reset feature is coming tomorrow.", "We will reset API rate limits tomorrow."] {
            precondition(match(negative) == nil, negative)
        }
        precondition(match("A global reset is coming today.", age: 8000) == nil)
        precondition(match("A global reset is coming tomorrow.", age: 86500) == nil)
        var inbox = ResetInbox()
        precondition(inbox.receive([sample,sample], now: now)?.topic == 10 && inbox.unread)
        inbox = try JSONDecoder().decode(ResetInbox.self, from: JSONEncoder().encode(inbox))
        inbox.unread = false
        precondition(inbox.receive([sample], now: now) == nil && !inbox.unread)
        precondition(inbox.receive([], now: now.addingTimeInterval(90000)) == nil && inbox.latest == nil)
        print("Classifier, expiry and persistent de-duplication passed")
        if CommandLine.arguments.contains("--replay") {
            for id in [1389643,1391683] {
                let data = try Data(contentsOf: URL(fileURLWithPath: "../\(id).json"))
                let post = try JSONDecoder().decode(ResetNews.Topic.self, from: data).post_stream.posts[0]
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                let date = iso.date(from: post.created_at)!.addingTimeInterval(300)
                let notice = try ResetNews.notice(data, id: id, now: date)
                precondition(notice?.banked == (id == 1391683))
                if id == 1389643 { precondition(notice!.quote.contains("Monday")) }
                print(id, notice!.heading, notice!.quote.suffix(100))
                let old = try ResetNews.notice(data, id: id, now: now)
                precondition(old == nil)
                var json = try JSONSerialization.jsonObject(with: data) as! [String:Any]
                var stream = json["post_stream"] as! [String:Any]
                var posts = stream["posts"] as! [[String:Any]]
                posts[0]["staff"] = false
                stream["posts"] = posts
                json["post_stream"] = stream
                let denied = try ResetNews.notice(JSONSerialization.data(withJSONObject: json), id: id, now: date)
                precondition(denied == nil)
                if id == 1391683 {
                    let rss = try Data(contentsOf: URL(fileURLWithPath: "../announcement.rss"))
                    let ids = try ResetNews.candidates(rss, now: date)
                    precondition(ids.contains(id))
                }
            }
        }
        if CommandLine.arguments.contains("--live") {
            let report = await ResetFeedClient().scan()
            print("X feeds",report.x.indexes,"verified",report.x.verified,"reposts",report.x.reposts,"notices",report.x.notices.map { $0.link.absoluteString+" "+$0.stripTitle+" "+$0.quote })
            print("Feeds:", report.feedsOK, "errors:", report.errors, "notices:", report.notices.count)
            if !report.errors.isEmpty { exit(1) }
        }
    }
}
