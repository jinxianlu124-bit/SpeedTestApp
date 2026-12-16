import Foundation

/// 消耗记录：JSON Lines 追加写入（与安卓端文件格式一致）。
final class RecordStore: @unchecked Sendable {

    static let shared = RecordStore()

    private let fileURL: URL
    private let queue = DispatchQueue(label: "com.trafficlab.records", qos: .utility)

    private init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        fileURL = dir.appendingPathComponent("consume_history.jsonl")
    }

    func append(_ record: ConsumeRecord) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        var line = data
        line.append(0x0A)
        let target = fileURL
        queue.async {
            let fm = FileManager.default
            if fm.fileExists(atPath: target.path), let handle = try? FileHandle(forWritingTo: target) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: line)
            } else {
                try? line.write(to: target, options: .atomic)
            }
        }
    }

    /// 倒序返回最近 limit 条
    func history(limit: Int = 50) -> [ConsumeRecord] {
        return queue.sync {
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
            let decoder = JSONDecoder()
            let lines = text.split(separator: "\n").map(String.init).filter {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            let parsed: [ConsumeRecord] = lines.suffix(max(limit, 1)).compactMap { line in
                guard let data = line.data(using: .utf8) else { return nil }
                return try? decoder.decode(ConsumeRecord.self, from: data)
            }
            return parsed.reversed()
        }
    }

    func totalBytes() -> Int64 {
        return queue.sync {
            guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return 0 }
            let decoder = JSONDecoder()
            var total: Int64 = 0
            for line in text.split(separator: "\n") {
                if let data = String(line).data(using: .utf8),
                   let record = try? decoder.decode(ConsumeRecord.self, from: data) {
                    total += record.bytes
                }
            }
            return total
        }
    }

    func clear() {
        let target = fileURL
        queue.async {
            try? FileManager.default.removeItem(at: target)
        }
    }
}
