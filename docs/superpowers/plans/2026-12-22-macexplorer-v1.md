# MacExplorer v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build MacExplorer v1, a fast native macOS file explorer with Windows File Explorer ergonomics (paste-and-open Address Bar, real Cut/Paste, Windows shortcuts, Copy as Path, New File, Open in Terminal/Editor, `Show in MacExplorer` integration) supporting both `Direct` (personal) and `AppStore` (sandboxed MAS) builds from one codebase.

**Architecture:** Hybrid SwiftUI + AppKit app backed by a pure-Swift local package (`MacExplorerCore`) containing all domain logic, path resolution, file operations, undo history, ZIP archiving, directory watching, sandbox access management, and `@Observable PaneState` (v2-ready for tabs/dual-pane). SwiftUI renders window layout, 2-row top bar, address bar, sidebar, and sheets; AppKit powers `NSTableView` (List), `NSCollectionView` (Grid), `QLPreviewPanel` (Quick Look), `NSServices`, AppleEvent `kAEReveal`, and the Direct-only `FinderSync` extension.

**Tech Stack:** Swift 6, SwiftUI, AppKit, Foundation, UniformTypeIdentifiers, QuickLookThumbnailing, Quartz, FinderSync, system `zlib`, XcodeGen (`project.yml`), XCTest.

**Spec:** `docs/superpowers/specs/2026-12-22-macexplorer-design.md`

## Global Constraints

- Minimum deployment target: **macOS 14.0 (Sonoma)**; build cleanly on local toolchain (Xcode 27.3 / Swift 6.4.4 / macOS 27.3 SDK).
- **Zero external network dependencies:** Use only Apple system frameworks and system `zlib` (no remote SwiftPM URLs).
- **Dual build schemes from one codebase:**
  - `MacExplorer-Direct`: non-sandboxed (`DIRECT_BUILD`), embeds `MacExplorerFinderExtension.appex`, includes in-app `NSFileViewer` toggle.
  - `MacExplorer-AppStore`: App Sandbox enabled (`APPSTORE_BUILD`, `com.apple.security.app-sandbox`, `user-selected.read-write`, `bookmarks.app-scope`), NO Finder Sync Extension, MAS-safe `NSServices` + Security-Scoped Bookmarks.
- Bundle ID: `com.personal.MacExplorer`; URL scheme: `macexplorer`.
- Two-row top bar: Row 1 = `← → ↑` + wide Windows-style Address Bar + Quick Launch (Terminal, Editor) + Quick Filter toggle; Row 2 = slim Command Strip (`+ New`, `Cut`, `Copy`, `Paste`, `Rename`, `Share`, `Trash`, `Sort`, `View`, Hidden files toggle).
- Color Tags v1: display Finder tag dots, assign/remove tags via right-click with Undo, click tag in Sidebar to filter the current directory only.
- Quick Filter (`Cmd+F`): instant in-folder filename filtering only.
- AirDrop exposed via `Share` (`NSSharingServicePicker`), NOT as a Sidebar location.
- Never shell out to `/usr/bin/zip` or `/bin/sh` in core file operations (MAS Sandbox safety).

## Review Focus

1. **Address Bar path edge cases:** Pasting `"quoted"`, `'single-quoted'`, `file://` percent-encoded, `~` home-relative, shell-escaped (`\ `) paths with spaces, or `.app` bundles must resolve cleanly without misclassifying `.app` as a navigable folder or mangling existing literal paths. *(Pinned in Task 1)*
2. **Self-nesting move & same-folder paste:** Moving a directory into itself or its own descendant must be rejected safely without data loss; copying a file into its own parent folder must resolve cleanly via `Keep Both` (`name (2).ext`). *(Pinned in Task 2)*
3. **Stale Cut state after external clipboard change:** Cutting files (`Cmd+X`), then copying something else externally (incrementing `NSPasteboard.changeCount`), then pressing `Cmd+V` must cancel Cut state and NOT move the originally cut items. *(Pinned in Task 2)*
4. **Go-Up re-selection & `F2` rename stem selection:** Pressing `Backspace`/`Cmd+↑` must re-select the exited child folder; `F2` rename must select stem before last dot for regular files (`report.final.pdf` → `report.final`), and full name for dotfiles (`.env`) and directories (`v1.0`). *(Pinned in Task 3 & Task 5)*
5. **AppStore partial sandbox grants:** Expanding the Folder Tree over ungranted directories must mark them locked without throwing/spamming modals, and `SandboxedAccessManager` must match the nearest covering ancestor bookmark without false prefix matches (`/Users/ab` must NOT match `/Users/a`). *(Pinned in Task 3)*

---

## File Structure

- `Packages/MacExplorerCore/Package.swift` — SwiftPM manifest for `MacExplorerCore` + `MacExplorerCoreTests`.
- `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/` — `FileItem.swift`, `SortSpec.swift`, `FinderTag.swift`, `CutState.swift`, `FavoriteItem.swift`, `ViewMode.swift`.
- `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/` — `PathNormalizer.swift`, `PathResolver.swift`, `BreadcrumbBuilder.swift`, `PathAutocomplete.swift`, `PathFormatter.swift`, `RenameSelectionHelper.swift`.
- `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/` — `ConflictResolution.swift`, `UniqueNameGenerator.swift`, `NewFileTemplate.swift`, `ZipArchiver.swift`, `CutPasteCoordinator.swift`, `UndoHistory.swift`, `FileOperationService.swift`.
- `Packages/MacExplorerCore/Sources/MacExplorerCore/Access/` — `AccessManager.swift`, `DirectAccessManager.swift`, `SandboxedAccessManager.swift`.
- `Packages/MacExplorerCore/Sources/MacExplorerCore/Watching/` — `DirectoryWatcher.swift`.
- `Packages/MacExplorerCore/Sources/MacExplorerCore/State/` — `DirectoryLoader.swift`, `PaneState.swift`, `SidebarStore.swift`, `AppPreferences.swift`.
- `project.yml` — XcodeGen specification for `MacExplorer-Direct`, `MacExplorer-AppStore`, and `MacExplorerFinderExtension`.
- `Sources/Resources/` — `Info.plist`, `MacExplorer-Direct.entitlements`, `MacExplorer-AppStore.entitlements`.
- `Sources/App/` — `MacExplorerApp.swift`, `AppDelegate.swift`, `RevealCoordinator.swift`, `ExternalAppLauncher.swift`, `BuildFlavor.swift`.
- `Extensions/FinderExtension/` — `FinderSync.swift`, `Info.plist`, `FinderExtension.entitlements`.
- `Sources/Views/FileBrowser/` — `FileListView.swift`, `FileGridView.swift`, `QuickLookCoordinator.swift`, `ContextMenuBuilder.swift`.
- `Sources/Views/AddressBar/` — `AddressBarView.swift`.
- `Sources/Views/Toolbar/` — `TopNavigationBar.swift`, `CommandStripView.swift`.
- `Sources/Views/Sidebar/` — `SidebarView.swift`, `FolderTreeView.swift`.
- `Sources/Views/Sheets/` — `ConflictSheetView.swift`, `SandboxOnboardingView.swift`, `SettingsView.swift`, `GetInfoSheetView.swift`.
- `Sources/Views/MainWindowView.swift` — Top-level window composition, menu commands, Quick Filter bar, Status Bar, progress popover.

