import Foundation
import TendbarDomain

/// Reads one line of T3 Code's provider log. Only a `rate_limit_event` yields a reading; no other line is kept or logged.
enum T3ProviderLogParser {
    private struct Line: Decodable {
        struct Event: Decodable {
            struct Payload: Decodable {
                struct Info: Decodable {
                    struct Window: Decodable {
                        var utilization: Double
                        var resetsAt: Double
                    }
                    struct Windows: Decodable {
                        var five_hour: Window?
                        var seven_day: Window?
                    }
                    var unifiedWindows: Windows?
                }
                var type: String
                var rate_limit_info: Info?
                var session_id: String?
                var written_at: String?
            }
            var direction: String
            var payload: Payload
        }
        var provider: String
        var event: Event
    }

    enum Result: Equatable {
        case other
        case reading(UsageReading)
        /// A rate limit event whose shape this version does not know: T3 changed its log.
        case unreadable
    }

    static func parse(_ line: String) -> Result {
        // Unescaped, so a message that quotes the event (escaped in JSON) does not match.
        guard line.contains(#""type":"rate_limit_event""#) else { return .other }
        guard let brace = line.firstIndex(of: "{"),
              let parsed = try? JSONDecoder().decode(Line.self, from: Data(line[brace...].utf8))
        else { return .unreadable }
        guard parsed.provider == "claudeAgent", parsed.event.direction == "incoming", parsed.event.payload.type == "rate_limit_event" else { return .other }
        func window(_ w: Line.Event.Payload.Info.Window?) -> LimitWindow? {
            w.map { LimitWindow(usedPercentage: ($0.utilization * 100).rounded(), resetsAt: Date(timeIntervalSince1970: $0.resetsAt)) }
        }
        let windows = parsed.event.payload.rate_limit_info?.unifiedWindows
        let fiveHour = window(windows?.five_hour), sevenDay = window(windows?.seven_day)
        guard fiveHour != nil || sevenDay != nil, let readAt = readAt(parsed.event.payload.written_at, line: line) else { return .unreadable }
        return .reading(UsageReading(configDirectory: nil, sessionID: parsed.event.payload.session_id, fiveHour: fiveHour, sevenDay: sevenDay, readAt: readAt))
    }

    private static func readAt(_ writtenAt: String?, line: String) -> Date? {
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        if let writtenAt, let date = try? Date(writtenAt, strategy: format) { return date }
        guard line.hasPrefix("["), let end = line.firstIndex(of: "]") else { return nil }
        return try? Date(String(line[line.index(after: line.startIndex)..<end]), strategy: format)
    }
}
