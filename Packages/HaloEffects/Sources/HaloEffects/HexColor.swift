import CoreGraphics
import Foundation

/// A six-digit RGB or eight-digit RGBA color in the sRGB color space.
public enum HexColor {
    public static func parse(_ hex: String) -> CGColor? {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("#") ? trimmed.dropFirst() : trimmed[...]
        let count = digits.utf8.count
        guard count == 6 || count == 8,
              digits.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let value = UInt32(digits, radix: 16) else { return nil }
        let rgba = count == 6 ? (value << 8) | 0xFF : value
        return CGColor(
            srgbRed: CGFloat((rgba >> 24) & 0xFF) / 255,
            green: CGFloat((rgba >> 16) & 0xFF) / 255,
            blue: CGFloat((rgba >> 8) & 0xFF) / 255,
            alpha: CGFloat(rgba & 0xFF) / 255
        )
    }
}