---

### Task 1: Core Package Scaffold, Models, Sorting & Path Engine

**Files:**
- Create: `Packages/MacExplorerCore/Package.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/FinderTag.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/FileItem.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/SortSpec.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/CutState.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/FavoriteItem.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Models/ViewMode.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/PathNormalizer.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/PathResolver.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/BreadcrumbBuilder.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/PathAutocomplete.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/PathFormatter.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Path/RenameSelectionHelper.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/PathEngineTests.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/SortSpecTests.swift`

**Interfaces:**
- Consumes: Apple `Foundation` only.
- Produces:
  - `public enum FinderTag: String, CaseIterable, Codable, Sendable, Identifiable` (cases: `red`, `orange`, `yellow`, `green`, `blue`, `purple`, `gray`; `var finderName: String`, `static func from(finderTagNames: [String]) -> [FinderTag]`)
  - `public struct FileItem: Identifiable, Hashable, Sendable` (`id: URL`, `url: URL`, `name: String`, `isDirectory: Bool`, `isPackage: Bool`, `isHidden: Bool`, `isSymlink: Bool`, `size: Int64?`, `modifiedDate: Date?`, `kindDescription: String`, `tags: [FinderTag]`; computed `var isNavigableDirectory: Bool { isDirectory && !isPackage }`)
  - `public enum SortField: String, CaseIterable, Codable, Sendable` (`name`, `dateModified`, `size`, `kind`)
  - `public struct SortSpec: Equatable, Codable, Sendable` (`field: SortField`, `ascending: Bool`, `foldersOnTop: Bool`; `public func sorted(_ items: [FileItem]) -> [FileItem]`)
  - `public struct CutState: Equatable, Sendable` (`urls: Set<URL>`, `pasteboardChangeCount: Int`)
  - `public struct FavoriteItem: Identifiable, Equatable, Codable, Sendable` (`id: UUID`, `name: String`, `url: URL`, `systemImage: String`)
  - `public enum ViewMode: String, CaseIterable, Codable, Sendable` (`list`, `grid`)
  - `public struct PathNormalizer: Sendable` (`public static func normalize(_ rawInput: String, relativeTo baseURL: URL?, homeDirectory: String = NSHomeDirectory(), fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> String`)
  - `public enum PathResolution: Equatable, Sendable` (`case directory(URL)`, `case launchableFile(URL)`, `case notFound(String)`)
  - `public struct PathResolver: Sendable` (`public static func resolve(_ rawInput: String, relativeTo baseURL: URL?, homeDirectory: String = NSHomeDirectory()) -> PathResolution`)
  - `public struct BreadcrumbSegment: Identifiable, Equatable, Sendable` (`id: URL`, `title: String`, `url: URL`, `isHome: Bool`, `isRoot: Bool`)
  - `public struct BreadcrumbBuilder: Sendable` (`public static func build(for url: URL, homeURL: URL = FileManager.default.homeDirectoryForCurrentUser) -> [BreadcrumbSegment]`)
  - `public struct PathAutocomplete: Sendable` (`public static func suggestions(for rawInput: String, relativeTo baseURL: URL?, homeDirectory: String = NSHomeDirectory(), includeHidden: Bool = false, limit: Int = 12) -> [URL]`)
  - `public enum PathCopyStyle: Sendable` (`posix`, `quoted`, `shellEscaped`)
  - `public struct PathFormatter: Sendable` (`public static func format(_ urls: [URL], style: PathCopyStyle) -> String`)
  - `public struct RenameSelectionHelper: Sendable` (`public static func stemRange(for filename: String, isDirectory: Bool) -> NSRange`)

- [ ] **Step 1: Create `Packages/MacExplorerCore/Package.swift` (swift-tools-version: 6.0, `.macOS(.v14)`, targets `MacExplorerCore` and `MacExplorerCoreTests`).**

