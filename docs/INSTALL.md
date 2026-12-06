# Cursor Halo 설치 안내

macOS 14(Sonoma) 이상, Apple Silicon·Intel Mac 모두 지원하는 유니버설 앱이다.

## 1. 다운로드

[Releases](https://github.com/TrueShine/cursor-halo/releases/latest) 페이지에서 `CursorHalo-0.1.0.zip`처럼 버전이 붙은 zip 파일을 받는다(아래 예시는 0.1.0 기준이니 받은 버전으로 바꿔 쓴다).

받은 파일이 손상되지 않았는지 확인하고 싶으면 같은 페이지의 `CursorHalo-0.1.0.zip.sha256`도 받아 같은 폴더에서 확인한다.

```sh
cd ~/Downloads
shasum -a 256 -c CursorHalo-0.1.0.zip.sha256   # "OK" 가 나오면 정상
```

## 2. 압축 해제 후 응용 프로그램 폴더로 이동

1. 다운로드 폴더에서 `CursorHalo-0.1.0.zip`을 더블클릭하면 `CursorHalo.app`이 생긴다.
2. `CursorHalo.app`을 Finder 사이드바의 **응용 프로그램** 폴더로 끌어다 놓는다.

## 3. 첫 실행 — Gatekeeper 경고 해결

Cursor Halo는 Apple 공증(notarization)을 받지 않은 앱이라, 처음 열면 *"Apple은 'CursorHalo'에 Mac을 손상시키거나 개인정보를 침해할 수 있는 악성 코드가 없음을 확인할 수 없습니다"* 같은 경고가 뜨고 열리지 않는다. 아래 둘 중 하나로 **한 번만** 허용하면 이후로는 그냥 열린다.

### 방법 A — 시스템 설정에서 허용

1. 응용 프로그램 폴더에서 `CursorHalo.app`을 더블클릭한다. 경고가 뜨면 **완료**(또는 **확인**)를 눌러 닫는다.
2. **시스템 설정 > 개인정보 보호 및 보안**을 연다.
3. 아래쪽 **보안** 항목에 *"'CursorHalo'이(가) 차단되었습니다"* 문구와 함께 있는 **그래도 열기**를 누른다.
4. 암호(또는 Touch ID)로 확인하고, 다시 뜨는 창에서 **그래도 열기**를 누른다.

### 방법 B — 터미널에서 격리 속성 제거

```sh
xattr -dr com.apple.quarantine /Applications/CursorHalo.app
```

그다음 `CursorHalo.app`을 평소처럼 더블클릭한다.

실행되면 메뉴바에 `◎` 아이콘이 생긴다. Dock 아이콘은 없다. Cursor Halo는 손쉬운 사용·입력 모니터링·화면 기록 권한을 요구하지 않는다.

## 4. Zoom에서 쓸 때 — 화면 전체 공유

Zoom에서 효과가 상대에게 보이려면 **공유 > 화면(데스크톱) 전체**를 선택해야 한다. **특정 앱 창**만 공유하면 Cursor Halo 오버레이가 공유 화면에 나오지 않는다.

발표 예: 화면 전체 공유 시작 → `⌃⌥2`(발표 프리셋) → 필요할 때 `⌃⌥S`(스포트라이트) → 끝나면 `⌃⌥A`(전체 끄기).

## 5. 제거

1. **로그인 시 실행**을 켰다면 먼저 `설정… (⌘,)` > 일반 탭에서 끈다. 남아 있으면 **시스템 설정 > 일반 > 로그인 항목**에서 Cursor Halo를 지운다.
2. 메뉴바 `◎` 아이콘 > **종료 (⌘Q)**.
3. 응용 프로그램 폴더의 `CursorHalo.app`을 휴지통으로 옮긴다.
4. 저장된 설정·프리셋까지 지우려면 터미널에서 실행한다.

```sh
defaults delete com.trueshine.cursorhalo
```
