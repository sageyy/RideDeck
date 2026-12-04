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

        let saved = try AccessoryIdentityImportFiles.importStaged(at: directory) { _ in true }
        precondition(saved)
        for url in [chain, leaf, key] { precondition(!fm.fileExists(atPath: url.path)) }
        for url in [doubled, other] { precondition(fm.fileExists(atPath: url.path)) }
        try testPickerCopies(in: directory, payload: payload)
        print("MFi 文件选择、临时副本和暂存清理测试通过")
    }

    private static func testPickerCopies(in directory: URL, payload: Data) throws {
        let fm = FileManager.default
        let temporary = directory.appendingPathComponent("picker-temp", isDirectory: true)
        let originals = directory.appendingPathComponent("picker-temp-originals", isDirectory: true)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: false)
        try fm.createDirectory(at: originals, withIntermediateDirectories: false)
        let chain = temporary.appendingPathComponent("certificate.p7b")
        let leaf = originals.appendingPathComponent("leaf.cer")
        let key = temporary.appendingPathComponent("private.x963")
        for url in [chain, leaf, key] { try payload.write(to: url) }

        do {
            try AccessoryIdentityImportFiles.importCopies([chain, leaf, key], temporaryDirectory: temporary) { files -> Void in
                precondition(fm.fileExists(atPath: files.key.path))
                throw SaveFailure.invalidIdentity
            }
            preconditionFailure("The import failure must propagate")
        } catch SaveFailure.invalidIdentity {}
        for url in [chain, key] { precondition(!fm.fileExists(atPath: url.path)) }
        precondition(fm.fileExists(atPath: leaf.path), "Originals must never be removed")

        try payload.write(to: key)
        try expect(.missingFiles(["certificate.p7b"])) {
            try AccessoryIdentityImportFiles.importCopies([leaf, key], temporaryDirectory: temporary) { _ -> Void in
                preconditionFailure("Incomplete selection must not be saved")
            }
        }
        precondition(!fm.fileExists(atPath: key.path), "A partial import must not leave a temporary private key")
        precondition(fm.fileExists(atPath: leaf.path))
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
