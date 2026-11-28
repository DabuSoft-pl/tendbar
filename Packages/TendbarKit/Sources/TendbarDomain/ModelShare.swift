import Foundation

/// One model's part of the output tokens a session (with its subagents) has written, for the line under it in the panel.
public struct ModelShare: Sendable, Equatable {
    public let name: String
    /// Rounded; 0 means under 1%.
    public let percent: Int

    public init(name: String, percent: Int) {
        self.name = name
        self.percent = percent
    }

    /// Largest first, models without output left out.
    public static func shares(of tokens: [String: Int]) -> [ModelShare] {
        let used = tokens.filter { $0.value > 0 }
        let total = used.values.reduce(0, +)
        guard total > 0 else { return [] }
        return used
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { ModelShare(name: displayName(of: $0.key), percent: Int((Double($0.value) * 100 / Double(total)).rounded())) }
    }

    /// `claude-opus-5-5` → "Opus 5.5", `claude-haiku-4-5-20251001` → "Haiku 4.5", `claude-3-5-sonnet-20241022` →
    /// "Sonnet 3.5". Anything else stays as it is.
    public static func displayName(of model: String) -> String {
        guard model.hasPrefix("claude-") else { return model }
        let id: Substring = model.dropFirst("claude-".count).prefix { $0 != "[" }
        let parts: [Substring] = id.split(separator: "-").filter { !($0.count == 8 && $0.allSatisfy(\.isNumber)) }
        let names: [String] = parts.filter { !$0.allSatisfy(\.isNumber) }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let version = parts.filter { $0.allSatisfy(\.isNumber) }.joined(separator: ".")
        guard !names.isEmpty else { return model }
        return (names + (version.isEmpty ? [] : [version])).joined(separator: " ")
    }
}