- [ ] **Step 2: Write failing tests in `PathEngineTests.swift` and `SortSpecTests.swift`.**
  - `PathEngineTests`:
    - `testNormalizeStripsWhitespaceAndMatchingQuotes`: `"  \"/tmp/my file.txt\" \n"` → `"/tmp/my file.txt"`; `"'/tmp/a'"` → `"/tmp/a"`; mismatched quotes untouched.
    - `testNormalizeFileURL`: `"file:///tmp/My%20File.pdf"` → `"/tmp/My File.pdf"`.
    - `testNormalizeTildeAndRelative`: `"~/Downloads/a.txt"` with `homeDirectory: "/Users/alice"` → `"/Users/alice/Downloads/a.txt"`; `"sub/file.txt"` relative to `/Users/alice/Proj` → `"/Users/alice/Proj/sub/file.txt"`.
    - `testNormalizeShellEscapedFallbackPreservesLiteralBackslash`: unescapes `/tmp/My\ Report\ \(1\).pdf` when literal doesn't exist, keeps literal path when `fileExists` returns true for literal path.
    - `testResolveDirectoryFileAppBundleAndNotFound`: creates temp dir, regular file, fake `Demo.app` directory with `Contents/Info.plist` (or `.app` extension package) and verifies `.directory`, `.launchableFile` (for both regular file and `.app` bundle!), and `.notFound`.
    - `testBreadcrumbBuilderHomeAndRoot`: `/Users/alice/Projects/App` with `homeURL: /Users/alice` produces `[Home, Projects, App]`; `/usr/local/bin` produces `[Macintosh HD (/), usr, local, bin]`.
    - `testPathAutocompletePrefixMatch`: creates temp dir with `alpha`, `alpine.txt`, `beta`, `.hidden` and verifies typing `.../alp` returns `[alpha, alpine.txt]` sorted directories-first, excluding `.hidden` unless `includeHidden: true`.
    - `testPathFormatterStyles`: verifies `.posix`, `.quoted`, `.shellEscaped` for single and multiple URLs with spaces and special chars.
    - `testRenameSelectionHelperStemRanges`: `report.final.pdf` (file) selects `report.final` (0..12); `.env` (file) selects full `.env` (0..4); `v1.0` (directory) selects full `v1.0` (0..4); `README` (no ext) selects full `README` (0..6); unicode `báo cáo.docx` uses UTF-16 `NSRange` accurately.
  - `SortSpecTests`:
    - `testFoldersOnTopAndNaturalCaseInsensitiveOrder`: verifies folders sort before files in both ascending & descending modes when `foldersOnTop == true`, natural ordering `file2.txt` before `file10.txt`, and mixed order when `foldersOnTop == false`.
    - `testSortBySizeDateAndKind`: verifies `.size`, `.dateModified`, `.kind` ascending and descending.

- [ ] **Step 3: Run `swift test` in `Packages/MacExplorerCore` to verify tests fail (RED).**
  - Run: `cd Packages/MacExplorerCore && swift test`
  - Expected: Compilation failure (types not yet implemented).

- [ ] **Step 4: Implement all Task 1 Models and Path files cleanly with Swift 6 strict concurrency compliance (`Sendable`).**
  - Note: For `PathResolver`, treat directories with `.app`, `.pkg`, `.bundle`, `.xcodeproj`, `.xcworkspace`, or `URLResourceValues.isPackage == true` as `.launchableFile(url)` so pasting `/Applications/Safari.app` launches Safari instead of navigating inside `Safari.app/Contents`.

- [ ] **Step 5: Run `cd Packages/MacExplorerCore && swift test` and verify all tests pass with zero warnings (GREEN).**

- [ ] **Step 6: Commit.**
  - `git add Packages/MacExplorerCore && git commit -m "feat(core): add models, sorting, and Windows-style path engine"`

---

### Task 2: File Operations Engine, Cut/Paste, Conflict Resolution, Undo & Pure-Swift ZIP Archiver

