import HaloSettings
import SwiftUI

@MainActor
struct EffectsPanes {
    let model: SettingsModel

    var highlight: some View {
        pane(.highlight) {
            Section("하이라이트") {
                Toggle("하이라이트 켜기", isOn: model.binding(\.effects.highlight.isEnabled))
                Picker("모양", selection: model.binding(\.effects.highlight.shape)) {
                    Text("채운 원").tag(HighlightSettings.Shape.filledCircle)
                    Text("링").tag(HighlightSettings.Shape.ring)
                }
                .pickerStyle(.segmented)
                slider("지름", \.highlight.diameter, HighlightSettings.diameterRange, step: 1, unit: .points)
                if model.settings.effects.highlight.shape == .ring {
                    slider(
                        "링 두께", \.highlight.ringLineWidth, HighlightSettings.ringLineWidthRange, step: 1,
                        unit: .points)
                }
                ColorField("색", color: model.binding(\.effects.highlight.color))
                slider("투명도", \.highlight.opacity, HighlightSettings.opacityRange, step: 0.01, unit: .percent)
            }
            Section("정지 시 페이드") {
                Toggle("정지하면 서서히 숨기기", isOn: model.binding(\.effects.highlight.idleFade.isEnabled))
                Group {
                    slider(
                        "정지 후 대기", \.highlight.idleFade.delaySeconds, HighlightSettings.IdleFade.delayRange,
                        step: 0.1, unit: .seconds)
                    slider(
                        "페이드 시간", \.highlight.idleFade.fadeDurationSeconds,
                        HighlightSettings.IdleFade.fadeDurationRange, step: 0.05, unit: .seconds)
                }
                .disabled(!model.settings.effects.highlight.idleFade.isEnabled)
            }
        }
    }

    var clickRipple: some View {
        pane(.clickRipple) {
            Section("클릭 물결") {
                Toggle("클릭 물결 켜기", isOn: model.binding(\.effects.clickRipple.isEnabled))
                let direction = model.clickDirectionBinding
                Toggle(isOn: direction) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("좌우 물결 방향 반전")
                        Text(direction.wrappedValue ? "좌클릭 안으로 · 우클릭 바깥으로" : "좌클릭 바깥으로 · 우클릭 안으로")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("무지개 색", isOn: model.binding(\.effects.clickRipple.isRainbow))
                Group {
                    ColorField("좌클릭 색", color: model.binding(\.effects.clickRipple.leftClickColor))
                    ColorField("우클릭 색", color: model.binding(\.effects.clickRipple.rightClickColor))
                }
                .disabled(model.settings.effects.clickRipple.isRainbow)
                slider(
                    "최대 지름", \.clickRipple.maxDiameter, ClickRippleSettings.maxDiameterRange, step: 1,
                    unit: .points)
                slider(
                    "지속 시간", \.clickRipple.durationSeconds, ClickRippleSettings.durationRange, step: 0.05,
                    unit: .seconds)
                slider(
                    "선 두께", \.clickRipple.lineWidth, ClickRippleSettings.lineWidthRange, step: 1, unit: .points)
                slider(
                    "투명도", \.clickRipple.opacity, ClickRippleSettings.opacityRange, step: 0.01, unit: .percent)
            }
        }
    }

    var spotlight: some View {
        pane(.spotlight) {
            Section("스포트라이트") {
                Toggle("스포트라이트 켜기", isOn: model.binding(\.effects.spotlight.isEnabled))
                slider("밝은 영역 반경", \.spotlight.radius, SpotlightSettings.radiusRange, step: 1, unit: .points)
                slider(
                    "어둡기", \.spotlight.dimOpacity, SpotlightSettings.dimOpacityRange, step: 0.01, unit: .percent
                )
                slider(
                    "가장자리 부드러움", \.spotlight.edgeSoftness, SpotlightSettings.edgeSoftnessRange, step: 1,
                    unit: .points)
                ColorField("어둠 색", color: model.binding(\.effects.spotlight.dimColor))
                slider(
                    "페이드 시간", \.spotlight.fadeDurationSeconds, SpotlightSettings.fadeDurationRange, step: 0.05,
                    unit: .seconds)
            }
        }
    }

    var trail: some View {
        pane(.trail) {
            Section("트레일") {
                Toggle("트레일 켜기", isOn: model.binding(\.effects.trail.isEnabled))
                Picker("스타일", selection: model.binding(\.effects.trail.style)) {
                    Text("꼬리선").tag(TrailSettings.Style.line)
                    Text("반짝이 파티클").tag(TrailSettings.Style.sparkleParticles)
                }
                .pickerStyle(.segmented)
                if model.settings.effects.trail.style == .line {
                    slider("선 굵기", \.trail.lineWidth, TrailSettings.lineWidthRange, step: 1, unit: .points)
                } else {
                    slider(
                        "입자 크기", \.trail.particleSize, TrailSettings.particleSizeRange, step: 1, unit: .points)
                    slider(
                        "입자 발생량", \.trail.particleBirthRate, TrailSettings.particleBirthRateRange, step: 1,
                        unit: .perSecond)
                }
                slider(
                    "꼬리 길이 (페이드 시간)", \.trail.lifetimeSeconds, TrailSettings.lifetimeRange, step: 0.05,
                    unit: .seconds)
                slider("시작 투명도", \.trail.opacity, TrailSettings.opacityRange, step: 0.01, unit: .percent)
                Picker("색상 모드", selection: model.binding(\.effects.trail.colorMode)) {
                    Text("단색").tag(TrailSettings.ColorMode.solid)
                    Text("무지개").tag(TrailSettings.ColorMode.rainbow)
                    Text("노을").tag(TrailSettings.ColorMode.sunset)
                    Text("바다").tag(TrailSettings.ColorMode.ocean)
                    Text("오로라").tag(TrailSettings.ColorMode.aurora)
                    Text("솜사탕").tag(TrailSettings.ColorMode.cottonCandy)
                }
                .pickerStyle(.menu)
                ColorField("색", color: model.binding(\.effects.trail.color))
                    .disabled(model.settings.effects.trail.colorMode != .solid)
            }
        }
    }

    private func slider(
        _ label: String,
        _ keyPath: WritableKeyPath<EffectSettings, Double>,
        _ range: ClosedRange<Double>,
        step: Double,
        unit: SliderUnit
    ) -> some View {
        EffectSlider(
            label: label,
            value: model.sliderBinding(keyPath),
            range: range,
            step: step,
            format: unit.format
        )
    }

    private func pane<Content: View>(
        _ effect: PreviewEffect,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            EffectPreviewPanel(effect: effect, model: model)
            Divider()
            Form(content: content)
                .formStyle(.grouped)
        }
    }

    private enum SliderUnit {
        case points, seconds, percent, perSecond

        func format(_ value: Double) -> String {
            switch self {
            case .points: "\(value.formatted(.number.precision(.fractionLength(0)))) pt"
            case .seconds: "\(value.formatted(.number.precision(.fractionLength(0...2))))초"
            case .percent: value.formatted(.percent.precision(.fractionLength(0)))
            case .perSecond: "\(value.formatted(.number.precision(.fractionLength(0))))개/초"
            }
        }
    }
}
