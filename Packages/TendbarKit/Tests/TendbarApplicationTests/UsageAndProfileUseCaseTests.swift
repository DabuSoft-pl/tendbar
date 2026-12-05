import Foundation
import Testing
import TendbarApplication
import TendbarDomain

@MainActor
@Suite struct UsageAndProfileUseCaseTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aReadingIsFiledUnderTheSignedInAccount() {
        let usage = InMemoryUsage()
        let emails = StubEmails()
        emails.emails["/Users/me/.claude-work"] = "work@example.com"
        let alerts = RecordingAlerts()
        let check = CheckLimitWarnings(usage: usage, fired: InMemoryFiredWarnings(), alerts: alerts, flasher: RecordingFlasher(), settings: StubSettings(), clock: FixedClock(date: now))
        let record = RecordUsageReading(repository: usage, output: usage, emails: emails, checkWarnings: check)

        record.execute(UsageReading(
            configDirectory: "/Users/me/.claude-work",
            fiveHour: LimitWindow(usedPercentage: 85, resetsAt: now.addingTimeInterval(3600)),
            sevenDay: nil,
            readAt: now
        ))

        #expect(usage.store.current?.email == "work@example.com")
        #expect(usage.shown.count == 1)
        #expect(alerts.limits.map(\.threshold) == [80])
    }

    @Test func afterAnAccountSwitchOlderSessionsKeepFilingUnderTheirOwnAccount() {
        let usage = InMemoryUsage()
        let emails = StubEmails()
        let check = CheckLimitWarnings(usage: usage, fired: InMemoryFiredWarnings(), alerts: RecordingAlerts(), flasher: RecordingFlasher(), settings: StubSettings(), clock: FixedClock(date: now))
        let record = RecordUsageReading(repository: usage, output: usage, emails: emails, checkWarnings: check)
        let resetsA = now.addingTimeInterval(3 * 86400)
        let resetsB = now.addingTimeInterval(5 * 86400)
        func reading(_ session: String, five: Double, week: Double, resets: Date, at seconds: TimeInterval) -> UsageReading {
            UsageReading(
                configDirectory: nil,
                sessionID: session,
                fiveHour: LimitWindow(usedPercentage: five, resetsAt: now.addingTimeInterval(3600)),
                sevenDay: LimitWindow(usedPercentage: week, resetsAt: resets),
                readAt: now.addingTimeInterval(seconds)
            )
        }

        emails.emails[nil] = "a@example.com"
        record.execute(reading("old", five: 91, week: 22, resets: resetsA, at: 0))
        emails.emails[nil] = "b@example.com"
        record.execute(reading("new", five: 87, week: 35, resets: resetsB, at: 10))
        record.execute(reading("old", five: 92, week: 22, resets: resetsA, at: 20))
        record.execute(reading("new", five: 88, week: 35, resets: resetsB, at: 30))
        record.execute(reading("old", five: 93, week: 22, resets: resetsA, at: 40))

        #expect(usage.store.current?.email == "b@example.com")
        let byEmail = Dictionary(uniqueKeysWithValues: usage.store.accounts.values.map { ($0.email, $0) })
        #expect(byEmail["a@example.com"]?.fiveHour?.usedPercentage == 93)
        #expect(byEmail["b@example.com"]?.fiveHour?.usedPercentage == 88)
        #expect(usage.store.accounts.count == 2)
    }

    @Test func aSessionKeepsItsAccountWhenItsWindowsReset() {
        let usage = InMemoryUsage()
        let emails = StubEmails()
        let check = CheckLimitWarnings(usage: usage, fired: InMemoryFiredWarnings(), alerts: RecordingAlerts(), flasher: RecordingFlasher(), settings: StubSettings(), clock: FixedClock(date: now))
        let record = RecordUsageReading(repository: usage, output: usage, emails: emails, checkWarnings: check)

        emails.emails[nil] = "a@example.com"
        record.execute(UsageReading(configDirectory: nil, sessionID: "old", fiveHour: LimitWindow(usedPercentage: 99, resetsAt: now.addingTimeInterval(60)), sevenDay: nil, readAt: now))
        emails.emails[nil] = "b@example.com"
        record.execute(UsageReading(configDirectory: nil, sessionID: "old", fiveHour: LimitWindow(usedPercentage: 1, resetsAt: now.addingTimeInterval(5 * 3600)), sevenDay: nil, readAt: now.addingTimeInterval(120)))

        #expect(usage.store.accounts.values.map(\.email) == ["a@example.com"])
    }

    @Test func addingAProfileRemembersItsDirectoryOnce() throws {
        let profiles = InMemoryProfiles()
        let add = AddProfile(repository: profiles, directories: StubDirectories())

        try add.execute(name: "work")
        try add.execute(name: "work")

        #expect(profiles.directories == ["/Users/me/.claude-work"])
        #expect(throws: ProfileCreationError.invalidName) { try add.execute(name: "Not Valid") }
    }

    @Test func listsTheDefaultProfileFirstWithItsConnection() {
        let profiles = InMemoryProfiles()
        profiles.directories = ["/Users/me/.claude-work"]
        let connector = StubConnector()
        connector.statuses[nil] = .connected
        let emails = StubEmails()
        emails.emails[nil] = "me@example.com"

        let list = ListProfiles(repository: profiles, emails: emails, connector: connector).execute()

        #expect(list.map(\.directory) == [nil, "/Users/me/.claude-work"])
        #expect(list.map(\.connection) == [.connected, .disconnected])
        #expect(list.first?.email == "me@example.com")
        #expect(list.last?.launchCommand.hasSuffix("claude") == true)
    }

    @Test func withoutTheHelperThereIsNothingToConnect() throws {
        #expect(try CheckHookConnection(connector: nil).execute() == nil)
    }
}

