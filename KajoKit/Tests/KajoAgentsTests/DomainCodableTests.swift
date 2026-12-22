import Foundation
import Testing

import KajoAgents

/// Declaring `Codable` only proves it compiles, not that a value survives the
/// trip. Packed flag sets in particular can encode in a shape that will not read
/// back.
@Suite("Domain encoding round-trips")
struct DomainCodableTests {
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        try decoder.decode(T.self, from: try encoder.encode(value))
    }

    @Test func sessionSurvivesEncodingWithEveryFieldPopulated() throws {
        let session = AgentSession(
            id: AgentSessionID(provider: .codex, providerSessionID: "abc-123"),
            phase: .running,
            project: ProjectIdentity(
                label: "the refactor",
                workingDirectory: "/Users/x/code/auth-api",
                repositoryRoot: "/Users/x/code/auth-api",
                worktreeName: "feat-session-refresh",
                gitBranch: "main"
            ),
            locator: SessionLocator(
                processID: 4321,
                terminalProcessID: 4300,
                ttyPath: "/dev/ttys004",
                terminalProgram: "ghostty",
                applicationBundleID: "com.mitchellh.ghostty",
                workingDirectory: "/Users/x/code/auth-api",
                cmuxPanelID: "panel-7",
                ghosttySurfaceID: "surface-2"
            ),
            capabilities: [.sessionLifecycle, .permissionDecision, .exactSessionFocus],
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            lastActivityAt: Date(timeIntervalSince1970: 1_700_000_600),
            currentActivity: ActivitySummary(
                label: "running tests",
                startedAt: Date(timeIntervalSince1970: 1_700_000_500)
            )
        )

        #expect(try roundTrip(session) == session)
    }

    @Test func sessionSurvivesEncodingWithOnlyRequiredFields() throws {
        let session = AgentSession(
            id: AgentSessionID(provider: .claudeCode, providerSessionID: "minimal"),
            phase: .unknown,
            project: ProjectIdentity(),
            startedAt: Date(timeIntervalSince1970: 0),
            lastActivityAt: Date(timeIntervalSince1970: 0)
        )

        #expect(try roundTrip(session) == session)
    }

    @Test func attentionItemSurvivesEncoding() throws {
        let sessionID = AgentSessionID(provider: .claudeCode, providerSessionID: "abc-123")
        let item = AttentionItem(
            id: AttentionItem.makeID(sessionID: sessionID, kind: .approval, discriminator: "toolcall-1"),
            sessionID: sessionID,
            kind: .approval,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: Date(timeIntervalSince1970: 1_700_000_120),
            title: "Run database migration?",
            summary: "Applies 3 pending migrations",
            action: ProviderAction(toolName: "Bash", displayDetail: "npm run migrate"),
            confidence: .providerConfirmed
        )

        #expect(try roundTrip(item) == item)
    }

    /// The risky one: several booleans packed into a single integer, so a
    /// decoder that misreads the shape hands back different abilities silently.
    @Test func capabilitiesSurviveEncoding() throws {
        let capabilities: ProviderCapabilities = [
            .sessionLifecycle, .turnLifecycle, .permissionVisibility, .failureSignal,
        ]

        let restored = try roundTrip(capabilities)

        #expect(restored == capabilities)
        #expect(restored.contains(.failureSignal))
        #expect(!restored.contains(.permissionDecision))
    }

    @Test func emptyCapabilitiesSurviveEncoding() throws {
        #expect(try roundTrip(ProviderCapabilities()) == ProviderCapabilities())
    }
}
