# ![Cursor Halo](assets/banner/cursor-halo-banner.png)

**English** · [한국어](README.ko.md)

[![Latest release](https://img.shields.io/github/v/release/TrueShine/cursor-halo)](https://github.com/TrueShine/cursor-halo/releases) [![CI status](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml) ![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-blue?logo=apple)

A macOS menu bar app with cursor highlighting, click ripples, a spotlight, and cursor trails.

**[Installation guide](docs/INSTALL.md)** (in Korean) · [Download the latest release](https://github.com/TrueShine/cursor-halo/releases/latest) · [Release notes](docs/RELEASE_NOTES.md)

- [Project plan](docs/PLAN.md)
- [Competitive research](docs/RESEARCH.md)
- [M0 technical validation instructions and checklist](docs/M0-CHECKLIST.md)

## Build and run

```sh
./scripts/make-app.sh && open build/CursorHalo.app
# Universal build, as used for releases: VERSION=0.1.0 UNIVERSAL=1 ./scripts/make-app.sh
```

Pushing a `v*` tag triggers `.github/workflows/release.yml`. It runs the tests, creates a universal build, signs it ad hoc, creates a ZIP archive and its SHA-256 checksum, and publishes the GitHub release. The release description comes from the corresponding version section in `docs/RELEASE_NOTES.md`.

The app uses ad hoc signing without Apple notarization, so Gatekeeper shows a warning the first time you open it on another Mac. See the [first-launch instructions](docs/INSTALL.md#3-첫-실행--gatekeeper-경고-해결) (in Korean).
Cursor Halo targets macOS 14 (Sonoma) or later. Testing on a physical Mac running Sonoma is still pending.
