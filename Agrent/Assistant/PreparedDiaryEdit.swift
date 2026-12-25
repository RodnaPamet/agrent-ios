import SwiftUI

/// «Корекция» of a diary record with the assistant's changes in its form
/// (#907): the same two steps as from the record itself, the form and then
/// what changes from what to what.
struct PreparedDiaryEdit: View {
    let fields: AssistantProposal.ChangeFields
    let onSaved: () -> Void

    var body: some View {
        // The kind picks the route: each refuses the other's.
        switch fields.recordKind {
        case .activity:
            ActivityCorrectionFlow(handle: fields.recordID, proposed: fields.changes) { _ in onSaved() }
        case .treatment, nil:
            TreatmentCorrectionFlow(handle: fields.recordID, proposed: fields.changes) { _ in onSaved() }
        }
    }
}
