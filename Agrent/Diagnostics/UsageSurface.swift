extension UsageEvents {
    /// A screen, by its static route: never one with an id in it.
    ///
    /// ── The social screens (owner, 2026-12-20; agri-saas #1201) ──
    ///
    /// Counted so the bottom-bar hub decision has evidence. They are not
    /// `AppSurface` cases on purpose: that enum is what «Долна лента» offers,
    /// and adding a case there would make Канали choosable for the bar, which
    /// is the very decision these counts exist to inform. The values are the
    /// server's (`USAGE_SURFACES`), and the web sends the same ones:
    ///
    /// - A screen with a static route takes the route (`/channels`, the inbox
    ///   at `/exchange/threads`, the farm's `/admin/public-profile`).
    /// - A screen whose route carries an id — a channel, a post, a
    ///   conversation, another farm's page — takes a fixed name. Never the
    ///   route with the id in it, and never the route with the id cut off:
    ///   `/channels` is the directory, and every feed filed under it would
    ///   make the directory look busier by exactly the traffic it leads to.
    enum Surface: Equatable, Sendable {
        case app(AppSurface)
        case mechanisatorHome
        case profile
        case channels
        case channelsForYou
        case channelFeed
        case channelThread
        /// «Съобщения»: exchange threads and personal messages, one inbox.
        case inbox
        case exchangeConversation
        case directConversation
        case publicProfile
        case publicFarm

        var wire: String {
            switch self {
            case .app(let surface): surface.rawValue
            case .mechanisatorHome: "mechanisator_home"
            case .profile: "profile"
            case .channels: "/channels"
            case .channelsForYou: "/channels/for-you"
            case .channelFeed: "channel_feed"
            case .channelThread: "channel_thread"
            case .inbox: "/exchange/threads"
            case .exchangeConversation: "exchange_conversation"
            case .directConversation: "dm_conversation"
            case .publicProfile: "/admin/public-profile"
            case .publicFarm: "public_farm"
            }
        }

        /// Every surface that is not a bottom-bar screen, for the test that
        /// holds each one to the server's list.
        static let screens: [Surface] = [
            .mechanisatorHome, .profile, .channels, .channelsForYou, .channelFeed, .channelThread,
            .inbox, .exchangeConversation, .directConversation, .publicProfile, .publicFarm,
        ]
    }
}
