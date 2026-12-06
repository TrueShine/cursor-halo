import AppKit
import Carbon.HIToolbox
import Foundation
import HaloSettings
import Observation
import os
import SwiftUI
import Testing

@testable import HaloSettingsUI

@MainActor
struct SettingsModelTests {
    @Test func settingsWindowStagesContinuousSliderActionsAndCommitsOnce() throws {
        let fixture = try Fixture()
        let window = fixture.window(on: .highlight)
        defer { window.close() }
        let slider = try #require(window.contentView?.effectSliders.first { $0.accessibilityLabel() == "지름" })
        let defaults = fixture.defaults
        let deliveries = OSAllocatedUnfairLock(initialState: 0)
        let observation = fixture.store.addObserver { _ in deliveries.withLock { $0 += 1 } }

        let original = fixture.reopenedStore().settings
        #expect(!fixture.model.hasEffectEdits)
        let start = ContinuousClock.now
        for value in 74...173 {
            slider.doubleValue = Double(value) + 0.23
            _ = slider.sendAction(slider.action, to: slider.target)
            #expect(slider.doubleValue == Double(value))
            #expect(fixture.model.previewEffects.highlight.diameter == Double(value))
        }
        let elapsed = start.duration(to: .now)
        #expect(fixture.model.hasEffectEdits)
        try fixture.store.flushPendingChanges()
        #expect(fixture.store.settings == original)
        #expect(fixture.reopenedStore().settings == original)
        #expect(deliveries.withLock { $0 } == 0)
        #expect(defaults.writes.withLock { $0 } == 0)

        fixture.model.applyEffectEdits()
        fixture.model.applyEffectEdits()
        let saved = fixture.reopenedStore().settings
        #expect(saved.effects.highlight.diameter == 173)
        #expect(saved.effects.clickRipple == original.effects.clickRipple)
        #expect(saved.isActivePresetModified)
        #expect(!fixture.model.hasEffectEdits)
        #expect(deliveries.withLock { $0 } == 1)
        #expect(defaults.writes.withLock { $0 } == 1)
        print("100 native slider actions + preview reads: \(elapsed). Deliveries/writes: drag 0/0, apply 1/1.")
        withExtendedLifetime(observation) {}
    }

    @Test func closingSettingsWindowDiscardsUnappliedChanges() throws {
        let fixture = try Fixture()
        let window = fixture.window(on: .spotlight)
        let radius = try #require(window.contentView?.effectSliders.first { $0.accessibilityLabel() == "밝은 영역 반경" })
        let original = fixture.store.settings
        radius.doubleValue = 360
        _ = radius.sendAction(radius.action, to: radius.target)
        #expect(fixture.model.previewEffects.spotlight.radius == 360)
        window.close()

        #expect(!fixture.model.hasEffectEdits)
        let reopened = fixture.window(on: .spotlight)
        defer { reopened.close() }
        #expect(reopened.contentView?.effectSliders.first?.doubleValue == original.effects.spotlight.radius)
        #expect(fixture.reopenedStore().settings == original)
        #expect(fixture.defaults.writes.withLock { $0 } == 0)
    }

