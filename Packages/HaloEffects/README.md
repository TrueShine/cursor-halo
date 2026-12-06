# HaloEffects

macOS 14 이상에서 커서 효과를 `CALayer`에 그리는 Swift 패키지입니다. 앱에서 이미 받는 마우스 위치와 클릭을 전달하면 됩니다.

## 연결

앱의 Swift 패키지에 `.package(path: "Packages/HaloEffects")`를 추가하고 앱 타깃에 `.product(name: "HaloEffects", package: "HaloEffects")`를 연결합니다.

```swift
import HaloEffects
import QuartzCore

@MainActor
final class DisplayEffects {
    let spotlight = SpotlightEffect()
    let trail = TrailEffect(settings: .init(style: .sparkles))
    let highlight = HighlightEffect(settings: .init(shape: .ring))
    let ripple = ClickRippleEffect()

    var effects: [any CursorEffect] { [spotlight, trail, highlight, ripple] }

    func attach(to overlay: CALayer) {
        // 아래쪽부터 추가합니다. overlay.contentsScale에는 화면의 배율을 넣습니다.
        effects.forEach { $0.attach(to: overlay) }
    }

    func move(screenPoint: CGPoint, screenFrame: CGRect, flipped: Bool = false) {
        guard let point = OverlayCoordinates.localPoint(
            fromScreen: screenPoint, in: screenFrame, flipped: flipped
        ) else {
            effects.forEach { $0.clearCursor() }
            return
        }
        let time = CACurrentMediaTime()
        effects.forEach { $0.update(point: point, time: time) }
    }

    func click(_ button: CursorButton, at localPoint: CGPoint) {
        effects.forEach { $0.handleClick(button: button, point: localPoint) }
    }

    func detach() {
        effects.forEach { $0.detach() }
    }
}
```

디스플레이마다 인스턴스를 생성하고, 메인 액터에서 호출합니다. 좌표는 오버레이의 왼쪽 아래에서 시작하는 논리 포인트입니다. 오버레이 레이어의 `isGeometryFlipped`가 켜져 있으면 `flipped: true`를 전달합니다. 화면 포함 여부는 AppKit 규칙을 따르므로 위쪽 경계가 해당 화면에 속합니다. 레이어는 오버레이 크기를 따라가고, 배율이 바뀌면 `attach(to:)`로 새 배율을 반영합니다. 창을 닫을 때는 `detach()`로 레이어를 제거합니다.

## 공개 API

| 렌더러 | 설정 |
| --- | --- |
| `HighlightEffect` | `HighlightSettings`의 원판 또는 링, 지름, 링 두께, 색, 투명도, 선택적 정지 후 페이드 |
| `ClickRippleEffect` | `ClickRippleSettings`의 좌·우 버튼 색, 최대 지름, 지속 시간, 선 두께, 투명도, 무지개 색 |
| `SpotlightEffect` | `SpotlightSettings`의 밝은 영역 반경, 어둡기, 부드러운 가장자리 너비, 어둠 색, 켜고 끄는 페이드 시간 |
| `TrailEffect` | `TrailSettings`의 꼬리선 또는 반짝이 파티클, 색, 굵기나 입자 크기, 수명, 입자 발생 속도, 투명도, 무지개 색 |

`CursorEffect`는 `attach(to:)`, `detach()`, `update(point:time:)`, `handleClick(button:point:)`, `clearCursor()`, `isEnabled`, `setEnabled(_:)`를 제공합니다. 하이라이트와 물결은 기본으로 켜져 있고 스포트라이트와 트레일은 기본으로 꺼져 있습니다. 재생 중인 물결과 트레일 자국은 생성 당시 설정으로 페이드하고, 새 자국부터 변경된 설정을 사용합니다. 트레일 스타일을 전환하면 기존 자국을 지웁니다.

설정은 `Codable`이며 초와 논리 포인트를 단위로 사용합니다. 투명도와 어둡기는 0~1 사이의 값입니다. 색은 `#RRGGBB` 또는 `#RRGGBBAA` 문자열로 지정합니다. `HexColor.parse(_:)`는 `#`이 없는 표기도 허용하고 잘못된 문자열에는 `nil`을 반환합니다. 렌더러는 잘못된 색을 효과의 기본 색으로 표시합니다.

`clearCursor()`를 호출하면 하이라이트가 사라지고, 트레일은 기존 자국을 페이드한 뒤 새 위치에서 다시 시작합니다. 켜진 스포트라이트는 해당 디스플레이를 전체적으로 어둡게 표시합니다. 여러 화면 경계에 걸친 밝은 영역이 필요하면 스포트라이트에 각 화면 기준의 로컬 좌표를 전달합니다. 이때 화면 밖의 좌표도 사용할 수 있습니다.

이 패키지에는 타이머나 디스플레이 링크가 없습니다. 정지 중에는 새 트레일이나 파티클을 생성하지 않으며, 이미 표시 중인 효과는 설정된 페이드나 수명이 끝나면 정지합니다.

```sh
swift build --package-path Packages/HaloEffects
swift test --package-path Packages/HaloEffects
```
