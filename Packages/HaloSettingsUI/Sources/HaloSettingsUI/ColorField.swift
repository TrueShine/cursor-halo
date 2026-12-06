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
        if let color { committedColor = color }
        return color
    }

    mutating func replace(with color: HexColor) {
        self = HexColorDraft(color: color)
    }

    mutating func synchronize(with color: HexColor) {
        if committedColor != color { replace(with: color) }
    }

    mutating func finishEditing() {
        if !isInvalid { text = committedColor.hexString }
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
                        .onSubmit { draft.finishEditing() }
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
            if !editing { draft.finishEditing() }
        }
    }

    private var draftText: Binding<String> {
        Binding {
            draft.text
        } set: { text in
            guard let parsed = draft.edit(text) else { return }
            color = parsed
            draft.synchronize(with: color)
        }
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