@Suite struct HookAttentionTests {
    private func profile(_ directory: String?, _ connection: HookConnection?) -> ProfileSummary {
        ProfileSummary(directory: directory, email: nil, connection: connection)
    }

    @Test func connectedProfilesAndUnknownOnesNeedNothing() {
        let profiles = [profile(nil, .connected), profile("/a", nil)]

        #expect(HookAttention.profilesNeedingConnect(profiles).isEmpty)
        #expect(HookAttention.worst(of: profiles) == nil)
    }

    @Test func listsEveryProfileThatNeedsConnectInOrder() {
        let profiles = [profile(nil, .otherCopy), profile("/a", .connected), profile("/b", .disconnected)]

        #expect(HookAttention.profilesNeedingConnect(profiles).map(\.directory) == [nil, "/b"])
    }

    @Test func namesTheStateThatLosesTheMostEvents() {
        #expect(HookAttention.worst(of: [profile(nil, .outdated), profile("/a", .otherCopy)]) == .otherCopy)
        #expect(HookAttention.worst(of: [profile(nil, .otherCopy), profile("/a", .disconnected)]) == .disconnected)
        #expect(HookAttention.worst(of: [profile(nil, .disconnected), profile("/a", .helperGone)]) == .helperGone)
    }
}

@MainActor
@Suite struct CollectUsageReadingsTests {
    final class Source: UsageReadingSource {
        var readings: [UsageReading] = []
        var unreadable = false
        func newReadings() -> [UsageReading] { readings }
    }

    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func collect(sessions: [Session], readings: [UsageReading], unreadable: Bool = false) -> InMemoryUsage {
        let usage = InMemoryUsage()
        let check = CheckLimitWarnings(usage: usage, fired: InMemoryFiredWarnings(), alerts: RecordingAlerts(), flasher: RecordingFlasher(), settings: StubSettings(), clock: FixedClock(date: now))
        let source = Source()
        source.readings = readings
        source.unreadable = unreadable
        CollectUsageReadings(
            source: source,
            sessions: InMemorySessions(sessions),
            record: RecordUsageReading(repository: usage, output: usage, emails: StubEmails(), checkWarnings: check),
            output: usage
        ).execute()
        return usage
    }

    private func reading(session: String?) -> UsageReading {
        UsageReading(configDirectory: nil, sessionID: session, fiveHour: LimitWindow(usedPercentage: 10, resetsAt: now.addingTimeInterval(3600)), sevenDay: nil, readAt: now)
    }

    @Test func aKnownSessionsReadingGetsItsProfile() {
        let session = Session(id: "s", terminal: TerminalContext(configDirectory: "/Users/me/.claude-work"), startedAt: now, updatedAt: now)
        let usage = collect(sessions: [session], readings: [reading(session: "s")])
        #expect(usage.store.current?.configDirectory == "/Users/me/.claude-work")
    }

    @Test func tellsTheOutputWhenTheSourceIsUnreadable() {
        #expect(collect(sessions: [], readings: [], unreadable: true).unreadable == [true])
        #expect(collect(sessions: [], readings: []).unreadable == [false])
    }

    @Test func unknownOrAnonymousSessionsAreDropped() {
        let session = Session(id: "s", startedAt: now, updatedAt: now)
        let usage = collect(sessions: [session], readings: [reading(session: "other"), reading(session: nil)])
        #expect(usage.shown.isEmpty)
    }
}
