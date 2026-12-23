import AppKit

func resolveCodex() -> URL? {
    let fm=FileManager.default
    let bundledPaths=["codex-cli/CodexCLI.app/Contents/MacOS/codex","codex-cli/bin/codex","codex","codex/codex","bin/codex"]
    var candidates:[String]=[]
    for app in NSWorkspace.shared.runningApplications where ["chatgpt","codex"].contains((app.localizedName ?? "").lowercased()) {
        if let bundle=app.bundleURL { candidates += bundledPaths.map { bundle.appendingPathComponent("Contents/Resources/"+$0).path } }
    }
    for base in ["/Applications",fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path] {
        for app in ["ChatGPT.app","Codex.app"] { candidates += bundledPaths.map { base+"/"+app+"/Contents/Resources/"+$0 } }
    }
    if let selected=UserDefaults.standard.string(forKey:"codexPath") { candidates.insert(selected,at:0) }
    let paths=(ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator:":").map(String.init)+["/opt/homebrew/bin","/usr/local/bin",fm.homeDirectoryForCurrentUser.appendingPathComponent(".npm-global/bin").path]
    candidates += paths.map { $0+"/codex" }
    for candidate in candidates {
        var directory:ObjCBool=false
        if fm.fileExists(atPath:candidate,isDirectory:&directory), !directory.boolValue, fm.isExecutableFile(atPath:candidate) { return URL(fileURLWithPath:candidate).resolvingSymlinksInPath() }
    }
    return nil
}

