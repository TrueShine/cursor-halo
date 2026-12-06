import AppKit
import SwiftUI

struct EffectSlider: View {
    let label: String
    let value: Binding<Double>
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        LabeledContent(label) {
            HStack(alignment: .top) {
                VStack(spacing: 1) {
                    Control(label: label, value: value, range: range, step: step, format: format)
                        .frame(height: 20)
                    HStack {
                        Text(format(range.lowerBound))
                        Spacer()
                        Text(format(range.upperBound))
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
                    .accessibilityHidden(true)
                }
                Text(format(value.wrappedValue))
                    .monospacedDigit()
                    .frame(width: 82, height: 20, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }

    struct Control: NSViewRepresentable {
        let label: String
        let value: Binding<Double>
        let range: ClosedRange<Double>
        let step: Double
        let format: (Double) -> String
        @Environment(\.isEnabled) private var isEnabled

        init(label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
             format: @escaping (Double) -> String) {
            self.label = label
            self.value = value
            self.range = range
            self.step = step
            self.format = format
        }

        func makeNSView(context: Context) -> TicklessEffectSlider {
            let slider = TicklessEffectSlider(frame: .zero)
            slider.numberOfTickMarks = 0
            slider.isContinuous = true
            slider.target = slider
            slider.action = #selector(TicklessEffectSlider.commitValue)
            slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
            return slider
        }

        func updateNSView(_ slider: TicklessEffectSlider, context: Context) {
            slider.minValue = range.lowerBound
            slider.maxValue = range.upperBound
            slider.step = step
            slider.format = format
            slider.onChange = { value.wrappedValue = $0 }
            slider.isEnabled = isEnabled
            slider.doubleValue = value.wrappedValue
            slider.setAccessibilityLabel(label)
            slider.setAccessibilityValueDescription(format(value.wrappedValue))
        }
    }
}

/// Uses AppKit's track, knob, focus and range with the same numeric step for all input paths.
final class TicklessEffectSlider: NSSlider {
    var step = 1.0
    var format: (Double) -> String = { String($0) }
    var onChange: ((Double) -> Void)?

    @objc func commitValue() {
        let steps = ((doubleValue - minValue) / step).rounded()
        // Round off floating-point noise so stepping back to a stored decimal clears its draft.
        let snapped = ((minValue + steps * step) * 1_000).rounded() / 1_000
        doubleValue = min(max(snapped, minValue), maxValue)
        setAccessibilityValueDescription(format(doubleValue))
        onChange?(doubleValue)
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow:
            _ = adjust(by: userInterfaceLayoutDirection == .rightToLeft ? 1 : -1)
        case .rightArrow:
            _ = adjust(by: userInterfaceLayoutDirection == .rightToLeft ? -1 : 1)
        case .upArrow:
            _ = adjust(by: 1)
        case .downArrow:
            _ = adjust(by: -1)
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool { adjust(by: 1) }
    override func accessibilityPerformDecrement() -> Bool { adjust(by: -1) }

    private func adjust(by steps: Double) -> Bool {
        guard isEnabled else { return false }
        doubleValue += steps * step
        commitValue()
        return true
    }
}
