import Foundation

/// What a notice is about. Each case is a different table on the server, so
/// a DM and an exchange message are different kinds, never one guessed.
enum ReportSubject: Equatable, Sendable, Identifiable {
    case listing(String)
    case exchangeMessage(String)
    case directMessage(String)
    case channelPost(String)
    /// A farm's public page (`/f/{handle}`, agrent-ios #853, App Store 1.2),
    /// named by its HANDLE: the page has no other public id, and the handle
    /// is what the reporter saw. The server copies the page as published at
    /// that moment and pins the farm behind the handle (agri-saas
    /// `trust-safety.ts`), so a decision reaches that farm even if the
    /// handle changes hands, and a moderator can take the page down.
    case profile(handle: String)

    var kind: String {
        switch self {
        case .listing: "LISTING"
        case .exchangeMessage: "MESSAGE"
        case .directMessage: "DIRECT_MESSAGE"
        case .channelPost: "CHANNEL_POST"
        case .profile: "PROFILE"
        }
    }

    var id: String {
        switch self {
        case .listing(let id), .exchangeMessage(let id), .directMessage(let id), .channelPost(let id),
             .profile(let id): id
        }
    }

    /// «Обявата не отговаря на описаното» is about a listing and nothing else.
    var reasons: [ReportReason] {
        ReportReason.allCases.filter { $0 != .misleadingListing || self.kind == "LISTING" }
    }
}
