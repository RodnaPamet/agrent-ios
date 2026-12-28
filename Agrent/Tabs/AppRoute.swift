import SwiftUI

/// Every screen a tab pushes, as a value (agrent-ios#194, P4.5).
///
/// ── Why a value and not the view ──
///
/// `NavigationLink { SomeView() }` pushes a view the stack knows nothing
/// about: nothing can ask what is pushed, show something, or empty the stack
/// except the back button. A route is data, so a tab's path in `AppRouter` IS
/// the record of what is pushed. That is what lets a re-tap pop a tab to its
/// root now, and what a link (#206) or a notification (P7.7) will go through
/// later, by `AppRouter.open(_:)`.
///
/// ── Why the cases carry the model, not an id ──
///
/// Every push today starts from a row that already holds the model, and each
/// screen draws from it at once. An id would make all of them fetch what the
/// row already had. A link carries only an id; #206 adds those cases, and the
/// screens that load by one, once the server serves the links.
///
/// ── Hashed by identity ──
///
/// Three of the models are `Equatable` but not `Hashable`, and their payloads
/// — geometry, prices, notes — have no business in a hash. `hash(into:)`
/// takes the case and the id; `==` stays the synthesised full comparison, so
/// equal routes still hash alike, which is all `Hashable` asks.
enum AppRoute: Hashable, Sendable {
    case journalEntry(LogEntry)
    /// A diary record named by id alone: the assistant's (#909). Its screen
    /// reads the record first, then shows it as a row's tap would.
    case journalEntryID(String)
    case listing(ExchangeListing)
    case conversation(threadID: String, commodity: String?)
    case task(WorkItemSummary)
    /// A task named by id alone: a tapped notification's link (#368). Its
    /// screen reads the task first, then shows it as a row's tap would.
    case taskID(String)
    case location(Location)
    /// A block named by id alone: an agro warning's link (#475). Its screen
    /// finds the block in the farm's list first.
    case locationID(String)
    /// A listing named by id alone: a new interest or inquiry (#475).
    case listingID(String)
    /// The name rides along so the header isn't blank while the archive
    /// loads — see `ParcelHistoryView.parcelName`.
    ///
    /// `recordIn` is the parcel in its block when the history was opened from
    /// Карта's map (#387): the history then offers «Ново мероприятие» for
    /// it, which used to be what a tap on the map opened. Nil from Риск,
    /// which has never offered it.
    case parcelHistory(parcelID: String, parcelName: String, recordIn: ParcelInBlock? = nil, outline: Parcel? = nil)
    /// «Съобщения», from Борса's bar (owner, 2026-10-24). Carries nothing: it
    /// is the person's one inbox. «Ферми» had this place until the directory
    /// moved into the board's search.
    case exchangeInbox
    /// A recorded treatment's parcels on a map (#399), read by its handle.
    case treatmentMap(handle: String, title: String)
    /// A farm's public page, on the phone (#536): from Борса's farm search,
    /// a listing's farm, or a `/f/{handle}` link.
    case publicFarm(handle: String)
    /// «Известия», from the quiet-hours summary push. A surface of its own,
    /// so on the bar it opens that tab at its root (`AppRouter.open`).
    case notifications
    /// A channel, or one post's thread in it, from a reply push (#584).
    case channelID(String, post: String?)
    /// «За Вас», from the 07:15 channel digest push (#620).
    case forYou
    /// A machine's day, from its alert push (#574).
    case machineID(String)
    /// A product of the store named by id alone: the assistant's.
    case stockProductID(String)
    /// A personal conversation (#593); `title` is the inbox row's name, for
    /// the title before the first page lands.
    case directConversation(id: String, title: String?)
    /// «Всички на картата» in «По землища» (#807): one землище's fields on
    /// the map, from every block they are in.
    case districtMap(title: String, fieldIDs: [String])
    /// A field's row in «По землища»: its history, in its block. The report
    /// names the field and the block; the outline is read on the way in.
    case parcelInBlockID(parcelID: String, name: String, blockID: String)
    /// «Публичен профил», the farm's page as its admins edit it, from the
    /// publish prompt on «Дом» (#2782). Admin's own row pushes it with a
    /// link of its own; this is the way in from another stack.
    case publicProfileEditor

    func hash(into hasher: inout Hasher) {
        switch self {
        case .journalEntry(let entry): hasher.combine("journalEntry"); hasher.combine(entry.id)
        case .journalEntryID(let id): hasher.combine("journalEntryID"); hasher.combine(id)
        case .listing(let listing): hasher.combine("listing"); hasher.combine(listing.id)
        case .conversation(let threadID, _): hasher.combine("conversation"); hasher.combine(threadID)
        case .task(let summary): hasher.combine("task"); hasher.combine(summary.id)
        case .taskID(let id): hasher.combine("taskID"); hasher.combine(id)
        case .location(let location): hasher.combine("location"); hasher.combine(location.id)
        case .locationID(let id): hasher.combine("locationID"); hasher.combine(id)
        case .listingID(let id): hasher.combine("listingID"); hasher.combine(id)
        case .parcelHistory(let parcelID, _, _, _): hasher.combine("parcelHistory"); hasher.combine(parcelID)
        case .exchangeInbox: hasher.combine("exchangeInbox")
        case .treatmentMap(let handle, _): hasher.combine("treatmentMap"); hasher.combine(handle)
        case .publicFarm(let handle): hasher.combine("publicFarm"); hasher.combine(handle)
        case .notifications: hasher.combine("notifications")
        case .channelID(let id, let post): hasher.combine("channelID"); hasher.combine(id); hasher.combine(post)
        case .forYou: hasher.combine("forYou")
        case .machineID(let id): hasher.combine("machineID"); hasher.combine(id)
        case .stockProductID(let id): hasher.combine("stockProductID"); hasher.combine(id)
        case .directConversation(let id, _): hasher.combine("directConversation"); hasher.combine(id)
        case .districtMap(let title, let ids): hasher.combine("districtMap"); hasher.combine(title); hasher.combine(ids)
        case .parcelInBlockID(let id, _, let blockID): hasher.combine("parcelInBlockID"); hasher.combine(id); hasher.combine(blockID)
        case .publicProfileEditor: hasher.combine("publicProfileEditor")
        }
    }

