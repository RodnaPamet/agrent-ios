import Foundation

/// Whether the person has finished speaking (#913), from how loud it is and
/// nothing else: no words are heard here and nothing leaves the phone.
///
/// Loud is measured against the place. In a cab the engine is as loud as a voice
/// in a room, so the quietest moments are the floor, and speech is what stands
/// clearly over it. The floor follows the place slowly upwards and at once
/// downwards: the gaps between words bring it back.
struct SpeechEnd: Equatable {
    enum Verdict: Equatable { case listening, finished, nobody }

    /// People stop for about a second inside a sentence: «600 килограма …
    /// карбамид» is one request (agri-saas #3901).
    static let pause: TimeInterval = 1.6
    /// Nobody has begun by now.
    static let patience: TimeInterval = 9
    /// Shorter than a word: a door, a cough.
    static let aWord: TimeInterval = 0.25
    /// Decibels over the floor.
    static let over: Float = 9
    /// Under this it is silence whatever the floor is.
    static let faintest: Float = -52
    /// How fast the floor follows a louder place, in decibels a second.
    static let climbs: Float = 1.5

    private var floor: Float?
    private var last: TimeInterval = 0
    private var spoken: TimeInterval = 0
    private var quietSince: TimeInterval?

    /// `level` in decibels under full scale, as the recorder measures it.
    mutating func hear(_ level: Float, at time: TimeInterval) -> Verdict {
        let step = max(0, time - last)
        last = time
        let place = floor.map { min(level, $0 + Self.climbs * Float(step)) } ?? level
        floor = place
        if level > max(place + Self.over, Self.faintest) {
            spoken += step
            quietSince = nil
        } else if quietSince == nil {
            quietSince = time
        }
        guard spoken >= Self.aWord else { return time >= Self.patience ? .nobody : .listening }
        guard let quietSince else { return .listening }
        return time - quietSince >= Self.pause ? .finished : .listening
    }
}
