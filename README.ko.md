# ![Cursor Halo](assets/banner/cursor-halo-banner.png)

[English](README.md) · **한국어**

[![최신 릴리스](https://img.shields.io/github/v/release/TrueShine/cursor-halo)](https://github.com/TrueShine/cursor-halo/releases) [![테스트 상태](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml) ![macOS 14 이상](https://img.shields.io/badge/macOS-14%2B-blue?logo=apple)

macOS 메뉴바 앱 — 마우스 커서 하이라이트, 클릭 물결, 스포트라이트, 트레일 효과.

**설치: [docs/INSTALL.md](docs/INSTALL.md)** (최신 버전은 [Releases](https://github.com/TrueShine/cursor-halo/releases/latest)) · 변경 내역: [docs/RELEASE_NOTES.md](docs/RELEASE_NOTES.md)

- 기획: [docs/PLAN.md](docs/PLAN.md)
- 경쟁 조사: [docs/RESEARCH.md](docs/RESEARCH.md)
- M0 기술 검증 실행 방법·체크리스트: [docs/M0-CHECKLIST.md](docs/M0-CHECKLIST.md)

## 빌드·실행

```sh
./scripts/make-app.sh && open build/CursorHalo.app
# 릴리스와 같은 유니버설 빌드: VERSION=0.1.0 UNIVERSAL=1 ./scripts/make-app.sh
```

릴리스는 `v*` 태그 푸시 시 `.github/workflows/release.yml`이 테스트 → 유니버설 빌드 → ad-hoc 서명 → zip·SHA256 → GitHub 릴리스까지 만든다. 본문은 `docs/RELEASE_NOTES.md`의 해당 버전 절.

비공증 ad-hoc 서명이라 다른 Mac에서 처음 열 때 Gatekeeper 경고가 뜬다 — 해결 방법은 [docs/INSTALL.md](docs/INSTALL.md#3-첫-실행--gatekeeper-경고-해결).
macOS 14(Sonoma) 이상 대상이나 Sonoma 실기기 검증은 아직 안 했다.
