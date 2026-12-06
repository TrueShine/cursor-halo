import Carbon.HIToolbox
import Foundation
import Testing
@testable import HaloSettings

@Suite("Settings Model Tests")
struct SettingsModelTests {
    @Test("Effect default values match docs/PLAN.md Section 2-1")
    func effectDefaultsMatchPlan() {
        let highlight = HighlightSettings.default
        #expect(highlight.isEnabled == true)
        #expect(highlight.shape == .filledCircle)
        #expect(highlight.diameter == 56.0)
        #expect(highlight.color.hexString == "#FFD400")
        #expect(highlight.opacity == 0.35)
        #expect(highlight.idleFade.isEnabled == false)
        #expect(highlight.idleFade.delaySeconds == 3.0)
        #expect(highlight.idleFade.fadeDurationSeconds == 0.3)

        let ripple = ClickRippleSettings.default
        #expect(ripple.isEnabled == true)
        #expect(ripple.leftClickColor.hexString == "#0A84FF")
        #expect(ripple.rightClickColor.hexString == "#FF9F0A")
        #expect(ripple.isRainbow == false)
        #expect(ripple.maxDiameter == 120.0)
        #expect(ripple.durationSeconds == 0.5)
        #expect(ripple.lineWidth == 4.0)
        #expect(ripple.opacity == 0.80)

        let spotlight = SpotlightSettings.default
        #expect(spotlight.isEnabled == false)
        #expect(spotlight.radius == 160.0)
        #expect(spotlight.dimOpacity == 0.60)
        #expect(spotlight.edgeSoftness == 40.0)
        #expect(spotlight.dimColor.hexString == "#000000")
        #expect(spotlight.fadeDurationSeconds == 0.2)

        let trail = TrailSettings.default
        #expect(trail.isEnabled == false)
        #expect(trail.style == .line)
        #expect(trail.color.hexString == "#FF2D92")
        #expect(trail.isRainbow == false)
        #expect(trail.lineWidth == 8.0)
        #expect(trail.particleSize == 6.0)
        #expect(trail.lifetimeSeconds == 0.6)
        #expect(trail.particleBirthRate == 60.0)
        #expect(trail.opacity == 0.80)
    }

    @Test("Default hotkey assignments match docs/PLAN.md Section 2-2")
    func defaultHotkeysMatchPlan() {
        let defaults = HotkeyBindings.default
        #expect(defaults[.toggleMaster]?.displayString == "⌃⌥A")
        #expect(defaults[.toggleHighlight]?.displayString == "⌃⌥H")
        #expect(defaults[.toggleSpotlight]?.displayString == "⌃⌥S")
        #expect(defaults[.toggleTrail]?.displayString == "⌃⌥T")
        #expect(defaults[.presetRecording]?.displayString == "⌃⌥1")
        #expect(defaults[.presetPresentation]?.displayString == "⌃⌥2")
        #expect(defaults[.presetDecorative]?.displayString == "⌃⌥3")
    }

    @Test("Clamping bounds out-of-range and non-finite values")
    func clampingSanitizesValues() {
        let dirty = EffectSettings(
            highlight: HighlightSettings(
                diameter: 9999,
                ringLineWidth: -5,
                opacity: 2.5,
                idleFade: .init(isEnabled: true, delaySeconds: .nan, fadeDurationSeconds: 100)
            ),
            clickRipple: ClickRippleSettings(
                maxDiameter: 1,
                durationSeconds: 50,
                lineWidth: 0,
                opacity: -1
            ),
            spotlight: SpotlightSettings(
                radius: 10,
                dimOpacity: 1.0,
                edgeSoftness: -10,
                fadeDurationSeconds: 99
            ),
            trail: TrailSettings(
                lineWidth: 500,
                particleSize: 0,
                lifetimeSeconds: 0.01,
                particleBirthRate: 1000,
                opacity: .infinity
            )
        ).clamped()

        #expect(dirty.highlight.diameter == 200.0)
        #expect(dirty.highlight.ringLineWidth == 1.0)
        #expect(dirty.highlight.opacity == 1.0)
        #expect(dirty.highlight.idleFade.delaySeconds == HighlightSettings.IdleFade.delayRange.lowerBound)
        #expect(dirty.highlight.idleFade.fadeDurationSeconds == HighlightSettings.IdleFade.fadeDurationRange.upperBound)

        #expect(dirty.clickRipple.maxDiameter == 20.0)
        #expect(dirty.clickRipple.durationSeconds == 3.0)
        #expect(dirty.clickRipple.lineWidth == 1.0)
        #expect(dirty.clickRipple.opacity == 0.0)

        #expect(dirty.spotlight.radius == 60.0)
        #expect(dirty.spotlight.dimOpacity == 0.95)
        #expect(dirty.spotlight.edgeSoftness == 0.0)
        #expect(dirty.spotlight.fadeDurationSeconds == 2.0)

        #expect(dirty.trail.lineWidth == 40.0)
        #expect(dirty.trail.particleSize == 1.0)
        #expect(dirty.trail.lifetimeSeconds == 0.2)
        #expect(dirty.trail.particleBirthRate == 200.0)
        #expect(dirty.trail.opacity == 0.0)
    }

    @Test("CursorHaloSettings round-trips through Codable JSON")
    func codableRoundTrip() throws {
        var settings = CursorHaloSettings.default
        settings.isMasterEnabled = false
        settings.launchAtLogin = true
        settings.displayTarget = .selected([101, 202])
        settings.effects.highlight.shape = .ring
        settings.effects.highlight.color = try HexColor(hex: "#00FFAA")
        settings.hotkeys[.toggleTrail] = nil
        settings.hotkeys[.toggleMaster] = HotkeyShortcut(
            keyCode: UInt32(kVK_ANSI_M),
            modifiers: [.command, .shift]
        )

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(CursorHaloSettings.self, from: data)
        #expect(decoded == settings)
    }
}
