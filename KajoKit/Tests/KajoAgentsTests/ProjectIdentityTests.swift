import Foundation
import Testing

import KajoAgents

@Suite("ProjectIdentity display name")
struct ProjectIdentityTests {
    private let session = AgentSessionID(
        provider: .claudeCode,
        providerSessionID: "1f7c9a204d5e8b31"
    )

    // MARK: Each rung of the ladder, in order

    @Test func userLabelWinsOverEverything() {
        let project = ProjectIdentity(
            label: "the refactor",
            workingDirectory: "/Users/x/code/auth-api",
            repositoryRoot: "/Users/x/code/auth-api",
            worktreeName: "feat-session-refresh",
            gitBranch: "main"
        )

        #expect(project.displayName(for: session) == "the refactor")
    }

    @Test func worktreeNameWinsWhenThereIsNoLabel() {
        let project = ProjectIdentity(
            workingDirectory: "/Users/x/code/auth-api",
            repositoryRoot: "/Users/x/code/auth-api",
            worktreeName: "feat-session-refresh",
            gitBranch: "main"
        )

        #expect(project.displayName(for: session) == "feat-session-refresh")
    }

    @Test func repositoryAndBranchWinWhenThereIsNoWorktree() {
        let project = ProjectIdentity(
            workingDirectory: "/Users/x/code/auth-api/src",
            repositoryRoot: "/Users/x/code/auth-api",
            gitBranch: "main"
        )

        #expect(project.displayName(for: session) == "auth-api · main")
    }

    /// Must not fall through to the working directory, which for a session
    /// started in a subdirectory would name the wrong thing.
    @Test func repositoryAloneWhenBranchIsUnknown() {
        let project = ProjectIdentity(
            workingDirectory: "/Users/x/code/auth-api/src",
            repositoryRoot: "/Users/x/code/auth-api"
        )

        #expect(project.displayName(for: session) == "auth-api")
    }

    @Test func workingDirectoryWhenThereIsNoRepository() {
        let project = ProjectIdentity(workingDirectory: "/Users/x/scratch/experiment")

        #expect(project.displayName(for: session) == "experiment")
    }

    /// The rung that guarantees a name always exists.
    @Test func providerAndShortSessionIDWhenNothingIsKnown() {
        let project = ProjectIdentity()

        #expect(project.displayName(for: session) == "Claude · 1f7c9a20")
    }

    @Test func fallbackNamesTheRightProvider() {
        let codexSession = AgentSessionID(provider: .codex, providerSessionID: "abcdef123456")

        #expect(ProjectIdentity().displayName(for: codexSession) == "Codex · abcdef12")
    }

    // MARK: Values that are present but carry no information

    /// An empty string satisfies an optional check but renders as nothing.
    @Test func emptyStringsFallThroughToTheNextSource() {
        let project = ProjectIdentity(
            label: "",
            workingDirectory: "/Users/x/scratch/experiment",
            worktreeName: ""
        )

        #expect(project.displayName(for: session) == "experiment")
    }

    @Test func whitespaceOnlyValuesFallThroughToTheNextSource() {
        let project = ProjectIdentity(
            label: "   ",
            workingDirectory: "/Users/x/scratch/experiment",
            worktreeName: "\n\t "
        )

        #expect(project.displayName(for: session) == "experiment")
    }

    @Test func surroundingWhitespaceIsTrimmedRatherThanShown() {
        let project = ProjectIdentity(label: "  the refactor  ")

        #expect(project.displayName(for: session) == "the refactor")
    }

    @Test func blankBranchDoesNotProduceADanglingSeparator() {
        let project = ProjectIdentity(repositoryRoot: "/Users/x/code/auth-api", gitBranch: "  ")

        #expect(project.displayName(for: session) == "auth-api")
    }

    // MARK: Path shapes

    @Test func trailingSlashDoesNotProduceAnEmptyName() {
        let project = ProjectIdentity(workingDirectory: "/Users/x/scratch/experiment/")

        #expect(project.displayName(for: session) == "experiment")
    }

    /// Root has no final component, so it must fall through rather than yield
    /// "/" or an empty string.
    @Test func rootDirectoryFallsThroughToTheFinalRung() {
        let project = ProjectIdentity(workingDirectory: "/")

        #expect(project.displayName(for: session) == "Claude · 1f7c9a20")
    }

    @Test func relativePathStillYieldsItsLastComponent() {
        let project = ProjectIdentity(workingDirectory: "code/auth-api")

        #expect(project.displayName(for: session) == "auth-api")
    }

    // MARK: A name always exists

    @Test func everyCombinationOfMissingFieldsStillProducesAName() {
        let candidates: [ProjectIdentity] = [
            ProjectIdentity(),
            ProjectIdentity(label: ""),
            ProjectIdentity(workingDirectory: ""),
            ProjectIdentity(repositoryRoot: "", gitBranch: ""),
            ProjectIdentity(workingDirectory: "/", repositoryRoot: "/"),
        ]

        for candidate in candidates {
            #expect(!candidate.displayName(for: session).isEmpty)
        }
    }
}
