import Foundation

// MARK: - 运营商分组

enum OperatorGroup: String, CaseIterable, Identifiable {
    case cmcc
    case cucc
    case ctcc
    case cbn
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cmcc: return "中国移动"
        case .cucc: return "中国联通"
        case .ctcc: return "中国电信"
        case .cbn: return "中国广电"
        case .other: return "其他线路"
        }
    }

    static func of(_ key: String?) -> OperatorGroup {
        let k = (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return OperatorGroup(rawValue: k) ?? .other
    }
}

// MARK: - 节点

struct Node: Identifiable, Equatable, Hashable, Codable {
    var id: String
    var name: String
    var operatorKey: String
    var region: String
    var downloadUrl: String
    var uploadUrl: String?
    var builtin: Bool
    var enabled: Bool

    var group: OperatorGroup { OperatorGroup.of(operatorKey) }

    init(
        id: String,
        name: String,
        op: OperatorGroup,
        region: String = "",
        downloadUrl: String,
        uploadUrl: String? = nil,
        builtin: Bool = true,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.operatorKey = op.rawValue
        self.region = region
        self.downloadUrl = downloadUrl
        self.uploadUrl = uploadUrl
        self.builtin = builtin
        self.enabled = enabled
    }

    enum CodingKeys: String, CodingKey {
        case id, name
        case operatorKey = "operator"
        case region, downloadUrl, uploadUrl, builtin, enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawId = (try c.decodeIfPresent(String.self, forKey: .id) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if rawId.isEmpty {
            id = "node-\(Int(Date().timeIntervalSince1970 * 1000))"
        } else {
            id = rawId
        }
        let n = (try c.decodeIfPresent(String.self, forKey: .name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        name = n.isEmpty ? "未命名节点" : n
        let opKey = try c.decodeIfPresent(String.self, forKey: .operatorKey) ?? ""
        operatorKey = OperatorGroup.of(opKey).rawValue
        region = try c.decodeIfPresent(String.self, forKey: .region) ?? ""
        downloadUrl = try c.decodeIfPresent(String.self, forKey: .downloadUrl) ?? ""
        let up = (try c.decodeIfPresent(String.self, forKey: .uploadUrl) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        uploadUrl = up.isEmpty ? nil : up
        builtin = try c.decodeIfPresent(Bool.self, forKey: .builtin) ?? true
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }

    // MARK: 列表 JSON 编解码

    static func listFromJSON(_ text: String) -> [Node] {
        guard let data = text.data(using: .utf8) else { return [] }
        guard let list = try? JSONDecoder().decode([Node].self, from: data) else { return [] }
        return list.filter { !$0.downloadUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static func listToJSON(_ nodes: [Node]) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(nodes), let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }
}

// MARK: - 消耗状态与配置

enum ConsumePhase: Equatable {
    case idle
    case running
    case paused
    case done
}

struct ConsumeConfig: Equatable {
    var threads: Int = 8
    /// 目标流量，0 表示不限，手动停止才结束
    var targetBytes: Int64 = 0
    var doUpload: Bool = false
    /// 兜底上限，防止忘记停一直跑
    var maxDurationMs: Int64 = 12 * 60 * 60 * 1000
}

struct ConsumeState: Equatable {
    var phase: ConsumePhase = .idle
    var nodeId: String = ""
    var nodeName: String = ""
    var operatorLabel: String = ""
    var totalBytes: Int64 = 0
    var elapsedMs: Int64 = 0
    /// 瞬时速率（Mbps）
    var currentMbps: Double = 0
    /// 平均速率（Mbps）
    var avgMbps: Double = 0
    /// 峰值速率（Mbps）
    var peakMbps: Double = 0
    var targetBytes: Int64 = 0
    var activeThreads: Int = 0
    var message: String = ""

    var active: Bool { phase == .running || phase == .paused }
    var running: Bool { phase == .running }
    var paused: Bool { phase == .paused }
    var finished: Bool { phase == .done }
}

// MARK: - 消耗记录

struct ConsumeRecord: Identifiable, Equatable, Codable {
    var id: String { "\(timestamp)-\(nodeId)-\(bytes)" }
    var nodeId: String
    var nodeName: String
    /// 存储时键名与安卓一致，使用 "operator"
    var operatorKey: String
    var bytes: Int64
    var durationMs: Int64
    var avgMbps: Double
    var peakMbps: Double
    var timestamp: Int64

    enum CodingKeys: String, CodingKey {
        case nodeId, nodeName
        case operatorKey = "operator"
        case bytes, durationMs, avgMbps, peakMbps, timestamp
    }

    init(
        nodeId: String,
        nodeName: String,
        op: OperatorGroup,
        bytes: Int64,
        durationMs: Int64,
        avgMbps: Double,
        peakMbps: Double,
        timestamp: Int64
    ) {
        self.nodeId = nodeId
        self.nodeName = nodeName
        self.operatorKey = op.rawValue
        self.bytes = bytes
        self.durationMs = durationMs
        self.avgMbps = avgMbps
        self.peakMbps = peakMbps
        self.timestamp = timestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nodeId = try c.decodeIfPresent(String.self, forKey: .nodeId) ?? ""
        nodeName = try c.decodeIfPresent(String.self, forKey: .nodeName) ?? ""
        operatorKey = try c.decodeIfPresent(String.self, forKey: .operatorKey) ?? "other"
        bytes = try c.decodeIfPresent(Int64.self, forKey: .bytes) ?? 0
        durationMs = try c.decodeIfPresent(Int64.self, forKey: .durationMs) ?? 0
        avgMbps = try c.decodeIfPresent(Double.self, forKey: .avgMbps) ?? 0
        peakMbps = try c.decodeIfPresent(Double.self, forKey: .peakMbps) ?? 0
        timestamp = try c.decodeIfPresent(Int64.self, forKey: .timestamp) ?? 0
    }
}

// MARK: - 升级信息

struct UpdateInfo: Equatable {
    var versionCode: Int = 0
    var versionName: String = ""
    var changelog: String = ""
    var apkUrl: String = ""
    var iosUrl: String? = nil
    var iosVersionCode: Int? = nil
    var force: Bool = false
    var md5: String? = nil
    var sizeBytes: Int64 = 0

    /// iOS 端下载入口：优先 iosUrl，其次站点首页（避免在 iPhone 上下到 APK）
    var landingUrl: String {
        if let iosUrl, !iosUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return iosUrl
        }
        if !apkUrl.isEmpty, let u = URL(string: apkUrl), var comps = URLComponents(url: u, resolvingAgainstBaseURL: false) {
            comps.path = "/"
            comps.query = nil
            if let s = comps.url?.absoluteString { return s }
        }
        return SettingsStore.baseURL
    }
}

extension UpdateInfo: Decodable {
    enum CodingKeys: String, CodingKey {
        case versionCode, versionName, changelog, apkUrl, iosUrl, iosVersionCode, force, md5, sizeBytes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        versionCode = try c.decodeIfPresent(Int.self, forKey: .versionCode) ?? 0
        versionName = try c.decodeIfPresent(String.self, forKey: .versionName) ?? ""
        changelog = try c.decodeIfPresent(String.self, forKey: .changelog) ?? ""
        apkUrl = try c.decodeIfPresent(String.self, forKey: .apkUrl) ?? ""
        iosUrl = try c.decodeIfPresent(String.self, forKey: .iosUrl)
        iosVersionCode = try c.decodeIfPresent(Int.self, forKey: .iosVersionCode)
        force = try c.decodeIfPresent(Bool.self, forKey: .force) ?? false
        let m = try c.decodeIfPresent(String.self, forKey: .md5) ?? ""
        md5 = m.isEmpty ? nil : m
        sizeBytes = try c.decodeIfPresent(Int64.self, forKey: .sizeBytes) ?? 0
    }
}

// MARK: - 设置快照

struct SettingsSnapshot: Equatable {
    var remoteNodesUrl: String = ""
    var updateUrl: String = ""
    var threads: Int = 8
    var targetBytes: Int64 = 0
    var doUpload: Bool = false
    var currentNodeId: String = ""
    var backgroundKeepAlive: Bool = true
}
