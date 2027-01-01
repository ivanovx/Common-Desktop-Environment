/// One resource of the text of RESOURCE_MANAGER, by its exact name: for the
/// few that are needed before there is a database.
enum ResourceLine {
    static func number(_ name: String, in resources: String) -> Double? {
        for line in resources.utf8.split(separator: UInt8(ascii: "\n")) where line.starts(with: name.utf8) {
            guard let colon = line.firstIndex(of: UInt8(ascii: ":")) else { continue }
            let rest = line[line.index(line.startIndex, offsetBy: name.utf8.count)..<colon]
            guard rest.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) else { continue }
            let value = line[line.index(after: colon)...].filter { $0 != 0x20 && $0 != 0x09 && $0 != 0x0D }
            if let number = Double(String(decoding: value, as: UTF8.self)), number > 0 { return number }
        }
        return nil
    }
}
