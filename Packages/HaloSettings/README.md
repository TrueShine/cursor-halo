# HaloSettings

Cursor Halo macOS 메뉴바 앱을 위한 독립 로컬 Swift 패키지 (`macOS 14+`, Swift 6 concurrency 준수, 별도 시스템 권한 불필요).

앱 본체에 의존하지 않으며 다음 4가지 모듈을 제공합니다.

1. **설정 모델 (`CursorHaloSettings`, `EffectSettings`)**: 하이라이트·클릭 물결·스포트라이트·트레일 4종 효과의 켜기/끄기와 세부 설정값, 값 범위 보정(`clamped()`), `Codable` 지원
2. **저장소 & 버전 마이그레이션 (`SettingsStore`, `SettingsMigrator`)**: `UserDefaults` 영속화, 변경 알림(클로저 & `NotificationCenter`), JSON 내보내기/가져오기, `schemaVersion` 기반 다단계 마이그레이션 파이프라인
3. **프리셋 (`EffectPreset`, `BuiltInPresetID`)**: 기본 3종(녹화용, 발표용(Zoom), 꾸미기용) 및 사용자 프리셋 저장·덮어쓰기·적용·삭제·기본 프리셋 초기화
4. **전역 단축키 (`HotkeyManager`, `CarbonHotkeyBackend`)**: 손쉬운 사용(Accessibility) 권한 없이 동작하는 Carbon `RegisterEventHotKey` 기반 등록/해제 래퍼 및 내부/시스템 충돌 감지
5. **HEX ↔ 색 변환 (`HexColor`, `RGBAColor`, `NSColor`/`CGColor` 확장)**: `#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA` 파싱 및 sRGB `NSColor`/`CGColor`/`SwiftUI.Color` 양방향 변환

---

## 앱에 연결하기 (`Package.swift`)

```swift
dependencies: [
    .package(path: "Packages/HaloSettings")
],
targets: [
    .executableTarget(
        name: "CursorHaloApp",
        dependencies: [
            .product(name: "HaloSettings", package: "HaloSettings")
        ]
    )
]
```

---

## 공개 API 요약

### 1. 설정 모델 & 저장소

| 타입 | 설명 |
| --- | --- |
| `CursorHaloSettings` | 최상위 앱 설정 (`isMasterEnabled`, `launchAtLogin`, `displayTarget`, `effects`, `activePresetID`, `presets`, `hotkeys`) |
| `EffectSettings` | 4종 효과 묶음 (`highlight`, `clickRipple`, `spotlight`, `trail`) |
| `HighlightSettings` | 하이라이트 (모양 `.filledCircle`/`.ring`, 지름 `20...200`, 링 두께, 색 `#FFD400`, 투명도 `0.35`, 정지 페이드 `IdleFade`) |
| `ClickRippleSettings` | 클릭 물결 (좌/우 색 `#0A84FF`/`#FF9F0A`, 무지개 `isRainbow`, 최대 지름 `120`, 지속 `0.5s`, 두께 `4pt`, 투명도 `0.80`) |
| `SpotlightSettings` | 스포트라이트 (반경 `60...600`, 어둡기 `0...0.95`, 가장자리 부드러움 `40pt`, 어둠 색 `#000000`, 페이드 `0.2s`) |
| `TrailSettings` | 트레일 (스타일 `.line`/`.sparkleParticles`, 색 `#FF2D92`, 무지개, 굵기 `8pt`, 입자 크기 `6pt`, 수명 `0.2...2.0s`, 발생량 `60/s`, 투명도 `0.80`) |
| `SettingsStore` | `UserDefaults` 저장/불러오기, 원자적·스레드 안전 `update(_:)`(클로저 내 재진입 읽기 허용), `addObserver(_:)`, `Notification.Name.cursorHaloSettingsDidChange`, `exportJSONData` / `importJSONData`, 로드 실패 시 자동 백업(`lastBackupKey`) 및 미래 버전 쓰기 보호(`isWriteBlockedForFutureVersion` / `SettingsStoreError.futureVersionProtected`) |
| `SettingsMigrator` / `SettingsMigrationStep` | `VersionedSettingsEnvelope(schemaVersion:settings:)` 인코딩/디코딩, 관대한 `Codable` 복구(누락·손상 필드 기본값 대체), `v0 -> v1` 재귀 깊은 병합 마이그레이션 + `ClosureMigrationStep` 확장 |

