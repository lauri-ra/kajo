import Foundation

/// Everything the collapsed island is allowed to say. No provider text in any
/// case: commands, paths, and agent wording appear only once the island is
/// expanded on purpose. Strings carry no decoration either — the dot, tick, and
/// count suffix belong to whatever draws this, since a notch and a menu-bar item
/// cannot share one pre-formatted string.
public enum CollapsedState: Sendable, Equatable {
    /// Nothing happening, nothing waiting. The resting state, and the one the
    /// island should spend most of its life in.
    case idle

    /// Agents working, none of them blocked. Deliberately just a number.
    case active(count: Int)

    /// Someone is waiting on a human. `headline` is built only from a project
    /// name and a fixed phrase; `overflow` counts other *blocked* items, never
    /// completions; `confidence` is carried so a guess can be drawn more quietly
    /// than a fact.
    case attention(headline: String, overflow: Int, confidence: SignalConfidence)

    /// A turn finished and nobody has looked at it. Passive by design: shown only
    /// when nothing is actually waiting on a person.
    case completion(text: String)
}
