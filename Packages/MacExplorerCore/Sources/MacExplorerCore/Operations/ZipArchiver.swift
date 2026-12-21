import Foundation
import zlib

public struct ZipArchiver: Sendable {
    private static let zip32LimitError = FileOperationError.underlying(
        "Archive exceeds the 4 GB / 65,535-item ZIP32 limit."
    )

    private static func checkedUInt16(_ value: Int) throws -> UInt16 {
        guard value >= 0, value <= Int(UInt16.max) else {
            throw zip32LimitError
        }
        return UInt16(value)
    }

    private static func checkedUInt32(_ value: Int) throws -> UInt32 {
        guard value >= 0, value <= Int(UInt32.max) else {
            throw zip32LimitError
        }
        return UInt32(value)
    }

    private struct EntrySource {
        let fileURL: URL
        let archivePath: String
        let isDirectory: Bool
    }

    private struct CentralDirectoryRecord {
        let archivePathData: Data
        let compressionMethod: UInt16
        let dosTime: UInt16
        let dosDate: UInt16
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let externalAttributes: UInt32
        let localHeaderOffset: UInt32
    }

    public static func compress(
        items: [URL],
        to archiveURL: URL,
        progress: (@Sendable (OperationProgress) -> Void)? = nil
    ) throws -> URL {
        let fm = FileManager.default
        var entries: [EntrySource] = []

        for item in items {
            let standardized = item.standardizedFileURL
            let resourceValues = try? standardized.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if resourceValues?.isSymbolicLink == true {
                continue
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: standardized.path, isDirectory: &isDir) else {
                throw FileOperationError.sourceMissing(item)
            }

            let rootName = standardized.lastPathComponent
            if isDir.boolValue {
                entries.append(EntrySource(fileURL: standardized, archivePath: rootName + "/", isDirectory: true))
                try collectDirectoryEntries(
                    rootURL: standardized,
                    currentURL: standardized,
                    rootArchivePrefix: rootName,
                    into: &entries
                )
            } else {
                entries.append(EntrySource(fileURL: standardized, archivePath: rootName, isDirectory: false))
            }
        }

        let parentDir = archiveURL.deletingLastPathComponent()
        guard fm.fileExists(atPath: parentDir.path) else {
            throw FileOperationError.destinationParentMissing(parentDir)
        }

        _ = try checkedUInt16(entries.count)

        var output = Data()
        var centralDirectory: [CentralDirectoryRecord] = []
        let total = entries.count

        for (index, entry) in entries.enumerated() {
            if Task.isCancelled {
                throw FileOperationError.cancelled
            }
            progress?(OperationProgress(
                completedItems: index,
                totalItems: total,
                currentItemName: entry.fileURL.lastPathComponent
            ))

            let localHeaderOffset = try checkedUInt32(output.count)
            let pathData = Data(entry.archivePath.utf8)
            let pathLength = try checkedUInt16(pathData.count)
            let resourceValues = try? entry.fileURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let modDate = resourceValues?.contentModificationDate ?? Date()
            let (dosTime, dosDate) = encodeDOSTimeAndDate(modDate)

            let crc: UInt32
            let uncompressedData: Data
            let compressedData: Data
            let method: UInt16
            let externalAttributes: UInt32

            if entry.isDirectory {
                uncompressedData = Data()
                compressedData = Data()
                crc = 0
                method = 0
                externalAttributes = (UInt32(0o040755) << 16) | 0x10
            } else {
                if let reportedFileSize = resourceValues?.fileSize {
                    _ = try checkedUInt32(reportedFileSize)
                }
                uncompressedData = try Data(contentsOf: entry.fileURL)
                _ = try checkedUInt32(uncompressedData.count)
                crc = computeCRC32(uncompressedData)
                if uncompressedData.isEmpty {
                    compressedData = Data()
                    method = 0
                } else {
                    let deflated = try rawDeflate(uncompressedData)
                    if deflated.count < uncompressedData.count {
                        compressedData = deflated
                        method = 8
                    } else {
                        compressedData = uncompressedData
                        method = 0
                    }
                }
                let posixPermissions = (try? fm.attributesOfItem(atPath: entry.fileURL.path)[.posixPermissions] as? NSNumber)?.uint32Value ?? 0o644
                let unixMode = UInt32(0o100000) | (posixPermissions & 0o777)
                externalAttributes = unixMode << 16
            }

            let compressedSize = try checkedUInt32(compressedData.count)
            let uncompressedSize = try checkedUInt32(uncompressedData.count)

            // Local file header (30 bytes + filename)
            output.appendLE(UInt32(0x04034b50)) // Local file header signature
            output.appendLE(UInt16(20))         // Version needed to extract (2.0)
            output.appendLE(UInt16(0x0800))     // General purpose bit flag (UTF-8)
            output.appendLE(method)             // Compression method
            output.appendLE(dosTime)            // Last mod file time
            output.appendLE(dosDate)            // Last mod file date
            output.appendLE(crc)                // CRC-32
            output.appendLE(compressedSize)     // Compressed size
            output.appendLE(uncompressedSize)   // Uncompressed size
            output.appendLE(pathLength)         // File name length
            output.appendLE(UInt16(0))          // Extra field length
            output.append(pathData)
            output.append(compressedData)

            centralDirectory.append(CentralDirectoryRecord(
                archivePathData: pathData,
                compressionMethod: method,
                dosTime: dosTime,
                dosDate: dosDate,
                crc32: crc,
                compressedSize: compressedSize,
                uncompressedSize: uncompressedSize,
                externalAttributes: externalAttributes,
                localHeaderOffset: localHeaderOffset
            ))
        }

        let centralDirectoryOffset = try checkedUInt32(output.count)

        for record in centralDirectory {
            let recordPathLength = try checkedUInt16(record.archivePathData.count)
            output.appendLE(UInt32(0x02014b50)) // Central file header signature
            output.appendLE(UInt16((3 << 8) | 20)) // Version made by: Unix (3), PKZIP 2.0
            output.appendLE(UInt16(20))         // Version needed to extract
            output.appendLE(UInt16(0x0800))     // General purpose bit flag (UTF-8)
            output.appendLE(record.compressionMethod)
            output.appendLE(record.dosTime)
            output.appendLE(record.dosDate)
            output.appendLE(record.crc32)
            output.appendLE(record.compressedSize)
            output.appendLE(record.uncompressedSize)
            output.appendLE(recordPathLength)
            output.appendLE(UInt16(0))          // Extra field length
            output.appendLE(UInt16(0))          // File comment length
            output.appendLE(UInt16(0))          // Disk number start
            output.appendLE(UInt16(0))          // Internal file attributes
            output.appendLE(record.externalAttributes)
            output.appendLE(record.localHeaderOffset)
            output.append(record.archivePathData)
        }

        let centralDirectoryEndOffset = try checkedUInt32(output.count)
        let centralDirectorySize = centralDirectoryEndOffset - centralDirectoryOffset
        let entryCount = try checkedUInt16(centralDirectory.count)

        // End of central directory record (22 bytes)
        output.appendLE(UInt32(0x06054b50))     // EOCD signature
        output.appendLE(UInt16(0))              // Number of this disk
        output.appendLE(UInt16(0))              // Disk where central directory starts
        output.appendLE(entryCount)             // Entries on this disk
        output.appendLE(entryCount)             // Total entries
        output.appendLE(centralDirectorySize)   // Size of central directory
        output.appendLE(centralDirectoryOffset) // Offset of start of central directory
        output.appendLE(UInt16(0))              // Comment length

        if Task.isCancelled {
            throw FileOperationError.cancelled
        }

        try output.write(to: archiveURL, options: .atomic)

        progress?(OperationProgress(
            completedItems: total,
            totalItems: total,
            currentItemName: archiveURL.lastPathComponent
        ))

        return archiveURL
    }

