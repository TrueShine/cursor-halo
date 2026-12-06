import Foundation

/// Settings for the cursor highlight effect.
public struct HighlightSettings: Codable, Equatable, Hashable, Sendable {
    /// Visual shape of the cursor highlight.
    public enum Shape: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
        case filledCircle
        case ring
    }

    /// Idle fade-out behavior when the cursor stops moving.
    public struct IdleFade: Codable, Equatable, Hashable, Sendable {
        public static let delayRange: ClosedRange<Double> = 0.5...60.0
        public static let fadeDurationRange: ClosedRange<Double> = 0.05...5.0

        public var isEnabled: Bool
        public var delaySeconds: Double
        public var fadeDurationSeconds: Double

        public init(
            isEnabled: Bool = false,
            delaySeconds: Double = 3.0,
            fadeDurationSeconds: Double = 0.3
        ) {
            self.isEnabled = isEnabled
            self.delaySeconds = delaySeconds
            self.fadeDurationSeconds = fadeDurationSeconds
        }

        public func clamped() -> IdleFade {
            IdleFade(
                isEnabled: isEnabled,
                delaySeconds: Self.clamp(delaySeconds, to: Self.delayRange),
                fadeDurationSeconds: Self.clamp(fadeDurationSeconds, to: Self.fadeDurationRange)
            )
        }

        private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
            guard value.isFinite else { return range.lowerBound }
            return min(max(value, range.lowerBound), range.upperBound)
        }
    }

    public static let diameterRange: ClosedRange<Double> = 20.0...200.0
    public static let ringLineWidthRange: ClosedRange<Double> = 1.0...20.0
    public static let opacityRange: ClosedRange<Double> = 0.0...1.0

    public var isEnabled: Bool
    public var shape: Shape
    public var diameter: Double
    public var ringLineWidth: Double
    public var color: HexColor
    public var opacity: Double
    public var idleFade: IdleFade

    public static let `default` = HighlightSettings()

    public init(
        isEnabled: Bool = true,
        shape: Shape = .filledCircle,
        diameter: Double = 56.0,
        ringLineWidth: Double = 4.0,
        color: HexColor = .highlightDefault,
        opacity: Double = 0.35,
        idleFade: IdleFade = IdleFade()
    ) {
        self.isEnabled = isEnabled
        self.shape = shape
        self.diameter = diameter
        self.ringLineWidth = ringLineWidth
        self.color = color
        self.opacity = opacity
        self.idleFade = idleFade
    }

    public func clamped() -> HighlightSettings {
        HighlightSettings(
            isEnabled: isEnabled,
            shape: shape,
            diameter: clampDouble(diameter, to: Self.diameterRange),
            ringLineWidth: clampDouble(ringLineWidth, to: Self.ringLineWidthRange),
            color: color,
            opacity: clampDouble(opacity, to: Self.opacityRange),
            idleFade: idleFade.clamped()
        )
    }
}

/// Settings for the mouse click ripple animation effect.
public struct ClickRippleSettings: Codable, Equatable, Hashable, Sendable {
    public static let maxDiameterRange: ClosedRange<Double> = 20.0...400.0
    public static let durationRange: ClosedRange<Double> = 0.1...3.0
    public static let lineWidthRange: ClosedRange<Double> = 1.0...20.0
    public static let opacityRange: ClosedRange<Double> = 0.0...1.0

    public var isEnabled: Bool
    public var leftClickColor: HexColor
    public var rightClickColor: HexColor
    public var isRainbow: Bool
    public var maxDiameter: Double
    public var durationSeconds: Double
    public var lineWidth: Double
    public var opacity: Double

    public static let `default` = ClickRippleSettings()

    public init(
        isEnabled: Bool = true,
        leftClickColor: HexColor = .leftClickDefault,
        rightClickColor: HexColor = .rightClickDefault,
        isRainbow: Bool = false,
        maxDiameter: Double = 120.0,
        durationSeconds: Double = 0.5,
        lineWidth: Double = 4.0,
        opacity: Double = 0.80
    ) {
        self.isEnabled = isEnabled
        self.leftClickColor = leftClickColor
        self.rightClickColor = rightClickColor
        self.isRainbow = isRainbow
        self.maxDiameter = maxDiameter
        self.durationSeconds = durationSeconds
        self.lineWidth = lineWidth
        self.opacity = opacity
    }

    public func clamped() -> ClickRippleSettings {
        ClickRippleSettings(
            isEnabled: isEnabled,
            leftClickColor: leftClickColor,
            rightClickColor: rightClickColor,
            isRainbow: isRainbow,
            maxDiameter: clampDouble(maxDiameter, to: Self.maxDiameterRange),
            durationSeconds: clampDouble(durationSeconds, to: Self.durationRange),
            lineWidth: clampDouble(lineWidth, to: Self.lineWidthRange),
            opacity: clampDouble(opacity, to: Self.opacityRange)
        )
    }
}

