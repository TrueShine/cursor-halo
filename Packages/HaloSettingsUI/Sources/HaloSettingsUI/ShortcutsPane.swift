import AppKit
import Carbon.HIToolbox
import HaloSettings
import SwiftUI

struct ShortcutsPane: View {
    let model: SettingsModel
    @State private var eventMonitor: Any?
    @State private var recordingWindow: ObjectIdentifier?

    var body: some View {
        Form {
            Section {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    shortcutRow(action)
                }
            } header: {
                Text("전역 단축키")
            } footer: {
                Text("녹화를 누른 뒤 키 조합을 입력하세요. 기능키 외에는 ⌃, ⌥, ⌘ 중 하나 이상이 필요합니다. Esc로 취소합니다.")
            }
        }
        .formStyle(.grouped)
        .onDisappear(perform: cancelRecording)
        .onChange(of: model.recordingAction) { _, action in
            if action == nil { stopMonitoringKeys() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { event in
            guard let window = event.object as? NSWindow, recordingWindow == ObjectIdentifier(window) else { return }
            cancelRecording()
        }
    }

    private func shortcutRow(_ action: HotkeyAction) -> some View {
        let shortcut = model.settings.hotkeys[action]
        let isRecording = model.recordingAction == action
        return VStack(alignment: .leading, spacing: 6) {
            LabeledContent(action.displayName) {
                Text(isRecording ? "키 입력 대기 중…" : shortcut?.displayString ?? "미지정")
                    .monospacedDigit()
                if isRecording {
                    Button("취소", action: cancelRecording)
                        .accessibilityLabel("\(action.displayName) 단축키 녹화 취소")
                } else {
                    Button("녹화") { beginRecording(action) }
                        .accessibilityLabel("\(action.displayName) 단축키 녹화")
                }
                Button("해제") { model.clearShortcut(action) }
                    .accessibilityLabel("\(action.displayName) 단축키 해제")
                    .disabled(shortcut == nil)
            }
            if let error = model.shortcutError(for: action) {
                Text(errorMessage(error))
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func beginRecording(_ action: HotkeyAction) {
        guard let window = NSApp.keyWindow else { return }
        recordingWindow = ObjectIdentifier(window)
        monitorKeys()
        guard eventMonitor != nil else { return }
        model.beginRecording(action)
    }

    private func cancelRecording() {
        model.cancelRecording()
        stopMonitoringKeys()
    }

    private func stopMonitoringKeys() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        recordingWindow = nil
    }

    private func monitorKeys() {
        guard eventMonitor == nil else { return }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard model.recordingAction != nil, let window = event.window,
                window.isKeyWindow, recordingWindow == ObjectIdentifier(window)
            else { return event }
            if event.isARepeat { return nil }

            let shortcut = HotkeyShortcut(event: event)
            if shortcut.keyCode == UInt32(kVK_Escape), shortcut.modifiers.isEmpty {
                cancelRecording()
            } else {
                model.record(shortcut)
                stopMonitoringKeys()
            }
            return nil
        }
    }

    private func errorMessage(_ error: HotkeyError) -> String {
        switch error {
        case .modifierRequired(_, let shortcut):
            "\(shortcut.displayString)에는 ⌃, ⌥, ⌘ 중 하나 이상이 필요합니다. Shift만 누른 문자 키는 사용할 수 없습니다."
        case .duplicateShortcut(_, let conflictingAction, let shortcut):
            "\(shortcut.displayString)\(shortcut.topicParticle) 이미 ‘\(conflictingAction.displayName)’에 지정되어 있습니다."
        case .systemConflict(_, let shortcut, _):
            "\(shortcut.displayString)\(shortcut.topicParticle) 다른 앱 또는 macOS에서 사용 중입니다."
        case .registrationFailed(_, let shortcut, let status):
            "\(shortcut.displayString)\(shortcut.objectParticle) 등록하지 못했습니다 (\(status))."
        case .eventHandlerInstallFailed(let status):
            "전역 단축키를 설정하지 못했습니다 (\(status))."
        }
    }
}

extension HotkeyShortcut {
    var topicParticle: String { hasBatchim ? "은" : "는" }

    fileprivate var objectParticle: String { hasBatchim ? "을" : "를" }

    private var hasBatchim: Bool {
        let label = Self.keyLabel(for: keyCode)
        // 리턴과 탭, 그리고 이름을 읽었을 때 받침이 있는 영문자와 숫자.
        guard let last = label.last(where: { $0 != ")" }) else { return false }
        return "↩⇥LMNR013678".contains(last)
    }

    fileprivate init(event: NSEvent) {
        let flags = event.modifierFlags
        var modifiers: HotkeyModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers)
    }
}
