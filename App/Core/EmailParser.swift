import Foundation

public struct ParsedEmail: Equatable, Sendable {
    public let subject: String
    public let from: String
    public let body: String
    public let htmlFallbackBody: String

    public init(subject: String, from: String, body: String, htmlFallbackBody: String = "") {
        self.subject = subject
        self.from = from
        self.body = body
        self.htmlFallbackBody = htmlFallbackBody
    }

    public var combinedText: String {
        if subject.isEmpty { return body }
        if body.isEmpty { return subject }
        return "\(subject)\n\(body)"
    }

    public var fallbackCombinedText: String? {
        guard !htmlFallbackBody.isEmpty, htmlFallbackBody != body else { return nil }
        if subject.isEmpty { return htmlFallbackBody }
        return "\(subject)\n\(htmlFallbackBody)"
    }
}

public enum EmailParser {
    private static let mimeEncodedWordRegex = try? NSRegularExpression(pattern: #"=\?([^?]+)\?([bBqQ])\?([^?]*)\?="#)
    private static let adjacentEncodedWordWhitespaceRegex = try? NSRegularExpression(pattern: #"\?=[ \t\r\n]+=\?"#)
    private static let scriptTagRegex = try? NSRegularExpression(pattern: #"(?is)<script[^>]*>.*?</script>"#)
    private static let styleTagRegex = try? NSRegularExpression(pattern: #"(?is)<style[^>]*>.*?</style>"#)
    private static let commentTagRegex = try? NSRegularExpression(pattern: #"(?is)<!--.*?-->"#)
    private static let htmlTagRegex = try? NSRegularExpression(pattern: #"(?is)<[^>]+>"#)
    private static let whitespaceRegex = try? NSRegularExpression(pattern: #"[ \t\r\n]+"#)
    private static let decimalEntityRegex = try? NSRegularExpression(pattern: #"&#(\d+);"#)
    private static let hexEntityRegex = try? NSRegularExpression(pattern: #"&#[xX]([0-9a-fA-F]+);"#)

    public static func parseEMLX(at url: URL) throws -> ParsedEmail {
        let data = try Data(contentsOf: url)
        return parseEMLX(data: data)
    }

    public static func parseEMLX(data: Data) -> ParsedEmail {
        let messageData = stripEMLXFraming(data)
        return parseRFC822(data: messageData)
    }

    public static func parseRFC822(data: Data) -> ParsedEmail {
        let (headers, bodyData) = splitHeadersAndBody(data: data)
        let subject = decodeMIMEHeader(headers["subject"] ?? "")
        let from = decodeMIMEHeader(headers["from"] ?? "")

        let contentType = headers["content-type"] ?? "text/plain; charset=utf-8"
        let transferEncoding = headers["content-transfer-encoding"] ?? "7bit"

        let extracted = extractBestBody(
            contentType: contentType,
            transferEncoding: transferEncoding,
            bodyData: bodyData
        )
        let primary = (extracted.plain ?? extracted.htmlFallback ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = (extracted.plain != nil ? extracted.htmlFallback ?? "" : "").trimmingCharacters(in: .whitespacesAndNewlines)

        return ParsedEmail(subject: subject, from: from, body: primary, htmlFallbackBody: fallback)
    }

    private static func stripEMLXFraming(_ data: Data) -> Data {
        guard let newlineIndex = data.firstIndex(of: 0x0A) else {
            return data
        }
        let firstLineData = data[data.startIndex..<newlineIndex]
        guard let firstLine = String(data: firstLineData, encoding: .ascii)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let byteCount = Int(firstLine),
              byteCount > 0 else {
            return data
        }

        let messageStart = data.index(after: newlineIndex)
        let available = data.distance(from: messageStart, to: data.endIndex)
        let messageLength = min(byteCount, available)
        let messageEnd = data.index(messageStart, offsetBy: messageLength)
        return Data(data[messageStart..<messageEnd])
    }

    private static func splitHeadersAndBody(data: Data) -> (headers: [String: String], body: Data) {
        let bytes = [UInt8](data)
        var headerEnd = bytes.count
        var bodyStart = bytes.count

        var i = 0
        while i < bytes.count {
            if i + 3 < bytes.count && bytes[i] == 0x0D && bytes[i + 1] == 0x0A && bytes[i + 2] == 0x0D && bytes[i + 3] == 0x0A {
                headerEnd = i
                bodyStart = i + 4
                break
            } else if i + 1 < bytes.count && bytes[i] == 0x0A && bytes[i + 1] == 0x0A {
                headerEnd = i
                bodyStart = i + 2
                break
            }
            i += 1
        }

        let headerData = Data(bytes[0..<headerEnd])
        let bodyData = bodyStart < bytes.count ? Data(bytes[bodyStart..<bytes.count]) : Data()
        let headerString = String(data: headerData, encoding: .utf8)
            ?? String(data: headerData, encoding: .isoLatin1)
            ?? ""

        let normalizedHeaders = headerString
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var headers: [String: String] = [:]
        var lastKey: String?
        for rawLine in normalizedHeaders.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.isEmpty { continue }
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), let key = lastKey {
                headers[key] = (headers[key] ?? "") + " " + line.trimmingCharacters(in: .whitespaces)
            } else if let colonIndex = line.firstIndex(of: ":") {
                let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
                lastKey = key
            }
        }

        return (headers, bodyData)
    }

    private static let maxMultipartDepth = 16

    private static func extractBestBody(
        contentType: String,
        transferEncoding: String,
        bodyData: Data,
        depth: Int = 0
    ) -> (plain: String?, htmlFallback: String?) {
        guard depth < Self.maxMultipartDepth else { return (nil, nil) }
        let lowerType = contentType.lowercased()

        if lowerType.contains("multipart/"), let boundary = extractParameter("boundary", from: contentType) {
            let delimiterData = Data("--\(boundary)".utf8)
            let parts = splitMultipartBody(bodyData, boundary: delimiterData)
            var plainResult: String?
            var htmlFallback: String?

            for part in parts {
                let (partHeaders, partBody) = splitHeadersAndBody(data: part)
                let disposition = (partHeaders["content-disposition"] ?? "").lowercased()
                if disposition.contains("attachment") {
                    continue
                }

                let partType = partHeaders["content-type"] ?? "text/plain; charset=utf-8"
                let partEncoding = partHeaders["content-transfer-encoding"] ?? "7bit"
                let partLowerType = partType.lowercased()

                if partLowerType.contains("multipart/") {
                    let nested = extractBestBody(
                        contentType: partType,
                        transferEncoding: partEncoding,
                        bodyData: partBody,
                        depth: depth + 1
                    )
                    if plainResult == nil, let nestedPlain = nested.plain {
                        plainResult = nestedPlain
                    }
                    if htmlFallback == nil, let nestedHTML = nested.htmlFallback {
                        htmlFallback = nestedHTML
                    }
                } else if partLowerType.contains("text/plain") && plainResult == nil {
                    let decoded = decodeBody(partBody, contentType: partType, transferEncoding: partEncoding)
                    if !decoded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        plainResult = decoded
                    }
                } else if partLowerType.contains("text/html") && htmlFallback == nil {
                    let decodedHTML = decodeBody(partBody, contentType: partType, transferEncoding: partEncoding)
                    let stripped = stripHTML(decodedHTML)
                    if !stripped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        htmlFallback = stripped
                    }
                }
            }
            return (plainResult, htmlFallback)
        }

        let decoded = decodeBody(bodyData, contentType: contentType, transferEncoding: transferEncoding)
        if lowerType.contains("text/html") {
            return (nil, stripHTML(decoded))
        }
        return (decoded, nil)
    }

    private static func splitMultipartBody(_ data: Data, boundary: Data) -> [Data] {
        let bytes = [UInt8](data)
        let delim = [UInt8](boundary)
        guard !delim.isEmpty, bytes.count >= delim.count else { return [] }

        var positions: [Int] = []
        var i = 0
        while i <= bytes.count - delim.count {
            if bytes[i] == delim[0] {
                var matched = true
                for j in 1..<delim.count where bytes[i + j] != delim[j] {
                    matched = false
                    break
                }
                if matched {
                    let startsAtLineStart = (i == 0) || (bytes[i - 1] == 0x0A)
                    let afterIndex = i + delim.count
                    let isValidTerminator: Bool
                    if afterIndex == bytes.count {
                        isValidTerminator = true
                    } else if bytes[afterIndex] == 0x0A || bytes[afterIndex] == 0x0D || bytes[afterIndex] == 0x20 || bytes[afterIndex] == 0x09 {
                        isValidTerminator = true
                    } else if afterIndex + 1 < bytes.count && bytes[afterIndex] == 0x2D && bytes[afterIndex + 1] == 0x2D {
                        isValidTerminator = true
                    } else {
                        isValidTerminator = false
                    }

                    if startsAtLineStart && isValidTerminator {
                        positions.append(i)
                        i += delim.count
                        continue
                    }
                }
            }
            i += 1
        }

        guard positions.count >= 2 else { return [] }
        var parts: [Data] = []
        for idx in 0..<(positions.count - 1) {
            var start = positions[idx] + delim.count
            let end = positions[idx + 1]
            // Closing boundary "--boundary--"
            if start + 1 < end && bytes[start] == 0x2D && bytes[start + 1] == 0x2D {
                break
            }
            // Skip CRLF or LF right after the boundary line.
            if start + 1 < end && bytes[start] == 0x0D && bytes[start + 1] == 0x0A {
                start += 2
            } else if start < end && bytes[start] == 0x0A {
                start += 1
            }
            if start < end {
                parts.append(Data(bytes[start..<end]))
            }
        }
        return parts
    }

    private static func decodeBody(_ data: Data, contentType: String, transferEncoding: String) -> String {
        let encoding = transferEncoding.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let decodedData: Data
        if encoding == "base64" {
            // Decode directly from Data so stray non-ASCII bytes never collapse the body to an empty string.
            if let decoded = Data(base64Encoded: data, options: .ignoreUnknownCharacters), !decoded.isEmpty {
                decodedData = decoded
            } else {
                let validBytes = data.filter { b in
                    (b >= 0x41 && b <= 0x5A)
                        || (b >= 0x61 && b <= 0x7A)
                        || (b >= 0x30 && b <= 0x39)
                        || b == 0x2B || b == 0x2F || b == 0x3D
                }
                var padded = Data(validBytes)
                let remainder = padded.count % 4
                if remainder > 0 {
                    padded.append(contentsOf: Array(repeating: UInt8(0x3D), count: 4 - remainder))
                }
                decodedData = Data(base64Encoded: padded, options: .ignoreUnknownCharacters) ?? data
            }
        } else if encoding == "quoted-printable" {
            decodedData = decodeQuotedPrintable(data)
        } else {
            decodedData = data
        }

        let charset = extractParameter("charset", from: contentType)?.lowercased() ?? "utf-8"
        return decodeText(decodedData, charset: charset)
    }

    static func decodeQuotedPrintable(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)

        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x3D { // '='
                if i + 2 < bytes.count && bytes[i + 1] == 0x0D && bytes[i + 2] == 0x0A {
                    i += 3
                    continue
                } else if i + 1 < bytes.count && bytes[i + 1] == 0x0A {
                    i += 2
                    continue
                } else if i + 2 < bytes.count,
                          let high = hexValue(bytes[i + 1]),
                          let low = hexValue(bytes[i + 2]) {
                    output.append((high << 4) | low)
                    i += 3
                    continue
                }
            }
            output.append(b)
            i += 1
        }
        return Data(output)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }

    private static func decodeText(_ data: Data, charset: String) -> String {
        let trimmed = charset.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let cfEncoding = CFStringConvertIANACharSetNameToEncoding(trimmed as CFString)
            if cfEncoding != kCFStringEncodingInvalidId {
                let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
                if let str = String(data: data, encoding: String.Encoding(rawValue: nsEncoding)) {
                    return str
                }
            }
        }
        if let str = String(data: data, encoding: .utf8) {
            return str
        }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    private static func extractParameter(_ name: String, from headerValue: String) -> String? {
        let pattern = #"(?i)\b"# + NSRegularExpression.escapedPattern(for: name) + #"\s*=\s*(?:"([^"]*)"|([^;\s]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: headerValue, range: NSRange(headerValue.startIndex..., in: headerValue)) else {
            return nil
        }
        for group in [1, 2] {
            let range = match.range(at: group)
            if range.location != NSNotFound, let swiftRange = Range(range, in: headerValue) {
                return String(headerValue[swiftRange])
            }
        }
        return nil
    }

    private static func decodeMIMEHeader(_ value: String) -> String {
        var collapsed = value
        if let wsRegex = adjacentEncodedWordWhitespaceRegex {
            collapsed = wsRegex.stringByReplacingMatches(
                in: collapsed,
                range: NSRange(collapsed.startIndex..., in: collapsed),
                withTemplate: "?==?"
            )
        }
        guard let regex = mimeEncodedWordRegex else { return collapsed }

        let mutable = NSMutableString(string: collapsed)
        let matches = regex.matches(in: collapsed, range: NSRange(location: 0, length: mutable.length))
        for match in matches.reversed() {
            guard let charsetRange = Range(match.range(at: 1), in: collapsed),
                  let encRange = Range(match.range(at: 2), in: collapsed),
                  let textRange = Range(match.range(at: 3), in: collapsed) else { continue }
            let charset = String(collapsed[charsetRange]).lowercased()
            let encoding = String(collapsed[encRange]).uppercased()
            let rawText = String(collapsed[textRange])

            let decodedData: Data
            if encoding == "B" {
                decodedData = Data(base64Encoded: rawText, options: .ignoreUnknownCharacters) ?? Data(rawText.utf8)
            } else {
                let spaced = rawText.replacingOccurrences(of: "_", with: " ")
                decodedData = decodeQuotedPrintable(Data(spaced.utf8))
            }
            let decodedString = decodeText(decodedData, charset: charset)
            mutable.replaceCharacters(in: match.range, with: decodedString)
        }
        return mutable as String
    }

    public static func stripHTML(_ html: String) -> String {
        var text = html
        for regex in [scriptTagRegex, styleTagRegex, commentTagRegex].compactMap({ $0 }) {
            text = regex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: " "
            )
        }

        if let tagRegex = htmlTagRegex {
            text = tagRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: " "
            )
        }

        text = decodeHTMLEntities(text)

        if let wsRegex = whitespaceRegex {
            text = wsRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: " "
            )
        }

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")

        if let numericRegex = decimalEntityRegex {
            let mutable = NSMutableString(string: result)
            let matches = numericRegex.matches(in: result, range: NSRange(location: 0, length: mutable.length))
            for match in matches.reversed() {
                if let range = Range(match.range(at: 1), in: result),
                   let codePoint = UInt32(result[range]),
                   let scalar = Unicode.Scalar(codePoint) {
                    mutable.replaceCharacters(in: match.range, with: String(scalar))
                }
            }
            result = mutable as String
        }

        if let hexRegex = hexEntityRegex {
            let mutable = NSMutableString(string: result)
            let matches = hexRegex.matches(in: result, range: NSRange(location: 0, length: mutable.length))
            for match in matches.reversed() {
                if let range = Range(match.range(at: 1), in: result),
                   let codePoint = UInt32(result[range], radix: 16),
                   let scalar = Unicode.Scalar(codePoint) {
                    mutable.replaceCharacters(in: match.range, with: String(scalar))
                }
            }
            result = mutable as String
        }
        return result
    }
}
