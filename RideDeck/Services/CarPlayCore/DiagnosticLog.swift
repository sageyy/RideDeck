import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Darwin)
import Darwin
#endif

private var carWithinCrashURL: URL?
private var carWithinCrashHeader = ""

private func carWithinWriteReport(_ text: String) {
    guard let url = carWithinCrashURL else { return }
    let report = text + "\n"
    try? report.write(to: url, atomically: true, encoding: .utf8)
}

private let carWithinExceptionHandler: @convention(c) (NSException) -> Void = { exception in
    let reason = exception.reason ?? "unknown"
    let symbols = exception.callStackSymbols.joined(separator: "\n")
    carWithinWriteReport("""
    \(carWithinCrashHeader)
    ==== RideDeck NSException ====
    name=\(exception.name.rawValue)
    reason=\(reason)
    \(symbols)
    """)
    _exit(1)
}

private let carWithinSignalHandler: @convention(c) (Int32) -> Void = { received in
    let symbols = Thread.callStackSymbols.joined(separator: "\n")
    carWithinWriteReport("""
    \(carWithinCrashHeader)
    ==== RideDeck signal \(received) ====
    \(symbols)
    """)
    signal(received, SIG_DFL)
    raise(received)
}

enum AppMemoryUsage {
    static var footprintMB: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Double(info.phys_footprint) / 1024 / 1024
    }
}

final class DiagnosticLogStore {
    static let shared = DiagnosticLogStore()

    private let lock = NSLock()
    private let fileManager = FileManager.default
    private let rootURL: URL
    private let currentURL: URL
    private let previousURL: URL
    private let crashesURL: URL
    private var handle: FileHandle?
    private var memoryLogCounter = 0
    private var pendingLines: [Data] = []
    private var writeError: String?
    private var nextOpenAttempt: TimeInterval = 0
    private static let exportFilename = "RideDeck-diagnostics.txt"
    private static let previousExportFilename = "CarWithin-diagnostics.txt"
    private static let pendingLineLimit = 32
    private static let pendingLineBytes = 2 * 1024
    /// Keep the on-disk session log bounded. Export already tail-truncates, so trimming the
    /// oldest bytes loses nothing that would be shown to the user.
    private var writtenBytesSinceTrim = 0
    private static let trimCheckBytes = 64 * 1024
    private static let maxLogBytes = 2 * 1024 * 1024
    private static let keptLogBytes = 1 * 1024 * 1024

    init(directory: URL? = nil) {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        // Keep the existing storage location so upgrading does not discard older logs.
        rootURL = directory ?? base.appendingPathComponent("CarWithin", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
        currentURL = rootURL.appendingPathComponent("current.log")
        previousURL = rootURL.appendingPathComponent("previous.log")
        crashesURL = rootURL.appendingPathComponent("Crashes", isDirectory: true)
        try? fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: crashesURL, withIntermediateDirectories: true)
    }

    func startSession() {
        lock.lock()
        closeHandleLocked()
        let lastSessionText = readTextLocked(currentURL)
        if !lastSessionText.isEmpty && isAbnormalExit(lastSessionText) {
            writeAbnormalExitReportLocked(lastSessionText)
        }
        if fileManager.fileExists(atPath: currentURL.path) {
            try? fileManager.removeItem(at: previousURL)
            try? fileManager.moveItem(at: currentURL, to: previousURL)
        }
        resetWriteStateLocked()
        writeLocked("[session] \(sessionHeader())")
        writeLocked(String(format: "[log] 单文件上限 %.0f MB，超出后保留最近 %.0f MB；崩溃报告最多 20 份",
                           Double(Self.maxLogBytes) / 1024 / 1024,
                           Double(Self.keptLogBytes) / 1024 / 1024))
        pruneCrashReportsLocked()
        lock.unlock()
    }

    func append(_ message: String) {
        lock.lock()
        writeLocked("\(timestamp())  \(message)")
        memoryLogCounter += 1
        if memoryLogCounter % 30 == 0 {
            writeLocked(String(format: "[memory] phys_footprint=%.1f MB", AppMemoryUsage.footprintMB))
        }
        lock.unlock()
    }

    func markBackground() {
        append("[session] 已进入后台")
    }

    func markForeground() {
        append("[session] 已回到前台")
    }

    func markCleanExit() {
        append("[session] 正常退出")
    }

    private func isAbnormalExit(_ text: String) -> Bool {
        if text.contains("[session] 正常退出") { return false }
        let enteredBackground = text.contains("[session] 已进入后台")
        let returnedForeground = text.contains("[session] 已回到前台")
        // 进入后台后未再回到前台属于 iOS 后台回收，不算异常退出。
        return !enteredBackground || returnedForeground
    }

