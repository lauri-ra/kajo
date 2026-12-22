import Foundation
import Testing

import KajoAgents

// MARK: - Fixtures

/// A fixed instant, possible only because the resolver never reads the clock.
private let noon = Date(timeIntervalSince1970: 1_700_000_000)

private func at(_ secondsAfterNoon: TimeInterval) -> Date {
    noon.addingTimeInterval(secondsAfterNoon)
}

private func makeSession(
    _ providerSessionID: String,
    provider: AgentProvider = .claudeCode,
    phase: SessionPhase = .running,
    projectName: String? = nil,
    startedAt: Date = at(-3600)
) -> AgentSession {
    AgentSession(
        id: AgentSessionID(provider: provider, providerSessionID: providerSessionID),
        phase: phase,
        project: ProjectIdentity(label: projectName ?? providerSessionID),
        startedAt: startedAt,
        lastActivityAt: startedAt
    )
}

private func makeItem(
    _ discriminator: String,
    in session: AgentSession,
    kind: AttentionKind,
    confidence: SignalConfidence = .providerConfirmed,
    createdAt: Date,
    expiresAt: Date? = nil,
    status: AttentionStatus = .pending,
    title: String = "A request",
    action: ProviderAction? = nil
) -> AttentionItem {
    AttentionItem(
        id: AttentionItem.makeID(sessionID: session.id, kind: kind, discriminator: discriminator),
        sessionID: session.id,
        kind: kind,
        status: status,
        createdAt: createdAt,
        expiresAt: expiresAt,
        title: title,
        action: action,
        confidence: confidence
    )
}

// MARK: - Bucketing and order

@Suite("PriorityResolver bucketing")
struct PriorityResolverBucketTests {
    private let authAPI = makeSession("sess-auth", projectName: "auth-api")
    private let website = makeSession("sess-web", provider: .codex, projectName: "website")

    /// One item of every kind lands in its own section, in reading order.
    @Test func everyKindReachesItsOwnSectionInOrder() {
        let items = [
            makeItem("t1", in: authAPI, kind: .readyForReview, createdAt: at(-10)),
            makeItem("t2", in: authAPI, kind: .problem, createdAt: at(-20)),
            makeItem("t3", in: website, kind: .approval, createdAt: at(-30)),
        ]

        let buckets = PriorityResolver.buckets(items: items, sessions: [authAPI, website], now: noon)

        #expect(buckets.map(\.kind) == [.needsYou, .problems, .readyForReview, .background])
    }

    /// Same section, approvals first, because a blocked agent cannot proceed.
    @Test func approvalOutranksInputInsideNeedsYou() {
        // The input request is older, which would win if only age mattered.
        let input = makeItem("t1", in: website, kind: .input, createdAt: at(-300))
        let approval = makeItem("t2", in: authAPI, kind: .approval, createdAt: at(-10))

        let buckets = PriorityResolver.buckets(items: [input, approval], sessions: [authAPI, website], now: noon)
        let needsYou = buckets.first { $0.kind == .needsYou }

        #expect(needsYou?.attentionRows.map(\.item.kind) == [.approval, .input])
    }

    /// Both share a heading, but a provider saying "this failed" is a fact and
    /// Kajo noticing silence is a guess. The fact goes first.
    @Test func confirmedProblemOutranksInferredProblem() {
        let inferred = makeItem("t1", in: authAPI, kind: .problem, confidence: .inferred, createdAt: at(-300))
        let confirmed = makeItem("t2", in: website, kind: .problem, confidence: .providerConfirmed, createdAt: at(-10))

        let buckets = PriorityResolver.buckets(items: [inferred, confirmed], sessions: [authAPI, website], now: noon)
        let problems = buckets.first { $0.kind == .problems }

        #expect(problems?.attentionRows.map(\.item.confidence) == [.providerConfirmed, .inferred])
    }

