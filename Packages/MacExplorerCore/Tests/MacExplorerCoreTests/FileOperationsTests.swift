import Foundation
import XCTest
@testable import MacExplorerCore

final class FileOperationsTests: XCTestCase {
    private var tempRoot: URL!
    private let service = FileOperationService()

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacExplorerFileOpsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testUniqueNameGeneratorFilesFoldersAndDotfiles() {
        let dir = URL(fileURLWithPath: "/tmp/test-unique", isDirectory: true)

        // Regular file: note.txt -> note (2).txt -> note (3).txt
        let note = dir.appendingPathComponent("note.txt")
        let note2 = dir.appendingPathComponent("note (2).txt")
        let note3 = dir.appendingPathComponent("note (3).txt")

        XCTAssertEqual(
            UniqueNameGenerator.nextAvailableURL(for: note, exists: { _ in false }),
            note
        )
        XCTAssertEqual(
            UniqueNameGenerator.nextAvailableURL(for: note, exists: { $0 == note }),
            note2
        )
        XCTAssertEqual(
            UniqueNameGenerator.nextAvailableURL(for: note, exists: { $0 == note || $0 == note2 }),
            note3
        )

        // Dotfile: .env -> .env (2)
        let dotfile = dir.appendingPathComponent(".env")
        let dotfile2 = dir.appendingPathComponent(".env (2)")
        XCTAssertEqual(
            UniqueNameGenerator.nextAvailableURL(for: dotfile, exists: { $0 == dotfile }),
            dotfile2
        )

        // Folder: Folder -> Folder (2)
        let folder = dir.appendingPathComponent("Folder", isDirectory: true)
        let folder2 = dir.appendingPathComponent("Folder (2)", isDirectory: true)
        XCTAssertEqual(
            UniqueNameGenerator.nextAvailableURL(for: folder, exists: { $0.path == folder.path }).path,
            folder2.path
        )
    }

