import Foundation

/// 一次出口探测的结果：公网 IP + 归属运营商。
///
/// 不同上网方式下，这个运营商才是“当前真正在用的那家”：
/// - 移动数据：应与你 SIM 卡运营商一致
/// - Wi-Fi：是宽带的运营商，跟手机卡无关
struct IpProfile: Equatable {
    var ip: String
    /// 已映射成中文（中国电信 / 中国联通 / 中国移动 …），映射不到是原始 ISP 名
    var isp: String? = nil
    var ispRaw: String? = nil
    var asn: String? = nil
    var asName: String? = nil
    var country: String? = nil
    var region: String? = nil
    var city: String? = nil
    /// 该出口 IP 属于移动网络（蜂窝）。Wi-Fi 下为 true 说明可能是手机热点 / CPE
    var mobile: Bool = false
    var proxy: Bool = false
    /// ok / private / fail
    var lookup: String = "fail"
    /// 这次结果来自哪个探测源，便于排查
    var source: String = ""
    /// IP 取自服务端看到的请求来源，可能被代理改写，结果不可信
    var untrusted: Bool = false

    var operatorLabel: String {
        if let isp, !isp.isEmpty { return isp }
        if let ispRaw, !ispRaw.isEmpty { return ispRaw }
        return ""
    }

