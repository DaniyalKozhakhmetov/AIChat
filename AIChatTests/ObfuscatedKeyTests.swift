import Foundation
import Testing
@testable import AIChat

struct ObfuscatedKeyTests {
    private let key = "sk-ant-api03-test_KEY-0123456789"
    private let salt: [UInt8] = [0x5A, 0xC3, 0x01, 0xFF, 0x7E]

    @Test func revealRestoresOriginalKey() {
        #expect(ObfuscatedKey.obfuscate(key, salt: salt).reveal() == key)
    }

    @Test func storedBytesDoNotContainPlainKey() {
        let obfuscated = ObfuscatedKey.obfuscate(key, salt: salt)
        #expect(obfuscated.bytes.count == key.utf8.count)
        #expect(obfuscated.bytes != Array(key.utf8))
        #expect(!String(decoding: obfuscated.bytes, as: UTF8.self).contains("sk-ant"))
    }

    @Test func emptyKeyRevealsEmptyString() {
        #expect(ObfuscatedKey(bytes: [], salt: salt).reveal() == "")
        #expect(ObfuscatedKey(bytes: [], salt: []).reveal() == "")
    }

    @Test func surroundingWhitespaceIsTrimmed() {
        #expect(ObfuscatedKey.obfuscate("  \(key) \n", salt: salt).reveal() == key)
    }
}