**Files:**
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/ConflictResolution.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/UniqueNameGenerator.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/NewFileTemplate.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/ZipArchiver.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/CutPasteCoordinator.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/UndoHistory.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Operations/FileOperationService.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/FileOperationsTests.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/ZipArchiverTests.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/CutPasteCoordinatorTests.swift`

**Interfaces:**
- Consumes: Task 1 (`FileItem`, `FinderTag`, `CutState`).
- Produces:
  - `public enum ConflictAction: Sendable, Equatable` (`keepBoth`, `replace`, `skip`)
  - `public struct ConflictDecision: Sendable, Equatable` (`action: ConflictAction`, `applyToAll: Bool`)
  - `public typealias ConflictPromptHandler = @Sendable (_ source: URL, _ destination: URL) async -> ConflictDecision`
  - `public struct OperationProgress: Sendable, Equatable` (`completedItems: Int`, `totalItems: Int`, `currentItemName: String`)
  - `public struct UniqueNameGenerator: Sendable` (`public static func nextAvailableURL(for desiredURL: URL, exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL`)
  - `public enum NewFileTemplate: String, CaseIterable, Sendable, Identifiable` (`text`, `markdown`, `json`, `blank`; `var displayName: String`, `var defaultFilename: String`, `var defaultContent: Data`)
  - `public struct ZipArchiver: Sendable` (`public static func compress(items: [URL], to archiveURL: URL, progress: (@Sendable (OperationProgress) -> Void)? = nil) throws -> URL`)
  - `public final class CutPasteCoordinator: @unchecked Sendable` (or actor / `@MainActor` class — `@MainActor @Observable public final class CutPasteCoordinator` with `public private(set) var cutState: CutState?`, `func registerCopy()`, `func registerCut(urls: [URL], pasteboardChangeCount: Int)`, `func cancelCut()`, `func isCut(_ url: URL) -> Bool`, `func resolvePasteMode(currentPasteboardChangeCount: Int) -> PasteMode` where `PasteMode` is `.move([URL])` or `.copy`, and `func consumeCutIfMatching(pasteboardChangeCount: Int) -> [URL]?`)
  - `public struct URLPair: Equatable, Sendable` (`public let source: URL`, `public let destination: URL`)
  - `public enum UndoableOperation: Sendable, Equatable` (`rename(from: URL, to: URL)`, `move(pairs: [URLPair])`, `copy(created: [URL])`, `create(created: URL)`, `trash(pairs: [URLPair])`, `tags(url: URL, previous: [String], updated: [String])`)
  - `public enum FileOperationError: Error, LocalizedError, Equatable, Sendable` (`cannotMoveIntoSelf(source: URL, destination: URL)`, `sourceMissing(URL)`, `destinationParentMissing(URL)`, `invalidName(String)`, `cancelled`, `underlying(String)`)
  - `public struct FileOperationService: Sendable`:
    - `public func copy(items: [URL], to destinationDirectory: URL, onConflict: ConflictPromptHandler, progress: (@Sendable (OperationProgress) -> Void)? = nil) async throws -> UndoableOperation?`
    - `public func move(items: [URL], to destinationDirectory: URL, onConflict: ConflictPromptHandler, progress: (@Sendable (OperationProgress) -> Void)? = nil) async throws -> UndoableOperation?`
    - `public func rename(item: URL, to newName: String) throws -> (newURL: URL, undo: UndoableOperation)`
    - `public func createFolder(in directory: URL, name: String = "New Folder") throws -> (url: URL, undo: UndoableOperation)`
    - `public func createFile(in directory: URL, template: NewFileTemplate, customName: String? = nil) throws -> (url: URL, undo: UndoableOperation)`
    - `public func moveToTrash(items: [URL]) throws -> UndoableOperation`
    - `public func permanentlyDelete(items: [URL]) throws`
    - `public func setTags(_ tags: [FinderTag], on url: URL) throws -> UndoableOperation`
    - `public func toggleTag(_ tag: FinderTag, on url: URL) throws -> UndoableOperation`
    - `public func compress(items: [URL], in destinationDirectory: URL) throws -> URL`
    - `public func undo(_ operation: UndoableOperation) throws -> UndoableOperation` (returns redo inverse!)

- [ ] **Step 1: Write failing tests in `FileOperationsTests.swift`, `ZipArchiverTests.swift`, and `CutPasteCoordinatorTests.swift`.**
  - `CutPasteCoordinatorTests`:
    - `testCutThenPasteWithMatchingChangeCountMovesAndClearsCutState`
    - `testCutThenExternalClipboardChangeCancelsCutAndFallsBackToCopy` *(Review Focus #3)*
    - `testCancelCutAndNewCopyClearDimmedState`
  - `FileOperationsTests`:
    - `testUniqueNameGeneratorFilesFoldersAndDotfiles`: `note.txt` → `note (2).txt` → `note (3).txt`; `.env` → `.env (2)`; `Folder` → `Folder (2)`.
    - `testCopyIntoSameFolderAutoRenamesWithKeepBoth`: copies `a.txt` into its own parent folder → creates `a (2).txt` without losing `a.txt` *(Review Focus #2)*.
    - `testMoveFolderIntoSelfOrDescendantThrowsCannotMoveIntoSelf`: moving `/tmp/x/dir` into `/tmp/x/dir` or `/tmp/x/dir/sub` throws `.cannotMoveIntoSelf` and leaves directory untouched *(Review Focus #2)*.
    - `testConflictKeepBothReplaceSkipAndApplyToAll`: tests all 3 actions + `applyToAll` invoking handler only once for 3 colliding files.
    - `testRenameCreateTrashAndUndoRoundTrip`: creates file/folder, renames, moves, trashes, then invokes `undo(_:)` for each and verifies original state restored (including Trash restore!).
    - `testToggleFinderTagsAndUndo`: toggles `.red` and `.blue` on a temp file, verifies `URLResourceValues.tagNames`, then undoes and verifies previous tags restored.
    - `testNewFileTemplates`: creates `.txt`, `.md`, `.json`, `.blank` files with unique naming.
  - `ZipArchiverTests`:
    - `testCompressSingleFileAndVerifyWithUnzip`: compresses a temp text file, runs `/usr/bin/unzip -t` (exit 0) and extracts to a second temp dir verifying byte-identical content.
    - `testCompressNestedFolderAndMultiItems`: compresses nested dirs + empty subfolder + multi-item selection, verifies `/usr/bin/unzip -t` and extracted directory structure & file contents match byte-for-byte.

- [ ] **Step 2: Run `cd Packages/MacExplorerCore && swift test` to verify RED.**

- [ ] **Step 3: Implement all Task 2 files.**
  - `ZipArchiver`: Use `import zlib` (`crc32`, `deflateInit2_` with `-MAX_WBITS` for raw DEFLATE) writing standard PKZIP local file headers + central directory + EOCD (UTF-8 flag `0x0800`, store for empty files/dirs and DEFLATE for non-empty files). Zero shell calls!
  - `FileOperationService.move`: detect cross-volume moves (`volumeIdentifierKey` mismatch) and perform atomic copy-then-delete (only deleting source after copy completes); guard self/descendant moves via standardized path prefix check (`destPath == srcPath || destPath.hasPrefix(srcPath + "/")`).
  - `FileOperationService.rename`: reject empty names, `/`, `:`, `.`, `..`.

- [ ] **Step 4: Run `cd Packages/MacExplorerCore && swift test` to verify all tests pass with zero warnings (GREEN).**

- [ ] **Step 5: Commit.**
  - `git add Packages/MacExplorerCore && git commit -m "feat(core): add file operations, cut/paste coordinator, undo, and pure-Swift ZIP archiver"`

---

### Task 3: AccessManager, DirectoryWatcher, DirectoryLoader, PaneState, SidebarStore & Preferences

**Files:**
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Access/AccessManager.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Access/DirectAccessManager.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Access/SandboxedAccessManager.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/Watching/DirectoryWatcher.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/State/DirectoryLoader.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/State/PaneState.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/State/SidebarStore.swift`
- Create: `Packages/MacExplorerCore/Sources/MacExplorerCore/State/AppPreferences.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/AccessManagerTests.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/PaneStateTests.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/DirectoryWatcherTests.swift`
- Test: `Packages/MacExplorerCore/Tests/MacExplorerCoreTests/SidebarStoreTests.swift`

**Interfaces:**
- Consumes: Task 1 & Task 2 types.
- Produces:
  - `public final class AccessScope: Sendable` (calls cleanup closure on `deinit`)
  - `public protocol AccessManager: Sendable`:
    - `var isSandboxed: Bool { get }`
    - `var supportsAutoFileViewerToggle: Bool { get }`
    - `func hasAccess(to url: URL) -> Bool`
    - `func beginAccess(to url: URL) -> AccessScope?`
    - `func authorizedRoots() -> [URL]`
    - `func storeBookmark(for url: URL) throws`
    - `func removeBookmark(for url: URL)`
  - `public final class DirectAccessManager: AccessManager`
  - `public final class SandboxedAccessManager: AccessManager` (initializable with custom `UserDefaults` + injectable bookmark encoder/resolver closures for clean unit testing; includes `public static func nearestCoveringRoot(for target: URL, in roots: [URL]) -> URL?`)
  - `public final class DirectoryWatcher: @unchecked Sendable` (`init(url: URL, debounceInterval: Duration = .milliseconds(150), onChange: @escaping @Sendable () -> Void)`, `func start()`, `func stop()`)
  - `public struct DirectoryLoader: Sendable` (`public static func loadItems(in directory: URL, includeHidden: Bool) throws -> [FileItem]`)
  - `@MainActor @Observable public final class PaneState` (`public init(initialURL: URL, accessManager: AccessManager = DirectAccessManager(), sortSpec: SortSpec = SortSpec(), viewMode: ViewMode = .list, showHiddenFiles: Bool = false)`):
    - `public private(set) var currentURL: URL`
    - `public private(set) var backStack: [URL]`
    - `public private(set) var forwardStack: [URL]`
    - `public private(set) var allItems: [FileItem]`
    - `public var displayedItems: [FileItem]` (computed: sorted via `sortSpec`, filtered by `quickFilter` case-insensitive substring and `activeTagFilter`)
    - `public var selection: Set<URL>`
    - `public var sortSpec: SortSpec`
    - `public var viewMode: ViewMode`
    - `public var showHiddenFiles: Bool`
    - `public var quickFilter: String`
    - `public var activeTagFilter: FinderTag?`
    - `public var iconSize: Double`
    - `public private(set) var lastError: String?`
    - `public var canGoBack: Bool`, `var canGoForward: Bool`, `var canGoUp: Bool`
    - `public func navigate(to url: URL, recordHistory: Bool = true, selecting: Set<URL> = [])`
    - `public func goBack()`, `public func goForward()`, `public func goUp()` (re-selects exited child folder!)
    - `public func refresh()`
    - `public func toggleTagFilter(_ tag: FinderTag)`
    - `public func toggleHiddenFiles()`
  - `public struct FolderTreeNode: Identifiable, Equatable, Sendable` (`id: URL`, `url: URL`, `name: String`, `isLocked: Bool`, `children: [FolderTreeNode]?`)
  - `@MainActor @Observable public final class SidebarStore` (persisted `favorites: [FavoriteItem]`, `locations: [FavoriteItem]`, `treeRoots: [FolderTreeNode]`, `pin(_ url: URL)`, `unpin(_ url: URL)`, `isPinned(_ url: URL) -> Bool`, `moveFavorite(fromOffsets:toOffset:)`, `loadChildren(of url: URL) -> (children: [FolderTreeNode], isLocked: Bool)`)
  - `@MainActor @Observable public final class AppPreferences` (`preferredTerminalBundleID: String`, `preferredEditorBundleID: String`, `foldersOnTop: Bool`, `showHiddenFiles: Bool`, `defaultViewMode: ViewMode`, `deleteKeyMovesToTrash: Bool`, `static func installedTerminals() -> [ExternalAppOption]`, `static func installedEditors() -> [ExternalAppOption]`)

- [ ] **Step 1: Write failing tests in `AccessManagerTests.swift`, `PaneStateTests.swift`, `DirectoryWatcherTests.swift`, and `SidebarStoreTests.swift`.**
  - `AccessManagerTests`:
    - `testNearestCoveringRootStrictPathBoundary`: `/Users/alice/Docs/a.txt` matches `/Users/alice`; `/Users/alice2/Docs` does **NOT** match `/Users/alice` *(Review Focus #5)*; deeper root `/Users/alice/Docs` wins over `/Users/alice`; `/` covers everything.
    - `testSandboxedAccessManagerBookmarkStoreAndRemove`: uses isolated `UserDefaults(suiteName:)` and mock bookmark encoder/decoder to verify persistence, `hasAccess(to:)`, and `removeBookmark(for:)`.
  - `PaneStateTests`:
    - `testNavigationHistoryBackForwardAndGoUpReselectsExitedChild`: navigates `root → child → grandchild`, calls `goUp()` → `currentURL == child` and `selection == [grandchild]` *(Review Focus #4)*; tests `goBack()` and `goForward()`.
    - `testQuickFilterTagFilterAndHiddenFiles`: verifies case-insensitive `quickFilter`, `toggleTagFilter(.red)` filters to red-tagged items and toggling again clears, `toggleHiddenFiles()` shows/hides dotfiles.
  - `DirectoryWatcherTests`:
    - `testWatcherFiresWhenFileCreatedInDirectory`: creates temp dir, starts `DirectoryWatcher(url:debounceInterval:.milliseconds(50))`, creates a new file inside, awaits expectation (timeout 2s), stops cleanly.
  - `SidebarStoreTests`:
    - `testPinUnpinReorderPersistence`: uses isolated `UserDefaults(suiteName:)`, pins/unpins/reorders favorites, reloads a fresh `SidebarStore` with same suite and verifies persistence.
    - `testLoadChildrenMarksUngrantedDirectoryAsLockedWithoutThrowing`: uses a mock `AccessManager` denying access to a folder → `loadChildren` returns `isLocked: true, children: []` *(Review Focus #5)*.

- [ ] **Step 2: Run `cd Packages/MacExplorerCore && swift test` to verify RED.**

- [ ] **Step 3: Implement all Task 3 files.**

- [ ] **Step 4: Run `cd Packages/MacExplorerCore && swift test` to verify all tests pass with zero warnings (GREEN).**

- [ ] **Step 5: Commit.**
  - `git add Packages/MacExplorerCore && git commit -m "feat(core): add access manager, directory watcher, pane state, sidebar store, and preferences"`

---

### Task 4: XcodeGen Project, Dual Schemes (`Direct` + `AppStore`), App Lifecycle & System Integration (`Show in MacExplorer`)

**Files:**
- Create: `project.yml`
- Create: `Sources/Resources/Info.plist`
- Create: `Sources/Resources/MacExplorer-Direct.entitlements`
- Create: `Sources/Resources/MacExplorer-AppStore.entitlements`
- Create: `Extensions/FinderExtension/FinderSync.swift`
- Create: `Extensions/FinderExtension/Info.plist`
- Create: `Extensions/FinderExtension/FinderExtension.entitlements`
- Create: `Sources/App/BuildFlavor.swift`
- Create: `Sources/App/RevealCoordinator.swift`
- Create: `Sources/App/ExternalAppLauncher.swift`
- Create: `Sources/App/AppDelegate.swift`
- Create: `Sources/App/MacExplorerApp.swift`
- Create: `Sources/Views/MainWindowView.swift` (minimal compilable shell connected to `PaneState` & `RevealCoordinator`, expanded in Tasks 5–7)

**Interfaces:**
- Consumes: `MacExplorerCore` (`PaneState`, `PathNormalizer`, `PathResolver`, `AccessManager`, `DirectAccessManager`, `SandboxedAccessManager`, `AppPreferences`).
- Produces:
  - `enum BuildFlavor` (`static var isAppStore: Bool`, `static func makeAccessManager() -> AccessManager`)
  - `@MainActor @Observable final class RevealCoordinator` (`static let shared`, `func registerHandler(_ handler: @escaping ([URL], Bool) -> Void)`, `func reveal(urls: [URL], openIfSingleDirectory: Bool = false)`, `func handleRevealURLScheme(_ url: URL) -> Bool`, `func handleServiceText(_ text: String) -> Bool`)
  - `struct ExternalAppLauncher` (`static func openFolder(_ url: URL, inAppWithBundleID bundleID: String) -> Bool`, `static func openFile(_ url: URL)`, `static func isDefaultFileViewer() -> Bool`, `static func setAsDefaultFileViewer(_ enabled: Bool) throws` [Direct-only], `static var manualFileViewerCommand: String`)
  - `AppDelegate`: wires `NSApp.servicesProvider`, registers `NSServices` methods (`showInMacExplorer:userData:error:` and `showPathTextInMacExplorer:userData:error:`), registers AppleEvent handler for `kCoreEventClass`/`kAEReveal` (`misc`/`mvis`), handles `application(_:open:)`.
  - Two working Xcode schemes: `MacExplorer-Direct` (bundles `MacExplorerFinderExtension.appex`) and `MacExplorer-AppStore` (sandboxed, no Finder extension).

- [ ] **Step 1: Write `project.yml`, `Info.plist`, entitlements files, and `Extensions/FinderExtension/*`.**
  - In `project.yml`:
    - Local package reference `MacExplorerCore: path: Packages/MacExplorerCore`.
    - `MacExplorer-Direct` target: product `MacExplorer`, `PRODUCT_BUNDLE_IDENTIFIER: com.personal.MacExplorer`, `SWIFT_ACTIVE_COMPILATION_CONDITIONS: DIRECT_BUILD`, `CODE_SIGN_ENTITLEMENTS: Sources/Resources/MacExplorer-Direct.entitlements`, embeds `MacExplorerFinderExtension`.
    - `MacExplorer-AppStore` target: product `MacExplorer`, `PRODUCT_BUNDLE_IDENTIFIER: com.personal.MacExplorer`, `SWIFT_ACTIVE_COMPILATION_CONDITIONS: APPSTORE_BUILD`, `CODE_SIGN_ENTITLEMENTS: Sources/Resources/MacExplorer-AppStore.entitlements`, does NOT embed `MacExplorerFinderExtension`.
    - `MacExplorerFinderExtension` target (`app-extension`, `com.personal.MacExplorer.FinderExtension`, `com.apple.FinderSync`).
    - Set `CODE_SIGN_IDENTITY: "-"` (ad-hoc signing) for local builds so `xcodebuild` succeeds without requiring a Developer Team certificate while remaining ready for MAS signing in Xcode.
  - In `Sources/Resources/Info.plist`:
    - `CFBundleURLTypes` registering `macexplorer` scheme.
    - `NSServices` with two entries:
      1. Menu Title `Show in MacExplorer`, `NSMessage`: `showInMacExplorer`, `NSSendTypes`: `[public.file-url]`.
      2. Menu Title `Show Path in MacExplorer`, `NSMessage`: `showPathTextInMacExplorer`, `NSSendTypes`: `[public.plain-text]`.
    - `CFBundleDocumentTypes` accepting `public.folder` (`LSHandlerRank: Alternate`).

- [ ] **Step 2: Implement `BuildFlavor.swift`, `RevealCoordinator.swift`, `ExternalAppLauncher.swift`, `AppDelegate.swift`, `MacExplorerApp.swift`, and initial `MainWindowView.swift`.**
  - `FinderSync.swift`: observes `/` (or Home + `/Volumes` so Direct users get `Show in MacExplorer` everywhere they browse in Finder), overrides `menu(for:)` to return an `NSMenu` containing `Show in MacExplorer` with SF Symbol icon, and opens `macexplorer://reveal?path=...` with percent-encoded paths for selected items (or `targetedURL` when right-clicking folder background).

- [ ] **Step 3: Generate Xcode project and verify BOTH schemes build cleanly.**
  - Run: `xcodegen generate && xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-Direct -configuration Debug -derivedDataPath .build/DerivedData build && xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-AppStore -configuration Debug -derivedDataPath .build/DerivedData-MAS build`
  - Expected: Both builds succeed (`** BUILD SUCCEEDED **`, exit code 0). Verify `MacExplorer-Direct` embeds `PlugIns/MacExplorerFinderExtension.appex` and `MacExplorer-AppStore` does NOT.

- [ ] **Step 4: Commit.**
  - `git add project.yml Sources Extensions && git commit -m "feat(app): add XcodeGen dual-scheme project, app lifecycle, and Show in MacExplorer integration"`

---

### Task 5: AppKit Core File Views (List View, Grid View), Quick Look & Context Menu

**Files:**
- Create: `Sources/Views/FileBrowser/FileBrowserActions.swift`
- Create: `Sources/Views/FileBrowser/QuickLookCoordinator.swift`
- Create: `Sources/Views/FileBrowser/ContextMenuBuilder.swift`
- Create: `Sources/Views/FileBrowser/FileListView.swift`
- Create: `Sources/Views/FileBrowser/FileGridView.swift`
- Modify: `Sources/Views/MainWindowView.swift` (embed `FileListView` / `FileGridView` switcher)

**Interfaces:**
- Consumes: `MacExplorerCore` (`PaneState`, `FileItem`, `SortSpec`, `FinderTag`, `CutPasteCoordinator`, `NewFileTemplate`, `PathCopyStyle`, `PathFormatter`, `RenameSelectionHelper`), `ExternalAppLauncher`.
- Produces:
  - `@MainActor struct FileBrowserActions`: callbacks injected by window controller (`openItems`, `renameItem`, `cutSelection`, `copySelection`, `pasteHere`, `cancelCut`, `trashSelection`, `permanentlyDeleteSelection`, `createNewFolder`, `createNewFile`, `copyAsPath`, `openInTerminal`, `openInEditor`, `compressSelection`, `toggleTag`, `pinOrUnpin`, `shareItems`, `showGetInfo`, `toggleQuickLook`, `goUp`, `goBack`, `goForward`, `dropURLsOntoFolder`, `triggerInlineRenameRequest`)
  - `@MainActor final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate` (`func toggle(urls: [URL])`, `func updateSelection(urls: [URL])`)
  - `@MainActor struct ContextMenuBuilder` (`static func makeMenu(targetItems: [FileItem], currentDirectory: URL, hasPasteableFiles: Bool, isPinned: (URL) -> Bool, actions: FileBrowserActions) -> NSMenu`)
  - `struct FileListView: NSViewRepresentable` (custom `KeyHandlingTableView: NSTableView` with columns Name/Date Modified/Size/Kind, Finder icons + FinderTag dots, 50% opacity for cut items, inline `F2` rename selecting stem via `RenameSelectionHelper.stemRange`, Windows key bindings `Enter`/`F2`/`Space`/`Backspace`/`Cmd+↑`/`Cmd+Delete`/forward `Delete`/`Esc`, drag-and-drop, right-click `ContextMenuBuilder`, header click sorting).
  - `struct FileGridView: NSViewRepresentable` (custom `KeyHandlingCollectionView: NSCollectionView`, async `QLThumbnailGenerator` LRU cache, `iconSize` scaling, FinderTag dots, 50% opacity for cut items, same keyboard/drag-drop/context-menu contract as `FileListView`).

- [ ] **Step 1: Implement `FileBrowserActions.swift`, `QuickLookCoordinator.swift`, and `ContextMenuBuilder.swift`.**
  - Ensure `ContextMenuBuilder` includes every spec item: Open, Open With… (populated via `NSWorkspace.shared.urlsForApplications(toOpen:)`), Quick Look, Cut/Copy/Paste, Rename, **Copy as Path** (default POSIX + submenu: Quoted, Shell-Escaped), **New File** submenu (`Text (.txt)`, `Markdown (.md)`, `JSON (.json)`, `Blank File…`), Open in Terminal, Open in Editor, Compress to ZIP, Tags submenu (all 7 `FinderTag` colors with checkmarks), Pin/Unpin to Quick Access, Share (`NSSharingServicePicker`), Get Info, Move to Trash.

- [ ] **Step 2: Implement `FileListView.swift` (`NSTableView`) and `FileGridView.swift` (`NSCollectionView`).**
  - Double-click or `Enter` opens selected item(s).
  - `F2` starts inline rename on single selected item, using `RenameSelectionHelper.stemRange(for:isDirectory:)` to highlight the stem in the field editor; `Enter` commits via `actions.renameItem`; `Esc` cancels cleanly.
  - Programmatic `renameRequestURL: URL?` binding allows New Folder / New File / Toolbar Rename to enter inline rename immediately on the newly created/selected row!
  - Rubber-band marquee drag-selection enabled on both views (`allowsMultipleSelection = true`).
  - Drag-and-drop registers `NSPasteboard.PasteboardType.fileURL` for dragging out to Finder/external apps AND dropping onto folders or background (`Option` drag = copy, default same-volume drag = move).

- [ ] **Step 3: Wire `FileListView` & `FileGridView` into `MainWindowView.swift` and verify BOTH schemes build cleanly.**
  - Run: `xcodegen generate && xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-Direct -configuration Debug -derivedDataPath .build/DerivedData build && xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-AppStore -configuration Debug -derivedDataPath .build/DerivedData-MAS build`
  - Expected: Both `** BUILD SUCCEEDED **`, zero errors.

- [ ] **Step 4: Commit.**
  - `git add Sources && git commit -m "feat(ui): add AppKit List/Grid file views, Quick Look, and context menu"`

---

### Task 6: SwiftUI Chrome — Windows-Style Address Bar, Two-Row Top Bar, Sidebar & Status Bar

**Files:**
- Create: `Sources/Views/AddressBar/AddressBarView.swift`
- Create: `Sources/Views/Toolbar/TopNavigationBar.swift`
- Create: `Sources/Views/Toolbar/CommandStripView.swift`
- Create: `Sources/Views/Sidebar/FolderTreeView.swift`
- Create: `Sources/Views/Sidebar/SidebarView.swift`
- Modify: `Sources/Views/MainWindowView.swift`

**Interfaces:**
- Consumes: `MacExplorerCore` (`PaneState`, `BreadcrumbBuilder`, `PathResolver`, `PathAutocomplete`, `SidebarStore`, `FolderTreeNode`, `FinderTag`, `NewFileTemplate`, `SortSpec`, `ViewMode`), Task 5 (`FileBrowserActions`, `FileListView`, `FileGridView`).
- Produces:
  - `struct AddressBarView: View` (`currentURL: URL`, `@Binding isEditing: Bool`, `showHiddenFiles: Bool`, `onNavigateDirectory: (URL) -> Void`, `onLaunchFile: (URL) -> Void`, `onRevealFile: (URL) -> Void`, `onRequestSandboxAccess: (URL) -> Void`, `loadSubfolders: (URL) -> [URL]`).
    - Breadcrumb mode: clickable segments + `>` chevron menus listing child folders + clickable trailing empty area entering Edit Mode.
    - Edit mode: pre-selected POSIX path text field (`NSTextField` wrapper for reliable `Cmd+L` / `Alt+D` focus, select-all, `Enter`, `Cmd+Enter`, `Esc`, `Tab`, `↑`/`↓` autocomplete navigation) + live autocomplete popover + inline non-blocking error toast on `.notFound`.
  - `struct TopNavigationBar: View` (Row 1: `←`, `→`, `↑`, wide `AddressBarView`, Quick Launch Terminal & Editor buttons, Quick Filter toggle button).
  - `struct CommandStripView: View` (Row 2: `+ New` menu, `Cut`, `Copy`, `Paste`, `Rename`, `Share`, `Trash`, `Sort` menu with `Folders on Top` toggle, `List`/`Grid` picker, Hidden files toggle).
  - `struct FolderTreeView: View` (Windows-style lazy-loading tree rooted at Home + Mounted Volumes; locked icon on ungranted MAS folders triggering `onRequestSandboxAccess` only on explicit click).
  - `struct SidebarView: View` (Quick Access with drag-to-reorder & context menu Unpin, Locations: iCloud Drive / Macintosh HD / `/Volumes`, Folder Tree, Color Tags section clicking to filter current directory).
  - Updated `MainWindowView.swift`: `NavigationSplitView` with Sidebar, 2-row top bar, collapsible `Cmd+F` Quick Filter bar, `FileListView`/`FileGridView`, bottom Status Bar (item count, selection count + total size, active tag/filter clear pill, Grid zoom slider), and toolbar progress popover for long operations.

- [ ] **Step 1: Implement `AddressBarView.swift` (with AppKit-backed focusable `PathTextField` for exact `Enter`/`Cmd+Enter`/`Esc`/`Tab`/`↑`/`↓` behavior, breadcrumb chevron menus, autocomplete popover, and error toast).**

- [ ] **Step 2: Implement `TopNavigationBar.swift`, `CommandStripView.swift`, `FolderTreeView.swift`, and `SidebarView.swift`.**

- [ ] **Step 3: Assemble full `MainWindowView.swift` with `NavigationSplitView`, 2-row top bar, Quick Filter bar (`Cmd+F`), Status Bar, and operation progress indicator.**

- [ ] **Step 4: Build BOTH schemes and verify clean compilation.**
  - Run: `xcodegen generate && xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-Direct -configuration Debug -derivedDataPath .build/DerivedData build && xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-AppStore -configuration Debug -derivedDataPath .build/DerivedData-MAS build`
  - Expected: Both `** BUILD SUCCEEDED **`, zero errors.

- [ ] **Step 5: Commit.**
  - `git add Sources && git commit -m "feat(ui): add Windows-style Address Bar, two-row top bar, sidebar, and main window layout"`

---

### Task 7: Sheets (Conflict, Sandbox Onboarding, Settings, Get Info), End-to-End Wiring & Full Verification

**Files:**
- Create: `Sources/Views/Sheets/ConflictSheetView.swift`
- Create: `Sources/Views/Sheets/SandboxOnboardingView.swift`
- Create: `Sources/Views/Sheets/SettingsView.swift`
- Create: `Sources/Views/Sheets/GetInfoSheetView.swift`
- Create: `Sources/App/ExplorerViewModel.swift` (coordinates `PaneState`, `FileOperationService`, `CutPasteCoordinator`, `AccessManager`, `SidebarStore`, `AppPreferences`, `UndoManager`, conflict sheet continuation, progress popover, and `RevealCoordinator`)
- Modify: `Sources/Views/MainWindowView.swift`
- Modify: `Sources/App/MacExplorerApp.swift` (add macOS menu bar `Commands` for `Cmd+L`, `Alt+D`, `Cmd+F`, `Cmd+Z`, `Cmd+Shift+Z`, `Cmd+Shift+.`, `Cmd+Shift+N`, `Cmd+Shift+C`, `Cmd+[`, `Cmd+]`, `Cmd+↑`, `Cmd+C/X/V`, `Cmd+Delete`, and Settings scene `Cmd+,`)

**Interfaces:**
- Consumes: All of `MacExplorerCore` + Tasks 4–6 views.
- Produces: Complete, fully-wired runnable `MacExplorer.app` for both `MacExplorer-Direct` and `MacExplorer-AppStore` schemes.

- [ ] **Step 1: Implement `ConflictSheetView.swift`, `SandboxOnboardingView.swift`, `SettingsView.swift`, and `GetInfoSheetView.swift`.**
  - `ConflictSheetView`: displays source & destination names/sizes/dates, `Keep Both`, `Replace`, `Skip`, and `Apply to all` toggle.
  - `SandboxOnboardingView`: shown on first launch in `AppStore` build when `authorizedRoots()` is empty; offers buttons to grant Home (`~`) or choose custom folder via `NSOpenPanel`.
  - `SettingsView`:
    - General: `Folders on top`, `Show hidden files`, `Default View (List/Grid)`, `Delete key moves to Trash`.
    - External Apps: Preferred Terminal & Preferred Editor pickers populated via `AppPreferences.installedTerminals()` / `installedEditors()`.
    - System Integration (`Show in MacExplorer`):
      - `Direct` build: 1-click `Set as Default File Viewer (NSFileViewer)` toggle + button to open System Settings → Extensions to enable `MacExplorerFinderExtension`.
      - `AppStore` build: displays copyable `defaults write -g NSFileViewer -string com.personal.MacExplorer` command (never executes it automatically!) + Authorized Folders management list (add/remove Security-Scoped Bookmarks) + `Services > Show in MacExplorer` guide.
  - `GetInfoSheetView`: displays icon, name, full POSIX path with 1-click Copy button, kind, size (computes folder size asynchronously), created/modified dates, POSIX permissions, and interactive Finder Color Tags toggles.

- [ ] **Step 2: Implement `ExplorerViewModel.swift` and wire every action, sheet, `UndoManager`, `RevealCoordinator`, and menu bar `Commands` cleanly in `MainWindowView.swift` & `MacExplorerApp.swift`.**
  - Ensure `Cut/Paste` integrates with real `NSPasteboard.general` (`writeObjects([url as NSURL])` and `readObjects(forClasses: [NSURL.self])`), syncing `pasteboardChangeCount` with `CutPasteCoordinator`.
  - Ensure long file operations (>300ms) show progress popover with cancellation support.
  - Ensure Address Bar `onRequestSandboxAccess` opens pre-targeted `NSOpenPanel`, saves bookmark via `AccessManager.storeBookmark(for:)`, and retries navigation/launch.

- [ ] **Step 3: Full Verification Suite:**
  1. Run unit tests: `cd Packages/MacExplorerCore && swift test` → all tests pass, 0 failures.
  2. Regenerate & build BOTH schemes:
     - `xcodegen generate`
     - `xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-Direct -configuration Debug -derivedDataPath .build/DerivedData build`
     - `xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer-AppStore -configuration Debug -derivedDataPath .build/DerivedData-MAS build`
  3. Inspect built `.app` bundles:
     - Verify `MacExplorer-Direct` contains `Contents/PlugIns/MacExplorerFinderExtension.appex`, `NSServices`, and `macexplorer` URL scheme in `Info.plist`.
     - Verify `MacExplorer-AppStore` does NOT contain `PlugIns/MacExplorerFinderExtension.appex`, HAS `com.apple.security.app-sandbox` entitlement signed, and HAS `NSServices` + `macexplorer` URL scheme.

- [ ] **Step 4: Commit.**
  - `git add Sources Packages project.yml && git commit -m "feat(app): complete sheets, view model wiring, menu commands, and dual-scheme verification"`
