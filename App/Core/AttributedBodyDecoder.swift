import Foundation

/// Decodes Apple Messages `attributedBody` blobs (legacy `streamtyped` typedstream
/// or `bplist00` keyed archive) into plain UTF-8 text when `message.text` is NULL.
public enum AttributedBodyDecoder {
    private static let nsStringMarker = Data([0x4E, 0x53, 0x53, 0x74, 0x72, 0x69, 0x6E, 0x67]) // "NSString"
    private static let plusByte: UInt8 = 0x2B // '+'
    private static let bplistPrefix = Data("bplist00".utf8)

    public static func decode(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }

        if data.starts(with: bplistPrefix), let decoded = decodeKeyedArchive(data) {
            return decoded
        }

        if let decoded = decodeTypedStream(data) {
            return decoded
        }

        return decodeKeyedArchive(data)
    }

    private static func decodeKeyedArchive(_ data: Data) -> String? {
        do {
            if let attr = try NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
                let text = attr.string.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : attr.string
            }
        } catch {
            // Fall through when payload is not a keyed NSAttributedString archive.
        }
        return nil
    }

    private static func decodeTypedStream(_ data: Data) -> String? {
        let bytes = [UInt8](data)
        let marker = [UInt8](nsStringMarker)
        guard bytes.count > marker.count + 4 else { return nil }

        var searchStart = 0
        while let markerIndex = findSubsequence(marker, in: bytes, from: searchStart) {
            let afterMarker = markerIndex + marker.count
            // In Apple's streamtyped format, NSString class header is followed by a '+' byte
            // and a variable-length UTF-8 byte count within a few bytes.
            let scanLimit = min(bytes.count - 1, afterMarker + 12)
            for idx in afterMarker..<scanLimit where bytes[idx] == plusByte {
                if let (length, payloadStart) = readTypedStreamLength(in: bytes, at: idx + 1) {
                    let payloadEnd = payloadStart + length
                    if length > 0, payloadEnd <= bytes.count {
                        let slice = bytes[payloadStart..<payloadEnd]
                        if let text = String(bytes: slice, encoding: .utf8), !text.isEmpty {
                            return text
                        }
                    }
                }
            }
            searchStart = afterMarker
        }

        return nil
    }

    private static func readTypedStreamLength(in bytes: [UInt8], at index: Int) -> (length: Int, payloadStart: Int)? {
        guard index < bytes.count else { return nil }
        let first = bytes[index]
        if first < 0x80 {
            return (Int(first), index + 1)
        } else if first == 0x81, index + 2 < bytes.count {
            let len = Int(bytes[index + 1]) | (Int(bytes[index + 2]) << 8)
            return (len, index + 3)
        } else if first == 0x82, index + 4 < bytes.count {
            let len = Int(bytes[index + 1])
                | (Int(bytes[index + 2]) << 8)
                | (Int(bytes[index + 3]) << 16)
                | (Int(bytes[index + 4]) << 24)
            return (len, index + 5)
        }
        return nil
    }

    private static func findSubsequence(_ needle: [UInt8], in haystack: [UInt8], from start: Int) -> Int? {
        guard !needle.isEmpty, haystack.count >= start + needle.count else { return nil }
        let lastStart = haystack.count - needle.count
        var i = start
        while i <= lastStart {
            var matched = true
            for j in 0..<needle.count {
                if haystack[i + j] != needle[j] {
                    matched = false
                    break
                }
            }
            if matched { return i }
            i += 1
        }
        return nil
    }
}
