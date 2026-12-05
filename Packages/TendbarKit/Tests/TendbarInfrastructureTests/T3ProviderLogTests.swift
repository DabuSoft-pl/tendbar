import Foundation
import Testing
import TendbarDomain
@testable import TendbarInfrastructure

@Suite struct T3ProviderLogTests {
    static func line(session: String = "s1", five: String = #""five_hour":{"utilization":0.05,"resetsAt":1796471400,"status":"allowed"},"#, writtenAt: String = #","written_at":"2026-12-05T07:41:00.500Z""#) -> String {
        #"[2026-12-05T07:41:00.000Z] NTIVE: {"provider":"claudeAgent","providerSessionId":"p","event":{"direction":"incoming","stage":"decoded","payload":{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","unifiedWindows":{\#(five)"seven_day":{"utilization":0.04,"resetsAt":1796619600,"status":"allowed"}}},"session_id":"\#(session)"\#(writtenAt)}}}"#
    }

    static func reading(_ line: String) throws -> UsageReading {
        guard case .reading(let reading) = T3ProviderLogParser.parse(line) else { throw ParseFailure() }
        return reading
    }

    struct ParseFailure: Error {}

    @Test func readsBothWindows() throws {
        let reading = try Self.reading(Self.line())
        #expect(reading.fiveHour == LimitWindow(usedPercentage: 5, resetsAt: Date(timeIntervalSince1970: 1_796_471_400)))
        #expect(reading.sevenDay?.usedPercentage == 4)
        #expect(reading.sessionID == "s1")
        #expect(reading.configDirectory == nil)
        #expect(reading.readAt == Date(timeIntervalSince1970: 1_796_456_460.5))
    }

    @Test func aMessageQuotingTheEventIsIgnored() {
        let quoted = #"[2026-12-05T07:41:00.000Z] NTIVE: {"provider":"claudeAgent","event":{"direction":"incoming","payload":{"type":"assistant","text":"payload\":{\"type\":\"rate_limit_event"}}}"#
        #expect(T3ProviderLogParser.parse(quoted) == .other)
        #expect(T3ProviderLogParser.parse("garbage") == .other)
    }

    @Test func aEventItCannotReadIsUnreadable() {
        #expect(T3ProviderLogParser.parse(Self.line().replacingOccurrences(of: "unifiedWindows", with: "windows")) == .unreadable)
        #expect(T3ProviderLogParser.parse(#"{"payload":{"type":"rate_limit_event""#) == .unreadable)
        #expect(T3ProviderLogParser.parse(Self.line(five: "", writtenAt: "").replacingOccurrences(of: "seven_day", with: "week")) == .unreadable)
    }

    @Test func otherProvidersAreNotOurs() {
        #expect(T3ProviderLogParser.parse(Self.line().replacingOccurrences(of: "claudeAgent", with: "codex")) == .other)
    }

    @Test func aLoneSevenDayWindowIsKept() throws {
        let reading = try Self.reading(Self.line(five: ""))
        #expect(reading.fiveHour == nil)
        #expect(reading.sevenDay != nil)
    }

    @Test func theBracketTimestampStandsInForWrittenAt() throws {
        let reading = try Self.reading(Self.line(writtenAt: ""))
        #expect(reading.readAt == Date(timeIntervalSince1970: 1_796_456_460))
    }
}

@MainActor
@Suite struct T3ProviderLogUsageSourceTests {
    let directory: URL
    var file: URL { directory.appending(path: "events.abc.log") }

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "tendbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func append(_ text: String, to url: URL? = nil) throws {
        let url = url ?? file
        if let handle = try? FileHandle(forWritingTo: url) {
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
        } else {
            try Data(text.utf8).write(to: url)
        }
    }

    @Test func eachLineGivesOneReading() throws {
        let source = T3ProviderLogUsageSource(directory: directory)
        #expect(source.newReadings().isEmpty)
        try append(T3ProviderLogTests.line(session: "a") + "\nnoise\n")
        #expect(source.newReadings().map(\.sessionID) == ["a"])
        #expect(source.newReadings().isEmpty)
        try append(T3ProviderLogTests.line(session: "b") + "\n")
        #expect(source.newReadings().map(\.sessionID) == ["b"])
    }

    @Test func aPartialLineWaitsForItsNewline() throws {
        let source = T3ProviderLogUsageSource(directory: directory)
        let full = T3ProviderLogTests.line(session: "a")
        try append(String(full.prefix(40)))
        #expect(source.newReadings().isEmpty)
        try append(String(full.dropFirst(40)))
        #expect(source.newReadings().isEmpty)
        try append("\n")
        #expect(source.newReadings().map(\.sessionID) == ["a"])
    }

    @Test func aRewrittenSmallerFileStartsOver() throws {
        let source = T3ProviderLogUsageSource(directory: directory)
        try append(T3ProviderLogTests.line(session: "a") + "\n" + T3ProviderLogTests.line(session: "b") + "\n")
        #expect(source.newReadings().count == 2)
        try Data((T3ProviderLogTests.line(session: "c") + "\n").utf8).write(to: file)
        #expect(source.newReadings().map(\.sessionID) == ["c"])
    }

    @Test func rotatedFilesAreIgnored() throws {
        let source = T3ProviderLogUsageSource(directory: directory)
        try append(T3ProviderLogTests.line() + "\n", to: directory.appending(path: "events.abc.log.1"))
        #expect(source.newReadings().isEmpty)
    }

    @Test func anUnreadableLineSetsTheFlagAndALaterReadingClearsIt() throws {
        let source = T3ProviderLogUsageSource(directory: directory)
        #expect(!source.unreadable)
        try append(T3ProviderLogTests.line().replacingOccurrences(of: "unifiedWindows", with: "windows") + "\n")
        #expect(source.newReadings().isEmpty)
        #expect(source.unreadable)
        try append(T3ProviderLogTests.line(session: "a") + "\n")
        #expect(source.newReadings().map(\.sessionID) == ["a"])
        #expect(!source.unreadable)
    }

    @Test func aMissingFolderGivesNothing() {
        #expect(T3ProviderLogUsageSource(directory: directory.appending(path: "none")).newReadings().isEmpty)
    }
}