    private static func collectDirectoryEntries(
        rootURL: URL,
        currentURL: URL,
        rootArchivePrefix: String,
        into entries: inout [EntrySource]
    ) throws {
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(
            at: currentURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        let rootPath = rootURL.standardizedFileURL.path
        for child in children {
            if Task.isCancelled {
                throw FileOperationError.cancelled
            }
            let values = try? child.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if values?.isSymbolicLink == true {
                continue
            }

            let standardizedChild = child.standardizedFileURL
            let childPath = standardizedChild.path
            let relativePath: String
            if childPath.hasPrefix(rootPath + "/") {
                relativePath = String(childPath.dropFirst(rootPath.count + 1))
            } else {
                relativePath = standardizedChild.lastPathComponent
            }

            if values?.isDirectory == true {
                entries.append(EntrySource(
                    fileURL: standardizedChild,
                    archivePath: "\(rootArchivePrefix)/\(relativePath)/",
                    isDirectory: true
                ))
                try collectDirectoryEntries(
                    rootURL: rootURL,
                    currentURL: standardizedChild,
                    rootArchivePrefix: rootArchivePrefix,
                    into: &entries
                )
            } else {
                entries.append(EntrySource(
                    fileURL: standardizedChild,
                    archivePath: "\(rootArchivePrefix)/\(relativePath)",
                    isDirectory: false
                ))
            }
        }
    }

    private static func computeCRC32(_ data: Data) -> UInt32 {
        guard !data.isEmpty else { return 0 }
        return data.withUnsafeBytes { rawBuffer -> UInt32 in
            guard let baseAddress = rawBuffer.bindMemory(to: Bytef.self).baseAddress else {
                return 0
            }
            var crc = zlib.crc32(0, nil, 0)
            var offset = 0
            let chunkSize = 1_048_576
            while offset < data.count {
                let length = min(chunkSize, data.count - offset)
                crc = zlib.crc32(crc, baseAddress.advanced(by: offset), uInt(length))
                offset += length
            }
            return UInt32(crc & 0xFFFF_FFFF)
        }
    }

    private static func rawDeflate(_ data: Data) throws -> Data {
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            -MAX_WBITS,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw FileOperationError.underlying("zlib deflateInit2_ failed with code \(initStatus)")
        }
        defer { deflateEnd(&stream) }

        let chunkSize = 65_536
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        try data.withUnsafeBytes { rawInput in
            guard let inputBase = rawInput.bindMemory(to: Bytef.self).baseAddress else {
                return
            }
            stream.next_in = UnsafeMutablePointer(mutating: inputBase)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            while status != Z_STREAM_END {
                let written: Int = try buffer.withUnsafeMutableBufferPointer { outBuf in
                    stream.next_out = outBuf.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = deflate(&stream, Z_FINISH)
                    if status != Z_OK && status != Z_STREAM_END && status != Z_BUF_ERROR {
                        throw FileOperationError.underlying("zlib deflate failed with code \(status)")
                    }
                    return chunkSize - Int(stream.avail_out)
                }
                if written > 0 {
                    output.append(buffer, count: written)
                }
            }
        }

        return output
    }

    private static func encodeDOSTimeAndDate(_ date: Date) -> (time: UInt16, date: UInt16) {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, components.year ?? 1980))
        let month = max(1, min(12, components.month ?? 1))
        let day = max(1, min(31, components.day ?? 1))
        let hour = max(0, min(23, components.hour ?? 0))
        let minute = max(0, min(59, components.minute ?? 0))
        let second = max(0, min(59, components.second ?? 0))

        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
