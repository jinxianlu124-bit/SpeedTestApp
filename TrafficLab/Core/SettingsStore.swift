import Foundation

/// 本地设置存储（UserDefaults），键名与语义对齐安卓 SettingsStore。
final class SettingsStore {

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let nodesUrl = "tl_nodes_url"
        static let updateUrl = "tl_update_url"
        static let threads = "tl_threads"
        static let target = "tl_target_bytes"
        static let upload = "tl_upload"
        static let node = "tl_current_node"
        static let keepAlive = "tl_bg_keepalive"
        static let flagPrefix = "tl_flag_"
    }

    // MARK: 内置服务端点（与安卓版一致）

    static let baseURL = "https://trafficlab-upload.app.workbuddy.host"
    static let sharecode = "BA5VVZVFQQ"
    static let defaultUpdateURL = "\(baseURL)/version.json?sharecode=\(sharecode)"
    static let defaultNodesURL = "\(baseURL)/nodes.json?sharecode=\(sharecode)"
    static let ipURL = "\(baseURL)/ip?sharecode=\(sharecode)"

    // MARK: 配置项

    var remoteNodesUrl: String {
        get { (defaults.string(forKey: Keys.nodesUrl) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.nodesUrl) }
    }

    /// 升级检查地址：空串一律回落到内置源（旧版本落过空串的坑在 iOS 端同样规避）。
    var updateUrl: String {
        get {
            let v = (defaults.string(forKey: Keys.updateUrl) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? SettingsStore.defaultUpdateURL : v
        }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.updateUrl) }
    }

    var threads: Int {
        get {
            let v = defaults.integer(forKey: Keys.threads)
            if v == 0 { return 8 }
            return min(max(v, 1), 32)
        }
        set { defaults.set(min(max(newValue, 1), 32), forKey: Keys.threads) }
    }

    /// 目标流量（字节），0 表示不限
    var targetBytes: Int64 {
        get { Int64(max(defaults.integer(forKey: Keys.target), 0)) }
        set { defaults.set(Int(max(newValue, 0)), forKey: Keys.target) }
    }

    var doUpload: Bool {
        get { defaults.bool(forKey: Keys.upload) }
        set { defaults.set(newValue, forKey: Keys.upload) }
    }

    var currentNodeId: String {
        get { defaults.string(forKey: Keys.node) ?? "" }
        set { defaults.set(newValue, forKey: Keys.node) }
    }

    /// 后台保活（静音音频），默认开启
    var backgroundKeepAlive: Bool {
        get {
            if defaults.object(forKey: Keys.keepAlive) == nil { return true }
            return defaults.bool(forKey: Keys.keepAlive)
        }
        set { defaults.set(newValue, forKey: Keys.keepAlive) }
    }

    // MARK: 节点开关（单独存，升级覆盖内置节点时保留用户选择）

    func nodeEnabledFlag(_ id: String) -> Bool? {
        let key = Keys.flagPrefix + id
        guard defaults.object(forKey: key) != nil else { return nil }
        return defaults.bool(forKey: key)
    }

    func setNodeEnabledFlag(_ id: String, _ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.flagPrefix + id)
    }

    // MARK: 快照

    func snapshot() -> SettingsSnapshot {
        return SettingsSnapshot(
            remoteNodesUrl: remoteNodesUrl,
            updateUrl: updateUrl,
            threads: threads,
            targetBytes: targetBytes,
            doUpload: doUpload,
            currentNodeId: currentNodeId,
            backgroundKeepAlive: backgroundKeepAlive
        )
    }

    func save(_ s: SettingsSnapshot) {
        remoteNodesUrl = s.remoteNodesUrl
        updateUrl = s.updateUrl
        threads = s.threads
        targetBytes = s.targetBytes
        doUpload = s.doUpload
        currentNodeId = s.currentNodeId
        backgroundKeepAlive = s.backgroundKeepAlive
    }

    func consumeConfig() -> ConsumeConfig {
        return ConsumeConfig(threads: threads, targetBytes: targetBytes, doUpload: doUpload)
    }
}
