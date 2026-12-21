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

    @State private var open = false
    @State private var store = AssistantStore()
    /// A prepared entry chosen in the sheet, opened in «Нов запис» once the
    /// sheet has gone.
    @State private var pending: TreatmentDraft?
    @State private var entry: PreparedEntry?
    @State private var flags = FeatureFlags.shared

    var body: some View {
        if flags.isOn(AssistantAPI.flag) {
            Button {
                open = true
            } label: {
                Label(AssistantText.title, systemImage: "sparkles")
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.onAccent)
                    .frame(width: 52, height: 52)
                    .background(Palette.Gold.fill, in: Circle())
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AssistantText.title)
            .accessibilityInputLabels(A11y.spokenNames("Агрент", "Асистент", "Assistant"))
            .accessibilityShowsLargeContentViewer {
                Label(AssistantText.title, systemImage: "sparkles")
            }
            // Out of the way while the page scrolls down (owner,
            // 2026-11-26), back on the way up. On the BUTTON, not the
            // launcher: hiding removes the view, and the launcher holds the
            // conversation and both sheets, which must outlive a scroll.
            .hidesWhileScrollingDown()
            .sheet(isPresented: $open, onDismiss: {
                if let pending {
                    entry = PreparedEntry(draft: pending)
                    self.pending = nil
                    UsageEvents.shared.record(.assistantEntryOpened)
                }
            }) {
                AssistantSheet(store: store, context: surface.flatMap(AssistantPageContext.surface)) { draft in
                    pending = draft
                    open = false
                }
            }
            // The usual form, filled: the person checks it, picks the
            // parcels and the unit, and sends it as any record.
            .sheet(item: $entry, onDismiss: FarmRecordAPI.removeGenerated) { entry in
                TreatmentEntryFlow(recorder: LiveTreatmentRecorder(), prefill: entry.draft) {}
            }
        }
    }
}

/// A prepared entry on its way into «Нов запис».
private struct PreparedEntry: Identifiable {
    let id = UUID()
    let draft: TreatmentDraft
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
    func assistantLauncher(surface: AppSurface?, chrome: BottomChrome) -> some View {
        environment(chrome)
            .overlayPreferenceValue(AssistantSpotKey.self) { spot in
                GeometryReader { proxy in
                    // ONE launcher in both places, moved rather than swapped:
                    // it holds the conversation and both sheets, and an `if`
                    // between two copies would drop them on every navigation.
                    AssistantLauncher(surface: surface)
                        .position(AssistantSpot.centre(under: spot.map { proxy[$0] },
                                                       in: proxy.size, bottomChrome: chrome.height))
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
