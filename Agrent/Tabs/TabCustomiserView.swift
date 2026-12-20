import SwiftUI

/// Choose which screens sit in the bottom row, and in what order.
///
/// «Начало» is the first row and stays there: no minus, no handle, no
/// «Премести» (owner, 2026-12-03, #714). «Задачи» is not offered at all —
/// the phone keeps it in the menu. Both stay in the order the web reads;
/// `BottomTabsStore.savedOrder` puts them back where they were.
///
/// The list is the bar a save would draw, after every change
/// (`BottomTabsStore.arrangement`): where the person's web bar holds more
/// screens than the phone's five show, a removal brings the next one up, and
/// it shows here before «Запази», not on the bar after it.
struct TabCustomiserView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = BottomTabsStore.shared
    /// The bar after «Начало», which is pinned and not the person's to
    /// arrange.
    @State private var chosen: [AppSurface] = []
    /// Every screen this list has shown as on the bar: a save drops the ones
    /// the person removed from it, and keeps the web's others in place.
    @State private var shown: Set<AppSurface> = []
    /// The bar as the editor opened on it: «Запази» with nothing changed
    /// writes nothing.
    @State private var opened: [AppSurface] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    pinnedRow
                    ForEach(Array(chosen.enumerated()), id: \.element.id) { index, surface in
                        row(surface, inBar: true)
                            // NAMED ACTIONS, because `.onMove` is a DRAG.
                            //
                            // Order is the point of this screen — which five
                            // surfaces are in the bar AND in what sequence —
                            // and a drag is the one gesture no focus ring can
                            // perform. A Switch Control user could add and
                            // remove but never reorder, and Full Keyboard
                            // Access had no route at all.
                            //
                            // Named actions appear in the Switch Control menu,
                            // under Tab+Z for Full Keyboard, and in VoiceOver's
                            // actions rotor — the reference's own answer to an
                            // action hidden behind a gesture. The drag still
                            // works; this is an alternative, not a replacement.
                            .accessibilityActions {
                                if index > 0 {
                                    Button("Премести нагоре") {
                                        change { chosen.move(fromOffsets: [index], toOffset: index - 1) }
                                    }
                                }
                                if index < chosen.count - 1 {
                                    Button("Премести надолу") {
                                        change { chosen.move(fromOffsets: [index], toOffset: index + 2) }
                                    }
                                }
                            }
                    }
                    .onMove { from, to in change { chosen.move(fromOffsets: from, toOffset: to) } }
                } header: {
                    SectionHeader("В долната лента · \(barCount) от \(AppSurface.capacity)")
                } footer: {
                    SectionFooter {
                        VStack(alignment: .leading, spacing: 6) {
                            // Says the constraint rather than letting a farmer
                            // discover it by having a tap do nothing — and where
                            // «Задачи» went, which this list no longer offers.
                            Text("iOS показва най-много \(AppSurface.capacity) раздела. «Дом» е винаги в средата, в златния бутон. "
                               + "«Задачи» и всичко останало са в менюто горе вляво и остават достъпни.")
                            // During the bottom-bar trial (agri-saas ADR 0003)
                            // the bar drawn is the trial's; this arranges the
                            // person's own, which comes back after it.
                            if store.trialLayout != nil {
                                Text(Self.trialNote)
                            }
                            // And, only where it can happen, why a removal
                            // brings a screen up: the person's web bar has more.
                            if !waiting.isEmpty {
                                Text("В уеб приложението лентата Ви има още: "
                                   + waiting.map(\.label).joined(separator: ", ")
                                   + ". Ако махнете раздел тук, на мястото му идва следващият.")
                            }
                        }
                    }
                }
                // On the page colour, as every list is (#164). On the
                // SECTION, so it reaches the rows of the `ForEach` inside.
                .pageRow()

                // `permitted`, not `allCases` — the editor must not offer a
                // tab whose every screen would 403. An operator choosing
                // Борса would get a bar that errors, and would reasonably
                // conclude the app is broken rather than that they lack
                // the role. And only what may sit on the bar: not «Начало»,
                // which is already there, nor «Задачи» (#714).
                let rest = AppSurface.allCases.filter { surface in
                    store.permitted.contains(surface)
                        && surface.isChoosable
                        && !chosen.contains { $0.id == surface.id }
                }
                if !rest.isEmpty {
                    Section(titled: "В менюто") {
                        ForEach(rest) { surface in
                            row(surface, inBar: false)
                        }
                    }
                    .pageRow()
                }
            }
            .pageBackground()
            .environment(\.editMode, .constant(.active))
            .inlineTitle("Раздели")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отказ") { dismiss() }
                        .accessibilityInputLabels(A11y.Spoken.cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Запази") {
                        Task {
                            // ONLY on success.
                            //
                            // This dismissed unconditionally. A refused
                            // write rolls the bar back — so the farmer
                            // watched their arrangement snap to what it
                            // was, with the sheet closing over the one
                            // place the reason is printed. The overlay
                            // below could never be seen.
                            //
                            // Found while the route still 404'd, which is
                            // the window where the failure path was the
                            // ONLY path. A week later it would have been
                            // unreachable code that stays wrong.
                            //
                            // Nothing changed, nothing written: a first save
                            // of an account that never arranged its bar
                            // would otherwise give the web's bar the phone's
                            // default (#714).
                            guard chosen != opened else { return dismiss() }
                            if await store.save([AppSurface.start] + chosen, shown: shown) { dismiss() }
                        }
                    }
                    .disabled(chosen.isEmpty || store.isSaving)
                    .accessibilityInputLabels(A11y.Spoken.save)
                }
            }
            .task {
                guard !loaded else { return }
                loaded = true
                // The person's own bar, not the trial's (ADR 0003): this
                // editor arranges the saved order, which the trial leaves be.
                chosen = store.bar(for: store.stored).filter(\.isChoosable)
                shown = Set(chosen)
                opened = chosen
            }
            .overlay(alignment: .bottom) {
                if let failure = store.saveFailure {
                    Text(failure)
                        .font(.footnote)
                        // White on `Color.red` is 3.55:1 in light and 3.41:1
                        // in dark — under the 4.5:1 this footnote needs, on
                        // the ONE surface that prints why a save was refused.
                        // See `Palette.onError`.
                        .foregroundStyle(Palette.onError)
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(Palette.error)
                }
            }
        }
    }

    /// Said while the bottom-bar trial draws its own bar (ADR 0003).
    static let trialNote = "Сега изпробвате подредба на лентата. Промените тук се запазват и влизат в сила след изпитанието."

    /// How many tabs the bar will have: «Начало» and the chosen.
    private var barCount: Int { 1 + chosen.count }

    /// The screens further along the person's web bar that a removal here
    /// would bring up, in their order.
    private var waiting: [AppSurface] {
        store.pastTheBar.filter { !shown.contains($0) }
    }

    /// A change to the list, then the bar a save would draw from it: a
    /// removal can bring up the next screen of the person's web bar, and
    /// the list shows it now.
    private func change(_ edit: () -> Void) {
        edit()
        chosen = store.arrangement(of: chosen, shown: shown)
        shown.formUnion(chosen)
    }

    /// «Начало», first and fixed (#714). Outside the `ForEach`, so it has no
    /// handle and no «Премести»; no minus either — and the reason is printed
    /// on the row rather than left for the person to discover by trying.
    private var pinnedRow: some View {
        HStack {
            Label(AppSurface.start.label, systemImage: AppSurface.start.icon)
            Spacer()
            Text("Винаги първо")
                .font(.footnote)
                .foregroundStyle(Palette.secondaryText)
        }
        // One element, read as «Начало, Винаги първо».
        .accessibilityElement(children: .combine)
    }

    private func row(_ surface: AppSurface, inBar: Bool) -> some View {
        // Full at five. The plus must LOOK unavailable, not merely be
        // unavailable: `.disabled` dims a button's own style, and an
        // explicit `.foregroundStyle(.green)` overrides that dimming — so
        // the first version showed a bright green plus that did nothing,
        // which is the exact failure the footer text was added to prevent.
        // Caught by screenshotting the sheet at 5 of 5.
        let canAdd = barCount < AppSurface.capacity
        let enabled = inBar || canAdd
        return HStack {
            Label(surface.label, systemImage: surface.icon)
            Spacer()
            // The GLYPH is the second channel: minus against plus, not red
            // against green alone. Red and green are the classic pair that
            // deuteranopia collapses, and the two buttons sit in the same
            // position on rows that otherwise look identical.
            Button {
                if inBar {
                    change { chosen.removeAll { $0.id == surface.id } }
                } else if canAdd {
                    change { chosen.append(surface) }
                }
            } label: {
                Image(systemName: inBar ? "minus.circle.fill" : "plus.circle.fill")
                    // MEASURED, not `.red` and `.green`. A control needs 3:1,
                    // and systemGreen on a white row is 2.22:1 — the plus was
                    // the faintest thing on the sheet. The glyph shape below
                    // handles colour vision; this handles being able to see it
                    // at all, which is a different problem with the same
                    // symptom.
                    //
                    // The disabled colour stays `tertiaryLabel`: an inactive
                    // control is exempt, and looking unavailable is the point.
                    .foregroundStyle(enabled
                        ? (inBar ? Palette.error : Palette.success)
                        : Color(.tertiaryLabel))
                    // 44pt. A body-size SF Symbol in a `.plain` button with no
                    // padding is about 22pt of hit area — half the minimum,
                    // for the control that adds and removes tabs, sitting at
                    // the trailing edge where a thumb is least accurate.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityLabel(inBar
                ? "Премахни \(surface.label) от долната лента"
                : "Добави \(surface.label) в долната лента")
            // Silence is not an explanation. VoiceOver says why.
            .accessibilityHint(enabled ? "" : "Долната лента е пълна")
        }
    }
}