    @Test func applyProtectsFutureSettingsWrittenAfterTheWindowOpened() throws {
        let fixture = try Fixture()
        let window = fixture.window(on: .highlight)
        defer { window.close() }
        let slider = try #require(window.contentView?.effectSliders.first { $0.accessibilityLabel() == "지름" })
        slider.doubleValue = 155
        _ = slider.sendAction(slider.action, to: slider.target)
        fixture.model.clickDirectionBinding.wrappedValue = true

        let original = fixture.store.effectEditingSnapshot
        let future = Data(#"{"schemaVersion":\#(SettingsSchema.currentVersion + 1),"settings":{"newField":"keep"}}"#.utf8)
        fixture.defaults.set(future, forKey: SettingsStore.defaultStorageKey)
        fixture.defaults.writes.withLock { $0 = 0 }
        let deliveries = OSAllocatedUnfairLock(initialState: 0)
        let observation = fixture.store.addObserver { _ in deliveries.withLock { $0 += 1 } }
        let notifications = OSAllocatedUnfairLock(initialState: 0)
        let token = fixture.center.addObserver(forName: .cursorHaloSettingsDidChange, object: nil, queue: nil) { _ in
            notifications.withLock { $0 += 1 }
        }
        defer {
            observation.cancel()
            fixture.center.removeObserver(token)
        }

        fixture.model.applyEffectEdits()
        fixture.model.applyEffectEdits()

        #expect(fixture.defaults.data(forKey: SettingsStore.defaultStorageKey) == future)
        let backupKey = try #require(fixture.store.lastBackupKey)
        #expect(fixture.defaults.data(forKey: backupKey) == future)
        #expect(fixture.store.isWriteBlockedForFutureVersion)
        #expect(fixture.model.isWriteProtected)
        #expect(fixture.model.operationError?.contains("더 최신 버전") == true)
        #expect(fixture.store.settings == original.settings)
        #expect(fixture.store.effectEditingSnapshot.replacementRevision == original.replacementRevision)
        #expect(fixture.model.previewEffects.highlight.diameter == 155)
        #expect(fixture.model.previewEffects.clickRipple.reversesDirections)
        #expect(fixture.model.hasEffectEdits)
        #expect(fixture.defaults.writes.withLock { $0 } == 0)
        #expect(deliveries.withLock { $0 } == 0)
        #expect(notifications.withLock { $0 } == 0)
    }

    @Test func clickDirectionDraftClearsOnRevertDiscardAndPresetReplacement() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let direction = model.clickDirectionBinding

        direction.wrappedValue = true
        #expect(model.hasEffectEdits)
        direction.wrappedValue = false
        #expect(!model.hasEffectEdits)

        direction.wrappedValue = true
        model.discardEffectEdits()
        #expect(!direction.wrappedValue)
        #expect(!model.hasEffectEdits)
        #expect(fixture.defaults.writes.withLock { $0 } == 0)

        direction.wrappedValue = true
        try fixture.store.applyPreset(.presentation)
        model.applyEffectEdits()
        #expect(!model.hasEffectEdits)
        #expect(!fixture.reopenedStore().settings.effects.clickRipple.reversesDirections)
        #expect(fixture.defaults.writes.withLock { $0 } == 1)
    }

    @Test func applyKeepsDraftAcrossTabsAndMergesOntoLatestIndependentSettings() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let diameter = model.sliderBinding(\.highlight.diameter)
        let radius = model.sliderBinding(\.spotlight.radius)
        diameter.wrappedValue = 103
        radius.wrappedValue = 420
        #expect(model.sliderBinding(\.highlight.diameter).wrappedValue == 103)
        model.binding(\.effects.trail.isEnabled).wrappedValue = true
        try fixture.store.update {
            $0.launchAtLogin = true
            $0.effects.highlight.opacity = 0.66
            $0.hotkeys[.toggleMaster] = nil
        }
        model.applyEffectEdits()

