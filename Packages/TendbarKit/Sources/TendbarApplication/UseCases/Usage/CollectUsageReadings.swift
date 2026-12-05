import TendbarDomain

/// Files the readings of an extra source under the profile of the Claude Code session they belong to. A reading of a
/// session Tendbar has not seen has no known account, so it is dropped.
@MainActor
public final class CollectUsageReadings {
    private let source: UsageReadingSource
    private let sessions: SessionRepository
    private let record: RecordUsageReading
    private let output: UsageOutput

    public init(source: UsageReadingSource, sessions: SessionRepository, record: RecordUsageReading, output: UsageOutput) {
        self.source = source
        self.sessions = sessions
        self.record = record
        self.output = output
    }

    public func execute() {
        let known = sessions.load().sessions
        for var reading in source.newReadings() {
            guard let id = reading.sessionID, let session = known[id] else { continue }
            reading.configDirectory = session.configDirectory
            record.execute(reading)
        }
        output.showSourceUnreadable(source.unreadable)
    }
}
