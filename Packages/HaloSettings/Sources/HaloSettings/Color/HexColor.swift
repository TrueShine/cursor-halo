import AppKit
import CoreGraphics
import Foundation
#if canImport(SwiftUI)
import SwiftUI
#endif

/// Errors thrown while parsing or converting HEX color values.
public enum HexColorError: Error, Equatable, Sendable, LocalizedError {
    /// The input string is not a valid `#RGB`, `#RGBA`, `#RRGGBB`, or `#RRGGBBAA` HEX color.
    case invalidFormat(String)
    /// The `NSColor` or `CGColor` could not be converted into the sRGB color space.
    case unsupportedColorSpace

    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let value):
            return "Invalid HEX color format: '\(value)'. Expected #RGB, #RGBA, #RRGGBB, or #RRGGBBAA."
        case .unsupportedColorSpace:
            return "Unable to convert color to the sRGB color space."
        }
    }
}

/// Platform-independent sRGB color components in the `0.0...1.0` range.
public struct RGBAColor: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
        self.alpha = Self.clamp(alpha)
    }

    /// Creates an `RGBAColor` from an `NSColor`, converting it to sRGB.
    public init(nsColor: NSColor) throws {
        guard let srgb = nsColor.usingColorSpace(.sRGB) else {
            throw HexColorError.unsupportedColorSpace
        }
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        srgb.getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Double(r), green: Double(g), blue: Double(b), alpha: Double(a))
    }

    /// Creates an `RGBAColor` from a `CGColor`, converting it to sRGB.
    public init(cgColor: CGColor) throws {
        guard let nsColor = NSColor(cgColor: cgColor) else {
            throw HexColorError.unsupportedColorSpace
        }
        try self.init(nsColor: nsColor)
    }

    /// Converts this value into an sRGB `NSColor`.
    public var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }

    /// Converts this value into an sRGB `CGColor`.
    public var cgColor: CGColor {
        CGColor(
            srgbRed: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }

    #if canImport(SwiftUI)
    /// Converts this value into a SwiftUI `Color` in the sRGB color space.
    public var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }
    #endif

    /// Formats this color as an uppercase HEX string (`#RRGGBB` or `#RRGGBBAA`).
    public func hexString(includeAlpha: Bool = false) -> String {
        let r = Self.toByte(red)
        let g = Self.toByte(green)
        let b = Self.toByte(blue)
        if includeAlpha {
            let a = Self.toByte(alpha)
            return String(format: "#%02X%02X%02X%02X", r, g, b, a)
        }
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }

    private static func toByte(_ component: Double) -> UInt8 {
        UInt8((clamp(component) * 255.0).rounded())
    }
}

/// A validated HEX color value that serializes cleanly as a normalized HEX string (e.g. `"#FFD400"`).
public struct HexColor: Equatable, Hashable, Sendable, CustomStringConvertible {
    /// Normalized uppercase HEX string (`#RRGGBB`, or `#RRGGBBAA` when non-opaque).
    public let hexString: String

    /// Parsed sRGB components in the `0.0...1.0` range.
    public let rgba: RGBAColor

    public var description: String { hexString }

    /// Parses a HEX color string (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`, with or without leading `#`).
    public init(hex: String) throws {
        let parsed = try Self.parse(hex)
        let includesAlpha = parsed.alpha < 1.0
        self.rgba = parsed
        self.hexString = parsed.hexString(includeAlpha: includesAlpha)
    }

