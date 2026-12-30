import Foundation
import JavaScriptCore

struct XReport {
    var indexes = 0
    var verified = 0
    var reposts = 0
    var errors = [String]()
    var notices = [ResetNotice]()
}

// Only the packaged classifier runs as code. Index HTML and post JSON are
// passed as string arguments. Never open URLs obtained from an index.
actor XReset {
    private let session: URLSession
    private let context = JSContext()!
    private var cache = [String: (Date, [String:Any])]()
    private let indexes = [
        ("TiboSay", "https://tibosay.com/"),
        ("X 공개 기록", "https://raw.githubusercontent.com/PengZoneLab/thsottiaux-Tibo-x-monitor/master/latest.md")
    ]
    init(script: URL? = Bundle.main.url(forResource:"reset-x",withExtension:"js")) {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 12
        config.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration: config)
        if let url = script, let source = try? String(contentsOf: url, encoding:.utf8) {
            context.evaluateScript(source)
        }
    }

    private func call(_ name: String, _ args: [Any]) throws -> JSValue {
        context.exception = nil
        guard let value = context.objectForKeyedSubscript(name)?.call(withArguments: args),
              context.exception == nil, !value.isUndefined else { throw URLError(.cannotParseResponse) }
        return value
    }

    private func download(_ entries: [(String,String)]) async -> [String:String] {
        await withTaskGroup(of: (String,String?).self) { group in
            for (key,address) in entries {
                group.addTask { [session] in
                    guard let url = URL(string:address),
                          let (data,response) = try? await session.data(from:url),
                          let http = response as? HTTPURLResponse, http.statusCode == 200,
                          http.url?.host == url.host, http.url?.scheme == "https",
                          data.count <= 2000000 else { return (key,nil) }
                    return (key,String(data:data,encoding:.utf8))
                }
            }
            var result = [String:String]()
            for await (key,text) in group { result[key] = text }
            return result
        }
    }

    func scan() async -> XReport {
        var report = XReport()
        let now = Date()
        let pages = await download(indexes)
        var ids = Set<String>()
        for (name,_) in indexes {
            guard let page = pages[name],
                  let found = try? call("xCandidates",[page,now.timeIntervalSince1970*1000]).toArray() as? [String]
            else { report.errors.append(name); continue }
            report.indexes += 1
            ids.formUnion(found)
        }
        cache = cache.filter { now.timeIntervalSince($0.value.0) < 3600 }
        let pending = ids.subtracting(cache.keys).sorted(by: >).prefix(32)
        let raw = await download(pending.map { ($0,"https://api.fxtwitter.com/thsottiaux/status/\($0)") })
        for id in pending {
            guard let text = raw[id],
                  let value = try? call("verifiedPost",[text,id])
            else { report.errors.append("X \(id)"); continue }
            if value.isNull { report.reposts += 1; continue }
            guard let post = value.toDictionary() as? [String:Any]
            else { report.errors.append("X \(id)"); continue }
            cache[id] = (now,post)
        }
        let posts = cache.values.map { $0.1 }
        report.verified = posts.count
        guard let rows = try? call("xNotices",[posts,Date().timeIntervalSince1970*1000]).toArray() as? [[String:Any]]
        else { report.errors.append("X 판독"); return report }
        for row in rows {
            guard let key = row["id"] as? String, let id = Int(key), ids.contains(key) || cache[key] != nil,
                  let at = row["at"] as? Double, let expiry = row["expires"] as? Double,
                  let quote = row["quote"] as? String, let banked = row["banked"] as? Bool else { continue }
            report.notices.append(ResetNotice(topic:id, published:Date(timeIntervalSince1970:at/1000),
                 quote:quote, banked:banked, fromX:true, expires:Date(timeIntervalSince1970:expiry/1000),
                 evidence:row["evidence"] as? String,
                 starts:(row["starts"] as? Double).map { Date(timeIntervalSince1970:$0/1000) }))
        }
        return report
    }
}
