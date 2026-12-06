# Windows 11용 Cursor Halo 설치 안내

[English](WINDOWS.md) · **한국어**

Cursor Halo 0.1.0의 Windows 버전은 Windows 11 x64용이다. 설치 파일과 휴대용 ZIP에 모두 .NET 10 데스크톱 런타임이 포함되어 있어 .NET을 따로 설치할 필요가 없다.

## 다운로드

[Cursor Halo for Windows 0.1.0 릴리스](https://github.com/TrueShine/cursor-halo/releases/tag/windows-v0.1.0)에서 다음 파일을 받을 수 있다.

- 사용자별 설치 파일 [`CursorHalo-0.1.0-windows-x64-setup.exe`](https://github.com/TrueShine/cursor-halo/releases/download/windows-v0.1.0/CursorHalo-0.1.0-windows-x64-setup.exe)
- 휴대용 ZIP [`CursorHalo-0.1.0-windows-x64.zip`](https://github.com/TrueShine/cursor-halo/releases/download/windows-v0.1.0/CursorHalo-0.1.0-windows-x64.zip)
- SHA-256 목록 [`CursorHalo-0.1.0-windows-x64.sha256`](https://github.com/TrueShine/cursor-halo/releases/download/windows-v0.1.0/CursorHalo-0.1.0-windows-x64.sha256)

이 릴리스의 앱과 설치 파일에는 디지털 서명이 없다. Windows에서 게시자를 확인할 수 없다는 경고가 표시될 수 있다. 실행 여부는 Windows 보안 안내와 소속 조직의 기기 정책에 따른다.

## SHA-256 확인 (선택)

같은 릴리스의 `.sha256` 파일을 텍스트 편집기로 연다. 다운로드 폴더에서 PowerShell을 열고 받은 파일에 해당하는 줄을 실행한 뒤, 출력의 `Hash` 값이 목록에서 파일명이 같은 줄의 값과 일치하는지 확인한다. 값이 다르면 파일을 실행하지 말고 공식 릴리스에서 다시 받는다.

```powershell
Get-FileHash -Algorithm SHA256 -Path '.\CursorHalo-0.1.0-windows-x64-setup.exe'
Get-FileHash -Algorithm SHA256 -Path '.\CursorHalo-0.1.0-windows-x64.zip'
```

SHA-256은 다운로드한 파일이 목록에 기록된 파일과 같은지 확인한다. 게시자는 신뢰할 수 있는 Authenticode 서명이 있을 때 확인할 수 있다. 설치 파일의 서명 상태는 아래 명령으로 확인할 수 있으며, 이 릴리스에서는 `NotSigned`로 표시된다.

```powershell
Get-AuthenticodeSignature '.\CursorHalo-0.1.0-windows-x64-setup.exe'
```

## 설치 및 실행

- **사용자별 설치.** `CursorHalo-0.1.0-windows-x64-setup.exe`를 실행한다. 기본 설치 위치는 `%LOCALAPPDATA%\Programs\Cursor Halo`이며, 현재 Windows 사용자 계정에 설치된다. 설치가 끝나면 시작 메뉴에서 **Cursor Halo**를 연다.
- **휴대용 ZIP.** `CursorHalo-0.1.0-windows-x64.zip`의 압축을 폴더에 모두 풀고 그 폴더에서 `CursorHalo.Windows.exe`를 실행한다. 함께 풀린 파일은 실행 파일과 같은 폴더에 둔다.

실행하면 작업 표시줄 오른쪽의 시스템 트레이에 Cursor Halo 아이콘이 나타난다. 아이콘을 마우스 오른쪽 버튼으로 클릭하고 **Settings…**를 선택하면 설정을 열 수 있다.

## 제거

로그인 시 실행을 켰다면 먼저 **Settings… → General**에서 **Start at sign-in**을 끄고 **Apply and save**를 누른다. 시스템 트레이의 Cursor Halo 메뉴에서 **Exit**를 선택해 앱을 종료한 뒤, 사용한 방식에 따라 제거한다.

- **사용자별 설치.** Windows의 **설정 → 앱 → 설치된 앱**에서 **Cursor Halo**를 찾아 **제거**를 선택한다.
- **휴대용 ZIP.** 압축을 푼 폴더를 삭제한다.

## 문제 해결

- **아이콘이 보이지 않는다.** 작업 표시줄 오른쪽의 숨겨진 아이콘 표시 화살표를 누르고 Cursor Halo가 있는지 확인한다.
- **휴대용 앱이 실행되지 않는다.** ZIP 안에서 바로 실행했다면 파일을 모두 압축 해제한 뒤 그 폴더에서 `CursorHalo.Windows.exe`를 실행한다.
- **커서 효과가 보이지 않는다.** 트레이 메뉴의 **Enable effects**가 켜져 있는지 확인한다. 다른 모니터에만 효과가 표시된다면 **Settings… → General → Show effects on**에서 모니터를 선택하거나 **All monitors**를 선택한 뒤 **Apply and save**를 누른다.

## 릴리스 검증 범위

공개 패키지는 CI의 Windows Server 2025 x64 환경에서 설치·제거·실행 검사를 통과했다. Windows 11 ARM64 에뮬레이션에서는 같은 앱 소스로 별도 빌드한 휴대용 x64 ZIP의 실행만 확인했다. 해당 ARM64 검사에는 공개 패키지가 포함되지 않았다. Windows 11 x64 실기기, 실제 마우스 입력, 서로 다른 배율을 사용하는 모니터 조합은 이번 릴리스의 검증 범위에 포함되지 않았다.

개발 및 배포 절차는 영어 가이드의 [Windows CI](WINDOWS.md#windows-ci)와 [릴리스 검증 및 게시](WINDOWS.md#first-release-and-verification-status)를 참고한다.