### 2. 프리셋

| 타입 / 메서드 | 설명 |
| --- | --- |
| `BuiltInPresetID` | `.recording` (녹화용), `.presentation` (발표용 (Zoom)), `.decorative` (꾸미기용) |
| `EffectPreset` | `id`, `name`, `isBuiltIn`, `effects`, `associatedBundleIDs` (향후 앱별 자동 전환 대비) |
| `store.applyPreset(_:)` / `applyPreset(id:)` | 프리셋을 현재 `settings.effects`에 적용하고 영속화 |
| `store.saveUserPreset(name:effects:...)` | 현재 효과(또는 지정 효과)를 사용자 프리셋으로 저장 |
| `store.overwritePreset(id:name:effects:...)` | 지정한 항목만 수정 (`effects: nil`이면 기존 효과값 보존, 이름·번들 ID만 안전하게 변경 가능) |
| `store.overwritePresetWithCurrentEffects(id:...)` | 현재 `settings.effects`로 기존 프리셋의 효과값을 명시적으로 덮어쓰기 |
| `store.isActivePresetModified` | 활성 프리셋 대비 현재 `effects` 변경(dirty) 여부 |
| `store.deleteUserPreset(id:)` | 사용자 프리셋 삭제 (기본 프리셋은 `PresetError.cannotDeleteBuiltInPreset` 반환) |
| `store.resetBuiltInPreset(_:)` | 수정된 기본 프리셋을 `docs/PLAN.md` 초기값으로 복원 |

### 3. 전역 단축키 (Carbon `RegisterEventHotKey`)

| 액션 (`HotkeyAction`) | 기본 단축키 |
| --- | --- |
| `.toggleMaster` | `⌃⌥A` |
| `.toggleHighlight` | `⌃⌥H` |
| `.toggleSpotlight` | `⌃⌥S` |
| `.toggleTrail` | `⌃⌥T` |
| `.presetRecording` | `⌃⌥1` |
| `.presetPresentation` | `⌃⌥2` |
| `.presetDecorative` | `⌃⌥3` |

- `@MainActor HotkeyManager`: `register(_:for:)`, `unregister(_:)`, `unregisterAll()`, `registerDefaults()`, `apply(bindings:)`(충돌 시 기존 단축키 복원), `onTrigger`
- `HotkeyError`: `.modifierRequired`(기능키 외 키는 `⌃`/`⌥`/`⌘` 중 최소 1개 필수 — `⇧` 단독 문자키 차단), `.duplicateShortcut`, `.systemConflict`, `.registrationFailed`, `.eventHandlerInstallFailed`
- `@MainActor HotkeyBackend`: 기본 구현은 `CarbonHotkeyBackend` (`kEventHotKeyExclusive`로 타 앱/시스템 충돌 시 `eventHotKeyExistsErr`를 `.systemConflict`로 변환)

### 4. HEX ↔ 색 변환

- `HexColor`: `init(hex:)`, `init(rgba:includeAlpha:)`, `init(nsColor:)`, `init(cgColor:)`, `.hexString`, `.rgba`, `.nsColor`, `.cgColor`, `.swiftUIColor`
- `RGBAColor`: sRGB 컴포넌트(`0...1`) 구조체 및 `hexString(includeAlpha:)`
- `NSColor(hex:)` / `nsColor.hexString(includeAlpha:)`, `CGColor.fromHex(_:)` / `cgColor.hexString(includeAlpha:)`

---

## 짧은 사용 예

### 설정 로드, 변경 구독, 프리셋 전환

