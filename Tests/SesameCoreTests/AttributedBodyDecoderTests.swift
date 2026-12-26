import Foundation
import Testing
@testable import SesameCore

@Suite("AttributedBodyDecoder")
struct AttributedBodyDecoderTests {
    @Test("Decodes streamtyped NSString payload with 1-byte length")
    func decodesShortTypedStream() {
        let text = "【GitHub】验证码 731464"
        let utf8 = [UInt8](text.utf8)
        var blob = Data([0x04, 0x0B])
        blob.append(contentsOf: Array("streamtyped".utf8))
        blob.append(contentsOf: Array("NSString".utf8))
        blob.append(contentsOf: [0x01, 0x94, 0x84, 0x01, 0x2B, UInt8(utf8.count)])
        blob.append(contentsOf: utf8)
        blob.append(contentsOf: [0x86, 0x84])

        #expect(AttributedBodyDecoder.decode(blob) == text)
    }

    @Test("Decodes streamtyped NSString payload with 2-byte length (0x81)")
    func decodesLongTypedStream() {
        let text = String(repeating: "验证码是 889900，", count: 15)
        let utf8 = [UInt8](text.utf8)
        var blob = Data("NSString".utf8)
        blob.append(contentsOf: [0x01, 0x2B, 0x81, UInt8(utf8.count & 0xFF), UInt8((utf8.count >> 8) & 0xFF)])
        blob.append(contentsOf: utf8)

        #expect(AttributedBodyDecoder.decode(blob) == text)
    }

    @Test("Decodes bplist00 NSKeyedArchiver NSAttributedString")
    func decodesKeyedArchive() throws {
        let attributed = NSAttributedString(string: "Your security code is 456123")
        let data = try NSKeyedArchiver.archivedData(withRootObject: attributed, requiringSecureCoding: true)
        #expect(AttributedBodyDecoder.decode(data) == "Your security code is 456123")
    }

    @Test("Returns nil for empty or invalid data")
    func handlesInvalidData() {
        #expect(AttributedBodyDecoder.decode(Data()) == nil)
        #expect(AttributedBodyDecoder.decode(Data([0x00, 0x01, 0x02])) == nil)
    }
}
