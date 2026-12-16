import Foundation
import Combine
import UIKit

/// 消耗页网络信息卡的一屏数据
struct NetUi: Equatable {
    var status: NetStatus = NetStatus()
    /// 公网出口探测结果（IP + 归属运营商）
    var profile: IpProfile? = nil
    var loadingIp: Bool = false
    var ipError: String? = nil

    var publicIp: String? { profile?.ip }

    /// 出口运营商：真正在跑流量的那家。蜂窝下应与 SIM 一致，Wi-Fi 下就是宽带运营商。
    var egressOperator: String { profile?.operatorLabel ?? "" }

    /// 蜂窝网络下 SIM 运营商与出口运营商不一致 —— 通常意味着走了代理、VPN 或国际漫游。
    var operatorMismatch: Bool {
        guard status.isCellular else { return false }
        let sim = (status.operatorName ?? "").trimmingCharacters(in: .whitespaces)
        let out = (profile?.operatorLabel ?? "").trimmingCharacters(in: .whitespaces)
        guard !sim.isEmpty, !out.isEmpty else { return false }
        return !sim.contains(out) && !out.contains(sim)
    }
}

struct UpdateUi: Equatable {
    var checking: Bool = false
    var info: UpdateInfo? = nil
    var message: String? = nil
    var error: String? = nil
    var showSheet: Bool = false
}

/// 应用级状态与动作入口（对齐安卓 MainViewModel）。
@MainActor
final class AppModel: ObservableObject {

    let settings: SettingsStore
    let nodeRepo: NodeRepository
    let engine: ConsumeEngine
    private let records: RecordStore
    private let network: NetworkMonitor

    @Published private(set) var settingsState: SettingsSnapshot
    @Published private(set) var nodes: [Node] = []
    @Published private(set) var lastSync: String = ""
    @Published private(set) var state = ConsumeState()
    @Published private(set) var recordList: [ConsumeRecord] = []
    @Published private(set) var totalConsumed: Int64 = 0
    @Published var toast: String? = nil
    @Published var updateUi = UpdateUi()
    @Published private(set) var netUi = NetUi()

    private var bag = Set<AnyCancellable>()
    private var netKey: String = ""
    private var toastTask: Task<Void, Never>?
    private var ipTask: Task<Void, Never>?
    private var bootstrapped = false

    /// 当前选中的节点：优先用用户选的，失效则退到第一个可用节点
    var currentNode: Node? {
        if let picked = nodes.first(where: { $0.id == settingsState.currentNodeId && $0.enabled }) {
            return picked
        }
        return nodes.first(where: { $0.enabled })
    }

    var currentVersion: String { UpdateChecker.currentVersionName }
    var currentBuildNumber: Int { UpdateChecker.currentBuild }

    init() {
        let settings = SettingsStore()
        let records = RecordStore.shared
        self.settings = settings
        self.records = records
        self.nodeRepo = NodeRepository(settings: settings)
        self.engine = ConsumeEngine(records: records)
        self.network = NetworkMonitor()
        self.settingsState = settings.snapshot()
    }

    // MARK: 启动

