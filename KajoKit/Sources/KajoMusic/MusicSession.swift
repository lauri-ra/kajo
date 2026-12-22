import Foundation

/// Follows one player over time, from two sources: broadcasts, which are quick
/// but carry no artwork, and answers to questions, which can arrive seconds
/// late and describe a track that has already changed.
public struct MusicSession: Equatable, Sendable {

    /// How long paused music stays on the island. Long enough to come back to
    /// after a short interruption, but not for the rest of the day.
    public static let pausedDuration: TimeInterval = 30

    public private(set) var nowPlaying: NowPlaying?

    /// When this stretch of listening began. Changing track does not restart it.
    public private(set) var startedAt: Date?
    private var pausedAt: Date?

    /// Counts broadcasts, to tell whether an answer is older than one.
    public private(set) var changes = 0

    public init() {}

    /// Returns whether the track changed.
    @discardableResult
    public mutating func receive(_ next: NowPlaying?, now: Date) -> Bool {
        changes += 1
        return apply(next, now: now)
    }

    /// Takes the answer to a question asked when `changes` had the given value.
    /// Returns whether it describes the current track, and so whether artwork
    /// that came with it can be used.
    public mutating func receiveAnswer(_ answer: NowPlaying?, askedAt askedChanges: Int, now: Date) -> Bool {
        if askedChanges == changes { apply(answer, now: now) }
        return answer != nil && answer?.track == nowPlaying?.track
    }

    /// Whether it should be on the island without being asked for.
    public func isVisible(at now: Date) -> Bool {
        guard let nowPlaying else { return false }
        return nowPlaying.isPlaying || hideDeadline.map { now < $0 } ?? false
    }

    /// When paused music leaves the island, or nil if it will not.
    public var hideDeadline: Date? { pausedAt?.addingTimeInterval(Self.pausedDuration) }

    @discardableResult
    private mutating func apply(_ next: NowPlaying?, now: Date) -> Bool {
        let previous = nowPlaying
        if next?.isPlaying == true {
            if !isVisible(at: now) { startedAt = now }
            pausedAt = nil
        } else if next == nil {
            startedAt = nil
            pausedAt = nil
        } else if previous?.isPlaying == true {
            pausedAt = now
        }
        // Music found already paused was never playing here, so it stays hidden.
        nowPlaying = next
        return next?.track != previous?.track
    }
}