    func testCopyIntoSameFolderAutoRenamesWithKeepBoth() async throws {
        let fileA = tempRoot.appendingPathComponent("a.txt")
        let originalData = Data("hello world".utf8)
        try originalData.write(to: fileA)

        let promptCalled = LockedFlag()
        let undoOp = try await service.copy(
            items: [fileA],
            to: tempRoot,
            onConflict: { _, _ in
                promptCalled.set()
                return ConflictDecision(action: .replace, applyToAll: false)
            }
        )

        let copiedFile = tempRoot.appendingPathComponent("a (2).txt")
        XCTAssertFalse(promptCalled.value, "Copying into same folder should auto-rename with Keep Both without prompting")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileA.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFile.path))
        XCTAssertEqual(try Data(contentsOf: fileA), originalData)
        XCTAssertEqual(try Data(contentsOf: copiedFile), originalData)
        XCTAssertEqual(undoOp, .copy(created: [copiedFile]))
    }

    func testMoveFolderIntoSelfOrDescendantThrowsCannotMoveIntoSelf() async throws {
        let dir = tempRoot.appendingPathComponent("dir", isDirectory: true)
        let sub = dir.appendingPathComponent("sub", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let marker = sub.appendingPathComponent("keep.txt")
        try Data("precious".utf8).write(to: marker)

        // Move into self
        do {
            _ = try await service.move(
                items: [dir],
                to: dir,
                onConflict: { _, _ in ConflictDecision(action: .replace, applyToAll: false) }
            )
            XCTFail("Expected cannotMoveIntoSelf when moving folder into itself")
        } catch let error as FileOperationError {
            if case .cannotMoveIntoSelf = error {
                // Expected
            } else {
                XCTFail("Expected .cannotMoveIntoSelf, got \(error)")
            }
        }

        // Move into descendant
        do {
            _ = try await service.move(
                items: [dir],
                to: sub,
                onConflict: { _, _ in ConflictDecision(action: .replace, applyToAll: false) }
            )
            XCTFail("Expected cannotMoveIntoSelf when moving folder into descendant")
        } catch let error as FileOperationError {
            if case .cannotMoveIntoSelf = error {
                // Expected
            } else {
                XCTFail("Expected .cannotMoveIntoSelf, got \(error)")
            }
        }

        // Verify directory and contents remain completely untouched
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sub.path))
        XCTAssertEqual(try Data(contentsOf: marker), Data("precious".utf8))
    }

    func testConflictKeepBothReplaceSkipAndApplyToAll() async throws {
        let srcDir = tempRoot.appendingPathComponent("src", isDirectory: true)
        let dstDir = tempRoot.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstDir, withIntermediateDirectories: true)

        // 1. KeepBoth
        let srcKeep = srcDir.appendingPathComponent("keep.txt")
        let dstKeep = dstDir.appendingPathComponent("keep.txt")
        try Data("new".utf8).write(to: srcKeep)
        try Data("old".utf8).write(to: dstKeep)

        _ = try await service.copy(
            items: [srcKeep],
            to: dstDir,
            onConflict: { _, _ in ConflictDecision(action: .keepBoth, applyToAll: false) }
        )
        XCTAssertEqual(try Data(contentsOf: dstKeep), Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: dstDir.appendingPathComponent("keep (2).txt")), Data("new".utf8))

        // 2. Replace
        let srcReplace = srcDir.appendingPathComponent("replace.txt")
        let dstReplace = dstDir.appendingPathComponent("replace.txt")
        try Data("updated".utf8).write(to: srcReplace)
        try Data("stale".utf8).write(to: dstReplace)

        _ = try await service.copy(
            items: [srcReplace],
            to: dstDir,
            onConflict: { _, _ in ConflictDecision(action: .replace, applyToAll: false) }
        )
        XCTAssertEqual(try Data(contentsOf: dstReplace), Data("updated".utf8))

        // 3. Skip
        let srcSkip = srcDir.appendingPathComponent("skip.txt")
        let dstSkip = dstDir.appendingPathComponent("skip.txt")
        try Data("ignored".utf8).write(to: srcSkip)
        try Data("original".utf8).write(to: dstSkip)

        let skipUndo = try await service.copy(
            items: [srcSkip],
            to: dstDir,
            onConflict: { _, _ in ConflictDecision(action: .skip, applyToAll: false) }
        )
        XCTAssertNil(skipUndo)
        XCTAssertEqual(try Data(contentsOf: dstSkip), Data("original".utf8))

        // 4. applyToAll across 3 colliding files invokes handler only once
        var batchSources: [URL] = []
        for idx in 1...3 {
            let name = "batch\(idx).txt"
            let s = srcDir.appendingPathComponent(name)
            let d = dstDir.appendingPathComponent(name)
            try Data("new-\(idx)".utf8).write(to: s)
            try Data("old-\(idx)".utf8).write(to: d)
            batchSources.append(s)
        }

        let counter = LockedCounter()
        _ = try await service.copy(
            items: batchSources,
            to: dstDir,
            onConflict: { _, _ in
                counter.increment()
                return ConflictDecision(action: .replace, applyToAll: true)
            }
        )
        XCTAssertEqual(counter.value, 1)
        for idx in 1...3 {
            let d = dstDir.appendingPathComponent("batch\(idx).txt")
            XCTAssertEqual(try Data(contentsOf: d), Data("new-\(idx)".utf8))
        }
    }

    func testRenameCreateTrashAndUndoRoundTrip() async throws {
        // Create folder & undo
        let (folderURL, createFolderUndo) = try service.createFolder(in: tempRoot, name: "Work")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folderURL.path))

        // Create file inside folder
        let (fileURL, createFileUndo) = try service.createFile(in: folderURL, template: .text, customName: "draft.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Reject invalid rename names
        for bad in ["", "a/b", "a:b", ".", ".."] {
            XCTAssertThrowsError(try service.rename(item: fileURL, to: bad)) { err in
                XCTAssertEqual(err as? FileOperationError, .invalidName(bad))
            }
        }

        // Rename & undo
        let (renamedURL, renameUndo) = try service.rename(item: fileURL, to: "final.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))

        let redoRename = try service.undo(renameUndo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedURL.path))
        _ = try service.undo(redoRename) // redo rename back to final.txt
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))

        // Move & undo
        let destFolder = tempRoot.appendingPathComponent("Archive", isDirectory: true)
        try FileManager.default.createDirectory(at: destFolder, withIntermediateDirectories: true)
        let moveUndo = try await service.move(
            items: [renamedURL],
            to: destFolder,
            onConflict: { _, _ in ConflictDecision(action: .keepBoth, applyToAll: false) }
        )
        let movedURL = destFolder.appendingPathComponent("final.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: movedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedURL.path))

        let unwrappedMoveUndo = try XCTUnwrap(moveUndo)
        _ = try service.undo(unwrappedMoveUndo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: movedURL.path))

        // Trash & undo (restores from Trash!)
        let trashUndo = try service.moveToTrash(items: [renamedURL])
        XCTAssertFalse(FileManager.default.fileExists(atPath: renamedURL.path))

        _ = try service.undo(trashUndo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamedURL.path))

        // Undo createFile (rename back to draft.txt first so createFileUndo path matches)
        _ = try service.rename(item: renamedURL, to: "draft.txt")
        _ = try service.undo(createFileUndo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        // Undo createFolder
        _ = try service.undo(createFolderUndo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folderURL.path))
    }

    func testToggleFinderTagsAndUndo() throws {
        var file = tempRoot.appendingPathComponent("tagged.txt")
        try Data("tags".utf8).write(to: file)

        let undoRed = try service.toggleTag(.red, on: file)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        var values = try file.resourceValues(forKeys: [.tagNamesKey])
        XCTAssertEqual(FinderTag.from(finderTagNames: values.tagNames ?? []), [.red])

        let undoBlue = try service.toggleTag(.blue, on: file)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        values = try file.resourceValues(forKeys: [.tagNamesKey])
        XCTAssertEqual(FinderTag.from(finderTagNames: values.tagNames ?? []), [.red, .blue])

        // Undo blue -> only red remains
        _ = try service.undo(undoBlue)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        values = try file.resourceValues(forKeys: [.tagNamesKey])
        XCTAssertEqual(FinderTag.from(finderTagNames: values.tagNames ?? []), [.red])

        // Undo red -> no tags remain
        _ = try service.undo(undoRed)
        let freshFile = URL(fileURLWithPath: file.path)
        values = try freshFile.resourceValues(forKeys: [.tagNamesKey])
        XCTAssertEqual(FinderTag.from(finderTagNames: values.tagNames ?? []), [])
    }

    func testSetTagPreservesCustomNonColorFinderTags() throws {
        var file = tempRoot.appendingPathComponent("custom-tagged.txt")
        try Data("tags".utf8).write(to: file)
        try (file as NSURL).setResourceValue(["ProjectX", "Blue"], forKey: .tagNamesKey)

        // Enable .red -> preserves ProjectX and Blue
        let addRedUndo = try service.setTag(.red, enabled: true, on: file)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        var rawTags = try file.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        XCTAssertTrue(rawTags.contains("ProjectX"))
        XCTAssertTrue(rawTags.contains("Blue"))
        XCTAssertTrue(rawTags.contains("Red"))

        // Disable .red -> preserves ProjectX and Blue, removes Red
        let removeRedUndo = try service.setTag(.red, enabled: false, on: file)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        rawTags = try file.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        XCTAssertTrue(rawTags.contains("ProjectX"))
        XCTAssertTrue(rawTags.contains("Blue"))
        XCTAssertFalse(rawTags.contains("Red"))

        // Undo disabling .red -> restores Red while still preserving ProjectX
        _ = try service.undo(removeRedUndo)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        rawTags = try file.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        XCTAssertTrue(rawTags.contains("ProjectX"))
        XCTAssertTrue(rawTags.contains("Blue"))
        XCTAssertTrue(rawTags.contains("Red"))

        // Undo adding .red -> back to ProjectX and Blue
        _ = try service.undo(addRedUndo)
        file.removeCachedResourceValue(forKey: .tagNamesKey)
        rawTags = try file.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
        XCTAssertTrue(rawTags.contains("ProjectX"))
        XCTAssertTrue(rawTags.contains("Blue"))
        XCTAssertFalse(rawTags.contains("Red"))
    }

    func testNewFileTemplates() throws {
        let (txt1, _) = try service.createFile(in: tempRoot, template: .text)
        let (txt2, _) = try service.createFile(in: tempRoot, template: .text)
        let (md, _) = try service.createFile(in: tempRoot, template: .markdown)
        let (json, _) = try service.createFile(in: tempRoot, template: .json)
        let (blank, _) = try service.createFile(in: tempRoot, template: .blank)

        XCTAssertEqual(txt1.lastPathComponent, "Untitled.txt")
        XCTAssertEqual(txt2.lastPathComponent, "Untitled (2).txt")
        XCTAssertEqual(md.lastPathComponent, "Untitled.md")
        XCTAssertEqual(json.lastPathComponent, "Untitled.json")
        XCTAssertEqual(blank.lastPathComponent, "Untitled")

        XCTAssertEqual(try Data(contentsOf: txt1), NewFileTemplate.text.defaultContent)
        XCTAssertEqual(try Data(contentsOf: md), NewFileTemplate.markdown.defaultContent)
        XCTAssertEqual(try Data(contentsOf: json), NewFileTemplate.json.defaultContent)
        XCTAssertEqual(try Data(contentsOf: blank), NewFileTemplate.blank.defaultContent)
    }

    func testTrashUndoRedoUndoRoundTrip() throws {
        let fm = FileManager.default
        let file = tempRoot.appendingPathComponent("roundtrip.txt")
        let payload = Data("important payload".utf8)
        try payload.write(to: file)

        // 1. Trash
        let trashUndo = try service.moveToTrash(items: [file])
        XCTAssertFalse(fm.fileExists(atPath: file.path))

        // 2. Undo (restore from Trash)
        let redoTrash = try service.undo(trashUndo)
        XCTAssertTrue(fm.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: file), payload)
        XCTAssertEqual(redoTrash, .copy(created: [file.standardizedFileURL]))

        // 3. Redo (re-trash via FileManager.trashItem)
        let undoAgain = try service.undo(redoTrash)
        XCTAssertFalse(fm.fileExists(atPath: file.path))
        if case let .trash(pairs) = undoAgain {
            XCTAssertEqual(pairs.count, 1)
            XCTAssertEqual(pairs[0].source, file.standardizedFileURL)
        } else {
            XCTFail("Expected .trash inverse after redoing trash, got \(undoAgain)")
        }

        // 4. Undo again (restore second time)
        _ = try service.undo(undoAgain)
        XCTAssertTrue(fm.fileExists(atPath: file.path))
        XCTAssertEqual(try Data(contentsOf: file), payload)
    }

    func testCopyAndMoveRespectTaskCancellation() async throws {
        let fm = FileManager.default
        let srcDir = tempRoot.appendingPathComponent("cancel-src", isDirectory: true)
        let dstDir = tempRoot.appendingPathComponent("cancel-dst", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)

        let fileA = srcDir.appendingPathComponent("a.txt")
        let fileB = srcDir.appendingPathComponent("b.txt")
        try Data("A".utf8).write(to: fileA)
        try Data("B".utf8).write(to: fileB)

        let serviceRef = service

        let copyBox = LockedTaskBox<UndoableOperation?>()
        let (copyReadyStream, copyReadyCont) = AsyncStream<Void>.makeStream()
        let copyTask = Task {
            for await _ in copyReadyStream { break }
            return try await serviceRef.copy(
                items: [fileA, fileB],
                to: dstDir,
                onConflict: { _, _ in ConflictDecision(action: .keepBoth, applyToAll: false) },
                progress: { progress in
                    if progress.completedItems == 0 {
                        copyBox.cancel()
                    }
                }
            )
        }
        copyBox.set(copyTask)
        copyReadyCont.yield()
        copyReadyCont.finish()

        do {
            _ = try await copyTask.value
            XCTFail("Expected FileOperationError.cancelled for cancelled copy task")
        } catch let error as FileOperationError {
            XCTAssertEqual(error, .cancelled)
        }

        let moveSrcA = srcDir.appendingPathComponent("move-a.txt")
        let moveSrcB = srcDir.appendingPathComponent("move-b.txt")
        try Data("MA".utf8).write(to: moveSrcA)
        try Data("MB".utf8).write(to: moveSrcB)

        let moveBox = LockedTaskBox<UndoableOperation?>()
        let (moveReadyStream, moveReadyCont) = AsyncStream<Void>.makeStream()
        let moveTask = Task {
            for await _ in moveReadyStream { break }
            return try await serviceRef.move(
                items: [moveSrcA, moveSrcB],
                to: dstDir,
                onConflict: { _, _ in ConflictDecision(action: .keepBoth, applyToAll: false) },
                progress: { progress in
                    if progress.completedItems == 0 {
                        moveBox.cancel()
                    }
                }
            )
        }
        moveBox.set(moveTask)
        moveReadyCont.yield()
        moveReadyCont.finish()

        do {
            _ = try await moveTask.value
            XCTFail("Expected FileOperationError.cancelled for cancelled move task")
        } catch let error as FileOperationError {
            XCTAssertEqual(error, .cancelled)
        }
    }
}

private final class LockedTaskBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<T, Error>?

    func set(_ task: Task<T, Error>) {
        lock.lock()
        self.task = task
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        let current = task
        lock.unlock()
        current?.cancel()
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func set() {
        lock.lock()
        _value = true
        lock.unlock()
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func increment() {
        lock.lock()
        _value += 1
        lock.unlock()
    }
}
