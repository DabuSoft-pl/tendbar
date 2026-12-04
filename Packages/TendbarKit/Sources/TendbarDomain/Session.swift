import Foundation

public enum SessionState: String, Sendable, CaseIterable {
    case idle
    case working
    case needsYou
    case done
    case failed
    case ended
}

public struct TerminalContext: Sendable, Equatable {
    public var program: String?
    /// The app the terminal runs in (`__CFBundleIdentifier`), which also tells VS Code from Cursor.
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
    /// The Claude Code process and when it started, so a session whose process is gone can be told apart from a
    /// new process that got the same id.
    public var processID: Int32?
    public var processStartedAt: Double?
    /// The session of the app hosting Claude Code: the Claude desktop app's `local_…` id or a T3 Code thread id.
    public var hostSessionID: String?

    public static let claudeDesktopBundleID = "com.anthropic.claudefordesktop"
    public static let t3CodeBundleID = "com.t3tools.t3code"

    /// The Claude desktop app runs this session and shows its own notifications and permission prompts.
    public var isClaudeDesktop: Bool {
        hostBundleID == Self.claudeDesktopBundleID
    }

    public init(
        program: String? = nil,
        hostBundleID: String? = nil,
        itermSessionID: String? = nil,
        terminalSessionID: String? = nil,
        tty: String? = nil,
        configDirectory: String? = nil,
        weztermPane: String? = nil,
        weztermSocket: String? = nil,
        kittyWindowID: String? = nil,
        kittySocket: String? = nil,
        tmuxPane: String? = nil,
        tmuxSocket: String? = nil,
        processID: Int32? = nil,
        processStartedAt: Double? = nil,
        hostSessionID: String? = nil
    ) {
        self.program = program
        self.hostBundleID = hostBundleID
        self.itermSessionID = itermSessionID
        self.terminalSessionID = terminalSessionID
        self.tty = tty
        self.configDirectory = configDirectory
        self.weztermPane = weztermPane
        self.weztermSocket = weztermSocket
        self.kittyWindowID = kittyWindowID
        self.kittySocket = kittySocket
        self.tmuxPane = tmuxPane
        self.tmuxSocket = tmuxSocket
        self.processID = processID
        self.processStartedAt = processStartedAt
        self.hostSessionID = hostSessionID
    }
}

public struct Session: Sendable, Identifiable, Equatable {
    public var id: String
    public var cwd: String?
    public var transcriptPath: String?
    public var terminal: TerminalContext
    public var state: SessionState
    public var startedAt: Date
    public var updatedAt: Date
    /// When the current or last turn began, so a working session can say how long it has been at it.
    public var turnStartedAt: Date?
    /// When the session began waiting for you, while it does.
    public var waitingSince: Date?
    /// How long the current or last turn spent waiting for you, so its working time can leave the waits out.
    public var turnWaited: TimeInterval
    /// A reminder about the current wait went out already.
    public var remindedWait: Bool
    /// The user was told this working session has gone quiet; cleared by the next event.
    public var flaggedQuiet: Bool
    /// The subagent whose permission prompt the session waits on; nil for the main thread.
    public var waitingAgent: String?
    /// Subagents started and not yet stopped, so a main-thread Stop can wait for background ones.
    public var runningAgents: Set<String>
    /// The main thread stopped while subagents still ran; the last SubagentStop finishes the turn.
    public var stopDeferred: Bool
    /// When the main thread stopped with no subagent known yet; done waits out `SessionStore.stopGrace` from here.
    public var stoppedAt: Date?
    /// A subagent once started after the main thread stopped (PA3's background agent), so done waits longer.
    public var usesBackgroundAgents: Bool
    /// A subagent stopped since the last prompt: the background agent already answered, so the turn's Stop needs
    /// only the short grace. Not persisted; a restart mid-turn falls back to the long grace.
    public var agentStoppedThisTurn = false
    /// The background agent resumed this turn without a prompt (PA3 after a picker or a hand-back), so its
    /// SubagentStop may be the turn's only end. Not persisted.
    public var resumedByAgent = false
    public var unread: Bool
    public var message: String?
    public var preview: String?
    /// The name Claude Code gave the conversation (the terminal tab shows the same), once it has one.
    public var title: String?
    /// Output tokens per model id across the transcript and its subagents', read after each Stop.
    public var modelTokens: [String: Int]

    public init(
        id: String,
        cwd: String? = nil,
        transcriptPath: String? = nil,
        terminal: TerminalContext = TerminalContext(),
        state: SessionState = .idle,
        startedAt: Date,
        updatedAt: Date,
        turnStartedAt: Date? = nil,
        waitingSince: Date? = nil,
        turnWaited: TimeInterval = 0,
        remindedWait: Bool = false,
        flaggedQuiet: Bool = false,
        waitingAgent: String? = nil,
        runningAgents: Set<String> = [],
        stopDeferred: Bool = false,
        stoppedAt: Date? = nil,
        usesBackgroundAgents: Bool = false,
        unread: Bool = false,
        message: String? = nil,
        preview: String? = nil,
        title: String? = nil,
        modelTokens: [String: Int] = [:]
    ) {
        self.id = id
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.terminal = terminal
        self.state = state
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.turnStartedAt = turnStartedAt
        self.waitingSince = waitingSince
        self.turnWaited = turnWaited
        self.remindedWait = remindedWait
        self.flaggedQuiet = flaggedQuiet
        self.waitingAgent = waitingAgent
        self.runningAgents = runningAgents
        self.stopDeferred = stopDeferred
        self.stoppedAt = stoppedAt
        self.usesBackgroundAgents = usesBackgroundAgents
        self.unread = unread
        self.message = message
        self.preview = preview
        self.title = title
        self.modelTokens = modelTokens
    }

    public var folderName: String {
        cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? String(id.prefix(8))
    }

    /// What the session is called on screen: Claude Code's title for it, or its folder until there is one.
    public var displayName: String {
        title ?? folderName
    }

    public var configDirectory: String? {
        terminal.configDirectory
    }
}
