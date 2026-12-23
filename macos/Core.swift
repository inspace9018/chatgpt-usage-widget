import Foundation

struct Quota: Codable {
    var usedPercent: Double
    var windowDurationMins: Double
    var resetsAt: Double
}
struct UsageSample: Codable { var at: Double; var resetsAt: Double; var usedPercent: Double }
struct StoredUsage: Codable { var quota: Quota; var updatedAt: Double }
struct ChartPoint { var progress: Double; var used: Double }
struct ChartModel {
    var actual: [ChartPoint]; var baseline: [ChartPoint]
    var baselineNow: Double; var weeks: Int
    var label: String { weeks > 0 ? "평소 사용량" : "균등 기준" }
    var note: String { weeks > 0 ? "이전 \(weeks)주 같은 시점 평균" : "평소 기록 수집 중 · 주간 한도를 고르게 쓰는 기준" }
}
let weekSeconds: Double = 604800
func bounded(_ value: Double, _ low: Double = 0, _ high: Double = 1) -> Double { max(low, min(high, value)) }
func chartModel(samples: [UsageSample], quota: Quota, now: Double) -> ChartModel {
    let start = quota.resetsAt - weekSeconds
    let progress = bounded((now - start) / weekSeconds)
    let observations = samples.filter { abs($0.resetsAt - quota.resetsAt) <= 60 && $0.at >= start && $0.at <= now }.sorted { $0.at < $1.at }
    var actual: [ChartPoint] = []
    for row in observations where actual.last?.used != row.usedPercent {
        actual.append(ChartPoint(progress: bounded((row.at-start)/weekSeconds), used: row.usedPercent))
    }
    actual.append(ChartPoint(progress: progress, used: quota.usedPercent))
    var groups: [Int: [UsageSample]] = [:]
    for row in samples {
        let weeks = Int(((quota.resetsAt-row.resetsAt)/weekSeconds).rounded())
        if weeks >= 1 && weeks <= 4 && abs(quota.resetsAt-row.resetsAt-Double(weeks)*weekSeconds) <= 60 { groups[weeks, default: []].append(row) }
    }
    var complete: [(Double, [UsageSample])] = []
    for (weeks, values) in groups {
        let end = quota.resetsAt-Double(weeks)*weekSeconds
        let rows = values.sorted { $0.at < $1.at }
        guard let first=rows.first, let last=rows.last else { continue }
        let drops = zip(rows, rows.dropFirst()).contains { pair in pair.1.usedPercent < pair.0.usedPercent-2 }
        if (first.at-end+weekSeconds)/weekSeconds <= 0.04 && (last.at-end+weekSeconds)/weekSeconds >= 0.95 && !drops { complete.append((end,rows)) }
    }
    func baseline(_ fraction: Double) -> Double {
        if complete.isEmpty { return fraction*100 }
        return complete.reduce(0) { sum, item in
            let at = item.0-weekSeconds+fraction*weekSeconds
            return sum+(item.1.last(where: { $0.at <= at })?.usedPercent ?? 0)
        } / Double(complete.count)
    }
    return ChartModel(actual: actual, baseline: (0...56).map { ChartPoint(progress: Double($0)/56, used: baseline(Double($0)/56)) }, baselineNow: baseline(progress), weeks: complete.count)
}

