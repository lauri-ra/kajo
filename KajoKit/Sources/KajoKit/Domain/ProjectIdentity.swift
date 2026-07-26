import Foundation

/// What a session is working on, and how to name it on screen. Every field is
/// optional because how much is discoverable varies: some sessions run in a git
/// worktree, some in a plain directory, some where nothing useful was captured.
public struct ProjectIdentity: Codable, Sendable, Equatable {
    /// A name the user chose. Nothing sets this yet; it exists so that when
    /// naming arrives it slots in as the top preference with no other changes.
    public let label: String?

    /// Where the agent was started.
    public let workingDirectory: String?

    /// Top level of the repository, when the session is inside one.
    public let repositoryRoot: String?

    /// The most useful name when present: running parallel agents across
    /// worktrees is exactly where a repository name stops disambiguating.
    public let worktreeName: String?

    public let gitBranch: String?

    public init(
        label: String? = nil,
        workingDirectory: String? = nil,
        repositoryRoot: String? = nil,
        worktreeName: String? = nil,
        gitBranch: String? = nil
    ) {
        self.label = label
        self.workingDirectory = workingDirectory
        self.repositoryRoot = repositoryRoot
        self.worktreeName = worktreeName
        self.gitBranch = gitBranch
    }
}

extension ProjectIdentity {
    /// Separates a repository name from its branch, as in `auth-api · main`.
    static let branchSeparator = " · "

    /// The best available name, taking the first source below that yields
    /// anything. The last rung always succeeds, which is why this takes a session
    /// identifier and why the result is never optional — no caller has to handle
    /// a blank row.
    public func displayName(for sessionID: AgentSessionID) -> String {
        if let label = Self.meaningful(label) {
            return label
        }

        if let worktreeName = Self.meaningful(worktreeName) {
            return worktreeName
        }

        if let repositoryName = Self.lastPathComponent(of: repositoryRoot) {
            if let branch = Self.meaningful(gitBranch) {
                return repositoryName + Self.branchSeparator + branch
            }
            return repositoryName
        }

        if let directoryName = Self.lastPathComponent(of: workingDirectory) {
            return directoryName
        }

        return sessionID.provider.displayName + Self.branchSeparator + sessionID.shortID
    }

    /// The value only if it carries information. A provider reporting `""` or
    /// `"   "` satisfies an optional check but renders as a blank row.
    private static func meaningful(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else { return nil }
        return trimmed
    }

    /// The final component of a path, handling what a plain split on "/" gets
    /// wrong: a trailing slash, and the root directory, which has no name.
    private static func lastPathComponent(of path: String?) -> String? {
        guard let path = meaningful(path) else { return nil }
        let component = URL(fileURLWithPath: path).lastPathComponent
        guard !component.isEmpty, component != "/" else { return nil }
        return component
    }
}
