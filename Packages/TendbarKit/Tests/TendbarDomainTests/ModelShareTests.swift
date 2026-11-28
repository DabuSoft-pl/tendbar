import Testing
import TendbarDomain

@Suite struct ModelShareTests {
    @Test func namesModelsTheWayPeopleSayThem() {
        #expect(ModelShare.displayName(of: "claude-opus-5-5") == "Opus 5.5")
        #expect(ModelShare.displayName(of: "claude-haiku-4-5-20251001") == "Haiku 4.5")
        #expect(ModelShare.displayName(of: "claude-3-5-sonnet-20241022") == "Sonnet 3.5")
        #expect(ModelShare.displayName(of: "claude-opus-4-6[1m]") == "Opus 4.6")
        #expect(ModelShare.displayName(of: "gpt-x") == "gpt-x")
    }

    @Test func sharesAreLargestFirstAndSkipModelsWithoutOutput() {
        let shares = ModelShare.shares(of: ["claude-haiku-5-5": 1, "claude-opus-5-5": 299, "claude-sonnet-5-5": 0])

        #expect(shares == [ModelShare(name: "Opus 5.5", percent: 100), ModelShare(name: "Haiku 5.5", percent: 0)])
        #expect(ModelShare.shares(of: [:]).isEmpty)
    }
}
