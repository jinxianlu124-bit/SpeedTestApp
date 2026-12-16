import Foundation

/// 线程安全的字节计数器。
final class TrafficCounter: @unchecked Sendable {

    private let lock = NSLock()
    private var value: Int64 = 0

    func add(_ n: Int) {
        guard n > 0 else { return }
        lock.lock()
        value += Int64(n)
        lock.unlock()
    }

    var total: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func reset() {
        lock.lock()
        value = 0
        lock.unlock()
    }
}

/// 下行泵：N 路并发不断拉取 8MB 分片，收到多少字节就计多少字节。
///
/// 容错策略（避免镜像站挂掉时每 30ms 狂刷请求）：
/// - 单次失败后按「连续失败轮数」指数退避：0.05s → 0.1s → 0.2s … 上限 5s；
/// - 只要收到新字节立即清零退避；
/// - 每路连续失败 3 次、期间没有任何新增字节，判定节点不可用：停止泵并回调 `onFatal`，
///   由引擎结束本轮并提示，界面不再一直显示「正在消耗」却毫无流量。
final class DownloadPump: NSObject, URLSessionDataDelegate, @unchecked Sendable {

    private let counter: TrafficCounter
    private let baseURL: URL
    private let threads: Int
    private let chunkBytes: Int64 = 8 * 1024 * 1024
    private let onError: @Sendable (String) -> Void
    private let onFatal: @Sendable (String) -> Void

    private let queue = DispatchQueue(label: "com.trafficlab.download.pump")
    private var session: URLSession?
    private var running = false
    private var generation = 0
    private var slot = 0

    /// 连续失败次数（收到新字节或正常拿到分片后清零）
    private var failures = 0
    private var lastFailure = ""
    /// 用于判断「这一轮有没有任何新增字节」
    private var progressMark: Int64 = 0
    /// 已因状态码异常被主动取消的 task，didComplete 里不再重复计数
    private var rejectedTasks = Set<Int>()

    init(counter: TrafficCounter, url: URL, threads: Int,
         onError: @escaping @Sendable (String) -> Void = { _ in },
         onFatal: @escaping @Sendable (String) -> Void = { _ in }) {
        self.counter = counter
        self.baseURL = url
        self.threads = min(max(threads, 1), 32)
        self.onError = onError
        self.onFatal = onFatal
        super.init()
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.running else { return }
            self.running = true
            self.generation += 1
            self.failures = 0
            self.lastFailure = ""
            self.rejectedTasks.removeAll()
            self.progressMark = self.counter.total

            let config = URLSessionConfiguration.ephemeral
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.urlCache = nil
            config.httpMaximumConnectionsPerHost = 64
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 300

            let delegateQueue = OperationQueue()
            delegateQueue.maxConcurrentOperationCount = 1
            delegateQueue.name = "com.trafficlab.download.delegate"
            delegateQueue.qualityOfService = .userInitiated

            let s = URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
            self.session = s
            for _ in 0..<self.threads {
                self.launchTask()
            }
        }
    }

    /// 只能在内部串行队列上调用
    private func launchTask() {
        guard running, let session else { return }
        slot += 1
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let target = Http.withBuster(baseURL, key: "tl", value: "\(stamp)-\(slot)")

        var req = URLRequest(url: target)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("bytes=0-\(chunkBytes - 1)", forHTTPHeaderField: "Range")
        req.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        let task = session.dataTask(with: req)
        task.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = "HTTP \(http.statusCode)"
            let tid = dataTask.taskIdentifier
            queue.async { [weak self] in
                guard let self, self.running else { return }
                self.rejectedTasks.insert(tid)
                self.noteFailure(msg)
                self.onError(msg)
            }
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        counter.add(data.count)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        queue.async { [weak self] in
            guard let self, self.running else { return }
            let gen = self.generation

            // 本轮只要有新字节进来，就说明链路是通的：清零退避与失败计数
            let total = self.counter.total
            if total > self.progressMark {
                self.progressMark = total
                self.failures = 0
                self.lastFailure = ""
            }

            if self.rejectedTasks.remove(task.taskIdentifier) != nil {
                // 状态码错误已在 didReceive response 里记过一次失败
            } else if let error {
                let ns = error as NSError
                if !(ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled) {
                    let msg = error.localizedDescription
                    self.noteFailure(msg)
                    self.onError(msg)
                }
            }

            // 连续失败到阈值仍没有任何数据：节点不可用，停掉不再空转
            if self.failures >= self.threads * 3 && self.counter.total == self.progressMark {
                self.running = false
                self.generation += 1
                self.session?.invalidateAndCancel()
                self.session = nil
                self.onFatal(self.lastFailure.isEmpty ? "连接失败" : self.lastFailure)
                return
            }

            let delay: TimeInterval
            if self.failures == 0 {
                delay = 0.02
            } else {
                let rounds = self.failures / max(self.threads, 1)
                delay = min(0.05 * pow(2.0, Double(rounds)), 5.0)
            }
            self.queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.running, self.generation == gen else { return }
                self.launchTask()
            }
        }
    }

    private func noteFailure(_ msg: String) {
        failures += 1
        if !msg.isEmpty { lastFailure = msg }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.running else { return }
            self.running = false
            self.generation += 1
            self.rejectedTasks.removeAll()
            self.session?.invalidateAndCancel()
            self.session = nil
        }
    }
}

