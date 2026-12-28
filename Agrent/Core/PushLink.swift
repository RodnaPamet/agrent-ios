import Foundation

/// What a tapped notification names, read from its `link` (agrent-ios#368).
///
/// ── The server's shape ──
///
/// agri-saas #2076 puts the notification's `linkUrl` beside `aps` as `link`,
/// unchanged and ROOT-RELATIVE, as every web link it builds:
/// `/t/{slug}/farm-tasks/{id}` for a task assigned to the person
/// (`notifications/assignment.ts`), the one notification sent to phones
/// today. The server owns the shape, so a path the phone doesn't know yet is
/// not an error. The app opens as it is.
///
/// ── Only what the app can show ──
///
/// Other paths are built the same way (`/t/{slug}/locations/{id}`,
/// `/t/{slug}/assets/{id}`). Each becomes a case here once the app has a
/// screen for it. A guess at what an unknown path means would open the
/// wrong thing. Backend 1 listed every producer's link on agri-saas #2510.
///
/// ── A Борса conversation (#473) ──
///
/// `exchange-messaging.ts` writes `/t/{slug}/exchange/threads/{threadId}`,
/// first on the owner's approved push list (2026-10-30), and in «Известия».
///
/// ── The one unprefixed task link, in the list only ──
///
/// `field-operation.ts` writes `/farm-tasks/{taskId}`, with no farm (being
/// fixed as agri-saas #2512). «Известия» reads one farm's list, so it can
/// say which farm (`inFarm`). A push can't: its payload names no other
/// farm, and on a phone in two farms a guess opens the wrong farm's task.
/// So without `inFarm` the unprefixed form is no link, as before.
///
/// ── A block, and a listing (#475) ──
///
/// The agro warnings (spray window, disease risk) write
/// `/t/{slug}/locations/{locationId}`: that block's map. A new interest or
/// inquiry on a listing writes `/t/{slug}/exchange/my-interests#listing-{id}`
/// or `my-listings#listing-{id}`, the listing named in the FRAGMENT (kept so
/// web bookmarks keep working, backend 1 on #2510): that listing.
///
/// ── «Известия» itself ──
///
/// The quiet-hours summary (`push-summary.ts`) delivers what a held-back
/// push would have said, and leads to the bell: `/t/{slug}/notifications`
/// (backend 2, 2026-11-09; it sent a bare `/notifications` before, which
/// led nowhere on either client). That farm's «Известия».
///
/// ── A channel post (#584; agri-saas #2987) ──
///
/// A reply to my post or a mention links to its channel, and the post may
/// ride in either of two forms, so whichever the server sends opens it:
///   · `/t/{slug}/channels/{channelId}` — the channel, with the post in the
///     query (`?post=`) or not at all: backend 2's first push sends this
///     (2026-11-13), while no page for one post exists;
///   · `/t/{slug}/channels/{channelId}/posts/{postId}` — once agri-saas #3030
///     adds that page, and a server guard refuses it until then.
/// The slug is the recipient's farm as a navigation shell, never "the farm
/// the post belongs to": channels name no farm.
///
/// ── «За Вас» (#620) ──
///
/// `/t/{slug}/channels/for-you`: the 07:15 channel digest (backend 2,
/// 2026-11-15). On the web `for-you` is a static segment beside
/// `[channelId]`, which Next resolves first; this parser is ordered, so the
/// case sits AHEAD of the channel one, or the link would open a channel
/// named "for-you" and say it is not found.
///
/// ── A personal message (#593; agri-saas #3035) ──
///
/// `/t/{slug}/exchange/threads/dm/{conversationId}`: that conversation. The
/// slug is again only the recipient's farm, since a person-to-person message
/// belongs to no farm.
///
/// ── A night of only personal messages (agri-saas #3133) ──
///
/// `/t/{slug}/exchange/threads`: «Съобщения», from the quiet-hours summary
/// when everything it held was a personal message. A mixed night has no link.
enum PushLink: Equatable, Sendable {
    case task(farm: String, id: String)
    case thread(farm: String, id: String)
    case location(farm: String, id: String)
    case listing(farm: String, id: String)
    case notifications(farm: String)
    case channel(farm: String, id: String, post: String?)
    case forYou(farm: String)
    /// A machine left the farm's area (#574; agri-saas #2948): that machine.
    case machine(farm: String, id: String)
    case directMessage(farm: String, id: String)
    case messages(farm: String)

