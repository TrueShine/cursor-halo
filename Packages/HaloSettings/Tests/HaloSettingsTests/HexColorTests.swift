import AppKit
import CoreGraphics
import Testing
@testable import HaloSettings

@Suite("HexColor & Color Conversion Tests")
struct HexColorTests {
    @Test("Parses 3, 4, 6, and 8 digit HEX strings with or without # and whitespace")
    func parsesValidFormats() throws {
        let six = try HexColor(hex: "#FFD400")
        #expect(six.hexString == "#FFD400")
        #expect(abs(six.rgba.red - 1.0) < 0.001)
        #expect(abs(six.rgba.green - (212.0 / 255.0)) < 0.001)
        #expect(abs(six.rgba.blue - 0.0) < 0.001)
        #expect(abs(six.rgba.alpha - 1.0) < 0.001)

        let noHashLower = try HexColor(hex: "  0a84ff \n")
        #expect(noHashLower.hexString == "#0A84FF")

        let three = try HexColor(hex: "#f0a")
        #expect(three.hexString == "#FF00AA")

        let four = try HexColor(hex: "#f0a8")
        #expect(four.hexString == "#FF00AA88")
        #expect(abs(four.rgba.alpha - (136.0 / 255.0)) < 0.001)

        let eightOpaque = try HexColor(hex: "#FF2D92FF")
        #expect(eightOpaque.hexString == "#FF2D92")

        let eightTranslucent = try HexColor(hex: "#FF2D9280")
        #expect(eightTranslucent.hexString == "#FF2D9280")
        #expect(abs(eightTranslucent.rgba.alpha - (128.0 / 255.0)) < 0.001)
    }

    @Test("Rejects malformed HEX strings", arguments: [
        "", "#", "#1", "#12", "#12345", "#1234567", "#123456789", "#GGGGGG", "hello", "##FFFFFF"
    ])
    func rejectsInvalidFormats(input: String) {
        #expect(throws: HexColorError.invalidFormat(input)) {
            _ = try HexColor(hex: input)
        }
    }

    @Test("Round-trips between HEX, RGBAColor, NSColor, and CGColor")
    func roundTripsAppKitAndCoreGraphicsColors() throws {
        let original = try HexColor(hex: "#0A84FF")
        let nsColor = original.nsColor
        let cgColor = original.cgColor

        #expect(try nsColor.hexString() == "#0A84FF")
        #expect(try nsColor.hexString(includeAlpha: true) == "#0A84FFFF")
        #expect(try cgColor.hexString() == "#0A84FF")
        #expect(try cgColor.hexString(includeAlpha: true) == "#0A84FFFF")

        let fromNS = try HexColor(nsColor: NSColor(hex: "#FF9F0A80"))
        #expect(fromNS.hexString == "#FF9F0A80")

        let fromCG = try HexColor(cgColor: CGColor.fromHex("#FFD400"))
        #expect(fromCG.hexString == "#FFD400")

        // Converts non-sRGB color spaces (e.g. grayscale NSColor.black) to sRGB cleanly.
        let grayBlack = try HexColor(nsColor: NSColor(white: 0.0, alpha: 1.0))
        #expect(grayBlack.hexString == "#000000")
    }

    @Test("Codable encodes as normalized HEX string and rejects invalid JSON strings")
    func codableBehavior() throws {
        let color = try HexColor(hex: "ff2d92")
        let data = try JSONEncoder().encode(color)
        #expect(String(data: data, encoding: .utf8) == "\"#FF2D92\"")

        let decoded = try JSONDecoder().decode(HexColor.self, from: Data("\"#0a84ff\"".utf8))
        #expect(decoded.hexString == "#0A84FF")

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(HexColor.self, from: Data("\"NOT_A_COLOR\"".utf8))
        }
    }

    @Test("Default palette matches docs/PLAN.md")
    func defaultPaletteMatchesPlan() {
        #expect(HexColor.highlightDefault.hexString == "#FFD400")
        #expect(HexColor.leftClickDefault.hexString == "#0A84FF")
        #expect(HexColor.rightClickDefault.hexString == "#FF9F0A")
        #expect(HexColor.spotlightDimDefault.hexString == "#000000")
        #expect(HexColor.trailDefault.hexString == "#FF2D92")
    }
}
