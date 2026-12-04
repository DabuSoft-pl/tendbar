import Foundation
import TendbarDomain

/// The terminal a hook ran in, as the hook helper sends it and as `sessions.json` stores it.
public struct TerminalRecord: Codable, Sendable, Equatable {
    public var program: String?
    public var hostBundleID: String?
    public var itermSessionID: String?
    public var terminalSessionID: String?
    public var tty: String?
    public var configDirectory: String?
    public var weztermPane: String?
    public var weztermSocket: String?
    public var kittyWindowID: String?
    public var kittySocket: String?
    public var tmuxPane: String?
    public var tmuxSocket: String?
    public var processID: Int32?
    public var processStartedAt: Double?
    public var hostSessionID: String?

    public init(_ context: TerminalContext) {
        program = context.program
        hostBundleID = context.hostBundleID
        itermSessionID = context.itermSessionID
        terminalSessionID = context.terminalSessionID
        tty = context.tty
        configDirectory = context.configDirectory
        weztermPane = context.weztermPane
        weztermSocket = context.weztermSocket
        kittyWindowID = context.kittyWindowID
        kittySocket = context.kittySocket
        tmuxPane = context.tmuxPane
        tmuxSocket = context.tmuxSocket
        processID = context.processID
        processStartedAt = context.processStartedAt
        hostSessionID = context.hostSessionID
    }

    public var context: TerminalContext {
        TerminalContext(
            program: program,
            hostBundleID: hostBundleID,
            itermSessionID: itermSessionID,
            terminalSessionID: terminalSessionID,
            tty: tty,
            configDirectory: configDirectory,
            weztermPane: weztermPane,
            weztermSocket: weztermSocket,
            kittyWindowID: kittyWindowID,
            kittySocket: kittySocket,
            tmuxPane: tmuxPane,
            tmuxSocket: tmuxSocket,
            processID: processID,
            processStartedAt: processStartedAt,
            hostSessionID: hostSessionID
        )
    }
}

extension TerminalContext {
    public static func capture(environment: [String: String], tty: String?, process: ClaudeProcess? = nil) -> TerminalContext {
        TerminalContext(
            program: environment["TERM_PROGRAM"],
            hostBundleID: environment["__CFBundleIdentifier"],
            itermSessionID: environment["ITERM_SESSION_ID"],
            terminalSessionID: environment["TERM_SESSION_ID"],
            tty: tty,
            configDirectory: environment["CLAUDE_CONFIG_DIR"],
            weztermPane: environment["WEZTERM_PANE"],
            weztermSocket: environment["WEZTERM_UNIX_SOCKET"],
            kittyWindowID: environment["KITTY_WINDOW_ID"],
            kittySocket: environment["KITTY_LISTEN_ON"],
            tmuxPane: environment["TMUX_PANE"],
            tmuxSocket: environment["TMUX"].flatMap { $0.split(separator: ",").first.map(String.init) },
            processID: process?.id,
            processStartedAt: process?.startedAt,
            hostSessionID: environment["__CFBundleIdentifier"] == TerminalContext.t3CodeBundleID
                ? environment["T3CODE_THREAD_ID"] : environment["CLAUDE_CODE_HOST_SESSION_ID"]
        )
    }
}

/// What `tendbar-hook` sends over the socket: the hook input (already redacted) plus where it ran.
public struct HookEnvelope: Codable, Sendable, Equatable {
    public static let statusLineChannel = "statusline"

    public var sentAt: Date
    public var terminal: TerminalRecord
    public var raw: String
    public var channel: String?
    /// PermissionRequest only: what the prompt asks, for a banner with Allow and Deny. The hook then waits for an
    /// answer on the same connection. Never written to the event log.
    public var permission: PermissionRecord?

    public init(sentAt: Date, terminal: TerminalContext, raw: String, channel: String? = nil, permission: PermissionRecord? = nil) {
        self.sentAt = sentAt
        self.terminal = TerminalRecord(terminal)
        self.raw = raw
        self.channel = channel
        self.permission = permission
    }

    public var isStatusLine: Bool {
        channel == Self.statusLineChannel
    }

    public func payload() throws -> HookPayload {
        try JSONDecoder().decode(HookPayload.self, from: Data(raw.utf8))
    }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

public struct HookPayload: Codable, Sendable, Equatable {
    public var sessionID: String
    public var event: String
    public var cwd: String?
    public var transcriptPath: String?
    public var message: String?
    public var notificationType: String?
    public var agentID: String?
    /// `StopFailure` only: the error type (`rate_limit`, `overloaded`, ...) and optional details.
    public var error: String?
    public var errorDetails: String?

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case event = "hook_event_name"
        case cwd
        case transcriptPath = "transcript_path"
        case message
        case notificationType = "notification_type"
        case agentID = "agent_id"
        case error
        case errorDetails = "error_details"
    }

