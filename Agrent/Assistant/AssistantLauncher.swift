import Observation
import SwiftUI

/// The assistant's button, lower right on every screen of a stack (#483,
/// owner 2026-10-31: «lower right, as on the web»), above the tab bar and
/// above a screen's own bottom bar — «Нов разход», «Ново мероприятие», the
/// five seconds of «Отмени». Shown only while the server offers it
/// (`AssistantAPI.flag`), which the phone re-reads on every return to the
/// foreground, so it can go between one use and the next.
struct AssistantLauncher: View {
    /// The bar tab this stack belongs to: the page the assistant is told
    /// the person is on. nil in a sheet's stack, which sends no page.
    let surface: AppSurface?
    /// Told when the chat or its form covers the stack.
    let chrome: BottomChrome
    /// On a page that has no ✨ of its own — Админ, «Машини» — only the way
    /// back to the chat that opened it (#909).
    var onlyAsWayBack = false
    var place = AssistantSpot.Place()

    @State private var open = false
    /// The farm's one conversation, which `MainTabView` holds beside the
    /// router (#909): asked on «Дневник», it goes on over «Склад».
    @Environment(AssistantStore.self) private var shared: AssistantStore?
    /// Where nothing holds one: a stack outside the app's tabs.
    @State private var own = AssistantStore()
    /// «Разговор», which goes on over the page an answer opened (#913).
    @Environment(VoiceConversation.self) private var talk: VoiceConversation?
    /// A prepared entry chosen in the sheet, opened in «Нов запис» once the
    /// sheet has gone.
    @State private var pending: PreparedEntry?
    @State private var entry: PreparedEntry?

    private var store: AssistantStore { shared ?? own }

    /// Kept while the chat or its form is up: they are presented from here,
    /// and would go with the button.
    private var isShown: Bool {
        talking != nil || AssistantAPI.isOffered && (!onlyAsWayBack || store.isAway || open || entry != nil)
    }

    private var talking: VoiceConversation? { talk?.showsOutside == true ? talk : nil }

    private func openChat() {
        store.cameBack()
        open = true
    }