    /// The rule that keeps the queue honest: a forgotten request must not be
    /// pushed down by newer ones.
    @Test func equalRankItemsAreOldestFirst() {
        let newest = makeItem("t1", in: authAPI, kind: .approval, createdAt: at(-10))
        let oldest = makeItem("t2", in: authAPI, kind: .approval, createdAt: at(-600))
        let middle = makeItem("t3", in: authAPI, kind: .approval, createdAt: at(-60))

        let buckets = PriorityResolver.buckets(items: [newest, oldest, middle], sessions: [authAPI], now: noon)
        let needsYou = buckets.first { $0.kind == .needsYou }

        #expect(needsYou?.attentionRows.map(\.item.createdAt) == [at(-600), at(-60), at(-10)])
    }

    /// Same set in both orders, one answer — proving order depends on contents
    /// alone, so rows cannot swap under the pointer between recomputations.
    @Test func identicalTimestampsOrderDeterministicallyByID() {
        let first = makeItem("aaa", in: authAPI, kind: .approval, createdAt: at(-42))
        let second = makeItem("bbb", in: authAPI, kind: .approval, createdAt: at(-42))

        let forwards = PriorityResolver.buckets(items: [first, second], sessions: [authAPI], now: noon)
        let backwards = PriorityResolver.buckets(items: [second, first], sessions: [authAPI], now: noon)

        #expect(forwards == backwards)
        #expect(forwards.first?.attentionRows.map(\.id) == [first.id, second.id])
    }

    /// A heading with nothing under it is noise.
    @Test func emptySectionsAreOmitted() {
        let approval = makeItem("t1", in: authAPI, kind: .approval, createdAt: at(-10))
        let ended = makeSession("sess-done", phase: .ended)

        let buckets = PriorityResolver.buckets(items: [approval], sessions: [ended], now: noon)

        #expect(buckets.map(\.kind) == [.needsYou])
    }

    @Test func nothingWaitingAndNothingRunningYieldsNoSections() {
        #expect(PriorityResolver.buckets(items: [], sessions: [], now: noon).isEmpty)
    }
}

// MARK: - Filtering

@Suite("PriorityResolver filtering")
struct PriorityResolverFilteringTests {
    private let session = makeSession("sess-auth", projectName: "auth-api")

    @Test(arguments: [AttentionStatus.handled, .expired, .dismissed])
    func resolvedItemsLeaveTheQueue(_ status: AttentionStatus) {
        let item = makeItem("t1", in: session, kind: .approval, createdAt: at(-10), status: status)

        #expect(PriorityResolver.buckets(items: [item], sessions: [], now: noon).isEmpty)
        #expect(PriorityResolver.collapsed(items: [item], sessions: [], now: noon) == .idle)
    }

    /// The status flip runs on a timer, so between ticks a passed deadline still
    /// says `pending` — and the island would advertise an abandoned request.
    @Test func aPassedDeadlineRemovesAnItemThatStillSaysPending() {
        let expired = makeItem("t1", in: session, kind: .approval, createdAt: at(-600), expiresAt: at(-1))

        #expect(PriorityResolver.buckets(items: [expired], sessions: [], now: noon).isEmpty)
    }

    @Test func aDeadlineInTheFutureKeepsTheItem() {
        let live = makeItem("t1", in: session, kind: .approval, createdAt: at(-600), expiresAt: at(30))

        #expect(PriorityResolver.buckets(items: [live], sessions: [], now: noon).count == 1)
    }

    /// The boundary is closed: reaching the deadline is expiring, not surviving.
    @Test func aDeadlineExactlyNowCountsAsExpired() {
        let onTheLine = makeItem("t1", in: session, kind: .approval, createdAt: at(-600), expiresAt: noon)

        #expect(PriorityResolver.buckets(items: [onTheLine], sessions: [], now: noon).isEmpty)
    }
}

// MARK: - Background

