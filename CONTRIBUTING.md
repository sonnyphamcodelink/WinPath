# Contributing to WinPath

Thank you for your interest in contributing to WinPath!

## Prerequisites

- macOS 14.0 (Sonoma) or newer
- Xcode 16.0 or newer
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`

## Getting Started

```bash
git clone https://github.com/sonnyphamcodelink/WinPath.git
cd WinPath
make generate
make test
make build
```

You do **not** need an Apple Developer account to build and run WinPath locally. Public builds use ad-hoc signing by default.

### Useful `make` Targets

- `make generate` — Regenerate `WinPath.xcodeproj` from `project.yml`
- `make test` — Run `MacExplorerCore` unit tests (`swift test`)
- `make build` — Build `WinPath-Direct` (Debug)
- `make build-release` — Build `WinPath-Direct` (Release)
- `make build-appstore` — Build `WinPath-AppStore` (sandboxed Debug)
- `make run` — Build and launch `WinPath.app`

## Pull Request Guidelines

- Keep changes focused and well-scoped.
- Run `make test`, `make build`, and `make build-appstore` before submitting a PR.
- Do not commit `WinPath.xcodeproj`, personal Apple Team IDs, `Config/Local.xcconfig`, `.env.release.local`, or `Sources/Resources/ExportOptions-*.plist`.
- Update documentation if your change affects user-visible behavior or build steps.

## Contributor License Agreement (CLA)

WinPath is source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE) for personal, non-commercial, and educational use, while the author also distributes official builds (including on the Mac App Store).

By submitting a pull request, patch, or other contribution to this repository, you confirm that:

1. You have the right to submit the contribution.
2. You grant the project copyright holder (**Son Pham**) a perpetual, worldwide, non-exclusive, royalty-free, irrevocable license to use, modify, reproduce, distribute, and sublicense your contribution as part of WinPath under both the [PolyForm Noncommercial License 1.0.0](LICENSE) and any separate distribution or commercial terms (such as Mac App Store distribution).
