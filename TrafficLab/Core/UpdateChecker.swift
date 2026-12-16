import Foundation

/// 内置升级检查：拉 version.json 并与当前构建号比对。
/// iOS 不允许应用自行覆盖安装，因此检测到新版本后只展示更新日志并引导打开发布页。
enum UpdateChecker {

    static var currentVersionName: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    /// 对应工程里的 CURRENT_PROJECT_VERSION（Build 号）
    static var currentBuild: Int {
        Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0") ?? 0
    }

    static func check(urlString: String) async throws -> UpdateInfo? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "trafficlab.update", code: 1, userInfo: [NSLocalizedDescriptionKey: "未配置升级检查地址"])
        }
        guard let url = URL(string: trimmed) else {
            throw NSError(domain: "trafficlab.update", code: 2, userInfo: [NSLocalizedDescriptionKey: "升级地址无效"])
        }
        let text = try await Http.getString(url, timeout: 10)
        let info = try JSONDecoder().decode(UpdateInfo.self, from: Data(text.utf8))
        let remote = info.iosVersionCode ?? info.versionCode
        return remote > currentBuild ? info : nil
    }
}
