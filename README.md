# ![Cursor Halo](assets/banner/cursor-halo-banner.png)

**English** · [한국어](README.ko.md)

[![Latest macOS release for macOS 14 or later](https://img.shields.io/github/v/release/TrueShine/cursor-halo?filter=v%2A&label=macOS%2014%2B&logo=apple&color=blue)](https://github.com/TrueShine/cursor-halo/releases/latest) [![Latest Windows release for Windows 11 x64](https://img.shields.io/github/v/release/TrueShine/cursor-halo?filter=windows-v%2A&label=Windows%2011%20x64&color=blue)](https://github.com/TrueShine/cursor-halo/releases?q=Windows) [![CI status](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/TrueShine/cursor-halo/actions/workflows/build.yml)

Cursor highlighting, click ripples, a spotlight, and cursor trails. Cursor Halo runs as a menu bar app on macOS and, from Windows 0.1.0, as a system tray app on Windows 11 x64.

## Download

| Platform | Download | Installation |
| --- | --- | --- |
| macOS 14 or later | [Latest macOS release](https://github.com/TrueShine/cursor-halo/releases/latest) (v0.1.2) | **[Installation guide](docs/INSTALL.md)** (in Korean) |
| Windows 11 x64 | [Cursor Halo for Windows 0.1.0](https://github.com/TrueShine/cursor-halo/releases/tag/windows-v0.1.0) | **[Windows installation guide](docs/WINDOWS.md)** |

The Windows release has a per-user installer (`CursorHalo-0.1.0-windows-x64-setup.exe`), a portable ZIP (`CursorHalo-0.1.0-windows-x64.zip`), and a SHA-256 manifest (`CursorHalo-0.1.0-windows-x64.sha256`). Both packages include the .NET runtime. The Windows files are unsigned. The release packages passed installation, removal, and startup checks on Windows Server 2025 x64 in CI. On Windows 11 ARM64 under emulation, only a separately built portable x64 package from the same Windows app sources passed a launch smoke test; the published files were not run there. Testing on physical Windows 11 x64 hardware is still pending.

[macOS release notes](docs/RELEASE_NOTES.md) (in Korean)

- [Project plan](docs/PLAN.md)
- [Competitive research](docs/RESEARCH.md)
- [M0 technical validation instructions and checklist](docs/M0-CHECKLIST.md)

## Build and run on macOS

```sh
./scripts/make-app.sh && open build/CursorHalo.app
# Universal build, as used for releases: VERSION=0.1.0 UNIVERSAL=1 ./scripts/make-app.sh
```

Pushing a `v*` tag triggers `.github/workflows/release.yml`. It runs the tests, creates a universal build, signs it ad hoc, creates a ZIP archive and its SHA-256 checksum, and publishes the GitHub release. The release description comes from the corresponding version section in `docs/RELEASE_NOTES.md`.

The app uses ad hoc signing without Apple notarization, so Gatekeeper shows a warning the first time you open it on another Mac. See the [first-launch instructions](docs/INSTALL.md#3-첫-실행--gatekeeper-경고-해결) (in Korean).
Cursor Halo targets macOS 14 (Sonoma) or later. Testing on a physical Mac running Sonoma is still pending.
