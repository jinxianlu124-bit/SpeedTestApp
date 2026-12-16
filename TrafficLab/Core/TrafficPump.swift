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
final class DownloadPump: NSObject, URLSessionDataDelegate, @unchecked Sendable {

    private let counter: TrafficCounter
    private let baseURL: URL
    private let threads: Int
    private let chunkBytes: Int64 = 8 * 1024 * 1024
    private let onError: @Sendable (String) -> Void

    private let queue = DispatchQueue(label: "com.trafficlab.download.pump")
    private var session: URLSession?
    private var running = false
    private var generation = 0
    private var slot = 0

    init(counter: TrafficCounter, url: URL, threads: Int,
         onError: @escaping @Sendable (String) -> Void = { _ in }) {
        self.counter = counter
        self.baseURL = url
        self.threads = min(max(threads, 1), 32)
        self.onError = onError
        super.init()
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.running else { return }
            self.running = true
            self.generation += 1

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
            onError("HTTP \(http.statusCode)")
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
            if let error {
                let ns = error as NSError
                if !(ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled) {
                    self.onError(error.localizedDescription)
                }
            }
            let gen = self.generation
            self.queue.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self, self.running, self.generation == gen else { return }
                self.launchTask()
            }
        }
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

/// 上行泵：向接收端持续 POST 256KB 数据块。
final class UploadPump: @unchecked Sendable {

    private let counter: TrafficCounter
    private let url: URL
    private let threads: Int
    private let payload: Data

    private let queue = DispatchQueue(label: "com.trafficlab.upload.pump")
    private var session: URLSession?
    private var running = false
    private var generation = 0

    init(counter: TrafficCounter, url: URL, threads: Int, payloadSize: Int = 256 * 1024) {
        self.counter = counter
        self.url = url
        self.threads = min(max(threads, 1), 16)
        self.payload = Data(count: max(payloadSize, 1024))
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.running else { return }
            self.running = true
            self.generation += 1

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
            self.queue.async {
                guard self.running, self.generation == gen else { return }
                if error == nil || response != nil {
                    self.counter.add(size)
                }
                let delay: TimeInterval = error == nil ? 0.02 : 0.3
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

    func startDownload(url: URL, threads: Int, onError: @escaping @Sendable (String) -> Void = { _ in }) {
        stopDownload()
        let p = DownloadPump(counter: counter, url: url, threads: threads, onError: onError)
        download = p
        p.start()
    }

    func startUpload(url: URL, threads: Int) {
        stopUpload()
        let p = UploadPump(counter: counter, url: url, threads: threads)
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