    /// A readable line for a failed turn, such as "API overloaded (529 Overloaded)".
    public var failureMessage: String? {
        guard let error else { return nil }
        let title = switch error {
        case "rate_limit": String(localized: "Rate limit")
        case "overloaded": String(localized: "API overloaded")
        case "authentication_failed": String(localized: "Authentication failed")
        case "oauth_org_not_allowed": String(localized: "Organization not allowed")
        case "account_on_hold": String(localized: "Account on hold")
        case "billing_error": String(localized: "Billing problem")
        case "invalid_request": String(localized: "Invalid request")
        case "model_not_found": String(localized: "Model not found")
        case "server_error": String(localized: "API server error")
        case "max_output_tokens": String(localized: "Reply hit the length limit")
        case "cloud_credential_error": String(localized: "Cloud credential error")
        default: String(localized: "API error")
        }
        guard let details = errorDetails?.trimmingCharacters(in: .whitespacesAndNewlines), !details.isEmpty else { return title }
        return "\(title) (\(details.prefix(120)))"
    }
}

public enum HookRedaction {
    public static let hookKeys: Set<String> = [
        "session_id", "hook_event_name", "cwd", "transcript_path", "message", "notification_type", "source", "reason",
        "error", "error_details", "agent_id",
    ]
    public static let statusLineKeys: Set<String> = ["session_id", "rate_limits"]

    public static func redact(_ input: Data, statusLine: Bool) -> String {
        let keep = statusLine ? statusLineKeys : hookKeys
        guard let object = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: object.filter { keep.contains($0.key) }, options: [.sortedKeys])
        else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// What a permission prompt asks, taken from the hook input before redaction: the tool and the one field that says
/// what it would do (a command, a file path, a URL), capped in length, plus whether that field is the whole request.
public struct PermissionRecord: Codable, Sendable, Equatable {
    public static let detailLimit = 2_000
    static let toolLimit = 120
    static let detailKeys = ["command", "file_path", "notebook_path", "url", "path", "pattern", "query", "prompt"]
    /// Fields that never change what a request runs or writes, so leaving them out of the prompt hides nothing.
    static let incidentalKeys: Set<String> = ["description", "timeout", "run_in_background", "offset", "limit"]

    public var id: String
    public var tool: String
    public var detail: String?
    public var shownInFull: Bool

    public init(id: String = UUID().uuidString, tool: String, detail: String?, shownInFull: Bool = false) {
        self.id = id
        self.tool = tool
        self.detail = detail
        self.shownInFull = shownInFull
    }

    /// Nil for anything but a PermissionRequest.
    public init?(hookInput: Data, id: String = UUID().uuidString) {
        guard let object = try? JSONSerialization.jsonObject(with: hookInput) as? [String: Any],
              object["hook_event_name"] as? String == "PermissionRequest",
              let tool = object["tool_name"] as? String
        else { return nil }
        let input = object["tool_input"] as? [String: Any] ?? [:]
        let key = Self.detailKeys.first { input[$0] is String }
        let detail = key.flatMap { input[$0] as? String }
        let whole = key.map { key in
            (detail?.count ?? 0) <= Self.detailLimit
                && input.keys.allSatisfy { $0 == key || Self.incidentalKeys.contains($0) }
        } ?? false
        self.init(
            id: id,
            tool: String(tool.prefix(Self.toolLimit)),
            detail: detail.map { String($0.prefix(Self.detailLimit)) },
            shownInFull: whole && tool.count <= Self.toolLimit
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        tool = try container.decode(String.self, forKey: .tool)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
        // A hook from before this field existed cannot vouch for what it showed.
        shownInFull = try container.decodeIfPresent(Bool.self, forKey: .shownInFull) ?? false
    }

    public func ask(sessionID: String) -> PermissionAsk {
        PermissionAsk(id: id, sessionID: sessionID, tool: tool, detail: detail, shownInFull: shownInFull)
    }
}

/// The app's answer to a waiting hook, and the JSON the hook prints for Claude Code.
public enum PermissionAnswer {
    public static func encode(_ decision: PermissionDecision?) -> Data {
        guard let decision else { return Data() }
        return Data(#"{"decision":"\#(decision.rawValue)"}"#.utf8)
    }

    public static func decode(_ data: Data) -> PermissionDecision? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return nil }
        return object["decision"].flatMap(PermissionDecision.init(rawValue:))
    }

    /// The hook output that allows or denies the prompt.
    public static func hookOutput(_ decision: PermissionDecision) -> Data {
        var verdict: [String: Any] = ["behavior": decision.rawValue]
        if decision == .deny { verdict["message"] = "Denied by the user." }
        let output: [String: Any] = [
            "hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": verdict],
        ]
        return (try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])) ?? Data()
    }
}
