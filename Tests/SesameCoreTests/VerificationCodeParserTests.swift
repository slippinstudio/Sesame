import Testing
@testable import SesameCore

@Suite("VerificationCodeParser")
struct VerificationCodeParserTests {
    @Test("Matches all 24 legacy MessAuto2 test cases")
    func legacyTestCases() {
        let cases: [(String, String?)] = [
            (
                "【自如网】自如验证码 356407，有效时间为一分钟，请勿将验证码告知任何人！如非您本人操作，请及时致电4001001111",
                "356407"
            ),
            (
                "【腾讯云】尊敬的腾讯云用户，您的账号（账号 ID：100022305033，昵称：724818342@qq.com）下有 1 个域名即将到期：xjp.asia 将于北京时间 2023-11-01 到期。域名过期三天后仍未续费，将会停止正常解析，为避免影响您的业务正常使用，请及时登录腾讯云进行续费：https://mc.tencent.com/N1op7G3l，详情可查看邮件或站内信。",
                nil
            ),
            ("【AIdea】您的验证码为：282443，请勿泄露于他人！", "282443"),
            ("【Microsoft】将 12345X 初始化Microsoft账户安全代码", "12345X"),
            ("【百度账号】验证码：534571 。验证码提供他人可能导致百度账号被盗，请勿转发或泄漏。", "534571"),
            ("【必胜客】116352（动态验证码），请在30分钟内填写", "116352"),
            ("This output contains a captcha with non-alphanumeric characters: ABCD123", "ABCD123"),
            ("【智谱AI】您的验证码为210465，请于3分钟内使用，若非本人操作，请忽略本短信。", "210465"),
            ("【倒三角】易支撑（登录）——您的账号W8406772本次登录验证码为666684，请勿泄露，有效时间5分钟，如非本人操作请忽略本短信。", "666684"),
            ("【APPLE】Apple ID代码为：724818。请勿与他人共享。", "724818"),
            ("【腾讯云】验证码：134560，5分钟内有效，为了保障您的账户安全，请勿向他人泄漏验证码信息", "134560"),
            ("If this was you, your verification code is: 047289 If you didn't request i： click here to deny.", "047289"),
            ("your code is 432141", "432141"),
            ("由XXXX发送，验证码：678571，验证码有效期2分钟，切勿将验证码泄露于他人。发送时间：2025-08-19 XX:XX:XX", "678571"),
            ("【CSDN】678571是你的验证码，有效期2分钟，切勿将验证码泄露于他人。发送时间：2025-08-19 XX:XX:XX", "678571"),
            ("Citi ID Code: 12345678 We'll NEVER call or text for this code.", "12345678"),
            ("Code is: RKJ-YP6 We'll NEVER call or text for this code.", "RKJ-YP6"),
            ("【google】your code is G-23414", "G-23414"),
            (
                "As a token of our appreciation, upon completing the survey, you will get a 10% discount promo code on your first payment. Your feedback is invaluable to us, and we are committed to making your experience as rewarding and effective as possible.",
                nil
            ),
            (
                "Hey LeeeSe2!A sign in attempt requires further verification because we did not recognize your device. To complete the sign in, enter the verification code on the unrecognized device. Device: Safari on macOS Verification code: 731464 If you did not attempt to sign in to your account, your password may be compromised.",
                "731464"
            ),
            ("code 723333\nContent-Type: text/html; charset=UTF-8", "723333"),
            ("【XXX】您在2024-04-02 17:23:35登录系统的动态密码为：524678", "524678"),
            ("您好, 请确认是您本人操作，用户15670006000登录验证码为:809198，有效期5分钟。[XXX统一门户]", "809198"),
        ]

        for (input, expected) in cases {
            let actual = VerificationCodeParser.extractCode(from: input)
            #expect(actual == expected, "Input: \(input)")
        }
    }

    @Test("Issue #98 regression: ignores phone numbers adjacent to keyword")
    func ignoresPhoneNumberAdjacentToKeyword() {
        let message = "【测试】您的验证码为：654321，绑定手机号13812345678"
        #expect(VerificationCodeParser.extractCode(from: message) == "654321")

        let phoneBefore = "【测试】手机号13812345678验证码：918273，请勿泄露。"
        #expect(VerificationCodeParser.extractCode(from: phoneBefore) == "918273")

        let phoneOnly = "您的手机号13812345678正在请求验证码"
        #expect(VerificationCodeParser.extractCode(from: phoneOnly) == nil)
    }

    @Test("Respects sender allowlist and blocklist")
    func senderFiltering() {
        var config = AppConfig.default
        config.senderBlocklist = ["spam"]
        #expect(VerificationCodeParser.extractCode(from: "验证码 123456", sender: "spam@example.com", config: config) == nil)
        #expect(VerificationCodeParser.extractCode(from: "验证码 123456", sender: "bank@example.com", config: config) == "123456")

        config.senderAllowlist = ["1069", "github"]
        #expect(VerificationCodeParser.extractCode(from: "验证码 123456", sender: "noreply@github.com", config: config) == "123456")
        #expect(VerificationCodeParser.extractCode(from: "验证码 123456", sender: "other@example.com", config: config) == nil)
        #expect(VerificationCodeParser.extractCode(from: "验证码 123456", sender: nil, config: config) == nil)
    }

    @Test("Ignores keywords inside URLs or email addresses")
    func ignoresKeywordsInsideNoise() {
        let message = "Visit https://example.com/code/status for details about order 2026"
        #expect(VerificationCodeParser.extractCode(from: message) == nil)
    }

    @Test("Requires ASCII word boundaries for English keywords")
    func enforcesASCIIKeywordBoundaries() {
        #expect(VerificationCodeParser.extractCode(from: "Your package barcode 847291 has shipped") == nil)
        #expect(VerificationCodeParser.extractCode(from: "Your postcode 100020 is updated") == nil)
        #expect(VerificationCodeParser.extractCode(from: "Your errorCode is 404123") == nil)
        #expect(VerificationCodeParser.extractCode(from: "Your code is 847291") == "847291")
    }

    @Test("Supports 8-digit hyphenated codes and masks UUIDs")
    func hyphenatedAndUUIDCases() {
        #expect(VerificationCodeParser.extractCode(from: "Your verification code is 1234-5678") == "1234-5678")
        #expect(VerificationCodeParser.extractCode(from: "code ref 550e8400-e29b-41d4-a716-446655440000") == nil)
    }

    @Test("Does not swallow Chinese text following a URL")
    func chineseTextAfterURL() {
        let message = "【某平台】请访问https://example.com，您的验证码是123456，5分钟内有效。"
        #expect(VerificationCodeParser.extractCode(from: message) == "123456")
    }

    @Test("Validates custom regex syntax")
    func validatesRegexSyntax() {
        #expect(VerificationCodeParser.validateRegex(#"\d{6}"#) == nil)
        #expect(VerificationCodeParser.validateRegex("") == nil)
        #expect(VerificationCodeParser.validateRegex("[unclosed") != nil)
    }

    @Test("Falls back to default regex when custom regex is invalid")
    func invalidCustomRegexFallsBack() {
        var config = AppConfig.default
        config.codeRegex = "[unclosed"
        #expect(VerificationCodeParser.extractCode(from: "您的验证码：246810", config: config) == "246810")
    }
}
