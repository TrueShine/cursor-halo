import HaloSettings
import SwiftUI

struct PresetsPane: View {
    let model: SettingsModel
    @State private var prompt: Prompt?
    @State private var name = ""

    var body: some View {
        Form {
            Section("현재 프리셋") {
                LabeledContent("활성 프리셋") {
                    Text(model.settings.activePreset?.name ?? "없음")
                    if model.settings.isActivePresetModified {
                        Text("수정됨").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Button("다른 이름으로 저장…") {
                        name = ""
                        prompt = .save
                    }
                    if let active = model.settings.activePreset {
                        Button("덮어쓰기") { model.overwritePreset(active.id) }
                            .disabled(!model.settings.isActivePresetModified)
                    }
                }
            }

            Section("기본 프리셋") {
                ForEach(model.settings.presets.filter(\.isBuiltIn)) { preset in
                    presetRow(preset)
                }
            }

            Section("사용자 프리셋") {
                let presets = model.settings.presets.filter { !$0.isBuiltIn }
                if presets.isEmpty {
                    Text("저장된 사용자 프리셋이 없습니다.")
                        .foregroundStyle(.secondary)
                }
                ForEach(presets) { preset in
                    presetRow(preset)
                }
            }
        }
        .formStyle(.grouped)
        .alert(prompt?.title ?? "", isPresented: hasPrompt, presenting: prompt) { prompt in
            switch prompt {
            case .delete(let preset):
                Button("삭제", role: .destructive) { model.deletePreset(preset.id) }
            case .restore(let id, _):
                Button("기본값으로 복원", role: .destructive) { model.resetBuiltInPreset(id) }
            case .save, .rename:
                TextField("프리셋 이름", text: $name)
                Button("저장") {
                    switch prompt {
                    case .save: model.savePreset(name: name)
                    case .rename(let preset): model.renamePreset(preset.id, name: name)
                    case .delete, .restore: break
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Button("취소", role: .cancel) {}
        } message: { prompt in
            switch prompt {
            case .delete(let preset):
                Text("‘\(preset.name)’ 프리셋을 삭제하시겠습니까?")
            case .restore(_, let name):
                Text("‘\(name)’ 프리셋의 이름과 효과를 기본값으로 되돌립니다.")
            case .save, .rename:
                EmptyView()
            }
        }
    }

    private func presetRow(_ preset: EffectPreset) -> some View {
        let active = model.settings.activePresetID == preset.id
        return LabeledContent {
            Button("이름 변경…") {
                name = preset.name
                prompt = .rename(preset)
            }
            .accessibilityLabel("\(preset.name) 프리셋 이름 변경")

            if let id = BuiltInPresetID(rawValue: preset.id) {
                Button("기본값으로 복원…") {
                    prompt = .restore(id, name: preset.name)
                }
                .accessibilityLabel("\(preset.name) 프리셋 기본값으로 복원")
                .disabled(preset == id.defaultPreset && !(active && model.settings.isActivePresetModified))
            } else if !preset.isBuiltIn {
                Button("삭제…") { prompt = .delete(preset) }
                    .accessibilityLabel("\(preset.name) 프리셋 삭제")
            }
            Button("적용") { model.applyPreset(preset.id) }
                .accessibilityLabel("\(preset.name) 적용")
                .disabled(active && !model.settings.isActivePresetModified)
        } label: {
            if active {
                Label(preset.name, systemImage: "checkmark.circle.fill")
                    .accessibilityValue("활성")
            } else {
                Text(preset.name)
            }
        }
    }

    private var hasPrompt: Binding<Bool> {
        Binding {
            prompt != nil
        } set: { visible in
            if !visible { prompt = nil }
        }
    }

    private enum Prompt {
        case save
        case rename(EffectPreset)
        case delete(EffectPreset)
        case restore(BuiltInPresetID, name: String)

        var title: String {
            switch self {
            case .save: "사용자 프리셋 저장"
            case .rename: "프리셋 이름 변경"
            case .delete: "프리셋 삭제"
            case .restore: "프리셋을 기본값으로 복원할까요?"
            }
        }
    }
}
