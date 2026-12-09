import Foundation

@main
struct DiagnosticLogSmoke {
    static func main() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("ridedeck-log-smoke-\(UUID().uuidString)")
        defer { try? files.removeItem(at: root) }
        // A file at the directory path simulates temporarily inaccessible log storage.
        try Data().write(to: root)
        let store = DiagnosticLogStore(directory: root)
        store.startSession()
        store.append("dropped-pending-line")
        for index in 0..<40 { store.append("pending-line-\(index) 地图") }
        let pending = store.currentLogText()
        precondition(pending.contains("磁盘日志暂不可写"))
        precondition(!pending.contains("dropped-pending-line"), "内存暂存有上限")
        let report = store.exportableText()
        precondition(report.hasPrefix("==== RideDeck Diagnostics ====\n"))
        precondition(report.contains("pending-line-39 地图"))
        precondition(store.exportableReportURL(text: report) == nil, "不可写时分享应回退到纯文本")

        try files.removeItem(at: root)
        store.flush()
        let current = root.appendingPathComponent("current.log")
        let disk = try String(contentsOf: current, encoding: .utf8)
        precondition(disk.contains("pending-line-39 地图"), "文件恢复后写回暂存日志")
        precondition(!store.currentLogText().contains("磁盘日志暂不可写"))
        let exportedText = store.exportableText()
        guard let reportURL = store.exportableReportURL(text: exportedText) else { fatalError("诊断文件未生成") }
        precondition(reportURL.lastPathComponent == "RideDeck-diagnostics.txt")
        let writtenReport = try String(contentsOf: reportURL, encoding: .utf8)
        precondition(writtenReport == exportedText)
        let legacyReport = reportURL.deletingLastPathComponent().appendingPathComponent("CarWithin-diagnostics.txt")
        try Data("old export".utf8).write(to: legacyReport)
        store.clearCrashReports()
        precondition(!files.fileExists(atPath: reportURL.path) && !files.fileExists(atPath: legacyReport.path))
        precondition(files.fileExists(atPath: current.path), "不要清除当前会话日志")

        let previous = root.appendingPathComponent("previous.log")
        var damaged = Data("before\n".utf8)
        damaged.append(0xFF)
        damaged.append(Data("\nafter 地图\n".utf8))
        try damaged.write(to: previous)
        precondition(store.previousLogText().contains("after 地图"), "单处损坏的 UTF-8 不能隐藏整份日志")

        let longLine = String(repeating: "地图", count: 8000)
        for index in 0..<60 { store.append("line-\(index) \(longLine)") }
        store.append("append-after-trim")
        store.flush()
        let data = try Data(contentsOf: current)
        precondition(data.count < 2 * 1024 * 1024, "修剪和恢复后仍限制磁盘日志体积")
        let text = String(data: data, encoding: .utf8)
        precondition(text?.hasSuffix("append-after-trim\n") == true)
        precondition(text?.contains("line-0 ") == false)
        print("日志暂存、恢复写入、UTF-8 容错与裁剪测试通过")
    }
}
