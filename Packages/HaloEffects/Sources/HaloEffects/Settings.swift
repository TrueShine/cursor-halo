import Foundation

public struct HighlightSettings: Codable, Equatable, Sendable {
    public enum Shape: String, Codable, Sendable {
        case disc, ring
    }

    public var shape: Shape
    public var diameter: Double
    public var ringWidth: Double
    public var colorHex: String
    public var opacity: Double
    public var idleFadeDelay: TimeInterval?
    public var idleFadeDuration: TimeInterval

    public init(
        shape: Shape = .disc, diameter: Double = 56, ringWidth: Double = 4,
        colorHex: String = "#FFD400", opacity: Double = 0.35,
        idleFadeDelay: TimeInterval? = nil, idleFadeDuration: TimeInterval = 0.3
    ) {
        self.shape = shape
        self.diameter = diameter
        self.ringWidth = ringWidth
        self.colorHex = colorHex
        self.opacity = opacity
        self.idleFadeDelay = idleFadeDelay
        self.idleFadeDuration = idleFadeDuration
    }
}

public struct ClickRippleSettings: Codable, Equatable, Sendable {
    public var leftColorHex: String
    public var rightColorHex: String
    public var maximumDiameter: Double
    public var duration: TimeInterval
    public var lineWidth: Double
    public var opacity: Double
    public var rainbow: Bool
    public var reversesDirections: Bool

    public init(
        leftColorHex: String = "#0A84FF", rightColorHex: String = "#FF9F0A",
        maximumDiameter: Double = 120, duration: TimeInterval = 0.5,
        lineWidth: Double = 4, opacity: Double = 0.8, rainbow: Bool = false, reversesDirections: Bool = false
    ) {
        self.leftColorHex = leftColorHex
        self.rightColorHex = rightColorHex
        self.maximumDiameter = maximumDiameter
        self.duration = duration
        self.lineWidth = lineWidth
        self.opacity = opacity
        self.rainbow = rainbow
        self.reversesDirections = reversesDirections
    }

    private enum CodingKeys: String, CodingKey {
        case leftColorHex, rightColorHex, maximumDiameter, duration, lineWidth, opacity, rainbow, reversesDirections
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            leftColorHex: try container.decode(String.self, forKey: .leftColorHex),
            rightColorHex: try container.decode(String.self, forKey: .rightColorHex),
            maximumDiameter: try container.decode(Double.self, forKey: .maximumDiameter),
            duration: try container.decode(TimeInterval.self, forKey: .duration),
            lineWidth: try container.decode(Double.self, forKey: .lineWidth),
            opacity: try container.decode(Double.self, forKey: .opacity),
            rainbow: try container.decode(Bool.self, forKey: .rainbow),
            reversesDirections: try container.decodeIfPresent(Bool.self, forKey: .reversesDirections) ?? false
        )
    }
}

public struct SpotlightSettings: Codable, Equatable, Sendable {
    public var radius: Double
    public var darkness: Double
    /// Width in points from the clear radius to fully dimmed.
    public var edgeSoftness: Double
    public var colorHex: String
    public var fadeDuration: TimeInterval

    public init(
        radius: Double = 160, darkness: Double = 0.6, edgeSoftness: Double = 40,
        colorHex: String = "#000000", fadeDuration: TimeInterval = 0.2
    ) {
        self.radius = radius
        self.darkness = darkness
        self.edgeSoftness = edgeSoftness
        self.colorHex = colorHex
        self.fadeDuration = fadeDuration
    }
}

public struct TrailSettings: Codable, Equatable, Sendable {
    public enum Style: String, Codable, Sendable {
        case line, sparkles
    }

    public enum GradientPreset: String, Codable, Sendable {
        case sunset, ocean, aurora, cottonCandy
    }

    public var style: Style
    public var colorHex: String
    public var rainbow: Bool
    public var lineWidth: Double
    public var particleSize: Double
    public var lifetime: TimeInterval
    public var particlesPerSecond: Double
    public var opacity: Double
    public var gradientPreset: GradientPreset?

    public init(
        style: Style = .line, colorHex: String = "#FF2D92", rainbow: Bool = false,
        lineWidth: Double = 8, particleSize: Double = 6, lifetime: TimeInterval = 0.6,
        particlesPerSecond: Double = 60, opacity: Double = 0.8, gradientPreset: GradientPreset? = nil
    ) {
        self.style = style
        self.colorHex = colorHex
        self.rainbow = rainbow
        self.lineWidth = lineWidth
        self.particleSize = particleSize
        self.lifetime = lifetime
        self.particlesPerSecond = particlesPerSecond
        self.opacity = opacity
        self.gradientPreset = gradientPreset
    }
}