/// Settings for the spotlight (dim surroundings) effect.
public struct SpotlightSettings: Codable, Equatable, Hashable, Sendable {
    public static let radiusRange: ClosedRange<Double> = 60.0...600.0
    public static let dimOpacityRange: ClosedRange<Double> = 0.0...0.95
    public static let edgeSoftnessRange: ClosedRange<Double> = 0.0...200.0
    public static let fadeDurationRange: ClosedRange<Double> = 0.0...2.0

    public var isEnabled: Bool
    public var radius: Double
    public var dimOpacity: Double
    public var edgeSoftness: Double
    public var dimColor: HexColor
    public var fadeDurationSeconds: Double

    public static let `default` = SpotlightSettings()

    public init(
        isEnabled: Bool = false,
        radius: Double = 160.0,
        dimOpacity: Double = 0.60,
        edgeSoftness: Double = 40.0,
        dimColor: HexColor = .spotlightDimDefault,
        fadeDurationSeconds: Double = 0.2
    ) {
        self.isEnabled = isEnabled
        self.radius = radius
        self.dimOpacity = dimOpacity
        self.edgeSoftness = edgeSoftness
        self.dimColor = dimColor
        self.fadeDurationSeconds = fadeDurationSeconds
    }

    public func clamped() -> SpotlightSettings {
        SpotlightSettings(
            isEnabled: isEnabled,
            radius: clampDouble(radius, to: Self.radiusRange),
            dimOpacity: clampDouble(dimOpacity, to: Self.dimOpacityRange),
            edgeSoftness: clampDouble(edgeSoftness, to: Self.edgeSoftnessRange),
            dimColor: dimColor,
            fadeDurationSeconds: clampDouble(fadeDurationSeconds, to: Self.fadeDurationRange)
        )
    }
}

/// Settings for the cursor trail / particle tail effect.
public struct TrailSettings: Codable, Equatable, Hashable, Sendable {
    /// Visual style of the cursor trail.
    public enum Style: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
        case line
        case sparkleParticles
    }

    public static let lineWidthRange: ClosedRange<Double> = 1.0...40.0
    public static let particleSizeRange: ClosedRange<Double> = 1.0...32.0
    public static let lifetimeRange: ClosedRange<Double> = 0.2...2.0
    public static let particleBirthRateRange: ClosedRange<Double> = 5.0...200.0
    public static let opacityRange: ClosedRange<Double> = 0.0...1.0

    public var isEnabled: Bool
    public var style: Style
    public var color: HexColor
    public var isRainbow: Bool
    public var lineWidth: Double
    public var particleSize: Double
    public var lifetimeSeconds: Double
    public var particleBirthRate: Double
    public var opacity: Double

    public static let `default` = TrailSettings()

    public init(
        isEnabled: Bool = false,
        style: Style = .line,
        color: HexColor = .trailDefault,
        isRainbow: Bool = false,
        lineWidth: Double = 8.0,
        particleSize: Double = 6.0,
        lifetimeSeconds: Double = 0.6,
        particleBirthRate: Double = 60.0,
        opacity: Double = 0.80
    ) {
        self.isEnabled = isEnabled
        self.style = style
        self.color = color
        self.isRainbow = isRainbow
        self.lineWidth = lineWidth
        self.particleSize = particleSize
        self.lifetimeSeconds = lifetimeSeconds
        self.particleBirthRate = particleBirthRate
        self.opacity = opacity
    }

    public func clamped() -> TrailSettings {
        TrailSettings(
            isEnabled: isEnabled,
            style: style,
            color: color,
            isRainbow: isRainbow,
            lineWidth: clampDouble(lineWidth, to: Self.lineWidthRange),
            particleSize: clampDouble(particleSize, to: Self.particleSizeRange),
            lifetimeSeconds: clampDouble(lifetimeSeconds, to: Self.lifetimeRange),
            particleBirthRate: clampDouble(particleBirthRate, to: Self.particleBirthRateRange),
            opacity: clampDouble(opacity, to: Self.opacityRange)
        )
    }
}

/// Combined configuration for all four cursor effects.
public struct EffectSettings: Codable, Equatable, Hashable, Sendable {
    public var highlight: HighlightSettings
    public var clickRipple: ClickRippleSettings
    public var spotlight: SpotlightSettings
    public var trail: TrailSettings

    public static let `default` = EffectSettings()

    public init(
        highlight: HighlightSettings = .default,
        clickRipple: ClickRippleSettings = .default,
        spotlight: SpotlightSettings = .default,
        trail: TrailSettings = .default
    ) {
        self.highlight = highlight
        self.clickRipple = clickRipple
        self.spotlight = spotlight
        self.trail = trail
    }

    public func clamped() -> EffectSettings {
        EffectSettings(
            highlight: highlight.clamped(),
            clickRipple: clickRipple.clamped(),
            spotlight: spotlight.clamped(),
            trail: trail.clamped()
        )
    }
}

private func clampDouble(_ value: Double, to range: ClosedRange<Double>) -> Double {
    guard value.isFinite else { return range.lowerBound }
    return min(max(value, range.lowerBound), range.upperBound)
}
