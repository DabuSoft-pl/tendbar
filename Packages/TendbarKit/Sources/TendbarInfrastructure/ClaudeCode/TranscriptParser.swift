import Foundation

public enum TranscriptParser {
    public static let tailBytes = 512 * 1024

    public static func lastAssistantText(at url: URL, tailBytes: Int = tailBytes) -> String? {
        guard let data = tail(of: url, bytes: tailBytes) else { return nil }

        for line in data.split(separator: UInt8(ascii: "\n")).reversed() {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  object["type"] as? String == "assistant",
                  let message = object["message"] as? [String: Any]
            else { continue }
            let text = Self.text(of: message["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return nil
    }

    /// Claude Code writes `{"type":"ai-title","aiTitle":"…"}` again and again as the conversation goes on, so the
    /// latest one sits near the end. A `{"type":"custom-title","customTitle":"…"}` (a `/rename`, or the title the
    /// Claude desktop app gives a session) wins over it. Lines without either marker are skipped before any JSON is
    /// parsed.
    public static func lastTitle(at url: URL, tailBytes: Int = tailBytes) -> String? {
        guard let data = tail(of: url, bytes: tailBytes) else { return nil }
        let marker = Data(#"-title""#.utf8)
        var generated: String?

        for line in data.split(separator: UInt8(ascii: "\n")).reversed() where line.range(of: marker) != nil {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            switch object["type"] as? String {
            case "custom-title":
                if let title = trimmed(object["customTitle"]) { return title }
            case "ai-title":
                if generated == nil { generated = trimmed(object["aiTitle"]) }
            default:
                continue
            }
        }
        return generated
    }

    /// Output tokens per model across whole transcripts. Claude Code writes a reply as one line per content block, all
    /// with the same message id, so the last line of a message counts. `<synthetic>` lines are its own error notes.
    public static func outputTokensByModel(at urls: [URL]) -> [String: Int] {
        let marker = Data(#""output_tokens""#.utf8)
        var messages: [String: (model: String, tokens: Int)] = [:]
        for url in urls {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
            for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: marker) != nil {
                guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      object["type"] as? String == "assistant",
                      let message = object["message"] as? [String: Any],
                      let id = message["id"] as? String,
                      let model = message["model"] as? String, model != "<synthetic>",
                      let tokens = (message["usage"] as? [String: Any])?["output_tokens"] as? Int
                else { continue }
                messages[id] = (model, tokens)
            }
        }
        return messages.values.reduce(into: [:]) { $0[$1.model, default: 0] += $1.tokens }
    }

    private static func trimmed(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    private static func tail(of url: URL, bytes: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
        guard (try? handle.seek(toOffset: start)) != nil else { return nil }
        return try? handle.readToEnd()
    }

    public static func preview(of text: String, limit: Int = 200) -> String {
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit - 1)) + "…"
    }

    static func text(of content: Any?) -> String {
        if let text = content as? String { return text }
        guard let blocks = content as? [[String: Any]] else { return "" }
        return blocks
            .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            .joined(separator: "\n")
    }
}