    /// 归属地：广东 广州
    var locationLabel: String {
        let r = (region ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let c = (city ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if r.isEmpty && c.isEmpty { return "" }
        if c.isEmpty { return r }
        if r.isEmpty { return c }
        return "\(r) \(c)"
    }

    /// ASN 与网络名，例如 AS4134 · CHINANET BACKBONE
    var asLabel: String {
        let a = (asn ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let n = (asName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty && n.isEmpty { return "" }
        if n.isEmpty { return a }
        if a.isEmpty { return n }
        return "\(a) · \(n)"
    }

    var hasGeo: Bool { !operatorLabel.isEmpty }
}

/// 公网出口探测。
///
/// 关键点：不能依赖服务端看到的请求来源。服务端跑在反向代理后面时，
/// `x-forwarded-for` 最左端可能是网关节点而非真实客户端，导致所有请求
/// 都拿到同一个地址、运营商永远显示同一家。
///
/// 所以客户端直连多个公开 IP 源，拿到的是自己这一跳的真实出口；
/// 归属信息优先用源自带的，缺失时再让自家服务端按 IP 反查。
enum PublicIpClient {

    private static let ipv4Pattern = "\\b(\\d{1,3}(?:\\.\\d{1,3}){3})\\b"
    private static let ipv6Pattern = "\\b([0-9a-fA-F]{0,4}(?::[0-9a-fA-F]{0,4}){2,7})\\b"

    private static let operatorHints: [(String, String)] = [
        ("联通", "中国联通"),
        ("电信", "中国电信"),
        ("移动", "中国移动"),
        ("广电", "中国广电"),
        ("铁通", "中国铁通"),
        ("教育网", "中国教育网"),
        ("鹏博士", "鹏博士"),
        ("长城宽带", "长城宽带")
    ]

    /// 部分 IP 站会拒绝非浏览器 UA，探测请求统一带上常见的移动端 UA
    private static let probeHeaders = [
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        "Accept": "text/html,application/json,*/*"
    ]

    /// 依次尝试多个探测源，任一成功即返回；全部失败才抛异常，异常里带上每个源的失败原因。
    static func fetch(serverURL: String? = SettingsStore.ipURL, timeout: TimeInterval = 6) async throws -> IpProfile {
        var errors: [String] = []

        do {
            return try await fromIpip(timeout: timeout)
        } catch {
            errors.append("ipip: \(error.localizedDescription)")
        }

        do {
            return try await fromPlainIp(name: "3322", urlString: "https://ip.3322.net", serverURL: serverURL, timeout: timeout)
        } catch {
            errors.append("3322: \(error.localizedDescription)")
        }

        do {
            return try await fromPlainIp(name: "ipify", urlString: "https://api64.ipify.org?format=json", serverURL: serverURL, timeout: timeout)
        } catch {
            errors.append("ipify: \(error.localizedDescription)")
        }

        do {
            return try await fromIpinfo(timeout: timeout)
        } catch {
            errors.append("ipinfo: \(error.localizedDescription)")
        }

        // 最后兜底：服务端看到的来源地址，可能已被代理改写，标记为不可信
        do {
            return try await fromServer(serverURL, timeout: timeout)
        } catch {
            errors.append("server: \(error.localizedDescription)")
        }

        throw NSError(
            domain: "trafficlab.ip",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "出口探测失败：\(errors.joined(separator: "；"))"]
        )
    }

    // MARK: 各探测源

    /// 源一：ipip.net，一次返回 IP + 地区 + 运营商，国内节点快
    private static func fromIpip(timeout: TimeInterval) async throws -> IpProfile {
        guard let url = URL(string: "https://myip.ipip.net") else { throw HttpError.badURL }
        let text = try await Http.getString(url, timeout: timeout, headers: probeHeaders)
        guard let ip = findIp(in: text) else {
            throw NSError(domain: "trafficlab.ip", code: 11, userInfo: [NSLocalizedDescriptionKey: "未解析到 IP"])
        }

        var tail = ""
        if let r = text.range(of: "来自于：") {
            tail = String(text[r.upperBound...])
        } else if let r = text.range(of: "来自于:") {
            tail = String(text[r.upperBound...])
        }
        tail = tail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tail.isEmpty else {
            throw NSError(domain: "trafficlab.ip", code: 12, userInfo: [NSLocalizedDescriptionKey: "返回内容不是预期格式"])
        }

        let parts = tail.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\u{3000}" }).map(String.init)
        // 末段若命中运营商关键词则取出，其余按「国家 省 市」对齐
        let last = parts.last ?? ""
        var opFromTail: String?
        for (keyword, name) in operatorHints where last.contains(keyword) {
            opFromTail = name
            break
        }
        let geoParts = opFromTail != nil ? Array(parts.dropLast()) : parts
        let country = geoParts.count > 0 ? geoParts[0] : nil
        let region = geoParts.count > 1 ? geoParts[1] : nil
        let city = geoParts.count > 2 ? geoParts[2] : nil

        return IpProfile(
            ip: ip,
            isp: opFromTail,
            ispRaw: nil,
            country: country,
            region: region,
            city: city,
            lookup: (opFromTail != nil || region != nil) ? "ok" : "fail",
            source: "ipip.net"
        )
    }

    /// 源二 / 三：只返回纯 IP（或 {"ip":...}），归属交给自家服务端反查
    private static func fromPlainIp(name: String, urlString: String, serverURL: String?, timeout: TimeInterval) async throws -> IpProfile {
        guard let url = URL(string: urlString) else { throw HttpError.badURL }
        let text = try await Http.getString(url, timeout: timeout, headers: probeHeaders)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        var ip: String?
        if trimmed.hasPrefix("{") {
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                ip = (obj["ip"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } else {
            ip = findIp(in: text)
        }
        guard let ip, !ip.isEmpty else {
            throw NSError(domain: "trafficlab.ip", code: 13, userInfo: [NSLocalizedDescriptionKey: "未解析到 IP"])
        }
        return try await enrich(ip: ip, serverURL: serverURL, timeout: timeout, name: name)
    }

    /// 源四：ipinfo，自带 ASN 与 org，可按关键字映射运营商
    private static func fromIpinfo(timeout: TimeInterval) async throws -> IpProfile {
        guard let url = URL(string: "https://ipinfo.io/json") else { throw HttpError.badURL }
        let text = try await Http.getString(url, timeout: timeout, headers: probeHeaders)
        guard let data = text.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "trafficlab.ip", code: 14, userInfo: [NSLocalizedDescriptionKey: "返回格式错误"])
        }
        let ip = (o["ip"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !ip.isEmpty else {
            throw NSError(domain: "trafficlab.ip", code: 15, userInfo: [NSLocalizedDescriptionKey: "未返回 IP"])
        }

        let org = (o["org"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let asn = firstMatch("AS\\d+", in: org)
        let asName = org.replacingOccurrences(of: "^AS\\d+\\s*", with: "", options: .regularExpression)
        let isp = normalizeIsp(asName) ?? normalizeIsp(org)

        return IpProfile(
            ip: ip,
            isp: isp,
            ispRaw: asName.isEmpty ? (org.isEmpty ? nil : org) : asName,
            asn: asn,
            asName: asName.isEmpty ? nil : asName,
            country: trimmedOrNil(o["country"] as? String),
            region: trimmedOrNil(o["region"] as? String),
            city: trimmedOrNil(o["city"] as? String),
            lookup: (isp != nil || asn != nil) ? "ok" : "fail",
            source: "ipinfo.io"
        )
    }

    /// 兜底：服务端按请求来源判断，可能不准
    private static func fromServer(_ urlString: String?, timeout: TimeInterval) async throws -> IpProfile {
        guard let urlString, !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "trafficlab.ip", code: 18, userInfo: [NSLocalizedDescriptionKey: "未配置内置服务端密钥，跳过"])
        }
        let busted = Http.withBuster(urlString, key: "t", value: "\(Int(Date().timeIntervalSince1970 * 1000))")
        guard let url = URL(string: busted) else { throw HttpError.badURL }
        let text = try await Http.getString(url, timeout: timeout, headers: probeHeaders)
        guard let data = text.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "trafficlab.ip", code: 16, userInfo: [NSLocalizedDescriptionKey: "返回格式错误"])
        }
        let profile = profileFrom(dict: o, source: "server")
        guard !profile.ip.isEmpty else {
            throw NSError(domain: "trafficlab.ip", code: 17, userInfo: [NSLocalizedDescriptionKey: "服务端未返回 IP"])
        }
        var p = profile
        p.untrusted = true
        return p
    }

    /// 拿到 IP 后请自家服务端查归属（query 模式，不看请求来源）
    private static func enrich(ip: String, serverURL: String?, timeout: TimeInterval, name: String) async throws -> IpProfile {
        var base = IpProfile(ip: ip, lookup: "fail", source: name)
        if let serverURL, let url = URL(string: Http.withBuster(serverURL, key: "query", value: ip)) {
            let busted = Http.withBuster(url, key: "t", value: "\(Int(Date().timeIntervalSince1970 * 1000))")
            if let text = try? await Http.getString(busted, timeout: timeout, headers: probeHeaders),
               let data = text.data(using: .utf8),
               let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let parsed = profileFrom(dict: o, source: name)
                if parsed.hasGeo {
                    base.isp = parsed.isp
                    base.ispRaw = parsed.ispRaw
                    base.asn = parsed.asn
                    base.asName = parsed.asName
                    base.country = parsed.country ?? base.country
                    base.region = parsed.region ?? base.region
                    base.city = parsed.city ?? base.city
                    base.mobile = parsed.mobile
                    base.proxy = parsed.proxy
                    base.lookup = parsed.lookup
                    base.source = name
                    base.untrusted = false
                }
            }
        }
        // 归属查不到也不影响显示 IP
        return base
    }

    // MARK: 解析与规范化

    private static func profileFrom(dict o: [String: Any], source: String) -> IpProfile {
        func str(_ key: String) -> String? {
            if let s = o[key] as? String {
                return trimmedOrNil(s)
            }
            if let n = o[key] as? NSNumber {
                return n.stringValue
            }
            return nil
        }
        func flag(_ key: String) -> Bool {
            if let b = o[key] as? Bool { return b }
            if let n = o[key] as? NSNumber { return n.boolValue }
            return false
        }
        return IpProfile(
            ip: str("ip") ?? "",
            isp: str("isp"),
            ispRaw: str("ispRaw"),
            asn: str("asn"),
            asName: str("asName"),
            country: str("country"),
            region: str("region"),
            city: str("city"),
            mobile: flag("mobile"),
            proxy: flag("proxy"),
            lookup: str("lookup") ?? "fail",
            source: source
        )
    }

    private static func trimmedOrNil(_ raw: String?) -> String? {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    /// 从任意文本里取第一个 IPv4，取不到再试 IPv6
    private static func findIp(in text: String) -> String? {
        return firstMatch(ipv4Pattern, in: text) ?? firstMatch(ipv6Pattern, in: text)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let m = re.firstMatch(in: text, range: range), let r = Range(m.range, in: text) else { return nil }
        return String(text[r])
    }

    /// 中文简称与英文 org 名映射到统一运营商名
    private static func normalizeIsp(_ raw: String?) -> String? {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        for (keyword, name) in operatorHints where s.contains(keyword) {
            return name
        }
        let l = s.lowercased()
        if l.contains("chinanet") || l.contains("telecom") { return "中国电信" }
        if l.contains("unicom") { return "中国联通" }
        if l.contains("cmnet") || l.contains("china mobile") || l.contains("cmcc") { return "中国移动" }
        if l.contains("broadcast") { return "中国广电" }
        if l.contains("cernet") { return "中国教育网" }
        if l.contains("tietong") { return "中国铁通" }
        return s
    }
}
