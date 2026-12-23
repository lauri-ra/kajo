import Darwin
import Foundation
import KajoAgents
import SQLite3

/// Notices when an Antigravity tool call waits for the user, which no hook says.
///
/// Antigravity keeps each conversation in a database, with a status for every
/// step. That is not a documented format, so anything unexpected is taken as
/// "not waiting": an update that changes it costs these alerts and nothing else.
/// The database is only ever read, and only while a tool call is open. macOS
/// tells when it changes, so nothing is polled.
@MainActor
public final class AntigravityStepWatcher {
    private final class Conversation {
        let database: String
        let session: String?
        var calls: [Int: (message: ObservationEnvelope, isWaiting: Bool)] = [:]
        var source: (any DispatchSourceFileSystemObject)?
        var isCheckPlanned = false

        init(database: String, session: String?) {
            self.database = database
            self.session = session
        }
    }

    private static let waiting: Int32 = 9

    /// A change is announced slightly before other programs can read it.
    private static let readDelay: DispatchTimeInterval = .milliseconds(50)

    private let onChange: (ObservationEnvelope, _ isWaiting: Bool) -> Void
    private var conversations: [String: Conversation] = [:]

    /// Reports a call with the message that announced it.
    public init(onChange: @escaping (ObservationEnvelope, _ isWaiting: Bool) -> Void) { self.onChange = onChange }

    /// Call for each message, after ingest has seen it.
    public func follow(_ message: ObservationEnvelope) {
        let payload = message.payload
        guard message.provider == .antigravity, let id = payload["conversationId"]?.stringValue else { return }
        let step = payload["stepIdx"]?.numberValue.flatMap { Int(exactly: $0) }

        switch payload["hookEventName"]?.stringValue {
        case "PreToolUse":
            guard let step, let database = Self.database(for: id, transcript: payload["transcriptPath"]?.stringValue)
            else { return }
            let conversation = conversations[id]
                ?? Conversation(database: database, session: payload["rootConversationId"]?.stringValue)
            conversations[id] = conversation
            conversation.calls[step] = (message, false)
            if conversation.source == nil { watch(conversation, id) }
            planCheck(conversation)

        case "PostToolUse":
            guard let step, let conversation = conversations[id] else { return }
            conversation.calls[step] = nil
            if conversation.calls.isEmpty { stop(id) }

        case "PreInvocation", "Stop":
            stop(id)

        default:
            break
        }
    }

    /// For a session that will not report again.
    public func forget(_ session: AgentSessionID) {
        guard session.provider == .antigravity else { return }
        for (id, conversation) in conversations
        where id == session.providerSessionID || conversation.session == session.providerSessionID { stop(id) }
    }

    private func stop(_ id: String) { conversations.removeValue(forKey: id)?.source?.cancel() }

    /// The identifier becomes part of a path, so only the expected form is accepted.
    static func database(for id: String, transcript: String?) -> String? {
        guard UUID(uuidString: id) != nil, let transcript, transcript.hasPrefix("/"),
              let brain = transcript.range(of: "/brain/") else { return nil }
        return "\(transcript[..<brain.lowerBound])/conversations/\(id).db"
    }

    // MARK: - Noticing changes

    /// New data lands in a log next to the database. Antigravity removes the log
    /// while a conversation rests, and then its folder tells when it is back.
    private func watch(_ conversation: Conversation, _ id: String) {
        conversation.source?.cancel()
        conversation.source = nil
        var descriptor = open(conversation.database + "-wal", O_EVTONLY)
        let isLog = descriptor >= 0
        if !isLog { descriptor = open((conversation.database as NSString).deletingLastPathComponent, O_EVTONLY) }
        guard descriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: isLog ? [.write, .extend, .delete, .rename] : .write, queue: .main)
        source.setCancelHandler { [descriptor] in close(descriptor) }
        source.setEventHandler { [weak self, weak conversation] in
            MainActor.assumeIsolated {
                guard let self, let conversation, let source = conversation.source else { return }
                if !isLog || !source.data.isDisjoint(with: [.delete, .rename]) { self.watch(conversation, id) }
                self.planCheck(conversation)
            }
        }
        conversation.source = source
        source.activate()
    }

    private func planCheck(_ conversation: Conversation) {
        guard !conversation.isCheckPlanned else { return }
        conversation.isCheckPlanned = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.readDelay) { [weak self, weak conversation] in
            MainActor.assumeIsolated {
                guard let conversation else { return }
                conversation.isCheckPlanned = false
                self?.check(conversation)
            }
        }
    }

    private func check(_ conversation: Conversation) {
        guard let first = conversation.calls.keys.min(),
              let statuses = Self.statuses(in: conversation.database, from: first) else { return }
        for (step, call) in conversation.calls.sorted(by: { $0.key < $1.key }) {
            let isWaiting = statuses[step] == Self.waiting
            guard isWaiting != call.isWaiting else { continue }
            conversation.calls[step]?.isWaiting = isWaiting
            onChange(call.message, isWaiting)
        }
    }

    /// Nil when the database cannot be read, which says nothing about its steps.
    private static func statuses(in path: String, from first: Int) -> [Int: Int32]? {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(database, 50)
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(database, "SELECT idx, status FROM steps WHERE idx >= ?", -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int64(query, 1, Int64(first)) == SQLITE_OK else { return nil }
        var statuses: [Int: Int32] = [:]
        while true {
            switch sqlite3_step(query) {
            case SQLITE_ROW: statuses[Int(sqlite3_column_int64(query, 0))] = sqlite3_column_int(query, 1)
            case SQLITE_DONE: return statuses
            default: return nil
            }
        }
    }
}