struct DockAnchor: Codable { var edge: String; var position: Double }
struct WidgetLayout: Codable {
    var scale=1.0, compactWidth=270.0, relativeX=0.9, relativeY=1.0
    var expandedWidth=480.0,expandedHeight=292.0,version=4
    var free=false
    enum CodingKeys:String,CodingKey {case scale,compactWidth,relativeX,relativeY,expandedWidth,expandedHeight,version,free}
    init() {}
    init(from decoder:Decoder) throws {
        let values=try decoder.container(keyedBy:CodingKeys.self)
        let oldVersion=try values.decodeIfPresent(Int.self,forKey:.version) ?? 3
        let oldScale=oldVersion<4 ? (try values.decodeIfPresent(Double.self,forKey:.scale) ?? 1):1
        compactWidth=(try values.decodeIfPresent(Double.self,forKey:.compactWidth) ?? 270)*oldScale
        expandedWidth=try values.decodeIfPresent(Double.self,forKey:.expandedWidth) ?? 480*oldScale
        expandedHeight=try values.decodeIfPresent(Double.self,forKey:.expandedHeight) ?? 292*oldScale
        relativeX=try values.decodeIfPresent(Double.self,forKey:.relativeX) ?? 0.9
        relativeY=try values.decodeIfPresent(Double.self,forKey:.relativeY) ?? 1
        free=try values.decodeIfPresent(Bool.self,forKey:.free) ?? false
        validate()
    }
    mutating func validate() {
        scale=1;version=4
        compactWidth=compactWidth.isFinite ? bounded(compactWidth,240,640):270
        expandedWidth=expandedWidth.isFinite ? bounded(expandedWidth,420,960):480
        expandedHeight=expandedHeight.isFinite ? bounded(expandedHeight,292,640):292
        relativeX=relativeX.isFinite ? bounded(relativeX):0.9
        relativeY=relativeY.isFinite ? bounded(relativeY):1
    }
}
enum WidgetPlacement {
    static func free(host: CGRect, size: CGSize, x: Double, y: Double, gap:Double=10) -> CGRect {
        fit(CGRect(x:host.minX+gap+bounded(x)*max(0,host.width-2*gap-size.width),y:host.minY+gap+bounded(y)*max(0,host.height-2*gap-size.height),width:size.width,height:size.height),in:host)
    }
    static func relative(host: CGRect, widget: CGRect, gap:Double=10) -> CGPoint {
        CGPoint(x:bounded((widget.minX-host.minX-gap)/max(1,host.width-2*gap-widget.width)),y:bounded((widget.minY-host.minY-gap)/max(1,host.height-2*gap-widget.height)))
    }
    static func fit(_ rect: CGRect, in area: CGRect) -> CGRect {
        CGRect(x: bounded(rect.minX, area.minX, max(area.minX,area.maxX-rect.width)), y: bounded(rect.minY,area.minY,max(area.minY,area.maxY-rect.height)), width: rect.width, height: rect.height)
    }
    static func dock(host: CGRect, size: CGSize, anchor: DockAnchor) -> CGRect {
        let gap: CGFloat=10; let p=bounded(anchor.position)
        var x=host.minX+gap, y=host.minY+gap
        if anchor.edge == "left" || anchor.edge == "right" {
            if anchor.edge == "right" { x=host.maxX-gap-size.width }
            y += p*max(0,host.height-2*gap-size.height)
        } else {
            if anchor.edge == "top" { y=host.maxY-gap-size.height }
            x += p*max(0,host.width-2*gap-size.width)
        }
        return fit(CGRect(origin: CGPoint(x:x,y:y),size:size),in:host)
    }
    static func infer(host: CGRect, widget: CGRect) -> DockAnchor {
        let distances=[("left",abs(widget.minX-host.minX)),("right",abs(widget.maxX-host.maxX)),("top",abs(widget.maxY-host.maxY)),("bottom",abs(widget.minY-host.minY))]
        let edge=distances.min { $0.1 < $1.1 }!.0
        let p=(edge == "left" || edge == "right") ? (widget.minY-host.minY)/max(1,host.height-widget.height) : (widget.minX-host.minX)/max(1,host.width-widget.width)
        return DockAnchor(edge:edge,position:bounded(p))
    }
    static func hover(host: CGRect, work: CGRect, widget: CGRect, edge: String, size requestedSize:CGSize=CGSize(width:480,height:292), pointer: CGPoint?=nil) -> CGRect {
        var safe=host.intersection(work)
        if safe.isNull || safe.isEmpty { safe=work }
        safe=safe.insetBy(dx:6,dy:6)
        let w=min(requestedSize.width,safe.width),h=min(requestedSize.height,safe.height)
        var x=widget.midX-w/2, y=widget.maxY-h
        if edge == "left" { x=widget.minX }
        if edge == "right" { x=widget.maxX-w }
        if edge == "bottom" { y=widget.minY }
        var result=fit(CGRect(x:x,y:y,width:w,height:h),in:safe)
        if let point=pointer {result=fit(CGRect(x:bounded(result.minX,point.x+2-w,point.x-2),y:bounded(result.minY,point.y+2-h,point.y-2),width:w,height:h),in:host.intersection(work))}
        return result
    }
}

final class UsageStore {
    let directory: URL
    var stored: StoredUsage?
    var samples: [UsageSample]=[]
    init(directory: URL) {
        self.directory=directory
        try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        if let data=try? Data(contentsOf:directory.appendingPathComponent("usage-state.json")) { stored=try? JSONDecoder().decode(StoredUsage.self,from:data) }
        if let data=try? Data(contentsOf:directory.appendingPathComponent("usage-history.json")) { samples=(try? JSONDecoder().decode([UsageSample].self,from:data)) ?? [] }
    }
    func accept(_ quota: Quota, now: Double=Date().timeIntervalSince1970) {
        stored=StoredUsage(quota:quota,updatedAt:now)
        if let data=try? JSONEncoder().encode(stored) { try? data.write(to:directory.appendingPathComponent("usage-state.json"),options:.atomic) }
        if samples.last.map({ $0.usedPercent != quota.usedPercent || abs($0.resetsAt-quota.resetsAt)>60 || now-$0.at >= 900 }) ?? true {
            samples.append(UsageSample(at:now,resetsAt:quota.resetsAt,usedPercent:quota.usedPercent))
            samples=Array(samples.filter { $0.at > now-8*weekSeconds }.suffix(20000))
            if let data=try? JSONEncoder().encode(samples) { try? data.write(to:directory.appendingPathComponent("usage-history.json"),options:.atomic) }
        }
    }
}

