# WinPath

A native macOS file manager built with SwiftUI and AppKit, bringing Windows Explorer-style path navigation, dual-flavor distribution, and developer-friendly workflows to macOS 14+.

<p align="center">
  <img src="docs/screenshots/path-bar-preview.png" alt="WinPath main window with breadcrumb path bar, sidebar, file list, and preview pane" width="900">
</p>

> **License Notice (Source-Available / Non-Commercial):** WinPath's source code is publicly available under the [PolyForm Noncommercial License 1.0.0](LICENSE). You are welcome to fork, customize, learn from, and use it freely for **personal, non-commercial, or educational purposes**. Commercial use or selling WinPath (or derivative products) is **not permitted** without written permission from the author.

## Features

- **Windows-Style Address Bar:** Clickable breadcrumbs with instant switch to editable path input (`~` expansion, relative paths, and copy-path support).
- **Navigation Sidebar:** Quick Access pinning, Recents, expandable Folder Tree, and mounted Volumes/Drives.
- **Native AppKit File Browser:** Fast List and Grid views with sorting, inline rename, drag-and-drop, cut/copy/paste, conflict resolution sheets, ZIP archiving, and Quick Look (`Space`).
- **Live Preview Pane:** Inspect images, text/code, PDFs, and file metadata side-by-side without leaving the browser.
- **Embedded Terminal *(Direct build)*:** Built-in terminal panel powered by [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) that stays synced with your active folder.
- **Themes & Appearance:** Light, Dark, and custom appearance presets, plus optional Launch at Login.
- **Finder & macOS Integration:** Finder Sync Extension (*Show in WinPath* in Finder toolbar/context menu), macOS Services (*Show in WinPath* / *Show Path in WinPath*), and `winpath://` URL scheme support.
- **100% Private & Offline:** No analytics, no telemetry, no network calls. See [PRIVACY.md](PRIVACY.md).

## Screenshots

<p align="center">
  <img src="docs/screenshots/embedded-terminal.png" alt="WinPath with the embedded terminal panel open below the file list, running git commands in the current folder" width="900">
</p>

| Editable address bar (`⌘L`) | Windows theme, grid view |
|:---:|:---:|
| <img src="docs/screenshots/editable-address-bar.png" alt="Address bar switched to an editable path field" width="440"> | <img src="docs/screenshots/windows-theme-grid.png" alt="Grid view with the Windows theme and an image in the preview pane" width="440"> |
| **Dark mode and folder filter (`⌘F`)** | **Ubuntu theme, cut and paste** |
| <img src="docs/screenshots/dark-mode-filter.png" alt="Dark mode with the folder filter bar open" width="440"> | <img src="docs/screenshots/ubuntu-theme-cut-paste.png" alt="List view with the Ubuntu theme and a cut file shown dimmed" width="440"> |

## Installation

### Homebrew (Direct Build)

```bash
brew install sonnyphamcodelink/tap/winpath
```

### Direct Download

Download the latest signed and notarized `.dmg` from [GitHub Releases](https://github.com/sonnyphamcodelink/WinPath/releases), open it, and drag **WinPath.app** into `/Applications`.

### Build from Source

**Requirements:** macOS 14.0+, Xcode 16.0+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/sonnyphamcodelink/WinPath.git
cd WinPath
make generate
make build
make run
```

To build a Release version and install it into `/Applications`:

```bash
make install
```

To run the core unit test suite:

```bash
make test
```

## Build Flavors

WinPath supports two build schemes defined in `project.yml`:

| Scheme | Sandbox | Embedded Terminal | Finder Extension | Intended Distribution |
|---|---|---|---|---|
| `WinPath-Direct` *(default)* | Off | Included (`SwiftTerm`) | Included | Homebrew Cask, GitHub Releases, local builds |
| `WinPath-AppStore` | On (Security-Scoped Bookmarks) | Excluded | Excluded | Mac App Store |

Public builds default to ad-hoc signing (`CODE_SIGN_IDENTITY = -`) so contributors can build both schemes locally without an Apple Developer account. For custom Apple Developer signing, notarized releases, and Homebrew tap updates, see [docs/RELEASING.md](docs/RELEASING.md).

## Project Structure

- `Sources/` — SwiftUI + AppKit macOS application (`App/`, `Views/`, `Resources/`, `Assets.xcassets/`)
- `Packages/MacExplorerCore/` — Core Swift Package (path engine, directory loading, watching, file operations, ZIP archiver, preferences, access management, and unit tests)
- `Extensions/FinderExtension/` — Finder Sync extension for the Direct build
- `Config/` — Xcode `.xcconfig` files with optional gitignored local signing overrides
- `Packaging/homebrew/` — Homebrew Cask template
- `scripts/` — Local release & notarization scripts

## Privacy

WinPath operates 100% locally on your Mac and collects no data. Read the full policy in [PRIVACY.md](PRIVACY.md).

## Contributing

Forks, customizations, bug reports, and pull requests are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before submitting a pull request.

## Third-Party Notices

WinPath uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) under the MIT License. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License

Copyright © 2026 Son Pham.

Licensed under the **PolyForm Noncommercial License 1.0.0** — see [LICENSE](LICENSE) for full terms.
- **Allowed:** Personal use, hobby projects, academic/educational use, forking, modifying, and sharing non-commercially.
- **Not Allowed:** Selling WinPath or modified versions, or using it for commercial purposes, without separate written permission from the copyright holder.
