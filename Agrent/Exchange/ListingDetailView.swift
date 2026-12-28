import SwiftUI

/// When the interests in your own offer are read again.
private struct InterestsRead: Equatable {
    let status: ExchangeListingStatus
    let isActive: Bool
}

struct ListingDetailView: View {
    let listing: ExchangeListing
    /// Its status, and «Оттегли» / «Изпълнена» on your own (#478).
    @State private var custody: ListingCustody
    /// The listing as the pencil last saved it, or as a live signal had it read
    /// again (#900), which the screen shows from then on.
    @State private var current = ListingLive()
    @State private var editing = false
    @State private var reporting: ReportSubject?
    @State private var opener = ListingThreadOpener()
    /// The interests in your own listing, answered here (#1002).
    @State private var interests = ListingInterests()
    /// The conversation goes onto Борса's stack as a value once the server
    /// answers with its id (#194) — a push no tap starts directly.
    @Environment(\.pushRoute) private var pushRoute
    @Environment(\.scenePhase) private var scenePhase
    /// Whether this listing is still on screen when that answer comes. A
    /// conversation opening after the person has gone back must not land on
    /// whatever they went back to. `navigationDestination(item:)` gave this
    /// for free — its destination left with the listing; a push onto the
    /// stack doesn't.
    @State private var isShown = false
    @Environment(\.preparedMessage) private var prepared
    @State private var user = CurrentUserStore.shared
    @State private var flags = FeatureFlags.shared
    /// The seller's farm page, while it's open.
    @Environment(\.dynamicTypeSize) private var typeSize

    init(listing: ExchangeListing) {
        self.listing = listing
        _custody = State(initialValue: ListingCustody(status: listing.status))
    }

    private var shown: ExchangeListing { current.latest ?? listing }

    /// Nothing is read under a form, a question's answer or another screen.
    private var mayReread: Bool {
        isShown && !editing && reporting == nil && custody.sending == nil && interests.sending == nil
    }

    /// The pencil (owner, 2026-10-31): your own listing, while it can still
    /// change, for a person who may write, and once the server sends the
    /// listing's stored values (`edit`, agri-saas #2543) — which is also
    /// what keeps it off against a server that cannot take an edit.
    private var mayEdit: Bool {
        guard shown.isOwn, shown.edit != nil, user.user?.mayWrite ?? false else { return false }
        return custody.status == .active || custody.status == .expired
    }