    private var button: some View {
        Button(action: openChat) {
            if store.isAway { wayBack } else { sparkles }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityInputLabels(store.isAway
            ? A11y.spokenNames(AssistantText.backToChat, "Назад", "Разговор")
            : A11y.spokenNames("Агрент", "Асистент", "Assistant"))
        .accessibilityShowsLargeContentViewer {
            Label(name, systemImage: "sparkles")
        }
        // Out of the way while the page scrolls down (owner,
        // 2026-11-26), back on the way up. On the BUTTON, not the
        // launcher: hiding removes the view, and the launcher presents
        // the chat and the form, which must outlive a scroll.
        .hidesWhileScrollingDown()
    }

    var body: some View {
        if isShown {
            ZStack(alignment: .bottomTrailing) {
                // As large as the screen, and only what is drawn takes a finger.
                Color.clear.allowsHitTesting(false).accessibilityHidden(true)
                if let talking {
                    ConversationStrip(conversation: talking, answering: store.asking, open: openChat)
                        .padding(.horizontal, AssistantSpot.edgeInset)
                        .padding(.top, place.stripTop ?? 0)
                        .padding(.bottom, place.stripTop == nil ? place.stripBottom : 0)
                        .frame(maxHeight: .infinity, alignment: place.stripTop == nil ? .bottom : .top)
                } else {
                    button
                        .padding(.trailing, place.trailing)
                        .padding(.bottom, place.bottom)
                }
            }
            .sheet(isPresented: $open, onDismiss: {
                if let pending {
                    entry = pending
                    self.pending = nil
                    UsageEvents.shared.record(.assistantEntryOpened)
                }
            }) {
                AssistantSheet(store: store, context: OnScreen.shared.page(over: surface)) { prepared in
                    pending = prepared
                    open = false
                }
            }
            // The usual form, filled: the person checks it, picks the
            // parcels and the unit, and sends it as any record.
            .sheet(item: $entry, onDismiss: FarmRecordAPI.removeGenerated) { entry in
                TreatmentEntryFlow(recorder: LiveTreatmentRecorder(), prefill: entry.draft,
                                   onSaved: { store.markSaved(entry.id) },
                                   onWaiting: { store.markWaiting(entry.id) })
            }
            .onChange(of: open || pending != nil || entry != nil) { _, over in chrome.isCovered = over }
            .onDisappear { chrome.isCovered = false }
        }
    }

    private var name: String { store.isAway ? AssistantText.backToChat : AssistantText.title }

    private var sparkles: some View {
        Label(AssistantText.title, systemImage: "sparkles")
            .labelStyle(.iconOnly)
            .font(.title3.weight(.semibold))
            .foregroundStyle(Palette.onAccent)
            .frame(width: AssistantSpot.diameter, height: AssistantSpot.diameter)
            .background(Palette.Gold.fill, in: Circle())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
    }

    /// «Назад към разговора», in ✨'s place and growing from it to the left
    /// (`assistantLauncher` places both by their right edge). Its frame is
    /// its own width: drawn out of a frame the disc's size, only the part
    /// inside the disc answered a finger. Chrome, so its text stops growing
    /// where it would reach across the screen, and a long press shows it
    /// large.
    private var wayBack: some View {
        Label(AssistantText.backToChat, systemImage: "sparkles")
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(Palette.onAccent)
            .padding(.horizontal, 18)
            .frame(height: AssistantSpot.diameter)
            .background(Palette.Gold.fill, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            .contentShape(Capsule())
            .fixedSize()
    }
}

/// How much of a stack's bottom its screens' bars take, so the assistant's
/// button sits above them rather than on them.
///
/// Each bottom bar (`solidBar(hairline: .top)`) reports its height while it
/// is on screen and withdraws it when it goes. A stack's screens below the
/// top one are off screen, and so is another tab's, so what is summed is
/// what is drawn: a screen's gold button and, while it shows, the «Отмени»
/// bar above it.
@MainActor
@Observable
final class BottomChrome {
    private var heights: [UUID: CGFloat] = [:]

    /// The assistant is over this stack: a conversation under it is not
    /// being read (`ChatEngine.covered`).
    var isCovered = false

    var height: CGFloat { heights.values.reduce(0, +) }

    func report(_ id: UUID, _ height: CGFloat) {
        if heights[id] != height { heights[id] = height }
    }

    func withdraw(_ id: UUID) {
        heights[id] = nil
    }
}

/// Where a screen wants ✨ instead of the bottom-right corner: the bounds of
/// the control it should sit under. The block map's bottom-right corner is
/// its own column of buttons, and ✨ landed on them (owner, 2026-12-20:
/// «move the assistant below the search button here»). Only in full screen,
/// where the two corners are one: in the page the map ends above the parcels
/// list, and ✨ keeps the page's corner (owner, 2026-12-21, #868).
struct AssistantSpotKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// ✨ goes just under this view, right-aligned with it, while it is on
    /// screen and `active`; back in the bottom-right corner otherwise.
    func placesAssistantBelow(_ active: Bool = true) -> some View {
        anchorPreference(key: AssistantSpotKey.self, value: .bounds) { active ? $0 : nil }
    }

    /// A stack's assistant button, lower right, above its screens' bottom
    /// bars (`BottomChrome`), and staying put while the keyboard is up — or
    /// under the control a screen names with `placesAssistantBelow()`.
    func assistantLauncher(surface: AppSurface?, chrome: BottomChrome, onlyAsWayBack: Bool = false) -> some View {
        environment(chrome)
            .overlayPreferenceValue(AssistantSpotKey.self) { spot in
                GeometryReader { proxy in
                    // ONE launcher in both places, moved rather than swapped:
                    // it presents the chat and the form, and an `if` between
                    // two copies would drop them on every navigation.
                    //
                    // By its lower right corner: the words grow to the left.
                    AssistantLauncher(surface: surface, chrome: chrome, onlyAsWayBack: onlyAsWayBack,
                                      place: .init(under: spot.map { proxy[$0] }, in: proxy.size,
                                                   bottomChrome: chrome.height))
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
    }
}

/// Where ✨'s centre goes. Pure, so the placement is tested without a screen.
enum AssistantSpot {
    static let diameter: CGFloat = 52
    /// From the screen's trailing edge, and above the bars, as before.
    static let edgeInset: CGFloat = 16
    static let bottomGap: CGFloat = 12
    /// Below the control it is placed under.
    static let gapBelow: CGFloat = 4

    /// The room around ✨ and around the conversation's strip.
    struct Place: Equatable {
        var trailing: CGFloat = 0
        var bottom: CGFloat = 0
        /// Over the row of ✨: «Назад» and «Затвори» stand at its other end.
        var stripBottom: CGFloat = 0
        /// Under the control a screen names, growing down from it.
        var stripTop: CGFloat?

        init() {}

        init(under spot: CGRect?, in size: CGSize, bottomChrome: CGFloat) {
            let centre = AssistantSpot.centre(under: spot, in: size, bottomChrome: bottomChrome)
            trailing = size.width - centre.x - AssistantSpot.diameter / 2
            bottom = size.height - centre.y - AssistantSpot.diameter / 2
            stripBottom = bottom + AssistantSpot.diameter + 8
            stripTop = spot == nil ? nil : centre.y - AssistantSpot.diameter / 2
        }
    }

    static func centre(under spot: CGRect?, in size: CGSize, bottomChrome: CGFloat) -> CGPoint {
        let r = diameter / 2
        if let spot {
            // Right-aligned with the control's disc, inside its 10-point
            // padding — the magnifier sits 10 points in, so the corner's
            // 16 would put ✨ out of line with it — and never closer than
            // 8 points to the screen's edge.
            return CGPoint(x: min(spot.maxX - 10 - r, size.width - 8 - r),
                           y: spot.maxY + gapBelow + r)
        }
        return CGPoint(x: size.width - edgeInset - r, y: size.height - bottomChrome - bottomGap - r)
    }
}