@Suite("PriorityResolver background section")
struct PriorityResolverBackgroundTests {
    @Test func onlyLiveSessionsAppear() {
        let sessions: [AgentSession] = [
            makeSession("a", phase: .starting),
            makeSession("b", phase: .running),
            makeSession("c", phase: .idle),
            makeSession("d", phase: .unknown),
            makeSession("e", phase: .ended),
            makeSession("f", phase: .stale),
        ]

        let background = PriorityResolver.buckets(items: [], sessions: sessions, now: noon)
            .first { $0.kind == .background }

        #expect(background?.sessions.map(\.providerSessionID) == ["a", "b", "c", "d"])
    }

    @Test func sessionsAreOrderedByStartTimeThenIdentity() {
        let late = makeSession("late", startedAt: at(-60))
        let earlyB = makeSession("b-early", startedAt: at(-600))
        let earlyA = makeSession("a-early", startedAt: at(-600))

        let background = PriorityResolver.buckets(items: [], sessions: [late, earlyB, earlyA], now: noon)
            .first { $0.kind == .background }

        #expect(background?.sessions.map(\.providerSessionID) == ["a-early", "b-early", "late"])
    }
}

// MARK: - Collapsed state

@Suite("PriorityResolver collapsed state")
struct PriorityResolverCollapsedTests {
    private let authAPI = makeSession("sess-auth", projectName: "auth-api")
    private let website = makeSession("sess-web", provider: .codex, projectName: "website")

    @Test func nothingAtAllIsIdle() {
        #expect(PriorityResolver.collapsed(items: [], sessions: [], now: noon) == .idle)
    }

    @Test func workingSessionsAreCounted() {
        let sessions = [
            makeSession("a", phase: .running),
            makeSession("b", phase: .starting),
            makeSession("c", phase: .running),
        ]

        #expect(PriorityResolver.collapsed(items: [], sessions: sessions, now: noon) == .active(count: 3))
    }

    /// The island says "active", so only sessions doing something are counted.
    /// The others still appear as background rows under their real phase.
    @Test func idleAndUnknownSessionsDoNotCountAsActive() {
        let sessions = [
            makeSession("a", phase: .idle),
            makeSession("b", phase: .unknown),
        ]

        #expect(PriorityResolver.collapsed(items: [], sessions: sessions, now: noon) == .idle)
    }

    @Test func aWaitingApprovalTakesTheIsland() {
        let approval = makeItem("t1", in: authAPI, kind: .approval, createdAt: at(-72))

        let state = PriorityResolver.collapsed(items: [approval], sessions: [authAPI], now: noon)

        #expect(state == .attention(headline: "auth-api needs approval", overflow: 0, confidence: .providerConfirmed))
    }

    /// One headline plus a count of the other things blocked behind it.
    @Test func othersBlockedBecomeTheOverflowCount() {
        let approval = makeItem("t1", in: authAPI, kind: .approval, createdAt: at(-72))
        let input = makeItem("t2", in: website, kind: .input, createdAt: at(-34))
        let problem = makeItem("t3", in: website, kind: .problem, createdAt: at(-20))

        let state = PriorityResolver.collapsed(
            items: [approval, input, problem],
            sessions: [authAPI, website],
            now: noon
        )

        #expect(state == .attention(headline: "auth-api needs approval", overflow: 2, confidence: .providerConfirmed))
    }

    /// Nobody is blocked on a finished turn, so it must not pad the count.
    @Test func completionsDoNotInflateTheOverflowCount() {
        let approval = makeItem("t1", in: authAPI, kind: .approval, createdAt: at(-72))
        let finished = makeItem("t2", in: website, kind: .readyForReview, createdAt: at(-5))

        let state = PriorityResolver.collapsed(
            items: [approval, finished],
            sessions: [authAPI, website],
            now: noon
        )

        #expect(state == .attention(headline: "auth-api needs approval", overflow: 0, confidence: .providerConfirmed))
    }

