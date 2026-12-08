import AppKit
import HaloSettings
import SwiftUI

struct SettingsView: View {
    enum Tab {
        case general, highlight, clickRipple, spotlight, trail, shortcuts, presets, about
    }

    let model: SettingsModel
    let appVersion: String?
    var loginItem: LoginItemSettings? = nil
    @State var selectedTab: Tab = .general
    @State private var confirmsReset = false

    var body: some View {
        let effects = EffectsPanes(model: model)
        VStack(spacing: 0) {
            if model.isWriteProtected {
                HStack {
                    Label(
                        "더 최신 버전에서 저장한 설정입니다. 앱을 업데이트하거나 일반 탭에서 설정 파일을 가져오세요.",
                        systemImage: "exclamationmark.triangle"
                    )
                    Spacer()
                    Button("기본값으로 재설정…") { confirmsReset = true }
                        .alert("설정을 기본값으로 재설정할까요?", isPresented: $confirmsReset) {
                            Button("기본값으로 재설정", role: .destructive) { model.resetToDefaults() }
                            Button("취소", role: .cancel) {}
                        } message: {
                            Text("현재 설정과 사용자 프리셋을 앱 기본값으로 교체합니다.")
                        }
                }
                .padding(12)
            }
            TabView(selection: $selectedTab) {
                GeneralPane(model: model, loginItem: loginItem)
                    .tabItem { Label("일반", systemImage: "gearshape") }
                    .tag(Tab.general)
                effects.highlight
                    .disabled(model.isWriteProtected)
                    .tabItem { Label("하이라이트", systemImage: "circle.circle") }
                    .tag(Tab.highlight)
                effects.clickRipple
                    .disabled(model.isWriteProtected)
                    .tabItem { Label("클릭 물결", systemImage: "dot.radiowaves.left.and.right") }
                    .tag(Tab.clickRipple)
                effects.spotlight
                    .disabled(model.isWriteProtected)
                    .tabItem { Label("스포트라이트", systemImage: "flashlight.on.fill") }
                    .tag(Tab.spotlight)
                effects.trail
                    .disabled(model.isWriteProtected)
                    .tabItem { Label("트레일", systemImage: "sparkles") }
                    .tag(Tab.trail)
                ShortcutsPane(model: model)
                    .disabled(model.isWriteProtected)
                    .tabItem { Label("단축키", systemImage: "keyboard") }
                    .tag(Tab.shortcuts)
                PresetsPane(model: model)
                    .disabled(model.isWriteProtected)
                    .tabItem { Label("프리셋", systemImage: "square.stack") }
                    .tag(Tab.presets)
                Form {
                    Section("Cursor Halo") {
                        if let appVersion, !appVersion.isEmpty {
                            LabeledContent("버전", value: appVersion)
                        }
                        Label {
                            Text("특정 창만 공유하면 효과가 안 보입니다 — 화면 전체 공유를 쓰세요.")
                        } icon: {
                            Image(systemName: "rectangle.on.rectangle")
                        }
                        Text("Zoom의 공유 메뉴에서 ‘화면(Desktop/Screen)’을 선택하세요.")
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
                .tabItem { Label("정보", systemImage: "info.circle") }
                .tag(Tab.about)
            }
            .padding(12)
        }
        .frame(minWidth: 700, minHeight: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("설정을 변경할 수 없습니다", isPresented: hasOperationError) {
            Button("확인", role: .cancel) {}
        } message: {
            Text(model.operationError ?? "")
        }
    }

    private var hasOperationError: Binding<Bool> {
        Binding {
            model.operationError != nil
        } set: { visible in
            if !visible { model.operationError = nil }
        }
    }
}

#Preview {
    SettingsView(
        model: SettingsModel(
            store: SettingsStore(userDefaults: .standard, storageKey: "HaloSettingsUI.preview.\(UUID())"),
            hotkeys: HotkeyManager()
        ),
        appVersion: nil
    )
}
