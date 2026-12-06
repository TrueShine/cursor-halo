# HaloSettingsUI

macOS 14 이상용 SwiftUI 설정 창입니다. 로컬 Swift 패키지 `HaloSettings`를 사용합니다.

## 앱 연결

루트 `Package.swift`의 패키지 의존성에 `.package(path: "Packages/HaloSettingsUI")`를 추가하고, 앱 타깃에 `.product(name: "HaloSettingsUI", package: "HaloSettingsUI")`를 연결합니다.

```swift
import AppKit
import HaloSettings
import HaloSettingsUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SettingsStore()
    let hotkeys = HotkeyManager()
    private lazy var settingsWindow = SettingsWindowController(store: store, hotkeys: hotkeys)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 기존 앱의 hotkeys.onTrigger와 설정 변경 구독을 여기서 연결합니다.
        hotkeys.apply(bindings: store.settings.hotkeys)
    }

    @objc func showSettings(_ sender: Any?) {
        settingsWindow.show()
    }
}
```

메뉴바의 설정 메뉴 항목을 `showSettings(_:)`에 연결합니다. 앱은 동일한 `SettingsStore`를 구독해 효과, 대상 모니터, 로그인 시 실행 설정을 적용합니다. 앱 시작 후 창은 바뀐 단축키를 전달받은 `HotkeyManager`에 적용합니다. 다른 앱 코드에서도 단축키를 동기화한다면 저장된 단축키 매핑이 실제로 바뀔 때 적용하세요.

## 설정 창

- 일반 탭에서 전체 효과, 로그인 시 실행, 대상 모니터, JSON 내보내기와 가져오기를 관리합니다.
- 하이라이트, 클릭 물결, 스포트라이트, 트레일 탭의 변경은 슬라이더를 드래그하는 중에도 저장소에 반영됩니다. 컬러피커와 6·8자리 HEX 입력은 즉시 연동됩니다. `#RGB`, `#RGBA`는 Return을 누르거나 입력란에서 벗어날 때 적용됩니다. 잘못된 입력은 필드에 남고 마지막 유효한 색이 유지됩니다.
- 프리셋 탭에서 프리셋을 적용하거나 이름을 변경할 수 있습니다. 기본 프리셋은 기본값으로 복원할 수 있고, 사용자 프리셋은 삭제할 수 있습니다. 활성 프리셋의 효과를 편집하면 ‘수정됨’이 표시되며 덮어쓰기로 저장할 수 있습니다.
- 단축키 탭에서 녹화 후 키를 누릅니다. 녹화 중에는 앱의 전역 단축키가 잠시 해제되며 입력, 취소, 포커스 이동 시 복원됩니다. Esc는 녹화를 취소합니다. 등록이 거절되면 해당 행에 이유가 표시되고 이전 설정이 유지됩니다.
- 정보 탭에 Zoom 화면 전체 공유 안내가 있습니다.

## 빌드 및 테스트

```sh
swift build --package-path Packages/HaloSettingsUI
swift test --package-path Packages/HaloSettingsUI
```

Xcode에서 `SettingsView.swift`의 미리보기를 열 수 있습니다.
