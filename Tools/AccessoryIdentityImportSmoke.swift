import Foundation

@main
struct AccessoryIdentityImportSmoke {
    private enum SaveFailure: Error { case invalidIdentity }

    static func main() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }

        let chain = directory.appendingPathComponent("certificate.p7b")
        let leaf = directory.appendingPathComponent("leaf.cer")
        let key = directory.appendingPathComponent("private.x963")
        let doubled = directory.appendingPathComponent("certificate.p7b.p7b")
        let other = directory.appendingPathComponent("keep.txt")
        let uppercase = directory.appendingPathComponent("CERTIFICATE.P7B")
        let payload = Data([0]) // No real identity in test fixtures.

        let picked = try AccessoryIdentityImportFiles(selectedURLs: [key, uppercase, leaf])
        precondition(picked.chain == uppercase && picked.key == key && picked.leaf == leaf)
        try expect(.missingFiles(["leaf.cer", "private.x963"])) {
            _ = try AccessoryIdentityImportFiles(selectedURLs: [chain])
        }
        try expect(.duplicateFile("certificate.p7b")) {
            _ = try AccessoryIdentityImportFiles(selectedURLs: [chain, uppercase, leaf, key])
        }
        try expect(.unexpectedFile) {
            _ = try AccessoryIdentityImportFiles(selectedURLs: [doubled, leaf, key])
        }
        try expect(.missingFiles(["certificate.p7b", "leaf.cer", "private.x963"])) {
            try AccessoryIdentityImportFiles.importStaged(at: directory.appendingPathComponent("missing")) { _ -> Void in
                preconditionFailure("Cannot import a missing directory")
            }
        }

        for url in [doubled, other, leaf, key] { try payload.write(to: url) }
        try expect(.missingFiles(["certificate.p7b"])) {
            try AccessoryIdentityImportFiles.importStaged(at: directory) { _ -> Void in
                preconditionFailure("Must check missing files before saving")
            }
        }
        precondition(fm.fileExists(atPath: key.path), "Missing certificate must not remove the staged private key")

        try payload.write(to: chain)
        do {
            try AccessoryIdentityImportFiles.importStaged(at: directory) { _ -> Void in
                throw SaveFailure.invalidIdentity
            }
            preconditionFailure("The import failure must propagate")
        } catch SaveFailure.invalidIdentity {}
        for url in [chain, leaf, key] { precondition(fm.fileExists(atPath: url.path)) }

        let saved = try AccessoryIdentityImportFiles.importStaged(at: directory) { _ -> Void in true }
        precondition(saved)
        for url in [chain, leaf, key] { precondition(!fm.fileExists(atPath: url.path)) }
        for url in [doubled, other] { precondition(fm.fileExists(atPath: url.path)) }
        print("MFi 文件选择与暂存清理测试通过")
    }

    private static func expect(_ expected: AccessoryIdentityImportFiles.SelectionError,
                               perform: () throws -> Void) throws {
        do {
            try perform()
            preconditionFailure("Expected \(expected)")
        } catch let error as AccessoryIdentityImportFiles.SelectionError {
            precondition(error == expected, "Expected \(expected), got \(error)")
        }
    }
}
