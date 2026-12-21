# MacExplorer — v1 Design Specification

> **Working Name:** `MacExplorer` (Bundle ID: `com.personal.MacExplorer`)
> **Date:** 2026-12-22
> **Status:** Approved (Autonomous execution authorized by user)

---

## 1. Intent & Why

Build a fast, lightweight, native macOS file explorer that brings Windows File Explorer's daily muscle memory to macOS without sacrificing native macOS strengths.

- **Phase 1 (Immediate):** Daily-driver personal Finder replacement on Apple Silicon macOS.
- **Phase 2 (Distribution):** Publish **free on the Mac App Store (MAS)** for macOS users who want Windows File Explorer ergonomics.
- **Core motivation:** Fix Finder's biggest friction points — editable paste-and-open Address Bar, real Cut & Paste (`Cmd+X`/`Cmd+V`), `Enter` to open, `F2` to rename, `Copy as path`, `New File` in right-click menu, and 1-click `Open in Terminal / Editor` — while keeping native Quick Look, Finder Color Tags, Trash, Undo, and `Show in MacExplorer` system integration.

---

## 2. Scope: Goals, Non-Goals, Anti-Goals

### Goals (v1)

1. **Windows-Grade Address Bar (Highest Priority)**
   - Dual-mode bar in the top navigation row: clickable breadcrumb segments by default; switches to an editable text field on click in empty area or `Cmd+L` / `Alt+D`.
   - Clicking a breadcrumb chevron (`>`) opens a dropdown menu of immediate child folders at that level.
   - Pasting a path and pressing `Enter` normalizes common path formats (trim whitespace/newlines, strip outer `"` or `'`, convert `file://` URLs, unescape shell `\ ` escapes when raw path doesn't exist, expand `~`, resolve relative paths against current folder):
     - **Directory** (excluding executable `.app`/`.pkg` bundles) → navigates directly into it.
     - **File (or `.app`/`.pkg` bundle)** → opens immediately with its default macOS app (`NSWorkspace.shared.open`), leaving the current directory unchanged (Windows Explorer behavior).
     - **`Cmd+Enter` in Edit Mode** → reveals the target file by navigating to its parent folder and selecting it.
   - Autocomplete dropdown while typing (`Tab` / `↑` / `↓` to pick).
   - Non-blocking inline error feedback if path does not exist, keeping text selected for quick editing.

2. **Two-Row Top Bar (Windows 11 + QSpace Hybrid)**
   - **Row 1 (Navigation & Address Bar):** Back (`←`), Forward (`→`), Up (`↑`), **wide Address Bar**, Quick Launch buttons (`Open in Terminal`, `Open in Editor`), Quick Filter toggle (`Cmd+F`).
   - **Row 2 (Slim Command Strip):** `+ New` menu (New Folder, Text `.txt`, Markdown `.md`, JSON `.json`, Blank File…), `Cut`, `Copy`, `Paste`, `Rename`, `Share` (includes AirDrop via `NSSharingServicePicker`), `Move to Trash`, `Sort` menu, `View` switch (`List` / `Grid`).

3. **Windows Muscle Memory & Safe File Operations**
   - **Real Cut & Paste (`Cmd+X` / `Cmd+V`):** Dimmed (~50% opacity) visual state on cut items; safe move on paste (atomic copy-then-delete across volumes); `Esc` or a new Copy/Cut cancels cut state. Full interoperability with macOS `NSPasteboard.general`.
   - **Conflict Resolution:** Native modal sheet on collision offering **Keep Both** (`name (2).ext`), **Replace**, **Skip**, plus an **Apply to all** checkbox.
   - **Keyboard Shortcuts:**
     - `Enter` / `Return`: Open selected file(s) or enter folder.
     - `F2`: Inline rename (pre-selects filename stem without extension for files; full name for folders/dotfiles).
     - `Space`: Toggle Quick Look (`QLPreviewPanel`).
     - `Backspace` / `Cmd+↑`: Go up to parent directory (re-selecting the exited folder).
     - `Cmd+[` / `Cmd+]` and `Alt+←` / `Alt+→`: History Back / Forward.
     - `Cmd+C` / `Cmd+X` / `Cmd+V`: Copy / Cut / Paste.
     - `Cmd+Delete` (and forward `Delete`): Move to Trash; `Cmd+Option+Delete`: Permanent delete with confirmation dialog.
     - `Cmd+Z` / `Cmd+Shift+Z`: Undo / Redo for rename, move, copy, create, tag edit, and move-to-Trash.
     - `Cmd+Shift+N`: New Folder (enters inline rename immediately).
     - `Cmd+Shift+C`: Copy as Path.
     - `Cmd+Shift+.`: Toggle hidden files.
     - `Cmd+F`: Focus in-folder Quick Filter bar (`Esc` clears filter and returns focus to file list).
   - **Sorting:** Folders always sorted on top by default (user-toggleable).
   - **Live Refresh:** Real-time filesystem watching (`DispatchSourceFileSystemObject` / `FSEvents`, debounced ~150ms) so external changes appear automatically.

4. **Context Menu & Quick Actions**
   - Open, Open With…, Quick Look
   - Cut, Copy, Paste, Rename
   - **Copy as Path:** Default POSIX path (newline-separated for multi-select), plus submenu variants: `Copy Path (Quoted)` and `Copy Path (Escaped for Shell)`.
   - **New File:** Submenu (`Text (.txt)`, `Markdown (.md)`, `JSON (.json)`, `Blank File…`) — creates unique filename and enters inline rename.
   - **Open in Terminal / Open in Editor:** Configurable preferred apps (auto-detect installed: Terminal.app, iTerm, Ghostty, Warp, Kitty; VS Code, Cursor, Xcode, Zed, Sublime). Uses MAS-safe `NSWorkspace.shared.open([url], withApplicationAt:configuration:)`.
   - **Compress to ZIP:** Pure-Swift MAS-sandbox-safe ZIP archiver using macOS built-in `zlib` (`crc32` + DEFLATE), supporting single files, folders (recursively), and multi-item selections.
   - **Tags submenu:** Toggle macOS Finder Color Tags (`Red`, `Orange`, `Yellow`, `Green`, `Blue`, `Purple`, `Gray`) with Undo support.
   - **Pin / Unpin to Quick Access**, **Share (incl. AirDrop)**, **Get Info**, **Move to Trash**.

5. **Sidebar**
   - **Quick Access (Favorites):** Pinned folders (defaults: Home, Desktop, Downloads, Documents, Pictures, Music), pin/unpin and reorder persisted in `UserDefaults`.
   - **Locations:** iCloud Drive (when available), Macintosh HD, mounted external/network volumes (`/Volumes`). *(AirDrop omitted from Sidebar due to lack of public macOS browser API; exposed via Share button & context menu.)*
   - **Folder Tree:** Expandable Windows "This PC"-style hierarchy with virtual root containing **Home (`~`)** and **Mounted Volumes**, lazily loaded on expand. In MAS sandbox builds, ungranted directories display a lock indicator and prompt `NSOpenPanel` only on explicit click (never spamming modals during tree expansion).
   - **Color Tags:** Clicking a tag filters the **current directory** to items carrying that tag (clicking again clears filter).

6. **System Integration (`Show in "MacExplorer"`)**
   - **macOS Services (`NSServices`, both `Direct` and `AppStore` builds):** Right-click files/folders in Finder — or highlighted path text in any app — → `Show in MacExplorer`.
   - **Finder Sync Extension (`.appex`, `Direct` build only):** Adds `Show in MacExplorer` directly to Finder's top-level context menu without risking MAS App Review rejection for `FIFinderSync` monitoring `/`. Forwards selected paths via `macexplorer://reveal?path=...`.
   - **`NSFileViewer` Support (both builds):** Handles `application(_:open:)`, AppleEvent `kAEReveal` (`misc`/`mvis`), and `macexplorer://reveal?path=...` to bring MacExplorer forward, navigate to parent folder, and select + scroll to target item(s).
     - `Direct` build Settings includes a 1-click toggle for `defaults write -g NSFileViewer -string <bundleID>`.
     - `AppStore` build Settings shows the copyable Terminal command so users can opt in manually while remaining 100% MAS-compliant.

7. **v2-Ready Architecture**
   - Per-pane navigation, selection, history, sorting, view mode, quick filter, tag filter, and directory watcher live inside an independent `@Observable PaneState` so v2 can add Tabs, Dual-Pane, Embedded Terminal, and Drop Stack without rewriting browsing logic.

### Non-Goals (Deferred to v2+)
- Dual-pane split view, tabbed browsing, embedded terminal drawer, Drop Stack shelf.
- Column View (Miller Columns) — v1 ships with **List View** (default) and **Grid View**.
- Global Spotlight tag browsing and recursive subfolder search.
- Built-in remote file clients (FTP/SFTP/S3/WebDAV).
- Batch regex rename, directory diff/sync, archive browsing without extraction.

### Anti-Goals
- Laggy scroll in 10,000+ item folders or high idle RAM.
- Any silent data loss on Cut/Paste or cross-volume move.
- Mac App Store rejection due to private APIs, unsandboxed assumptions in the `AppStore` target, or mutating global `defaults` inside the sandboxed build.

---

## 3. Global Constraints

- **Platform:** macOS only, minimum deployment target **macOS 14.0 (Sonoma)**, Swift 6 / Xcode project generated via `XcodeGen` (`project.yml`).
- **Zero external network dependencies:** Only Apple system frameworks (`Foundation`, `AppKit`, `SwiftUI`, `UniformTypeIdentifiers`, `Quartz`/`QuickLookThumbnailing`, `FinderSync`, `zlib`).
- **Two build schemes from one codebase:**
  - `MacExplorer-Direct` (non-sandboxed, embeds `MacExplorerFinderExtension.appex`, includes in-app `NSFileViewer` toggle).
  - `MacExplorer-AppStore` (`com.apple.security.app-sandbox = true`, `user-selected.read-write = true`, `bookmarks.app-scope = true`, no Finder Sync Extension, MAS-safe `NSServices` + Security-Scoped Bookmarks onboarding).
- **Bundle ID:** `com.personal.MacExplorer` (URL scheme: `macexplorer`).

---

## 4. Approaches Considered

1. **Hybrid SwiftUI + AppKit *(Chosen)*:** SwiftUI for window layout, 2-row top bar, address bar chrome, sidebar, preferences, sheets; AppKit for `NSTableView` (List), `NSCollectionView` (Grid), `QLPreviewPanel` (Quick Look), `NSServices`, AppleEvent `kAEReveal`, and `FinderSync` extension. Best performance, exact Windows keyboard semantics, smallest footprint, cleanest MAS compliance.
2. **Pure SwiftUI *(Rejected)*:** Weak marquee selection, lower performance on large directories, brittle `Enter`/`F2` keyboard focus, still requires AppKit for Quick Look and system hooks.
3. **Tauri v2 *(Rejected)*:** Heavy MAS friction (Security-Scoped Bookmarks, Quick Look, Services, Finder drag-and-drop all require custom Swift/Obj-C native bridges anyway) and higher WebView memory overhead.

---

## 5. Architecture Overview

### 5.1 Targets & Layout
```text
MacExplorer/
├── project.yml                         # XcodeGen spec (Direct + AppStore schemes)
├── Packages/
│   └── MacExplorerCore/                # Pure Swift core package (unit-tested via `swift test`)
│       ├── Package.swift
│       ├── Sources/MacExplorerCore/
│       │   ├── Models/                 # FileItem, SortSpec, FinderTag, CutState, FavoriteItem
│       │   ├── Path/                   # PathNormalizer, PathResolver, BreadcrumbBuilder, PathAutocomplete
│       │   ├── Access/                 # AccessManager protocol, DirectAccessManager, SandboxedAccessManager
│       │   ├── Operations/             # FileOperationService, ConflictResolution, UndoHistory, ZipArchiver, NewFileTemplate
│       │   ├── Watching/               # DirectoryWatcher (DispatchSource + debounce)
│       │   └── State/                  # PaneState, DirectoryLoader, SidebarStore, AppPreferences
│       └── Tests/MacExplorerCoreTests/ # Comprehensive TDD unit & filesystem integration tests
├── Sources/
│   ├── App/                            # MacExplorerApp, AppDelegate (NSServices, kAEReveal, URL scheme), RevealCoordinator
│   ├── Views/
│   │   ├── MainWindowView.swift        # Split view + 2-row top bar + Quick Filter + Status bar
│   │   ├── AddressBar/                 # AddressBarView (breadcrumb + edit mode + autocomplete)
│   │   ├── Toolbar/                    # CommandStripView, QuickLaunchMenu, NewFileMenu
│   │   ├── Sidebar/                    # SidebarView, FolderTreeView, TagSidebarSection
│   │   ├── FileBrowser/                # FileListView (NSTableView), FileGridView (NSCollectionView), QuickLookCoordinator, ContextMenuBuilder
│   │   └── Sheets/                     # ConflictSheetView, SandboxOnboardingView, SettingsView, GetInfoSheetView
│   └── Resources/
│       ├── Info.plist
│       ├── MacExplorer-Direct.entitlements
│       └── MacExplorer-AppStore.entitlements
└── Extensions/
    └── FinderExtension/                # MacExplorerFinderExtension (Direct scheme only)
        ├── FinderSync.swift
        ├── Info.plist
        └── FinderExtension.entitlements
```

### 5.2 Key Behavioral Contracts
- **Address Bar Path Normalization:** Trim → strip matching outer quotes → decode `file://` → fallback shell unescape (`\ `, `\(`, `\)`, etc.) if literal path absent → expand `~` → resolve relative to `pane.currentURL`.
- **Cut/Paste Interop:** `CutState` records `(urls: Set<URL>, pasteboardChangeCount: Int)`. On `Cmd+V`, moves only when `NSPasteboard.general.changeCount == cutState.pasteboardChangeCount`; otherwise performs standard Copy from pasteboard URLs.
- **Conflict Resolution:** Checks destination existence before copy/move; generates unique `Keep Both` names (`stem (2).ext`, `stem (3).ext`, ...); never overwrites without explicit `Replace` choice.
- **Reveal Coordinator:** Single entry point `reveal(urls: [URL], openIfSingleDirectory: Bool)` used by `NSServices`, `macexplorer://reveal?path=...`, `application(_:open:)`, and AppleEvent `kAEReveal`.