func runCoreTests() {
    let host=CGRect(x:100,y:100,width:1200,height:800)
    for edge in ["left","right","top","bottom"] {
        for p in [0.0,0.5,1.0] {
            let small=WidgetPlacement.dock(host:host,size:CGSize(width:270,height:20),anchor:DockAnchor(edge:edge,position:p))
            let big=WidgetPlacement.hover(host:host,work:host,widget:small,edge:edge)
            precondition(host.contains(big),"Hover overflow")
            precondition(big.contains(small),"Hover lost its pointer anchor")
            let shifted=WidgetPlacement.dock(host:host.offsetBy(dx:-1500,dy:300),size:small.size,anchor:DockAnchor(edge:edge,position:p))
            precondition(abs(shifted.minX-small.minX+1500)<0.01 && abs(shifted.minY-small.minY-300)<0.01)
        }
    }
    let end=Double(2000000000), now=end-weekSeconds/2
    for scale in [0.75,1,1.5,2] {
        let size=CGSize(width:400*scale,height:20*scale)
        let box=WidgetPlacement.free(host:host,size:size,x:0.35,y:0.6)
        let anchor=WidgetPlacement.relative(host:host,widget:box)
        precondition(abs(anchor.x-0.35)<0.001 && abs(anchor.y-0.6)<0.001,"Free placement did not round trip")
        let shifted=WidgetPlacement.free(host:host.offsetBy(dx:-1500,dy:300),size:size,x:0.35,y:0.6)
        precondition(abs(shifted.minX-box.minX+1500)<0.001 && abs(shifted.minY-box.minY-300)<0.001)
        precondition(host.contains(WidgetPlacement.hover(host:host,work:host,widget:box,edge:"top",size:CGSize(width:480*scale,height:292*scale))))
    }
    var invalid=WidgetLayout();invalid.scale=9;invalid.compactWidth=1;invalid.expandedWidth=1;invalid.expandedHeight=1;invalid.relativeX = -2;invalid.relativeY=3;invalid.free=true;invalid.validate()
    precondition(invalid.scale==1 && invalid.compactWidth==240 && invalid.expandedWidth==420 && invalid.expandedHeight==292 && invalid.relativeX==0 && invalid.relativeY==1)
    if let data=try? JSONEncoder().encode(invalid),let restored=try? JSONDecoder().decode(WidgetLayout.self,from:data){precondition(restored.free && restored.scale==1 && restored.compactWidth==240)}else{preconditionFailure("Layout persistence failed")}
    let legacy=Data("{\"compactWidth\":400,\"scale\":1.25,\"relativeX\":0.5,\"relativeY\":0.75,\"free\":true}".utf8)
    if let migrated=try? JSONDecoder().decode(WidgetLayout.self,from:legacy){precondition(migrated.compactWidth==500 && migrated.expandedWidth==600 && migrated.scale==1 && migrated.version==4)}else{preconditionFailure("Legacy layout migration failed")}
    let wide=WidgetPlacement.free(host:host,size:CGSize(width:640,height:20),x:0.4,y:0.4)
    let pointer=CGPoint(x:wide.maxX-3,y:wide.midY)
    precondition(WidgetPlacement.hover(host:host,work:host,widget:wide,edge:"top",pointer:pointer).contains(pointer),"Wide strip hover lost pointer")
    let quota=Quota(usedPercent:40,windowDurationMins:10080,resetsAt:end)
    let empty=chartModel(samples:[],quota:quota,now:now)
    precondition(empty.weeks==0 && empty.baselineNow==50 && empty.actual.count==1)
    let previous=(0...100).map { UsageSample(at:end-2*weekSeconds+Double($0)*weekSeconds/100,resetsAt:end-weekSeconds,usedPercent:Double($0)*0.8) }
    let average=chartModel(samples:previous,quota:quota,now:now)
    precondition(average.weeks==1 && abs(average.baselineNow-40)<0.01)
    precondition(chartModel(samples:Array(previous.prefix(20)),quota:quota,now:now).weeks==0)
    print("macOS core tests passed: four-edge docking, pointer anchors, moved windows, historical baseline, incomplete-history fallback")
}
