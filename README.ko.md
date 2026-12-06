# ![Cursor Halo](assets/banner/cursor-halo-banner.png)

[English](README.md) · **한국어**

[![macOS 14 이상용 최신 릴리스](https://img.shields.io/github/v/release/TrueShine/cursor-halo?filter=v%2A&label=macOS%2014%2B&logo=apple&color=blue)](https://github.com/TrueShine/cursor-halo/releases/latest) [![Windows 11 x64용 최신 릴리스](https://img.shields.io/github/v/release/TrueShine/cursor-halo?filter=windows-v%2A&label=Windows%2011%20x64&color=blue)](https://github.com/TrueShine/cursor-halo/releases?q=Windows) [![테스트 상태](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml)

마우스 커서 하이라이트, 클릭 물결, 스포트라이트, 트레일 효과. macOS에서는 메뉴바 앱으로, Windows 0.1.0부터는 Windows 11 x64의 시스템 트레이 앱으로 동작한다.

## 다운로드

| 플랫폼 | 다운로드 | 설치 |
| --- | --- | --- |
| macOS 14 이상 | [macOS 최신 릴리스](https://github.com/TrueShine/cursor-halo/releases/latest) (v0.1.2) | **[설치 가이드](docs/INSTALL.md)** |
| Windows 11 x64 | [Cursor Halo for Windows 0.1.0](https://github.com/TrueShine/cursor-halo/releases/tag/windows-v0.1.0) | **[Windows 설치 가이드](docs/WINDOWS.md)** (영어) |

Windows 릴리스에는 사용자별 설치기(`CursorHalo-0.1.0-windows-x64-setup.exe`), 휴대용 ZIP(`CursorHalo-0.1.0-windows-x64.zip`), SHA-256 목록(`CursorHalo-0.1.0-windows-x64.sha256`)이 있다. 두 패키지 모두 .NET 런타임을 포함한다. Windows 파일은 서명되지 않았다. 릴리스 패키지는 CI의 Windows Server 2025 x64에서 설치·제거·실행 검사를 통과했다. Windows 11 ARM64 에뮬레이션에서는 같은 Windows 앱 소스로 별도 빌드한 휴대용 x64 패키지만 실행 스모크 테스트를 통과했으며, 공개 파일은 그 환경에서 실행하지 않았다. Windows 11 x64 실기기 검증은 아직 안 했다.

변경 내역(macOS): [docs/RELEASE_NOTES.md](docs/RELEASE_NOTES.md)

- 기획: [docs/PLAN.md](docs/PLAN.md)
- 경쟁 조사: [docs/RESEARCH.md](docs/RESEARCH.md)
- M0 기술 검증 실행 방법·체크리스트: [docs/M0-CHECKLIST.md](docs/M0-CHECKLIST.md)

## macOS 빌드·실행

```sh
./scripts/make-app.sh && open build/CursorHalo.app
# 릴리스와 같은 유니버설 빌드: VERSION=0.1.0 UNIVERSAL=1 ./scripts/make-app.sh
```

릴리스는 `v*` 태그 푸시 시 `.github/workflows/release.yml`이 테스트 → 유니버설 빌드 → ad-hoc 서명 → zip·SHA256 → GitHub 릴리스까지 만든다. 본문은 `docs/RELEASE_NOTES.md`의 해당 버전 절.

비공증 ad-hoc 서명이라 다른 Mac에서 처음 열 때 Gatekeeper 경고가 뜬다 — 해결 방법은 [docs/INSTALL.md](docs/INSTALL.md#3-첫-실행--gatekeeper-경고-해결).
macOS 14(Sonoma) 이상 대상이나 Sonoma 실기기 검증은 아직 안 했다.
