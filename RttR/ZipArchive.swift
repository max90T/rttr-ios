import Compression
import Foundation

/// Reads ZIP archives without loading them into memory: stored and deflated entries, ZIP64, CRC check.
/// Apple's Compression framework (COMPRESSION_ZLIB) decodes the raw deflate data of an entry.
nonisolated struct ZipArchive {
    enum ZipError: LocalizedError, Equatable {
        case corrupt
        case unsupported(String)
        case readFailed

        var errorDescription: String? {
            switch self {
            case .corrupt: String(localized: "The archive is corrupted or incomplete.")
            case .unsupported(let what): String(localized: "The archive is not supported (\(what)).")
            case .readFailed: String(localized: "The archive could not be read.")
            }
        }
    }

    struct Entry: Equatable {
        var name: String
        var method: UInt16
        var flags: UInt16
        var crc: UInt32
        var compressedSize: UInt64
        var size: UInt64
        var localHeaderOffset: UInt64

        var isDirectory: Bool { name.hasSuffix("/") }
    }

    private let file: FileHandle
    let entries: [Entry]

    /// True if the file starts like a ZIP archive (also an empty one).
    static func looksLikeZip(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4), head.count == 4 else { return false }
        return head.starts(with: [0x50, 0x4B, 0x03, 0x04]) || head.starts(with: [0x50, 0x4B, 0x05, 0x06])
    }

    init(url: URL) throws {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw ZipError.readFailed }
        file = handle
        do {
            entries = try Self.readCentralDirectory(of: handle)
        } catch {
            try? handle.close()
            throw error
        }
    }

    func close() {
        try? file.close()
    }

    // MARK: Central directory

    private static func read(_ handle: FileHandle, at offset: UInt64, count: Int) throws -> Data {
        guard count >= 0 else { throw ZipError.corrupt }
        if count == 0 { return Data() }
        do {
            try handle.seek(toOffset: offset)
            guard let data = try handle.read(upToCount: count), data.count == count else { throw ZipError.corrupt }
            return data
        } catch let error as ZipError {
            throw error
        } catch {
            throw ZipError.readFailed
        }
    }

    private static func readCentralDirectory(of handle: FileHandle) throws -> [Entry] {
        let length: UInt64
        do { length = try handle.seekToEnd() } catch { throw ZipError.readFailed }
        let tailLength = Int(min(length, 22 + 65535))
        guard tailLength >= 22 else { throw ZipError.corrupt }
        let tailStart = length - UInt64(tailLength)
        let tail = try read(handle, at: tailStart, count: tailLength)

        // End of central directory record: the last one whose comment ends exactly at the end of the file
        var eocd: Int?
        for position in stride(from: tailLength - 22, through: 0, by: -1)
        where tail.u32(position) == 0x0605_4B50 && position + 22 + Int(tail.u16(position + 20)) == tailLength {
            eocd = position
            break
        }
        guard let eocd else { throw ZipError.corrupt }

        var count = UInt64(tail.u16(eocd + 10))
        var size = UInt64(tail.u32(eocd + 12))
        var offset = UInt64(tail.u32(eocd + 16))
        if count == 0xFFFF || size == 0xFFFF_FFFF || offset == 0xFFFF_FFFF {
            // ZIP64: the locator sits right in front of the end record
            let locatorPosition = tailStart + UInt64(eocd)
            guard locatorPosition >= 20 else { throw ZipError.corrupt }
            let locator = try read(handle, at: locatorPosition - 20, count: 20)
            guard locator.u32(0) == 0x0706_4B50 else { throw ZipError.corrupt }
            let record = try read(handle, at: locator.u64(8), count: 56)
            guard record.u32(0) == 0x0606_4B50 else { throw ZipError.corrupt }
            count = record.u64(32)
            size = record.u64(40)
            offset = record.u64(48)
        }
        guard size <= 256 << 20, offset + size <= length else { throw ZipError.corrupt }

        let directory = try read(handle, at: offset, count: Int(size))
        var entries: [Entry] = []
        var position = 0
        for _ in 0..<count {
            guard position + 46 <= directory.count, directory.u32(position) == 0x0201_4B50 else { throw ZipError.corrupt }
            let flags = directory.u16(position + 8)
            let method = directory.u16(position + 10)
            let crc = directory.u32(position + 16)
            var compressedSize = UInt64(directory.u32(position + 20))
            var uncompressedSize = UInt64(directory.u32(position + 24))
            let nameLength = Int(directory.u16(position + 28))
            let extraLength = Int(directory.u16(position + 30))
            let commentLength = Int(directory.u16(position + 32))
            var localOffset = UInt64(directory.u32(position + 42))
            let recordEnd = position + 46 + nameLength + extraLength + commentLength
            guard recordEnd <= directory.count else { throw ZipError.corrupt }

            let nameData = directory.subdata(in: directory.startIndex + position + 46..<directory.startIndex + position + 46 + nameLength)
            let name = String(data: nameData, encoding: .utf8) ?? String(decoding: nameData, as: UTF8.self)

            // ZIP64 extra field: the values that did not fit, in this order
            var extra = position + 46 + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd {
                let id = directory.u16(extra)
                let fieldSize = Int(directory.u16(extra + 2))
                if id == 1 {
                    var field = extra + 4
                    if uncompressedSize == 0xFFFF_FFFF, field + 8 <= extraEnd {
                        uncompressedSize = directory.u64(field)
                        field += 8
                    }
                    if compressedSize == 0xFFFF_FFFF, field + 8 <= extraEnd {
                        compressedSize = directory.u64(field)
                        field += 8
                    }
                    if localOffset == 0xFFFF_FFFF, field + 8 <= extraEnd {
                        localOffset = directory.u64(field)
                    }
                }
                extra += 4 + fieldSize
            }

            entries.append(Entry(name: name, method: method, flags: flags, crc: crc, compressedSize: compressedSize,
                                 size: uncompressedSize, localHeaderOffset: localOffset))
            position = recordEnd
        }
        return entries
    }

    // MARK: Extraction

    /// Writes the entry to `target` (parent folders are created, an existing file is replaced).
    func extract(_ entry: Entry, to target: URL) throws {
        guard entry.flags & 1 == 0 else { throw ZipError.unsupported(String(localized: "encrypted")) }
        guard entry.method == 0 || entry.method == 8 else {
            throw ZipError.unsupported(String(localized: "compression \(String(entry.method))"))
        }

        let header = try Self.read(file, at: entry.localHeaderOffset, count: 30)
        guard header.u32(0) == 0x0403_4B50 else { throw ZipError.corrupt }
        let dataStart = entry.localHeaderOffset + 30 + UInt64(header.u16(26)) + UInt64(header.u16(28))

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: target)
        guard fileManager.createFile(atPath: target.path(percentEncoded: false), contents: nil) else {
            throw ZipError.readFailed
        }
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }

        var crc: UInt32 = 0xFFFF_FFFF
        var written: UInt64 = 0
        func emit(_ buffer: UnsafeRawBufferPointer) throws {
            guard !buffer.isEmpty else { return }
            crc = Self.updateCRC(crc, buffer)
            written += UInt64(buffer.count)
            try output.write(contentsOf: Data(buffer))
        }

        if entry.method == 0 {
            var done: UInt64 = 0
            while done < entry.compressedSize {
                let chunk = try Self.read(file, at: dataStart + done, count: Int(min(entry.compressedSize - done, 1 << 20)))
                try chunk.withUnsafeBytes { try emit($0) }
                done += UInt64(chunk.count)
            }
        } else if entry.compressedSize > 0 {
            try inflate(entry, from: dataStart, emit: emit)
        }

        guard written == entry.size, ~crc == entry.crc else { throw ZipError.corrupt }
    }

    private func inflate(_ entry: Entry, from start: UInt64, emit: (UnsafeRawBufferPointer) throws -> Void) throws {
        let placeholder = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { placeholder.deallocate() }
        var stream = compression_stream(dst_ptr: placeholder, dst_size: 0, src_ptr: placeholder, src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ZipError.readFailed
        }
        defer { compression_stream_destroy(&stream) }

        let outputCapacity = 1 << 20
        let output = UnsafeMutablePointer<UInt8>.allocate(capacity: outputCapacity)
        defer { output.deallocate() }

        var offset: UInt64 = 0
        var ended = false
        while offset < entry.compressedSize, !ended {
            let chunk = try Self.read(file, at: start + offset, count: Int(min(entry.compressedSize - offset, 256 << 10)))
            offset += UInt64(chunk.count)
            let flags = offset == entry.compressedSize ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            try chunk.withUnsafeBytes { input in
                stream.src_ptr = input.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(placeholder)
                stream.src_size = input.count
                // With the last input the decoder has to be called until it reports the end: it may still hold output
                // after it took all of the input
                var idleCalls = 0
                repeat {
                    stream.dst_ptr = output
                    stream.dst_size = outputCapacity
                    let sourceBefore = stream.src_size
                    let status = compression_stream_process(&stream, flags)
                    guard status != COMPRESSION_STATUS_ERROR else { throw ZipError.corrupt }
                    let produced = outputCapacity - stream.dst_size
                    try emit(UnsafeRawBufferPointer(start: output, count: produced))
                    if status == COMPRESSION_STATUS_END {
                        ended = true
                        return
                    }
                    // Truncated data: no progress at all
                    idleCalls = (produced == 0 && stream.src_size == sourceBefore) ? idleCalls + 1 : 0
                    guard idleCalls < 3 else { throw ZipError.corrupt }
                } while stream.src_size > 0 || stream.dst_size == 0 || flags != 0
            }
        }
        guard ended else { throw ZipError.corrupt }
    }

    // MARK: CRC-32

    private static let crcTable: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    /// Running CRC-32 state (start with 0xFFFFFFFF, finish with `~`).
    private static func updateCRC(_ crc: UInt32, _ buffer: UnsafeRawBufferPointer) -> UInt32 {
        var value = crc
        crcTable.withUnsafeBufferPointer { table in
            for byte in buffer {
                value = table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8)
            }
        }
        return value
    }
}

private extension Data {
    nonisolated func u16(_ offset: Int) -> UInt16 {
        UInt16(self[startIndex + offset]) | UInt16(self[startIndex + offset + 1]) << 8
    }

    nonisolated func u32(_ offset: Int) -> UInt32 {
        UInt32(u16(offset)) | UInt32(u16(offset + 2)) << 16
    }

    nonisolated func u64(_ offset: Int) -> UInt64 {
        UInt64(u32(offset)) | UInt64(u32(offset + 4)) << 32
    }
}