        let saved = fixture.reopenedStore().settings
        #expect(saved.effects.highlight.diameter == 103)
        #expect(saved.effects.highlight.opacity == 0.66)
        #expect(saved.effects.spotlight.radius == 420)
        #expect(saved.effects.trail.isEnabled)
        #expect(saved.launchAtLogin)
        #expect(saved.hotkeys[.toggleMaster] == nil)
    }

    @Test func replacementsAndNewerEditsTakePrecedenceOverStagedValues() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let diameter = model.sliderBinding(\.highlight.diameter)
        let radius = model.sliderBinding(\.spotlight.radius)
        diameter.wrappedValue = 103
        radius.wrappedValue = 420
        try fixture.store.update { $0.effects.highlight.diameter = 64 }
        model.applyEffectEdits()
        #expect(fixture.store.settings.effects.highlight.diameter == 64)
        #expect(fixture.store.settings.effects.spotlight.radius == 420)

        diameter.wrappedValue = 103
        try fixture.store.applyPreset(.recording)
        model.applyEffectEdits()
        #expect(fixture.store.settings.effects == EffectPreset.recording.effects)
        #expect(!model.hasEffectEdits)

        radius.wrappedValue = 420
        model.resetToDefaults()
        #expect(!model.hasEffectEdits)

        diameter.wrappedValue = 103
        var imported = CursorHaloSettings.default
        imported.effects.trail.lineWidth = 38
        try fixture.store.importJSONData(SettingsMigrator().encode(imported, prettyPrinted: false))
        model.applyEffectEdits()
        #expect(fixture.reopenedStore().settings == imported)
        #expect(!model.hasEffectEdits)
    }

    @Test func controlsKeepTheirRangeAndStepWithoutDrawingTickMarks() throws {
        let fixture = try Fixture()
        let panes: [(SettingsView.Tab, [(String, ClosedRange<Double>, Double)])] = [
            (.highlight, [
                ("지름", 20...200, 1), ("링 두께", 1...20, 1), ("투명도", 0...1, 0.01),
                ("정지 후 대기", 0.5...60, 0.1), ("페이드 시간", 0.05...5, 0.05),
            ]),
            (.clickRipple, [
                ("최대 지름", 20...400, 1), ("지속 시간", 0.1...3, 0.05), ("선 두께", 1...20, 1), ("투명도", 0...1, 0.01),
            ]),
            (.spotlight, [
                ("밝은 영역 반경", 60...600, 1), ("어둡기", 0...0.95, 0.01),
                ("가장자리 부드러움", 0...200, 1), ("페이드 시간", 0...2, 0.05),
            ]),
            (.trail, [
                ("입자 크기", 1...32, 1), ("입자 발생량", 5...200, 1),
                ("꼬리 길이 (페이드 시간)", 0.2...2, 0.05), ("시작 투명도", 0...1, 0.01),
            ]),
        ]
        fixture.model.binding(\.effects.highlight.shape).wrappedValue = .ring
        fixture.model.binding(\.effects.highlight.idleFade.isEnabled).wrappedValue = true
        fixture.model.binding(\.effects.trail.style).wrappedValue = .sparkleParticles
        for (tab, expected) in panes {
            let window = fixture.window(on: tab)
            defer { window.close() }
            let sliders = try #require(window.contentView?.effectSliders)
            #expect(sliders.count == expected.count)
            for (label, range, step) in expected {
                let slider = try #require(sliders.first { $0.accessibilityLabel() == label })
                #expect(slider.minValue == range.lowerBound)
                #expect(slider.maxValue == range.upperBound)
                #expect(slider.numberOfTickMarks == 0)
                slider.doubleValue = range.lowerBound
                _ = slider.sendAction(slider.action, to: slider.target)
                #expect(slider.accessibilityPerformIncrement())
                #expect(abs(slider.doubleValue - (range.lowerBound + step)) < 1e-9)
                #expect(slider.accessibilityPerformDecrement())
                #expect(slider.doubleValue == range.lowerBound)
            }
        }
        fixture.model.binding(\.effects.trail.style).wrappedValue = .line
        let trail = fixture.window(on: .trail)
        defer { trail.close() }
        let line = try #require(trail.contentView?.effectSliders.first { $0.accessibilityLabel() == "선 굵기" })
        #expect(line.minValue == 1 && line.maxValue == 40 && line.step == 1 && line.numberOfTickMarks == 0)
    }

    @Test func minimumSizeSettingsRendersAllEffectTabsOffscreen() throws {
        let fixture = try Fixture()
        fixture.model.binding(\.effects.highlight.shape).wrappedValue = .ring
        fixture.model.binding(\.effects.highlight.idleFade.isEnabled).wrappedValue = true
        let tabs: [(SettingsView.Tab, String)] = [
            (.highlight, "highlight"), (.clickRipple, "ripple"), (.spotlight, "spotlight"), (.trail, "trail"),
        ]
        for (tab, filename) in tabs {
            let window = fixture.window(on: tab)
            defer { window.close() }
            let content = try #require(window.contentView)
            #expect(content.bounds.size == window.contentMinSize)
            #expect(!fixture.model.hasEffectEdits)
            let slider = try #require(content.effectSliders.first)
            slider.doubleValue = slider.minValue + (slider.maxValue - slider.minValue) * 0.65
            _ = slider.sendAction(slider.action, to: slider.target)
            content.layoutSubtreeIfNeeded()
            #expect(fixture.model.hasEffectEdits)

            let snapshot = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
            content.cacheDisplay(in: content.bounds, to: snapshot)
            let png = try #require(snapshot.representation(using: .png, properties: [:]))
            if let directory = ProcessInfo.processInfo.environment["CURSOR_HALO_PREVIEW_EVIDENCE"] {
                let folder = URL(fileURLWithPath: directory, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try png.write(to: folder.appendingPathComponent("\(filename).png"))
            }
        }
    }

    @Test func previewCanvasRendersEachStagedEffectWithoutSaving() throws {
        let fixture = try Fixture()
        let scenarios: [(PreviewEffect, WritableKeyPath<EffectSettings, Double>, ClosedRange<Int>)] = [
            (.highlight, \.highlight.diameter, 20...120),
            (.clickRipple, \.clickRipple.maxDiameter, 20...120),
            (.spotlight, \.spotlight.radius, 60...160),
            (.trail, \.trail.lineWidth, 1...40),
        ]
        for (effect, keyPath, range) in scenarios {
            let binding = fixture.model.sliderBinding(keyPath)
            let start = ContinuousClock.now
            let frames = try [range.lowerBound, range.upperBound].map { value in
                binding.wrappedValue = Double(value)
                let sample = EffectPreview(effect: effect, settings: fixture.model.previewEffects)
                let frame = try #require(ImageRenderer(content: sample.scene().frame(width: 638, height: 96)).cgImage)
                #expect(frame.width == 638 && frame.height == 96)
                return try #require(frame.dataProvider?.data) as Data
            }
            #expect(frames[0] != frames[1])
            print("Preview \(effect) offscreen render, two frames: \(start.duration(to: .now)).")
        }
        #expect(fixture.store.settings == .default)
        #expect(fixture.defaults.writes.withLock { $0 } == 0)
    }

    @Test func settingsChangedOutsideWindowRefreshItsBindings() async throws {
        let fixture = try Fixture()
        let (updates, continuation) = AsyncStream<Void>.makeStream()
        withObservationTracking {
            _ = fixture.model.settings
        } onChange: {
            continuation.yield(())
            continuation.finish()
        }

        _ = try await Task.detached {
            try fixture.store.applyPreset(.presentation)
        }.value
        for await _ in updates {
            #expect(fixture.model.settings.activePresetID == BuiltInPresetID.presentation.rawValue)
            #expect(fixture.model.binding(\.effects.spotlight.radius).wrappedValue == 200)
        }
    }

    @Test func hexDraftLeavesInvalidInputVisibleAndKeepsTheSavedColor() throws {
        let fixture = try Fixture()
        let color = fixture.model.binding(\.effects.highlight.color)
        var draft = HexColorDraft(color: color.wrappedValue)

        let initialColor = color.wrappedValue
        if let parsed = draft.edit("#zz1234") { color.wrappedValue = parsed }
        #expect(draft.isInvalid)
        #expect(draft.text == "#zz1234")
        #expect(fixture.store.settings.effects.highlight.color == initialColor)
        #expect(draft.finishEditing() == nil)
        #expect(draft.text == "#zz1234")

        let parsed = draft.edit("#0a84ff80")
        let valid = try #require(parsed)
        color.wrappedValue = valid
        draft.synchronize(with: color.wrappedValue)
        #expect(!draft.isInvalid)
        #expect(draft.text == "#0a84ff80")
        #expect(fixture.reopenedStore().settings.effects.highlight.color.hexString == "#0A84FF80")
        #expect(draft.finishEditing() == valid)
        #expect(draft.text == "#0A84FF80")
    }

    @Test func typingFullHexDoesNotPersistShorthandPrefixes() throws {
        let fixture = try Fixture()
        let color = fixture.model.binding(\.effects.highlight.color)
        let original = try HexColor(hex: "#123456")
        color.wrappedValue = original
        var draft = HexColorDraft(color: original)

        for input in ["#F", "#FF", "#FFD", "#FFD4", "#FFD40"] {
            if let parsed = draft.edit(input) { color.wrappedValue = parsed }
            #expect(draft.text == input)
            #expect(fixture.reopenedStore().settings.effects.highlight.color == original)
        }

        if let parsed = draft.edit("#FFD400") { color.wrappedValue = parsed }
        #expect(fixture.reopenedStore().settings.effects.highlight.color.hexString == "#FFD400")
    }

    @Test func shorthandCommitsWhenEditingFinishes() throws {
        let fixture = try Fixture()
        let color = fixture.model.binding(\.effects.highlight.color)
        var draft = HexColorDraft(color: color.wrappedValue)
        for (input, expanded) in [("#1a2", "#11AA22"), ("bcd8", "#BBCCDD88")] {
            let previous = color.wrappedValue
            let preview = draft.edit(input)
            #expect(preview == nil)
            #expect(!draft.isInvalid)
            #expect(fixture.reopenedStore().settings.effects.highlight.color == previous)

            let finished = draft.finishEditing()
            color.wrappedValue = try #require(finished)
            #expect(draft.text == expanded)
            #expect(fixture.reopenedStore().settings.effects.highlight.color.hexString == expanded)
        }
    }

    @Test func pickerAndExternalColorsReplaceStaleHexText() throws {
        let fixture = try Fixture()
        let color = fixture.model.binding(\.effects.highlight.color)
        var draft = HexColorDraft(color: color.wrappedValue)
        _ = draft.edit("#invalid")

        let picked = try HexColor(hex: "#1a2b3c80")
        color.wrappedValue = try HexColor(nsColor: picked.nsColor)
        draft.replace(with: color.wrappedValue)
        #expect(!draft.isInvalid)
        #expect(draft.text == "#1A2B3C80")
        #expect(fixture.store.settings.effects.highlight.color == picked)

        fixture.model.applyPreset(BuiltInPresetID.presentation.rawValue)
        draft.synchronize(with: color.wrappedValue)
        #expect(draft.text == EffectPreset.presentation.effects.highlight.color.hexString)
    }

    @Test func presetLifecyclePreservesSavedEffectsOnRenameAndTracksEdits() throws {
        let fixture = try Fixture()
        let model = fixture.model
        for preset in BuiltInPresetID.allCases {
            model.applyPreset(preset.rawValue)
            #expect(model.settings.activePresetID == preset.rawValue)
            #expect(model.settings.effects == preset.defaultPreset.effects)
            #expect(!model.settings.isActivePresetModified)
        }

        let size = model.binding(\.effects.highlight.diameter)
        size.wrappedValue = 112
        model.savePreset(name: "  라이브 데모  ")
        let preset = try #require(model.settings.activePreset)
        #expect(!preset.isBuiltIn)
        #expect(preset.name == "라이브 데모")
        #expect(!model.settings.isActivePresetModified)

        size.wrappedValue = 140
        model.renamePreset(preset.id, name: "발표 리허설")
        #expect(model.settings.activePreset?.name == "발표 리허설")
        #expect(model.settings.activePreset?.effects.highlight.diameter == 112)
        #expect(model.settings.isActivePresetModified)
        model.overwritePreset(preset.id)
        #expect(model.settings.activePreset?.effects.highlight.diameter == 140)
        #expect(!model.settings.isActivePresetModified)

        model.deletePreset(preset.id)
        #expect(!model.settings.presets.contains { $0.id == preset.id })
        #expect(model.settings.activePreset == nil)
        #expect(fixture.reopenedStore().presets.count == BuiltInPresetID.allCases.count)
    }

    @Test func failedPresetOperationsAreReported() throws {
        let fixture = try Fixture()
        let initial = fixture.model.settings
        fixture.model.savePreset(name: "  ")
        #expect(fixture.model.operationError == "프리셋 이름을 입력해 주세요.")
        #expect(fixture.model.settings == initial)
        fixture.model.operationError = nil

        fixture.model.deletePreset(BuiltInPresetID.recording.rawValue)
        #expect(fixture.model.operationError == "기본 프리셋은 삭제할 수 없습니다.")
        #expect(fixture.store.settings == initial)
    }

    @Test func builtInPresetCanBeRenamedAndRestored() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let id = BuiltInPresetID.recording
        model.renamePreset(id.rawValue, name: "녹화 리허설")
        #expect(fixture.reopenedStore().activePreset?.name == "녹화 리허설")
        #expect(model.settings.activePreset?.effects == id.defaultPreset.effects)

        model.binding(\.effects.highlight.diameter).wrappedValue = 120
        model.overwritePreset(id.rawValue)
        model.resetBuiltInPreset(id)
        #expect(fixture.reopenedStore().activePreset == id.defaultPreset)
        #expect(model.settings.effects == id.defaultPreset.effects)
        #expect(!model.settings.isActivePresetModified)
    }

    @Test func resettingSettingsUnlocksFutureVersionAndPreservesBackup() throws {
        let futureSettings = try JSONEncoder().encode(
            VersionedSettingsEnvelope(schemaVersion: SettingsSchema.currentVersion + 1, settings: .default)
        )
        let fixture = try Fixture(storedSettings: futureSettings)
        let model = fixture.model
        #expect(model.isWriteProtected)

        model.binding(\.isMasterEnabled).wrappedValue = false
        #expect(model.operationError == "더 최신 버전에서 저장한 설정은 변경할 수 없습니다. 앱을 업데이트하거나 설정을 재설정해 주세요.")

        model.resetToDefaults()
        #expect(!model.isWriteProtected)
        #expect(!fixture.reopenedStore().isWriteBlockedForFutureVersion)
        #expect(model.settings == .default)
        #expect(fixture.store.lastBackupKey != nil)
    }

    @Test func shortcutTopicParticleFollowsTheKeyNamePronunciation() {
        for (key, particle) in [(kVK_ANSI_A, "는"), (kVK_ANSI_L, "은"), (kVK_ANSI_1, "은"), (kVK_F2, "는")] {
            let shortcut = HotkeyShortcut(keyCode: UInt32(key), modifiers: [.control, .option])
            #expect(shortcut.topicParticle == particle)
        }
    }

    @Test func shortcutRecordingRejectsShiftLettersAndConflicts() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let action = HotkeyAction.toggleMaster
        model.refreshHotkeys()
        model.beginRecording(action)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == nil)

        let shiftOnly = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: [.shift])
        model.record(shiftOnly)
        #expect(model.shortcutError(for: action) == .modifierRequired(action: action, shortcut: shiftOnly))
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)

        let conflictingAction = HotkeyAction.toggleHighlight
        model.beginRecording(action)
        model.record(conflictingAction.defaultShortcut)
        #expect(
            model.shortcutError(for: action)
                == .duplicateShortcut(
                    action: action, conflictingAction: conflictingAction, shortcut: conflictingAction.defaultShortcut
                ))

        let blocked = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control, .option])
        fixture.backend.blocked = blocked
        model.beginRecording(action)
        model.record(blocked)
        #expect(
            model.shortcutError(for: action)
                == .systemConflict(
                    action: action, shortcut: blocked, status: OSStatus(eventHotKeyExistsErr)
                ))
        #expect(fixture.store.settings.hotkeys[action] == action.defaultShortcut)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)
    }

    @Test func shortcutCanBeCancelledRecordedAndCleared() throws {
        let fixture = try Fixture()
        let model = fixture.model
        let action = HotkeyAction.toggleMaster
        model.refreshHotkeys()
        model.beginRecording(action)
        model.cancelRecording()
        #expect(model.recordingAction == nil)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)

        let shortcut = HotkeyShortcut(keyCode: UInt32(kVK_F8), modifiers: [])
        model.beginRecording(action)
        model.record(shortcut)
        #expect(fixture.reopenedStore().settings.hotkeys[action] == shortcut)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == shortcut)

        model.clearShortcut(action)
        #expect(fixture.reopenedStore().settings.hotkeys[action] == nil)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == nil)
    }

    @Test func cancellingRecordingRestoresWorkingFallbackShortcut() throws {
        let fixture = try Fixture()
        let action = HotkeyAction.toggleMaster
        let blocked = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: [.control, .option])
        fixture.model.refreshHotkeys()
        fixture.backend.blocked = blocked
        try fixture.store.update { $0.hotkeys[action] = blocked }
        fixture.model.refreshHotkeys()
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)

        fixture.model.beginRecording(action)
        fixture.model.beginRecording(.toggleHighlight)
        fixture.model.cancelRecording()

        #expect(fixture.store.settings.hotkeys[action] == blocked)
        #expect(fixture.hotkeys.registeredShortcut(for: action) == action.defaultShortcut)
        #expect(
            fixture.model.shortcutError(for: action)
                == .systemConflict(
                    action: action, shortcut: blocked, status: OSStatus(eventHotKeyExistsErr)
                ))
    }
}