    @Test func aConfirmedProblemOutranksAnUnseenCompletion() {
        let finished = makeItem("t1", in: website, kind: .readyForReview, createdAt: at(-240))
        let failed = makeItem("t2", in: authAPI, kind: .problem, createdAt: at(-5))

        let state = PriorityResolver.collapsed(items: [finished, failed], sessions: [authAPI, website], now: noon)

        #expect(state == .attention(headline: "auth-api failed", overflow: 0, confidence: .providerConfirmed))
    }

    /// A guess must not sound or look like a fact, so both the wording and the
    /// carried confidence differ from a confirmed failure.
    @Test func anInferredProblemIsWordedAndFlaggedAsAGuess() {
        let stalled = makeItem("t1", in: authAPI, kind: .problem, confidence: .inferred, createdAt: at(-5))

        let state = PriorityResolver.collapsed(items: [stalled], sessions: [authAPI], now: noon)

        #expect(state == .attention(headline: "auth-api may have stopped", overflow: 0, confidence: .inferred))
    }

    @Test func anInferredProblemOutranksCompletionsWithoutCountingThem() {
        let earlier = makeItem("t1", in: website, kind: .readyForReview, createdAt: at(-240))
        let stalled = makeItem("t2", in: authAPI, kind: .problem, confidence: .inferred, createdAt: at(-5))
        let later = makeItem("t3", in: website, kind: .readyForReview, createdAt: at(-1))

        let state = PriorityResolver.collapsed(
            items: [earlier, later, stalled],
            sessions: [authAPI, website],
            now: noon
        )

        #expect(state == .attention(headline: "auth-api may have stopped", overflow: 0, confidence: .inferred))
    }

    @Test func aConfirmedProblemOutranksAnOlderInferredProblem() {
        let stalled = makeItem("t1", in: authAPI, kind: .problem, confidence: .inferred, createdAt: at(-240))
        let finished = makeItem("t2", in: website, kind: .readyForReview, createdAt: at(-20))
        let failed = makeItem("t3", in: website, kind: .problem, createdAt: at(-5))

        let state = PriorityResolver.collapsed(
            items: [stalled, finished, failed],
            sessions: [authAPI, website],
            now: noon
        )

        #expect(state == .attention(headline: "website failed", overflow: 1, confidence: .providerConfirmed))
    }

    @Test func aFinishedTurnWithNothingBlockedShowsAsACompletion() {
        let finished = makeItem("t1", in: website, kind: .readyForReview, createdAt: at(-18))

        let state = PriorityResolver.collapsed(items: [finished], sessions: [website], now: noon)

        #expect(state == .completion(text: "website ready"))
    }

    /// Completions are passive: while anything waits on a person, the completion
    /// stays out of the collapsed island entirely.
    @Test func aCompletionNeverDisplacesSomethingBlocked() {
        let finished = makeItem("t1", in: website, kind: .readyForReview, createdAt: at(-240))
        let input = makeItem("t2", in: authAPI, kind: .input, createdAt: at(-5))

        let state = PriorityResolver.collapsed(items: [finished, input], sessions: [authAPI, website], now: noon)

        #expect(state == .attention(headline: "auth-api needs input", overflow: 0, confidence: .providerConfirmed))
    }

    /// A request can outlive the session that raised it, and the naming ladder's
    /// last rung supplies a name rather than leaving the headline blank.
    @Test func anItemFromAnUnknownSessionStillGetsAName() {
        let orphan = makeItem("t1", in: makeSession("9f3c1a2b7d4e"), kind: .approval, createdAt: at(-5))

        let state = PriorityResolver.collapsed(items: [orphan], sessions: [], now: noon)

        #expect(state == .attention(headline: "Claude · 9f3c1a2b needs approval", overflow: 0, confidence: .providerConfirmed))
    }
}

// MARK: - Completion decay

