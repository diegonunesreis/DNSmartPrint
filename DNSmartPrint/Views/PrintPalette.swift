import SwiftUI

struct PrintPalette {
    let isDark: Bool
    func color(_ dark: UInt32, _ light: UInt32) -> Color { Color(hex: isDark ? dark : light) }
    var window: Color { color(0x1E1E21, 0xF5F5F7) }
    var sidebar: Color { color(0x252528, 0xECECF0) }
    var panel: Color { color(0x252528, 0xF6F6F8) }
    var surface: Color { color(0x303034, 0xFFFFFF) }
    var hover: Color { color(0x37373C, 0xE1E1E7) }
    var canvas: Color { color(0x19191C, 0xE4E5E9) }
    var grid: Color { color(0x242428, 0xD6D7DD) }
    var line: Color { color(0x3A3A40, 0xD1D2D9) }
    var text: Color { color(0xF0F0F2, 0x202127) }
    var muted: Color { color(0xA0A0AB, 0x5E606C) }
    var dim: Color { color(0x777783, 0x777985) }
    var accent: Color { color(0x3B90FB, 0x1675E8) }
    var blue: Color { color(0x0879EF, 0x0875E6) }
    var select: Color { color(0x254366, 0xD4E5FF) }
    var selected: Color { color(0xBCD9FF, 0x1354A3) }
    var green: Color { color(0x5BC68B, 0x19844D) }
    var red: Color { color(0xFF5B5F, 0xD8353B) }
    var shadow: Color { color(0x000000, 0x303040).opacity(isDark ? 0.32 : 0.14) }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}
