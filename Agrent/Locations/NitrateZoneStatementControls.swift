import SwiftUI

/// The farmer's own answer where the map cannot give one (agri-saas #3525):
/// «В зона е» / «Не е в зона», and «Изтрий отговора» once one is given. The
/// chosen one is marked by its style AND the selected trait, so it does not
/// rest on colour alone.
struct NitrateZoneStatementControls: View {
    let store: NitrateZoneStore
    /// The current statement, if any.
    let declared: Bool?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
        .disabled(store.saving)
        if let failure = store.saveFailure {
            Text(failure)
                .font(.footnote)
                .foregroundStyle(Palette.error)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        choice(NitrateZoneCard.declareIn, chosen: declared == true, action: sayInZone)
        choice(NitrateZoneCard.declareOut, chosen: declared == false, action: sayNotInZone)
        if declared != nil {
            Button(NitrateZoneCard.declareClear, action: withdraw)
                .buttonStyle(.borderless)
                .font(.footnote)
        }
    }

    @ViewBuilder
    private func choice(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        if chosen {
            Button(title, action: action)
                .buttonStyle(.borderedProminent)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button(title, action: action)
                .buttonStyle(.bordered)
        }
    }

    private func sayInZone() { Task { await store.declare(true) } }
    private func sayNotInZone() { Task { await store.declare(false) } }
    private func withdraw() { Task { await store.declare(nil) } }
}