    /// nil for no link, an absolute URL (never followed: the server sends
    /// paths, so anything else did not come from it), or a path the app
    /// can't show.
    static func parse(_ link: String?, inFarm listFarm: String? = nil) -> PushLink? {
        guard let link, link.hasPrefix("/"), !link.hasPrefix("//"),
              let components = URLComponents(string: link) else { return nil }
        // `path` is decoded, which splits on the separators the server
        // wrote, not ones a percent-encoded id might contain.
        let parts = components.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
            .map(String.init)
        func decoded(_ part: String) -> String? {
            part.removingPercentEncoding.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard parts.first?.isEmpty == true else { return nil }
        if parts.count == 4, parts[1] == "t", parts[3] == "notifications", let farm = decoded(parts[2]) {
            return .notifications(farm: farm)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "channels", parts[4] == "for-you",
           let farm = decoded(parts[2]) {
            return .forYou(farm: farm)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "channels",
           let farm = decoded(parts[2]), let id = decoded(parts[4]) {
            let post = components.queryItems?.first { $0.name == "post" }?.value.flatMap { $0.isEmpty ? nil : $0 }
            return .channel(farm: farm, id: id, post: post)
        }
        if parts.count == 7, parts[1] == "t", parts[3] == "channels", parts[5] == "posts",
           let farm = decoded(parts[2]), let id = decoded(parts[4]), let post = decoded(parts[6]) {
            return .channel(farm: farm, id: id, post: post)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "machines",
           let farm = decoded(parts[2]), let id = decoded(parts[4]) {
            return .machine(farm: farm, id: id)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "farm-tasks",
           let farm = decoded(parts[2]), let id = decoded(parts[4]) {
            return .task(farm: farm, id: id)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "locations",
           let farm = decoded(parts[2]), let id = decoded(parts[4]) {
            return .location(farm: farm, id: id)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "exchange",
           parts[4] == "my-listings" || parts[4] == "my-interests",
           let farm = decoded(parts[2]),
           let fragment = components.fragment, fragment.hasPrefix("listing-"),
           let id = decoded(String(fragment.dropFirst("listing-".count))) {
            return .listing(farm: farm, id: id)
        }
        if parts.count == 7, parts[1] == "t", parts[3] == "exchange", parts[4] == "threads", parts[5] == "dm",
           let farm = decoded(parts[2]), let id = decoded(parts[6]) {
            return .directMessage(farm: farm, id: id)
        }
        if parts.count == 6, parts[1] == "t", parts[3] == "exchange", parts[4] == "threads", parts[5] != "dm",
           let farm = decoded(parts[2]), let id = decoded(parts[5]) {
            return .thread(farm: farm, id: id)
        }
        if parts.count == 5, parts[1] == "t", parts[3] == "exchange", parts[4] == "threads",
           let farm = decoded(parts[2]) {
            return .messages(farm: farm)
        }
        if let listFarm, !listFarm.isEmpty, parts.count == 3, parts[1] == "farm-tasks", let id = decoded(parts[2]) {
            return .task(farm: listFarm, id: id)
        }
        return nil
    }

    /// The farm the link is in.
    var farm: String {
        switch self {
        case .task(let farm, _), .thread(let farm, _), .location(let farm, _), .listing(let farm, _),
             .notifications(let farm), .channel(let farm, _, _), .forYou(let farm), .machine(let farm, _),
             .directMessage(let farm, _), .messages(let farm): farm
        }
    }
}