    /// The tab this screen belongs to: where `AppRouter.open(_:)` shows it
    /// when that tab is on the bar.
    /// The route IS its home tab's root screen: on the bar, opening it
    /// selects the tab rather than pushing a second copy onto it.
    var isSurfaceRoot: Bool {
        if case .notifications = self { return true }
        return false
    }

    var home: AppSurface {
        switch self {
        case .journalEntry, .journalEntryID, .treatmentMap: .journal
        case .listing, .listingID, .conversation, .exchangeInbox, .publicFarm, .directConversation: .exchange
        case .task, .taskID: .tasks
        case .location, .locationID: .locations
        case .parcelHistory: .farmRisk
        case .notifications: .notifications
        // «Канали» is a menu sheet, not a tab; people talk on «Борса».
        case .channelID, .forYou: .exchange
        // The machines live on the farm's map; «Машини» itself is a menu
        // sheet, not a tab.
        case .machineID: .locations
        case .stockProductID: .inventory
        case .districtMap, .parcelInBlockID: .locations
        // Asked for on «Дом», and never opened from a link.
        case .publicProfileEditor: .dashboard
        }
    }

    /// The screen. The ONE place a route becomes a view: `RoutedStack`
    /// registers it once, at the root of every stack that can hold a route.
    /// How far the bottom-left back arrow rises on this screen. A block opens
    /// on its parcel map, which runs to the bottom edge with Apple's logo in
    /// that corner — and the attribution must stay visible.
    var cornerLift: CGFloat {
        switch self {
        case .location, .locationID: FloatingCorner.mapAttributionLift
        default: 0
        }
    }

    @MainActor @ViewBuilder
    var destination: some View {
        switch self {
        case .journalEntry(let entry): JournalDetailView(entry: entry)
        case .journalEntryID(let id): JournalEntryLinkView(entryID: id)
        case .listing(let listing): ListingDetailView(listing: listing)
        case .conversation(let threadID, let commodity):
            ConversationView(threadID: threadID, commodity: commodity)
        case .task(let summary): TaskDetailView(summary: summary)
        case .taskID(let id): TaskLinkView(id: id)
        case .location(let location): ParcelMapView(location: location)
        case .locationID(let id): LocationLinkView(id: id)
        case .listingID(let id): ListingLinkView(id: id)
        case .parcelHistory(let parcelID, let parcelName, let recordIn, let outline):
            ParcelHistoryView(parcelID: parcelID, parcelName: parcelName, recordIn: recordIn, outline: outline)
        case .exchangeInbox: ExchangeInboxScreen()
        case .treatmentMap(let handle, let title): TreatmentMapView(handle: handle, title: title)
        case .publicFarm(let handle): PublicFarmView(handle: handle)
        case .notifications: NotificationsView()
        case .channelID(let id, let post): ChannelLinkView(channelID: id, postID: post)
        case .forYou: ForYouView()
        case .machineID(let id): MachineLinkView(assetID: id)
        case .stockProductID(let id): StockProductLinkView(id: id)
        case .directConversation(let id, let title): DirectConversationView(conversationID: id, title: title)
        case .districtMap(let title, let ids): DistrictFieldsMap(title: title, fieldIDs: Set(ids))
        case .parcelInBlockID(let id, let name, let blockID):
            ParcelInBlockLinkView(parcelID: id, name: name, blockID: blockID)
        case .publicProfileEditor: PublicProfileView()
        }
    }
}

extension AppRoute {
    /// The screen a tapped notification's link opens (#368).
    init(_ link: PushLink) {
        switch link {
        case .task(_, let id): self = .taskID(id)
        // The conversation reads its own commodity with the thread.
        case .thread(_, let id): self = .conversation(threadID: id, commodity: nil)
        case .location(_, let id): self = .locationID(id)
        case .listing(_, let id): self = .listingID(id)
        case .notifications: self = .notifications
        case .channel(_, let id, let post): self = .channelID(id, post: post)
        case .forYou: self = .forYou
        case .machine(_, let id): self = .machineID(id)
        case .directMessage(_, let id): self = .directConversation(id: id, title: nil)
        case .messages: self = .exchangeInbox
        }
    }
}

/// A parcel and the block it is in: what «Ново мероприятие»
/// (`TreatmentEntryFlow`, #612) needs, carried on a history route (#387).
struct ParcelInBlock: Hashable, Sendable {
    let locationID: String
    let parcel: Parcel
}
