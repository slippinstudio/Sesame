import Foundation
import Testing
@testable import SesameCore

@Suite("EmailParser")
struct EmailParserTests {
    @Test("Parses .emlx framing and prefers text/plain")
    func parsesEMLXMultipart() {
        let rfc822 = """
        From: GitHub <noreply@github.com>\r
        Subject: Your verification code\r
        Content-Type: multipart/alternative; boundary="BOUND"\r
        \r
        --BOUND\r
        Content-Type: text/plain; charset=utf-8\r
        \r
        Your verification code is: 908172\r
        --BOUND\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <html><body><p>HTML code: 111111</p></body></html>\r
        --BOUND--\r
        """
        let emlx = "\(rfc822.utf8.count)\n\(rfc822)\n<plist></plist>"
        let parsed = EmailParser.parseEMLX(data: Data(emlx.utf8))

        #expect(parsed.from.contains("github.com"))
        #expect(parsed.subject == "Your verification code")
        #expect(parsed.body.contains("908172"))
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "908172")
    }

    @Test("Falls back to stripped HTML when text/plain is absent")
    func parsesHTMLOnlyEmail() {
        let rfc822 = """
        From: Service <no-reply@service.com>\r
        Subject: Login\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <html><head><style>body{color:#333333;}</style></head><body><p>Your code is&nbsp;<b>567890</b></p></body></html>
        """
        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "567890")
    }

    @Test("Decodes base64 body and MIME UTF-8 subject")
    func decodesBase64AndSubject() {
        let bodyBase64 = Data("您的验证码是 314159，请勿泄露。".utf8).base64EncodedString()
        let subjectBase64 = Data("登录验证".utf8).base64EncodedString()
        let rfc822 = """
        From: Auth <auth@example.com>\r
        Subject: =?UTF-8?B?\(subjectBase64)?=\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Transfer-Encoding: base64\r
        \r
        \(bodyBase64)
        """
        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(parsed.subject == "登录验证")
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "314159")
    }

    @Test("Decodes quoted-printable body")
    func decodesQuotedPrintable() {
        let rfc822 = """
        From: Team <team@example.com>\r
        Subject: Security\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Transfer-Encoding: quoted-printable\r
        \r
        Verification code=3A =\r
        642891
        """
        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "642891")
    }

    @Test("Handles base64 body with stray non-ASCII bytes")
    func decodesBase64WithStrayNonASCII() {
        var body = Data("Your code is 774411".utf8).base64EncodedData()
        body.append(contentsOf: [0xC2, 0xA0]) // trailing non-ASCII noise
        var rfc822 = Data("From: Auth <auth@example.com>\r\nSubject: Login\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: base64\r\n\r\n".utf8)
        rfc822.append(body)
        let parsed = EmailParser.parseRFC822(data: rfc822)
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "774411")
    }

    @Test("Handles prefix-overlapping nested multipart boundaries")
    func parsesNestedMultipartBoundaries() {
        let rfc822 = """
        From: Mailer <noreply@example.com>\r
        Subject: Auth\r
        Content-Type: multipart/mixed; boundary="PART"\r
        \r
        --PART\r
        Content-Type: multipart/alternative; boundary="PART_INNER"\r
        \r
        --PART_INNER\r
        Content-Type: text/plain; charset=utf-8\r
        \r
        Verification code: 339922\r
        --PART_INNER--\r
        --PART--\r
        """
        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "339922")
    }

    @Test("Decodes adjacent RFC 2047 encoded words and hex HTML entities")
    func decodesAdjacentMIMEWordsAndHexEntity() {
        let p1 = Data("验证".utf8).base64EncodedString()
        let p2 = Data("码".utf8).base64EncodedString()
        let rfc822 = """
        From: Team <team@example.com>\r
        Subject: =?UTF-8?B?\(p1)?= =?UTF-8?B?\(p2)?=\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <p>&#x31;&#x32;&#x33;&#x34;&#x35;&#x36;</p>
        """
        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(parsed.subject == "验证码")
        #expect(parsed.body == "123456")
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == "123456")
    }

    @Test("Skips attachment parts and exposes HTML fallback when text/plain is placeholder")
    func skipsAttachmentsAndExposesHTMLFallback() {
        let rfc822 = """
        From: Service <no-reply@example.com>\r
        Subject: Sign in\r
        Content-Type: multipart/mixed; boundary="MIX"\r
        \r
        --MIX\r
        Content-Type: text/plain; charset=utf-8\r
        Content-Disposition: attachment; filename="note.txt"\r
        \r
        Verification code: 000000\r
        --MIX\r
        Content-Type: multipart/alternative; boundary="ALT"\r
        \r
        --ALT\r
        Content-Type: text/plain; charset=utf-8\r
        \r
        Please view this email in HTML.\r
        --ALT\r
        Content-Type: text/html; charset=utf-8\r
        \r
        <html><body><p>Your verification code is 654987</p></body></html>\r
        --ALT--\r
        --MIX--\r
        """
        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(VerificationCodeParser.extractCode(from: parsed.combinedText, sender: parsed.from) == nil)
        #expect(parsed.fallbackCombinedText != nil)
        #expect(VerificationCodeParser.extractCode(from: parsed.fallbackCombinedText ?? "", sender: parsed.from) == "654987")
    }

    @Test("Stops recursing on deeply nested multipart payloads")
    func capsMultipartRecursionDepth() {
        var rfc822 = "From: Mailer <noreply@example.com>\r\nSubject: Deep\r\n"
        var body = "Content-Type: text/plain; charset=utf-8\r\n\r\nVerification code: 123456\r\n"
        for level in stride(from: 64, through: 1, by: -1) {
            let boundary = "B\(level)"
            body = "Content-Type: multipart/mixed; boundary=\"\(boundary)\"\r\n\r\n--\(boundary)\r\n\(body)--\(boundary)--\r\n"
        }
        rfc822 += body

        let parsed = EmailParser.parseRFC822(data: Data(rfc822.utf8))
        #expect(parsed.body.isEmpty)
        #expect(parsed.htmlFallbackBody.isEmpty)
    }
}
