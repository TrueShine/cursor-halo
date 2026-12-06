# Cursor Halo

macOS 메뉴바 앱 — 마우스 커서 하이라이트, 클릭 물결, 스포트라이트, 트레일 효과.

- 기획: [docs/PLAN.md](docs/PLAN.md)
- 경쟁 조사: [docs/RESEARCH.md](docs/RESEARCH.md)
- M0 기술 검증 실행 방법·체크리스트: [docs/M0-CHECKLIST.md](docs/M0-CHECKLIST.md)

## 빌드·실행

```sh
./scripts/make-app.sh && open build/CursorHalo.app
```

비공증 ad-hoc 서명이라 다른 Mac에서 처음 열 때 Gatekeeper 경고가 뜬다 — Finder에서 우클릭 → 열기.
macOS 14(Sonoma) 이상 대상이나 Sonoma 실기기 검증은 아직 안 했다.
