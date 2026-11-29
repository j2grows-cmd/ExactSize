import Foundation

public enum CSVCell: Equatable, Sendable {
    case text(String)
    case number(Double, places: Int)
    case integer(Int)
    case date(Date)
    /// A missing value. Exported as an empty cell, never as zero.
    case empty
}

/// RFC 4180 CSV writer.
///
/// Text cells beginning with `=`, `+`, `-`, `@`, tab or carriage return are
/// prefixed with an apostrophe to prevent formula injection when the file is
/// opened in a spreadsheet. Numeric cells are written with `.` as the decimal
/// separator regardless of locale.
public struct CSVWriter: Sendable {
    public var header: [String]
    public private(set) var rows: [[CSVCell]] = []

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    public init(header: [String]) {
        self.header = header
    }

    public mutating func append(_ row: [CSVCell]) {
        rows.append(row)
    }

    public static func escape(_ field: String) -> String {
        var value = field
        if let first = value.first, ["=", "+", "-", "@", "\t", "\r"].contains(first) {
            value = "'" + value
        }
        let needsQuoting = value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
        if needsQuoting {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    public static func render(_ cell: CSVCell) -> String {
        switch cell {
        case .text(let text): return escape(text)
        case let .number(value, places): return value.isFinite ? NumberFormatting.plain(value, places: places) : ""
        case .integer(let value): return String(value)
        case .date(let date): return isoFormatter.string(from: date)
        case .empty: return ""
        }
    }

    public func render() -> String {
        var lines = [header.map(Self.escape).joined(separator: ",")]
        for row in rows {
            var cells = row.map(Self.render)
            if cells.count < header.count { cells += Array(repeating: "", count: header.count - cells.count) }
            lines.append(cells.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// UTF-8 with BOM so that spreadsheet applications detect the encoding.
    public func data() -> Data {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(render().utf8))
        return data
    }
}

/// Minimal RFC 4180 parser, used by tests and for validating exported files.
public enum CSVParser {
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = Array(text.unicodeScalars.map(Character.init))
        if iterator.first == "\u{FEFF}" { iterator.removeFirst() }
        var index = 0
        while index < iterator.count {
            let char = iterator[index]
            if inQuotes {
                if char == "\"" {
                    if index + 1 < iterator.count, iterator[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(char)
                }
            } else {
                switch char {
                case "\"": inQuotes = true
                case ",": row.append(field); field = ""
                case "\r": break
                case "\n": row.append(field); rows.append(row); row = []; field = ""
                default: field.append(char)
                }
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}
