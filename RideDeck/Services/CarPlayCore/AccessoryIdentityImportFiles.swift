import Foundation
import Darwin

struct AccessoryIdentityImportFiles {
    private enum Kind: String, CaseIterable {
        case chain = "certificate.p7b"
        case leaf = "leaf.cer"
        case key = "private.x963"

        init?(url: URL) { self.init(rawValue: url.lastPathComponent.lowercased()) }
    }

    static let filenameList = Kind.allCases.map(\.rawValue).joined(separator: "、")

    let chain: URL
    let leaf: URL
    let key: URL

    init(selectedURLs: [URL]) throws {
        var files: [Kind: URL] = [:]
        for url in selectedURLs {
            guard let kind = Kind(url: url) else { throw SelectionError.unexpectedFile }
            guard files[kind] == nil else { throw SelectionError.duplicateFile(kind.rawValue) }
            files[kind] = url
        }
        guard let chain = files[.chain], let leaf = files[.leaf], let key = files[.key] else {
            throw SelectionError.missingFiles(Kind.allCases.filter { files[$0] == nil }.map(\.rawValue))
        }
        self.chain = chain
        self.leaf = leaf
        self.key = key
    }

    /// Discard system copies after reading, even on failure. Never unlink an original outside tmp.
    static func importCopies<Saved>(_ urls: [URL], temporaryDirectory: URL,
                                    save: (Self) throws -> Saved) throws -> Saved {
        defer {
            let prefix = temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath().path + "/"
            for url in urls where url.isFileURL && url.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(prefix) {
                unlinkFile(at: url)
            }
        }
        return try save(Self(selectedURLs: urls))
    }

    /// The legacy directory is staging only. Never remove it or unrelated files.
    static func importStaged<Saved>(at directory: URL, save: (Self) throws -> Saved) throws -> Saved {
        let candidates: [URL]
        do {
            candidates = try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            throw SelectionError.missingFiles(Kind.allCases.map(\.rawValue))
        }
        let files = try Self(selectedURLs: candidates.filter { Kind(url: $0) != nil })
        let result = try save(files)
        for url in [files.key, files.chain, files.leaf] { unlinkFile(at: url) }
        return result
    }

    private static func unlinkFile(at url: URL) {
        // unlink never removes a directory tree.
        url.withUnsafeFileSystemRepresentation { path in
            if let path { _ = unlink(path) }
        }
    }

    enum SelectionError: LocalizedError, Equatable {
        case unexpectedFile
        case duplicateFile(String)
        case missingFiles([String])

        var errorDescription: String? {
            switch self {
            case .unexpectedFile:
                return CWL("请只选择这三个文件：{1}。请检查完整文件名，不要带重复扩展名。", [AccessoryIdentityImportFiles.filenameList])
            case .duplicateFile(let name):
                return CWL("选中了多个 {1}，请只选其中一个。", [name])
            case .missingFiles(let names):
                return CWL("缺少文件：{1}。请检查完整文件名和扩展名。", [names.joined(separator: "、")])
            }
        }
    }
}
