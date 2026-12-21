import Foundation

public enum FileOperationError: Error, LocalizedError, Equatable, Sendable {
    case cannotMoveIntoSelf(source: URL, destination: URL)
    case sourceMissing(URL)
    case destinationParentMissing(URL)
    case invalidName(String)
    case cancelled
    case underlying(String)

    public var errorDescription: String? {
        switch self {
        case let .cannotMoveIntoSelf(source, destination):
            "Cannot move \"\(source.lastPathComponent)\" into \"\(destination.lastPathComponent)\" because it is the same folder or a subfolder."
        case let .sourceMissing(url):
            "The item \"\(url.lastPathComponent)\" could not be found."
        case let .destinationParentMissing(url):
            "The destination folder \"\(url.path)\" does not exist."
        case let .invalidName(name):
            "The name \"\(name)\" is not valid."
        case .cancelled:
            "The operation was cancelled."
        case let .underlying(message):
            message
        }
    }
}

public struct FileOperationService: Sendable {
    public init() {}

    public func copy(
        items: [URL],
        to destinationDirectory: URL,
        onConflict: ConflictPromptHandler,
        progress: (@Sendable (OperationProgress) -> Void)? = nil
    ) async throws -> UndoableOperation? {
        let fm = FileManager.default
        let destDir = destinationDirectory.standardizedFileURL
        guard fm.fileExists(atPath: destDir.path) else {
            throw FileOperationError.destinationParentMissing(destinationDirectory)
        }

        var createdURLs: [URL] = []
        var rememberedAction: ConflictAction?
        let total = items.count

        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                throw FileOperationError.cancelled
            }
            let source = item.standardizedFileURL
            guard fm.fileExists(atPath: source.path) else {
                throw FileOperationError.sourceMissing(item)
            }

            if isSelfOrDescendant(source: source, destinationDirectory: destDir) {
                throw FileOperationError.cannotMoveIntoSelf(source: item, destination: destinationDirectory)
            }

            progress?(OperationProgress(
                completedItems: index,
                totalItems: total,
                currentItemName: source.lastPathComponent
            ))

            var isDir: ObjCBool = false
            fm.fileExists(atPath: source.path, isDirectory: &isDir)

            let desiredDest = destDir.appendingPathComponent(source.lastPathComponent, isDirectory: isDir.boolValue)
            let targetURL: URL
            var shouldReplace = false

            if source.path == desiredDest.path {
                // Copying an item into its own parent folder always auto-renames via Keep Both
                targetURL = UniqueNameGenerator.nextAvailableURL(for: desiredDest)
            } else if fm.fileExists(atPath: desiredDest.path) {
                let action: ConflictAction
                if let remembered = rememberedAction {
                    action = remembered
                } else {
                    let decision = await onConflict(source, desiredDest)
                    if Task.isCancelled {
                        throw FileOperationError.cancelled
                    }
                    action = decision.action
                    if decision.applyToAll {
                        rememberedAction = decision.action
                    }
                }

                switch action {
                case .keepBoth:
                    targetURL = UniqueNameGenerator.nextAvailableURL(for: desiredDest)
                case .replace:
                    targetURL = desiredDest
                    shouldReplace = true
                case .skip:
                    continue
                }
            } else {
                targetURL = desiredDest
            }