    /// Creates a `HexColor` from sRGB components.
    ///
    /// When `includeAlpha` is `nil`, the alpha channel is included in `hexString` only if `alpha < 1.0`.
    public init(rgba: RGBAColor, includeAlpha: Bool? = nil) {
        let clamped = RGBAColor(red: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
        let quantizedAlphaByte = UInt8((clamped.alpha * 255.0).rounded())
        let shouldIncludeAlpha = includeAlpha ?? (quantizedAlphaByte < 255)
        let normalizedHex = clamped.hexString(includeAlpha: shouldIncludeAlpha)
        // Re-quantize components so `rgba` matches the stored 8-bit HEX representation.
        self.hexString = normalizedHex
        self.rgba = (try? Self.parse(normalizedHex)) ?? clamped
    }

    /// Creates a `HexColor` from an `NSColor` in sRGB.
    public init(nsColor: NSColor, includeAlpha: Bool? = nil) throws {
        let rgba = try RGBAColor(nsColor: nsColor)
        self.init(rgba: rgba, includeAlpha: includeAlpha)
    }

    /// Creates a `HexColor` from a `CGColor` in sRGB.
    public init(cgColor: CGColor, includeAlpha: Bool? = nil) throws {
        let rgba = try RGBAColor(cgColor: cgColor)
        self.init(rgba: rgba, includeAlpha: includeAlpha)
    }

    /// Returns this color as an sRGB `NSColor`.
    public var nsColor: NSColor { rgba.nsColor }

    /// Returns this color as an sRGB `CGColor`.
    public var cgColor: CGColor { rgba.cgColor }

    #if canImport(SwiftUI)
    /// Returns this color as a SwiftUI `Color`.
    public var swiftUIColor: Color { rgba.swiftUIColor }
    #endif

    /// Formats the color as `#RRGGBB` or `#RRGGBBAA`.
    public func hexString(includeAlpha: Bool) -> String {
        rgba.hexString(includeAlpha: includeAlpha)
    }

    // MARK: - Default Palette (docs/PLAN.md)

    /// Default highlight color (`#FFD400`).
    public static let highlightDefault = HexColor(uncheckedHex: "#FFD400")
    /// Default left-click ripple color (`#0A84FF`).
    public static let leftClickDefault = HexColor(uncheckedHex: "#0A84FF")
    /// Default right-click ripple color (`#FF9F0A`).
    public static let rightClickDefault = HexColor(uncheckedHex: "#FF9F0A")
    /// Default spotlight dim color (`#000000`).
    public static let spotlightDimDefault = HexColor(uncheckedHex: "#000000")
    /// Default trail color (`#FF2D92`).
    public static let trailDefault = HexColor(uncheckedHex: "#FF2D92")

    private init(uncheckedHex: String) {
        do {
            try self.init(hex: uncheckedHex)
        } catch {
            preconditionFailure("Invalid built-in HEX literal: \(uncheckedHex)")
        }
    }

    // MARK: - Static Conversion Utilities

    /// Parses a HEX color string into sRGB components.
    ///
    /// Supports 3 (`RGB`), 4 (`RGBA`), 6 (`RRGGBB`), and 8 (`RRGGBBAA`) hex digits,
    /// with optional leading `#` and surrounding whitespace.
    public static func parse(_ hex: String) throws -> RGBAColor {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed

        guard !body.isEmpty, body.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw HexColorError.invalidFormat(hex)
        }

        let r: UInt8
        let g: UInt8
        let b: UInt8
        let a: UInt8

        switch body.count {
        case 3, 4:
            let chars = Array(body)
            guard
                let rv = UInt8(String([chars[0], chars[0]]), radix: 16),
                let gv = UInt8(String([chars[1], chars[1]]), radix: 16),
                let bv = UInt8(String([chars[2], chars[2]]), radix: 16)
            else {
                throw HexColorError.invalidFormat(hex)
            }
            r = rv
            g = gv
            b = bv
            if body.count == 4 {
                guard let av = UInt8(String([chars[3], chars[3]]), radix: 16) else {
                    throw HexColorError.invalidFormat(hex)
                }
                a = av
            } else {
                a = 255
            }

        case 6, 8:
            let chars = Array(body)
            guard
                let rv = UInt8(String(chars[0...1]), radix: 16),
                let gv = UInt8(String(chars[2...3]), radix: 16),
                let bv = UInt8(String(chars[4...5]), radix: 16)
            else {
                throw HexColorError.invalidFormat(hex)
            }
            r = rv
            g = gv
            b = bv
            if body.count == 8 {
                guard let av = UInt8(String(chars[6...7]), radix: 16) else {
                    throw HexColorError.invalidFormat(hex)
                }
                a = av
            } else {
                a = 255
            }

        default:
            throw HexColorError.invalidFormat(hex)
        }

        return RGBAColor(
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            alpha: Double(a) / 255.0
        )
    }

    /// Formats `RGBAColor` to an uppercase HEX string.
    public static func format(_ rgba: RGBAColor, includeAlpha: Bool = false) -> String {
        rgba.hexString(includeAlpha: includeAlpha)
    }

    /// Formats an `NSColor` to an uppercase HEX string.
    public static func format(_ color: NSColor, includeAlpha: Bool = false) throws -> String {
        try RGBAColor(nsColor: color).hexString(includeAlpha: includeAlpha)
    }

    /// Formats a `CGColor` to an uppercase HEX string.
    public static func format(_ color: CGColor, includeAlpha: Bool = false) throws -> String {
        try RGBAColor(cgColor: color).hexString(includeAlpha: includeAlpha)
    }
}

extension HexColor: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        do {
            try self.init(hex: raw)
        } catch {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: error.localizedDescription
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexString)
    }
}

// MARK: - AppKit / CoreGraphics Convenience Extensions

public extension NSColor {
    /// Creates an sRGB `NSColor` from a HEX string (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`).
    convenience init(hex: String) throws {
        let rgba = try HexColor.parse(hex)
        self.init(
            srgbRed: CGFloat(rgba.red),
            green: CGFloat(rgba.green),
            blue: CGFloat(rgba.blue),
            alpha: CGFloat(rgba.alpha)
        )
    }

    /// Converts this `NSColor` to an uppercase HEX string in sRGB.
    func hexString(includeAlpha: Bool = false) throws -> String {
        try HexColor.format(self, includeAlpha: includeAlpha)
    }
}

public extension CGColor {
    /// Creates an sRGB `CGColor` from a HEX string (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`).
    static func fromHex(_ hex: String) throws -> CGColor {
        try HexColor.parse(hex).cgColor
    }

    /// Converts this `CGColor` to an uppercase HEX string in sRGB.
    func hexString(includeAlpha: Bool = false) throws -> String {
        try HexColor.format(self, includeAlpha: includeAlpha)
    }
}
