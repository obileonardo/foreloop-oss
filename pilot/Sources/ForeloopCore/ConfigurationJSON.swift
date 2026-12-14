import Foundation

enum ConfigurationJSON {
    static func object(_ data: Data) throws -> Any {
        if let decoded = try? JSONSerialization.jsonObject(with: data) { return decoded }
        let cleaned = removeComments(Array(data))
        var output: [UInt8] = []
        var quoted = false
        var escaped = false
        for index in cleaned.indices {
            let byte = cleaned[index]
            if byte == 34 && !escaped { quoted.toggle() }
            escaped = quoted && byte == 92 && !escaped
            if !quoted && byte == 44,
               let next = cleaned.dropFirst(index + 1).first(where: { ![9, 10, 13, 32].contains($0) }),
               next == 93 || next == 125 { continue }
            output.append(byte)
        }
        return try JSONSerialization.jsonObject(with: Data(output))
    }

    private static func removeComments(_ bytes: [UInt8]) -> [UInt8] {
        var result: [UInt8] = []
        var offset = 0
        var quoted = false
        var escaped = false
        while offset < bytes.count {
            let byte = bytes[offset]
            if !quoted, byte == 47, offset + 1 < bytes.count {
                let next = bytes[offset + 1]
                if next == 47 {
                    offset += 2
                    while offset < bytes.count && bytes[offset] != 10 && bytes[offset] != 13 { offset += 1 }
                    continue
                }
                if next == 42 {
                    offset += 2
                    while offset + 1 < bytes.count && !(bytes[offset] == 42 && bytes[offset + 1] == 47) { offset += 1 }
                    guard offset + 1 < bytes.count else { return bytes }
                    offset += 2
                    result.append(32)
                    continue
                }
            }
            if byte == 34 && !escaped { quoted.toggle() }
            escaped = quoted && byte == 92 && !escaped
            result.append(byte)
            offset += 1
        }
        return result
    }
}
