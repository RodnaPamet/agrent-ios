import Foundation

/// What a notice is about. Each case is a different table on the server, so
/// a DM and an exchange message are different kinds, never one guessed.
enum ReportSubject: Equatable, Sendable, Identifiable {
    case listing(String)
    case exchangeMessage(String)
    case directMessage(String)
    case channelPost(String)

    var kind: String {
        switch self {
        case .listing: "LISTING"
        case .exchangeMessage: "MESSAGE"
        case .directMessage: "DIRECT_MESSAGE"
        case .channelPost: "CHANNEL_POST"
        }
    }

    var id: String {
        switch self {
        case .listing(let id), .exchangeMessage(let id), .directMessage(let id), .channelPost(let id): id
        }
    }

    /// «Обявата не отговаря на описаното» is about a listing and nothing else.
    var reasons: [ReportReason] {
        ReportReason.allCases.filter { $0 != .misleadingListing || self.kind == "LISTING" }
    }
}
