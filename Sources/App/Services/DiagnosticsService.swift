import Foundation
import OSLog

/// In-app OSLogStore diagnostics reader for Ad Hoc (get-task-allow=false) troubleshooting without Xcode debugger.
enum DiagnosticsService {
    struct LogItem: Identifiable, Sendable {
        let id = UUID()
        let date: Date
        let category: String
        let level: String
        let message: String
    }

    static func collectRecentLogs(limit: Int = 200) -> [LogItem] {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let since = store.position(date: Date().addingTimeInterval(-3600 * 6))
            let entries = try store.getEntries(at: since)
            var result: [LogItem] = []
            for entry in entries {
                guard let log = entry as? OSLogEntryLog else { continue }
                let levelLabel: String
                switch log.level {
                case .fault: levelLabel = "FAULT"
                case .error: levelLabel = "ERROR"
                case .notice: levelLabel = "NOTICE"
                case .info: levelLabel = "INFO"
                case .debug: levelLabel = "DEBUG"
                default: levelLabel = "LOG"
                }
                result.append(
                    LogItem(
                        date: log.date,
                        category: log.category.isEmpty ? log.subsystem : log.category,
                        level: levelLabel,
                        message: log.composedMessage
                    )
                )
            }
            return Array(result.suffix(limit).reversed())
        } catch {
            return [
                LogItem(
                    date: Date(),
                    category: "Diagnostics",
                    level: "ERROR",
                    message: "读取系统日志失败：\(error.localizedDescription)"
                )
            ]
        }
    }

    static func exportReportText(logs: [LogItem]) -> String {
        let formatter = ISO8601DateFormatter()
        let bundleID = Bundle.main.bundleIdentifier ?? "unknown"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        var lines: [String] = [
            "=== MemoCard Diagnostics Report ===",
            "Timestamp: \(formatter.string(from: Date()))",
            "Bundle ID: \(bundleID)",
            "Version: \(version) (\(build))",
            "Shared Storage: \(SharedStorage.shared.storageStatusSummary)",
            "--- Logs (\(logs.count)) ---"
        ]
        for item in logs {
            lines.append("[\(formatter.string(from: item.date))] [\(item.level)] [\(item.category)] \(item.message)")
        }
        return lines.joined(separator: "\n")
    }
}
