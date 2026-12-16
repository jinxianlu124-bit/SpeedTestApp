import Foundation
import Combine

/// 节点仓库。
///
/// 合并优先级：内置 assets（基础） < 云端下发（同 id 覆盖） < 用户自建。
/// 开关状态单独存 UserDefaults，这样升级 App 时内置节点更新了，
/// 用户之前关掉的节点仍然是关的，但新增的内置节点能正常出现。
@MainActor
final class NodeRepository: ObservableObject {

    @Published private(set) var nodes: [Node] = []
    @Published private(set) var lastSync: String = ""

    private let settings: SettingsStore
    private let fileManager = FileManager.default

    init(settings: SettingsStore) {
        self.settings = settings
    }

    // MARK: 存储位置

    private var supportDirectory: URL {
        let fm = FileManager.default
        if let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            return dir
        }
        return fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    private var cacheURL: URL { supportDirectory.appendingPathComponent("nodes_cache.json") }
    private var customURL: URL { supportDirectory.appendingPathComponent("nodes_custom.json") }

    // MARK: 加载与合并

    func load() {
        var merged: [String: Node] = [:]
        var order: [String] = []

        func putNew(_ node: Node) {
            if merged[node.id] == nil { order.append(node.id) }
            merged[node.id] = node
        }

        for node in readBundled() {
            putNew(node)
        }

        // 云端下发过的节点以云端为准（地址可能变），但仍保留本地开关
        for remote in readCache() {
            if let builtin = merged[remote.id] {
                var n = builtin
                if !remote.name.isEmpty { n.name = remote.name }
                n.operatorKey = remote.operatorKey
                if !remote.region.isEmpty { n.region = remote.region }
                if !remote.downloadUrl.isEmpty { n.downloadUrl = remote.downloadUrl }
                if let up = remote.uploadUrl { n.uploadUrl = up }
                merged[n.id] = n
            } else {
                putNew(remote)
            }
        }

        for custom in readCustom() {
            if merged[custom.id] == nil { order.append(custom.id) }
            merged[custom.id] = custom
        }

        nodes = order.compactMap { id in
            guard var n = merged[id] else { return nil }
            if let flag = settings.nodeEnabledFlag(n.id) {
                n.enabled = flag
            }
            return n
        }
    }

    // MARK: 云端同步

    func refreshRemote(url: String) async throws -> Int {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "trafficlab.nodes", code: 1, userInfo: [NSLocalizedDescriptionKey: "请先在设置里填写云端节点地址"])
        }
        guard let u = URL(string: trimmed) else {
            throw NSError(domain: "trafficlab.nodes", code: 2, userInfo: [NSLocalizedDescriptionKey: "节点地址无效"])
        }
        let text = try await Http.getString(u, timeout: 12)
        let remote = Node.listFromJSON(text).map { node -> Node in
            var n = node
            n.builtin = true
            return n
        }
        guard !remote.isEmpty else {
            throw NSError(domain: "trafficlab.nodes", code: 3, userInfo: [NSLocalizedDescriptionKey: "云端节点列表为空"])
        }
        let json = Node.listToJSON(remote)
        try? json.write(to: cacheURL, atomically: true, encoding: .utf8)
        load()

        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd HH:mm"
        lastSync = df.string(from: Date())
        return nodes.count
    }

    // MARK: 开关 / 自建 / 删除

    func toggle(id: String, enabled: Bool) {
        settings.setNodeEnabledFlag(id, enabled)
        nodes = nodes.map { node in
            guard node.id == id else { return node }
            var n = node
            n.enabled = enabled
            return n
        }
    }

    func addCustom(_ node: Node) {
        var n = node
        n.builtin = false
        nodes.removeAll { $0.id == n.id }
        nodes.append(n)
        persistCustom()
    }

    func remove(id: String) {
        guard let target = nodes.first(where: { $0.id == id }), !target.builtin else { return }
        nodes.removeAll { $0.id == id }
        persistCustom()
    }

    // MARK: 读写文件

    private func persistCustom() {
        let custom = nodes.filter { !$0.builtin }
        try? Node.listToJSON(custom).write(to: customURL, atomically: true, encoding: .utf8)
    }

    private func readBundled() -> [Node] {
        guard let url = Bundle.main.url(forResource: "nodes", withExtension: "json"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return Node.listFromJSON(text)
    }

    private func readCache() -> [Node] {
        guard let text = try? String(contentsOf: cacheURL, encoding: .utf8), !text.isEmpty else {
            return []
        }
        return Node.listFromJSON(text)
    }

    private func readCustom() -> [Node] {
        guard let text = try? String(contentsOf: customURL, encoding: .utf8) else {
            return []
        }
        return Node.listFromJSON(text)
    }
}
