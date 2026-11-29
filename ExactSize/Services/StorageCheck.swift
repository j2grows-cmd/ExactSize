import Foundation

/// Free-space preflight and out-of-space error detection for large writes
/// (backups, restores, exports).
///
/// Reading free space is a required-reason API: `PrivacyInfo.xcprivacy`
/// declares `NSPrivacyAccessedAPICategoryDiskSpace` with reason E174.1.
enum StorageCheck {
    struct InsufficientStorage: LocalizedError, Equatable {
        var errorDescription: String? {
            "There isn't enough free storage on this device to do this safely. Free up some space and try again. No changes were made."
        }
    }

    /// True for "disk full" errors, including when wrapped as an underlying error.
    static func isOutOfSpace(_ error: Error) -> Bool {
        if error is InsufficientStorage { return true }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteOutOfSpaceError { return true }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOSPC) { return true }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error { return isOutOfSpace(underlying) }
        return false
    }

    /// A user-facing message for any error, with out-of-space mapped to plain language.
    static func message(for error: Error) -> String {
        if isOutOfSpace(error) { return InsufficientStorage().errorDescription ?? "" }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

enum TemporaryFiles {
    static var exportsDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
    }

    /// Exports may contain personal data; remove leftovers from earlier sessions.
    static func purgeExports() {
        try? FileManager.default.removeItem(at: exportsDirectory)
    }

    static func makeExportsDirectory() throws -> URL {
        try FileManager.default.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        return exportsDirectory
    }

    /// Writes an export atomically into the exports folder and returns its URL.
    /// `name` is sanitised so user text can't create paths.
    static func writeExport(_ data: Data, name: String) throws -> URL {
        let url = try makeExportsDirectory().appendingPathComponent(safeFileName(name))
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    static func safeFileName(_ name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ ."))
        let cleaned = String(name.unicodeScalars.filter { allowed.contains($0) })
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .replacingOccurrences(of: " ", with: "-")
        return cleaned.isEmpty ? "Export" : String(cleaned.prefix(120))
    }
}
