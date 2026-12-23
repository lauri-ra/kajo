import Foundation

/// Everything known about *where* a session runs, so the user can be taken back
/// to it. Captured the moment a session appears rather than on click, because a
/// dead process has no parent chain and no terminal. Fields are optional since
/// discoverability varies; even a bare working directory can go on the
/// clipboard.
public struct SessionLocator: Codable, Sendable, Equatable {
    /// The agent process itself.
    public let processID: Int32?

    /// The terminal process hosting the agent, found by walking up the parent
    /// chain. Usually the one that has to be focused, since the agent process has
    /// no window of its own.
    public let terminalProcessID: Int32?

    /// The terminal device the session is attached to. Terminals can often be
    /// asked which tab owns a given device, making this the most precise route to
    /// an exact tab.
    public let ttyPath: String?

    /// Name of the terminal application, as the terminal itself reports it.
    public let terminalProgram: String?

    /// Identifier used to launch or raise the owning application.
    public let applicationBundleID: String?

    public let workingDirectory: String?

    /// Pane identifier when the session runs inside a terminal multiplexer,
    /// which splits one window into several independently addressable panes.
    public let tmuxPane: String?
    public let cmuxPanelID: String?

    /// Ghostty's identifier for a single terminal surface.
    public let ghosttySurfaceID: String?

    /// The owning application's own name for the chat, when it has one.
    public let hostSessionID: String?

    public init(
        processID: Int32? = nil,
        terminalProcessID: Int32? = nil,
        ttyPath: String? = nil,
        terminalProgram: String? = nil,
        applicationBundleID: String? = nil,
        workingDirectory: String? = nil,
        tmuxPane: String? = nil,
        cmuxPanelID: String? = nil,
        ghosttySurfaceID: String? = nil,
        hostSessionID: String? = nil
    ) {
        self.processID = processID
        self.terminalProcessID = terminalProcessID
        self.ttyPath = ttyPath
        self.terminalProgram = terminalProgram
        self.applicationBundleID = applicationBundleID
        self.workingDirectory = workingDirectory
        self.tmuxPane = tmuxPane
        self.cmuxPanelID = cmuxPanelID
        self.ghosttySurfaceID = ghosttySurfaceID
        self.hostSessionID = hostSessionID
    }
}

extension SessionLocator {
    public static let claudeAppBundleID = "com.anthropic.claudefordesktop"

    /// Reads what an agent passes on to its hooks. macOS sets the first variable
    /// for everything an app starts, the Claude app the second for its own chats.
    public init?(environment: [String: String], processID: Int32? = nil) {
        let application = environment["__CFBundleIdentifier"]
        let hostSession = environment["CLAUDE_CODE_HOST_SESSION_ID"]
        guard application != nil || hostSession != nil || processID != nil else { return nil }
        self.init(processID: processID, applicationBundleID: application, hostSessionID: hostSession)
    }

    /// Opens this exact chat in the Claude app. The identifier comes from outside,
    /// so anything but the expected form is refused rather than put in a link.
    public var claudeChatURL: URL? {
        guard applicationBundleID == Self.claudeAppBundleID, let id = hostSessionID,
              id.wholeMatch(of: /local_[A-Za-z0-9\-]{1,64}/) != nil else { return nil }
        return URL(string: "claude://code/continue?session=\(id)")
    }
}
