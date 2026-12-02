import SwiftUI

/// Фирменные цвета OXION (как в приложении)
extension Color {
    static let oxLime = Color(red: 0xB2 / 255, green: 0xEE / 255, blue: 0x37 / 255)
    static let oxOnLime = Color(red: 0x0F / 255, green: 0x10 / 255, blue: 0x12 / 255)
    static let oxCardDark = Color(red: 0x18 / 255, green: 0x19 / 255, blue: 0x1C / 255)
    static let oxHintDark = Color(red: 0x8A / 255, green: 0x8A / 255, blue: 0x83 / 255)
}

extension Int64 {
    /// «4,2 МБ»
    var fileSizeText: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