    var body: some View {
        List {
            // ON THE PAGE, as every list is (#164) — until then this was the
            // system's grouped grey under the app's green bar. `Group` hands
            // `pageRow()` to every section it resolves to, the ones behind an
            // `if` included: one line, as in `PageForm`, rather than seven.
            Group {
                Section {
                    ValueRow("Култура") { Text(CommodityName.canonical(shown.commodity) ?? shown.commodity) }
                    ValueRow("Тип") { Text(shown.kind.label) }
                    ValueRow("Посока") { Text(shown.side.label) }
                    if let quantity = shown.quantityTonnes {
                        ValueRow("Количество") { Text("\(Exchange.tonnes(quantity) ?? quantity) т") }
                    }
                    if let price = shown.pricePerTonne {
                        ValueRow("Цена / т") {
                            Text("\(Exchange.money(price) ?? price) \(shown.priceCurrency ?? "")")
                        }
                    }
                    ValueRow("Състояние") { Text(custody.status.label) }
                    if current.isGone {
                        Text("Тази обява вече не се показва в Борсата.")
                            .foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Near the top: the alert about a first interest opens here.
                if shown.isOwn {
                    ListingInterestsSections(interests: interests, listingID: shown.id, side: shown.side,
                                             status: custody.status, mayWrite: user.user?.mayWrite ?? false)
                }

                if let region = shown.region {
                    Section(titled: "Регион") {
                        ValueRow(region) { Text(shown.regionCode ?? "") }
                    }
                }

                // Public plaintext by design — sanitised server-side and
                // deliberately not encrypted, because cross-tenant readability is
                // what the marketplace is for. Absent when the seller wrote none.
                if let description = shown.description, !description.isEmpty {
                    Section(titled: "Описание") { Text(description) }
                }
                if let seller = shown.sellerDisplayName, !seller.isEmpty {
                    Section(titled: "Продавач") {
                        Text(seller)
                        // A listing published as the farm (P6.7): the name is
                        // the farm's verified one, and its page opens here as
                        // «Ферми» opens it. Behind the same flag, because
                        // `/f/` answers only while the flag is on.
                        if flags.isOn(FarmBrandAPI.flag), let handle = shown.farmHandle?.recorded {
                            Button {
                                // On the phone now (#536), not Safari's view.
                                pushRoute(.publicFarm(handle: handle))
                            } label: {
                                // Without its icon and with soft hyphens at the
                                // accessibility sizes: AX5 broke «Страница / та»
                                // beside the icon and «стопанство / то» without it.
                                if typeSize.isAccessibilitySize {
                                    Text(SoftHyphens.display("Страницата на стопанството"))
                                } else {
                                    Label("Страницата на стопанството", systemImage: "chevron.right")
                                }
                            }
                            .accessibilityLabel("Страницата на стопанството")
                            .accessibilityHint("Отваря публичната страница на стопанството.")
                            .accessibilityInputLabels(A11y.spokenNames("Страницата на стопанството", "Farm page"))
                        }
                    }
                }

                Section {
                    ValueRow("Публикувана") {
                        Text(BgDate.full(shown.createdAt))
                    }
                    if let expires = shown.expiresAt {
                        ValueRow("Валидна до") {
                            Text(BgDate.full(expires))
                        }
                    }
                }

                // An open listing only, as on the web: a closed one is
                // refused by the route anyway (`LISTING_NOT_FOUND`), so the
                // button would only ever say it can't.
                if custody.status == .active, !current.isGone {
                    ListingShareSection(listing: shown)
                }

                if shown.isOwn {
                    Section {
                        Text("Това е обява на Вашето стопанство.")
                            .font(.footnote)
                            .foregroundStyle(Palette.secondaryText)
                    }
                    custodySection
                }

                if MessagingPolicy.offersMessageParty(
                    isOwn: shown.isOwn, mayWrite: MessagingPolicy.mayWrite(user.user)
                ) {
                    messagePartySection
                }
            }
            .pageRow()
        }
        .pageBackground()
        .inlineTitle(CommodityName.canonical(shown.commodity) ?? shown.commodity)
        .toolbar {
            // Someone else's listing (agrent-ios #755). Never gated: a
            // notice is a legal duty (DSA Art 16).
            if !shown.isOwn {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        reporting = .listing(shown.id)
                    } label: {
                        Label(SafetyText.reportListing, systemImage: "flag")
                    }
                    .accessibilityInputLabels(A11y.Spoken.report)
                }
            }
            if mayEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        editing = true
                    } label: {
                        Label("Редактирай", systemImage: "pencil")
                    }
                    .accessibilityInputLabels(A11y.Spoken.edit)
                }
            }
        }
        .sheet(item: $reporting, content: ReportSheet.init)
        .sheet(isPresented: $editing) {
            if let edit = shown.edit {
                NewListingView(editing: .init(
                    listingID: shown.id, edit: edit, isExpired: custody.status == .expired,
                    onSaved: { saved in
                        current.adopt(ExchangeListing(own: saved))
                        custody.adopt(saved.status)
                        AccessibilityNotification.Announcement("Обявата е записана.").post()
                    }
                ))
            }
        }
        // Again when the status changes: «Изпълнена» declines the waiting ones.
        // And when the app comes back: the alert about a new interest, tapped
        // with this offer already open, leads to this same screen. Not while
        // an answer is out, which reads the list itself.
        .task(id: InterestsRead(status: custody.status, isActive: scenePhase == .active)) {
            guard listing.isOwn, scenePhase == .active, interests.sending == nil else { return }
            await interests.load(listingID: listing.id)
        }
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
        .onReceive(NotificationCenter.default.publisher(for: LiveUpdates.frameNotification)) { note in
            guard (note.object as? LiveUpdates.Frame)?.kind == .listing else { return }
            current.live.signal()
        }
        .onChange(of: mayReread, initial: true) { _, may in
            current.live.refresh = { await current.reread(shown) }
            current.live.ready = may
        }
        // A status somebody else set takes its buttons away too.
        .onChange(of: current.latest?.status) { _, status in
            if let status { custody.adopt(status) }
        }
    }

    /// «Изпълнена» and «Оттегли» on your own listing (#478), each behind its
    /// question. Gone once the listing is terminal, which is also what the
    /// server's answer to either leaves it.
    @ViewBuilder
    private var custodySection: some View {
        let actions = ListingCustodyAction.offered(status: custody.status, isOwn: shown.isOwn,
                                                   mayWrite: user.user?.mayWrite ?? false)
        if !actions.isEmpty || custody.failure != nil {
            Section {
                ForEach(actions, id: \.self) { action in
                    ListingCustodyButton(action: action, custody: custody, listingID: shown.id)
                }
                if let failure = custody.failure {
                    Text(failure)
                        .font(.footnote)
                        .foregroundStyle(Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// PARITY GAP 7. «Message the other party» — the ONLY action on another
    /// farm's listing. The one-shot inquiry («Изпрати») stood beside it, as on
    /// the web, until the owner removed it on 2026-10-01: a conversation does
    /// everything an inquiry did and goes on, so two buttons offering to
    /// contact the same farm was one too many. Inquiries already sent still
    /// show under «Моите заявки».
    ///
    /// OUTSIDE `isActive`, deliberately: on a listing that has closed this is
    /// the way back to a conversation that already exists, and the route
    /// applies no status rule.
    ///
    /// ── NOT FIRED ──
    ///
    /// The tap POSTs open-thread, which puts an empty, unread conversation in
    /// the owner's inbox before a word is written. Built, wired, and never
    /// pressed against production.
    private var messagePartySection: some View {
        let label = MessagingPolicy.messagePartyLabel(side: shown.side)
        return Section {
            Button {
                Task {
                    if let id = await opener.open(listingID: shown.id), isShown {
                        pushRoute(.conversation(threadID: id, commodity: shown.commodity))
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(label.bulgarian)
                    if opener.opening {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(opener.opening)
            .accessibilityInputLabels(A11y.spokenNames(label.bulgarian, label.english))
            if prepared != nil {
                Text(AssistantText.messageReady)
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let failure = opener.failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Palette.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One of «Изпълнена» / «Оттегли» and its question, which iOS 26 draws as a
/// popover on the button that asked it. Not one dialog for both on the
/// section: that one pointed at «Изпълнена» while asking about «Оттегли».
private struct ListingCustodyButton: View {
    let action: ListingCustodyAction
    let custody: ListingCustody
    let listingID: String
    @State private var asking = false

    var body: some View {
        Button(role: action == .withdraw ? .destructive : nil) {
            asking = true
        } label: {
            HStack(spacing: 8) {
                Text(action.title)
                    .foregroundStyle(action == .withdraw ? AnyShapeStyle(Palette.destructive) : Palette.Gold.text)
                if custody.sending == action {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(custody.sending != nil)
        .accessibilityInputLabels(action.spokenNames)
        .confirmationDialog(action.confirmTitle, isPresented: $asking, titleVisibility: .visible) {
            Button(action.title, role: action == .withdraw ? .destructive : nil) {
                Task {
                    await custody.perform(action, listingID: listingID)
                    if let done = custody.done {
                        AccessibilityNotification.Announcement(done).post()
                    }
                }
            }
            .accessibilityInputLabels(action.spokenNames)
            Button("Отказ", role: .cancel) {}
                .accessibilityInputLabels(A11y.Spoken.cancel)
        } message: {
            Text(action.confirmMessage)
        }
    }
}
