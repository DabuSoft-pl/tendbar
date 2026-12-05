import Foundation
import TendbarApplication
import TendbarDomain

/// Tails T3 Code's provider logs for the rate limit events of Claude's Agent SDK, which has no status line.
@MainActor
public final class T3ProviderLogUsageSource: UsageReadingSource {
    private let directory: URL
    public private(set) var unreadable = false
    private var positions: [String: (inode: UInt64, offset: UInt64)] = [:]
    private static let firstLook: UInt64 = 256 * 1024

    // shortcut: only T3's default data folder, add other folders if T3 gets profiles
    public init(directory: URL = T3Paths.userdata.appending(path: "logs/provider")) {
        self.directory = directory
    }

    public func newReadings() -> [UsageReading] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasPrefix("events.") && $0.hasSuffix(".log") }.sorted().flatMap(readings(in:))
    }

    private func readings(in name: String) -> [UsageReading] {
        let url = directory.appending(path: name)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let handle = try? FileHandle(forReadingFrom: url)
        else { return [] }
        defer { try? handle.close() }
        var skipPartialLine = false
        var offset: UInt64
        if let known = positions[name], known.inode == inode, size >= known.offset {
            offset = known.offset
        } else if positions[name] == nil, size > Self.firstLook {
            offset = size - Self.firstLook
            skipPartialLine = true
        } else {
            offset = 0
        }
        guard (try? handle.seek(toOffset: offset)) != nil, var data = try? handle.readToEnd() else { return [] }
        if skipPartialLine {
            guard let newline = data.firstIndex(of: 0x0A) else { positions[name] = (inode, size); return [] }
            offset += UInt64(newline + 1 - data.startIndex)
            data = data[(newline + 1)...]
        }
        guard let last = data.lastIndex(of: 0x0A) else { positions[name] = (inode, offset); return [] }
        positions[name] = (inode, offset + UInt64(last + 1 - data.startIndex))
        return data[...last].split(separator: 0x0A).compactMap { line in
            switch T3ProviderLogParser.parse(String(decoding: line, as: UTF8.self)) {
            case .other: return nil
            case .unreadable: unreadable = true; return nil
            case .reading(let reading): unreadable = false; return reading
            }
        }
    }
}