```swift
import HaloSettings

let store = SettingsStore()

let token = store.addObserver { updated in
    print("하이라이트 활성:", updated.effects.highlight.isEnabled)
    print("하이라이트 색:", updated.effects.highlight.color.hexString)
}

// 프리셋 적용 (발표용 Zoom)
try store.applyPreset(.presentation)

// 세부 값 수정 (자동 클램핑 + UserDefaults 저장 + 알림)
try store.update { settings in
    settings.effects.highlight.diameter = 72
    settings.effects.highlight.color = try! HexColor(hex: "#0A84FF")
}

// 현재 설정을 사용자 프리셋으로 저장 후 삭제
let custom = try store.saveUserPreset(name: "라이브 코딩")
try store.deleteUserPreset(id: custom.id)

token.cancel()
```

> **주의 (`isWriteBlockedForFutureVersion`)**: 앱 다운그레이드 등으로 저장된 설정의 `schemaVersion`이 현재 버전보다 높으면, `SettingsStore`는 원본 데이터를 `lastBackupKey`에 백업하고 기존 설정 유실을 막기 위해 쓰기를 차단합니다(`store.isWriteBlockedForFutureVersion == true`, 쓰기 시 `SettingsStoreError.futureVersionProtected` 반환). 앱은 시작 시 이 상태를 확인해 사용자에게 **"더 최신 버전에서 저장된 설정이 있어 변경 내용이 저장되지 않는다"**는 안내와 함께 앱 업데이트 또는 명시적 초기화(`try store.resetToDefaults()`) / JSON 가져오기(`try store.importJSONData(_:)`) 선택지를 표시해야 합니다.

`SettingsStore`는 인스턴스별로 저장 순서를 관리합니다. 지연 저장(`flushPendingChanges()`와 종료 시 플러시 포함)과 `reload()`의 마이그레이션 쓰기는 저장 직전에 스키마를 확인합니다. 다른 인스턴스나 프로세스가 같은 키에 쓰면 확인과 쓰기 사이에 그 변경이 들어올 수 있습니다. 즉시 쓰기는 해당 스토어가 이미 감지한 미래 버전 차단 상태를 따릅니다. 동기 `UserDefaults` 관찰자는 같은 스레드에서 스토어를 다시 호출할 수 있으며, 현재 쓰기가 끝나야 완료되는 다른 쓰기를 기다리면 교착할 수 있습니다.

### 전역 단축키 연결 및 충돌 처리

```swift
import HaloSettings

let store = SettingsStore()
let hotkeys = HotkeyManager()

hotkeys.onTrigger = { action in
    switch action {
    case .toggleMaster:
        try? store.update { $0.isMasterEnabled.toggle() }
    case .toggleHighlight:
        try? store.update { $0.effects.highlight.isEnabled.toggle() }
    case .toggleSpotlight:
        try? store.update { $0.effects.spotlight.isEnabled.toggle() }
    case .toggleTrail:
        try? store.update { $0.effects.trail.isEnabled.toggle() }
    case .presetRecording:
        _ = try? store.applyPreset(.recording)
    case .presetPresentation:
        _ = try? store.applyPreset(.presentation)
    case .presetDecorative:
        _ = try? store.applyPreset(.decorative)
    }
}

// 저장된 단축키 일괄 등록 (@MainActor) — 충돌이 발생한 액션만 오류 맵으로 반환하며 기존 단축키는 보존
let conflicts = hotkeys.apply(bindings: store.settings.hotkeys)
for (action, error) in conflicts {
    print("단축키 충돌 [\(action.displayName)]: \(error.localizedDescription)")
}
```

### HEX ↔ NSColor / CGColor 변환

```swift
import AppKit
import HaloSettings

let color = try HexColor(hex: "#FFD400")
let nsColor: NSColor = color.nsColor
let cgColor: CGColor = color.cgColor

let backToHex = try nsColor.hexString()                // "#FFD400"
let withAlpha = try NSColor(hex: "#0A84FF80").hexString(includeAlpha: true) // "#0A84FF80"
```

---

## 빌드 및 테스트

```bash
cd Packages/HaloSettings
swift build
swift test
```