/// 上行泵：向接收端持续 POST 256KB 数据块。
///
/// 只统计服务端返回 2xx 的字节：4xx/5xx、超时、断网都不计入总流量，避免数字虚高；
/// 失败按指数退避重试（0.2s → 10s），并把错误回报给引擎提示。
final class UploadPump: @unchecked Sendable {

    private let counter: TrafficCounter
    private let url: URL
    private let threads: Int
    private let payload: Data
    private let onError: @Sendable (String) -> Void

    private let queue = DispatchQueue(label: "com.trafficlab.upload.pump")
    private var session: URLSession?
    private var running = false
    private var generation = 0
    private var failures = 0
    private var lastFailure = ""

    init(counter: TrafficCounter, url: URL, threads: Int, payloadSize: Int = 256 * 1024,
         onError: @escaping @Sendable (String) -> Void = { _ in }) {
        self.counter = counter
        self.url = url
        self.threads = min(max(threads, 1), 16)
        self.payload = Data(count: max(payloadSize, 1024))
        self.onError = onError
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.running else { return }
            self.running = true
            self.generation += 1
            self.failures = 0
            self.lastFailure = ""

            let config = URLSessionConfiguration.ephemeral
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.urlCache = nil
            config.httpMaximumConnectionsPerHost = 32
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 60

            self.session = URLSession(configuration: config)
            for _ in 0..<self.threads {
                self.send()
            }
        }
    }

    /// 只能在内部串行队列上调用
    private func send() {
        guard running, let session else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        req.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")

        let body = payload
        let gen = generation
        let task = session.uploadTask(with: req, from: body) { [weak self] _, response, error in
            guard let self else { return }
            let size = body.count
            let status = (response as? HTTPURLResponse)?.statusCode
            var ok = false
            var msg: String?
            if let error {
                let ns = error as NSError
                if !(ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled) {
                    msg = error.localizedDescription
                }
            } else if let status, (200...299).contains(status) {
                ok = true
            } else {
                msg = "HTTP \(status ?? 0)"
            }

            self.queue.async {
                guard self.running, self.generation == gen else { return }
                if ok {
                    self.counter.add(size)
                    self.failures = 0
                    self.lastFailure = ""
                } else if let msg {
                    self.failures += 1
                    self.lastFailure = msg
                    // 首轮每路报一次，之后每轮一次，避免刷屏
                    if self.failures % max(self.threads, 1) == 1 || self.threads == 1 {
                        self.onError(msg)
                    }
                }
                let delay: TimeInterval
                if ok {
                    delay = 0.02
                } else {
                    let rounds = self.failures / max(self.threads, 1)
                    delay = min(0.2 * pow(2.0, Double(rounds)), 10.0)
                }
                self.queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, self.running, self.generation == gen else { return }
                    self.send()
                }
            }
        }
        task.resume()
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.running else { return }
            self.running = false
            self.generation += 1
            self.session?.invalidateAndCancel()
            self.session = nil
        }
    }
}

/// 流量泵门面：下行 / 上行共用一个字节计数器。
final class TrafficPump: @unchecked Sendable {

    private let counter = TrafficCounter()
    private var download: DownloadPump?
    private var upload: UploadPump?

    var total: Int64 { counter.total }

    func startDownload(url: URL, threads: Int,
                       onError: @escaping @Sendable (String) -> Void = { _ in },
                       onFatal: @escaping @Sendable (String) -> Void = { _ in }) {
        stopDownload()
        let p = DownloadPump(counter: counter, url: url, threads: threads, onError: onError, onFatal: onFatal)
        download = p
        p.start()
    }

    func startUpload(url: URL, threads: Int,
                     onError: @escaping @Sendable (String) -> Void = { _ in }) {
        stopUpload()
        let p = UploadPump(counter: counter, url: url, threads: threads, onError: onError)
        upload = p
        p.start()
    }

    func stopDownload() {
        download?.stop()
        download = nil
    }

    func stopUpload() {
        upload?.stop()
        upload = nil
    }

    func stopAll() {
        stopDownload()
        stopUpload()
    }

    func reset() {
        stopAll()
        counter.reset()
    }
}
