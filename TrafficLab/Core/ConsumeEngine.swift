import Foundation
import Combine

/// 消耗引擎。三种结束方式：到量 / 到时 / 手动结束。
///
/// 状态机：IDLE → RUNNING ⇄ PAUSED → DONE。
/// 暂停不是销毁会话：停掉流量泵并冻结计时，已消耗字节与已运行时长都保留，继续时接着累加。
/// 这样就不会出现「停止后状态卡在 RUNNING、按钮变死键」的问题。
@MainActor
final class ConsumeEngine: ObservableObject {

    @Published private(set) var state = ConsumeState()

    private let pump = TrafficPump()
    private let records: RecordStore

    private var node: Node?
    private var config = ConsumeConfig()
    /// 累计运行时长，暂停期间不增长
    private var activeMs: Int64 = 0
    private var peakMbps: Double = 0
    private var ticker: Task<Void, Never>?
    /// 会话代号，防止上一轮的收尾覆盖新一轮状态
    private var epoch = 0
    private var lastTickAt = Date()
    private var lastTickBytes: Int64 = 0
    /// 最近一次上行失败时间，用于短暂提示后恢复为正常文案
    private var lastUploadErrorAt: Date?

    init(records: RecordStore) {
        self.records = records
    }

    // MARK: 控制

    func start(node: Node, config: ConsumeConfig) {
        guard !state.active else { return }
        epoch += 1
        self.node = node
        self.config = config
        pump.reset()
        activeMs = 0
        peakMbps = 0
        state = ConsumeState(
            phase: .running,
            nodeId: node.id,
            nodeName: node.name,
            operatorLabel: node.group.label,
            totalBytes: 0,
            elapsedMs: 0,
            currentMbps: 0,
            avgMbps: 0,
            peakMbps: 0,
            targetBytes: max(config.targetBytes, 0),
            activeThreads: config.threads,
            message: config.targetBytes > 0 ? "正在消耗，到达目标自动停止" : "正在消耗，手动结束才停"
        )
        startPumps()
        startTicker()
    }

    /// 暂停：停泵、冻结计时，数据保留。
    func pause() {
        guard state.phase == .running else { return }
        pump.stopAll()
        ticker?.cancel()
        ticker = nil
        state.totalBytes = pump.total
        state.elapsedMs = activeMs
        state.phase = .paused
        state.currentMbps = 0
        state.message = "已暂停，点「继续」接着跑"
    }

    /// 继续：沿用已消耗的量与已运行时长。
    func resume() {
        guard state.phase == .paused else { return }
        state.phase = .running
        state.message = "继续消耗中"
        startPumps()
        startTicker()
    }

    /// 结束：写一条记录，回到待机（实际上停在 DONE，可再开一轮）。
    func finish(reason: String = "手动结束") {
        guard state.active else { return }
        pump.stopAll()
        ticker?.cancel()
        ticker = nil
        commit(reason: reason)
    }

    func reset() {
        guard !state.active else { return }
        state = ConsumeState()
    }

    // MARK: 内部

    private func startPumps() {
        guard let node else { return }
        guard let downloadURL = URL(string: node.downloadUrl) else { return }

        // 下载失败：把原因显示在状态栏，避免界面只停在 0.0 MB 让人干等
        let onError: @Sendable (String) -> Void = { [weak self] msg in
            Task { @MainActor [weak self] in
                guard let self, self.state.phase == .running, self.pump.total == 0 else { return }
                self.state.message = "连接失败：\(msg)，请换一个节点"
            }
        }
        // 下载连续失败达到阈值：不再空转，直接结束本轮并说明原因
        let onFatal: @Sendable (String) -> Void = { [weak self] msg in
            Task { @MainActor [weak self] in
                guard let self, self.state.phase == .running, self.pump.total == 0 else { return }
                self.finish(reason: "下载失败（\(msg)），请检查节点或更换节点")
            }
        }
        pump.startDownload(url: downloadURL, threads: config.threads, onError: onError, onFatal: onFatal)

        // 上行失败（服务端返回非 2xx 等）：短暂提示，不计入流量
        let onUploadError: @Sendable (String) -> Void = { [weak self] msg in
            Task { @MainActor [weak self] in
                guard let self, self.state.phase == .running else { return }
                self.lastUploadErrorAt = Date()
                self.state.message = "上行失败：\(msg)，请检查上传地址"
            }
        }
        if config.doUpload, let up = node.uploadUrl, !up.isEmpty,
           let uploadURL = URL(string: SettingsStore.resolveUploadURL(up)) {
            pump.startUpload(url: uploadURL, threads: config.threads, onError: onUploadError)
        }
    }

    private var runningMessage: String {
        config.targetBytes > 0 ? "正在消耗，到达目标自动停止" : "正在消耗，手动结束才停"
    }

    private func startTicker() {
        let myEpoch = epoch
        ticker?.cancel()
        lastTickAt = Date()
        lastTickBytes = pump.total
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if Task.isCancelled { break }
                guard let self else { break }
                if myEpoch != self.epoch { break }
                if self.state.phase != .running { continue }
                self.tick()
            }
        }
    }

    private func tick() {
        let now = Date()
        let dt = max(now.timeIntervalSince(lastTickAt), 0.001)
        lastTickAt = now
        let total = pump.total
        let delta = max(total - lastTickBytes, 0)
        lastTickBytes = total
        activeMs += Int64(dt * 1000)
        let instant = Double(delta) * 8.0 / dt / 1_000_000.0
        if instant > peakMbps { peakMbps = instant }

        state.totalBytes = total
        state.elapsedMs = activeMs
        state.currentMbps = instant
        state.avgMbps = avgOf(total)
        state.peakMbps = peakMbps
        if total > 0 && state.message.hasPrefix("连接失败") {
            state.message = runningMessage
        }
        if state.message.hasPrefix("上行失败"), let t = lastUploadErrorAt,
           Date().timeIntervalSince(t) > 3 {
            state.message = runningMessage
        }

        if config.targetBytes > 0 && total >= config.targetBytes {
            pump.stopAll()
            ticker?.cancel()
            ticker = nil
            commit(reason: "已达目标流量")
            return
        }
        if activeMs >= config.maxDurationMs {
            pump.stopAll()
            ticker?.cancel()
            ticker = nil
            commit(reason: "已达时长上限")
        }
    }

    private func commit(reason: String) {
        let total = pump.total
        let elapsed = activeMs
        let avg = avgOf(total)
        let finishedNode = node

        state.phase = .done
        state.totalBytes = total
        state.elapsedMs = elapsed
        state.currentMbps = 0
        state.avgMbps = avg
        state.peakMbps = peakMbps
        state.activeThreads = 0
        state.message = "\(reason)，本次消耗 \(formatBytes(total))"

        guard total > 0, let finishedNode else { return }
        let record = ConsumeRecord(
            nodeId: finishedNode.id,
            nodeName: finishedNode.name,
            op: finishedNode.group,
            bytes: total,
            durationMs: elapsed,
            avgMbps: avg,
            peakMbps: peakMbps,
            timestamp: Int64(Date().timeIntervalSince1970 * 1000)
        )
        records.append(record)
    }

    private func avgOf(_ total: Int64) -> Double {
        guard activeMs > 0 else { return 0 }
        return Double(total) * 8.0 / (Double(activeMs) / 1000.0) / 1_000_000.0
    }
}