    func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true
        bind()
        nodeRepo.load()
        reloadRecords()
        refreshPublicIp()
    }

    private func bind() {
        engine.$state
            .sink { [weak self] st in
                guard let self else { return }
                self.state = st
                self.handlePhase(st.phase)
            }
            .store(in: &bag)

        nodeRepo.$nodes
            .receive(on: RunLoop.main)
            .sink { [weak self] list in
                self?.nodes = list
            }
            .store(in: &bag)

        nodeRepo.$lastSync
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.lastSync = value
            }
            .store(in: &bag)

        network.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.netUi.status = status
                // 上网方式一变（Wi-Fi ↔ 移动数据），出口 IP 必然变化，自动重测一次。
                // 只认「类型 + 本机 IP」的变化，避免信号波动把探测刷爆。
                let key = status.type + "|" + (status.localIp ?? "")
                if self.netKey.isEmpty {
                    self.netKey = key
                } else if key != self.netKey {
                    self.netKey = key
                    self.refreshPublicIp()
                }
            }
            .store(in: &bag)
    }

    private func handlePhase(_ phase: ConsumePhase) {
        switch phase {
        case .running:
            UIApplication.shared.isIdleTimerDisabled = true
            if settings.backgroundKeepAlive {
                BackgroundKeeper.shared.start()
            }
        case .paused, .done, .idle:
            UIApplication.shared.isIdleTimerDisabled = false
            BackgroundKeeper.shared.stop()
            if phase == .done {
                reloadRecords()
            }
        }
    }

    // MARK: 网络信息

    func refreshNetwork() {
        network.refresh()
    }

    /// 探测公网出口 IP 与归属运营商。断网时直接清空，不发请求。
    func refreshPublicIp() {
        if netUi.loadingIp { return }

        if netUi.status.type == "无网络" {
            netUi.profile = nil
            netUi.ipError = nil
            return
        }

        netUi.loadingIp = true
        netUi.ipError = nil
        ipTask?.cancel()
        ipTask = Task { [weak self] in
            guard let self else { return }
            // 无论成功、失败还是被取消都必须复位，否则一次卡死会让刷新按钮永久失效
            defer { self.netUi.loadingIp = false }
            do {
                // 多个探测源串行，最坏情况也控制在 20 秒内
                let result = try await self.fetchProfileWithTimeout(20)
                if Task.isCancelled { return }
                self.netUi.profile = result
                self.netUi.ipError = nil
            } catch {
                if Task.isCancelled { return }
                // 失败就清空，宁可显示「—」也不留一个可能过期的运营商误导人
                self.netUi.profile = nil
                self.netUi.ipError = error.localizedDescription
            }
        }
    }

    private func fetchProfileWithTimeout(_ seconds: TimeInterval) async throws -> IpProfile {
        try await withThrowingTaskGroup(of: IpProfile.self) { group in
            group.addTask {
                try await PublicIpClient.fetch()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw NSError(domain: "trafficlab.ip", code: 2, userInfo: [NSLocalizedDescriptionKey: "探测超时"])
            }
            guard let first = try await group.next() else {
                throw NSError(domain: "trafficlab.ip", code: 3, userInfo: [NSLocalizedDescriptionKey: "获取失败"])
            }
            group.cancelAll()
            return first
        }
    }

    // MARK: 消耗控制

    func start() {
        guard let node = currentNode else {
            showToast("请先在节点页添加或启用一个节点")
            return
        }
        if settings.doUpload && (node.uploadUrl ?? "").isEmpty {
            showToast("该节点没配上上传地址，本轮只跑下行")
        }
        engine.start(node: node, config: settings.consumeConfig())
    }

    func pause() { engine.pause() }
    func resume() { engine.resume() }
    func finish() { engine.finish() }
    func reset() { engine.reset() }

    // MARK: 参数

    func selectNode(_ id: String) {
        settings.currentNodeId = id
        settingsState = settings.snapshot()
    }

    func setThreads(_ threads: Int) {
        settings.threads = threads
        settingsState = settings.snapshot()
    }

    func setTargetBytes(_ bytes: Int64) {
        settings.targetBytes = bytes
        settingsState = settings.snapshot()
    }

    func setDoUpload(_ enabled: Bool) {
        settings.doUpload = enabled
        settingsState = settings.snapshot()
        if enabled && (currentNode?.uploadUrl ?? "").isEmpty {
            showToast("当前节点没有上传地址，上行会被跳过")
        }
    }

    func setBackgroundKeepAlive(_ enabled: Bool) {
        settings.backgroundKeepAlive = enabled
        settingsState = settings.snapshot()
    }

    // MARK: 节点管理

    func refreshRemoteNodes() {
        let url = settings.remoteNodesUrl
        if url.isEmpty {
            showToast("请先在设置里填写云端节点地址")
            return
        }
        Task { [weak self] in
            guard let self else { return }
            do {
                let count = try await self.nodeRepo.refreshRemote(url: url)
                self.showToast("节点已更新，共 \(count) 个")
            } catch {
                self.showToast("同步失败：\(error.localizedDescription)")
            }
        }
    }

    func toggleNode(_ id: String, enabled: Bool) {
        nodeRepo.toggle(id: id, enabled: enabled)
    }

    func addCustomNode(_ node: Node) {
        nodeRepo.addCustom(node)
        selectNode(node.id)
        showToast("已添加节点 \(node.name)")
    }

    func removeNode(_ id: String) {
        nodeRepo.remove(id: id)
        showToast("已删除节点")
    }

    // MARK: 记录

    func reloadRecords() {
        Task { [weak self] in
            let list = await Task.detached(priority: .utility) {
                RecordStore.shared.history(limit: 30)
            }.value
            let total = await Task.detached(priority: .utility) {
                RecordStore.shared.totalBytes()
            }.value
            guard let self else { return }
            self.recordList = list
            self.totalConsumed = total
        }
    }

    func clearRecords() {
        records.clear()
        recordList = []
        totalConsumed = 0
        showToast("记录已清空")
    }

    // MARK: 设置与升级

    func saveSettings(remoteNodesUrl: String, updateUrl: String) {
        settings.remoteNodesUrl = remoteNodesUrl
        settings.updateUrl = updateUrl
        settingsState = settings.snapshot()
        showToast("设置已保存")
    }

    func checkUpdate() {
        if updateUi.checking { return }
        updateUi = UpdateUi(checking: true)
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await UpdateChecker.check(urlString: self.settings.updateUrl)
                if let info {
                    self.updateUi = UpdateUi(checking: false, info: info, showSheet: true)
                } else {
                    self.updateUi = UpdateUi(checking: false, message: "当前已是最新版本 \(UpdateChecker.currentVersionName)")
                }
            } catch {
                self.updateUi = UpdateUi(checking: false, error: error.localizedDescription)
            }
        }
    }

    func dismissUpdate() {
        updateUi = UpdateUi()
    }

    // MARK: Toast

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if Task.isCancelled { return }
            self?.toast = nil
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }
}