final class CLIClient {
    var onQuota: ((Quota)->Void)?
    var onError: ((String)->Void)?
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer=Data()
    private var generation=0, nextID=1
    private var pending: [Int: (([String:Any]?)->Void,Timer)]=[:]
    private var poll:Timer?, retry:Timer?
    private var stopped=false, initialized=false,loginRequested=false,isAuthenticating=false
    func start() {
        stopped=false; retry?.invalidate(); disconnect()
        guard let executable=resolveCodex() else { scheduleRetry("Codex 실행 파일을 찾는 중입니다. 메뉴에서 파일 선택 또는 ChatGPT 열기를 사용하세요.");return }
        let child=Process(), stdout=Pipe(), stdin=Pipe()
        child.executableURL=executable; child.arguments=["app-server","--stdio"]
        var env=ProcessInfo.processInfo.environment
        env["PATH"]="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:"+(env["PATH"] ?? "")
        child.environment=env;child.standardOutput=stdout;child.standardInput=stdin;child.standardError=FileHandle.nullDevice
        process=child;input=stdin.fileHandleForWriting;output=stdout.fileHandleForReading
        let token=generation
        stdout.fileHandleForReading.readabilityHandler={ [weak self] handle in
            let bytes=handle.availableData
            DispatchQueue.main.async {
                guard let self=self,self.generation==token,!self.stopped else{return}
                if bytes.isEmpty { self.scheduleRetry("사용량 연결이 종료되었습니다. 다시 연결합니다.");return }
                self.buffer.append(bytes)
                while let end=self.buffer.firstIndex(of:10) {
                    let line=self.buffer.prefix(upTo:end); self.buffer.removeSubrange(...end)
                    if let message=(try? JSONSerialization.jsonObject(with:line)) as? [String:Any] { self.receive(message) }
                }
            }
        }
        child.terminationHandler={ [weak self] _ in DispatchQueue.main.async {
            guard let self=self,self.generation==token,!self.stopped else{return}
            self.scheduleRetry("사용량 연결이 종료되었습니다. 다시 연결합니다.")
        }}
        do {try child.run()} catch {scheduleRetry("Codex 연결을 시작하지 못했습니다. 다시 시도합니다.");return}
        call("initialize",params:["clientInfo":["name":"chatgpt_usage_widget_macos","title":"ChatGPT Usage Widget","version":"0.1.0"]]) { [weak self] result in
            guard let self=self,result != nil else{return}
            self.notify("initialized",params:[:]);self.initialized=true
            if self.loginRequested{self.performLogin()}else{self.refresh()}
            let timer=Timer(timeInterval:60,repeats:true){[weak self] _ in self?.refresh()}
            self.poll=timer;RunLoop.main.add(timer,forMode:.common)
        }
    }
    func refresh() {
        guard initialized,!isAuthenticating else{return}
        call("account/rateLimits/read") { [weak self] result in
            guard let self=self,let result=result else{return}
            self.accept(result)
        }
    }
    func login() {
        loginRequested=true
        if initialized{performLogin()}else{start()}
    }
    private func performLogin() {
        loginRequested=false;isAuthenticating=true
        call("account/login/start",params:["type":"chatgpt"]) { [weak self] result in
            guard let result=result else{self?.isAuthenticating=false;return}
            if let text=result["authUrl"] as? String, let url=URL(string:text),url.scheme=="https",
               let host=url.host,(host=="auth.openai.com" || host=="chatgpt.com" || host.hasSuffix(".openai.com")) {
                NSWorkspace.shared.open(url)
            } else {self?.isAuthenticating=false;self?.onError?("로그인 주소를 받지 못했습니다. Codex 로그인 상태를 확인해 주세요.")}
        }
    }
    func stop() { stopped=true;retry?.invalidate();disconnect() }
    private func disconnect() {
        generation += 1;initialized=false;isAuthenticating=false;poll?.invalidate();poll=nil
        for item in pending.values {item.1.invalidate()};pending.removeAll()
        output?.readabilityHandler=nil;try? input?.close();try? output?.close()
        input=nil;output=nil;buffer.removeAll()
        if let process=process,process.isRunning {process.terminate()};process=nil
    }
    private func scheduleRetry(_ message:String) {
        guard !stopped else{return}
        retry?.invalidate();disconnect();onError?(message)
        let timer=Timer(timeInterval:10,repeats:false){[weak self] _ in self?.start()}
        retry=timer;RunLoop.main.add(timer,forMode:.common)
    }
    private func call(_ method:String,params:[String:Any]=[:],complete:@escaping ([String:Any]?)->Void) {
        nextID += 1;let id=nextID
        let timer=Timer(timeInterval:25,repeats:false){[weak self] _ in self?.scheduleRetry("사용량 조회가 늦어지고 있습니다. 다시 연결합니다.")}
        pending[id]=(complete,timer);RunLoop.main.add(timer,forMode:.common)
        write(["id":id,"method":method,"params":params])
    }
    private func notify(_ method:String,params:[String:Any]) {write(["method":method,"params":params])}
    private func write(_ value:[String:Any]) {
        guard let handle=input,let data=try? JSONSerialization.data(withJSONObject:value) else{return}
        do {try handle.write(contentsOf:data+Data([10]))}catch{scheduleRetry("사용량 연결이 끊겼습니다. 다시 연결합니다.")}
    }
    private func receive(_ message:[String:Any]) {
        if let id=message["id"] as? Int,let item=pending.removeValue(forKey:id) {
            item.1.invalidate()
            if message["error"] != nil {item.0(nil);scheduleRetry("계정 사용량 조회에 실패했습니다. 메뉴에서 로그인 상태를 확인하세요.")}
            else {item.0(message["result"] as? [String:Any])}
        } else if let method=message["method"] as? String {
            if method=="account/rateLimits/updated",let values=message["params"] as? [String:Any] {accept(values)}
            if method=="account/login/completed" {isAuthenticating=false;refresh()}
        }
    }
    private func accept(_ result:[String:Any]) {
        let buckets=result["rateLimitsByLimitId"] as? [String:Any]
        guard let bucket=(buckets?["codex"] ?? result["rateLimits"]) as? [String:Any] else {onError?("계정에서 사용 한도를 제공하지 않았습니다.");return}
        for key in ["primary","secondary"] {
            guard let row=bucket[key] as? [String:Any],let duration=row["windowDurationMins"] as? Double,duration==10080,
                  let used=row["usedPercent"] as? Double,let end=row["resetsAt"] as? Double else{continue}
            onQuota?(Quota(usedPercent:bounded(used,0,100),windowDurationMins:duration,resetsAt:end));return
        }
        onError?("이 계정에서 주간 한도를 제공하지 않습니다.")
    }
}
