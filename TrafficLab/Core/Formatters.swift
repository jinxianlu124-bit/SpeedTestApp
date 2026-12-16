import Foundation

// 与安卓端一致的展示格式化

func splitBytes(_ bytes: Int64) -> (String, String) {
    let mb = Double(bytes) / 1024.0 / 1024.0
    if mb >= 1024 {
        return (String(format: "%.2f", mb / 1024.0), "GB")
    }
    return (String(format: "%.1f", mb), "MB")
}

func formatBytes(_ bytes: Int64) -> String {
    let (v, u) = splitBytes(bytes)
    return "\(v) \(u)"
}

func formatSpeed(_ mbps: Double) -> String {
    return String(format: "%.1f Mbps", mbps)
}

func formatDuration(_ ms: Int64) -> String {
    let totalSec = max(ms, 0) / 1000
    let h = totalSec / 3600
    let m = (totalSec % 3600) / 60
    let s = totalSec % 60
    return String(format: "%02d:%02d:%02d", h, m, s)
}

private let tlTimestampFormatter: DateFormatter = {
    let df = DateFormatter()
    df.locale = Locale(identifier: "zh_CN")
    df.dateFormat = "MM-dd HH:mm"
    return df
}()

func formatTimestamp(_ ms: Int64) -> String {
    let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
    return tlTimestampFormatter.string(from: date)
}
