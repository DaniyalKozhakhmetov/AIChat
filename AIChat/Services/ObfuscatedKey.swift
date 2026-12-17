import Foundation

/// Ключ API в обфусцированном виде: байты ключа, сложенные по XOR со случайной солью.
///
/// Значение `ObfuscatedKey.anthropic` генерирует при каждой сборке скрипт
/// `Scripts/obfuscate-api-key.sh` из `ANTHROPIC_API_KEY` (Secrets.xcconfig), поэтому
/// ключа нет открытым текстом ни в Info.plist, ни в бинарнике (`strings` его не покажет).
/// Это защита только от поверхностного просмотра, а не от реверс-инжиниринга:
/// в продакшене ключ хранится на своём сервере, а не в приложении.
struct ObfuscatedKey: Equatable, Sendable {
    let bytes: [UInt8]
    let salt: [UInt8]

    /// Исходный ключ; пустая строка, если ключ не задан.
    func reveal() -> String {
        guard !bytes.isEmpty, !salt.isEmpty else { return "" }
        let plain = bytes.enumerated().map { index, byte in byte ^ salt[index % salt.count] }
        return String(decoding: plain, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Обратная операция: та же, что выполняет скрипт сборки.
    static func obfuscate(_ key: String, salt: [UInt8]) -> ObfuscatedKey {
        precondition(!salt.isEmpty, "Соль не может быть пустой")
        let bytes = Array(key.utf8).enumerated().map { index, byte in byte ^ salt[index % salt.count] }
        return ObfuscatedKey(bytes: bytes, salt: salt)
    }
}
