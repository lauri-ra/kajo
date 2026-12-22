import Foundation

/// Follows one player over time, from two sources: broadcasts, which are quick
/// but carry no artwork, and answers to questions, which can arrive seconds
/// late and describe a track that has already changed.
public struct MusicSession: Equatable, Sendable {

    /// How long paused music stays on the island. Long enough to come back to
    /// after a short interruption, but not for the rest of the day.
    public static let pausedDuration: TimeInterval = 30

    /// How long a button press outranks reports that contradict it. The player
    /// takes seconds to act, and can repeat its old state in the meantime.
    public static let settleDuration: TimeInterval = 4

    private struct Expectation: Equatable, Sendable {
        let isPlaying: Bool
        let until: Date
    }

    private var expectation: Expectation?
    public private(set) var nowPlaying: NowPlaying?

    /// When this stretch of listening began. Changing track does not restart it.
    public private(set) var startedAt: Date?
    private var pausedAt: Date?
    public private(set) var playhead = Playhead()

    /// Counts broadcasts and button presses, to tell whether an answer is older.
    public private(set) var changes = 0

    public init() {}

    /// Returns whether the track changed.
    @discardableResult
    public mutating func receive(_ next: NowPlaying?, now: Date) -> Bool {
        changes += 1
        return apply(next, now: now)
    }

    /// Shows the result of a button press before the player confirms it. Ask the
    /// player again after `settleDuration`, in case the press did not work.
    public mutating func expect(isPlaying: Bool, now: Date) {
        guard let nowPlaying else { return }
        expectation = Expectation(isPlaying: isPlaying, until: now.addingTimeInterval(Self.settleDuration))
        receive(NowPlaying(track: nowPlaying.track, isPlaying: isPlaying, duration: nowPlaying.duration), now: now)
    }

    /// Shows a jump within the track before the player has made it.
    public mutating func jump(to position: TimeInterval, now: Date) {
        guard nowPlaying != nil else { return }
        changes += 1
        playhead = Playhead(position: min(max(0, position), playhead.duration ?? .infinity), date: now,
                            isMoving: playhead.isMoving, duration: playhead.duration)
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
    private mutating func apply(_ reported: NowPlaying?, now: Date) -> Bool {
        let previous = nowPlaying
        var next = reported
        if let expectation, let reported, now < expectation.until, reported.track == previous?.track {
            if reported.isPlaying != expectation.isPlaying {
                next = NowPlaying(track: reported.track, isPlaying: expectation.isPlaying, duration: reported.duration)
            }
        } else {
            expectation = nil
        }
        if next?.isPlaying == true {
            if !isVisible(at: now) { startedAt = now }
            pausedAt = nil
        } else if next == nil {
            startedAt = nil
            pausedAt = nil
        } else if previous?.isPlaying == true {
            pausedAt = now
        }
        let isSameTrack = next?.track == previous?.track
        playhead = Playhead(position: next?.position ?? (isSameTrack ? playhead.elapsed(at: now) : 0),
                            date: now, isMoving: next?.isPlaying == true,
                            duration: next?.duration ?? (isSameTrack ? playhead.duration : nil))
        // Music found already paused was never playing here, so it stays hidden.
        nowPlaying = next
        return !isSameTrack
    }
}