    func flush() {
        lock.lock()
        if !pendingLines.isEmpty { persistLocked(Data(), retryNow: true) }
        try? handle?.synchronize()
        lock.unlock()
    }

    func prepareCrashReportURL() -> URL {
        lock.lock()
        defer { lock.unlock() }
        try? fileManager.createDirectory(at: crashesURL, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmssSSS"
        let name = "crash-\(formatter.string(from: Date())).log"
        let url = crashesURL.appendingPathComponent(name)
        return url
    }

    func crashHeader() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        #if canImport(UIKit)
        let platform = "iOS=\(UIDevice.current.systemVersion)"
        #else
        let platform = "OS=\(ProcessInfo.processInfo.operatingSystemVersionString)"
        #endif
        return "[RideDeck] version=\(version) build=\(build) device=\(model) \(platform) time=\(timestamp())"
    }

    func currentLogText(limit: Int = 0) -> String {
        lock.lock()
        defer { lock.unlock() }
        let text = currentTextLocked()
        return limit > 0 ? tail(text, limit: limit) : text
    }

    /// 设置页展示用：当前日志体积与硬上限。
    func logSizeDescription() -> String {
        lock.lock()
        defer { lock.unlock() }
        let bytes = (try? fileManager.attributesOfItem(atPath: currentURL.path)[.size] as? NSNumber)?.intValue ?? 0
        return String(format: "%.0f KB（超过 %.0f MB 自动保留最近 %.0f MB）",
                      Double(bytes) / 1024,
                      Double(Self.maxLogBytes) / 1024 / 1024,
                      Double(Self.keptLogBytes) / 1024 / 1024)
    }

    func previousLogText() -> String {
        lock.lock()
        defer { lock.unlock() }
        return tail(readTextLocked(previousURL))
    }

