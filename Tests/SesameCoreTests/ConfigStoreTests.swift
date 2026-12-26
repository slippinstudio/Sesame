import Foundation
import Testing
@testable import SesameCore

@Suite("ConfigStore")
struct ConfigStoreTests {
    @Test("Returns defaults when config file does not exist")
    func loadsDefaultsWhenMissing() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sesame-config-missing-\(UUID().uuidString)/config.json")
        let store = ConfigStore(fileURL: url)
        #expect(try store.load() == .default)
    }

    @Test("Roundtrips saved configuration atomically")
    func roundtripsConfig() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sesame-config-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ConfigStore(fileURL: dir.appendingPathComponent("config.json"))
        var config = AppConfig.default
        config.autoPaste = true
        config.restoreClipboard = true
        config.customMailDirectory = "/tmp/mail"
        config.senderAllowlist = ["1069", "github.com"]

        try store.save(config)
        let loaded = try store.load()
        #expect(loaded == config)
    }

    @Test("Fills missing fields with defaults for partial JSON")
    func decodesPartialJSON() throws {
        let data = Data(#"{"autoPaste": true}"#.utf8)
        let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
        #expect(decoded.autoPaste == true)
        #expect(decoded.autoCopy == true)
        #expect(decoded.autoEnter == false)
        #expect(decoded.directInput == false)
        #expect(decoded.launchAtLogin == true)
        #expect(decoded.listenMessages == true)
        #expect(decoded.listenMail == false)
        #expect(decoded.floatingWindowEnabled == false)
        #expect(decoded.keywords == AppConfig.defaultKeywords)
    }
}
