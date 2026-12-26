import Foundation

public enum VerificationCodeParser {
    private static let maxKeywordDistance = 100
    private static let maxContentLength = 32_768

    private static let noisePatterns: [String] = [
        // Limit URLs to ASCII URL characters so Chinese text/punctuation after a URL is preserved.
        #"https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+"#,
        #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
        #"\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"#,
        #"\b\d{4}[-/.]\d{1,2}[-/.]\d{1,2}\b"#,
        #"\b\d{1,2}:\d{2}(?::\d{2})?\b"#,
        #"(?<!\d)1[3-9]\d{9}(?!\d)"#,
        #"(?<!\d)\d{9,}(?!\d)"#,
    ]

    private static let compiledNoiseRegexes: [NSRegularExpression] = noisePatterns.compactMap {
        try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
    }

    private static let defaultCompiledCodeRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: AppConfig.defaultCodeRegex, options: [])

    public static func validateRegex(_ pattern: String) -> String? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        do {
            _ = try NSRegularExpression(pattern: trimmed, options: [])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public static func isSenderAllowed(sender: String?, config: AppConfig) -> Bool {
        let blocklist = config.senderBlocklist
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let allowlist = config.senderAllowlist
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }

        let normalizedSender = (sender ?? "").lowercased()

        if !blocklist.isEmpty && !normalizedSender.isEmpty {
            if blocklist.contains(where: { normalizedSender.contains($0) }) {
                return false
            }
        }

        if !allowlist.isEmpty {
            guard !normalizedSender.isEmpty else { return false }
            return allowlist.contains(where: { normalizedSender.contains($0) })
        }

        return true
    }

    public static func extractCode(
        from content: String,
        sender: String? = nil,
        config: AppConfig = .default
    ) -> String? {
        guard isSenderAllowed(sender: sender, config: config) else {
            return nil
        }

        // Bound input size to avoid pathological regex backtracking on huge email bodies.
        let boundedContent = content.count > maxContentLength
            ? String(content.prefix(maxContentLength))
            : content

        let maskedContent = maskNoise(in: boundedContent)
        let keywordRanges = findKeywordRanges(in: maskedContent, keywords: config.keywords)
        guard !keywordRanges.isEmpty else {
            return nil
        }

        let trimmedPattern = config.codeRegex.trimmingCharacters(in: .whitespacesAndNewlines)
        let isCustomRegex = !trimmedPattern.isEmpty && trimmedPattern != AppConfig.defaultCodeRegex
        guard let candidateRegex = compileCodeRegex(pattern: trimmedPattern) else {
            return nil
        }

        let fullRange = NSRange(location: 0, length: (maskedContent as NSString).length)
        let nsOriginal = boundedContent as NSString
        let nsMasked = maskedContent as NSString

        var bestCode: String?
        var bestDistance = Int.max
        var bestIsAfterKeyword = false

        for match in candidateRegex.matches(in: maskedContent, options: [], range: fullRange) {
            let range = match.range
            guard range.location != NSNotFound, range.length > 0 else { continue }
            guard hasValidTokenBoundaries(in: nsMasked, range: range) else { continue }

            let code = nsOriginal.substring(with: range)
            guard isValidCandidate(code, isCustomRegex: isCustomRegex) else { continue }

            for keywordRange in keywordRanges {
                let (distance, isAfter) = boundaryDistance(from: range, to: keywordRange)
                guard distance <= maxKeywordDistance else { continue }

                if distance < bestDistance || (distance == bestDistance && isAfter && !bestIsAfterKeyword) {
                    bestDistance = distance
                    bestIsAfterKeyword = isAfter
                    bestCode = code
                }
            }
        }

        return bestCode
    }

    private static func compileCodeRegex(pattern: String) -> NSRegularExpression? {
        if !pattern.isEmpty, let custom = try? NSRegularExpression(pattern: pattern, options: []) {
            return custom
        }
        return defaultCompiledCodeRegex
    }

    private static func findKeywordRanges(in text: String, keywords: [String]) -> [NSRange] {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var ranges: [NSRange] = []

        for rawKeyword in keywords {
            let keyword = rawKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyword.isEmpty else { continue }
            let requiresWordBoundaries = keyword.allSatisfy(\.isASCII)

            var searchRange = fullRange
            while searchRange.location < nsText.length {
                let found = nsText.range(
                    of: keyword,
                    options: [.caseInsensitive],
                    range: searchRange
                )
                guard found.location != NSNotFound else { break }

                if !requiresWordBoundaries || hasASCIIWordBoundaries(in: nsText, range: found) {
                    ranges.append(found)
                }

                let nextLocation = found.location + max(found.length, 1)
                if nextLocation >= nsText.length { break }
                searchRange = NSRange(location: nextLocation, length: nsText.length - nextLocation)
            }
        }

        return ranges
    }

    private static func hasASCIIWordBoundaries(in text: NSString, range: NSRange) -> Bool {
        if range.location > 0, isASCIILetter(text.character(at: range.location - 1)) {
            return false
        }
        let end = range.location + range.length
        if end < text.length, isASCIILetter(text.character(at: end)) {
            return false
        }
        return true
    }

    /// Replaces noise spans (URLs, emails, UUIDs, dates, phone numbers, long numeric IDs)
    /// with ASCII spaces of the same UTF-16 length so match offsets stay aligned with `content`.
    static func maskNoise(in text: String) -> String {
        let mutable = NSMutableString(string: text)

        for regex in compiledNoiseRegexes {
            let fullRange = NSRange(location: 0, length: mutable.length)
            let matches = regex.matches(in: mutable as String, options: [], range: fullRange)
            for match in matches.reversed() {
                let spaces = String(repeating: " ", count: match.range.length)
                mutable.replaceCharacters(in: match.range, with: spaces)
            }
        }

        return mutable as String
    }

    private static func hasValidTokenBoundaries(in text: NSString, range: NSRange) -> Bool {
        if range.location > 0 {
            let prev = text.character(at: range.location - 1)
            if isASCIIAlphanumeric(prev) || prev == 0x2D {
                return false
            }
        }
        let end = range.location + range.length
        if end < text.length {
            let next = text.character(at: end)
            if isASCIIAlphanumeric(next) || next == 0x2D {
                return false
            }
        }
        return true
    }

    private static func isASCIILetter(_ unit: unichar) -> Bool {
        (unit >= 0x41 && unit <= 0x5A) || (unit >= 0x61 && unit <= 0x7A)
    }

    private static func isASCIIAlphanumeric(_ unit: unichar) -> Bool {
        (unit >= 0x30 && unit <= 0x39) || isASCIILetter(unit)
    }

    private static func isValidCandidate(_ code: String, isCustomRegex: Bool) -> Bool {
        guard code.contains(where: { $0.isASCII && $0.isNumber }) else {
            return false
        }
        if code.hasPrefix("-") || code.hasSuffix("-") {
            return false
        }
        if isCustomRegex {
            return true
        }
        if code.filter({ $0 == "-" }).count > 1 {
            return false
        }
        let compactCount = code.replacingOccurrences(of: "-", with: "").count
        return (4...8).contains(compactCount)
    }

    private static func boundaryDistance(from candidate: NSRange, to keyword: NSRange) -> (distance: Int, isAfter: Bool) {
        let candidateStart = candidate.location
        let candidateEnd = candidate.location + candidate.length
        let keywordStart = keyword.location
        let keywordEnd = keyword.location + keyword.length

        if candidateStart >= keywordEnd {
            return (candidateStart - keywordEnd, true)
        } else if candidateEnd <= keywordStart {
            return (keywordStart - candidateEnd, false)
        } else {
            return (0, true)
        }
    }
}