@Suite("PriorityResolver completion decay")
struct PriorityResolverCompletionDecayTests {
    @Test func aCompletionLeavesTheCollapsedIslandAtFiveMinutes() {
        let session = makeSession("website", phase: .idle)
        let finished = makeItem("t1", in: session, kind: .readyForReview, createdAt: noon)

        #expect(PriorityResolver.collapsed(items: [finished], sessions: [session], now: at(299))
            == .completion(text: "website ready"))
        #expect(PriorityResolver.collapsed(items: [finished], sessions: [session], now: at(300))
            == .idle)
    }

    @Test(arguments: [SessionPhase.running, .idle])
    func aSixMinuteOldCompletionStaysInReviewButReleasesTheIsland(_ phase: SessionPhase) {
        let session = makeSession("website", phase: phase)
        let finished = makeItem("t1", in: session, kind: .readyForReview, createdAt: at(-360))

        let collapsed = PriorityResolver.collapsed(items: [finished], sessions: [session], now: noon)
        let review = PriorityResolver.buckets(items: [finished], sessions: [session], now: noon)
            .first { $0.kind == .readyForReview }

        #expect(collapsed == (phase == .running ? .active(count: 1) : .idle))
        #expect(review?.attentionRows.map(\.item) == [finished])
    }

    @Test func anOlderCompletionDoesNotHideARecentOne() {
        let website = makeSession("website", phase: .idle)
        let authAPI = makeSession("auth-api", phase: .idle)
        let old = makeItem("t1", in: website, kind: .readyForReview, createdAt: at(-360))
        let recent = makeItem("t2", in: authAPI, kind: .readyForReview, createdAt: at(-60))
        let items = [recent, old]
        let sessions = [website, authAPI]

        #expect(PriorityResolver.collapsed(items: items, sessions: sessions, now: noon)
            == .completion(text: "auth-api ready"))

        let review = PriorityResolver.buckets(items: items, sessions: sessions, now: noon)
            .first { $0.kind == .readyForReview }
        #expect(review?.attentionRows.map(\.item) == [old, recent])
    }

    @Test func anOlderApprovalStillTakesTheCollapsedIsland() {
        let session = makeSession("auth-api")
        let approval = makeItem("t1", in: session, kind: .approval, createdAt: at(-360))

        #expect(PriorityResolver.collapsed(items: [approval], sessions: [session], now: noon)
            == .attention(headline: "auth-api needs approval", overflow: 0, confidence: .providerConfirmed))
    }
}

// MARK: - Collapsed safety

@Suite("Collapsed island leaks no provider text")
struct CollapsedSafetyTests {
    /// A command an agent wants to run must never appear before the island is
    /// deliberately expanded. Title and summary carry the same text, so this
    /// fails if a headline is ever built from any provider-supplied field.
    @Test func noProviderTextCanReachACollapsedHeadline() {
        let danger = "rm -rf ~/Library/Keychains"
        let session = makeSession("sess-auth", projectName: "auth-api")

        let kinds: [(AttentionKind, SignalConfidence)] = [
            (.approval, .providerConfirmed),
            (.input, .providerConfirmed),
            (.problem, .providerConfirmed),
            (.problem, .inferred),
            (.readyForReview, .providerConfirmed),
        ]

        for (kind, confidence) in kinds {
            let item = AttentionItem(
                id: AttentionItem.makeID(sessionID: session.id, kind: kind, discriminator: "t1"),
                sessionID: session.id,
                kind: kind,
                createdAt: at(-5),
                title: danger,
                summary: danger,
                action: ProviderAction(toolName: danger, displayDetail: danger),
                confidence: confidence
            )

            let text: String
            switch PriorityResolver.collapsed(items: [item], sessions: [session], now: noon) {
            case .attention(let headline, _, _): text = headline
            case .completion(let completion): text = completion
            case .idle, .active: text = ""
            }

            #expect(!text.contains("rm -rf"), "leaked provider text for \(kind)/\(confidence)")
            #expect(text.hasPrefix("auth-api "), "headline was not built from the project name for \(kind)")
        }
    }
}
