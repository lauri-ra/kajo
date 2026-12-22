import Foundation
import Testing

import KajoAgents

@Suite("AttentionItem identity")
struct AttentionItemIDTests {
    private let session = AgentSessionID(
        provider: .claudeCode,
        providerSessionID: "1f7c9a20-4d5e"
    )

    @Test func idUsesProviderSessionKindDiscriminatorInOrder() {
        let id = AttentionItem.makeID(
            sessionID: session,
            kind: .approval,
            discriminator: "toolcall-88"
        )

        #expect(id == "claudeCode:1f7c9a20-4d5e:approval:toolcall-88")
    }

    /// The whole point of the identifier. A completion is announced by more than
    /// one mechanism, so this is the ordinary case, not an edge case.
    @Test func repeatedSignalsForTheSameEventProduceOneID() {
        let first = AttentionItem.makeID(sessionID: session, kind: .readyForReview, discriminator: "turn-3")
        let second = AttentionItem.makeID(sessionID: session, kind: .readyForReview, discriminator: "turn-3")

        #expect(first == second)
    }

    /// Otherwise two different items silently merge and one is never shown.
    @Test func everyComponentAffectsTheID() {
        let baseline = AttentionItem.makeID(sessionID: session, kind: .approval, discriminator: "turn-1")

        let differentProvider = AttentionItem.makeID(
            sessionID: AgentSessionID(provider: .codex, providerSessionID: session.providerSessionID),
            kind: .approval,
            discriminator: "turn-1"
        )
        let differentSession = AttentionItem.makeID(
            sessionID: AgentSessionID(provider: .claudeCode, providerSessionID: "other-session"),
            kind: .approval,
            discriminator: "turn-1"
        )
        let differentKind = AttentionItem.makeID(sessionID: session, kind: .problem, discriminator: "turn-1")
        let differentDiscriminator = AttentionItem.makeID(sessionID: session, kind: .approval, discriminator: "turn-2")

        #expect(Set([baseline, differentProvider, differentSession, differentKind, differentDiscriminator]).count == 5)
    }

    /// Different things from one session must stay apart, even when everything
    /// else about them matches.
    @Test func separateTurnsInOneSessionStayDistinct() {
        let firstTurn = AttentionItem.makeID(sessionID: session, kind: .readyForReview, discriminator: "turn-1")
        let secondTurn = AttentionItem.makeID(sessionID: session, kind: .readyForReview, discriminator: "turn-2")

        #expect(firstTurn != secondTurn)
    }

    @Test func bothIDOverloadsAgree() {
        let fromSessionID = AttentionItem.makeID(sessionID: session, kind: .input, discriminator: "turn-9")
        let fromParts = AttentionItem.makeID(
            provider: session.provider,
            providerSessionID: session.providerSessionID,
            kind: .input,
            discriminator: "turn-9"
        )

        #expect(fromSessionID == fromParts)
    }
}

@Suite("Domain raw values")
struct DomainRawValueTests {
    /// Embedded in identifiers, so a rename splits one item into two across an
    /// app update — the same reason `AgentProvider`'s values are pinned.
    @Test func attentionKindRawValuesAreStable() {
        #expect(AttentionKind.approval.rawValue == "approval")
        #expect(AttentionKind.input.rawValue == "input")
        #expect(AttentionKind.readyForReview.rawValue == "readyForReview")
        #expect(AttentionKind.problem.rawValue == "problem")
    }

    @Test func attentionStatusRawValuesAreStable() {
        #expect(AttentionStatus.pending.rawValue == "pending")
        #expect(AttentionStatus.handled.rawValue == "handled")
        #expect(AttentionStatus.expired.rawValue == "expired")
        #expect(AttentionStatus.dismissed.rawValue == "dismissed")
    }

    @Test func sessionPhaseRawValuesAreStable() {
        #expect(SessionPhase.starting.rawValue == "starting")
        #expect(SessionPhase.running.rawValue == "running")
        #expect(SessionPhase.idle.rawValue == "idle")
        #expect(SessionPhase.ended.rawValue == "ended")
        #expect(SessionPhase.stale.rawValue == "stale")
        #expect(SessionPhase.unknown.rawValue == "unknown")
    }

    /// Capability flags are stored as bit positions in one integer. Reordering
    /// them would silently reinterpret persisted values as different abilities.
    @Test func capabilityBitPositionsAreStable() {
        #expect(ProviderCapabilities.sessionLifecycle.rawValue == 1)
        #expect(ProviderCapabilities.turnLifecycle.rawValue == 2)
        #expect(ProviderCapabilities.toolActivity.rawValue == 4)
        #expect(ProviderCapabilities.permissionVisibility.rawValue == 8)
        #expect(ProviderCapabilities.permissionDecision.rawValue == 16)
        #expect(ProviderCapabilities.inputVisibility.rawValue == 32)
        #expect(ProviderCapabilities.failureSignal.rawValue == 64)
        #expect(ProviderCapabilities.completionMessage.rawValue == 128)
        #expect(ProviderCapabilities.exactSessionFocus.rawValue == 256)
    }

    /// Seeing a permission request and being able to answer it are separate
    /// abilities, and a provider can have the first without the second.
    @Test func capabilitiesCombineIndependently() {
        let visibleOnly: ProviderCapabilities = [.permissionVisibility]
        #expect(visibleOnly.contains(.permissionVisibility))
        #expect(!visibleOnly.contains(.permissionDecision))
    }
}
