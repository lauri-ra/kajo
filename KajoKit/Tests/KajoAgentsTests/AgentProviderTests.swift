import Testing

import KajoAgents

@Suite("AgentProvider")
struct AgentProviderTests {
    @Test func rawValuesAreStable() {
        #expect(AgentProvider.claudeCode.rawValue == "claudeCode")
        #expect(AgentProvider.codex.rawValue == "codex")
    }

    @Test func displayNamesMatchIslandCopy() {
        #expect(AgentProvider.claudeCode.displayName == "Claude")
        #expect(AgentProvider.codex.displayName == "Codex")
    }
}