            if shouldReplace {
                try performAtomicReplaceCopy(from: source, to: targetURL, isDirectory: isDir.boolValue)
            } else {
                try fm.copyItem(at: source, to: targetURL)
            }
            createdURLs.append(targetURL)
        }

        progress?(OperationProgress(
            completedItems: total,
            totalItems: total,
            currentItemName: items.last?.lastPathComponent ?? ""
        ))

        return createdURLs.isEmpty ? nil : .copy(created: createdURLs)
    }

    public func move(
        items: [URL],
        to destinationDirectory: URL,
        onConflict: ConflictPromptHandler,
        progress: (@Sendable (OperationProgress) -> Void)? = nil
    ) async throws -> UndoableOperation? {
        let fm = FileManager.default
        let destDir = destinationDirectory.standardizedFileURL
        guard fm.fileExists(atPath: destDir.path) else {
            throw FileOperationError.destinationParentMissing(destinationDirectory)
        }

        var movedPairs: [URLPair] = []
        var rememberedAction: ConflictAction?
        let total = items.count

        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                throw FileOperationError.cancelled
            }
            let source = item.standardizedFileURL
            guard fm.fileExists(atPath: source.path) else {
                throw FileOperationError.sourceMissing(item)
            }

            if isSelfOrDescendant(source: source, destinationDirectory: destDir) {
                throw FileOperationError.cannotMoveIntoSelf(source: item, destination: destinationDirectory)
            }

            progress?(OperationProgress(
                completedItems: index,
                totalItems: total,
                currentItemName: source.lastPathComponent
            ))

            var isDir: ObjCBool = false
            fm.fileExists(atPath: source.path, isDirectory: &isDir)

            let desiredDest = destDir.appendingPathComponent(source.lastPathComponent, isDirectory: isDir.boolValue)

            // Moving an item into its own parent folder is a no-op
            if source.path == desiredDest.path {
                continue
            }

            let targetURL: URL
            var shouldReplace = false
            if fm.fileExists(atPath: desiredDest.path) {
                let action: ConflictAction
                if let remembered = rememberedAction {
                    action = remembered
                } else {
                    let decision = await onConflict(source, desiredDest)
                    if Task.isCancelled {
                        throw FileOperationError.cancelled
                    }
                    action = decision.action
                    if decision.applyToAll {
                        rememberedAction = decision.action
                    }
                }

                switch action {
                case .keepBoth:
                    targetURL = UniqueNameGenerator.nextAvailableURL(for: desiredDest)
                case .replace:
                    targetURL = desiredDest
                    shouldReplace = true
                case .skip:
                    continue
                }
            } else {
                targetURL = desiredDest
            }

            if shouldReplace {
                try performAtomicReplaceMove(from: source, to: targetURL, isDirectory: isDir.boolValue)
            } else {
                try performMove(from: source, to: targetURL)
            }
            movedPairs.append(URLPair(source: source, destination: targetURL))
        }

        progress?(OperationProgress(
            completedItems: total,
            totalItems: total,
            currentItemName: items.last?.lastPathComponent ?? ""
        ))

        return movedPairs.isEmpty ? nil : .move(pairs: movedPairs)
    }

    public func rename(item: URL, to newName: String) throws -> (newURL: URL, undo: UndoableOperation) {
        try validateName(newName)

        let fm = FileManager.default
        let source = item.standardizedFileURL
        guard fm.fileExists(atPath: source.path) else {
            throw FileOperationError.sourceMissing(item)
        }

        var isDir: ObjCBool = false
        fm.fileExists(atPath: source.path, isDirectory: &isDir)

        let destination = source.deletingLastPathComponent().appendingPathComponent(newName, isDirectory: isDir.boolValue)
        if source.path == destination.path {
            return (source, .rename(from: source, to: source))
        }

        try fm.moveItem(at: source, to: destination)
        return (destination, .rename(from: source, to: destination))
    }

    public func createFolder(in directory: URL, name: String = "New Folder") throws -> (url: URL, undo: UndoableOperation) {
        try validateName(name)

        let fm = FileManager.default
        let parent = directory.standardizedFileURL
        guard fm.fileExists(atPath: parent.path) else {
            throw FileOperationError.destinationParentMissing(directory)
        }

        let desired = parent.appendingPathComponent(name, isDirectory: true)
        let target = UniqueNameGenerator.nextAvailableURL(for: desired)
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        return (target, .create(created: target))
    }

    public func createFile(
        in directory: URL,
        template: NewFileTemplate,
        customName: String? = nil
    ) throws -> (url: URL, undo: UndoableOperation) {
        let filename = customName ?? template.defaultFilename
        try validateName(filename)

        let fm = FileManager.default
        let parent = directory.standardizedFileURL
        guard fm.fileExists(atPath: parent.path) else {
            throw FileOperationError.destinationParentMissing(directory)
        }

        let desired = parent.appendingPathComponent(filename, isDirectory: false)
        let target = UniqueNameGenerator.nextAvailableURL(for: desired)
        try template.defaultContent.write(to: target, options: .withoutOverwriting)
        return (target, .create(created: target))
    }

    public func moveToTrash(items: [URL]) throws -> UndoableOperation {
        let fm = FileManager.default
        var pairs: [URLPair] = []

        for item in items {
            let source = item.standardizedFileURL
            guard fm.fileExists(atPath: source.path) else {
                throw FileOperationError.sourceMissing(item)
            }
            var resultingURL: NSURL?
            try fm.trashItem(at: source, resultingItemURL: &resultingURL)
            guard let trashedURL = resultingURL as URL? else {
                throw FileOperationError.underlying("Failed to determine Trash location for \"\(source.lastPathComponent)\".")
            }
            pairs.append(URLPair(source: source, destination: trashedURL))
        }

        return .trash(pairs: pairs)
    }

    public func permanentlyDelete(items: [URL]) throws {
        let fm = FileManager.default
        for item in items {
            let source = item.standardizedFileURL
            guard fm.fileExists(atPath: source.path) else {
                throw FileOperationError.sourceMissing(item)
            }
            try fm.removeItem(at: source)
        }
    }

    public func setTags(_ tags: [FinderTag], on url: URL) throws -> UndoableOperation {
        let source = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw FileOperationError.sourceMissing(url)
        }
        let previous = try readRawTagNames(on: source)
        let updated = tags.map(\.finderName)
        try writeRawTagNames(updated, on: source)
        return .tags(url: source, previous: previous, updated: updated)
    }

    public func setTag(_ tag: FinderTag, enabled: Bool, on url: URL) throws -> UndoableOperation {
        let source = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw FileOperationError.sourceMissing(url)
        }
        let previous = try readRawTagNames(on: source)
        let targetLower = tag.rawValue.lowercased()

        var updated = previous
        if enabled {
            let alreadyPresent = previous.contains { raw in
                let base = raw.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? raw
                return base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetLower
            }
            if !alreadyPresent {
                updated.append(tag.finderName)
            }
        } else {
            updated.removeAll { raw in
                let base = raw.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? raw
                return base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetLower
            }
        }

        if updated != previous {
            try writeRawTagNames(updated, on: source)
        }
        return .tags(url: source, previous: previous, updated: updated)
    }

    public func toggleTag(_ tag: FinderTag, on url: URL) throws -> UndoableOperation {
        let source = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw FileOperationError.sourceMissing(url)
        }
        let previous = try readRawTagNames(on: source)
        let targetLower = tag.rawValue.lowercased()

        let existingIndex = previous.firstIndex { raw in
            let base = raw.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? raw
            return base.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == targetLower
        }

        var updated = previous
        if let idx = existingIndex {
            updated.remove(at: idx)
        } else {
            updated.append(tag.finderName)
        }

        try writeRawTagNames(updated, on: source)
        return .tags(url: source, previous: previous, updated: updated)
    }

    public func compress(items: [URL], in destinationDirectory: URL) throws -> URL {
        let fm = FileManager.default
        let destDir = destinationDirectory.standardizedFileURL
        guard fm.fileExists(atPath: destDir.path) else {
            throw FileOperationError.destinationParentMissing(destinationDirectory)
        }
        guard !items.isEmpty else {
            throw FileOperationError.invalidName("")
        }

        let baseName: String
        if items.count == 1, let single = items.first {
            let filename = single.standardizedFileURL.lastPathComponent
            var isDir: ObjCBool = false
            fm.fileExists(atPath: single.standardizedFileURL.path, isDirectory: &isDir)
            if isDir.boolValue {
                baseName = "\(filename).zip"
            } else {
                let stem = single.standardizedFileURL.deletingPathExtension().lastPathComponent
                baseName = stem.isEmpty ? "\(filename).zip" : "\(stem).zip"
            }
        } else {
            baseName = "Archive.zip"
        }

        let desiredArchive = destDir.appendingPathComponent(baseName, isDirectory: false)
        let archiveURL = UniqueNameGenerator.nextAvailableURL(for: desiredArchive)
        return try ZipArchiver.compress(items: items, to: archiveURL)
    }

    public func undo(_ operation: UndoableOperation) throws -> UndoableOperation {
        let fm = FileManager.default
        switch operation {
        case let .rename(from: originalURL, to: renamedURL):
            guard fm.fileExists(atPath: renamedURL.path) else {
                throw FileOperationError.sourceMissing(renamedURL)
            }
            try fm.moveItem(at: renamedURL, to: originalURL)
            return .rename(from: renamedURL, to: originalURL)

        case let .move(pairs: pairs):
            var inversePairs: [URLPair] = []
            for pair in pairs.reversed() {
                guard fm.fileExists(atPath: pair.destination.path) else {
                    throw FileOperationError.sourceMissing(pair.destination)
                }
                try performMove(from: pair.destination, to: pair.source)
                inversePairs.append(URLPair(source: pair.destination, destination: pair.source))
            }
            return .move(pairs: inversePairs)

        case let .copy(created: createdURLs):
            var trashedPairs: [URLPair] = []
            for url in createdURLs.reversed() {
                guard fm.fileExists(atPath: url.path) else {
                    throw FileOperationError.sourceMissing(url)
                }
                var resultingURL: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resultingURL)
                if let trashedURL = resultingURL as URL? {
                    trashedPairs.append(URLPair(source: url, destination: trashedURL))
                }
            }
            return .trash(pairs: trashedPairs)

        case let .create(created: createdURL):
            guard fm.fileExists(atPath: createdURL.path) else {
                throw FileOperationError.sourceMissing(createdURL)
            }
            var resultingURL: NSURL?
            try fm.trashItem(at: createdURL, resultingItemURL: &resultingURL)
            guard let trashedURL = resultingURL as URL? else {
                throw FileOperationError.underlying("Failed to determine Trash location for \"\(createdURL.lastPathComponent)\".")
            }
            return .trash(pairs: [URLPair(source: createdURL, destination: trashedURL)])

        case let .trash(pairs: pairs):
            var restoredURLs: [URL] = []
            for pair in pairs.reversed() {
                guard fm.fileExists(atPath: pair.destination.path) else {
                    throw FileOperationError.sourceMissing(pair.destination)
                }
                try performMove(from: pair.destination, to: pair.source)
                restoredURLs.append(pair.source)
            }
            return .copy(created: restoredURLs)

        case let .tags(url: url, previous: previous, updated: updated):
            guard fm.fileExists(atPath: url.path) else {
                throw FileOperationError.sourceMissing(url)
            }
            try writeRawTagNames(previous, on: url)
            return .tags(url: url, previous: updated, updated: previous)
        }
    }

    // MARK: - Private Helpers

    private func validateName(_ name: String) throws {
        if name.isEmpty || name == "." || name == ".." || name.contains("/") || name.contains(":") {
            throw FileOperationError.invalidName(name)
        }
    }

    private func isSelfOrDescendant(source: URL, destinationDirectory: URL) -> Bool {
        let srcPath = source.standardizedFileURL.path
        let destPath = destinationDirectory.standardizedFileURL.path
        if destPath == srcPath || destPath.hasPrefix(srcPath + "/") {
            return true
        }
        let resolvedSrc = source.resolvingSymlinksInPath().standardizedFileURL.path
        let resolvedDest = destinationDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        return resolvedDest == resolvedSrc || resolvedDest.hasPrefix(resolvedSrc + "/")
    }

    private func performMove(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if isSameVolume(source, destination.deletingLastPathComponent()) {
            try fm.moveItem(at: source, to: destination)
        } else {
            try fm.copyItem(at: source, to: destination)
            try fm.removeItem(at: source)
        }
    }

    private func performAtomicReplaceCopy(from source: URL, to destination: URL, isDirectory: Bool) throws {
        let fm = FileManager.default
        let stagingURL = destination.deletingLastPathComponent()
            .appendingPathComponent(".macexplorer-staging-\(UUID().uuidString)-\(destination.lastPathComponent)", isDirectory: isDirectory)
        try fm.copyItem(at: source, to: stagingURL)
        do {
            _ = try fm.replaceItemAt(destination, withItemAt: stagingURL, backupItemName: nil, options: [])
        } catch {
            try? fm.removeItem(at: stagingURL)
            throw error
        }
    }

    private func performAtomicReplaceMove(from source: URL, to destination: URL, isDirectory: Bool) throws {
        let fm = FileManager.default
        if isSameVolume(source, destination.deletingLastPathComponent()) {
            _ = try fm.replaceItemAt(destination, withItemAt: source, backupItemName: nil, options: [])
        } else {
            try performAtomicReplaceCopy(from: source, to: destination, isDirectory: isDirectory)
            try fm.removeItem(at: source)
        }
    }

    private func isSameVolume(_ first: URL, _ second: URL) -> Bool {
        let id1 = try? first.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let id2 = try? second.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let id1, let id2 else {
            return true
        }
        return id1.isEqual(id2)
    }

    private func readRawTagNames(on url: URL) throws -> [String] {
        var freshURL = URL(fileURLWithPath: url.standardizedFileURL.path)
        freshURL.removeCachedResourceValue(forKey: .tagNamesKey)
        let values = try freshURL.resourceValues(forKeys: [.tagNamesKey])
        return values.tagNames ?? []
    }

    private func writeRawTagNames(_ tagNames: [String], on url: URL) throws {
        let nsURL = url as NSURL
        try nsURL.setResourceValue(tagNames, forKey: .tagNamesKey)
        nsURL.removeCachedResourceValue(forKey: .tagNamesKey)
    }
}
