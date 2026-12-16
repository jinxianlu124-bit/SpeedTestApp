import Foundation
import Network
import CoreTelephony
import Combine

/// 当前网络快照：类型、蜂窝代际、运营商、本机地址。
struct NetStatus: Equatable {
    /// Wi-Fi / 移动数据 / 以太网 / VPN / 无网络
    var type: String = "未知"
    /// 5G / 4G / 3G / 2G
    var generation: String? = nil
    /// 蜂窝网络下的运营商（注册网络）
    var operatorName: String? = nil
    /// SIM 卡运营商
    var simOperator: String? = nil
    /// 本机 IPv4
    var localIp: String? = nil
    var isWifi: Bool = false
    var isCellular: Bool = false
    var isEthernet: Bool = false

    /// 网络类型合并代际，例如「移动数据 · 5G」
    var typeLabel: String {
        if let g = generation, !g.isEmpty { return "\(type) · \(g)" }
        return type
    }

    /// 蜂窝运营商：只在蜂窝数据下有意义；Wi-Fi 下返回空，交给出口 IP 归属回答。
    var cellularLabel: String {
        if isWifi || isEthernet { return "" }
        let net = (operatorName ?? "").trimmingCharacters(in: .whitespaces)
        let sim = (simOperator ?? "").trimmingCharacters(in: .whitespaces)
        if !net.isEmpty && !sim.isEmpty && net != sim { return "\(net)（SIM \(sim)）" }
        if !net.isEmpty { return net }
        if !sim.isEmpty { return "\(sim)（SIM）" }
        return ""
    }
}

/// 监听系统网络变化（NWPathMonitor），并周期性刷新蜂窝代际。
final class NetworkMonitor: ObservableObject {

    @Published private(set) var status = NetStatus()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.trafficlab.netmonitor")
    private var timer: Timer?
    private var lastPath: NWPath?

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastPath = path
                self.refresh()
            }
        }
        monitor.start(queue: queue)
        DispatchQueue.main.async { [weak self] in
            self?.startTimer()
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
        monitor.cancel()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.status.isCellular {
                self.refresh()
            }
        }
    }

    /// 重读一次本地网络状态（不发网络请求）。
    func refresh() {
        var s = NetStatus()
        let carrier = NetworkMonitor.carrierInfo()
        s.simOperator = carrier.sim

        if let path = lastPath {
            let wifi = path.usesInterfaceType(.wifi)
            let cell = path.usesInterfaceType(.cellular)
            let wired = path.usesInterfaceType(.wiredEthernet)
            let other = path.usesInterfaceType(.other)

            if path.status != .satisfied {
                s.type = "无网络"
            } else if wifi {
                s.type = "Wi-Fi"
                s.isWifi = true
            } else if cell {
                s.type = "移动数据"
                s.isCellular = true
            } else if wired {
                s.type = "以太网"
                s.isEthernet = true
            } else if other {
                s.type = "VPN / 其他"
            } else {
                s.type = "其他"
            }

            if s.isCellular {
                s.generation = NetworkMonitor.cellularGeneration()
                s.operatorName = carrier.name
            }
            s.localIp = NetworkMonitor.localIPv4(preferCellular: s.isCellular)
        } else {
            s.type = "未知"
        }

        if s != status {
            status = s
        }
    }

    // MARK: 蜂窝代际

    private static func cellularGeneration() -> String? {
        let info = CTTelephonyNetworkInfo()
        let tech: String?
        if #available(iOS 16.0, *) {
            tech = info.serviceCurrentRadioAccessTechnology?.values.first
        } else {
            tech = info.currentRadioAccessTechnology
        }
        guard let t = tech else { return nil }
        switch t {
        case CTRadioAccessTechnologyNR, CTRadioAccessTechnologyNRNSA:
            return "5G"
        case CTRadioAccessTechnologyLTE:
            return "4G"
        case CTRadioAccessTechnologyWCDMA,
             CTRadioAccessTechnologyHSDPA,
             CTRadioAccessTechnologyHSUPA,
             CTRadioAccessTechnologyCDMAEVDORev0,
             CTRadioAccessTechnologyCDMAEVDORevA,
             CTRadioAccessTechnologyCDMAEVDORevB,
             CTRadioAccessTechnologyeHRPD:
            return "3G"
        case CTRadioAccessTechnologyGPRS,
             CTRadioAccessTechnologyEdge,
             CTRadioAccessTechnologyCDMA1x:
            return "2G"
        default:
            return nil
        }
    }

    // MARK: 运营商

    private static let operatorMap: [String: String] = [
        "46000": "中国移动", "46002": "中国移动", "46004": "中国移动", "46007": "中国移动", "46008": "中国移动",
        "46001": "中国联通", "46006": "中国联通", "46009": "中国联通", "46010": "中国联通",
        "46003": "中国电信", "46005": "中国电信", "46011": "中国电信", "46012": "中国电信",
        "46015": "中国广电", "46020": "中国铁通"
    ]

    /// iOS 16+ 起运营商名称对第三方应用逐步收紧，可能拿不到；拿不到时返回 nil，由 IP 归属兜底。
    private static func carrierInfo() -> (name: String?, sim: String?) {
        let info = CTTelephonyNetworkInfo()
        var name: String?
        var code: String?
        if let providers = info.serviceSubscriberCellularProviders {
            for (_, carrier) in providers {
                let n = (carrier.carrierName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let mcc = carrier.mobileCountryCode ?? ""
                let mnc = carrier.mobileNetworkCode ?? ""
                let c = mcc + mnc
                if !n.isEmpty && n != "--" { name = n }
                if c.count >= 5 && code == nil { code = c }
            }
        }
        var mapped: String?
        if let code, let hit = operatorMap[String(code.prefix(5))] {
            mapped = hit
        }
        let sim = mapped ?? name
        return (sim, sim)
    }

    // MARK: 本机 IP

    private static func localIPv4(preferCellular: Bool) -> String? {
        let list = ipv4Addresses()
        if preferCellular, let cellular = list.first(where: { $0.name.hasPrefix("pdp_ip") }) {
            return cellular.ip
        }
        if let wifi = list.first(where: { $0.name.hasPrefix("en") }) {
            return wifi.ip
        }
        if let cellular = list.first(where: { $0.name.hasPrefix("pdp_ip") }) {
            return cellular.ip
        }
        return list.first?.ip
    }

    private static func ipv4Addresses() -> [(name: String, ip: String)] {
        var results: [(name: String, ip: String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return results }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            if let addr = cur.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) == IFF_UP,
               (flags & IFF_LOOPBACK) == 0 {
                let name = String(cString: cur.pointee.ifa_name)
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let len = socklen_t(addr.pointee.sa_len)
                if getnameinfo(addr, len, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                        results.append((name, ip))
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return results
    }
}
