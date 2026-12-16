import Foundation

enum HttpError: LocalizedError {
    case badStatus(Int)
    case badURL
    case empty

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            return "HTTP \(code)"
        case .badURL:
            return "地址无效"
        case .empty:
            return "返回内容为空"
        }
    }
}

/// 极简 HTTP 工具，不引入第三方依赖。
enum Http {

    static let userAgent = "TrafficLab-iOS/1.0.1"

    static func getString(
        _ url: URL,
        timeout: TimeInterval = 10,
        headers: [String: String] = [:]
    ) async throws -> String {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HttpError.badStatus(http.statusCode)
        }
        guard !data.isEmpty else { throw HttpError.empty }
        return String(decoding: data, as: UTF8.self)
    }

    /// 给 URL 追加一个参数，用于绕过 CDN 缓存。
    static func withBuster(_ url: URL, key: String, value: String) -> URL {
        let s = url.absoluteString
        let sep = s.contains("?") ? "&" : "?"
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        return URL(string: s + sep + key + "=" + encoded) ?? url
    }

    static func withBuster(_ urlString: String, key: String, value: String) -> String {
        let sep = urlString.contains("?") ? "&" : "?"
        let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
        return urlString + sep + key + "=" + encoded
    }
}
