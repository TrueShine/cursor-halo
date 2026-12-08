import AppKit
import HaloSettings
import SwiftUI
import UniformTypeIdentifiers

struct GeneralPane: View {
    let model: SettingsModel
    let loginItem: LoginItemSettings?
    @State private var screens = DisplayChoice.connectedScreens

    var body: some View {
        Form {
            Section("동작") {
                Toggle("전체 효과 켜기", isOn: model.binding(\.isMasterEnabled))
                if let loginItem {
                    if loginItem.status == .requiresApproval {
                        LabeledContent("로그인 시 실행", value: "승인 필요")
                    } else {
                        Toggle("로그인 시 실행", isOn: Binding(
                            get: { loginItem.isRegistered },
                            set: { loginItem.setEnabled($0) }
                        ))
                        .disabled(!loginItem.canChange)
                    }
                    Text(loginItem.statusMessage)
                        .foregroundStyle(.secondary)
                    if let failure = loginItem.failure {
                        Label(failure, systemImage: "exclamationmark.triangle")
                    }
                    if loginItem.status == .requiresApproval || loginItem.failure != nil {
                        Button("시스템 설정에서 로그인 항목 열기") { loginItem.openSystemSettings() }
                    }
                    if loginItem.status == .requiresApproval {
                        Button("로그인 항목 등록 취소") { loginItem.setEnabled(false) }
                    }
                }
            }
            .disabled(model.isWriteProtected)

            Section("대상 모니터") {
                Picker("효과를 표시할 모니터", selection: allDisplays) {
                    Text("전체 모니터").tag(true)
                    Text("선택한 모니터").tag(false)
                }
                if case .selected = model.settings.displayTarget {
                    ForEach(screens) { screen in
                        Toggle(screen.name, isOn: displayEnabled(screen.id))
                    }
                }
            }
            .disabled(model.isWriteProtected)

            Section("설정 파일") {
                HStack {
                    Button("JSON 내보내기…", action: exportSettings)
                        .disabled(model.isWriteProtected)
                    Button("JSON 가져오기…", action: importSettings)
                }
            }

            Section("화면 공유") {
                Text("특정 창만 공유하면 효과가 안 보입니다 — 화면 전체 공유를 쓰세요.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) {
            _ in
            screens = DisplayChoice.connectedScreens
        }
    }

    private var allDisplays: Binding<Bool> {
        Binding {
            model.settings.displayTarget == .all
        } set: { all in
            model.binding(\.displayTarget).wrappedValue = all ? .all : .selected(screens.map(\.id))
        }
    }

    private func displayEnabled(_ id: UInt32) -> Binding<Bool> {
        Binding {
            guard case .selected(let ids) = model.settings.displayTarget else { return false }
            return ids.contains(id)
        } set: { enabled in
            model.perform {
                try model.store.update { settings in
                    guard case .selected(var ids) = settings.displayTarget else { return }
                    ids.removeAll { $0 == id }
                    if enabled { ids.append(id) }
                    settings.displayTarget = .selected(ids)
                }
            }
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "선택한 JSON 파일로 현재 설정을 교체합니다."
        panel.prompt = "가져오기"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.perform(errorMessage: "설정 파일을 가져오지 못했습니다. 파일을 확인한 뒤 다시 시도해 주세요.") {
                try model.store.importJSONData(Data(contentsOf: url))
            }
        }
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "CursorHalo-Settings.json"
        panel.prompt = "내보내기"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.perform(errorMessage: "설정 파일을 내보내지 못했습니다. 저장 위치를 확인해 주세요.") {
                try model.store.exportJSONData().write(to: url, options: .atomic)
            }
        }
    }

    private struct DisplayChoice: Identifiable {
        let id: UInt32
        let name: String

        @MainActor static var connectedScreens: [Self] {
            NSScreen.screens.compactMap { screen in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                return Self(id: id.uint32Value, name: screen.localizedName)
            }
        }
    }
}
