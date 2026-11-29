import Foundation

/// Writes a standard ZIP archive using the "stored" method (no compression).
///
/// The entries are already-compressed images, so deflating them again would
/// save almost nothing. Files are streamed one at a time, so memory use is that
/// of the largest single file. Archives are limited to 4 GB (no ZIP64), far
/// beyond any realistic batch of upload-sized photos.
enum ZipArchive {
    enum ZipError: LocalizedError {
        case tooLarge
        case cannotCreate

        var errorDescription: String? {
            switch self {
            case .tooLarge: return "These files are too large to combine into one ZIP. Share them individually instead."
            case .cannotCreate: return "The ZIP file couldn't be created."
            }
        }
    }

    static func create(at destination: URL, files: [URL], date: Date = Date()) throws {
        try? FileManager.default.removeItem(at: destination)
        guard FileManager.default.createFile(atPath: destination.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: destination) else { throw ZipError.cannotCreate }
        defer { try? handle.close() }

        let (dosTime, dosDate) = dosDateTime(date)
        var central = Data()
        var offset: UInt64 = 0
        var usedNames = Set<String>()

        for file in files {
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            var name = file.lastPathComponent
            var counter = 2
            while usedNames.contains(name) {
                name = "\((file.lastPathComponent as NSString).deletingPathExtension)-\(counter).\(file.pathExtension)"
                counter += 1
            }
            usedNames.insert(name)
            let nameData = Data(name.utf8)
            let crc = CRC32.checksum(data)
            guard data.count < Int(UInt32.max), offset < UInt64(UInt32.max) else { throw ZipError.tooLarge }

            var local = Data()
            local.append(le32: 0x0403_4B50)
            local.append(le16: 20)          // version needed
            local.append(le16: 0x0800)      // UTF-8 names
            local.append(le16: 0)           // stored
            local.append(le16: dosTime)
            local.append(le16: dosDate)
            local.append(le32: crc)
            local.append(le32: UInt32(data.count))
            local.append(le32: UInt32(data.count))
            local.append(le16: UInt16(nameData.count))
            local.append(le16: 0)
            local.append(nameData)
            try handle.write(contentsOf: local)
            try handle.write(contentsOf: data)

            central.append(le32: 0x0201_4B50)
            central.append(le16: 0x031E)    // made by: Unix, spec 3.0
            central.append(le16: 20)
            central.append(le16: 0x0800)
            central.append(le16: 0)
            central.append(le16: dosTime)
            central.append(le16: dosDate)
            central.append(le32: crc)
            central.append(le32: UInt32(data.count))
            central.append(le32: UInt32(data.count))
            central.append(le16: UInt16(nameData.count))
            central.append(le16: 0)         // extra
            central.append(le16: 0)         // comment
            central.append(le16: 0)         // disk
            central.append(le16: 0)         // internal attributes
            central.append(le32: 0o100644 << 16) // external attributes: regular file, rw-r--r--
            central.append(le32: UInt32(offset))
            central.append(nameData)

            offset += UInt64(local.count + data.count)
        }
        guard offset + UInt64(central.count) < UInt64(UInt32.max), files.count < Int(UInt16.max) else { throw ZipError.tooLarge }

        var end = Data()
        end.append(le32: 0x0605_4B50)
        end.append(le16: 0)
        end.append(le16: 0)
        end.append(le16: UInt16(files.count))
        end.append(le16: UInt16(files.count))
        end.append(le32: UInt32(central.count))
        end.append(le32: UInt32(offset))
        end.append(le16: 0)
        try handle.write(contentsOf: central)
        try handle.write(contentsOf: end)
    }

    static func dosDateTime(_ date: Date) -> (time: UInt16, date: UInt16) {
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = min(127, max(1980, components.year ?? 1980) - 1980)
        let month: Int = components.month ?? 1
        let dayOfMonth: Int = components.day ?? 1
        let hour: Int = components.hour ?? 0
        let minute: Int = components.minute ?? 0
        let second: Int = components.second ?? 0
        let packedTime: Int = (hour << 11) | (minute << 5) | (second / 2)
        let packedDate: Int = (year << 9) | (month << 5) | dayOfMonth
        let time = UInt16(packedTime)
        let day = UInt16(packedDate)
        return (time, day)
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { buffer in
            for byte in buffer {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

extension Data {
    mutating func append(le16 value: UInt16) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func append(le32 value: UInt32) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