@MainActor
private final class Fixture {
    private let suite = "HaloSettingsUITests.\(UUID())"
    let defaults: CountingDefaults
    let center = NotificationCenter()
    let store: SettingsStore
    let backend: TestHotkeyBackend
    let hotkeys: HotkeyManager
    let controller: SettingsWindowController
    var model: SettingsModel { controller.model }

    init(storedSettings: Data? = nil) throws {
        defaults = try #require(CountingDefaults(suiteName: suite))
        if let storedSettings { defaults.set(storedSettings, forKey: SettingsStore.defaultStorageKey) }
        store = SettingsStore(userDefaults: defaults, notificationCenter: center)
        backend = TestHotkeyBackend()
        hotkeys = HotkeyManager(backend: backend)
        controller = SettingsWindowController(store: store, hotkeys: hotkeys)
    }

    func reopenedStore() -> SettingsStore {
        SettingsStore(userDefaults: defaults)
    }

    func window(on tab: SettingsView.Tab) -> NSWindow {
        _ = NSApplication.shared
        let window = controller.makeWindow(selectedTab: tab)
        window.setContentSize(window.contentMinSize)
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }
}

private final class CountingDefaults: UserDefaults, @unchecked Sendable {
    let writes = OSAllocatedUnfairLock(initialState: 0)

    override func set(_ value: Any?, forKey defaultName: String) {
        if defaultName == SettingsStore.defaultStorageKey { writes.withLock { $0 += 1 } }
        super.set(value, forKey: defaultName)
    }
}

private extension NSView {
    var effectSliders: [TicklessEffectSlider] {
        if let slider = self as? TicklessEffectSlider { return [slider] }
        return subviews.flatMap(\.effectSliders)
    }
}

@MainActor
private final class TestHotkeyBackend: HotkeyBackend {
    var blocked: HotkeyShortcut?
    private var nextID: UInt64 = 0

    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor (UInt32) -> Void) throws {}
    func removeEventHandler() {}
    func unregister(_ handle: HotkeyRegistrationHandle) {}

    func register(identifier: UInt32, keyCode: UInt32, carbonModifiers: UInt32) throws -> HotkeyRegistrationHandle {
        if blocked == HotkeyShortcut(keyCode: keyCode, modifiers: .init(carbonFlags: carbonModifiers)) {
            throw HotkeyBackendError.conflict(status: OSStatus(eventHotKeyExistsErr))
        }
        nextID += 1
        return HotkeyRegistrationHandle(rawID: nextID)
    }
}