    func latestCrashText() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let url = crashReportURLsLocked().first else { return nil }
        return tail(readTextLocked(url))
    }

    func latestCrashSummary() -> String {
        guard let text = latestCrashText() else { return "无" }
        return text.split(separator: "\n").first.map(String.init) ?? "无"
    }

    func exportableText() -> String {
        lock.lock()
        defer { lock.unlock() }
        try? handle?.synchronize()
        var text = "==== RideDeck Diagnostics ====\n"
        text += "\(sessionHeader())\n\n"
        text += "==== Current session log ====\n\(tail(currentTextLocked(), limit: 30_000))\n\n"
        text += "==== Previous session log ====\n\(tail(readTextLocked(previousURL), limit: 30_000))\n\n"
        for url in crashReportURLsLocked() {
            text += "==== Crash report: \(url.lastPathComponent) ====\n\(tail(readTextLocked(url), limit: 20_000))\n\n"
        }
        return text
    }

    func exportableReportURL(text: String) -> URL? {
        let url = crashesURL.appendingPathComponent(Self.exportFilename)
        do {
            try fileManager.createDirectory(at: crashesURL, withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            // The share sheet can still send the text, including any in-memory entries.
            return nil
        }
    }

    func clearLogs() {
        lock.lock()
        closeHandleLocked()
        for url in [currentURL, previousURL] {
            try? fileManager.removeItem(at: url)
        }
        clearCrashReportsLocked()
        resetWriteStateLocked()
        writeLocked("[session] \(sessionHeader())")
        lock.unlock()
    }

    func clearCrashReports() {
        lock.lock()
        clearCrashReportsLocked()
        lock.unlock()
    }

    private func clearCrashReportsLocked() {
        for url in crashReportURLsLocked() {
            try? fileManager.removeItem(at: url)
        }
        for name in [Self.exportFilename, Self.previousExportFilename] {
            try? fileManager.removeItem(at: crashesURL.appendingPathComponent(name))
        }
    }

    private func sessionHeader() -> String {
        "session=\(UUID().uuidString) time=\(timestamp()) version=\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown")"
    }

    private func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }

    private func resetWriteStateLocked() {
        pendingLines.removeAll()
        writeError = nil
        nextOpenAttempt = 0
        writtenBytesSinceTrim = 0
        memoryLogCounter = 0
    }

    private func writeLocked(_ line: String) {
        persistLocked(Data((line + "\n").utf8))
    }

    private func persistLocked(_ data: Data, retryNow: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard handle != nil || retryNow || now >= nextOpenAttempt else { rememberLocked(data); return }
        do {
            if handle == nil {
                try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
                if !fileManager.fileExists(atPath: currentURL.path) { try Data().write(to: currentURL) }
                let writer = try FileHandle(forWritingTo: currentURL)
                _ = try writer.seekToEnd()
                handle = writer
            }
            guard let handle else { return }
            var payload = data
            if !pendingLines.isEmpty {
                payload = pendingLines.reduce(into: Data()) { $0.append($1) }
                payload.append(data)
            }
            try handle.write(contentsOf: payload)
            pendingLines.removeAll(keepingCapacity: true)
            writeError = nil
            writtenBytesSinceTrim += payload.count
            guard writtenBytesSinceTrim >= Self.trimCheckBytes else { return }
            writtenBytesSinceTrim = 0
            trimLogIfNeededLocked()
        } catch {
            closeHandleLocked()
            writeError = error.localizedDescription
            nextOpenAttempt = now + 5
            rememberLocked(data)
        }
    }

    /// File protection or a transient I/O failure must not make the diagnostics empty.
    private func rememberLocked(_ data: Data) {
        guard !data.isEmpty else { return }
        if pendingLines.count >= Self.pendingLineLimit { pendingLines.removeFirst() }
        let line = data.count > Self.pendingLineBytes
            ? Data((String(decoding: data.prefix(Self.pendingLineBytes - 4), as: UTF8.self) + "…\n").utf8)
            : data
        pendingLines.append(line)
    }

    private func currentTextLocked() -> String {
        var text = readTextLocked(currentURL)
        for line in pendingLines { text += String(decoding: line, as: UTF8.self) }
        if let writeError { text += "[log] 磁盘日志暂不可写，最新内容已暂存于内存：\(writeError)\n" }
        return text
    }

    /// 磁盘日志超过 2MB 时按 UTF-8 字节保留尾部 1MB，避免长时间运行或高频日志导致文件无限增长。
    private func trimLogIfNeededLocked() {
        guard let size = try? fileManager.attributesOfItem(atPath: currentURL.path)[.size] as? NSNumber,
              size.intValue > Self.maxLogBytes else { return }
        guard let data = try? Data(contentsOf: currentURL), data.count > Self.keptLogBytes else { return }
        var kept = data.suffix(Self.keptLogBytes)
        // 从下一行开头开始，避免截断半个 UTF-8 字符或半行记录。
        if let newline = kept.firstIndex(of: 0x0A) {
            kept = kept[kept.index(after: newline)...]
        }
        var payload = Data("[session] 日志已自动裁剪（保留最近内容）\n".utf8)
        payload.append(contentsOf: kept)
        closeHandleLocked()
        try? payload.write(to: currentURL, options: .atomic)
    }

    private func closeHandleLocked() {
        try? handle?.synchronize()
        try? handle?.close()
        handle = nil
    }

    private func readTextLocked(_ url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private func crashReportURLsLocked() -> [URL] {
        let urls = (try? fileManager.contentsOfDirectory(
            at: crashesURL,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { $0.pathExtension == "log" }.sorted { lhs, rhs in
            let left = (try? lhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let right = (try? rhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return left > right
        }
    }

    private func pruneCrashReportsLocked() {
        let urls = crashReportURLsLocked()
        guard urls.count > 20 else { return }
        for url in urls.dropFirst(20) {
            try? fileManager.removeItem(at: url)
        }
    }

    private func writeAbnormalExitReportLocked(_ lastSessionText: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmssSSS"
        let name = "crash-detected-\(formatter.string(from: Date())).log"
        let url = crashesURL.appendingPathComponent(name)
        let text = """
        \(crashHeader())
        ==== RideDeck abnormal exit detected ====
        reason=上次会话没有写入“正常退出”标记，可能发生了闪退或被系统强杀。
        ==== Last session log tail ====
        \(tail(lastSessionText, limit: 20_000))
        """
        try? (text + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    private func tail(_ text: String, limit: Int = 20_000) -> String {
        guard text.utf16.count > limit else { return text }
        return String(text.suffix(limit))
    }
}

enum CrashReporter {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        carWithinCrashURL = DiagnosticLogStore.shared.prepareCrashReportURL()
        carWithinCrashHeader = DiagnosticLogStore.shared.crashHeader()

        NSSetUncaughtExceptionHandler(carWithinExceptionHandler)
        for signalNumber in [SIGABRT, SIGSEGV, SIGBUS, SIGFPE, SIGILL] {
            signal(signalNumber, carWithinSignalHandler)
        }
    }
}
