import AppKit
import HaloSettings
import SwiftUI

struct HexColorDraft {
    private(set) var committedColor: HexColor
    private(set) var text: String
    private(set) var isInvalid = false

    init(color: HexColor) {
        committedColor = color
        text = color.hexString
    }

    mutating func edit(_ text: String) -> HexColor? {
        self.text = text
        let color = try? HexColor(hex: text)
        isInvalid = color == nil
        let hex = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let digitCount = hex.hasPrefix("#") ? hex.count - 1 : hex.count
        guard let color, digitCount == 6 || digitCount == 8 else { return nil }
        committedColor = color
        return color
    }

    mutating func replace(with color: HexColor) {
        self = HexColorDraft(color: color)
    }

    mutating func synchronize(with color: HexColor) {
        if committedColor != color { replace(with: color) }
    }

    mutating func finishEditing() -> HexColor? {
        guard let color = try? HexColor(hex: text) else { return nil }
        replace(with: color)
        return color
    }
}

struct ColorField: View {
    let label: String
    @Binding var color: HexColor
    @State private var draft: HexColorDraft
    @FocusState private var isEditing: Bool

    init(_ label: String, color: Binding<HexColor>) {
        self.label = label
        _color = color
        _draft = State(initialValue: HexColorDraft(color: color.wrappedValue))
    }

    var body: some View {
        LabeledContent(label) {
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    ColorPicker(label, selection: pickerColor, supportsOpacity: true)
                        .labelsHidden()
                    TextField("HEX", text: draftText)
                        .accessibilityLabel("\(label) HEX")
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 115)
                        .focused($isEditing)
                        .onSubmit { commit(draft.finishEditing()) }
                }
                if draft.isInvalid {
                    Text("유효한 HEX 색상 값을 입력하세요")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .onChange(of: color) { _, color in draft.synchronize(with: color) }
        .onChange(of: isEditing) { _, editing in
            if !editing { commit(draft.finishEditing()) }
        }
    }

    private var draftText: Binding<String> {
        Binding {
            draft.text
        } set: { text in
            commit(draft.edit(text))
        }
    }

    private func commit(_ parsed: HexColor?) {
        guard let parsed else { return }
        color = parsed
        draft.synchronize(with: color)
    }

    private var pickerColor: Binding<Color> {
        Binding {
            color.swiftUIColor
        } set: { newValue in
            guard let parsed = try? HexColor(nsColor: NSColor(newValue)) else { return }
            color = parsed
            draft.replace(with: color)
        }
    }
}
